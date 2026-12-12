AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_ranging_bloyster"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.PikminBoss = true
ENT.Model = "models/pikmin/enemies/ranging_bloyster.mdl"
ENT.CarcassModel = "models/pikmin/enemies/ranging_bloyster_dead.mdl"
ENT.LifeGaugeHeight = 200

if SERVER then
	AddCSLuaFile("pikmin_ranging_bloyster_scales.lua")
end

local FX = "ranging_bloyster"
local SND = "pikmin/enemies/"..FX.."/"
local UP = Vector(0,0,1)
local HP = 1500

if CLIENT then
	local BONE_SCALES = include("pikmin_ranging_bloyster_scales.lua") or {}
	local scaleVec = Vector(1, 1, 1)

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
			self.ScaleData = BONE_SCALES[self:GetSequenceName(seq)]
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

	function ENT:Initialize()
		self:AddCallback("BuildBonePositions", function(ent)
			ent:ApplyBoneScales()
		end)
	end

	local function stop(list)
		for _,em in ipairs(list or {}) do em:Stop() end
	end
	function ENT:Think()
		if not PikminJPA then return end
		local color=self:GetSkin()
		if self.GlowColor~=color then
			stop(self.Glow)
			self.GlowColor=color
			self.Glow={}
			if color>0 then
				local eyes=color==1 and {0x1D9,0x1DA} or {0x1D7,0x1D8}
				local tail=color==1 and {0x1E2,0x1E3} or {0x1E0,0x1E1}
				for name,ids in pairs({left=eyes,right=eyes,tail=tail}) do
					for _,em in ipairs(PikminJPA.CreateSet(FX,ids,self:GetPos(),{ent=self,attachment=name})) do
						self.Glow[#self.Glow+1]=em
					end
				end
			end
		end
		local seq=self:GetSequenceName(self:GetSequence())
		if seq~=self.Previous then
			self.Previous=seq
			local id=seq=="dead" and 0x1D4 or seq=="eat" and 0x1D6
			if id then PikminJPA.Create(FX,id,self:GetPos(),{ent=self,attachment="tongue"}) end
		end
		local wet=seq~="dead" and self:WaterLevel()>0
		if wet and not self.Ring then
			self.Ring=PikminJPA.CreateSet(FX,{0x1DE},self:GetPos(),{ent=self})
		elseif not wet and self.Ring then
			stop(self.Ring)
			self.Ring=nil
		end
	end
	function ENT:OnRemove()
		stop(self.Glow)
		stop(self.Ring)
	end
	function ENT:Draw() self:DrawModel() end
	return
end

local disabled,ignore = GetConVar("ai_disabled"),GetConVar("ai_ignoreplayers")
local function captain(p)
	return not ignore:GetBool() and p:Alive() and not p:GetNWBool("ispikmin")
end
local function live(p)
	return IsValid(p) and not p.Dead and not p.IsHeldForThrow and not p:GetCrushed() and not p:GetBuried()
end
local function at(self,name)
	local id = self:LookupAttachment(name)
	local a = id and id>0 and self:GetAttachment(id)
	return a and a.Pos or self:GetPos(),id,a
end
local function fx(ids,pos,scale,dir)
	if PikminJPA then PikminJPA.Play(FX,ids,pos,scale or 1,dir) end
end
local function shake(pos,power)
	util.ScreenShake(pos,power,7,0.35,1300)
end
local function flat(v) return Vector(v.x,v.y,0) end
local function cue(self,name,pitch,volume)
	self:EmitSound(SND..name..".wav",88,pitch or 100,volume or 1,CHAN_AUTO)
end
function ENT:Loop(name)
	if self.Patch then self.Patch:Stop() self.Patch=nil end
	if not name then return end
	self.Patch = CreateSound(self,SND..name..".wav")
	if self.Patch then
		self.Patch:SetSoundLevel(88)
		self.Patch:PlayEx(1,100)
	end
end
for _,n in ipairs({"red","blue","slide","dead","melt","open","attack","sting","flick","search","off"}) do
	util.PrecacheSound(SND..n..".wav")
end

local function TransferUndoAndCleanup(fromEnt, toEnt)
	for _, playerUndos in pairs(undo.GetTable()) do
		for id, undoData in pairs(playerUndos) do
			if undoData.Entities then
				for key, ent in pairs(undoData.Entities) do
					if ent == fromEnt then
						undoData.Entities[key] = toEnt
						fromEnt:RemoveCallOnRemove("undo" .. id)
						if IsValid(undoData.Owner) then
							toEnt:CallOnRemove("undo" .. id, function(_, uid, ply)
								if IsValid(ply) then
									net.Start("Undo_Undone")
										net.WriteInt(uid, 16)
									net.Send(ply)
								end
							end, id, undoData.Owner)
						end
					end
				end
			end
		end
	end
	cleanup.ReplaceEntity(fromEnt, toEnt)
end
function ENT:SpawnFunction(ply, tr, class)
	if not tr.Hit or tr.HitSky then return end

	local enemy = ents.Create(class)
	if not IsValid(enemy) then return end

	enemy:SetPos(tr.HitPos + tr.HitNormal * 4)
	enemy:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
	enemy:Spawn()
	return enemy
end

local function impact(self,p,damage)
	local d=DamageInfo()
	d:SetDamage(damage)
	d:SetAttacker(self)
	d:SetInflictor(self)
	d:SetDamageType(DMG_CRUSH)
	p:TakeDamageInfo(d)
end
local function swat(self,p)
	local dir=flat(p:GetPos()-self:GetPos()):GetNormalized()+UP
	if p:IsPlayer() then
		impact(self,p,1)
		p:SetVelocity(dir*300)
	else
		if p.Attacking then p:ShakeOff() end
		local purple = p.Color==4
		if IsValid(p.Phys) then p.Phys:SetVelocity(dir*(purple and 200 or 600)) end
		impact(self,p,1)
	end
end

function ENT:Release(flick)
	for _,p in ipairs(self:GetChildren()) do
		if p.Attacking and p.AttackTarget==self then
			if flick then swat(self,p) else p:Drop() end
		end
	end
	self.Latched = {}
	self:SetNWInt("PikminBossStuck",0)
end

local function obstacle(e)
	return e:GetClass()=="prop_physics" or e:GetClass()=="prop_dynamic" or e:GetClass()=="prop_static"
end
local function floorAt(pos)
	local tr=util.TraceLine({start=pos+UP*45,endpos=pos-UP*100,mask=MASK_SOLID_BRUSHONLY})
	if tr.Hit and not tr.StartSolid and (not tr.HitNormal or tr.HitNormal.z>0.65) then return tr.HitPos end
end

local MOUTH_ATTACHMENTS={"slot1","slot2","slot3","slot4","slot5","slot6","slot7"}
local POISON_DAMAGE=300

function ENT:IsSwallowPikmin()
	for i = 1, #MOUTH_ATTACHMENTS do
		if IsValid(self.Mouth[i]) then return true end
	end
	return false
end

function ENT:HoldInMouth(pik, slot)
	if pik.Attacking or pik.Carrying then pik:Drop() end
	pik.IsHeldForThrow = true
	pik.ThrowNext = math.huge                     -- captains can't pull it out of the tongue
	pik.EatenBy = self
	pik:SetSolid(SOLID_NONE)
	pik:SetMoveType(MOVETYPE_NONE)
	local phys = pik:GetPhysicsObject()
	if IsValid(phys) then
		phys:EnableCollisions(false)
		phys:EnableGravity(false)
		phys:Sleep()
	end
	local id = self:LookupAttachment(MOUTH_ATTACHMENTS[slot])
	pik:SetParent(self, id and id > 0 and id or nil)
	pik:SetLocalPos(vector_origin)
	pik:SetLocalAngles(Angle(0, math.random(0, 359), 0))
	if IsValid(pik.PikMdl) then pik.PikMdl:SetAnim("drowning") end
	self.Mouth[slot] = pik
end

local function LetGo(pik, pos)
	pik.IsHeldForThrow = nil
	pik.EatenBy = nil
	pik.ThrowNext = CurTime()
	pik:SetParent(nil)
	pik:SetPos(pos)
	pik:SetSolid(SOLID_VPHYSICS)
	pik:SetMoveType(MOVETYPE_VPHYSICS)
	local phys = pik:GetPhysicsObject()
	if IsValid(phys) then
		phys:EnableCollisions(true)
		phys:EnableGravity(pik.Color ~= 7)
		phys:SetPos(pos)
		phys:Wake()
	end
end

-- Swallow held Pikmin; White Pikmin poison the Bloyster
function ENT:SwallowPikmin()
	local whites = 0
	for i = 1, #MOUTH_ATTACHMENTS do
		local pik = self.Mouth[i]
		self.Mouth[i] = nil
		if IsValid(pik) and pik:GetParent() == self and not pik.Dead then
			if pik.Color == 5 then whites = whites + 1 end
			LetGo(pik, pik:GetPos())
			local dmg = DamageInfo()
			dmg:SetDamage(1000)
			dmg:SetDamageType(DMG_SLASH)
			dmg:SetAttacker(self)
			dmg:SetInflictor(self)
			pik:TakeDamageInfo(dmg)
		end
	end
	if whites > 0 then
		local dmg = DamageInfo()
		dmg:SetDamage(POISON_DAMAGE * whites)
		dmg:SetDamageType(DMG_POISON)
		dmg:SetAttacker(self)
		dmg:SetInflictor(self)
		self:TakeDamageInfo(dmg)
	end
end

function ENT:ReleaseMouth()
	for i = 1, #MOUTH_ATTACHMENTS do
		local pik = self.Mouth[i]
		self.Mouth[i] = nil
		if IsValid(pik) and pik:GetParent() == self and not pik.Dead then
			LetGo(pik, pik:GetPos())
			if IsValid(pik.Phys) then pik.Phys:SetVelocity(UP*120) end
		end
	end
end

-- Allow for the moving tip and a thrown Pikmin's width; keep the latch offset on the visible gill.
local TAIL_HALF=Vector(52,52,52)
local TAIL_REACH_SQR=68^2
-- Only the rear gill can hold a rider. Keep the touch hull at the animated
-- weak joint, and sweep for thrown Pikmin as it bobs above the ground.
function ENT:Tail()
	local center,id,bone=at(self,"tail")
	if not bone then return end
	local offset=center-self:GetPos()
	local half=TAIL_HALF
	self:SetCollisionBounds(offset-half,offset+half)
	for i=PikminCount,1,-1 do
		local p=PikminList[i]
		if live(p) and not p.Attacking and (p.Thrown or p.IsGroundPounding)
			and p:WorldSpaceCenter():DistToSqr(center)<=TAIL_REACH_SQR then p:StartTouch(self) end
	end
	local latched,count={},0
	for _,p in ipairs(self:GetChildren()) do
		if p.Attacking and p.AttackTarget==self then
			if not self.Latched[p] then
				local diff=p:WorldSpaceCenter()-center
				if diff:LengthSqr()<1 then diff=UP end
				local pos=WorldToLocal(center+diff:GetNormalized()*29,angle_zero,center,bone.Ang)
				p:SetParent(self,id)
				p:SetLocalPos(pos)
				p:SetLocalAngles((-pos):Angle())
			end
			latched[p]=true
			count=count+1
		end
	end
	self.Latched=latched
	self:SetNWInt("PikminBossStuck",count)
	return count
end

hook.Add("EntityTakeDamage","PikminBloysterDamage",function(ent,dmg)
	if ent:GetClass()~="pikmin_ranging_bloyster" then return end
	dmg:SetDamageForce(vector_origin)
	if ent:Health()<=0 or ent.Dying then return true end
	local p=dmg:GetInflictor()
	if IsValid(p) and p:GetClass()=="pikmin" then
		if p:GetParent()~=ent then
			if p.Color==4 and p.IsGroundPounding then
				dmg:ScaleDamage(0.05)
			elseif p:GetPos().z<ent:GetPos().z+100 then
				dmg:ScaleDamage(0.03)
			elseif p:WorldSpaceCenter():DistToSqr(at(ent,"tail"))>TAIL_REACH_SQR then
				return true
			end
		end
		if dmg:GetDamage()>0 then ent.Hits=ent.Hits+1 end
	end
	if dmg:GetDamage()>=ent:Health() then
		ent:SetHealth(0)
		dmg:SetDamage(0)
		return true
	end
end)

function ENT:Flick()
	for i=PikminCount,1,-1 do
		local p=PikminList[i]
		if live(p) and not p.Attacking and p:GetPos():DistToSqr(self:GetPos())<180^2 then swat(self,p) end
	end
	for _,p in player.Iterator() do
		if captain(p) and p:GetPos():DistToSqr(self:GetPos())<180^2 then swat(self,p) end
	end
	if cvars.Bool("pik_shakeoff") then self:Release(true) end
	self.Hits=0
end

-- The seven contact spheres travel with the two tongue branches.
function ENT:Feed(bite)
	local bitten={}
	for i,name in ipairs(MOUTH_ATTACHMENTS) do
		local pos=at(self,name)
		if bite then
			for _,p in player.Iterator() do
				if captain(p) and not bitten[p] and p:WorldSpaceCenter():DistToSqr(pos)<60^2 then
					impact(self,p,10)
					bitten[p]=true
				end
			end
		elseif not IsValid(self.Mouth[i]) then
			for j=1,PikminCount do
				local p=PikminList[j]
				if live(p) and not p.Attacking and p:WorldSpaceCenter():DistToSqr(pos)<60^2 then
					self:HoldInMouth(p,i)
					break
				end
			end
		end
	end
end

-- Keep captain colors stable across distance changes; with extra players, pick the less-used color.
function ENT:NearestCaptain()
	local best,dist=nil,800^2
	for _,p in player.Iterator() do
		if not self.Colors[p] then
			local red,blue=0,0
			for other,color in pairs(self.Colors) do
				if IsValid(other) then
					if color==1 then red=red+1 else blue=blue+1 end
				end
			end
			self.Colors[p]=red<=blue and 1 or 2
		end
		if captain(p) then
			local d=p:GetPos():DistToSqr(self:GetPos())
			if d<dist or (d==dist and p==self.Target) then best,dist=p,d end
		end
	end
	return best
end

function ENT:InReach(p)
	local diff=p:GetPos()-self:GetPos()
	return math.abs(diff.z)<100 and diff:LengthSqr()<340^2
		and flat(diff):GetNormalized():Dot(self:GetForward())>=math.cos(math.rad(30))
end
function ENT:CanStrike()
	if IsValid(self.Target) and self:InReach(self.Target) then return true end
	for i=1,PikminCount do
		local p=PikminList[i]
		if live(p) and not p.Attacking and self:InReach(p) then return true end
	end
end

local last={run=59,srun=39,sturn=39,attack=79,flick=24,eat=59,dead=169,
	fsearch=14,search=59,outview=59}
local moving={run=true,srun=true,sturn=true}
local cues={attack={{2,"open"},{2,"attack"},{36,"sting"}},flick={{2,"flick"}},
	fsearch={{3,"search"}},search={{45,"search"}},outview={{32,"off"}}}

function ENT:Enter(state)
	if moving[state]~=moving[self.State] then self:Loop(moving[state] and "slide" or nil) end
	self.State=state
	self.Frame=0
	self:ResetSequence(self:LookupSequence(state))
	self:ResetSequenceInfo()
	self:SetPlaybackRate(0)
	self:SetCycle(0)
	if state=="dead" then
		self.Dying=true
		self.PikIgnore=true
		self:SetNotSolid(true)
		self:SetNW2Bool("PikminLifeHidden",true)
		self:SetNWBool("PikminBossDefeated",true)
		self:SetNWBool("PikminBossActive",false)
		self:Release(false)
		self:ReleaseMouth()
		self:SetSkin(0)
		self.Target=nil
		cue(self,"dead")
	elseif state=="attack" then
		self:SetNWString("PikminBossMusicState","attack")
	elseif state=="flick" then
		if self:WaterLevel()>0 then fx({0x1DB,0x1DC,0x1DD},self:GetPos()) end
		self:SetNWString("PikminBossMusicJumpTo","flick")
		self:SetNWInt("PikminBossMusicJump",self:GetNWInt("PikminBossMusicJump",0)+1)
	elseif state=="outview" or state=="search" then
		self:SetSkin(0)
	elseif state=="fsearch" then
		self:SetNWString("PikminBossMusicState","intro")
	end
end

function ENT:Initialize()
	self:SetModel(self.Model)
	self:SetMoveType(MOVETYPE_NONE)
	self:SetMaxHealth(HP)
	self:SetHealth(HP)
	self.Home=self:GetPos()
	self.LastThink=CurTime()
	self.Mouth,self.Latched,self.Hits={},{},0
	self.Colors=setmetatable({},{__mode="k"})
	self.NextPing=0
	self:SetNWBool("PikminBossActive",true)
	self:SetNWBool("PikminBossDefeated",false)
	self:SetNWString("PikminBossMusicState","")
	self:Enter("run")
	self:Tail()
	self:SetSurroundingBounds(Vector(-500,-500,-100),Vector(500,500,400))
end

function ENT:Travel(dt)
	local pos=self:GetPos()
	local target=self.Target
	local goal
	if target then
		goal=target:GetPos()
		local fromHome=flat(goal-self.Home)
		if fromHome:LengthSqr()>900^2 then goal=self.Home+fromHome:GetNormalized()*900 end
	else
		if not self.Goal or flat(self.Goal-pos):LengthSqr()<60^2 then
			self.Goal=self.Home+Angle(0,math.Rand(0,360),0):Forward()*600
		end
		goal=self.Goal
	end
	local delta=flat(goal-pos)
	if delta:LengthSqr()<1 then return end
	local yaw=self:GetAngles().y
	local diff=math.NormalizeAngle(delta:Angle().y-yaw)
	local turn=target and (math.abs(diff)>30 or self.State=="sturn" and math.abs(diff)>10)
	local state=turn and "sturn" or target and "srun" or "run"
	if self.State~=state then self:Enter(state) end
	local rate=target and 2.5 or 1
	local step=math.Clamp(diff*(target and 0.05 or 0.1),-rate,rate)*dt*30
	self:SetAngles(Angle(0,yaw+step,0))
	if turn or math.abs(diff)>60 then return end
	local direction=self:GetForward()
	if not target then
		self.WalkPhase=(self.WalkPhase or 0)+dt*30*0.05
		direction=Angle(0,yaw+step+10*math.sin(self.WalkPhase),0):Forward()
	end
	local dest=floorAt(pos+direction*math.min(delta:Length(),dt*(target and 170 or 30)))
	if dest and math.abs(dest.z-pos.z)<24 then
		local tr=util.TraceHull({start=pos,endpos=dest,mins=Vector(-90,-90,24),
			maxs=Vector(90,90,120),mask=MASK_SOLID,filter=obstacle})
		if not tr.Hit and not tr.StartSolid then self:SetPos(dest) return end
	end
	self.Goal=nil
end
function ENT:FinishDeath()
	local body=ents.Create("prop_physics")
	if IsValid(body) then
		body:SetModel(self.CarcassModel)
		-- The carry mesh is centered on the final gill, offset from the tail joint.
		local tail=self:GetPos()-self:GetForward()*81.64+self:GetRight()*9.98
		body:SetPos(floorAt(tail) or tail)
		body:SetAngles(self:GetAngles())
		self:SetNotSolid(true)
		body:Spawn()
		if IsValid(body) then
			body.CarryOnion=true
			PikminPrepareCarcass(body,3,6,25)
			TransferUndoAndCleanup(self,body)
		end
	end
	self:Remove()
end


function ENT:Decide(dt,stuck)
	local threshold=stuck<3 and 10 or stuck<6 and 13 or stuck<9 and 16 or 20
	if self.Hits>=threshold and cvars.Bool("pik_shakeoff") then self:Enter("flick") return end
	local target=self:NearestCaptain()
	if target~=self.Target or (target and self:GetSkin()==0) then
		local previous=self.Target
		self.Target=target
		self.Goal=nil
		self:Enter(not target and "outview" or previous and "search" or "fsearch")
	elseif self:CanStrike() then
		self:Enter("attack")
	else
		self:Travel(dt)
	end
end

function ENT:Animate(dt)
	local state=self.State
	local old=self.Frame
	local frame=math.min(last[state],old+dt*30)
	self.Frame=frame
	self:SetCycle(frame/last[state])
	local function crossed(f) return old<f and frame>=f end
	for _,k in ipairs(cues[state] or {}) do
		if crossed(k[1]) then cue(self,k[2]) end
	end
	if state=="attack" then
		if frame>=39 and old<66 then self:Feed(false) end
		if crossed(40) then
			local pos=at(self,"tongue")
			fx({0x1D3},pos)
			shake(pos,2)
		end
		if crossed(50) then self:Feed(true) end
		if crossed(66) then self:Flick() end
	elseif state=="flick" and crossed(9) then
		self:Flick()
	elseif state=="dead" then
		if crossed(83) and self:WaterLevel()>0 then fx({0x1DB,0x1DC,0x1DD},self:GetPos()) end
		if crossed(110) then
			fx({0x1D5},self:GetPos())
			cue(self,"melt")
		end
		if crossed(113) then self:DrawShadow(false) end
	end
	if frame<last[state] then return end
	if moving[state] then
		self.Frame=0
		self:SetCycle(0)
		return
	end
	if state=="dead" then self:FinishDeath() return end
	if state=="attack" and self:IsSwallowPikmin() then self:Enter("eat") return end
	if state=="eat" then self:SwallowPikmin() end
	if self:Health()<=0 then self:Enter("dead") return end
	if state=="fsearch" or state=="search" then
		if IsValid(self.Target) and captain(self.Target) and self.Target:GetPos():DistToSqr(self:GetPos())<800^2 then
			self:SetSkin(self.Colors[self.Target])
			self.NextPing=0
		end
	end
	self:SetNWString("PikminBossMusicState",IsValid(self.Target) and "main" or "")
	self:Enter(self.Target and "srun" or "run")
end

function ENT:Think()
	local now=CurTime()
	local dt=math.Clamp(now-self.LastThink,0,0.1)
	self.LastThink=now
	if not self.Dying and self:Health()<=0 then self:Enter("dead") end
	if self.Dying or not disabled:GetBool() then
		if not self.Dying then
			local stuck=self:Tail() or 0
			if moving[self.State] then self:Decide(dt,stuck) end
			if self:GetSkin()>0 and IsValid(self.Target) and captain(self.Target) and now>=self.NextPing then
				cue(self,self:GetSkin()==1 and "red" or "blue")
				self.NextPing=now+1
			end
			self:SetNW2Float("PikminLifeRatio",math.max(0,self:Health()/HP))
		end
		self:Animate(dt)
	end
	if IsValid(self) then self:NextThink(now) end
	return true
end
function ENT:RunBehaviour() while true do coroutine.wait(1) end end
function ENT:BodyUpdate() end
function ENT:OnKilled() self:SetHealth(0) end
function ENT:OnRemove()
	self:Loop()
	self:Release(false)
	self:ReleaseMouth()
end
