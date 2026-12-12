AddCSLuaFile()

-- Titan Dweevil boss entity. Distances/speeds are scaled 2x to match Source units; state logic runs at 30 Hz.

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_titan_dweevil"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.PikminBoss = true
ENT.Model = "models/pikmin/enemies/titan_dweevil.mdl"
ENT.LifeGaugeHeight = 500
ENT.RenderGroup = RENDERGROUP_OPAQUE

local CLASS = "pikmin_titan_dweevil"
local FX = "titan_dweevil"
local SND = "pikmin/enemies/titan_dweevil/"
local UP = Vector(0,0,1)
local TAU = math.pi*2
local DT = 1/30
local HP = 5000
local WEAPON_HP = 6000
local LEGS = {"rhand","lhand","rfoot","lfoot"}
local LEG_YAW = {-45,45,-135,135}
local UPPER, LOWER = 380, 328     -- leg segment lengths from the bind pose
local HIT_RATE = 30*1.4
local HIT_DURATION = TAU/HIT_RATE
local SOLE = 12                    -- ankle joint height above the ground
local STANCE = 414.6               -- hip-centre to foot distance after landing
local ELEC, FIRE, GAS, WATER = 1,2,3,4
local WEAPONS = {
	{name="elec", model="models/pikmin/treasures/shock_therapist.mdl"},
	{name="fire", model="models/pikmin/treasures/flare_cannon.mdl"},
	{name="gas", model="models/pikmin/treasures/comedy_bomb.mdl", offset=Vector(0,-44,0)},
	{name="water", model="models/pikmin/treasures/monster_pump.mdl"},
}
local LOUIE = "models/pikmin/treasures/louie.mdl"
local LOUIE_BIT = 16

-- Treasure carry weights.
if PikiCarryDict then
	for _,w in ipairs(WEAPONS) do PikiCarryDict[w.model] = {30,40} end
	PikiCarryDict[LOUIE] = {1,5}
end

function ENT:SetupDataTables()
	for i=1,4 do self:NetworkVar("Vector",i-1,"Foot"..i) end
	self:NetworkVar("Vector",4,"Home")
	self:NetworkVar("Int",0,"Held")          -- bit k-1 = weapon k still held, bit 4 = Louie
	self:NetworkVar("Int",1,"Pinch")         -- bit k-1 = weapon k below half health (smoking)
	self:NetworkVar("Int",2,"AttackIndex")   -- 0 none, else ELEC/FIRE/GAS/WATER
	self:NetworkVar("Int",3,"GasArms")       -- non-zero while the gas attack spins
	self:NetworkVar("Bool",0,"Planted")      -- leg IK on (after the landing animation)
	self:NetworkVar("Bool",1,"Walking")      -- walking IK (knees up) instead of blending with the animation
	self:NetworkVar("Bool",2,"Charged")      -- attack glow colors
	self:NetworkVar("Bool",3,"Firing")
	self:NetworkVar("Float",0,"GasAngle")
	self:NetworkVar("Float",1,"FireScale")
	-- Render clock for manually driven sequences. The server owns loop boundaries.
	self:NetworkVar("Float",2,"TitanPoseStart")
	self:NetworkVar("Int",4,"TitanPoseSequence")
	self:NetworkVar("Int",5,"TitanPoseLast")
	self:NetworkVar("Int",6,"TitanPoseLimit")
end

local function attachment(self,name)
	local id = self:LookupAttachment(name)
	return id and id > 0 and self:GetAttachment(id) or nil
end

-- Treasure sockets use Y-up orientation on the otakara joints.
local function treasureTransform(att,k,shake)
	local ang = att.Ang:Up():AngleEx(-att.Ang:Right())
	local pos = att.Pos
	local w = WEAPONS[k]
	if w and w.offset then pos = LocalToWorld(w.offset,angle_zero,att.Pos,att.Ang) end
	if shake and shake ~= 0 then ang:RotateAroundAxis(att.Ang:Right(),math.deg(shake)) end
	return pos,ang
end

-- Leg segment midpoints used for shadows and shock effects.
function ENT:LegPoints(i)
	local kosi = attachment(self,"body")
	local a1,a2,a3 = attachment(self,"leg"..i.."_1"),attachment(self,"leg"..i.."_2"),attachment(self,"leg"..i.."_3")
	if not (kosi and a1 and a2 and a3) then return end
	return {
		[0] = LocalToWorld(Vector(0,-40,0),angle_zero,kosi.Pos,kosi.Ang),
		LocalToWorld(Vector(185,-125,0),angle_zero,a1.Pos,a1.Ang),
		a2.Pos,
		LocalToWorld(Vector(190,-40,0),angle_zero,a2.Pos,a2.Ang),
		a3.Pos,
	}
end

