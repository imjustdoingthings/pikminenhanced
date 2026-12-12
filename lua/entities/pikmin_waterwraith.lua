AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_waterwraith"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.PikminBoss = true
ENT.Model = "models/pikmin/enemies/waterwraith.mdl"
ENT.LifeGaugeHeight = 235
ENT.RenderGroup = RENDERGROUP_TRANSLUCENT

-- Body and rollers share an origin at the front axle; animations run at 30 Hz and 2x scale.
local FALL_TIME, DELAY, HEIGHT = 1.35, 1.25, 2200
local ROLLER_MODEL = "models/pikmin/enemies/rollers.mdl"
local function OnFoot(seq)
	return seq == "run" or seq == "walk" or seq == "wait" or seq == "wait2"
		or seq == "bend2" or seq == "flick2" or seq == "dead"
end

if SERVER then
	AddCSLuaFile("pikmin_waterwraith_scales.lua")
	AddCSLuaFile("pikmin_waterwraith_rollers_scales.lua")
end

if CLIENT then
	local body = include("pikmin_waterwraith_scales.lua")
	local tyres = include("pikmin_waterwraith_rollers_scales.lua")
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

	local function ApplyScales(self, tracks)
		local seq = self:GetSequence()
		if seq ~= self.ScaleSeq then
			self.ScaleSeq = seq
			self.ScaleData = tracks[self:GetSequenceName(seq)]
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
		self:AddCallback("BuildBonePositions", function(ent) ApplyScales(ent, body) end)
		self:SetRenderBounds(Vector(-400,-400,-80), Vector(400,400,HEIGHT + 500))
		self.RollCycle = 0
	end

	local function FallOffset(time)
		local t = math.Clamp(time / FALL_TIME, 0, 1)
		return Vector(0, 0, HEIGHT * (1 - t * t))
	end

	function ENT:DrawRollers()
		local seq = self:GetSequenceName(self:GetSequence())
		if OnFoot(seq) then return end
		local elapsed = CurTime() - self:GetNWFloat("RollerDrop", CurTime())
		if seq == "land" and elapsed < 0 then return end
		if not IsValid(self.Rollers) then
			self.Rollers = ClientsideModel(ROLLER_MODEL)
			if not IsValid(self.Rollers) then return end
			self.Rollers:SetNoDraw(true)
			self.Rollers:AddCallback("BuildBonePositions", function(ent) ApplyScales(ent, tyres) end)
		end
		local r = self.Rollers
		local pos = self:GetPos()
		local anim, cycle = "spin", self.RollCycle
		if seq == "move" and self.LastPos then
			self.RollCycle = (self.RollCycle + pos:Distance(self.LastPos) / (2 * math.pi * 41.25)) % 1
			cycle = self.RollCycle
		elseif seq == "recover" or seq == "flick" then
			anim, cycle = seq, self:GetCycle()
		elseif seq == "getoff" then
			anim, cycle = seq, math.min(1, self:GetCycle() * 44 / 37)
		end
		self.LastPos = pos
		r:SetPos(seq == "land" and pos + FallOffset(elapsed) or pos)
		r:SetAngles(self:GetAngles())
		if r.Motion ~= anim then
			r.Motion = anim
			r:ResetSequence(r:LookupSequence(anim))
			r:SetPlaybackRate(0)
		end
		r:SetCycle(cycle)
		r:SetupBones()
		r:DrawModel()
	end

	function ENT:Draw()
		self:DrawRollers()
		if self:GetSequenceName(self:GetSequence()) == "land" then
			local t = CurTime() - self:GetNWFloat("RollerDrop", CurTime()) - DELAY
			if t < 0 then return end
			self:SetRenderOrigin(self:GetPos() + FallOffset(t))
		end
		self:DrawModel()
		self:SetRenderOrigin(nil)
	end

	ENT.DrawTranslucent = ENT.Draw

	function ENT:Think()
		local seq = self:GetSequenceName(self:GetSequence())
		if self.TrailSeq == seq then return end
		self.TrailSeq = seq
		if self.Trail then self.Trail:Stop() self.Trail = nil end
		if self.Dust then self.Dust:Stop() self.Dust = nil end
		if not PikminJPA then return end
		if seq == "move" or seq == "run" or seq == "walk" then
			local opts = {ent = self, offset = Vector(seq == "move" and -105 or 0,0,3)}
			self.Trail = PikminJPA.Create("waterwraith", seq == "move" and 0x299 or 0x29C, self:GetPos(), opts)
			if seq == "move" then self.Dust = PikminJPA.Create("waterwraith", 0x2A0, self:GetPos(), opts) end
		end
	end

	function ENT:OnRemove()
		if IsValid(self.Rollers) then self.Rollers:Remove() end
		if self.Trail then self.Trail:Stop() end
		if self.Dust then self.Dust:Stop() end
	end
	return
