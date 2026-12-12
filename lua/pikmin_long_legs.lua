-- Shared four-leg IK, locomotion and boss interactions.
local ENT = ENT
local raging = ENT.Raging
local walker = ENT.Walker or {}
local FX = walker.name or raging and "raging_long_legs" or "beady_long_legs"
local CLASS = "pikmin_"..FX
local territory = walker.territory or raging and 620 or 800
local maxTurn = walker.turn or raging and 42 or 60
local footRadius = raging and 80 or 30
local orbRadius = walker.radius or raging and 140 or 64
local beadOffset = raging and Vector(145,-130,0) or Vector(132,-142,0)
local normalGait = walker.gait or raging and {speed=1.4,slow=-0.1,min=-0.7,accel=2,height=160}
	or {speed=3,slow=-0.2,min=-2,accel=0.5,height=240}
local fastGait = {speed=4,slow=-0.3,min=-1.7,accel=2,height=220}
local LEGS = {"rhand", "lhand", "rfoot", "lfoot"}
local UP = Vector(0,0,1)
local function flat(v) return Vector(v.x,v.y,0) end

function ENT:SetupDataTables()
	for i = 1,4 do self:NetworkVar("Vector",i-1,"Foot"..i) end
end

local function attachment(self, name)
	local id = self:LookupAttachment(name)
	return id and id > 0 and self:GetAttachment(id) or nil
end

-- First link is a rigid upper leg with a bead; solve IK in the planted foot's vertical plane.
local upper = walker.upper or raging and 323.611 or 326.797
local lower = walker.lower or raging and 282.077 or 238.806
local sole = walker.sole or 12
local function solveLeg(hip, foot)
	local a,b = upper,lower
	local diff = foot - hip
	local radial = flat(diff)
	if radial:LengthSqr() < 0.001 then radial = Vector(1,0,0) end
	radial:Normalize()
	local normal = UP:Cross(radial)
	local length = math.Clamp(diff:Length(),math.abs(a-b)+0.01,a+b-0.01)
	local axis = diff:GetNormalized()
	local along = (a*a - b*b + length*length) / (2*length)
	local bend = math.sqrt(math.max(0,a*a-along*along))
	-- Select the outward knee so the arch matches the animated stance.
	local knee = hip + axis*along + axis:Cross(normal)*bend
	return knee, normal, radial
end

