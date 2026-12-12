AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_breadbug"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.Model = "models/pikmin/enemies/breadbug.mdl"
ENT.CarcassModel = "models/pikmin/enemies/breadbug_dead.mdl"
ENT.NestModel = "models/pikmin/enemies/breadbug_nest.mdl"
ENT.ScaleFile = "pikmin_breadbug_scales.lua"
ENT.LifeGaugeHeight = 90

if SERVER then
	AddCSLuaFile("pikmin_breadbug_scales.lua")
	AddCSLuaFile("pikmin_giant_breadbug_scales.lua")
end

if CLIENT then
	-- bone scale tracks from the animations (applied at draw time)
	local SCALE_TABLES = {}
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
		local tab = SCALE_TABLES[self.ScaleFile]
		if tab == nil then
			tab = include(self.ScaleFile) or false
			SCALE_TABLES[self.ScaleFile] = tab
		end
		if not tab then return end
		local seq = self:GetSequence()
		if seq ~= self.ScaleSeq then
			self.ScaleSeq = seq
			self.ScaleData = tab[self:GetSequenceName(seq)]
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

	function ENT:Draw()
		self:DrawModel()
	end
	return
end

-- Breadbug (also base class for Giant Breadbug, 30 Hz animation timings)
-- Wanders around its nest, drags carryables home (playing tug-of-war with Pikmin),
-- eats food in the nest or hoards props (up to 15), and takes damage from explosions,
-- Pikmin landing on its back, or getting dragged into an Onion.

local UNIT = 2
local FRAME = 1 / 30
local MAX_HELD_TREASURES = 15
local WANDER_RADIUS = 400 * UNIT
local SHAPE_PIKMIN_PURPLE = 4

-- per-variant stats (overridden by pikmin_giant_breadbug.lua)
ENT.P = {
	health = 1100,
	moveSpeed = 60,
	turnRate = 0.1,
	turnMax = 3,
	fastTurnRate = 0.2,
	fastTurnMax = 5,
	carrySpeed = 35,
	suckDamage = 1000,          -- slammed down after an Onion sucks its target in
	pressDamage = 200,
	waitTime = 0,               -- frames
	hideTime = 150,             -- frames
	maxCarryWeight = 11,        -- regular Breadbug takes items lighter than this
	homeRadius = 15,
	searchDistance = 500,
	searchAngle = 120,
	walkAnimSpeed = 2,
	nestScale = 1,
	carrySizeDiff = 20,
	slowRange = 100,            -- half speed near a waypoint
	bounceEffect = 0.6,
	appearEffect = 1.0,
	giant = false,
	soundLevel = 75,
	hullRadius = 24,
	hullHeight = 56,
	carcassMin = 3,
	carcassMax = 6,
	carcassSprouts = 4,
}

-- regular Breadbug only targets items lighter than maxCarryWeight
function ENT:CanTargetWeight(minWeight)
	return self.P.maxCarryWeight > minWeight
end

-- Animations (30 fps): keys = { [frame] = key event number }
local ANIM_FPS = 30
ENT.ANIMS = {
	dead   = { seq = "dead",   frames = 99 },
	walk   = { seq = "walk",   frames = 54, loop = { 10, 39 } },
	back   = { seq = "back",   frames = 49, loop = { 10, 39 } },
	pulled = { seq = "pulled", frames = 49, loop = { 5, 10 } },
	appear = { seq = "appear", frames = 69 },
	hide   = { seq = "hide",   frames = 49, keys = { [20] = 2 } },
	damage = { seq = "damage", frames = 54 },
	carry  = { seq = "carry",  frames = 39, loop = { 10, 29 } },
	wait   = { seq = "wait",   frames = 59, loop = { 10, 49 } },
}

-- Sound cues: { frame, sound, pitch, volume (0-127) }
local SND = "pikmin/enemies/breadbug/"
ENT.SOUNDS = {
	walk = SND .. "walk.wav",
	breath = SND .. "breath.wav",
	pull = SND .. "pull.wav",
	dead = SND .. "dead.wav",
	damage = SND .. "damage.wav",
	down = SND .. "down.wav",
	loose_item = SND .. "loose_item.wav",
}
ENT.CUES = {
	dead = { { 5.3, "dead", 1.0, 127 }, { 67.7, "down", 1.83, 96 } },
	walk = { { 14, "walk", 1.21, 100 }, { 28.9, "walk", 1.21, 100 }, { 46, "walk", 1.21, 100 } },
	back = { { 19.8, "walk", 1.225, 90 }, { 39, "walk", 1.225, 84 }, { 48.3, "walk", 1.225, 80 } },
	pulled = { { 17.7, "pull", 1.0, 127 }, { 27.4, "breath", 1.0, 127 } },
	appear = { { 11.2, "walk", 1.122, 73 }, { 11.7, "walk", 1.107, 80 }, { 47.6, "breath", 1.195, 127 } },
	hide = { { 10.1, "breath", 1.141, 127 }, { 17.1, "walk", 1.21, 63 }, { 27.2, "walk", 1.225, 64 } },
	damage = { { 1, "damage", 0.9, 127 } },
}

local AI_DISABLED = GetConVar("ai_disabled")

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

local function Flat(v)
	return Vector(v.x, v.y, 0)
end

local function YawDir(yaw)
	local r = math.rad(yaw)
	return Vector(math.cos(r), math.sin(r), 0)
end

local function IsPikmin(ent)
	return IsValid(ent) and ent:GetClass() == "pikmin"
end

-- ignore direct Pikmin attacks; only explosions and thrown Pikmin landing on its back hurt it
hook.Add("EntityTakeDamage", "PikminBreadbugDamage", function(ent, dmgInfo)
	if not ent.PikminBreadbug then return end
	dmgInfo:SetDamageForce(vector_origin)
	if ent.State == "dead" or ent.Hidden or ent.State == "appear" then
		dmgInfo:SetDamage(0)
		return true
	end
	local inflictor = dmgInfo:GetInflictor()
	if dmgInfo:IsDamageType(DMG_BLAST) then
		if IsPikmin(inflictor) then
			ent:PressCallBack(inflictor)
			dmgInfo:SetDamage(0)
			return true
		end
		ent.PendingBombDamage = (ent.PendingBombDamage or 0) + dmgInfo:GetDamage()
		dmgInfo:SetDamage(0)
		return true
	end
	dmgInfo:SetDamage(0)
	return true
end)