end

local AI_OFF, IGNORE = GetConVar("ai_disabled"), GetConVar("ai_ignoreplayers")
local SOUND = "pikmin/enemies/waterwraith/"
local FALL_SOUND = SOUND .. "fall.wav"
util.PrecacheSound(FALL_SOUND)
local frames = {land=30, recover=133, move=30, bend=25, bend2=23, flick=46,
	flick2=46, getoff=45, run=12, walk=45, wait=32, wait2=33, dead=127}
local loops = {move={0,29}, run={0,11}, walk={7,36}, wait={8,27},
	wait2={9,28}, bend={5,24}, bend2={3,22}}
-- Sound cues and animation key events (* denotes a state action).
local keys = {
	land={{4,"land"},{4,"*land"},{5,"crash",65,100}},
	recover={{1,"drop"},{14,"*flick"},{41,"*flick"},{43,"*slam"},{50,"*music"}},
	bend={{3,"damage"},{4,"*bend"}}, bend2={{1,"damage"},{2,"*bend"}},
	flick={{2,"flick"},{10,"*flick"}}, flick2={{2,"flick"},{12,"*flick"}},
	getoff={{1,"getoff"},{1,"break",70},{5,"*flick"},{13,"*shake"},{21,"*shake"},
		{26,"*shake"},{42,"splash",100,100},{43,"splash",100,100}},
	run={{5,"step"},{11,"step"}}, walk={{5,"step",70},{20,"step",70},{35,"step",70}},
	wait={{7,"step",80}}, wait2={{5,"step",100,100},{8,"step",100,80},{16,"wait",100,80},{26,"wait"}},
	dead={{1,"dead"},{14,"*shake"},{65,"*shake"},{102,"*shake"},{125,"*dissolve"}}
}
function ENT:SpawnFunction(ply, tr, class)
	if not tr.Hit or tr.HitSky then return end

	local enemy = ents.Create(class)
	if not IsValid(enemy) then return end

	enemy:SetPos(tr.HitPos + tr.HitNormal * 2)
	enemy:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
	enemy:Spawn()
	return enemy
end