if CLIENT then
	local function pointBone(self, id, pos, dir, normal)
		local m = self:GetBoneMatrix(id)
		if not m then return end
		m:SetAngles(dir:AngleEx(normal))
		m:SetTranslation(pos)
		self:SetBoneMatrix(id,m)
	end

	function ENT:PoseLegs()
		local seq = self:GetSequenceName(self:GetSequence())
		if seq ~= "stride" and seq ~= "wait" then return end
		for i,name in ipairs(LEGS) do
			local ids = self.LegBones[i]
			if not ids then
				ids = {}
				for j=1,3 do
					ids[j] = self:LookupBone(name..j.."jnt")
					if not ids[j] then return end
				end
				self.LegBones[i] = ids
			end
			local hipMatrix = self:GetBoneMatrix(ids[1])
			local foot = self["GetFoot"..i](self)
			if hipMatrix and not foot:IsZero() then
				local hip = hipMatrix:GetTranslation()
				local knee,normal,radial = solveLeg(hip,foot)
				pointBone(self,ids[1],hip,knee-hip,normal)
				pointBone(self,ids[2],knee,foot-knee,normal)
				pointBone(self,ids[3],foot,radial,normal)
			end
		end
	end

	function ENT:Initialize()
		self.LegBones = {}
		self:AddCallback("BuildBonePositions",function(ent)
			ent:PoseLegs()
			if ent.ApplyBoneScales then ent:ApplyBoneScales() end
		end)
	end

	-- Fade shell alpha by health, then dissolve after death.
	local bodyCurve = {{0,255,0,-4},{24,155,-4,-1},{44,125,-1,0},{199,0,0,0}}
	local function shellAlpha(frame,curve)
		local keys = curve or bodyCurve
		for i=2,#keys do
			local a,b = keys[i-1],keys[i]
			if frame <= b[1] then
				local span = b[1]-a[1]
				local t = (frame-a[1])/span
				local u = 1-t
				return (a[2]*u*u*(1+2*t) + b[2]*t*t*(1+2*u)
					+ span*t*u*(a[4]*u-b[3]*t))/255
			end
		end
		return 0
	end

	if raging or walker.scales then
		local BONE_SCALES = include(walker.scales or "pikmin_raging_scales.lua")
		local scaleVec = Vector(1,1,1)
		local function SampleScale(keys, frame)
			local count = #keys
			if frame <= keys[1][1] then
				local k = keys[1]
				return k[2], k[3], k[4]
			end
			for i = 2, count do
				local b = keys[i]
				if frame <= b[1] then
					local a = keys[i - 1]
					local t = (frame - a[1]) / math.max(b[1] - a[1], 1e-6)
					return a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, a[4] + (b[4] - a[4]) * t
				end
			end
			local k = keys[count]
			return k[2], k[3], k[4]
		end

		function ENT:ApplyBoneScales()
			local seq = self:GetSequence()
			if seq ~= self.ScaleSeq then
				self.ScaleSeq = seq
				local name = self:GetSequenceName(seq)
				self.ScaleData = BONE_SCALES[name] or (walker.pose and BONE_SCALES[walker.pose[name]])
			end
			local data = self.ScaleData
			if not data then return end

			local ids = self.ScaleBoneIds
			if not ids then
				ids = {}
				self.ScaleBoneIds = ids
			end

			local frame = math.Clamp(self:GetCycle(), 0, 1) * (data.frames - 1)
			for bone, keys in pairs(data.bones) do
				local id = ids[bone]
				if id == nil then
					id = self:LookupBone(bone) or false
					ids[bone] = id
				end
				if id then
					local m = self:GetBoneMatrix(id)
					if m then
						scaleVec.x, scaleVec.y, scaleVec.z = SampleScale(keys, frame)
						m:Scale(scaleVec)
						self:SetBoneMatrix(id, m)
					end
				end
			end
		end
	end
	-- Custom walkers supply their own draw and particle handlers.
	if walker.customDraw then return end
	if raging then
		-- Raging Long Legs uses separate erosion curves per material.
		local surfaces = {
			{"body_mat",bodyCurve,{}},
			{"ashi_mat",{{0,255,0,-2},{24,185,-2,-1},{44,155,-1,-1},{199,0,-1,0}},{}},
			{"tama_mat",{{0,255,0,0},{24,255,0,0},{49,255,0,-1},{199,0,-1,0}},{}}
		}
		local function surfaceMaterial(surface,level)
			local name,cache = surface[1],surface[3]
			if not cache[level] then
				cache[level] = CreateMaterial("raging_"..name.."_"..level,"VertexLitGeneric",{
					["$basetexture"]="models/pikmin/enemies/raging_long_legs/"..name,
					["$halflambert"]=1, ["$nocull"]=1, ["$alphatest"]=1,
					["$alphatestreference"]=level/64, ["$envmap"]="env_cubemap",
					["$envmaptint"]="[0.20 0.18 0.19]"
				})
			end
			return cache[level]
		end

		-- Keep one-frame fur tufts anchored to the current joint/ankle pose.
		local fur = CreateMaterial("raging_fur","UnlitGeneric",{
			["$basetexture"]="effects/pikmin/jpa/ip2_smash_i_mask",
			["$translucent"]=1,["$vertexalpha"]=1,["$vertexcolor"]=1,["$nocull"]=1
		})
		local brown = Color(85,51,35,201)
		local function tuft(pos,scale,crown)
			local n = crown and 18 or 12
			for i=1,n do
				local angle = i*math.pi*2/n
				local radial = Vector(math.cos(angle),math.sin(angle),0)
				local tip = radial*(crown and 42 or 51) + UP*((crown and 34 or -18)+8*math.sin(i*5))
				render.DrawBeam(pos+radial*7*scale,pos+tip*scale,31*scale,0,1,brown)
			end
		end

		-- Raging Long Legs releases 30 Mitites on death using a single shared model.
		function ENT:DrawMitites(frame)
			if frame<85 or frame>=280 then return end
			if not self.Swarm then
				local crest = attachment(self,"crest")
				local start = crest and crest.Pos-UP*200 or self:GetPos()+UP*150
				self.Swarm = {}
				for i=1,30 do
					local yaw = i*137.508
					local dir = Angle(0,yaw,0):Forward()
					local target = start+dir*(72+i%9*11)
					local tr = util.TraceLine({start=target,endpos=target-UP*650,mask=MASK_SOLID_BRUSHONLY})
					local floor = tr.Hit and tr.HitPos or Vector(target.x,target.y,self:GetPos().z)
					local speed = 60+i%7*6
					local path = util.TraceLine({start=floor+UP*8,endpos=floor+UP*8+dir*speed*5,mask=MASK_SOLID_BRUSHONLY})
					self.Swarm[i] = {origin=start,dir=dir,yaw=yaw,floor=floor,duration=0.45+i%8*0.07,
						speed=speed,limit=path.Hit and path.Fraction*5 or 5}
				end
			end
			if not IsValid(self.Mitite) then
				self.Mitite = ClientsideModel("models/pikmin/enemies/raging_mitite.mdl")
				if not IsValid(self.Mitite) then return end
				self.Mitite:SetNoDraw(true)
				self.Mitite:SetPlaybackRate(0)
			end
			local m = self.Mitite
			local t = (frame-85)/30
			for i,bug in ipairs(self.Swarm) do
				local f = math.min(1,t/bug.duration)
				local run = math.max(0,t-bug.duration)
				local sink = math.max(0,run-math.min(bug.limit,4+i%6*0.18))*100
				if sink<40 then
					local pos = LerpVector(f,bug.origin,bug.floor)+UP*(f*(1-f)*240-sink)
					m:SetPos(pos+bug.dir*(math.min(run,bug.limit)*bug.speed))
					m:SetAngles(Angle(0,bug.yaw,0))
					m:SetCycle((run*3+i*0.13)%1)
					m:InvalidateBoneCache()
					m:SetupBones()
					m:DrawModel()
				end
			end
		end

		function ENT:DrawBigFoot(seq,frame)
			if seq=="dead" then self:DrawMitites(self:GetCycle()*299) end
			if frame>=199 then return end
			for i,surface in ipairs(surfaces) do
				local level = math.floor((1-shellAlpha(frame,surface[2]))*64)
				if level>0 then render.MaterialOverrideByIndex(i-1,surfaceMaterial(surface,level)) end
			end
			self:DrawModel()
			for i=0,2 do render.MaterialOverrideByIndex(i,nil) end
			local scale = math.min(1,(199-frame)/149)
			render.SetMaterial(fur)
			local crest = attachment(self,"crest")
			if crest then tuft(crest.Pos,scale,true) end
			for i=1,4 do
				local ankle = attachment(self,"leg"..i.."_3")
				if ankle then tuft(ankle.Pos+UP*45,scale,false) end
			end
		end
	end

	local materials = {}
	local function shellMaterial(level)
		if not materials[level] then
			materials[level] = CreateMaterial("beady_shell_"..level,"VertexLitGeneric",{
				["$basetexture"]="models/pikmin/enemies/beady_long_legs/shell",
				["$halflambert"]=1, ["$nocull"]=1, ["$alphatest"]=1,
				["$alphatestreference"]=level/64, ["$envmap"]="env_cubemap",
				["$envmaptint"]="[0.22 0.18 0.11]"
			})
		end
		return materials[level]
	end

	function ENT:Draw()
		local seq = self:GetSequenceName(self:GetSequence())
		if seq == "stay" then return end
		if seq == "dead" and not raging then self:DrawFlock(self:GetCycle()*299) end
		local frame = (1-self:GetNW2Float("PikminLifeRatio",1))*50
		if seq == "dead" then frame = 50 + math.max(0,self:GetCycle()*299-150) end
		if raging then return self:DrawBigFoot(seq,frame) end
		local level = math.floor((1-shellAlpha(frame))*64)
		if level >= 64 then return end
		if level > 0 then render.MaterialOverride(shellMaterial(level)) end
		self:DrawModel()
		if level > 0 then render.MaterialOverride(nil) end
	end

	-- Four shadow points per leg: hip, upper bead, knee, foot.
	function ENT:LegPoints(i)
		local name = "leg"..i.."_"
		local hip = attachment(self,name.."1")
		local knee = attachment(self,name.."2")
		local foot = attachment(self,name.."3")
		if not hip or not knee or not foot then return end
		local bead = LocalToWorld(beadOffset,angle_zero,hip.Pos,hip.Ang)
		return {hip.Pos,bead,knee.Pos,foot.Pos}
	end

	-- Stretch death particles between moving joints.
	local function segmentFX(self,id,i,j,frame)
		local em = PikminJPA.Create(FX,id,self:GetPos(),{ent=self})
		if not em then return end
		em.frame = frame
		function em:Volume(dyn,size)
			local points = self.ent:LegPoints(i)
			local delta = Vector()
			if points then
				local t = dyn.volume == "Line" and self.work.emitIdx / math.max(1,self.work.emitCount-1) or math.Rand(0,1)
				self.work.emitIdx = self.work.emitIdx + 1
				delta = LerpVector(t,points[j],points[j+1])-self.center
			end
			local offset = Vector(delta.y,delta.z,delta.x)*0.5
			return offset,VectorRand(),Vector(0,1,0)
		end
	end

	function ENT:StartDeathFX(frame)
		for i=1,4 do
			local pts = self:LegPoints(i)
			for j=1,2 do
				if pts and frame < 5 then PikminJPA.Create(FX,0x1C,pts[j+1]) end
				local em = PikminJPA.Create(FX,0x1E,self:GetPos(),{ent=self,attachment="leg"..i.."_"..j})
				if em then em.frame = frame end
			end
			for j=1,3 do
				segmentFX(self,0x1D,i,j,frame)
				segmentFX(self,j==3 and (raging and 0xEE or 0x20) or (raging and 0xED or 0x1F),i,j,frame)
			end
		end
		for i=1,2 do
			local em = PikminJPA.Create(FX,(raging and 0xEE or 0x20)+i,self:GetPos(),{ent=self,attachment="shell"..i})
			if em then em.frame = frame end
		end
	end

	-- Beady Long Legs releases 25 Spectralids on death using a shared animated mesh.
	function ENT:DrawFlock(frame)
		if frame < 95 or frame >= 285 then return end
		if not self.FlockOrigin then
			local orb = attachment(self,"orb")
			self.FlockOrigin = orb and orb.Pos or self:GetPos()+UP*230
		end
		if not IsValid(self.Butterfly) then
			self.Butterfly = ClientsideModel("models/pikmin/enemies/beady_spectralid.mdl")
			if not IsValid(self.Butterfly) then return end
			self.Butterfly:SetNoDraw(true)
			self.Butterfly:SetPlaybackRate(0)
		end
		local b = self.Butterfly
		for i=1,25 do
			local t = (frame-95-i%6)/30
			if t >= 0 then
				local yaw = i*137.508 + 23*math.sin(t*2+i)
				local r = (65+i%8*12)*t
				local h = (50+i%5*18)*t+14*math.sin(5*t+i)
				b:SetPos(self.FlockOrigin + Angle(0,yaw,0):Forward()*r+UP*h)
				b:SetAngles(Angle(-15,yaw,12*math.sin(t*4+i)))
				b:SetCycle((t*(3+i%4*0.45)+i*0.38)%1)
				b:InvalidateBoneCache()
				b:SetupBones()
				b:DrawModel()
			end
		end
	end

	function ENT:Think()
		local seq = self:GetSequenceName(self:GetSequence())
		local dying = seq == "dead"
		if PikminJPA and dying and not self.DeathFX then
			self.DeathFX = true
			self:StartDeathFX(self:GetCycle()*299)
		end
		local smoke = not dying and self:GetNW2Float("PikminLifeRatio",1)<0.35
		if smoke and not self.Smoke and PikminJPA then
			self.Smoke = {}
			for i=1,3 do
				self.Smoke[i] = PikminJPA.Create(FX,0x27,self:GetPos(),{ent=self,attachment="leg"..i.."_"..(1+i%2)})
			end
		elseif not smoke and self.Smoke then
			for _,em in pairs(self.Smoke) do em:Stop() end
			self.Smoke = nil
		end
	end

	function ENT:OnRemove()
		if IsValid(self.Butterfly) then self.Butterfly:Remove() end
		if IsValid(self.Mitite) then self.Mitite:Remove() end
		for _,em in pairs(self.Smoke or {}) do em:Stop() end
	end
	return