-- don't collide with whatever it's holding
hook.Add("ShouldCollide", "PikminBreadbugHeld", function(a, b)
	if (a.PikminBreadbug and a.CarryObj == b) or (b.PikminBreadbug and b.CarryObj == a) then
		return false
	end
end)

function ENT:SpawnFunction(ply, tr, class)
	if not tr.Hit or tr.HitSky then return end

	local enemy = ents.Create(class)
	if not IsValid(enemy) then return end

	enemy:SetPos(tr.HitPos + tr.HitNormal * 4)
	enemy:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
	enemy:Spawn()
	return enemy
end

function ENT:Initialize()
	local P = self.P
	self:SetModel(self.Model)
	self.CollisionMins = Vector(-P.hullRadius, -P.hullRadius, 0)
	self.CollisionMaxs = Vector(P.hullRadius, P.hullRadius, P.hullHeight)
	self:SetCollisionBounds(self.CollisionMins, self.CollisionMaxs)
	self:SetCustomCollisionCheck(true)
	self:SetMaxHealth(P.health)
	self:SetHealth(P.health)

	self.PikminBreadbug = true
	self.TURN_RATE = P.turnRate
	self.TURN_MAX = math.rad(P.turnMax)
	self.FAST_TURN_RATE = P.fastTurnRate
	self.FAST_TURN_MAX = math.rad(P.fastTurnMax)
	self.CSD = P.carrySizeDiff * UNIT

	local ground = util.TraceLine({ start = self:GetPos() + Vector(0, 0, 20), endpos = self:GetPos() - Vector(0, 0, 200),
		filter = self, mask = MASK_NPCSOLID_BRUSHONLY })
	self.Home = ground.Hit and ground.HitPos or self:GetPos()
	self.Goal = self.Home
	self.CarryDir = self:GetAngles().y
	self.FindNextRouteCounter = 0
	self.MoveToWpTimer = 0
	self.MoveSpeedTimer = 0
	self.PrevCheckPos = self:GetPos()
	self.Held = {}
	self.LastThink = CurTime()
	self.NextSearch = 0

	self.loco:SetStepHeight(18)
	self.loco:SetDeathDropHeight(1000)
	self.loco:SetAcceleration(600)
	self.loco:SetDeceleration(1200)

	self:SpawnNest()
	self:Transit("appear")
end

function ENT:SpawnNest()
	local nest = ents.Create("prop_dynamic")
	if not IsValid(nest) then return end
	nest:SetModel(self.NestModel)
	nest:SetPos(self.Home)
	nest:SetAngles(Angle(0, self:GetAngles().y, 0))
	nest:Spawn()
	nest:SetModelScale(self.P.nestScale, 0)
	nest:SetSolid(SOLID_NONE)
	nest:SetMoveType(MOVETYPE_NONE)
	nest:SetRenderMode(RENDERMODE_TRANSCOLOR)
	nest.PikIgnore = true
	self.Nest = nest
end

-- linger 80 frames then fade the nest out
function ENT:KillNest()
	local nest = self.Nest
	self.Nest = nil
	if not IsValid(nest) then return end
	local alpha = 255
	timer.Simple(80 * FRAME, function()
		if not IsValid(nest) then return end
		local id = "pikmin_breadbug_nest_fade_" .. nest:EntIndex()
		timer.Create(id, FRAME, 0, function()
			if not IsValid(nest) then timer.Remove(id) return end
			alpha = alpha - 10
			if alpha <= 0 then
				timer.Remove(id)
				nest:Remove()
				return
			end
			nest:SetColor(Color(255, 255, 255, alpha))
		end)
	end)
end

-- Animator (frame-driven)
function ENT:StartMotion(name, startFrame, rate)
	local def = self.ANIMS[name]
	self.AnimName = name
	self.AnimDef = def
	self.AnimFrame = startFrame or 0
	self.AnimFinishing = false
	self.AnimEnded = false
	self.AnimCues = self.CUES[name]
	self.AnimRate = rate or 1

	local seq = self:LookupSequence(def.seq)
	if seq and seq >= 0 then
		self:ResetSequence(seq)
		self:ResetSequenceInfo()
		self.AnimSeq = seq
	end
	self:SetPlaybackRate(0)
	self:ApplyAnimCycle()
	self:FireAnimRange(self.AnimFrame - 0.001, self.AnimFrame)
end

function ENT:FinishMotion()
	self.AnimFinishing = true
end

function ENT:ApplyAnimCycle()
	local def = self.AnimDef
	if not def then return end
	self:SetCycle(math.Clamp(self.AnimFrame / (def.frames - 1), 0, 1))
end

function ENT:PlayCue(cue)
	local path = self.SOUNDS[cue[2]]
	if not path then return end
	local pitch = math.Clamp(math.Round(cue[3] * 100), 1, 255)
	local volume = math.Clamp(cue[4] / 127, 0, 1)
	self:EmitSound(path, self.P.soundLevel, pitch, volume)
end

function ENT:FireAnimRange(from, to)
	local cues = self.AnimCues
	if cues then
		for _, cue in ipairs(cues) do
			if cue[1] > from and cue[1] <= to then
				self:PlayCue(cue)
			end
		end
	end

	local def = self.AnimDef
	if def.loop then
		if def.loop[1] > from and def.loop[1] <= to then self:QueueAnimEvent(0) end
		if def.loop[2] > from and def.loop[2] <= to then self:QueueAnimEvent(1) end
	end
	if def.keys then
		for frame, kind in pairs(def.keys) do
			-- GMod can hand back sparse numeric keys as strings after copying the ENT table.
			frame = tonumber(frame)
			if frame and frame > from and frame <= to then
				self:QueueAnimEvent(kind)
			end
		end
	end
end

