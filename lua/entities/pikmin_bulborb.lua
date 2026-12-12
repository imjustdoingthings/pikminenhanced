AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_bulborb"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.Model = "models/pikmin/enemies/bulborb.mdl"
ENT.CarcassModel = "models/pikmin/enemies/bulborb_dead.mdl"

if CLIENT then
	local EYE_SCALES = {
		sleep = {
			{0.00, 1.500, 0.200}, {0.40, 1.505, 0.189}, {0.80, 1.489, 0.224}, {1.00, 1.500, 0.200},
		},
		sleep_start = {
			{0.00, 1.000, 1.000}, {0.13, 1.878, 0.191}, {0.27, 1.500, 0.450}, {0.31, 1.043, 0.962},
			{0.39, 1.475, 0.260}, {0.46, 1.001, 0.995}, {0.61, 1.359, 0.369}, {1.00, 1.360, 0.225},
		},
		wake = {
			{0.00, 0.966, 1.063}, {0.28, 1.000, 1.000}, {1.00, 1.000, 1.000},
		},
		idle = {
			{0.00, 1.000, 1.000}, {0.42, 0.954, 1.146}, {0.58, 0.968, 1.168}, {0.83, 1.038, 1.101}, {1.00, 1.038, 1.101},
		},
		run = {
			{0.00, 1.000, 1.000}, {0.29, 0.937, 1.053}, {0.55, 0.894, 1.089}, {0.82, 0.986, 1.012}, {1.00, 0.986, 1.012},
		},
		attack = {
			{0.00, 1.000, 1.000}, {0.20, 1.535, 0.197}, {0.34, 1.000, 1.000}, {0.41, 1.731, 0.336},
			{0.54, 1.000, 1.000}, {0.68, 0.899, 1.116}, {0.81, 0.984, 1.023}, {1.00, 0.984, 1.023},
		},
		attack_miss = {
			{0.00, 1.151, 0.774}, {0.04, 0.960, 1.061}, {0.16, 1.401, 0.368}, {0.27, 0.785, 0.829},
			{0.65, 1.000, 1.000}, {1.00, 1.001, 1.001},
		},
		flick = {
			{0.00, 1.000, 1.000}, {0.25, 1.465, 0.386}, {0.81, 1.005, 0.991}, {1.00, 1.005, 0.991},
		},
		dead = {
			{0.00, 1.056, 1.077}, {0.07, 1.554, 0.232}, {0.25, 1.052, 1.083}, {0.31, 1.535, 0.264},
			{0.37, 1.047, 1.092}, {0.59, 1.419, 0.493}, {0.81, 1.500, 0.200}, {1.00, 1.500, 0.200},
		},
	}
	EYE_SCALES.type5 = EYE_SCALES.sleep

	local function SampleEyeScale(keys, cycle)
		if not keys then return 1, 1 end
		for i = 1, #keys - 1 do
			local a, b = keys[i], keys[i + 1]
			if cycle <= b[1] then
				local span = b[1] - a[1]
				local t = span > 0 and math.Clamp((cycle - a[1]) / span, 0, 1) or 0
				return Lerp(t, a[2], b[2]), Lerp(t, a[3], b[3])
			end
		end
		local last = keys[#keys]
		return last[2], last[3]
	end

	local function UpdateEyeScales(ent)
		local mdl = ent:GetModel()
		if ent.EyeBoneModel ~= mdl then
			ent.EyeBoneModel = mdl
			ent.LeftEyeBone = ent:LookupBone("leye")
			ent.RightEyeBone = ent:LookupBone("reye")
		end
		if not ent.LeftEyeBone and not ent.RightEyeBone then return end

		local seqName = ent:GetSequenceName(ent:GetSequence())
		local sx, sy = SampleEyeScale(EYE_SCALES[seqName], ent:GetCycle())
		local vec = Vector(sx, sy, 1)
		if ent.LeftEyeBone then ent:ManipulateBoneScale(ent.LeftEyeBone, vec) end
		if ent.RightEyeBone then ent:ManipulateBoneScale(ent.RightEyeBone, vec) end
	end

	function ENT:Think()
		UpdateEyeScales(self)
	end

	function ENT:Draw()
		UpdateEyeScales(self)
		self:DrawModel()
	end
	return
end

ENT.CollisionMins = Vector(-56, -56, 0)
ENT.CollisionMaxs = Vector(98, 56, 160)
ENT.SequenceNames = {
	idle = "idle",
	run = "run",
	attack = "attack",
	attack_miss = "attack_miss",
	flick = "flick",
	dead = "dead",
	sleep_start = "sleep_start",
	sleep = "sleep",
	wake = "wake",
}
ENT.ChompSound = "pikmin/enemies/bulborb/chomp.wav"
ENT.CrunchSound = "pikmin/enemies/bulborb/crunch.wav"
ENT.SleepSound = "pikmin/enemies/bulborb/sleep.wav"
ENT.WakeSound = "pikmin/enemies/bulborb/stand.wav"
ENT.DeathSound = "pikmin/enemies/bulborb/death.wav"
ENT.StepSound = "pikmin/enemies/bulborb/walk.wav"
ENT.ShakeSound = "pikmin/shakeoff1.wav"

local STEP_PHASES = { 0.14, 0.39, 0.67 }

local BITE_TRIGGER_RANGE = 100
local BITE_HIT_RADIUS = 92
local BITE_MAX_TARGETS = 6
local BITE_DAMAGE = 45
local SENSE_RANGE = 420
local LEASH_RANGE = 650
local WAKE_RANGE = 175
local HOME_RADIUS = 32
local CHASE_SPEED = 185
local RETURN_SPEED = 120
local FLICK_THRESHOLD = 5
local AI_DISABLED = GetConVar("ai_disabled")
local AI_IGNORE_PLAYERS = GetConVar("ai_ignoreplayers")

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
	enemy:SetAngles(Angle(0, ply:EyeAngles().y, 0))
	enemy:Spawn()
	return enemy
end

function ENT:Initialize()
	self:SetModel(self.Model)
	self:SetCollisionBounds(self.CollisionMins, self.CollisionMaxs)
	self:SetCustomCollisionCheck(true)
	self:SetMaxHealth(750)
	self:SetHealth(self:GetMaxHealth())
	self.Home = self:GetPos()
	self.HomeAngles = self:GetAngles()
	self.Sleeping = true
	self.WakeRequested = false
	self.NextSnore = CurTime() + math.Rand(0.4, 1.5)
	self.NextSense = 0
	self.NextPath = 0
	self.NextShake = 0
	self.loco:SetStepHeight(36)
	self.loco:SetDeathDropHeight(80)

	self.MovePath = Path("Follow")
	self.MovePath:SetMinLookAheadDistance(64)
	self.MovePath:SetGoalTolerance(36)

	self.Animations = {}
	for state, sequence in pairs(self.SequenceNames) do
		self.Animations[state] = self:LookupSequence(sequence)
	end
	self:PlayBulborbAnimation("sleep")
end

function ENT:PlayBulborbAnimation(name, restart)
	if self.Animation == name and not restart then return end

	local sequence = self.Animations[name] or -1
	if sequence < 0 then sequence = self.Animations.idle or -1 end
	if sequence >= 0 then
		self:ResetSequence(sequence)
		self:SetCycle(0)
	end
	self.Animation = name
end

function ENT:BodyUpdate()
	self:FrameAdvance()
end

local function CanTarget(target, enemy)
	if not IsValid(target) or target:GetParent() == enemy then return false end
	if target:IsPlayer() then
		return not AI_IGNORE_PLAYERS:GetBool() and target:Alive() and not target:GetNWBool("ispikmin")
	end

	return not target.Dead and not target.IsHeldForThrow and not target:GetCrushed() and not target:GetBuried()
end

local function HasClearAttack(enemy, target)
	return not util.TraceLine({
		start = enemy:GetPos() + Vector(0, 0, 48),
		endpos = target:WorldSpaceCenter(),
		filter = {enemy, target},
		mask = MASK_SOLID_BRUSHONLY,
	}).Hit
end

local function NearestTarget(enemy, candidates, count, origin, maxRange)
	local nearest, best = nil, maxRange * maxRange

	for i = 1, count do
		local target = candidates[i]
		if CanTarget(target, enemy) then
			local pos = target:GetPos()
			local distance = origin:DistToSqr(pos)
			if distance < best and enemy.Home:DistToSqr(pos) <= LEASH_RANGE * LEASH_RANGE
				and HasClearAttack(enemy, target) then
				nearest, best = target, distance
			end
		end
	end

	return nearest
end

function ENT:FindBulborbTarget(maxRange)
	local origin = self:GetPos()
	local range = maxRange or SENSE_RANGE
	local target = NearestTarget(self, PikminList, PikminCount, origin, range)
	if target or AI_IGNORE_PLAYERS:GetBool() then return target end

	local players = player.GetAll()
	return NearestTarget(self, players, #players, origin, range)
end

function ENT:GetMouthPos()
	return self:GetPos() + self:GetForward() * 82 + Vector(0, 0, 26)
end

function ENT:IsTargetInBiteRange(target)
	if not CanTarget(target, self) then return false end

	local mouthCenter = self:GetPos() + self:GetForward() * 64 + Vector(0, 0, 32)
	local offset = target:WorldSpaceCenter() - mouthCenter
	if math.abs(offset.z) > 96 then return false end

	offset.z = 0
	return offset:LengthSqr() <= BITE_TRIGGER_RANGE * BITE_TRIGGER_RANGE
end

function ENT:ShouldWake(now)
	if self.WakeRequested or #self:GetAttackers() > 0 then return true end
	if now < self.NextSense then return false end

	self.NextSense = now + 0.2
	return self:FindBulborbTarget(WAKE_RANGE) ~= nil
end

function ENT:WaitInterruptible(duration)
	local finish = CurTime() + duration
	while CurTime() < finish do
		if self.Dying then return false end
		coroutine.wait(0.1)
	end
	return not self.Dying
end

function ENT:WakeUp()
	if self.Dying then return end
	self.Sleeping = false
	self.WakeRequested = false
	self.MovePath:Invalidate()
	self.loco:SetDesiredSpeed(0)
	self:EmitSound(self.WakeSound, 78, math.random(96, 104))
	self:PlayBulborbAnimation("wake", true)
	self:WaitInterruptible(1.40)
	if not self.Dying then
		self:PlayBulborbAnimation("idle")
	end
end

function ENT:FallAsleep()
	self.loco:SetDesiredSpeed(0)
	self:PlayBulborbAnimation("idle")

	-- Smoothly face original resting angle before lying down.
	local faceGoal = self:GetPos() + self.HomeAngles:Forward() * 64
	local turnUntil = CurTime() + 0.7
	while CurTime() < turnUntil do
		if self.Dying or AI_DISABLED:GetBool() then return end
		local target = self:FindBulborbTarget(SENSE_RANGE)
		if target or #self:GetAttackers() > 0 then
			self.BulborbTarget = target
			self.WakeRequested = false
			return
		end
		if self.WakeRequested then
			self.WakeRequested = false
			self:WaitInterruptible(1.0)
			return
		end
		self.loco:FaceTowards(faceGoal)
		coroutine.wait(0.05)
	end

	self:PlayBulborbAnimation("sleep_start", true)
	local lieUntil = CurTime() + 2.30
	while CurTime() < lieUntil do
		if self.Dying or AI_DISABLED:GetBool() then return end
		local target = self:FindBulborbTarget(SENSE_RANGE)
		if self.WakeRequested or #self:GetAttackers() > 0 or target then
			self.BulborbTarget = target
			self:WakeUp()
			return
		end
		coroutine.wait(0.1)
	end

	if self.Dying then return end
	self.Sleeping = true
	self.WakeRequested = false
	self.NextSnore = CurTime() + 0.6
	self:PlayBulborbAnimation("sleep", true)
end

function ENT:MoveTowards(goal, now)
	local pos = self:GetPos()

	if navmesh.GetNavAreaCount() > 0 then
		local path = self.MovePath
		if now >= self.NextPath and (not path:IsValid() or not self.LastGoal or self.LastGoal:DistToSqr(goal) >= 48 * 48) then
			self.NextPath = now + 0.5
			self.LastGoal = goal
			path:Compute(self, goal)
		end
		if path:IsValid() then
			path:Update(self)
			return
		end
	end

	local direction = goal - pos
	direction.z = 0
	if direction:LengthSqr() < 1 then return end

	-- Fallback movement on maps without a navmesh; ignore attached Pikmin.
	local ahead = pos + direction:GetNormalized() * 48
	local step = Vector(0, 0, 28)
	local ground = util.TraceLine({
		start = ahead + step,
		endpos = ahead - Vector(0, 0, 48),
		filter = self,
		mask = MASK_NPCSOLID_BRUSHONLY,
	})
	if not ground.Hit or ground.HitNormal.z < 0.65 then return end

	local filter = {self, self.BulborbTarget}
	for _, child in ipairs(self:GetChildren()) do
		filter[#filter + 1] = child
	end
	local obstacle = util.TraceHull({
		start = pos + step,
		endpos = ahead + step,
		mins = self.CollisionMins,
		maxs = self.CollisionMaxs,
		filter = filter,
		mask = MASK_NPCSOLID_BRUSHONLY,
	})
	if obstacle.Hit then return end

	self.loco:FaceTowards(goal)
	self.loco:Approach(ground.HitPos, 1)
end

local function CollectBiteTargets(enemy, candidates, count, mouthPos, forward, hitList)
	local radiusSqr = BITE_HIT_RADIUS * BITE_HIT_RADIUS
	local enemyCenter = enemy:GetPos() + Vector(0, 0, 32)

	for i = 1, count do
		if #hitList >= BITE_MAX_TARGETS then return end
		local target = candidates[i]
		if CanTarget(target, enemy) and HasClearAttack(enemy, target) then
			local targetCenter = target:WorldSpaceCenter()
			local nearMouth = targetCenter:DistToSqr(mouthPos) <= radiusSqr
			local inFrontCone = targetCenter:DistToSqr(enemyCenter) <= (155 * 155)
				and (targetCenter - enemyCenter):GetNormalized():Dot(forward) > 0.35
			if nearMouth or inFrontCone then
				hitList[#hitList + 1] = target
			end
		end
	end
end

function ENT:Bite(target)
	self.loco:SetDesiredSpeed(0)
	self.loco:FaceTowards(target:GetPos())
	self:PlayBulborbAnimation("attack", true)

	-- Jaw lunges forward and snaps shut around frame 19 (0.62s at 30fps).
	if not self:WaitInterruptible(0.62) then return end

	local hitTargets = {}
	if not AI_DISABLED:GetBool() and CurTime() >= (self.StunnedUntil or 0) then
		local mouthPos = self:GetMouthPos()
		local forward = self:GetForward()
		CollectBiteTargets(self, PikminList, PikminCount, mouthPos, forward, hitTargets)
		if not AI_IGNORE_PLAYERS:GetBool() and #hitTargets < BITE_MAX_TARGETS then
			local players = player.GetAll()
			CollectBiteTargets(self, players, #players, mouthPos, forward, hitTargets)
		end

		for _, victim in ipairs(hitTargets) do
			if IsValid(victim) then
				local damage = DamageInfo()
				damage:SetDamage(BITE_DAMAGE)
				damage:SetDamageType(DMG_SLASH)
				damage:SetAttacker(self)
				damage:SetInflictor(self)
				damage:SetDamagePosition(mouthPos)
				victim:TakeDamageInfo(damage)
			end
		end
	end

	if #hitTargets > 0 then
		self:EmitSound(self.ChompSound, 82, math.random(95, 105))
		self:WaitInterruptible(1.35)
	else
		self:EmitSound(self.CrunchSound, 80, math.random(95, 105))
		if not self:WaitInterruptible(0.40) then return end
		self:PlayBulborbAnimation("attack_miss", true)
		self:WaitInterruptible(1.50)
	end

	if not self.Dying then self:PlayBulborbAnimation("idle") end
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

function ENT:ShakeAttackers()
	self.loco:SetDesiredSpeed(0)
	self:PlayBulborbAnimation("flick", true)
	self:EmitSound(self.ShakeSound, 78, math.random(92, 100))

	-- Violent body shake peaks around frame 35 (1.15s at 30fps).
	if not self:WaitInterruptible(1.15) then return end

	if not AI_DISABLED:GetBool() and cvars.Bool("pik_shakeoff")
		and CurTime() >= (self.StunnedUntil or 0) then
		for _, pikmin in ipairs(self:GetAttackers()) do
			pikmin:ShakeOff()
		end
	end

	if not self:WaitInterruptible(1.45) then return end
	if not self.Dying then self:PlayBulborbAnimation("idle") end
end

function ENT:UpdateFootsteps()
	if self.Animation ~= "run" then
		self.LastRunCycle = 0
		self.LastStepIdx = 0
		return
	end

	local cycle = self:GetCycle()
	if cycle < (self.LastRunCycle or 0) then
		self.LastStepIdx = 0
	end
	self.LastRunCycle = cycle

	for i = 1, #STEP_PHASES do
		if i > (self.LastStepIdx or 0) and cycle >= STEP_PHASES[i] then
			self.LastStepIdx = i
			self:EmitSound(self.StepSound, 76, math.random(92, 105))
		end
	end
end

function ENT:RunBehaviour()
	while not self.Dying do
		local now = CurTime()
		if AI_DISABLED:GetBool() then
			self.loco:SetDesiredSpeed(0)
			self:PlayBulborbAnimation(self.Sleeping and "sleep" or "idle")
		elseif self.Sleeping then
			self.loco:SetDesiredSpeed(0)
			self:PlayBulborbAnimation("sleep")
			if now >= self.NextSnore then
				self.NextSnore = now + math.Rand(2.2, 2.8)
				self:EmitSound(self.SleepSound, 68, math.random(95, 105))
			end
			if self:ShouldWake(now) then
				self:WakeUp()
			end
		elseif now < (self.StunnedUntil or 0) then
			self.loco:SetDesiredSpeed(0)
			self:PlayBulborbAnimation("idle")
		else
			local shook = false
			if now >= self.NextSense then
				self.NextSense = now + 0.2
				local target = self:FindBulborbTarget(SENSE_RANGE)
				if target ~= self.BulborbTarget then self.MovePath:Invalidate() end
				self.BulborbTarget = target
				if cvars.Bool("pik_shakeoff") and now >= self.NextShake and #self:GetAttackers() >= FLICK_THRESHOLD then
					self.NextShake = now + 5.0
					self:ShakeAttackers()
					shook = true
				end
			end

			if not shook and not self.Dying then
				local target = self.BulborbTarget
				local pos = self:GetPos()
				if CanTarget(target, self) and pos:DistToSqr(self.Home) <= (LEASH_RANGE + 50) ^ 2 then
					if self:IsTargetInBiteRange(target) and HasClearAttack(self, target) then
						self:Bite(target)
					else
						self.loco:SetDesiredSpeed(CHASE_SPEED)
						self:PlayBulborbAnimation("run")
						self:MoveTowards(target:GetPos(), now)
					end
				elseif pos:DistToSqr(self.Home) >= HOME_RADIUS * HOME_RADIUS then
					self.BulborbTarget = nil
					self.loco:SetDesiredSpeed(RETURN_SPEED)
					self:PlayBulborbAnimation("run")
					self:MoveTowards(self.Home, now)
				else
					self.BulborbTarget = nil
					self:FallAsleep()
				end

				if not self.Dying and self.loco:IsStuck() then self:HandleStuck() end
			end
		end
		self:UpdateFootsteps()
		coroutine.yield()
	end
end

function ENT:HandleStuck()
	self.MovePath:Invalidate()
	self.loco:ClearStuck()
end

function ENT:OnInjured(dmgInfo)
	if self.Dying then return end
	if self.Sleeping or self.Animation == "sleep_start" then
		self.WakeRequested = true
	end
end

function ENT:OnContact(other)
	if self.Dying or not IsValid(other) then return end
	if other:GetClass() == "pikmin" and not other.Dead then
		if self.Sleeping or self.Animation == "sleep_start" then
			self.WakeRequested = true
		end
		other:StartTouch(self)
	elseif other:IsPlayer() and not AI_IGNORE_PLAYERS:GetBool() and other:Alive() and not other:GetNWBool("ispikmin") then
		if self.Sleeping or self.Animation == "sleep_start" then
			self.WakeRequested = true
		end
	end
end

function ENT:OnKilled()
	if self.Dying then return end
	self.Dying = true
	self.Sleeping = false
	self.PikIgnore = true
	self:SetHealth(0)
	self:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	self.loco:SetDesiredSpeed(0)

	for _, pikmin in ipairs(self:GetAttackers()) do
		pikmin:Drop()
	end

	self:PlayBulborbAnimation("dead", true)
	self:EmitSound(self.DeathSound, 82, math.random(96, 104))

	local idx = self:EntIndex()
	local duration = self:SequenceDuration(self:GetSequence())
	timer.Create("pikmin_bulborb_death_end_" .. idx, duration > 0 and duration + 0.05 or 1.95, 1, function()
		if not IsValid(self) then return end

		local carcass = ents.Create("prop_physics")
		if IsValid(carcass) then
			carcass:SetModel(self.CarcassModel or self:GetModel())
			-- Seat the baked collision hull on the same floor as the final frame.
			carcass:SetPos(self:GetPos() - Vector(0, 0, 5.6762))
			carcass:SetAngles(self:GetAngles())
			self:SetNotSolid(true)
			carcass:Spawn()

			if IsValid(carcass) then
				carcass.CarryOnion = true
				PikminPrepareCarcass(carcass, 8, 16, 10)
				TransferUndoAndCleanup(self, carcass)
			end
		end

		self:Remove()
	end)
end

function ENT:OnRemove()
	timer.Remove("pikmin_bulborb_death_end_" .. self:EntIndex())

	-- Undo and map cleanup can remove a live Bulborb while Pikmin are attached.
	for _, pikmin in ipairs(self:GetAttackers()) do
		local pos = pikmin:GetPos()
		pikmin:SetLatchedNonSolid(false)
		pikmin:SetParent(nil)
		pikmin:SetPos(pos + Vector(0, 0, 8))
		pikmin.AttackTarget = nil
		pikmin.Attacking = false
	end
end