end

local AI_OFF, IGNORE = GetConVar("ai_disabled"), GetConVar("ai_ignoreplayers")
local HP = walker.hp or raging and 10000 or 1300
local SND = "pikmin/enemies/"..FX.."/"
local function cue(name)
	if name=="land" or name=="crack" or name=="wind" or name=="bomb" or name=="smoke" then
		return "pikmin/enemies/beady_long_legs/"..name..".wav"
	end
	return SND..name..".wav"
end
local FRAMES = {landing=69,wait=75,flick=69,dead=299}
-- Sound cues and animation key events, ordered even when ticks cross multiple frames.
local EVENTS = {
	landing={{0.5,"wind",138},{18,"stomp",0},{19,"land"},{54,"stomp",4},
		{56,"stomp",1},{60,"stomp",2},{64,"stomp",3}},
	wait={{1,"wait"}},
	flick={{2,"flick"},{35,"shake"}},
	dead={{1,"bomb",220},{1,"dead"},{6,"bomb",220},{11,"bomb",220},
		{16,"bomb",220},{90,"crack"},{150,"dissolve"}}
}
if raging then
	EVENTS.landing = {{0.5,"wind",138},{18,"stomp",0},{19,"land",80}}
	EVENTS.dead = {{1,"dead"},{2,"bomb",220},{6,"bomb",220},{11,"bomb",220},
		{16,"bomb",220},{90,"crack",50},{150,"dissolve"}}
	util.PrecacheSound(cue("fast"))