if CLIENT then
	local BONE_SCALES = include("pikmin_titan_dweevil_scales.lua")
	local ELEC_MSG, WATER_MSG = "PikminTitanElec","PikminTitanWater"
	local FRAMES = {appear=210,dead=332,dropitem=90}

	-- Place the knee on the reach circle toward the pole vector.
	local function calcJoint(top,bottom,a,b,pole)
		local d = bottom-top
		local dd = d:LengthSqr()
		if dd < 1e-6 then return top+pole:GetNormalized()*a end
		local s = 0.5/dd*(dd+a*a-b*b)
		local mid = top+d*s
		local r2 = a*a-(d*s):LengthSqr()
		if r2 <= 0 then return mid end
		local out = d:Cross(pole:Cross(d))
		local o2 = out:LengthSqr()
		if o2 == 0 then return mid end
		return mid+out*math.sqrt(r2/o2)
	end

	local function orient(m,x,oldY,tSep)
		x:Normalize()
		local y,z
		if tSep then
			y = tSep:Cross(x) y:Normalize()
			z = x:Cross(y)
		else
			z = x:Cross(oldY) z:Normalize()
			y = z:Cross(x)
		end
		m:SetForward(x) m:SetRight(-y) m:SetUp(z)
		return z
	end

	-- Keep planted feet on their networked targets while the animation moves only the body.
	function ENT:PoseLegs()
		if not self:GetPlanted() then return end
		-- The bare walk and idle share a clip. Use the same knee plane across both.
		local walking = self:GetWalking() or self:GetSequenceName(self:GetSequence()) == "wait2"
		for i=1,4 do
			local ids = self.LegBones[i]
			if not ids then
				ids = {}
				for j=1,3 do ids[j] = self:LookupBone(LEGS[i]..j.."jnt") if not ids[j] then return end end
				self.LegBones[i] = ids
			end
			local foot = self["GetFoot"..i](self)
			local m1,m2,m3 = self:GetBoneMatrix(ids[1]),self:GetBoneMatrix(ids[2]),self:GetBoneMatrix(ids[3])
			if foot:IsZero() or not (m1 and m2 and m3) then continue end
			local top = m1:GetTranslation()
			local flat = Vector(foot.x-top.x,foot.y-top.y,0)
			flat:Normalize()
			local pole = walking and flat+UP*100 or m1:GetForward()
			local knee = calcJoint(top,foot,UPPER,LOWER,pole)
			local tSep = walking and UP:Cross(flat) or nil
			orient(m1,knee-top,-m1:GetRight(),tSep)
			local z2 = orient(m2,foot-knee,-m2:GetRight(),tSep)
			m2:SetTranslation(knee)
			m3:SetTranslation(foot)
			if walking then
				m3:SetForward(flat) m3:SetRight(UP) m3:SetUp(z2)
			end
			self:SetBoneMatrix(ids[1],m1)
			self:SetBoneMatrix(ids[2],m2)
			self:SetBoneMatrix(ids[3],m3)
		end
	end

	local scaleVec = Vector(1,1,1)
	local function sampleScale(keys,frame)
		if frame <= keys[1][1] then local k = keys[1] return k[2],k[3],k[4] end
		for i=2,#keys do
			local b = keys[i]
			if frame <= b[1] then
				local a = keys[i-1]
				local t = (frame-a[1])/math.max(b[1]-a[1],1e-6)
				return a[2]+(b[2]-a[2])*t,a[3]+(b[3]-a[3])*t,a[4]+(b[4]-a[4])*t
			end
		end
		local k = keys[#keys]
		return k[2],k[3],k[4]
	end

	-- Each bone scales independently after posing.
	function ENT:ApplyBoneScales()
		local seq = self:GetSequence()
		if seq ~= self.ScaleSeq then
			self.ScaleSeq = seq
			-- wait2 already moves the hips. Scaling the solved segments here
			-- stretches their meshes away from the planted joints every second.
			local name = self:GetSequenceName(seq)
			self.ScaleData = name ~= "wait2" and BONE_SCALES[name] or nil
		end
		local data = self.ScaleData
		if not data then return end
		local frame = math.Clamp(self:GetCycle(),0,1)*(data.frames-1)
		for bone,keys in pairs(data.bones) do
			local id = self.ScaleIds[bone]
			if id == nil then id = self:LookupBone(bone) or false self.ScaleIds[bone] = id end
			local m = id and self:GetBoneMatrix(id)
			if m then
				scaleVec.x,scaleVec.y,scaleVec.z = sampleScale(keys,frame)
				m:Scale(scaleVec)
				self:SetBoneMatrix(id,m)
			end
		end
	end

	function ENT:Initialize()
		self.LegBones,self.ScaleIds = {},{}
		self.Body = {30,70,60,255}       -- shell tint and alpha
		self.AlphaTarget = 255
		self.Eye = {{20,60,20},{0,30,0}}  -- current cluster / side eye colours
		self.EyeDark = true
		self.EyeSpeed = {{1,1,1},{1,1,1}}
		self.Weapons = {}
		self.Shells = {}
		self.FXLast = {}
		self.Water = {}
		self:SetRenderBounds(Vector(-750,-750,-600),Vector(750,750,750))
		self:AddCallback("BuildBonePositions",function(ent)
			ent:PoseLegs()
			ent:ApplyBoneScales()
		end)
		local idx = self:EntIndex()
		self.ShellMat = CreateMaterial("titan_shell_"..idx,"VertexLitGeneric",{
			["$basetexture"]="models/pikmin/enemies/titan_dweevil/shell", ["$alphatest"]=1,
			["$alphatestreference"]=0, ["$nocull"]=1, ["$envmap"]="env_cubemap",
			["$envmaptint"]="[0.17 0.17 0.17]", ["$color2"]="[0.235 0.549 0.471]"})
		self.EyeMats = {
			CreateMaterial("titan_eye1_"..idx,"UnlitGeneric",{["$basetexture"]="models/pikmin/enemies/titan_dweevil/white"}),
			CreateMaterial("titan_eye2_"..idx,"UnlitGeneric",{["$basetexture"]="models/pikmin/enemies/titan_dweevil/white"}),
		}
		-- Lift the shadowed side of the orange skin while retaining directional shading.
		self.UnderMat = CreateMaterial("titan_underskin","VertexLitGeneric",{
			["$basetexture"]="models/pikmin/enemies/titan_dweevil/underskin",
			["$halflambert"]=1, ["$nocull"]=1, ["$color2"]="[1.6 1.6 1.6]",
			["$envmap"]="env_cubemap", ["$envmaptint"]="[0.17 0.17 0.17]"})
		for i,path in ipairs(self:GetMaterials()) do
			local name = string.GetFileFromFilename(path)
			if name == "mat_body" then self.BodyIndex = i-1
			elseif name == "mat_eye1" then self.Eye1Index = i-1
			elseif name == "mat_eye2" then self.Eye2Index = i-1 end
		end
	end

	-- Target material colors for the current state.
	local CHARGED = {
		[ELEC] = {{150,130,20},{{30,30,0},{255,180,70}},{{60,60,30},{255,150,80}}},
		[FIRE] = {{160,50,20},{{60,20,20},{255,100,100}},{{80,60,45},{255,150,120}}},
		[GAS] = {{90,5,120},{{30,0,30},{220,68,160}},{{40,20,80},{120,20,200}}},
		[WATER] = {{40,100,180},{{40,80,70},{120,255,180}},{{20,20,60},{120,150,255}}},
	}
	local ARMED = {{30,70,60},{{20,60,20},{120,255,90}},{{0,30,0},{90,180,160}}}
	local NAKED = {{30,70,60},{{10,100,255},{255,180,64}},{{60,230,30},{100,30,200}}}

	function ENT:MaterialTargets()
		-- The last tool may detach while its attack is still winding down.
		if self:GetHeld()%16 == 0 then return NAKED,false end
		local charged = self:GetCharged() and CHARGED[self:GetAttackIndex()]
		if charged then return charged,true end
		return ARMED,false
	end

	local function approach(cur,target,speed)
		if cur < target then return math.min(cur+speed,target) end
		return math.max(cur-speed,target)
	end

	function ENT:EyeSpeeds(targets,fast)
		local time = fast and 10 or 30
		local which = self.EyeDark and 1 or 2
		for e=1,2 do
			for c=1,3 do
				local diff = math.abs(targets[e+1][which][c]-self.Eye[e][c])
				local range = math.abs(targets[e+1][2][c]-targets[e+1][1][c])
				self.EyeSpeed[e][c] = math.max(diff,range,1)/time
			end
		end
	end

	-- Step material colors at 30 Hz.
	function ENT:UpdateMaterials()
		local now = CurTime()
		self.MatTime = self.MatTime or now
		local steps = math.min(math.floor((now-self.MatTime)*30),15)
		if steps <= 0 then return end
		self.MatTime = self.MatTime+steps/30
		local targets,fast = self:MaterialTargets()
		if targets ~= self.MatTargets then
			self.MatTargets = targets
			if not fast then
				local alpha = self:GetHeld()%16 ~= 0 and 255 or 0
				if alpha == 0 and self.AlphaTarget == 255 and self.Body[4] >= 255 then self:ShellFX() end
				self.AlphaTarget = alpha
			end
			self:EyeSpeeds(targets,fast)
		end
		for _=1,steps do
			for c=1,3 do self.Body[c] = approach(self.Body[c],targets[1][c],5) end
			self.Body[4] = approach(self.Body[4],self.AlphaTarget,5)
			local which = self.EyeDark and 1 or 2
			local done = true
			for e=1,2 do
				for c=1,3 do
					local goal = targets[e+1][which][c]
					self.Eye[e][c] = approach(self.Eye[e][c],goal,self.EyeSpeed[e][c])
					if math.abs(self.Eye[e][c]-goal) > 0.01 then done = false end
				end
			end
			if done then
				self.EyeDark = not self.EyeDark
				self:EyeSpeeds(targets,fast)
			end
		end
	end

	local function vec255(c,k) return Vector(c[1]*k/255,c[2]*k/255,c[3]*k/255) end

	-- Source can interpolate a networked cycle backwards when the server
	-- rewinds a partial loop. Sample the current pass directly, including
	-- fractional frames, before either effects or drawing read attachments.
	function ENT:SamplePose()
		-- Existing instances can still have the old datatable after Lua refresh.
		if not self.GetTitanPoseLast then return end
		local last = self:GetTitanPoseLast()
		if not last or last <= 0 or self:GetTitanPoseSequence() ~= self:GetSequence() then return end
		local frame = (CurTime()-self:GetTitanPoseStart())/DT
		local cycle = math.Clamp(frame,0,self:GetTitanPoseLimit())/last
		if math.abs(self:GetCycle()-cycle) > 0.00001 then
			self:SetCycle(cycle)
			self:InvalidateBoneCache()
		end
	end

	function ENT:DrawWeapons()
		local held = self:GetHeld()
		for k=1,5 do
			local bit = k == 5 and LOUIE_BIT or 2^(k-1)
			if bit and math.floor(held/bit)%2 == 1 then
				local csm = self.Weapons[k]
				if not IsValid(csm) then
					csm = ClientsideModel(k == 5 and LOUIE or WEAPONS[k].model)
					if not IsValid(csm) then continue end
					csm:SetNoDraw(true)
					self.Weapons[k] = csm
				end
				local att = attachment(self,k == 5 and "loozy" or WEAPONS[k].name)
				if att then
					-- Hit treasures wobble around their local Y axis.
					local shake = 0
					local hit = self:GetNW2Float("TitanShake"..k,-1)
					local age = CurTime()-hit
					if hit > 0 and age > 0 and age < HIT_DURATION then
						-- Ease in and out at rest, including on consecutive hits.
						local t = age*HIT_RATE
						shake = 0.09*math.sin(t)*math.sin(t*0.5)
					end
					local pos,ang = treasureTransform(att,k,shake)
					csm:SetPos(pos)
					csm:SetAngles(ang)
					csm:InvalidateBoneCache()
					csm:SetupBones()
					csm:DrawModel()
				end
			end
		end
	end

	function ENT:Draw()
		self:SamplePose()
		self:UpdateMaterials()
		local body = self.Body
		self.ShellMat:SetVector("$color2",vec255(body,2))
		self.ShellMat:SetFloat("$alphatestreference",1-body[4]/255)
		self.EyeMats[1]:SetVector("$color2",vec255(self.Eye[1],1))
		self.EyeMats[2]:SetVector("$color2",vec255(self.Eye[2],1))
		if self.Eye1Index then render.MaterialOverrideByIndex(self.Eye1Index,self.EyeMats[1]) end
		if self.Eye2Index then render.MaterialOverrideByIndex(self.Eye2Index,self.EyeMats[2]) end
		if self.BodyIndex then
			-- Shell over under-skin, cut by the sand-noise mask against the shell alpha.
			if body[4] < 255 then
				render.MaterialOverrideByIndex(self.BodyIndex,self.UnderMat)
				self:DrawModel()
			end
			if body[4] > 0 then
				render.MaterialOverrideByIndex(self.BodyIndex,self.ShellMat)
				self:DrawModel()
			end
		else
			self:DrawModel()
		end
		render.MaterialOverrideByIndex()
		self:DrawWeapons()
	end

	---------------------------------------------------------------- effects
	local function create(self,id,pos,opts)
		if not PikminJPA then return end
		return PikminJPA.Create(FX,id,pos or self:GetPos(),opts)
	end

	local function toGame(v) return Vector(v.y,v.z,v.x) end

	-- Stretch effect along the segment between two moving points (`axis` = "y" or "z").
	local function stretch(self,id,points,base,axis,maxFrame)
		local em = create(self,id,self:GetPos(),{ent=self,maxFrame=maxFrame})
		if not em then return end
		local volume = getmetatable(em).__index.Volume
		em.UpdateFollow = function(e)
			if not IsValid(self) then return false end
			local a,b = points()
			if not (a and b) then return true end
			e.center = (a+b)*0.5
			local long = b-a
			local dist = long:Length()
			if dist < 1e-3 then long = UP else long:Mul(1/dist) end
			local side = long:Cross(UP)
			if side:LengthSqr() < 1e-6 then side = Vector(1,0,0) end
			side:Normalize()
			e.long,e.side,e.third,e.stretch = long,side,long:Cross(side),dist/(base*2)
			return true
		end
		em.Volume = function(e,dyn,size,sweep,minRad)
			local p,omni,ax = volume(e,dyn,size,sweep,minRad)
			if not e.long then return p,omni,ax end
			local function map(v,scale)
				local along = axis == "y" and v.y or v.z
				local other = axis == "y" and v.z or v.y
				return toGame(e.long*(along*scale)+e.side*v.x+e.third*other)
			end
			return map(p,e.stretch),map(omni,1),map(ax,1)
		end
		em:UpdateFollow()
		return em
	end

	local function legSegment(self,i,a,b)
		return function()
			local pts = self:LegPoints(i)
			if pts then return pts[a],pts[b] end
		end
	end

	-- Emitters riding a joint matrix: position plus the emitter direction rotated into the joint frame.
	local function chaseMtx(self,id,att,opts)
		opts = opts or {}
		local attId = self:LookupAttachment(att)
		local em = create(self,id,self:GetPos(),{ent=self,attachment=attId,maxFrame=opts.maxFrame,scale=opts.scale})
		if not em then return end
		local d = em.def.dynamics.dir
		local local_ = Vector(d[1],d[2],d[3])
		if local_:LengthSqr() < 1e-9 then return em end
		local_:Normalize()
		local base = getmetatable(em).__index.UpdateFollow
		em.UpdateFollow = function(e)
			if not base(e) then return false end
			local a = IsValid(self) and attId and attId > 0 and self:GetAttachment(attId)
			if a then
				-- joint local (game x,y,z) -> world through the joint axes
				local w = a.Ang:Forward()*local_.x - a.Ang:Right()*local_.y + a.Ang:Up()*local_.z
				e.gameDir = toGame(w):GetNormalized()
			end
			return true
		end
		em:UpdateFollow()
		return em
	end

	function ENT:LegSet(id,segments,base,maxFrame,list)
		for i=1,4 do
			for _,s in ipairs(segments) do
				local em = stretch(self,id,legSegment(self,i,s[1],s[2]),base,"y",maxFrame)
				if em and list then list[#list+1] = em end
			end
		end
	end

	function ENT:ShellFX()
		chaseMtx(self,0x277,"body")
		self:LegSet(0x278,{{0,1},{1,2},{2,3},{3,4}},100)
	end

	local START_LEG = {[0]=2,[30]=3,[60]=1,[90]=4}
	local DEAD_LEG = {[125]=0,[150]=1,[175]=2,[200]=3}
	local BOMB_LEG = {[290]=0,[295]=1,[300]=2,[305]=3}

	function ENT:FrameFX(seq,frame)
		if seq == "appear" then
			if frame == 0 then
				chaseMtx(self,0x269,"body")
				for k=1,4 do
					if math.floor(self:GetHeld()/2^(k-1))%2 == 1 then chaseMtx(self,0x26B,WEAPONS[k].name) end
				end
				create(self,0x26C,self:GetPos())
			end
			local leg = START_LEG[frame]
			if leg then
				for j=0,2 do stretch(self,0x26A,legSegment(self,leg,j,j+1),100,"y") end
			end
		elseif seq == "dead" then
			self.DeadFX = self.DeadFX or {legs={}}
			local d = self.DeadFX
			if frame == 60 then d.mouth = chaseMtx(self,0x263,"head") end
			if frame == 100 then
				d.body = {}
				for _,id in ipairs({0x264,0x265,0x27D}) do d.body[#d.body+1] = chaseMtx(self,id,"body") end
			end
			local idx = DEAD_LEG[frame]
			if idx then
				d.legs[idx] = {}
				for i=1,4 do
					for _,id in ipairs({0x266,0x267,0x27E}) do
						local em = stretch(self,id,legSegment(self,i,idx,idx+1),100,"y")
						if em then table.insert(d.legs[idx],em) end
					end
				end
			end
			idx = BOMB_LEG[frame]
			if idx then
				for i=1,4 do stretch(self,0x262,legSegment(self,i,idx,idx+1),100,"y") end
				for _,em in ipairs(d.legs[idx] or {}) do em:Stop() end
				if idx == 2 and d.mouth then d.mouth:Stop() end
			end
			if frame == 320 then
				local kosi = attachment(self,"body")
				if kosi then create(self,0x261,kosi.Pos) end
				for _,em in ipairs(d.body or {}) do em:Stop() end
			end
		end
	end

	function ENT:EventFX()
		local seq = self:GetSequenceName(self:GetSequence())
		local frames = FRAMES[seq]
		if not frames then self.FXSeq = nil return end
		local frame = math.floor(self:GetCycle()*(frames-1)+0.5)
		if self.FXSeq ~= seq then self.FXSeq,self.FXFrame = seq,-1 end
		for f=self.FXFrame+1,frame do self:FrameFX(seq,f) end
		self.FXFrame = math.max(self.FXFrame,frame)
	end

	function ENT:StopList(list)
		for _,em in pairs(list or {}) do if em then em:Stop() end end
	end

	function ENT:AttackFX()
		-- Flare Cannon flame stream
		if self:GetFiring() then
			if not self.FireFX then
				self.FireFX = {}
				for _,id in ipairs({0x10C,0x10D,0x10E,0x10F,0x110,0x257}) do
					self.FireFX[#self.FireFX+1] = chaseMtx(self,id,"fire_eff",{scale=self:GetFireScale()})
				end
			end
		elseif self.FireFX then
			self:StopList(self.FireFX) self.FireFX = nil
		end
		-- Comedy Bomb gas jets spinning around the nozzle
		local arms = self:GetGasArms()
		if arms > 0 then
			if not self.GasFX then
				self.GasFX = {}
				for k=1,arms do
					for _,id in ipairs({0x113,0x114}) do
						local em = create(self,id,self:GetPos(),{ent=self})
						if em then
							local volume = getmetatable(em).__index.Volume
							local baseDir = em.gameDir
							em.UpdateFollow = function(e)
								if not IsValid(self) then return false end
								local a = attachment(self,"gas_eff")
								if a then e.center = a.Pos-UP*30 end
								e.yaw = self:GetGasAngle()+(k-1)*TAU/arms
								local c,s = math.cos(e.yaw),math.sin(e.yaw)
								e.gameDir = Vector(baseDir.x*c+baseDir.z*s,baseDir.y,-baseDir.x*s+baseDir.z*c)
								return true
							end
							em.Volume = function(e,...)
								local p,o,ax = volume(e,...)
								local c,s = math.cos(e.yaw or 0),math.sin(e.yaw or 0)
								local function rot(v) return Vector(v.x*c+v.z*s,v.y,-v.x*s+v.z*c) end
								return rot(p),rot(o),rot(ax)
							end
							em:UpdateFollow()
							self.GasFX[#self.GasFX+1] = em
						end
					end
				end
			end
		elseif self.GasFX then
			self:StopList(self.GasFX) self.GasFX = nil
		end
		-- Monster Pump shots
		for id,shot in pairs(self.Water) do
			local t = CurTime()-shot.born
			if t > 4 then
				self:StopList(shot.fx) self.Water[id] = nil
			end
		end
		-- Shock Therapist: leg sparks while the attack runs
		if self:GetAttackIndex() == ELEC and self.Elec then
			if not self.ElecLegFX then
				self.ElecLegFX = {}
				self:LegSet(0x10B,{{1,2},{2,3},{3,4}},100,nil,self.ElecLegFX)
			end
		elseif self.ElecLegFX then
			self:StopList(self.ElecLegFX) self.ElecLegFX = nil
		end
	end

	function ENT:PinchFX()
		local pinch = self:GetPinch()
		self.Smoke = self.Smoke or {}
		for k=1,4 do
			local on = math.floor(pinch/2^(k-1))%2 == 1 and math.floor(self:GetHeld()/2^(k-1))%2 == 1
			if on and not self.Smoke[k] then
				self.Smoke[k] = create(self,0x27,self:GetPos(),{ent=self,attachment=WEAPONS[k].name})
			elseif not on and self.Smoke[k] then
				self.Smoke[k]:Stop() self.Smoke[k] = nil
			end
		end
	end

	function ENT:Think()
		self:SamplePose()
		if PikminJPA and not self.Shine then
			-- Ambient fireflies over the arena during the fight
			local home = self:GetHome()
			self.Shine = create(self,0x280,home and not home:IsZero() and home or self:GetPos())
		end
		if PikminJPA then
			self:EventFX()
			self:AttackFX()
			self:PinchFX()
		end
		self:SetNextClientThink(CurTime())
		return true
	end

	function ENT:OnRemove()
		for _,csm in pairs(self.Weapons) do if IsValid(csm) then csm:Remove() end end
		if self.Shine then self.Shine:Stop() end
		self:StopList(self.FireFX) self:StopList(self.GasFX) self:StopList(self.ElecLegFX)
		self:StopList(self.Smoke)
		for _,shot in pairs(self.Water) do self:StopList(shot.fx) end
		if self.Elec then self:StopElec() end
	end

	-- Water shots: ballistic, simulated here from the launch the server sends.
	net.Receive(WATER_MSG,function()
		local ent = net.ReadEntity()
		local pos,vel = net.ReadVector(),net.ReadVector()
		if not IsValid(ent) or not PikminJPA then return end
		local shot = {pos=pos,vel=vel,born=CurTime(),last=CurTime(),fx={}}
		ent.WaterSerial = (ent.WaterSerial or 0)+1
		ent.Water[ent.WaterSerial] = shot
		local function follow(e)
			if not IsValid(ent) then return false end
			local now = CurTime()
			local dt = math.min(now-shot.last,0.1)
			shot.last = now
			if not shot.landed and dt > 0 then
				local next = shot.pos+shot.vel*dt
				local tr = util.TraceLine({start=shot.pos,endpos=next,mask=MASK_SOLID_BRUSHONLY})
				if tr.Hit then
					shot.pos = tr.HitPos shot.landed = true
					for _,em in ipairs(shot.fx) do em:Stop() end
				else
					shot.pos = next
					shot.vel.z = shot.vel.z-1200*dt
				end
			end
			e.center = shot.pos
			return true
		end
		for _,id in ipairs({0x117,0x118,0x119,0x11A}) do
			local em = create(ent,id,pos,{ent=ent})
			if em then em.UpdateFollow = follow shot.fx[#shot.fx+1] = em end
		end
		for _,id in ipairs({0x11F,0x120}) do chaseMtx(ent,id,"water_eff",{maxFrame=2}) end
	end)

	-- Shock Therapist nodes: positions stream from the server; links spread one by one.
	function ENT:StopElec()
		local e = self.Elec
		for _,n in pairs(e.nodes) do self:StopList(n.fx) end
		self:StopList(e.links)
		self:StopList(e.core)
		self.Elec = nil
	end

	net.Receive(ELEC_MSG,function()
		local ent = net.ReadEntity()
		local count = net.ReadUInt(5)
		if not IsValid(ent) then return end
		if count == 0 then
			if ent.Elec then
				for i,n in pairs(ent.Elec.nodes) do
					if i > 1 then create(ent,0x249,n.pos) end
				end
				ent:StopElec()
			end
			return
		end
		local links = net.ReadUInt(5)
		local e = ent.Elec
		if not e then
			e = {nodes={},links={},linked=0,core={}}
			ent.Elec = e
			e.core[1] = create(ent,0x24F,ent:GetPos(),{ent=ent})
			if e.core[1] then e.core[1].UpdateFollow = function(em)
				if not IsValid(ent) or not e.nodes[1] then return IsValid(ent) end
				em.center = e.nodes[1].pos return true end end
		end
		for i=1,count do
			local pos = net.ReadVector()
			local n = e.nodes[i]
			if not n then
				n = {pos=pos,fx={}}
				e.nodes[i] = n
				if i > 1 then
					local em = create(ent,0x248,pos,{ent=ent})
					if em then em.UpdateFollow = function(x) x.center = n.pos return IsValid(ent) end n.fx[1] = em end
				end
			end
			n.goal = pos
			n.pos = pos
		end
		if links > 0 and e.linked == 0 and e.core[1] then
			e.core[1]:Stop()
			for _,id in ipairs({0x250,0x251}) do
				local em = create(ent,id,ent:GetPos(),{ent=ent})
				if em then em.UpdateFollow = function(x) x.center = e.nodes[1].pos return IsValid(ent) end e.core[#e.core+1] = em end
			end
		end
		for l=e.linked+1,links do
			local a,b = e.nodes[l],e.nodes[l+1]
			if a and b then
				for _,id in ipairs({0x24A,0x24B}) do
					local em = create(ent,id,a.pos,{ent=ent})
					if em then em.UpdateFollow = function(x) x.center = a.pos return IsValid(ent) end a.fx[#a.fx+1] = em end
				end
				for _,id in ipairs({0x108,0x109,0x10A}) do
					local em = stretch(ent,id,function() return a.pos,b.pos end,300,"z")
					if em then e.links[#e.links+1] = em end
				end
			end
		end
		e.linked = math.max(e.linked,links)
	end)

	-- Bubbled Pikmin (water panic) wear a bubble.
	local bubbleMat = CreateMaterial("titan_bubble","UnlitGeneric",{
		["$basetexture"]="effects/pikmin/jpa/ip2_mizutama1_ia",["$translucent"]=1,
		["$vertexcolor"]=1,["$vertexalpha"]=1,["$nocull"]=1})
	hook.Add("PostDrawTranslucentRenderables","PikminTitanBubbles",function(depth,sky,sky3d)
		if depth or sky or sky3d or not PikminList then return end
		local any = false
		for i=1,PikminCount or 0 do
			local p = PikminList[i]
			if IsValid(p) and p:GetNW2Bool("PikminBubble",false) then
				if not any then render.SetMaterial(bubbleMat) any = true end
				render.DrawSprite(p:WorldSpaceCenter(),34,34,Color(170,210,255,200))
			end
		end
	end)
	return
end

---------------------------------------------------------------- server
AddCSLuaFile("pikmin_titan_dweevil_scales.lua")
util.AddNetworkString("PikminTitanElec")
util.AddNetworkString("PikminTitanWater")

local AI_OFF, IGNORE = GetConVar("ai_disabled"), GetConVar("ai_ignoreplayers")
for _,name in ipairs({"rumble","appear","appear2","walk","raise","wait","flick","preattack","attackend","wait2",
	"dropitem","naked","dead","bubble","steam","bomb","shell","fire_root","fire_body","fire_tail","water_ground",
	"water_shot","gas_spout","gas_spray1","gas_spray2","gas_spray3","gas_spray4","elec_sustain","elec_spark",
	"elec_bound","elec_break","water"}) do
	util.PrecacheSound(SND..name..".wav")
end
for _,w in ipairs(WEAPONS) do util.PrecacheModel(w.model) end
util.PrecacheModel(LOUIE)

-- Animation table: frame counts, loop markers, state events, and sound cues.
local ANIM = {
	stay={seq="stay",frames=2},
	appear={frames=210,ev={[26]=2,[30]=3,[50]=4,[60]=5,[82]=6,[90]=7,[100]=8,[115]=9,[191]=10},
		se={[1]={"rumble",26,130},[110]={"appear"}}},
	appear2={frames=18,se={[2]={"appear2",78}}},
	wait1={frames=90,loop={0,89},se={[1]={"wait"}}},
	wait2={frames=30,loop={0,29},ev={[0]=0}},
	walk2={seq="wait2",frames=30},
	move1={frames=90},
	flick={frames=90,ev={[35]=2},se={[1]={"flick"}}},
	dropitem={frames=90,se={[1]={"naked"}}},
	dead={frames=332,ev={[60]=2,[100]=3,[290]=8,[295]=9,[300]=10,[305]=11,[320]=100},
		se={[1]={"dead"},[60]={"bubble"},[100]={"steam",100,300},[290]={"bomb",133},[295]={"bomb",131},
			[300]={"bomb",145},[305]={"bomb",130},[320]={"bomb",84}}},
}
for _,x in ipairs({"e","f","g","w"}) do
	ANIM["preattack"..x] = {frames=89,loop={68,82},ev=x == "f" and {[20]=2,[85]=3} or {[20]=2},se={[1]={"preattack"}}}
	ANIM["attackend"..x] = {frames=61,se={[1]={"attackend"}}}
end
for _,x in ipairs({"fr","fl","fb"}) do
	ANIM["preattack"..x] = {frames=4}
	ANIM["attackend"..x] = {frames=61,se={[1]={"attackend"}}}
end
local ATTACK_END = {e=39,f=119,fr=119,fl=119,fb=119,g=79,w=29}
for x,last in pairs(ATTACK_END) do ANIM["attack"..x] = {frames=last+1,loop={0,last},ev={[1]=2}} end
local SUFFIX = {"e","f","g","w"}

local function livePikmin(p,self)
	return IsValid(p) and not p.Dead and not p.IsHeldForThrow and not p:GetCrushed() and not p:GetBuried()
end
local function captain(p) return not IGNORE:GetBool() and p:Alive() and not p:GetNWBool("ispikmin") end
local function flat(v) return Vector(v.x,v.y,0) end

local function ground(pos)
	local tr = util.TraceLine({start=pos+UP*200,endpos=pos-UP*600,mask=MASK_SOLID_BRUSHONLY})
	if tr.Hit and not tr.StartSolid then return tr.HitPos.z end
	return pos.z
end

local function wet(pos)
	return bit.band(util.PointContents(pos+UP*3),CONTENTS_WATER) ~= 0
end

local function effect(ids,pos,dir,maxFrame)
	if PikminJPA then PikminJPA.Play(FX,ids,pos,1,dir,maxFrame) end
end

function ENT:Cue(name,pitch)
	self:EmitSound(SND..name..".wav",90,pitch or 100,1,CHAN_AUTO)
end

function ENT:Loop(name,pitch)
	local patch = self.Loops[name]
	if not pitch then
		if patch then patch:Stop() self.Loops[name] = nil end
	elseif not patch then
		patch = CreateSound(self,SND..name..".wav")
		if patch then
			self.Loops[name] = patch
			patch:SetSoundLevel(90)
			patch:PlayEx(1,pitch)
		end
	end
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
	self:SetCollisionBounds(Vector(-120,-120,150),Vector(120,120,420))
	self:SetSurroundingBounds(Vector(-700,-700,-600),Vector(700,700,700))
	self:SetNotSolid(true)
	self:DrawShadow(false)
	self.PikIgnore = true
	self.Loops = {}
	self.Home = self:GetPos()
	self:SetHome(self.Home)
	self.Face = self:GetAngles().y
	self.Center = self.Home
	self.Trace, self.TraceVel = self.Home, Vector()
	self.Target = self.Home
	self.Hits = 0
	self.LimitTimer = 0
	self.Acc = 0
	self.LastThink = CurTime()
	self.Treasure = {}
	for k=1,4 do self.Treasure[k] = WEAPON_HP end
	self.Louie = true
	self:SetHeld(15+LOUIE_BIT)
	self.Legs = {}
	self.Atk = {fire={},gas={},water={},started=false}
	self:SetNWBool("PikminBossActive",true)
	self:SetNWBool("PikminBossDefeated",false)
	self:SetNWString("PikminBossMusicState","")
	self:SetNW2Bool("PikminLifeHidden",true)
	self:SetNW2Float("PikminLifeRatio",1)
	self:Enter("stay")
	self:SyncPose(CurTime(),false)
end

---------------------------------------------------------------- animation
function ENT:Play(name)
	local a = ANIM[name]
	self.Anim,self.AnimDef,self.Frame,self.Finishing,self.Ended = name,a,0,false,false
	local seq = self:LookupSequence(a.seq or name)
	-- Rewind the shared bare pose without starting another Source blend.
	if (a.seq or name) ~= "wait2" or self.SequenceID ~= seq then
		self:ResetSequence(seq)
		self:ResetSequenceInfo()
	end
	self.SequenceID = seq
	self.PoseStart = nil
	self:SetPlaybackRate(0)
	self:SetCycle(0)
	self:AnimEvents(0)
end

-- Publish a time origin once per animation pass, not a new timestamp
-- every tick. Keep discrete AI, damage and animation events at 30 Hz.
function ENT:SyncPose(now,running)
	if not self.GetTitanPoseLast or not self.SequenceID then return end
	local a = self.AnimDef
	local last = a.frames-1
	local limit = a.loop and not self.Finishing and a.loop[2] or last
	if not running or self.Anim == "stay" then limit = self.Frame end
	local start = now-self.Frame*DT-self.Acc
	if not self.PoseStart or math.abs(start-self.PoseStart) > DT*0.5 then
		self.PoseStart = start
		self:SetTitanPoseStart(start)
	end
	if self:GetTitanPoseSequence() ~= self.SequenceID then self:SetTitanPoseSequence(self.SequenceID) end
	if self:GetTitanPoseLast() ~= last then self:SetTitanPoseLast(last) end
	if self:GetTitanPoseLimit() ~= limit then self:SetTitanPoseLimit(limit) end
end

function ENT:AnimEvents(f)
	local a = self.AnimDef
	local cue = a.se and a.se[f]
	if cue then
		if cue[3] then
			self:Loop(cue[1],cue[2] or 100)
			self.LoopStop = {cue[1],cue[3],self.Anim}
		else
			self:Cue(cue[1],cue[2])
		end
	end
	local stop = self.LoopStop
	if stop and stop[3] == self.Anim and f >= stop[2] then self:Loop(stop[1]) self.LoopStop = nil end
	local ev = a.ev and a.ev[f]
	if ev then self:OnKey(ev) end
end

-- One 30 Hz animation frame: loop between markers until finishMotion, then play to the end.
function ENT:AdvanceAnim()
	local a = self.AnimDef
	if self.Anim == "stay" then return end
	local looping = a.loop and not self.Finishing
	local f
	if looping and self.Frame >= a.loop[2] then f = a.loop[1]
	else f = math.min(self.Frame+1,a.frames-1) end
	local moved = f ~= self.Frame
	self.Frame = f
	self:SetCycle(f/(a.frames-1))
	if moved then self:AnimEvents(f) end
	if self.AnimDef == a and not looping and f >= a.frames-1 and not self.Ended then
		self.Ended = true
		self:OnEnd()
	end
end

---------------------------------------------------------------- treasures
function ENT:HeldCount()
	local n = 0
	for k=1,4 do if self.Treasure[k] then n = n+1 end end
	return n
end
function ENT:Armed() return self:HeldCount() > 0 end

function ENT:UpdateHeld()
	local bits,pinch = self.Louie and LOUIE_BIT or 0,0
	for k=1,4 do
		if self.Treasure[k] then
			bits = bits+2^(k-1)
			if self.Treasure[k] < 3000 then pinch = pinch+2^(k-1) end
		end
	end
	self:SetHeld(bits)
	self:SetPinch(pinch)
end

function ENT:DamageTreasure(k,amount)
	local hp = self.Treasure[k]
	if not hp then return end
	self.Treasure[k] = math.max(0,hp-amount)
	-- Wait for the current wobble to finish before starting a new one, though hits still deal full damage.
	local now = CurTime()
	self.LastWobble = self.LastWobble or {}
	if amount > 0 and now-(self.LastWobble[k] or -math.huge) >= HIT_DURATION then
		self.LastWobble[k] = now
		self:SetNW2Float("TitanShake"..k,now)
	end
	self:UpdateHeld()
end

local function prepareCarry(ent,weight,max)
	local phys = ent:GetPhysicsObject()
	if IsValid(phys) then phys:SetMass(weight*50) phys:Wake() end
	ent.DidWeight = true
	ent:SetNWInt("pikiweight",weight)
	ent:SetNWInt("pikimax",max)
	ent:SetNWBool("iscarry",true)
	ent.IsCarry = true
	duplicator.StoreEntityModifier(ent,"PikminCarry",{iscarry=true,pikiweight=weight,pikimax=max})
end

function ENT:SpawnTreasure(model,att,k,up,weight,max)
	local a = attachment(self,att)
	local pos,ang = self:WorldSpaceCenter(),self:GetAngles()
	if a then pos,ang = treasureTransform(a,k) end
	local prop = ents.Create("prop_physics")
	if not IsValid(prop) then return end
	prop:SetModel(model)
	prop:SetPos(pos)
	prop:SetAngles(ang)
	prop:Spawn()
	prepareCarry(prop,weight,max)
	local phys = prop:GetPhysicsObject()
	if IsValid(phys) then phys:SetVelocity(UP*up) end
	if IsValid(self:GetCreator()) then prop:SetCreator(self:GetCreator()) end
	return prop
end

-- Knock off weapons at zero health and fling attached Pikmin loose.
function ENT:DropTreasures()
	local dropped = false
	for k=1,4 do
		local hp = self.Treasure[k]
		if hp and hp <= 0 then
			local a = attachment(self,WEAPONS[k].name)
			if a then effect({0x268},a.Pos) end
			self:Cue("dropitem")
			for _,p in ipairs(self:Attackers()) do
				if p.TitanPart == k then p:ShakeOff() end
			end
			self.Treasure[k] = nil
			self:SpawnTreasure(WEAPONS[k].model,WEAPONS[k].name,k,200,30,40)
			dropped = true
		end
	end
	if dropped then
		self:UpdateHeld()
		if self.State ~= "dead" then self:JumpMusic("attack") end
	end
end

---------------------------------------------------------------- Pikmin on the Titan
function ENT:Attackers()
	local list = {}
	for _,p in ipairs(self:GetChildren()) do
		if p:GetClass() == "pikmin" and p.Attacking and p.AttackTarget == self then list[#list+1] = p end
	end
	return list
end

function ENT:Shake()
	for _,p in ipairs(self:Attackers()) do p:ShakeOff() end
	self.Hits = 0
end

-- Collision parts Pikmin can stick to: the four weapon spheres (elec/fire/gasi/mizu, radius 25),
-- or tam1/tam2 under the body (radius 30) once every weapon is gone.
function ENT:Parts()
	local parts = {}
	if self:Armed() then
		for k=1,4 do
			if self.Treasure[k] then
				local id = self:LookupAttachment(WEAPONS[k].name)
				local a = id > 0 and self:GetAttachment(id)
				if a then parts[#parts+1] = {k=k,att=id,pos=a.Pos,ang=a.Ang,offset=vector_origin,radius=50,show=62} end
			end
		end
	else
		local id = self:LookupAttachment("body")
		local a = id > 0 and self:GetAttachment(id)
		if a then
			for n,off in ipairs({Vector(0,-70,0),Vector(0,-110,0)}) do
				parts[#parts+1] = {k=4+n,att=id,pos=LocalToWorld(off,angle_zero,a.Pos,a.Ang),ang=a.Ang,offset=off,radius=60,show=66}
			end
		end
	end
	return parts
end

local function nearestPart(parts,c)
	local best,bd
	for _,part in ipairs(parts) do
		local d = c:DistToSqr(part.pos)
		if not bd or d < bd then best,bd = part,d end
	end
	return best,bd
end

function ENT:UpdatePikmin()
	local parts = self:Parts()
	if #parts == 0 then return end
	for i=1,PikminCount do
		local p = PikminList[i]
		if livePikmin(p,self) and (p.Thrown or p.IsGroundPounding or p.Color == 7) and p:GetParent() ~= self then
			local part,d = nearestPart(parts,p:WorldSpaceCenter())
			if (p.Thrown or p.IsGroundPounding) and d < (part.radius+14)^2 then
				p:StartTouch(self)
			elseif p.Color == 7 and p.GuideToWalker then
				p:GuideToWalker(self,part.pos,part.radius)
			end
		end
	end
	local count,latched = 0,{}
	local placed = self.Placed or {}
	for _,p in ipairs(self:Attackers()) do
		latched[p] = true
		if not placed[p] then
			local c = p:WorldSpaceCenter()
			local best = nearestPart(parts,c)
			local dir = WorldToLocal(c,angle_zero,best.pos,best.ang)
			if dir:IsZero() then dir = Vector(0,0,-1) end
			dir:Normalize()
			p:SetParent(self,best.att)
			p:SetLocalPos(best.offset+dir*best.show)
			p:SetLocalAngles((-dir):Angle())
			p.TitanPart,p.TitanOwner = best.k,self
		end
		count = count+1
	end
	self.Placed = latched
	self:SetNWInt("PikminBossStuck",count)
end

-- Shake-off buildup from attached Pikmin.
function ENT:ShouldFlick()
	if not cvars.Bool("pik_shakeoff",true) then return false end
	local n = self:GetNWInt("PikminBossStuck",0)
	local hits = math.floor(self.Hits+0.5)
	if n < 5 then return hits > 6 elseif n < 10 then return hits > 12 elseif n < 20 then return hits > 17 end
	return hits > 22
end

-- Start an attack when targets stay nearby; busy Pikmin nearby speed up the timer 3x.
function ENT:AttackLimit()
	local inc,near = DT,false
	local c = self.Center
	local function check(pos,busy)
		if pos:DistToSqr(c) > 600^2 then return end
		if math.abs(pos.x-c.x) < 450 and math.abs(pos.y-c.y) < 450 then near = true end
		if busy then inc = 3*DT end
	end
	for i=1,PikminCount do
		local p = PikminList[i]
		if livePikmin(p,self) then check(p:GetPos(),p.Attacking and p.AttackTarget ~= self) end
	end
	for _,p in player.Iterator() do if captain(p) then check(p:GetPos(),false) end end
	if self.LimitTimer > 2*self:HeldCount()+4 then return near end
	self.LimitTimer = self.LimitTimer+inc
	return false
end

-- Chase the nearest free Pikmin in territory, or roam around the far side of home.
function ENT:ChooseTarget()
	if flat(self.Center-self.Home):LengthSqr() >= 500^2 then self.Target = self.Home return end
	local best,bd = nil,600^2
	for i=1,PikminCount do
		local p = PikminList[i]
		if livePikmin(p,self) and p:GetParent() ~= self and math.abs(p:GetPos().z-self.Center.z) < 300 then
			local d = flat(p:GetPos()-self.Center):LengthSqr()
			if d < bd then best,bd = p,d end
		end
	end
	if best then self.Target = best:GetPos() return end
	if flat(self.Center-self.Target):LengthSqr() < 50^2 then
		local away = flat(self.Center-self.Home)
		local yaw = (away:LengthSqr() > 1 and away:Angle().y or self.Face)+90+math.Rand(0,180)
		self.Target = self.Home+Angle(0,yaw,0):Forward()*(150+math.Rand(0,350))
	end
end

---------------------------------------------------------------- walking
function ENT:StartProgramedIK()
	self.IKOn,self.InMotion,self.IKGrounded = true,false,false
	for i=1,4 do
		local pos = self.Home+Angle(0,self.Face+LEG_YAW[i],0):Forward()*STANCE
		pos.z = ground(pos)+SOLE
		self.Legs[i] = {pos=pos,state=0,grounded=true,ratio=2,timer=0}
		self["SetFoot"..i](self,pos)
	end
	self:SetPlanted(true)
end

function ENT:StartMove(i,dest)
	local leg = self.Legs[i]
	dest = Vector(dest.x,dest.y,ground(dest)+SOLE)
	leg.grounded,leg.ratio,leg.timer = false,0,0
	leg.from,leg.dest = leg.pos,dest
	leg.mid = LerpVector(0.75,leg.pos,dest)+UP*240
	leg.state = 1
	local pos = leg.pos-UP*SOLE
	if wet(pos) then effect({0x23},pos) else effect({0x111,0x112},pos) end
	self:Cue("raise")
end

function ENT:FootDown(i)
	local pos = self.Legs[i].pos-UP*SOLE
	if wet(pos) then
		local tr = util.TraceLine({start=pos+UP*200,endpos=pos,mask=MASK_WATER})
		effect({0x28,0x29,0x2A},tr.Hit and tr.HitPos or pos)
		sound.Play(SND.."water.wav",pos,85,120,1)
	else
		effect({0x115,0x116},pos)
	end
	sound.Play(SND.."walk.wav",pos,90,100,1)
	util.ScreenShake(pos,3,12,0.25,1200)
end

-- Pick the next target step center.
function ENT:NextCentre()
	local delta = flat(self.Target-self.Center)
	local turn = delta:LengthSqr() > 1 and math.NormalizeAngle(delta:Angle().y-self.Face) or 0
	local next = Vector(self.Center.x,self.Center.y,0)
	if math.abs(turn) <= 30 then
		local dist = delta:Length()
		next = next+(dist > 200 and delta:GetNormalized()*200 or delta)
		local blocked = util.TraceHull({start=self.Center+UP*150,endpos=Vector(next.x,next.y,self.Center.z)+UP*150,
			mins=Vector(-80,-80,0),maxs=Vector(80,80,200),mask=MASK_SOLID_BRUSHONLY})
		if blocked.Hit or blocked.StartSolid then next = Vector(self.Center.x,self.Center.y,0) self.Target = self.Home end
	else
		turn = math.Clamp(turn,-60,60)
	end
	local face = self.Face+turn
	self.NextTargets = {}
	for i=1,4 do
		local p = next+Angle(0,face+LEG_YAW[i],0):Forward()*STANCE
		p.z = self.Center.z
		self.NextTargets[i] = p
	end
end

function ENT:StepLegs()
	-- Step trajectory interpolation.
	for i=1,4 do
		local leg = self.Legs[i]
		if not leg.grounded then
			leg.timer = math.Clamp(leg.timer+(leg.ratio < 1 and -0.2 or 0.5),-2,10)
			leg.ratio = leg.ratio+(3+leg.timer)*DT
			local t = leg.ratio
			-- Quadratic arc through (0, from), (1, mid), (2, dest).
			leg.pos = leg.from*((t-1)*(t-2)*0.5)-leg.mid*(t*(t-2))+leg.dest*(t*(t-1)*0.5)
			if leg.ratio > 1 then
				local floor = ground(leg.pos)+SOLE
				if floor > leg.pos.z then leg.pos.z = floor leg.grounded = true end
			end
			self["SetFoot"..i](self,leg.pos)
		end
	end
	-- Update walking step state.
	if self.InMotion then
		local all3,all0 = true,true
		for i=1,4 do
			if self.Legs[i].state ~= 3 then all3 = false end
		end
		if all3 then for i=1,4 do self.Legs[i].state = 0 end end
		for i=1,4 do if self.Legs[i].state ~= 0 then all0 = false end end
		if all0 then
			self:ChooseTarget()
			self:NextCentre()
			self:StartMove(1,self.NextTargets[1])
		end
	end
	for i=1,4 do
		local leg = self.Legs[i]
		if leg.state == 1 then
			if leg.grounded then leg.state = 2 end
		elseif leg.state == 2 then
			leg.state = 3
			self.TraceVel.z = self.TraceVel.z-3
			self:FootDown(i)
			if i < 4 and not self.IKGrounded and self.NextTargets then self:StartMove(i+1,self.NextTargets[i+1]) end
		end
	end
	-- Solve smoothed facing direction and body center.
	local f = self.Legs
	local front = (f[1].pos+f[2].pos)*0.5
	local sum,heights = Vector(),{}
	for i=1,4 do sum = sum+f[i].pos heights[i] = f[i].pos.z-SOLE end
	table.sort(heights)
	local centre = sum*0.25
	centre.z = 0.4*heights[1]+0.3*heights[2]+0.2*heights[3]+0.1*heights[4]
	self.Center = centre
	local d = flat(front-centre)
	if d:LengthSqr() > 1 then self.Face = d:Angle().y end
	self.TraceVel = self.TraceVel+(self.Center-self.Trace)*0.1
	self.Trace = self.Trace+self.TraceVel
	self.TraceVel = self.TraceVel*0.7
	-- Keep integrating the spring, but don't dirty every attached Pikmin's
	-- transform for floating-point residue once the feet have settled.
	if self:GetPos():DistToSqr(self.Trace) > 0.01^2 then self:SetPos(self.Trace) end
	if math.abs(math.NormalizeAngle(self.Face-self:GetAngles().y)) > 0.001 then
		self:SetAngles(Angle(0,self.Face,0))
	end
end

function ENT:StartIKMotion() self.InMotion,self.IKGrounded = true,false for i=1,4 do self.Legs[i].state = 0 end end
function ENT:FinishIKMotion() self.InMotion = false end
-- True once no leg is mid-stride and no cycle is queued.
function ENT:IKFinished()
	if self.InMotion then return false end
	for i=1,4 do
		local st = self.Legs[i].state
		if st == 1 or st == 2 then return false end
	end
	return true
end

---------------------------------------------------------------- music
function ENT:JumpMusic(to)
	self:SetNWString("PikminBossMusicJumpTo",to)
	self:SetNWInt("PikminBossMusicJump",self:GetNWInt("PikminBossMusicJump",0)+1)
end

function ENT:Charge(on)
	if not on and not self:Armed() and self.ShellOn then
		-- Without treasures left, clear the shell so the bare body fades in.
		self.ShellOn = false
		self:Cue("shell")
	end
	self:SetCharged(on)
end

---------------------------------------------------------------- states
function ENT:Enter(state)
	local old = self.State
	if old == "attack" then self:FinishAttack() if self:GetNWString("PikminBossMusicState") == "attack" then self:SetNWString("PikminBossMusicState","main") end end
	self.State,self.Timer,self.NextState = state,0,nil
	self:SetWalking(false)
	if state ~= "attack" then self:Charge(false) end
	if state == "stay" then
		self:Play("stay")
	elseif state == "land" then
		self.ShellOn = true
		self.PikIgnore = false
		self:SetNW2Bool("PikminLifeHidden",false)
		self:DrawShadow(true)
		self:Shake()
		self:SetNWString("PikminBossMusicState","intro")
		self:Play("appear")
	elseif state == "wait" then
		self.Timer = math.Rand(0,5)
		self:Play("wait2")
	elseif state == "itemwait" then
		self.Timer = math.Rand(0,5)
		self:Play("wait1")
	elseif state == "flick" then
		self:Play("flick")
	elseif state == "preattack" then
		self.LimitTimer = math.Rand(0,2)
		self:PickAttack()
		self:SetAttackIndex(self.AttackIdx or 0)
		self:Play(self.AttackIdx and "preattack"..SUFFIX[self.AttackIdx] or "dropitem")
		self:SetNWString("PikminBossMusicState","prep")
	elseif state == "attack" then
		local anim = self.Anim
		local suffix = SUFFIX[self.AttackIdx or 1]
		if self.AttackIdx == FIRE then suffix = ({preattackfr="fr",preattackfl="fl",preattackfb="fb"})[anim] or "f" end
		self.FireSuffix = suffix
		self:Play("attack"..suffix)
		self:SetNWString("PikminBossMusicState","attack")
	elseif state == "putitem" then
		self:Play("attackend"..(self.FireSuffix or SUFFIX[self.AttackIdx or 1]))
	elseif state == "dropitem" then
		self:Play("dropitem")
	elseif state == "walk" then
		self.Timer = math.Rand(0,10)
		self:SetWalking(true)
		self:StartIKMotion()
		self:ChooseTarget()
		self:Play("walk2")
	elseif state == "itemwalk" then
		self.Timer = math.Rand(0,10)
		self:SetWalking(true)
		self:StartIKMotion()
		self:ChooseTarget()
		self:Play("move1")
	elseif state == "dead" then
		self.IKGrounded,self.InMotion = true,false
		self:SetNWBool("PikminBossActive",false)
		self:SetNWBool("PikminBossDefeated",true)
		self:SetNW2Bool("PikminLifeHidden",true)
		self:SetNWString("PikminBossMusicState","")
		self:Shake()
		self.PikIgnore = true
		for i=1,4 do effect({0x1C},self.Legs[i] and self.Legs[i].pos or self:GetPos()) end
		self:Play("dead")
	end
end

function ENT:OnKey(id)
	local s = self.State
	if s == "land" then
		local leg = ({[2]=2,[4]=3,[6]=1,[8]=4})[id]
		if leg then
			local a = attachment(self,"leg"..leg.."_3")
			if a then
				local pos = Vector(a.Pos.x,a.Pos.y,ground(a.Pos))
				self.Legs[leg] = {pos=pos+UP*SOLE}
				self:FootDown(leg)
			end
			self:Shake()
		elseif id == 9 then
			util.ScreenShake(self:GetPos(),6,8,2.5,2500)
			self:Shake()
		elseif id == 10 and not self:Armed() then
			self:Play("appear2")
		end
	elseif s == "wait" and id == 0 then
		self:Cue("wait2")
	elseif s == "flick" and id == 2 then
		self:Shake()
		self:JumpMusic("flick")
	elseif s == "preattack" then
		if id == 2 then
			self:Charge(true)
			self:Shake()
		elseif id == 3 then
			-- Aim the Flare Cannon toward the nearest captain.
			local yaw
			local best,bd = nil,2560^2
			for _,p in player.Iterator() do
				if captain(p) then
					local d = p:GetPos():DistToSqr(self.Center)
					if d < bd then best,bd = p,d end
				end
			end
			if best then yaw = math.NormalizeAngle(flat(best:GetPos()-self.Center):Angle().y-self.Face)
			else yaw = math.Rand(-180,180) end
			local anim = yaw > 45 and yaw <= 135 and "preattackfl" or yaw < -45 and yaw >= -135 and "preattackfr"
				or math.abs(yaw) > 135 and "preattackfb" or nil
			if anim then self:Play(anim) end
		end
	elseif s == "attack" and id == 2 then
		self:StartAttack()
	elseif s == "dead" then
		if id == 10 then util.ScreenShake(self:GetPos(),10,10,1,2500) end
		if id == 100 then
			-- Drop all remaining weapons and Louie, then explode the shell on death.
			for k=1,4 do if self.Treasure[k] then self.Treasure[k] = 0 end end
			self:DropTreasures()
			if self.Louie then
				self.Louie = false
				self:SpawnTreasure(LOUIE,"loozy",5,300,1,5)
				self:UpdateHeld()
			end
		end
	end
end

function ENT:OnEnd()
	local s = self.State
	local dead = self:Health() <= 0
	if s == "land" then
		self:StartProgramedIK()
		if dead then self:Enter("dead")
		elseif self:ShouldFlick() then self:Enter(self:Armed() and "preattack" or "flick")
		else self:Enter(self:Armed() and "itemwalk" or "walk") end
	elseif s == "wait" or s == "itemwait" then
		self:Enter(self.NextState or "walk")
	elseif s == "flick" then
		self:Enter(dead and "dead" or "walk")
	elseif s == "preattack" then
		self:Enter("attack")
	elseif s == "attack" then
		self:Enter("putitem")
	elseif s == "putitem" then
		self:Enter(self:ShouldFlick() and "preattack" or "itemwalk")
	elseif s == "dropitem" then
		self:Enter(dead and "dead" or self:ShouldFlick() and "flick" or "walk")
	elseif s == "walk" then
		if self:IKFinished() then self:Enter(self.NextState or "wait") else self:Play("walk2") end
	elseif s == "itemwalk" then
		self:Play("move1")
	elseif s == "dead" then
		self:Remove()
	end
end

function ENT:Exec()
	local s = self.State
	local dead = self:Health() <= 0
	if s == "stay" then
		if self.Timer > 0 then
			self.Timer = self.Timer+DT
			if self.Timer > 4 then self:Enter("land") end
		elseif self:Woken() then
			self.Timer = DT
		end
		return
	end
	if s == "wait" then
		self.Timer = self.Timer+DT
		if dead then self.NextState = "dead" self.Finishing = true
		elseif self:ShouldFlick() then self.NextState = "flick" self.Finishing = true
		elseif self.Timer > 5 then self.NextState = "walk" self.Finishing = true end
	elseif s == "itemwait" then
		if not self:Armed() then self:Enter("dropitem") return end
		if self:ShouldFlick() or self:AttackLimit() then self.NextState = "preattack" self.Finishing = true
		elseif self.Timer > 5 then self.NextState = "itemwalk" self.Finishing = true end
		self.Timer = self.Timer+DT
	elseif s == "preattack" or s == "attack" or s == "putitem" then
		if not self:Armed() then self:Enter("dropitem") return end
		if not self.Treasure[self.AttackIdx or 0] then self:Enter("preattack") return end
		if s ~= "putitem" then
			local limit = s == "attack" and 5 or self:PreAttackTime()
			if self.Timer > limit then self.Finishing = true end
			self.Timer = self.Timer+DT
		end
	elseif s == "walk" then
		self:ChooseTarget()
		if dead then self:Enter("dead") return end
		if self:ShouldFlick() then self.NextState = "flick" self:FinishIKMotion()
		elseif self.Timer > 10 then self.NextState = "wait" self:FinishIKMotion() end
		self.Timer = self.Timer+DT
	elseif s == "itemwalk" then
		self:ChooseTarget()
		if dead then self:Enter("dead") return end
		if not self:Armed() then
			-- Finish the current stride before changing gait, even if an
			-- armed attack was already queued when the last tool fell.
			if self.NextState ~= "dropitem" then
				self:Charge(false)
				self.NextState = "dropitem"
				self:FinishIKMotion()
			end
		elseif self:ShouldFlick() or self:AttackLimit() then
			self.NextState = "preattack"
			self:FinishIKMotion()
		elseif self.Timer > 10 then
			self.NextState = "itemwait"
			self:FinishIKMotion()
		end
		self.Timer = self.Timer+DT
		if self.NextState and self:IKFinished() then self:Enter(self.NextState) return end
	end
end

function ENT:Woken()
	local r2 = 200^2
	for _,p in player.Iterator() do
		if captain(p) and self.Home:DistToSqr(p:GetPos()) < r2 then return true end
	end
	for i=1,PikminCount do
		local p = PikminList[i]
		if livePikmin(p,self) and self.Home:DistToSqr(p:GetPos()) < r2 then return true end
	end
	return false
end

---------------------------------------------------------------- attacks
-- Lower-health weapons are more likely to be picked for attacks.
function ENT:PickAttack()
	local total,list = 0,{}
	for k=1,4 do
		if self.Treasure[k] then
			local w = 12000-self.Treasure[k]
			list[#list+1] = {k,w}
			total = total+w
		end
	end
	self.AttackIdx = nil
	local r,acc = math.Rand(0,total),0
	for _,e in ipairs(list) do
		acc = acc+e[2]
		if acc > r then self.AttackIdx = e[1] return end
	end
	if list[1] then self.AttackIdx = list[#list][1] end
end

function ENT:Normal(k) return (self.Treasure[k] or 0) > 3000 end

function ENT:PreAttackTime()
	if self.AttackIdx == FIRE then return self:Normal(FIRE) and 2.8 or 2.5 end
	return 2.5
end

local ELEC_PARMS = {
	{bounce=0.75,friction=0.65,xz=100,xzr=220,y=170,yr=200,start=2.7,chain=0.02,count=10},
	{bounce=0.7,friction=0.65,xz=80,xzr=250,y=350,yr=100,start=4.5,chain=0.02,count=12},
	{bounce=0.97,friction=0.75,xz=60,xzr=70,y=350,yr=100,start=0.5,chain=0.25,count=8},
	{bounce=0.2,friction=0.985,xz=100,xzr=90,y=70,yr=20,start=0.2,chain=0.15,count=14},
}

function ENT:StartAttack()
	local atk = self.Atk
	if atk.started then return end
	atk.started,atk.t1,atk.t2 = true,0,0
	local k = self.AttackIdx
	if k == FIRE then
		atk.scale = self:Normal(FIRE) and 1 or 1.25
		self:SetFireScale(atk.scale)
		self:SetFiring(true)
		self:FireNode()
		self:Loop("fire_root",100) self:Loop("fire_body",100) self:Loop("fire_tail",100)
	elseif k == GAS then
		local arms,speed,reverse = 3,0.015,30
		if not self:Normal(GAS) then arms,speed,reverse = 4,0.02,math.random() < 0.5 and 30 or 2 end
		atk.arms,atk.speed,atk.reverse,atk.clockwise = arms,speed,reverse,math.random() < 0.5
		atk.angle = math.Rand(0,TAU)
		self:SetGasAngle(atk.angle)
		self:SetGasArms(arms)
		self:GasNodes()
		self:Cue("gas_spout")
		for i=1,arms do self:Cue("gas_spray"..i) end
	elseif k == WATER then
		local normal = self:Normal(WATER)
		atk.interval,atk.jitterAngle,atk.jitterDist = normal and 0.5 or 0.25,normal and 0.5 or 0.4,normal and 200 or 100
		self:WaterShot()
	elseif k == ELEC then
		local p = ELEC_PARMS[self:Normal(ELEC) and math.random(1,2) or math.random(3,4)]
		atk.elecParms,atk.placed = p,0
		local a = attachment(self,"elec_eff")
		local origin = a and a.Pos or self:WorldSpaceCenter()
		atk.elec = {{pos=origin,core=true}}
		local yaw,step = math.Rand(0,TAU),TAU/p.count
		for i=1,p.count do
			local ang = yaw+math.Rand(-0.1,0.1)
			local xz,y = (p.xz+math.Rand(0,p.xzr))*2,(p.y+math.Rand(0,p.yr))*2
			atk.elec[#atk.elec+1] = {pos=origin,vel=Vector(math.cos(ang)*xz,math.sin(ang)*xz,y)}
			yaw = yaw+step
		end
		atk.links = 0
		self:Loop("elec_sustain",100)
		self:SendElec()
	end
end

function ENT:FinishAttack()
	local atk = self.Atk
	if not atk.started then return end
	atk.started = false
	self:SetFiring(false)
	self:Loop("fire_root")
	self:SetGasArms(0)
	self:StopSound(SND.."gas_spout.wav")
	for i=1,4 do self:StopSound(SND.."gas_spray"..i..".wav") end
	self:StopSound(SND.."elec_spark.wav")
	self:Loop("elec_sustain")
	if atk.elec then
		for i,n in ipairs(atk.elec) do
			if not n.core then sound.Play(SND.."elec_break.wav",n.pos,80,100,1) end
		end
		atk.elec = nil
		net.Start("PikminTitanElec") net.WriteEntity(self) net.WriteUInt(0,5) net.Broadcast()
	end
end

local function burnPikmin(self,p)
	if p.Color == 1 or p.Color == 6 or p.Color == 9 then return end
	local dmg = DamageInfo()
	dmg:SetDamage(1) dmg:SetDamageType(DMG_BURN) dmg:SetAttacker(self) dmg:SetInflictor(self)
	p:TakeDamageInfo(dmg)
	if not p:IsOnFire() then p:Ignite(1000,0) end
end

local function hitCaptain(self,p,kind,flickChance,from)
	p.TitanHurt = p.TitanHurt or 0
	if p.TitanHurt > CurTime() then return end
	p.TitanHurt = CurTime()+0.5
	local dmg = DamageInfo()
	dmg:SetDamage(10)
	dmg:SetDamageType(kind)
	dmg:SetAttacker(self) dmg:SetInflictor(self)
	p:TakeDamageInfo(dmg)
	if math.random() < flickChance then
		local push = flat(p:GetPos()-from)
		push:Normalize()
		p:SetVelocity(push*350+UP*250)
	end
end

-- Creatures near a point: fn(creature, isPikmin) for Pikmin and captains passing `test(pos)`.
function ENT:ForEachNear(test,fn)
	for i=PikminCount,1,-1 do
		local p = PikminList[i]
		if livePikmin(p,self) and test(p:GetPos()) then fn(p,true) end
	end
	for _,p in player.Iterator() do
		if captain(p) and test(p:GetPos()) then fn(p,false) end
	end
end

function ENT:FireNode()
	local a = attachment(self,"fire_eff")
	if not a then return end
	table.insert(self.Atk.fire,{ratio=0,dir=a.Ang:Forward(),pos=a.Pos-UP*50})
end

function ENT:UpdateFire()
	local atk = self.Atk
	local scale = atk.scale or 1
	for i=#atk.fire,1,-1 do
		local n = atk.fire[i]
		n.ratio = math.min(1,n.ratio+3*DT)
		local pos = n.pos+n.dir*(n.ratio*400*scale)
		local r2,dz = (50*scale)^2,80*scale
		self:ForEachNear(function(c)
			return math.abs(c.z-pos.z) < dz and (c.x-pos.x)^2+(c.y-pos.y)^2 < r2
		end,function(c,pik)
			if pik then burnPikmin(self,c) else hitCaptain(self,c,DMG_BURN,0.33,pos) end
		end)
		if n.ratio >= 1 then table.remove(atk.fire,i) end
	end
	if atk.started and self.AttackIdx == FIRE then
		if atk.t1 > 0.1 then atk.t1 = 0 self:FireNode() end
	elseif #atk.fire == 0 then
		self:Loop("fire_body") self:Loop("fire_tail")
	end
end

function ENT:GasNodes()
	local atk = self.Atk
	local a = attachment(self,"gas_eff")
	if not a then return end
	for i=1,atk.arms do
		local ang = atk.angle+(i-1)*TAU/atk.arms
		table.insert(self.Atk.gas,{ratio=0,dir=Vector(math.cos(ang),math.sin(ang),0),pos=a.Pos-UP*30})
	end
end

local function poisonPikmin(p)
	if p.Color == 5 or p.Color == 6 or p.Color == 9 then return end
	p.Poison = true
end

function ENT:UpdateGas()
	local atk = self.Atk
	local list = atk.gas
	if #list > 0 then
		local origin = list[#list].pos
		-- gather candidates once, then test them against every node
		local cand = {}
		self:ForEachNear(function(c) return c:DistToSqr(origin) < 1100^2 end,function(c,pik) cand[#cand+1] = {c,pik} end)
		for i=#list,1,-1 do
			local n = list[i]
			n.ratio = math.min(1,n.ratio+0.27*DT)
			local pos = n.pos+n.dir*(960*n.ratio)
			local r2 = (n.ratio > 0.5 and 30 or 20)^2
			for _,e in ipairs(cand) do
				local c = e[1]
				if IsValid(c) then
					local cp = c:GetPos()
					if math.abs(pos.z-cp.z) < 60 and (cp.x-pos.x)^2+(cp.y-pos.y)^2 < r2 then
						if e[2] then poisonPikmin(c) else hitCaptain(self,c,DMG_POISON,0.67,pos) end
					end
				end
			end
			if n.ratio >= 1 then table.remove(list,i) end
		end
	end
	if not (atk.started and self.AttackIdx == GAS) then return end
	local dir = atk.clockwise and 1 or -1
	atk.angle = (atk.angle+dir*atk.speed)%TAU
	self:SetGasAngle(atk.angle)
	if atk.t1 > 0.1 then atk.t1 = 0 self:GasNodes() end
	if atk.t2 > atk.reverse then atk.clockwise = not atk.clockwise atk.t2 = 0 end
end

-- Pick a water shot target: any non-Blue Pikmin, falling back to the nearest captain.
function ENT:WaterTarget()
	local list = {}
	for i=1,PikminCount do
		local p = PikminList[i]
		if livePikmin(p,self) and p.Color ~= 3 and p:GetParent() ~= self then list[#list+1] = p end
	end
	if #list > 0 then return list[math.random(#list)]:GetPos() end
	local best,bd = nil,2560^2
	for _,p in player.Iterator() do
		if captain(p) then
			local d = p:GetPos():DistToSqr(self.Center)
			if d < bd then best,bd = p,d end
		end
	end
	if best then return best:GetPos() end
	local yaw = math.Rand(0,360)
	return self.Center+Angle(0,yaw,0):Forward()*math.Rand(0,1000)
end

function ENT:WaterShot()
	local atk = self.Atk
	if #atk.water >= 16 then return end
	local a = attachment(self,"water_eff")
	if not a then return end
	local from,to = a.Pos,self:WaterTarget()
	local delta = flat(to-from)
	local dist = math.max(1,delta:Length()+math.Rand(-atk.jitterDist,atk.jitterDist))
	local yaw = math.atan2(delta.y,delta.x)+math.Rand(-atk.jitterAngle,atk.jitterAngle)
	local speed = dist*0.5*30/26.25
	local vel = Vector(math.cos(yaw)*speed,math.sin(yaw)*speed,1050)
	table.insert(atk.water,{pos=from,vel=vel})
	sound.Play(SND.."water_shot.wav",from,85,100,1)
	net.Start("PikminTitanWater")
	net.WriteEntity(self) net.WriteVector(from) net.WriteVector(vel)
	net.SendPVS(from)
end

function ENT:Bubble(p)
	if p.Color == 3 or p.Color == 6 or p.Color == 9 or p.Color == 7 or p.Bubble then return end
	if p.SetBubble then p:SetBubble(5) end
end

function ENT:UpdateWater()
	local atk = self.Atk
	for i=#atk.water,1,-1 do
		local s = atk.water[i]
		local next = s.pos+s.vel*DT
		s.vel.z = s.vel.z-40
		local tr = util.TraceLine({start=s.pos,endpos=next,mask=MASK_SOLID_BRUSHONLY})
		local landed = tr.Hit
		s.pos = landed and tr.HitPos or next
		local r2 = (landed and 60 or 40)^2
		self:ForEachNear(function(c) return c:DistToSqr(s.pos) < r2 end,function(c,pik)
			if pik then self:Bubble(c) else hitCaptain(self,c,DMG_DROWN,1,s.pos) end
		end)
		if landed then
			effect({0x11B,0x11C,0x11D,0x11E},s.pos)
			sound.Play(SND.."water_ground.wav",s.pos,85,100,1)
			table.remove(atk.water,i)
		end
	end
	if atk.started and self.AttackIdx == WATER and atk.t1 > atk.interval then
		atk.t1 = 0
		self:WaterShot()
	end
end

function ENT:SendElec()
	local atk = self.Atk
	if not atk.elec then return end
	net.Start("PikminTitanElec")
	net.WriteEntity(self)
	net.WriteUInt(#atk.elec,5)
	net.WriteUInt(atk.links,5)
	for _,n in ipairs(atk.elec) do net.WriteVector(n.pos) end
	net.SendPVS(self:GetPos())
end

function ENT:UpdateElec()
	local atk = self.Atk
	local nodes = atk.elec
	if not nodes then return end
	local p = atk.elecParms
	for i,n in ipairs(nodes) do
		if n.core then
			local a = attachment(self,"elec_eff")
			if a then n.pos = a.Pos end
		else
			-- Trace and bounce radius-20 water globs off world geometry.
			local center = n.pos+UP*40
			local next = center+n.vel*DT
			local tr = util.TraceHull({start=center,endpos=next,mins=Vector(-40,-40,-40),maxs=Vector(40,40,40),mask=MASK_SOLID_BRUSHONLY})
			local floor = false
			if tr.Hit and not tr.StartSolid then
				next = tr.HitPos+tr.HitNormal*0.5
				local into = n.vel:Dot(tr.HitNormal)
				if into < 0 then n.vel = n.vel-tr.HitNormal*(into*(1+p.bounce)) end
				if tr.HitNormal.z > 0.6 then
					floor = true
					n.vel.x,n.vel.y = n.vel.x*p.friction,n.vel.y*p.friction
				end
			end
			if floor and not n.floor then sound.Play(SND.."elec_bound.wav",n.pos,75,100,1) end
			n.floor = floor
			n.pos = next-UP*40
			n.vel.z = n.vel.z-40
		end
	end
	-- linked segments electrocute anything inside a thin slab along the arc
	for i=1,atk.links do
		local a,b = nodes[i],nodes[i+1]
		if a and b then
			local sep = b.pos-a.pos
			local dist = sep:Length()
			if dist > 1 then
				sep:Mul(1/dist)
				local c1 = sep:Cross(UP) c1:Normalize()
				local c2 = c1:Cross(sep) c2:Normalize()
				self:ForEachNear(function(c)
					local d = c-a.pos
					local along = sep:Dot(d)
					return along > 0 and along < dist and math.abs(c1:Dot(d)) < 20 and math.abs(c2:Dot(d)) < 40
				end,function(c,pik)
					if pik then
						if not (c.Color == 2 or c.Color == 6 or c.Color == 9) then
							local dmg = DamageInfo()
							dmg:SetDamage(c:Health()+1) dmg:SetDamageType(DMG_SHOCK) dmg:SetAttacker(self) dmg:SetInflictor(self)
							c:TakeDamageInfo(dmg)
						end
					else
						hitCaptain(self,c,DMG_SHOCK,0.5,a.pos)
					end
				end)
			end
		end
	end
	-- Extend the lightning chain one segment per interval.
	if atk.started and atk.t1 > p.start and atk.t2 > p.chain and atk.placed <= p.count then
		if atk.links == 0 then self:EmitSound(SND.."elec_spark.wav",85,100,1,CHAN_AUTO) end
		atk.links = math.min(#nodes-1,atk.placed+1)
		atk.t2 = 0
		atk.placed = atk.placed+1
	end
	self.ElecSend = (self.ElecSend or 0)+1
	if self.ElecSend%2 == 0 then self:SendElec() end
end

function ENT:UpdateAttack()
	local atk = self.Atk
	self:UpdateFire()
	self:UpdateGas()
	self:UpdateWater()
	self:UpdateElec()
	if atk.started then atk.t1,atk.t2 = atk.t1+DT,atk.t2+DT end
end

---------------------------------------------------------------- damage
hook.Add("EntityTakeDamage","PikminTitanDweevilDamage",function(ent,dmg)
	if ent:GetClass() ~= CLASS then return end
	dmg:SetDamageForce(vector_origin)
	if ent.PikIgnore or ent:Health() <= 0 then return true end
	local amount = dmg:GetDamage()
	if ent.State == "land" then amount = amount*0.25 end
	local p = dmg:GetInflictor()
	if IsValid(p) and p:GetClass() == "pikmin" then
		-- Pikmin detach just before TakeDamage on the killing blow, so trust their target instead.
		if p.TitanOwner ~= ent or not p.TitanPart or p.AttackTarget ~= ent then return true end
		if amount > 0 then ent.Hits = ent.Hits+1 end
		if p.TitanPart <= 4 then
			ent:DamageTreasure(p.TitanPart,amount)
			return true
		end
	end
	-- The body only takes damage once all four weapons have been knocked off.
	if ent:Armed() then return true end
	dmg:SetDamage(amount)
	if amount >= ent:Health() then
		ent:SetHealth(0)
		dmg:SetDamage(0)
		return true
	end
end)

---------------------------------------------------------------- think
function ENT:Step()
	self:AdvanceAnim()
	if not IsValid(self) then return end
	self:Exec()
	if not IsValid(self) then return end
	if self.IKOn then self:StepLegs() end
	self:DropTreasures()
	self:UpdateAttack()
	-- the body is only a target once the weapons are gone; until then Pikmin go for the treasures
	local solid = not self:Armed() and self.State ~= "stay" and self.State ~= "dead"
	if solid ~= self.Solid then self.Solid = solid self:SetNotSolid(not solid) end
end

function ENT:Think()
	local now = CurTime()
	local dt = math.Clamp(now-self.LastThink,0,0.2)
	self.LastThink = now
	if self.State == "dead" or not AI_OFF:GetBool() then
		self.Acc = self.Acc+dt
		local steps = 0
		while self.Acc >= DT and steps < 4 do
			self.Acc = self.Acc-DT
			steps = steps+1
			self:Step()
			if not IsValid(self) then return end
		end
		if self.Acc > DT then self.Acc = 0 end
		if not self.PikIgnore then self:UpdatePikmin() end
		self:SetNW2Float("PikminLifeRatio",math.max(0,self:Health()/HP))
		if self.Anim ~= "stay" then self:SyncPose(now,true) end
	elseif self.GetTitanPoseLimit and self:GetTitanPoseLimit() ~= self.Frame then
		self:SyncPose(now,false)
	end
	self:NextThink(now)
	return true
end

function ENT:RunBehaviour()
	while true do coroutine.wait(1) end
end

function ENT:BodyUpdate() end
function ENT:OnKilled() self:SetHealth(0) end
function ENT:OnRemove()
	for _,p in ipairs(self:Attackers()) do p:Drop() end
	for name in pairs(self.Loops or {}) do self:Loop(name) end
	self:StopSound(SND.."steam.wav")
	if self.Atk and self.Atk.started then self:FinishAttack() end
end