function ENT:GetAttackers()
	local attackers = {}
	for _, child in ipairs(self:GetChildren()) do
		if child.Attacking and child.AttackTarget == self then
			attackers[#attackers + 1] = child
		end
	end
	return attackers
end

local function Live(p)
	return IsValid(p) and not p.Dead and not p.IsHeldForThrow and not p:GetCrushed() and not p:GetBuried()
end

function ENT:Initialize()
	self:SetModel(self.Model)
	self:SetCollisionBounds(Vector(-42,-42,0), Vector(42,42,180))
	self:SetMaxHealth(1800)
	self:SetHealth(1800)
	self:SetNWBool("PikminBossActive", true)
	self:SetNWBool("PikminBossDefeated", false)
	self:SetNW2Bool("PikminLifeHidden", true)
	self.LastThink = CurTime()
	self.DropStart = self.LastThink + 0.25
	self:SetNWFloat("RollerDrop", self.DropStart)
	self:SetNotSolid(true)
	self.Hits, self.NextCrush = 0, {}
	self.loco:SetStepHeight(18)
	self.loco:SetDeathDropHeight(400)
	self.loco:SetAcceleration(1600)
	self.loco:SetDeceleration(2000)
	self:Motion("land")
end

function ENT:FX(ids, x, z, duration)
	if PikminJPA then
		PikminJPA.Play("waterwraith", ids, self:LocalToWorld(Vector(x or 0,0,z or 0)), 1, nil, duration)
	end
end

function ENT:JumpMusic(to)
	self:SetNWString("PikminBossMusicJumpTo", to)
	self:SetNWInt("PikminBossMusicJump", self:GetNWInt("PikminBossMusicJump",0) + 1)
end

function ENT:Flick()
	for _, p in ipairs(self:GetAttackers()) do p:ShakeOff() end
	self.Hits = 0
end

function ENT:Motion(name, start)
	local old = self.State
	self.State, self.Frame = name, start or 0
	local seq = self:LookupSequence(name)
	self:ResetSequence(seq)
	self:ResetSequenceInfo()
	self:SetPlaybackRate(0)
	self:SetCycle(self.Frame / (frames[name]-1))
	-- Pikmin clear ignored attack targets each Think. Keep them attached
	-- until the flick key, then block new latches until the bend resumes.
	self.PikIgnore = name ~= "bend" and name ~= "bend2" and name ~= "flick" and name ~= "flick2"
	self:SetMaterial(not self.PikIgnore
		and "models/pikmin/enemies/waterwraith/solid" or "")
	if self.Roll then self.Roll:Stop() self.Roll = nil end
	if name == "move" then
		self.Roll = CreateSound(self, SOUND .. "roll.wav")
		self.Roll:PlayEx(0.8,100)
	elseif name == "recover" then
		if old ~= "land" then self:JumpMusic("attack") end
		self:Flick()
		self:FX({0x2A1})
	elseif name == "getoff" then
		self:FX({0x29D,0x29E,0x29F},0,41)
		self:FX({0x29D,0x29E,0x29F},-105,41)
		self:SetNW2Bool("PikminLifeHidden", true)
		self:Flick()
		self:SetNWString("PikminBossMusicState","ww")
	elseif name == "flick" or name == "flick2" then
		self:JumpMusic(name == "flick2" and "ww_flick" or "flick")
		self:FX({0x2AE},0,70,14)
	elseif name == "dead" then
		self:Flick()
		self:SetNWInt("PikminBossStuck",0)
		self:SetNW2Bool("PikminLifeHidden",true)
		self:SetNWBool("PikminBossDefeated",true)
		self:SetNWBool("PikminBossActive",false)
		self:SetNotSolid(true)
		self:FX({0x297})
	end
	if name ~= "move" and name ~= "run" and name ~= "walk" then
		self.loco:SetDesiredSpeed(0)
		self.loco:SetVelocity(vector_origin)
	end
end

-- Purple slams already arrive as DMG_BLAST; direct hits also work when ground-pound is off.
function ENT:Solidify()
	if self.State == "move" or self.State == "run" or self.State == "walk"
		or self.State == "wait" or self.State == "wait2" then
		self.Frozen, self.Running, self.Hits = 0, 0, 0
		self:Motion(self.Broken and "bend2" or "bend")
	end
end

hook.Add("EntityTakeDamage","PikminWaterwraithDamage",function(ent,dmg)
	if ent:GetClass() ~= "pikmin_waterwraith" then return end
	dmg:SetDamageForce(vector_origin)
	local p = dmg:GetInflictor()
	local pik = IsValid(p) and p:GetClass() == "pikmin"
	if pik and p.Color == 4 and (p.Thrown or dmg:IsDamageType(DMG_BLAST)) then ent:Solidify() end
	if ent.State ~= "bend" and ent.State ~= "bend2" then return true end
	if pik then ent.Hits = ent.Hits + 1 end
	if dmg:GetDamage() >= ent:Health() then
		-- Keep the NextBot alive through the break and dissolution clips.
		ent:SetHealth(0)
		ent:Motion(ent.Broken and "dead" or "getoff")
		return true
	end
end)

function ENT:OnKilled()
	if self.State ~= "dead" and self.State ~= "getoff" then
		self:Motion(self.Broken and "dead" or "getoff")
	end
end

function ENT:OnContact(p)
	if not IsValid(p) or p:GetClass() ~= "pikmin" or not Live(p) or p.Attacking then return end
	if p.Color == 4 and (p.Thrown or p.IsGroundPounding) then self:Solidify() end
	if not self.PikIgnore then
		p:StartTouch(self)
	elseif p.Thrown and p.Color ~= 4 and not p.ShakingOff and IsValid(p.Phys) then
		-- Non-Purples bounce off the liquid body.
		p.Thrown = false
		p.AttackTarget = nil
		local dir = p:GetPos() - self:GetPos()
		dir.z = 0
		dir:Normalize()
		p.Phys:SetVelocity(dir * 250 + Vector(0,0,180))
		self:EmitSound(SOUND .. "reject.wav",75,100)
	end
end

-- The NextBot hull is axis aligned. Test each axle in local space, including
-- the rear roller and both ends outside the central hull.
local function UnderRoller(v, frontOnly)
	return math.abs(v.y) <= 78 and v.z >= -24 and v.z <= 78
		and (math.abs(v.x) <= 48 or (not frontOnly and math.abs(v.x + 105) <= 48))
end

function ENT:Contacts(crush,frontOnly)
	if AI_OFF:GetBool() then return end
	for i = PikminCount,1,-1 do
		local p = PikminList[i]
		if Live(p) and p:GetParent() ~= self and self:GetPos():DistToSqr(p:GetPos()) < 300*300 then
			local v = self:WorldToLocal(p:GetPos())
			if (p.Thrown or p.IsGroundPounding) and math.abs(v.y) < 90
				and v.x > (self.Broken and -55 or -145) and v.x < 45 and v.z >= 0 and v.z < 215 then
				self:OnContact(p)
				if self.State == "bend" then crush = false end
			elseif crush and p.Color ~= 7 and p.Color ~= 8 and UnderRoller(v,frontOnly) then
				p:Squish(self)
			end
		end
	end
	if not crush or IGNORE:GetBool() then return end
	for _,ply in player.Iterator() do
		if ply:Alive() and not ply:GetNWBool("ispikmin") and CurTime() >= (self.NextCrush[ply] or 0)
			and UnderRoller(self:WorldToLocal(ply:GetPos()),frontOnly) then
			self.NextCrush[ply] = CurTime() + 0.6
			local d = DamageInfo()
			d:SetDamage(35)
			d:SetDamageType(DMG_CRUSH)
			d:SetAttacker(self)
			d:SetInflictor(self)
			ply:TakeDamageInfo(d)
		end
	end
end

function ENT:Key(event)
	local k = event[2]
	if k:sub(1,1) ~= "*" then
		self:EmitSound(SOUND .. k .. ".wav",85,event[3] or 100,(event[4] or 127)/127,CHAN_AUTO)
	elseif k == "*music" then
		self:SetNWString("PikminBossMusicState","intro")
	elseif k == "*flick" then
		self:Flick()
		self.PikIgnore = true
	elseif k == "*dissolve" then
		self:FX({0x298})
	else
		util.ScreenShake(self:GetPos(),7,9,0.45,1300)
		if k == "*bend" then self:FX({0x295,0x296},-40,50) end
		if k == "*land" or k == "*slam" then
			self:FX({0x29A,0x29B})
			self:Contacts(true,k == "*slam")
		end
	end
end

function ENT:EndMotion()
	local s = self.State
	if s == "land" then self:Motion("recover")
	elseif s == "recover" then
		self:SetNW2Bool("PikminLifeHidden",false)
		self:Motion("move")
	elseif s == "bend" then self:Motion("recover")
	elseif s == "bend2" or s == "wait2" then self:Flick() self:Motion("run")
	elseif s == "flick" then self:Motion("bend",5)
	elseif s == "flick2" then self:Motion("bend2",3)
	elseif s == "getoff" then
		self.Broken, self.Running = true, 0
		self:SetMaxHealth(1500)
		self:SetHealth(1500)
		self:SetNW2Float("PikminLifeRatio",1)
		self:SetNW2Bool("PikminLifeHidden",false)
		self:Motion("run")
	elseif s == "dead" then self:Remove() end
end

function ENT:Advance(dt)
	local s = self.State
	local loop = loops[s]
	if s == "bend" or s == "bend2" then
		self.Frozen = self.Frozen + dt * 30
		if self.Frozen >= 200 then loop = nil end
	elseif s == "wait2" then
		self.Rest = self.Rest + dt * 30
		if self.Rest >= 200 then loop = nil end
	end
	local last = loop and loop[2] or frames[s]-1
	local nextFrame = self.Frame + dt * 30
	for _,event in ipairs(keys[s] or {}) do
		if self.Frame < event[1] and nextFrame >= event[1] then self:Key(event) end
	end
	if nextFrame >= last then
		if not loop then self:EndMotion() return end
		nextFrame = loop[1] + nextFrame - last
		for _,event in ipairs(keys[s] or {}) do
			if loop[1] < event[1] and nextFrame >= event[1] then self:Key(event) end
		end
	end
	self.Frame = nextFrame
	self:SetCycle(nextFrame / (frames[s]-1))
end

-- Local steering keeps the encounter playable on sandbox maps without a nav mesh.
function ENT:Travel(dt)
	local pos = self:GetPos()
	local target, distance
	local function Consider(p)
		local d = pos:DistToSqr(p:GetPos())
		if not distance or d < distance then target, distance = p, d end
	end
	if not IGNORE:GetBool() then
		for _,ply in player.Iterator() do
			if ply:Alive() and not ply:GetNWBool("ispikmin") then Consider(ply) end
		end
	end
	if not self.Broken or not target then
		for i = 1,PikminCount do
			local p = PikminList[i]
			if Live(p) and p:GetParent() ~= self then Consider(p) end
		end
	end

	local speed = 240
	if self.Broken then
		local mode = (not target or distance > 1600^2) and "wait" or (distance > 800^2 and "walk" or "run")
		if mode ~= self.State then self:Motion(mode) end
		self.Running = mode == "run" and self.Running + dt * 30 or 0
		if self.Running >= 200 then
			self.Rest, self.Running = 0, 0
			self:Motion("wait2")
			return
		end
		if mode == "wait" then return end
		speed = mode == "walk" and 100 or 500
	end

	local yaw = self:GetAngles().y
	local desired = yaw
	if target then
		local dir = target:GetPos() - pos
		if self.Broken then dir = -dir end
		desired = dir:Angle().y
	end
	local fwd = self:GetForward()
	local obstacle = util.TraceHull({
		start = pos + Vector(0,0,18), endpos = pos + fwd * 95 + Vector(0,0,18),
		mins = Vector(-42,-42,0), maxs = Vector(42,42,140), mask = MASK_NPCSOLID_BRUSHONLY
	})
	if obstacle.Hit and CurTime() >= (self.TurnUntil or 0) then
		self.TurnYaw = yaw + 125
		self.TurnUntil = CurTime() + (self.Broken and 0.35 or 1.4)
	end
	if CurTime() < (self.TurnUntil or 0) then desired = self.TurnYaw end
	local delta = math.NormalizeAngle(desired - yaw)
	local limit = (self.Broken and 30 or 3) * dt * 30
	local turn = delta * math.min(1,(self.Broken and 0.2 or 0.04) * dt * 30)
	self:SetAngles(Angle(0,yaw + math.Clamp(turn,-limit,limit),0))
	self.loco:SetDesiredSpeed(speed)
	self.loco:Approach(pos + self:GetForward() * 300,1)
end

function ENT:Think()
	local now = CurTime()
	local dt = math.Clamp(now - self.LastThink,0,0.1)
	self.LastThink = now
	local velocity = self.loco:GetVelocity()
	if velocity.z > 0 then
		velocity.z = 0
		self.loco:SetVelocity(velocity)
	end
	self:NextThink(now)
	if self.State == "land" then
		local elapsed = now - self.DropStart
		-- Play roller drop sound on a separate channel so overlapping whistles don't cut it off.
		if elapsed >= 0 and not self.RollersReleased then
			self.RollersReleased = true
			self:EmitSound(FALL_SOUND,90,100,1,CHAN_ITEM)
		end
		if elapsed >= DELAY and not self.BodyReleased then
			self.BodyReleased = true
			self:EmitSound(FALL_SOUND,90,100,1,CHAN_BODY)
		end
		if elapsed >= FALL_TIME and not self.Landed then
			self.Landed = true
			self:SetNotSolid(false)
			self:EmitSound(SOUND .. "impact.wav",90,100)
			util.ScreenShake(self:GetPos(),9,10,0.5,1500)
			self:Contacts(true)
		end
		if elapsed < FALL_TIME + DELAY then return true end
	end
	if self.State ~= "dead" and AI_OFF:GetBool() and self.State ~= "land" then
		self.loco:SetDesiredSpeed(0)
		return true
	end
	if self.State ~= "dead" and (self.State == "move" or self.State == "bend" or OnFoot(self.State)) then
		self:Contacts(self.State == "move")
	end
	local stuck = #self:GetAttackers()
	if self:GetNWInt("PikminBossStuck",0) ~= stuck then self:SetNWInt("PikminBossStuck",stuck) end
	if self.State == "move" or self.State == "run" or self.State == "walk" or self.State == "wait" then
		self:Travel(dt)
	elseif self.State == "bend" or self.State == "bend2" then
		local threshold = stuck < 5 and 10 or stuck < 6 and 13 or stuck < 9 and 16 or 20
		if stuck > 0 and self.Hits > threshold then self:Motion(self.Broken and "flick2" or "flick") end
	end
	self:Advance(dt)
	return true
end

function ENT:BodyUpdate()
	-- Advance drives the cycle and key events together.
end

function ENT:RunBehaviour()
	while true do coroutine.wait(1) end
end

function ENT:OnRemove()
	if self.Roll then self.Roll:Stop() end
	self:Flick()
end