end
for _,name in ipairs(walker.sounds or {"step","land","wait","flick","dead","smoke","raise1","raise2","raise3","crack","bomb","wind","water"}) do
	util.PrecacheSound(cue(name))
end

local function livePikmin(p,self)
	return IsValid(p) and not p.Dead and not p.IsHeldForThrow and not p:GetCrushed()
		and not p:GetBuried() and p:GetParent() ~= self
end

local function captain(p)
	return not IGNORE:GetBool() and p:Alive() and not p:GetNWBool("ispikmin")
end

local function ground(pos)
	local tr = util.TraceLine({start=pos+UP*90,endpos=pos-UP*120,mask=MASK_SOLID_BRUSHONLY})
	if tr.Hit and not tr.StartSolid and (not tr.HitNormal or tr.HitNormal.z > 0.65) then
		return tr.HitPos
	end
end

local function wet(pos)
	return bit.band(util.PointContents(pos+UP*3),CONTENTS_WATER) ~= 0
end

local function effect(ids,pos)
	if PikminJPA then PikminJPA.Play(FX,ids,pos,1) end
end

local function legPoint(center,yaw,i)
	local ang = yaw + ({-45,45,-135,135})[i]
	return center + Angle(0,ang,0):Forward() * (walker.stance or 212.132)