function ENT:QueueAnimEvent(kind)
	self.AnimEvents = self.AnimEvents or {}
	self.AnimEvents[#self.AnimEvents + 1] = kind
end

function ENT:AnimStep(dt)
	local def = self.AnimDef
	if not def or self.AnimEnded then return end

	local lastFrame = def.frames - 1
	local from = self.AnimFrame
	local to = from + dt * ANIM_FPS * (self.AnimRate or 1)

	if def.loop and not self.AnimFinishing and from <= def.loop[2] and to > def.loop[2] then
		self:FireAnimRange(from, def.loop[2])
		local over = to - def.loop[2]
		from = def.loop[1]
		to = def.loop[1] + over
		self.AnimFrame = to
		if self.AnimSeq then
			self:ResetSequence(self.AnimSeq)
			self:ResetSequenceInfo()
		end
		self:FireAnimRange(from - 0.001, to)
	elseif to >= lastFrame then
		self:FireAnimRange(from, lastFrame)
		self.AnimFrame = lastFrame
		self.AnimEnded = true
		self:QueueAnimEvent("end")
	else
		self:FireAnimRange(from, to)
		self.AnimFrame = to
	end

	self:ApplyAnimCycle()
end

function ENT:BodyUpdate()
	-- cycle is driven manually by AnimStep
end

-- Movement helpers
function ENT:AngleTo(pos)
	local d = Flat(pos - self:GetPos())
	if d:LengthSqr() < 1 then return 0 end
	return math.rad(math.NormalizeAngle(d:Angle().y - self:GetAngles().y))
end

function ENT:DistTo2D(pos)
	return Flat(pos - self:GetPos()):Length()
end

function ENT:TurnTowards(pos, dt, rate, maxStep)
	local diff = self:AngleTo(pos)
	local frames = dt * 30
	local step = diff * (1 - (1 - (rate or self.TURN_RATE)) ^ frames)
	local cap = (maxStep or self.TURN_MAX) * frames
	step = math.Clamp(step, -cap, cap)
	local ang = self:GetAngles()
	ang.y = ang.y + math.deg(step)
	ang.p, ang.r = 0, 0
	self:SetAngles(ang)
	return diff - step
end

function ENT:MoveForward(speed)
	self.loco:SetDesiredSpeed(speed)
	self.loco:Approach(self:GetPos() + self:GetForward() * 128, 1)
end

function ENT:StopMoving()
	self.loco:SetDesiredSpeed(0)
	self.loco:SetVelocity(vector_origin)
end

local function GroundBelow(pos, filter)
	local tr = util.TraceLine({ start = pos + Vector(0, 0, 40), endpos = pos - Vector(0, 0, 300),
		filter = filter, mask = MASK_NPCSOLID_BRUSHONLY })
	return tr.Hit and tr.HitPos.z or pos.z
end

-- Carry objects
local function ObjRadius(obj)
	local size = obj:OBBMaxs() - obj:OBBMins()
	return math.max(size.x, size.y) * 0.5
end

local function IsFood(obj)
	if obj.PikminCarcassPrepared or obj:GetClass() == "prop_ragdoll" then return true end
	return PikiCarryOnionList and table.HasValue(PikiCarryOnionList, obj:GetModel()) or false
end

-- min/max carriers using the same defaults as ENT:Carry in pikmin/init.lua
local function CarryLimits(obj)
	local minWeight = obj:GetNWInt("pikiweight")
	local maxCount = obj:GetNWInt("pikimax")
	if minWeight == 0 or maxCount == 0 then
		local phys = obj:GetPhysicsObject()
		local mass = IsValid(phys) and phys:GetMass() or 100
		local dictInfo = PikiCarryDict and PikiCarryDict[obj:GetModel()]
		if minWeight == 0 then
			minWeight = dictInfo and dictInfo[1] or math.max(1, math.floor(mass / 10))
			obj:SetNWInt("pikiweight", minWeight)
		end
		if maxCount == 0 then
			maxCount = dictInfo and dictInfo[2] or math.max(1, math.floor(mass / 10) * 2)
			obj:SetNWInt("pikimax", maxCount)
		end
	end
	return minWeight, maxCount
end

-- current Pikmin carry power on obj (0 if not enough to lift)
local function PikminPull(obj)
	if not obj.CarryD or obj:GetNWInt("piki") <= 0 then return 0 end
	local weight = obj:GetNWInt("weight")
	if weight < obj:GetNWInt("pikiweight") then return 0 end
	return weight
end

local function IsCarryable(obj)
	if not IsValid(obj) then return false end
	local class = obj:GetClass()
	if class ~= "prop_physics" and class ~= "prop_ragdoll" then return false end
	if obj.PikIgnore or obj.PikAbducting or obj.PikminBreadbugStored then return false end
	if not (obj.IsCarry or obj:GetNWBool("iscarry", false) or (IsCarryObject and IsCarryObject(obj))) then return false end
	local phys = obj:GetPhysicsObject()
	return IsValid(phys) and phys:IsMotionEnabled()
end

function ENT:IsTargetable(obj)
	if not IsCarryable(obj) then return false end
	if not IsFood(obj) and #self.Held >= MAX_HELD_TREASURES then return false end
	local holder = obj.PikminBreadbugHolder
	if IsValid(holder) and holder ~= self then return false end -- already claimed by another breadbug
	local minWeight, maxCount = CarryLimits(obj)
	-- if Pikmin are already pulling at least as hard as our strength, leave it alone
	return PikminPull(obj) < (minWeight + maxCount) * 0.5
end

function ENT:FindNearestPellet()
	local P = self.P
	local best, bestDist = nil, P.searchDistance * UNIT
	local pos = self:GetPos()
	local maxAngle = math.rad(P.searchAngle)
	for _, obj in ipairs(ents.FindInSphere(pos, bestDist)) do
		if obj ~= self.Nest and self:IsTargetable(obj) and self:CanTargetWeight((CarryLimits(obj))) then
			local bottom = obj:WorldSpaceAABB().z
			if math.abs(bottom - pos.z) <= 15 * UNIT then
				local center = obj:WorldSpaceCenter()
				if math.abs(self:AngleTo(center)) <= maxAngle then
					local d = self:DistTo2D(center)
					if d < bestDist then
						best, bestDist = obj, d
					end
				end
			end
		end
	end
	return best
end

-- can the Breadbug out-pull the Pikmin currently on it?
function ENT:CanBack()
	local obj = self.CarryObj
	if not IsValid(obj) then return false end
	return PikminPull(obj) <= self.CarryStrength
end

function ENT:StartStick(obj)
	self.CarryObj = obj
	obj.PikminBreadbugHolder = self
	self.CarryHolders = nil
	local minWeight, maxCount = CarryLimits(obj)
	self.CarryStrength = (minWeight + maxCount) * 0.5
	self.CarryRadius = ObjRadius(obj)
	self.CarryDir = (Flat(self:GetPos() - obj:WorldSpaceCenter())):Angle().y
	self:CollisionRulesChanged()
end

-- let Pikmin move it again once the Breadbug loses the tug-of-war
local function RestorePikMove(obj)
	if not IsValid(obj) then return end
	obj.PikMove = obj:GetNWInt("weight") >= obj:GetNWInt("pikiweight")
end

function ENT:ReleaseCarry(throw)
	local obj = self.CarryObj
	self.CarryObj = nil
	self.Riding = nil
	self.CarryHolders = nil
	if not IsValid(obj) then return end
	obj.PikminBreadbugHolder = nil
	RestorePikMove(obj)
	local phys = obj:GetPhysicsObject()
	if IsValid(phys) then
		if self.Captured then
			phys:EnableMotion(true)
			phys:Wake()
		end
		if throw and self.Captured then
			-- spit it forward out of the jaws
			local f = self:GetForward()
			phys:SetVelocity(Vector(f.x * 50 * UNIT, f.y * 50 * UNIT, 100 * UNIT))
		elseif self.State == "back" then
			local v = phys:GetVelocity()
			phys:SetVelocity(Vector(-v.x, -v.y, v.z))
		end
	end
	self.Captured = nil
	self:CollisionRulesChanged()
end

-- steer carry direction toward the nest (or resist while being dragged by Pikmin)
function ENT:CarryTarget(dt)
	local obj = self.CarryObj
	if not IsValid(obj) then return end
	self:NoteCarryHolders(obj)
	local P = self.P
	local turnRate, turnMax = self.TURN_RATE, self.TURN_MAX
	local center = obj:WorldSpaceCenter()
	local goal = self.Goal
	local phys = obj:GetPhysicsObject()
	if self.State == "pulled" then
		turnRate = turnRate * 0.5
		local v = IsValid(phys) and phys:GetVelocity() or vector_origin
		goal = center - Flat(v) * 10
	end
	if self:DistTo2D(goal) < 100 * UNIT then
		turnRate, turnMax = self.FAST_TURN_RATE, self.FAST_TURN_MAX
	end

	local want = Flat(goal - self:GetPos())
	if want:LengthSqr() > 1 then
		local diff = math.rad(math.NormalizeAngle(want:Angle().y - self.CarryDir))
		local frames = dt * 30
		local step = diff * (1 - (1 - turnRate) ^ frames)
		step = math.Clamp(step, -turnMax * frames, turnMax * frames)
		self.CarryDir = self.CarryDir + math.deg(step)
	end

	if self:CanBack() and IsValid(phys) and not obj.PikAbducting then
		obj.PikMove = false
		local vel = YawDir(self.CarryDir) * (P.carrySpeed * UNIT)
		phys:Wake()
		phys:SetVelocity(Vector(vel.x, vel.y, math.min(phys:GetVelocity().z, 0)))
		phys:AddAngleVelocity(-phys:GetAngleVelocity() * 0.5)
	else
		RestorePikMove(obj)
	end
end

-- keep the Breadbug positioned at its spot on the object's rim facing inward
function ENT:UpdateSlot()
	local obj = self.CarryObj
	if not IsValid(obj) then return end
	local center = obj:WorldSpaceCenter()
	local pos = Flat(center) + YawDir(self.CarryDir) * (self.CarryRadius + self.CSD)
	local z = GroundBelow(Vector(pos.x, pos.y, self:GetPos().z + 20), { self, obj })
	pos.z = math.max(z, self:GetPos().z - 20 * UNIT)
	self:SetPos(pos)
	self.loco:SetVelocity(vector_origin)
	local ang = self:GetAngles()
	ang.y = self.CarryDir + 180
	ang.p, ang.r = 0, 0
	self:SetAngles(ang)
end

-- track Pikmin holding the object (used when pulling it into the nest)
function ENT:NoteCarryHolders(obj)
	local holders = self.CarryHolders or {}
	self.CarryHolders = holders
	for i = 1, PikminCount or 0 do
		local pik = PikminList[i]
		if IsValid(pik) and pik.CarryObject == obj then holders[pik] = true end
	end
end

-- hold the object in its jaws during the final steps into the nest
function ENT:UpdateCapture()
	local obj = self.CarryObj
	if not IsValid(obj) then return end
	self:NoteCarryHolders(obj)
	local phys = obj:GetPhysicsObject()
	if not self.Captured then
		self.Captured = true
		if IsValid(phys) then phys:EnableMotion(false) end
	end
	local att = self:GetAttachment(self:LookupAttachment("kamu"))
	local mouth = att and att.Pos or self:LocalToWorld(Vector(self.CSD, 0, self.P.hullHeight * 0.5))
	local target = mouth + self:GetForward() * (self.CSD * 0.2 + self.CarryRadius)
	obj:SetPos(obj:GetPos() + (target - obj:WorldSpaceCenter()))
end

-- if an Onion sucks up the target, ride it up then get slammed back down
function ENT:CheckSucked()
	local obj = self.CarryObj
	if not IsValid(obj) then
		if self.Riding then self:SuckFinish() end
		return self.Riding ~= nil
	end
	-- disbanding Pikmin also briefly set PikIgnore, so check PikAbducting too
	if not (obj.PikAbducting and obj.PikIgnore) then return false end
	if not self.Riding then
		self.Riding = { offset = self:GetPos() - obj:GetPos(), start = CurTime(), z = self:GetPos().z }
		self:StopMoving()
	end
	self:SetPos(obj:GetPos() + self.Riding.offset)
	self.loco:SetVelocity(vector_origin)
	if CurTime() - self.Riding.start > 1.2 or self:GetPos().z - self.Riding.z > 120 * UNIT then
		self:SuckFinish()
	end
	return true
end

function ENT:SuckFinish()
	local obj = self.CarryObj
	self.CarryObj = nil
	self.Riding = nil
	if IsValid(obj) then obj.PikminBreadbugHolder = nil end
	self:CollisionRulesChanged()
	self:Transit("sucked")
end

-- finish dragging the object into the nest: kill any carriers, eat food, hoard props
function ENT:EndCarry()
	local obj = self.CarryObj
	self.CarryObj = nil
	self.Captured = nil
	if not IsValid(obj) then return end
	obj.PikminBreadbugHolder = nil

	-- Pikmin holding it go into the nest and die; carrying welds can break once the jaws
	-- clamp the object, so count anyone who was holding it and is still right next to it
	local holders = self.CarryHolders or {}
	self.CarryHolders = nil
	local reach = ObjRadius(obj) + 30 * UNIT
	local center = obj:WorldSpaceCenter()
	for i = PikminCount or 0, 1, -1 do
		local pik = PikminList[i]
		if IsValid(pik) and not pik.Dead and (pik.CarryObject == obj
			or (holders[pik] and pik:GetPos():DistToSqr(center) <= reach * reach)) then
			pik:Drop()
			local dmg = DamageInfo()
			dmg:SetDamage(1000)
			dmg:SetDamageType(DMG_SLASH)
			dmg:SetAttacker(self)
			dmg:SetInflictor(self)
			pik:TakeDamageInfo(dmg)
		end
	end

	if IsFood(obj) then
		obj:Remove()
		return
	end
	-- hoard props in the nest (show the first one scaled down)
	self.Held[#self.Held + 1] = obj
	obj.PikminBreadbugStored = self
	obj.PikIgnore = true
	obj:SetNotSolid(true)
	local phys = obj:GetPhysicsObject()
	if IsValid(phys) then phys:EnableMotion(false) end
	if #self.Held == 1 then
		obj:SetModelScale(0.1, 0)
		obj:SetPos(self.Home - Vector(0, 0, 10 * UNIT * self.P.nestScale))
		obj:SetNoDraw(false)
	else
		obj:SetNoDraw(true)
		obj:SetPos(self.Home - Vector(0, 0, 40 * UNIT))
	end
end

function ENT:ThrowUpEatItems()
	local held = self.Held
	self.Held = {}
	local n = #held
	for i, obj in ipairs(held) do
		if IsValid(obj) then
			obj.PikminBreadbugStored = nil
			obj.PikIgnore = nil
			obj:SetModelScale(1, 0)
			obj:SetNoDraw(false)
			obj:SetNotSolid(false)
			obj:SetPos(self.Home + Vector(0, 0, 10 * UNIT + (obj:GetPos() - obj:WorldSpaceAABB()).z))
			local phys = obj:GetPhysicsObject()
			if IsValid(phys) then
				phys:EnableMotion(true)
				phys:Wake()
				local vel = Vector(0, 0, 200 * UNIT)
				if n ~= 1 then
					local a = math.pi * 2 * (i - 1) / n
					vel.x = math.sin(a) * 50 * UNIT
					vel.y = math.cos(a) * 50 * UNIT
				end
				phys:SetVelocity(vel)
			end
			self:EmitSound(self.SOUNDS.loose_item, self.P.soundLevel, 100, 1)
		end
	end
end

-- Route following (wander near nest, navmesh path home when carrying)
function ENT:WanderPoint()
	local ang = math.random() * math.pi * 2
	local rad = WANDER_RADIUS * (0.25 + 0.75 * math.random())
	local p = self.Home + Vector(math.cos(ang) * rad, math.sin(ang) * rad, 0)
	local tr = util.TraceHull({ start = self:GetPos() + Vector(0, 0, 10), endpos = p + Vector(0, 0, 10),
		mins = self.CollisionMins * 0.5, maxs = Vector(self.P.hullRadius, self.P.hullRadius, 10) * 0.5,
		filter = self, mask = MASK_NPCSOLID_BRUSHONLY })
	if tr.Hit then p = tr.HitPos - Flat(p - self:GetPos()):GetNormalized() * self.P.hullRadius end
	return Vector(p.x, p.y, self.Home.z)
end

function ENT:FindNextRoutePoint(stuck)
	self.CarryStuck = false
	if stuck then
		-- back away from whatever blocked it
		local back = self:GetPos() - self:GetForward() * 100 * UNIT
		self.Goal = Vector(back.x, back.y, self:GetPos().z)
		return
	end
	self.Goal = self:WanderPoint()
end

function ENT:SetPathHome()
	self.Route = nil
	self.RouteIndex = 1
	if Path and navmesh and navmesh.IsLoaded and navmesh.IsLoaded() then
		local path = Path("Follow")
		path:SetMinLookAheadDistance(50)
		path:SetGoalTolerance(10)
		local ok = path:Compute(self, self.Home)
		if ok and path:IsValid() then
			local route = {}
			for _, seg in ipairs(path:GetAllSegments()) do
				route[#route + 1] = seg.pos
			end
			if #route > 0 then
				route[#route] = self.Home
				self.Route = route
			end
		end
	end
	self.Route = self.Route or { self.Home }
	self.Goal = self.Route[1]
end

function ENT:IsCarryToGoal()
	local P = self.P
	local stuck = self.MoveSpeedTimer > 100
	local homeRadius = (stuck and 60 or P.homeRadius) * UNIT
	if self:DistTo2D(self.Home) < homeRadius then
		return true
	end
	local reach = (stuck and 60 or 30) * UNIT
	if self:DistTo2D(self.Goal) < reach then
		self.MoveSpeedTimer = 0
		self.RouteIndex = math.min(self.RouteIndex + 1, #self.Route)
		self.Goal = self.Route[self.RouteIndex]
	end
	return false
end

function ENT:IsReachToGoal()
	local radius = self.CSD
	local target = self.Target
	if IsValid(target) then
		radius = radius + ObjRadius(target)
	else
		radius = radius * 2
	end
	if self:DistTo2D(self.Goal) < radius then
		if self.State == "walk" and IsValid(target) and self:DistTo2D(target:WorldSpaceCenter()) < radius then
			self:Transit("stick")
		end
		self.MoveSpeedTimer = 0
		return true
	end
	return false
end

function ENT:WalkFunc(dt)
	local P = self.P
	local frames = dt * 30
	local speed = P.moveSpeed * UNIT
	local rate, maxStep = self.TURN_RATE, self.TURN_MAX
	local near = P.slowRange * UNIT
	if math.abs(self.Goal.x - self:GetPos().x) < near and math.abs(self.Goal.y - self:GetPos().y) < near then
		self.MoveSpeedTimer = self.MoveSpeedTimer + frames
		if self.MoveSpeedTimer > 100 then speed = speed * 0.5 end
		if self.MoveSpeedTimer > 200 then self.MoveSpeedTimer = 0 end
	else
		self.MoveSpeedTimer = 0
	end

	if self.FindNextRouteCounter <= 0 then
		if CurTime() >= self.NextSearch then
			self.NextSearch = CurTime() + 0.2
			self.Target = self:FindNearestPellet()
		end
		if IsValid(self.Target) then
			local c = self.Target:WorldSpaceCenter()
			self.Goal = Vector(c.x, c.y, self:GetPos().z)
		else
			self.Target = nil
		end
	else
		rate, maxStep = self.FAST_TURN_RATE, self.FAST_TURN_MAX
	end
	self:TurnTowards(self.Goal, dt, rate, maxStep)
	self:MoveForward(speed)

	if self.FindNextRouteCounter <= 0 then
		self.MoveToWpTimer = self.MoveToWpTimer + frames
		if self.MoveToWpTimer > 60 then
			if Flat(self:GetPos() - self.PrevCheckPos):LengthSqr() < (10 * UNIT) ^ 2 then
				self.FindNextRouteCounter = 120
				self.Target = nil
				self:FindNextRoutePoint(true)
			end
			self.PrevCheckPos = self:GetPos()
			self.MoveToWpTimer = 0
		end
	end
end

-- Damage (Giant Breadbug only takes press hits from Purple Pikmin)
function ENT:PressCallBack(pik)
	if self:Health() <= 0 or self.Hidden then return false end
	if self.P.giant and IsPikmin(pik) and pik.Color ~= SHAPE_PIKMIN_PURPLE then return false end
	local s = self.State
	if s == "walk" or s == "wait" or s == "stick" or s == "back" or s == "pulled" then
		if self.Riding then return false end
		self:StopMoving()
		self.CanReactToPress = false
		self:Transit("damage")
		return true
	end
	return false
end

-- check for thrown Pikmin landing on its back
function ENT:CheckPress()
	local pos = self:GetPos()
	local P = self.P
	local top = pos.z + P.hullHeight
	for i = 1, PikminCount or 0 do
		local pik = PikminList[i]
		if IsValid(pik) and pik.Thrown and not pik.Dead and IsValid(pik.Phys) then
			local p = pik:GetPos()
			if p.z > top - 20 and p.z < top + 25 and Flat(p - pos):Length() < P.hullRadius + 10
				and pik.Phys:GetVelocity().z < 0 then
				if self:PressCallBack(pik) then return end
			end
		end
	end
end

function ENT:SetHidden(hidden)
	self.Hidden = hidden
	self.PikIgnore = hidden
	self:SetNotSolid(hidden)
	self:SetNW2Bool("PikminLifeHidden", hidden)
end

function ENT:PanEffect(name, scale, pos)
	local ed = EffectData()
	ed:SetOrigin(pos or self:GetPos())
	ed:SetScale(scale)
	ed:SetMagnitude(scale)
	ed:SetRadius(40 * scale)
	util.Effect(name, ed)
end

function ENT:BoundEffect()
	self:PanEffect("ThumperDust", self.P.bounceEffect)
end

-- State machine
local STATES = {}

STATES.appear = {
	init = function(self)
		self:SetHidden(false)
		self:StartMotion("appear")
		-- face the first wander point
		self.Goal = self:WanderPoint()
		local ang = self:GetAngles()
		ang.y = Flat(self.Goal - self:GetPos()):Angle().y
		self:SetAngles(ang)
		self:StopMoving()
		self:PanEffect("ThumperDust", self.P.appearEffect)
		if self.P.giant then util.ScreenShake(self:GetPos(), 3, 10, 0.4, 900) end
	end,
	event = function(self, kind)
		if kind == "end" then self:Transit("walk") end
	end,
}

STATES.walk = {
	init = function(self)
		if self.AnimName ~= "walk" then
			self:StartMotion("walk", 0, self.P.walkAnimSpeed)
		end
		self.NextState = nil
		self.Target = nil
	end,
	exec = function(self, dt)
		if self:Health() <= 0 then self:Transit("dead") return end
		if self:IsReachToGoal() then
			if self.State ~= "walk" then return end
			self:FindNextRoutePoint(false)
		end
		if not self.NextState then
			self:WalkFunc(dt)
		end
	end,
	event = function(self, kind)
		if kind == "end" then
			self:Transit(self.NextState or "walk")
		end
	end,
	cleanup = function(self)
		self:StopMoving()
	end,
}

STATES.stick = {
	init = function(self)
		if self.AnimName ~= "walk" then
			self:StartMotion("walk", 0, self.P.walkAnimSpeed)
		end
		self:StopMoving()
		local target = self.Target
		if not IsValid(target) or not self:IsTargetable(target) then
			self.Target = nil
			self.PendingTransit = "walk"
			return
		end
		self.StickTimer = 0
		self.NextState = "walk"
	end,
	exec = function(self, dt)
		if self:Health() <= 0 then self:Transit("dead") return end
		local target = self.Target
		if not IsValid(target) then self:Transit("walk") return end
		local c = target:WorldSpaceCenter()
		local d = self:DistTo2D(c)
		local stickRadius = ObjRadius(target) + 1.2 * self.CSD
		if d < stickRadius then
			if self:IsTargetable(target) then
				self:StopMoving()
				self:StartStick(target)
				self:Transit("back")
			else
				self.Target = nil
				self:Transit("walk")
			end
			return
		end
		self:TurnTowards(c, dt, self.FAST_TURN_RATE, self.FAST_TURN_MAX)
		self:MoveForward(0.5 * self.P.moveSpeed * UNIT)
		self.StickTimer = self.StickTimer + dt * 30
		if self.StickTimer > 200 or d > math.max(2.5 * self.CSD, stickRadius + self.CSD) or not self:IsTargetable(target) then
			self.Target = nil
			self:Transit(self.NextState or "walk")
		end
	end,
	cleanup = function(self)
		self:StopMoving()
	end,
}

STATES.back = {
	init = function(self)
		local prev = self.AnimName
		if prev ~= "back" then
			self:StartMotion("back", prev == "pulled" and self.ANIMS.back.loop[1] or 0, self.P.walkAnimSpeed)
		end
		self:StopMoving()
		local obj = self.CarryObj
		if IsValid(obj) then
			local phys = obj:GetPhysicsObject()
			if IsValid(phys) then phys:SetVelocity(vector_origin) end
		end
		self:SetPathHome()
		self.NextState = nil
		self.MoveToWpTimer = 0
		self.PrevCheckPos = self:GetPos()
	end,
	exec = function(self, dt)
		if self:Health() <= 0 then self:Transit("dead") return end
		if self:CheckSucked() then return end
		if not self.NextState then
			self:CarryTarget(dt)
			if not IsValid(self.CarryObj) then
				self.CarryObj = nil
				self:FinishMotion()
				self.NextState = "walk"
			elseif not self:CanBack() then
				self:Transit("pulled")
				return
			end

			if self.CarryObj and self:IsCarryToGoal() then
				self:Transit("carryend")
				return
			end
			local obj = self.CarryObj
			if IsValid(obj) then
				-- if stuck carrying for 90 frames, widen the goal check
				self.MoveToWpTimer = self.MoveToWpTimer + dt * 30
				if self.MoveToWpTimer > 90 then
					if Flat(self:GetPos() - self.PrevCheckPos):LengthSqr() < (10 * UNIT) ^ 2 then
						self.MoveSpeedTimer = 101
					else
						self.MoveSpeedTimer = 0
					end
					self.PrevCheckPos = self:GetPos()
					self.MoveToWpTimer = 0
				end
				local bottom = obj:WorldSpaceAABB().z
				if math.abs(bottom - self:GetPos().z) > 50 * UNIT then
					self:ReleaseCarry(true)
					self:Transit("wait")
					return
				end
			end
		end
	end,
	post = function(self)
		if IsValid(self.CarryObj) and not self.Riding then self:UpdateSlot() end
	end,
	event = function(self, kind)
		if kind == "end" then
			local nextState = self.NextState or "walk"
			self:Transit(nextState)
		end
	end,
}

STATES.pulled = {
	init = function(self)
		local prev = self.AnimName
		self:StartMotion("pulled", prev == "back" and self.ANIMS.pulled.loop[1] or 0, self.P.walkAnimSpeed)
		self:StopMoving()
		self.NextState = nil
		self.SmokeTime = 0
	end,
	exec = function(self, dt)
		if self:Health() <= 0 then self:Transit("dead") return end
		if self:CheckSucked() then return end
		if not self.NextState then
			local obj = self.CarryObj
			if IsValid(obj) then
				if self:CanBack() then
					if not obj.PikAbducting then
						self:Transit("back")
						return
					end
				else
					local bottom = obj:WorldSpaceAABB().z
					if math.abs(bottom - self:GetPos().z) > 50 * UNIT then
						self:ReleaseCarry(true)
						self:Transit("wait")
						return
					end
				end
			else
				self.CarryObj = nil
				self:FinishMotion()
				self.NextState = "walk"
			end
		end
		self:CarryTarget(dt)
		-- kick up dust while being dragged by Pikmin
		local obj = self.CarryObj
		if IsValid(obj) and not obj.PikAbducting then
			self.SmokeTime = self.SmokeTime + dt
			if self.SmokeTime > 0.25 and IsValid(obj:GetPhysicsObject()) and obj:GetPhysicsObject():GetVelocity():Length() > 20 then
				self.SmokeTime = 0
				self:PanEffect("ThumperDust", self.P.appearEffect * 0.3)
			end
		end
	end,
	post = function(self)
		if IsValid(self.CarryObj) and not self.Riding then self:UpdateSlot() end
	end,
	event = function(self, kind)
		if kind == 0 and self.P.giant then
			self:EmitSound(self.SOUNDS.hippa, self.P.soundLevel, 100, 1)
		elseif kind == "end" then
			local nextState = self.NextState or "walk"
			self:Transit(nextState)
		end
	end,
}

STATES.carryend = {
	init = function(self)
		self.StartPos = self:GetPos()
		self:StopMoving()
		local obj = self.CarryObj
		if IsValid(obj) then RestorePikMove(obj) end
	end,
	exec = function(self, dt)
		if self:Health() <= 0 then self:Transit("dead") return end
		local diff = Flat(self.Home - self:GetPos())
		if math.abs(diff.x) <= 2 * UNIT and math.abs(diff.y) <= 2 * UNIT then
			self:SetPos(self.Home)
			self.AtHome = true
		else
			self.AtHome = false
			self:TurnTowards(self.StartPos, dt)
			local k = 1 - (1 - 0.05) ^ (dt * 30)
			self:SetPos(self:GetPos() + diff * k)
		end
		self.loco:SetVelocity(vector_origin)
	end,
	post = function(self)
		self:UpdateCapture()
	end,
	event = function(self, kind)
		if (kind == 1 and self.AtHome) or kind == "end" then
			self:Transit("hide")
		end
	end,
}

STATES.hide = {
	init = function(self)
		self:StartMotion("hide")
		self:StopMoving()
		self.HideTimer = 0
	end,
	exec = function(self, dt)
		if not self.CarryObj then
			self.HideTimer = self.HideTimer + dt * 30
			if self.HideTimer > self.P.hideTime then
				self:Transit("appear")
			end
		end
	end,
	post = function(self)
		if self.CarryObj then self:UpdateCapture() end
	end,
	event = function(self, kind)
		if kind == 2 then
			self:PanEffect("ThumperDust", self.P.appearEffect, self.Home)
			if self.P.giant then util.ScreenShake(self:GetPos(), 2, 10, 0.3, 700) end
		elseif kind == "end" then
			self:SetHealth(self:GetMaxHealth())
			self:EndCarry()
			self:SetHidden(true)
		end
	end,
}

STATES.damage = {
	init = function(self)
		self:StartMotion("damage")
		self:StopMoving()
		if self.CarryObj then
			self:ReleaseCarry(false)
		end
		local damage = self.P.pressDamage
		if self.CanReactToPress then
			damage = self.P.suckDamage
			util.ScreenShake(self:GetPos(), 4, 10, 0.4, 900)
			if self.P.giant then
				self:EmitSound(self.SOUNDS.down_new, self.P.soundLevel, 100, 1)
			end
		end
		self.CanReactToPress = false
		self:SetHealth(self:Health() - damage)
		self:BoundEffect()
	end,
	event = function(self, kind)
		if kind == "end" then
			self:Transit(self:Health() <= 0 and "dead" or "wait")
		end
	end,
}

STATES.wait = {
	init = function(self)
		self:StartMotion("wait")
		self:StopMoving()
		self.WaitTimer = 0
		self.NextState = "walk"
	end,
	exec = function(self, dt)
		if self:Health() <= 0 then self:Transit("dead") return end
		self.WaitTimer = self.WaitTimer + dt * 30
		if self.WaitTimer > self.P.waitTime and not self.AnimFinishing then
			self:FinishMotion()
		end
	end,
	event = function(self, kind)
		if kind == "end" then self:Transit(self.NextState or "walk") end
	end,
}

STATES.sucked = {
	init = function(self)
		self:StartMotion("wait")
		self.CanReactToPress = true
		self.SuckedTime = 0
		self.WasAirborne = false
		self.loco:SetVelocity(Vector(0, 0, -50))
	end,
	exec = function(self, dt)
		self.CanReactToPress = true
		self.SuckedTime = self.SuckedTime + dt
		local onGround = self.loco:IsOnGround()
		if not onGround then self.WasAirborne = true end
		-- hit the floor after getting dropped by an Onion
		if (self.WasAirborne and onGround) or self.SuckedTime > 3 then
			self:Transit("damage")
		end
	end,
}

STATES.dead = {
	init = function(self)
		if self.CarryObj then
			self:ReleaseCarry(false)
		end
		self:StartMotion("dead")
		self:StopMoving()
		self:KillNest()
	end,
	event = function(self, kind)
		if kind == 2 then
			self:BoundEffect()
		elseif kind == "end" then
			self.CarcassAt = CurTime() + 0.1
		end
	end,
	exec = function(self)
		if self.CarcassAt and CurTime() >= self.CarcassAt then
			self:FinishDeath()
		end
	end,
}

ENT.STATES = STATES

function ENT:Transit(name)
	if self.State == "dead" then return end
	local states = self.STATES
	local old = states[self.State]
	if old and old.cleanup then
		old.cleanup(self)
	end
	self.State = name
	self.AnimEvents = nil
	self.PendingTransit = nil
	if name == "dead" then
		self.Dying = true
		self.PikIgnore = true
		self:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
		for _, child in ipairs(self:GetChildren()) do
			if child.Attacking and child.AttackTarget == self then child:Drop() end
		end
	end
	local new = states[name]
	if new and new.init then
		new.init(self)
	end
	if self.PendingTransit and self.State == name then
		self:Transit(self.PendingTransit)
	end
end

function ENT:Think()
	local now = CurTime()
	local dt = math.Clamp(now - (self.LastThink or now), 0, 0.1)
	self.LastThink = now

	local vel = self.loco:GetVelocity()
	if vel.z > 0 then
		self.loco:SetVelocity(Vector(vel.x, vel.y, 0))
	end
	self.FindNextRouteCounter = math.max(0, self.FindNextRouteCounter - dt * 30)

	if AI_DISABLED:GetBool() and self.State ~= "dead" then
		self:StopMoving()
		self:NextThink(now)
		return true
	end

	-- explosions deal full damage
	if self.PendingBombDamage then
		if self.State ~= "dead" and not self.Hidden then
			self:SetHealth(self:Health() - self.PendingBombDamage)
		end
		self.PendingBombDamage = nil
	end

	if self.State ~= "dead" and not self.Hidden then
		self:CheckPress()
	end

	self:AnimStep(dt)
	local states = self.STATES
	local state = states[self.State]
	if state and state.exec then
		state.exec(self, dt)
	end
	state = states[self.State]
	if state and state.post then
		state.post(self)
	end

	local events = self.AnimEvents
	if events then
		self.AnimEvents = nil
		local stateName = self.State
		for _, kind in ipairs(events) do
			if self.State ~= stateName then break end
			local st = states[self.State]
			if st and st.event then
				st.event(self, kind)
			end
		end
	end

	self:NextThink(now)
	return true
end

function ENT:RunBehaviour()
	while true do
		coroutine.wait(1)
	end
end

function ENT:OnContact(other)
	if self.State == "dead" or self.Hidden or not IsValid(other) then return end
	if other:GetClass() == "pikmin" and not other.Dead then
		other:StartTouch(self)
	end
end

-- health only triggers death via states above; don't ragdoll or remove on 0 HP
function ENT:OnKilled()
	self:SetHealth(0)
end

function ENT:FinishDeath()
	if self.DeathFinished then return end
	self.DeathFinished = true
	self:ThrowUpEatItems()

	local P = self.P
	local carcass = ents.Create("prop_physics")
	if IsValid(carcass) then
		carcass:SetModel(self.CarcassModel)
		carcass:SetPos(self:GetPos())
		carcass:SetAngles(self:GetAngles())
		self:SetNotSolid(true)
		carcass:Spawn()

		if IsValid(carcass) then
			carcass.CarryOnion = true
			PikminPrepareCarcass(carcass, P.carcassMin, P.carcassMax, P.carcassSprouts)
			TransferUndoAndCleanup(self, carcass)
		end
	end

	self:Remove()
end

function ENT:OnRemove()
	if self.CarryObj then
		self:ReleaseCarry(false)
	end
	if IsValid(self.Nest) then
		self.Nest:Remove()
	end
	-- drop anything hoarded if removed early (undo / cleanup)
	if self.Held and #self.Held > 0 then
		self:ThrowUpEatItems()
	end

	for _, child in ipairs(self:GetChildren()) do
		if child.Attacking and child.AttackTarget == self then
			local pos = child:GetPos()
			child:SetLatchedNonSolid(false)
			child:SetParent(nil)
			child:SetPos(pos + Vector(0, 0, 8))
			child.AttackTarget = nil
			child.Attacking = false
		end
	end
end