end

function ENT:SpawnFunction(ply,tr,class)
	if not tr.Hit or tr.HitSky then return end
	local ent = ents.Create(class)
	if not IsValid(ent) then return end
	ent:SetPos(tr.HitPos+tr.HitNormal*2)
	ent:SetAngles(Angle(0,ply:EyeAngles().y+180,0))
	ent:Spawn()
	return ent
end

function ENT:Initialize()
	self:SetModel(self.Model)
	self:SetMoveType(MOVETYPE_NONE)
	self:SetMaxHealth(HP)
	self:SetHealth(HP)
	self:SetCollisionBounds(Vector(-48,-48,225),Vector(48,48,340))
	self:SetSurroundingBounds(Vector(-500,-500,-30),Vector(500,500,700))
	self.Home = self:GetPos()
	self.Center = self.Home
	self.Target = self.Home
	self.Feet = {}
	self.Hits = 0
	self.LastThink = CurTime()
	self:SetNWBool("PikminBossActive",true)
	self:SetNWBool("PikminBossDefeated",false)
	self:SetNWString("PikminBossMusicState","")
	self:SetNW2Bool("PikminLifeHidden",true)
	self:SetNW2Float("PikminLifeRatio",1)
	self:SetNotSolid(true)
	self:DrawShadow(false)
	self.PikIgnore = true
	self:Enter("stay")
end

function ENT:Attackers()
	local list = {}
	for _,p in ipairs(self:GetChildren()) do
		if p.Attacking and p.AttackTarget == self then list[#list+1] = p end
	end
	return list
end

function ENT:Release(shake)
	for _,p in ipairs(self:Attackers()) do
		if shake then p:ShakeOff() else p:Drop() end
	end
	self.Hits = 0
	self:SetNWInt("PikminBossStuck",0)
end

function ENT:Enter(state)
	if raging then
		self.Enraged = state=="stride" and self.State=="flick"
		if self.State=="stride" and state~="dead" then self:SetNWString("PikminBossMusicState","main") end
		if state=="flick" then self:SetNWString("PikminBossMusicState","prep")
		elseif self.Enraged then self:SetNWString("PikminBossMusicState","attack") end
	end
	self.State, self.Frame, self.Elapsed = state,0,0
	local seq = self:LookupSequence(state)
	self:ResetSequence(seq)
	self:ResetSequenceInfo()
	self:SetPlaybackRate(0)
	self:SetCycle(0)
	if state == "landing" then
		self:DrawShadow(true)
	elseif state == "wait" then
		self.Duration = raging and 5 or math.Rand(1.75,3.5)
	elseif state == "stride" then
		self.Gait = self.Enraged and fastGait or normalGait
		if raging then
			local travel = self.Enraged and 5 or 10
			self.Duration = math.Rand(travel*0.5,travel*1.5)
		else
			self.Duration = math.Rand(3.25,6.5)
		end
		self.AfterStep = nil
		self:PlanStride()
	elseif state == "dead" then
		self.Dying = true
		self:Release(false)
		self.PikIgnore = true
		self:SetNotSolid(true)
		self:SetNW2Bool("PikminLifeHidden",true)
		self:SetNWBool("PikminBossActive",false)
		self:SetNWBool("PikminBossDefeated",true)
		util.ScreenShake(self:GetPos(),4,6,0.6,1300)
	end
end

function ENT:Woken()
	for _,p in player.Iterator() do
		if captain(p) and self.Home:DistToSqr(p:GetPos()) < 140^2 then return true end
	end
	for i=1,PikminCount do
		local p = PikminList[i]
		if livePikmin(p,self) and self.Home:DistToSqr(p:GetPos()) < 140^2 then return true end
	end
	return false
end

function ENT:FootDown(pos)
	-- Raging Long Legs foot contact sphere sits 10 units ahead of the ankle.
	if raging then pos = pos + flat(pos-self.Center):GetNormalized()*20 end
	if wet(pos) then
		effect({0x28,0x29,0x2A},pos)
		sound.Play(SND.."water.wav",pos,85,raging and 80 or 100,1)
	else
		effect(raging and {0xF5,0xF6} or {0x2B,0x2C},pos)
	end
	sound.Play(SND.."step.wav",pos,85,100,1)
	util.ScreenShake(pos,3,12,0.23,900)
	-- Combine foot radius with the target's hull.
	local function under(p,r)
		local delta = p:GetPos()-pos
		return math.abs(delta.z)<32 and flat(delta):LengthSqr() <= r*r
	end
	for i=PikminCount,1,-1 do
		local p = PikminList[i]
		if livePikmin(p,self) and not p.Thrown and p.Color ~= 7 and p.Color ~= 8 and under(p,footRadius+10) then
			p:Squish(self)
		end
	end
	for _,p in player.Iterator() do
		if captain(p) and under(p,footRadius+16) then
			local dmg = DamageInfo()
			dmg:SetDamageType(DMG_CRUSH)
			dmg:SetDamage(10)
			dmg:SetAttacker(self)
			dmg:SetInflictor(self)
			p:TakeDamageInfo(dmg)
		end
	end
	for _,e in ipairs(ents.FindInSphere(pos,footRadius+12)) do
		if e ~= self and e.PikminEnemy and not e.PikIgnore and e:Health()>0 and under(e,footRadius+18) then
			e:TakeDamage(500,self,self)
		end
	end
end

function ENT:SetFoot(i,pos)
	self.Feet[i] = pos
	self["SetFoot"..i](self,pos)
end

function ENT:PlantFeet()
	for i=1,4 do
		local pos = legPoint(self.Center,self:GetAngles().y,i)
		self:SetFoot(i,(ground(pos) or pos)+UP*sole)
	end
end

-- Seek nearby Pikmin, patrol a semicircle toward home otherwise, and return if outside territory.
function ENT:ChooseTarget()
	local offset = flat(self.Center-self.Home)
	if offset:LengthSqr() >= territory^2 then return self.Home end
	if self.Enraged then
		local heading = self:GetAngles().y + math.Rand(-30,30)
		return self.Center + Angle(0,heading,0):Forward()*100
	end
	local nearest,dist = nil,(walker.sight or 800)^2
	for i=1,PikminCount do
		local p = PikminList[i]
		if livePikmin(p,self) then
			local d = flat(p:GetPos()-self.Center):LengthSqr()
			if d < dist then nearest,dist = p,d end
		end
	end
	if nearest then return nearest:GetPos() end
	if flat(self.Target-self.Center):LengthSqr() > 50^2 then return self.Target end
	local yaw = offset:Angle().y + math.Rand(90,270)
	return self.Home + Angle(0,yaw,0):Forward()*math.Rand(150,territory)
end

function ENT:PlanStride()
	self.Target = self:ChooseTarget()
	local delta = flat(self.Target-self.Center)
	local yaw = self:GetAngles().y
	local turn = delta:LengthSqr()>1 and math.NormalizeAngle(delta:Angle().y-yaw) or 0
	local nextCenter = self.Center
	if math.abs(turn)<=30 then
		nextCenter = self.Center + delta:GetNormalized()*math.min(delta:Length(),walker.travel or raging and 140 or 200)
	else
		turn = math.Clamp(turn,-maxTurn,maxTurn)
	end
	local blocked = util.TraceHull({start=self.Center+UP*100,endpos=nextCenter+UP*100,
		mins=Vector(-60,-60,0),maxs=Vector(60,60,235),mask=MASK_SOLID_BRUSHONLY})
	if blocked.Hit or blocked.StartSolid then
		nextCenter,turn = self.Center,maxTurn
		self.Target = self.Home
	end
	self.StartYaw,self.Turn = yaw,turn
	self.Dest = {}
	for i=1,4 do
		local point = legPoint(nextCenter,yaw+turn,i)
		local floor = ground(point)
		self.Dest[i] = floor and floor+UP*sole or self.Feet[i]
	end
	self:Lift(1)
end

function ENT:Lift(i)
	self.ActiveLeg,self.Ratio,self.Accel = i,0,0
	self.From = self.Feet[i]
	local pos = self.From-UP*sole
	effect(wet(pos) and {0x23} or (raging and {0xF1} or {0x24,0x25}),pos)
	local hp = self:Health()/HP
	local raise = hp<0.175 and 3 or hp<0.35 and 2 or 1
	self:EmitSound(cue(self.Enraged and "fast" or "raise"..raise),85,100,1,CHAN_AUTO)
end

-- Quadratic arc through start, 75%-along peak, and end at 30 Hz.
function ENT:Step(dt)
	if self:Health()<=0 then self:Enter("dead") return end
	if self:ShouldFlick() then self.AfterStep = "flick"
	elseif self.Elapsed >= self.Duration and not self.AfterStep then self.AfterStep = "wait" end
	local i = self.ActiveLeg
	local gait = self.Gait
	local accel = self.Ratio<1 and gait.slow or gait.accel
	self.Accel = math.Clamp(self.Accel+accel*30*dt,gait.min,10)
	self.Ratio = math.min(2,self.Ratio+(gait.speed+self.Accel)*dt)
	local t = self.Ratio*0.5
	local mid = LerpVector(0.75,self.From,self.Dest[i])+UP*gait.height
	local point = self.From*((1-t)*(1-2*t))+mid*(4*t*(1-t))+self.Dest[i]*(t*(2*t-1))
	self:SetFoot(i,point)
	local sum,heights = Vector(),{}
	for j=1,4 do
		sum = sum+self.Feet[j]
		heights[j] = self.Feet[j].z-sole
	end
	table.sort(heights)
	local center = sum*0.25
	center.z = 0.4*heights[1]+0.3*heights[2]+0.2*heights[3]+0.1*heights[4]
	self.Center = center
	self:SetPos(center)
	self:SetAngles(Angle(0,self.StartYaw+self.Turn*(i-1+t)/4,0))
	if t<1 then return end
	self:FootDown(point-UP*sole)
	if self.Smoking and not walker.footDebris then
		local knee = solveLeg(center+UP*369,point)
		effect(raging and {0xF4} or {0x26},knee)
	end
	if i<4 then self:Lift(i+1)
	elseif self.AfterStep then self:Enter(self.AfterStep)
	else self:PlanStride() end
end

function ENT:ShouldFlick()
	local n = self:GetNWInt("PikminBossStuck",0)
	if n==0 or not cvars.Bool("pik_shakeoff",true) then return false end
	if raging then return self.Hits > (n<50 and 70 or n<60 and 80 or n<70 and 90 or 100) end
	return self.Hits > (n<10 and 5 or n<30 and 20 or 30)
end

-- The sphere descends into throwing range during wait. Keep the hull and
-- attached Pikmin on the orb even when the feet move independently.
function ENT:UpdateOrb()
	local id = self:LookupAttachment("orb")
	local orb = id and id>0 and self:GetAttachment(id)
	if not orb then return end
	local offset = orb.Pos-self:GetPos()
	local half = raging and Vector(96,96,96) or Vector(48,48,48)
	self:SetCollisionBounds(offset-half,offset+half)
	for i=1,PikminCount do
		local p = PikminList[i]
		if livePikmin(p,self) then
			if (p.Thrown or p.IsGroundPounding) and p:WorldSpaceCenter():DistToSqr(orb.Pos)<(orbRadius+14)^2 then
				p:StartTouch(self)
			elseif p.Color == 7 and p.GuideToWalker then
				p:GuideToWalker(self,orb.Pos,orbRadius)
			end
		end
	end
	local latched = {}
	local count = 0
	for _,p in ipairs(self:Attackers()) do
		if not self.Latched or not self.Latched[p] then
			local localPos = WorldToLocal(p:WorldSpaceCenter(),angle_zero,orb.Pos,orb.Ang)
			if localPos:IsZero() then localPos = -UP end
			p:SetParent(self,id)
			p:SetLocalPos(localPos:GetNormalized()*orbRadius)
			p:SetLocalAngles((-localPos):Angle())
		end
		latched[p] = true
		count = count+1
	end
	self.Latched = latched
	self:SetNWInt("PikminBossStuck",count)
end

function ENT:Event(name,arg)
	if name == "stomp" then
		if arg == 0 then
			self.PikIgnore = false
			self:SetNotSolid(false)
			self:SetNW2Bool("PikminLifeHidden",false)
		end
		for i=1,4 do
			if arg==0 or arg==i then
				local foot = attachment(self,"leg"..i.."_3")
				local pos = foot and foot.Pos or legPoint(self.Center,self:GetAngles().y,i)
				local floor = ground(Vector(pos.x,pos.y,self.Center.z))
				if floor then self:FootDown(floor) end
			end
		end
	elseif name == "shake" then
		self:Release(true)
		if raging then return end
		self:SetNWString("PikminBossMusicJumpTo","flick")
		self:SetNWInt("PikminBossMusicJump",self:GetNWInt("PikminBossMusicJump",0)+1)
	elseif raging and name == "dead" then
		-- This cue outlasts the model by nearly two seconds.
		sound.Play(cue(name),self:GetPos(),85,100,1)
	elseif name == "dissolve" then
		self:DrawShadow(false)
	else
		self:EmitSound(cue(name),85,arg or 100,1,CHAN_AUTO)
	end
end

function ENT:Animate(dt)
	local state = self.State
	local last = FRAMES[state]
	local old = self.Frame
	self.Frame = math.min(last,old+dt*30)
	self:SetCycle(self.Frame/last)
	for _,event in ipairs(EVENTS[state]) do
		if old<event[1] and self.Frame>=event[1] then self:Event(event[2],event[3]) end
	end
	if self.Frame<last then return end
	if state=="dead" then self:Remove() return end
	if self:Health()<=0 then self:Enter("dead") return end
	if state=="landing" then
		self:PlantFeet()
		self:SetNWString("PikminBossMusicState","intro")
		self:Enter(self:ShouldFlick() and "flick" or "wait")
	elseif state=="wait" and self:ShouldFlick() then
		self:Enter("flick")
	elseif state=="wait" and self.Elapsed<self.Duration then
		self.Frame = 0
		self:SetCycle(0)
	else
		self:Enter("stride")
	end
end

hook.Add("EntityTakeDamage","PikminWalkerDamage_"..CLASS,function(ent,dmg)
	if ent:GetClass() ~= CLASS then return end
	dmg:SetDamageForce(vector_origin)
	if ent.PikIgnore or ent:Health()<=0 then return true end
	if walker.landingDamage and ent.State=="landing" then dmg:ScaleDamage(walker.landingDamage) end
	local p = dmg:GetInflictor()
	if IsValid(p) and p:GetClass()=="pikmin" then
		-- Pikmin detach immediately before TakeDamage on the killing blow.
		if p:GetParent()~=ent and not (p.AttackTarget==ent and ent.Latched and ent.Latched[p]
			and dmg:GetDamage()>=ent:Health()) then return true end
		if dmg:GetDamage()>0 then ent.Hits = ent.Hits+1 end
	end
	if ent.WalkerHit and dmg:GetDamage()>0 then ent:WalkerHit() end
	if dmg:GetDamage()>=ent:Health() then
		ent:SetHealth(0)
		dmg:SetDamage(0)
		return true
	end
end)

function ENT:Think()
	local now = CurTime()
	local dt = math.Clamp(now-self.LastThink,0,0.1)
	self.LastThink = now
	if self.Dying or not AI_OFF:GetBool() then
		self.Elapsed = self.Elapsed+dt
		if self.QuietTime then self.QuietTime = self.QuietTime+dt end
		if self.State=="stay" then
			if self:Woken() then self:Enter("landing") end
		elseif self.State=="stride" then
			self:Step(dt)
		else
			self:Animate(dt)
		end
		if not IsValid(self) then return end
		if not self.PikIgnore and self:Health()>0 then
			self:UpdateOrb()
			if not self.Smoking and self:Health()<HP*0.35 then
				self.Smoking = true
				self:Event("smoke")
			end
		end
		self:SetNW2Float("PikminLifeRatio",math.max(0,self:Health()/HP))
	end
	self:NextThink(now)
	return true
end

function ENT:RunBehaviour()
	while true do coroutine.wait(1) end
end

function ENT:BodyUpdate() end
function ENT:OnKilled() self:SetHealth(0) end
function ENT:OnRemove() self:Release(false) end
