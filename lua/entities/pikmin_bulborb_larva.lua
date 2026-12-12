AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_bulborb_larva"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.Model = "models/pikmin/enemies/bulborb_larva.mdl"
ENT.CarcassModel = "models/pikmin/enemies/bulborb_larva_dead.mdl"

-- Larvae pass through each other, so a brood born in one spot never gets wedged in a stack.
hook.Add("ShouldCollide", "PikminLarvaNoStack", function(a, b)
	if a.PikminLarva and b.PikminLarva then return false end
end)
ENT.PikminLarva = true

if CLIENT then
	function ENT:Draw()
		self:DrawModel()
	end
	return
end

ENT.CollisionMins = Vector(-18, -18, 0)
ENT.CollisionMaxs = Vector(18, 18, 32)
ENT.SequenceNames = {
	idle = "idle",
	run = "run",
	attack = "attack",
	attack_miss = "attack_miss",
	born = "born",
	dead = "dead",
}

ENT.BiteSound = "pikmin/enemies/dwarf_bulborb/bite.wav"
ENT.DeathSound = "pikmin/enemies/dwarf_bulborb/death2.wav"

local MAX_HEALTH = 45
local SENSE_RANGE = 450
local BITE_TRIGGER_RANGE = 42
local BITE_HIT_RADIUS = 36
local BITE_DAMAGE = 15
local CHASE_SPEED = 115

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

	enemy:SetPos(tr.HitPos + tr.HitNormal * 2)
	enemy:SetAngles(Angle(0, ply:EyeAngles().y, 0))
	enemy:Spawn()
	return enemy
end

function ENT:Initialize()
	self:SetModel(self.Model)
	self:SetCollisionBounds(self.CollisionMins, self.CollisionMaxs)
	self:SetCustomCollisionCheck(true)
	self:SetMaxHealth(MAX_HEALTH)
	self:SetHealth(MAX_HEALTH)

	self.NextSense = 0
	self.NextPath = 0
	self.loco:SetStepHeight(20)
	self.loco:SetDeathDropHeight(80)

	self.MovePath = Path("Follow")
	self.MovePath:SetMinLookAheadDistance(32)
	self.MovePath:SetGoalTolerance(24)

	self.Animations = {}
	for state, sequence in pairs(self.SequenceNames) do
		self.Animations[state] = self:LookupSequence(sequence)
	end
	self:PlayLarvaAnimation("idle")
end

function ENT:PlayLarvaAnimation(name, restart)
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
		start = enemy:GetPos() + Vector(0, 0, 16),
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
			local d = origin:DistToSqr(target:GetPos())
			if d < best and HasClearAttack(enemy, target) then
				nearest, best = target, d
			end
		end
	end

	return nearest
end

function ENT:FindLarvaTarget()
	local origin = self:GetPos()
	local target = NearestTarget(self, PikminList, PikminCount, origin, SENSE_RANGE)
	if target or AI_IGNORE_PLAYERS:GetBool() then return target end

	local players = player.GetAll()
	return NearestTarget(self, players, #players, origin, SENSE_RANGE)
end

function ENT:WaitInterruptible(duration)
	local finish = CurTime() + duration
	while CurTime() < finish do
		if self.Dying then return false end
		coroutine.wait(0.08)
	end
	return not self.Dying
end

function ENT:MoveTowards(goal, now)
	local pos = self:GetPos()

	if navmesh.GetNavAreaCount() > 0 then
		local path = self.MovePath
		if now >= self.NextPath and (not path:IsValid() or not self.LastGoal or self.LastGoal:DistToSqr(goal) >= 32 * 32) then
			self.NextPath = now + 0.4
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

	local ahead = pos + direction:GetNormalized() * 24
	local ground = util.TraceLine({
		start = ahead + Vector(0, 0, 20),
		endpos = ahead - Vector(0, 0, 40),
		filter = self,
		mask = MASK_NPCSOLID_BRUSHONLY,
	})
	if not ground.Hit or ground.HitNormal.z < 0.65 then return end

	self.loco:FaceTowards(goal)
	self.loco:Approach(ground.HitPos, 1)
end

function ENT:Bite(target)
	self.loco:SetDesiredSpeed(0)
	self.loco:FaceTowards(target:GetPos())
	self:PlayLarvaAnimation("attack", true)

	if not self:WaitInterruptible(0.45) then return end

	if not AI_DISABLED:GetBool() and CurTime() >= (self.StunnedUntil or 0)
		and CanTarget(target, self) then
		local mouthPos = self:GetPos() + self:GetForward() * 20 + Vector(0, 0, 14)
		if target:WorldSpaceCenter():DistToSqr(mouthPos) <= BITE_HIT_RADIUS * BITE_HIT_RADIUS then
			local dmg = DamageInfo()
			dmg:SetDamage(BITE_DAMAGE)
			dmg:SetDamageType(DMG_SLASH)
			dmg:SetAttacker(self)
			dmg:SetInflictor(self)
			dmg:SetDamagePosition(mouthPos)
			target:TakeDamageInfo(dmg)
			self:EmitSound(self.BiteSound, 72, math.random(120, 132))
		end
	end

	self:WaitInterruptible(0.65)
	if not self.Dying then
		self:PlayLarvaAnimation("idle")
	end
end

-- slide out of the Empress for a moment before hunting
function ENT:StartBorn(velocity)
	self.BornUntil = CurTime() + 0.6
	self.BornVelocity = velocity
	self:PlayLarvaAnimation("born", true)
end

function ENT:RunBehaviour()
	while not self.Dying do
		local now = CurTime()
		if now < (self.BornUntil or 0) then
			local vel = self.BornVelocity
			self.loco:SetDesiredSpeed(vel:Length())
			self.loco:Approach(self:GetPos() + vel, 1)
		elseif AI_DISABLED:GetBool() then
			self.loco:SetDesiredSpeed(0)
			self:PlayLarvaAnimation("idle")
		elseif now < (self.StunnedUntil or 0) then
			self.loco:SetDesiredSpeed(0)
			self:PlayLarvaAnimation("idle")
		else
			if now >= self.NextSense then
				self.NextSense = now + 0.25
				local target = self:FindLarvaTarget()
				if target ~= self.LarvaTarget then self.MovePath:Invalidate() end
				self.LarvaTarget = target
			end

			local target = self.LarvaTarget
			if CanTarget(target, self) then
				local distSqr = self:GetPos():DistToSqr(target:GetPos())
				if distSqr <= BITE_TRIGGER_RANGE * BITE_TRIGGER_RANGE and HasClearAttack(self, target) then
					self:Bite(target)
				else
					self.loco:SetDesiredSpeed(CHASE_SPEED)
					self:PlayLarvaAnimation("run")
					self:MoveTowards(target:GetPos(), now)
				end
			else
				self.loco:SetDesiredSpeed(0)
				self:PlayLarvaAnimation("idle")
			end
		end

		coroutine.yield()
	end
end

function ENT:OnContact(other)
	if self.Dying or not IsValid(other) then return end
	if other:GetClass() == "pikmin" and not other.Dead then
		other:StartTouch(self)
	end
end

function ENT:OnKilled()
	if self.Dying then return end
	self.Dying = true
	self.PikIgnore = true
	self:SetHealth(0)
	self:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	self.loco:SetDesiredSpeed(0)

	for _, child in ipairs(self:GetChildren()) do
		if child.Attacking and child.AttackTarget == self then
			child:Drop()
		end
	end

	self:PlayLarvaAnimation("dead", true)
	self:EmitSound(self.DeathSound, 74, math.random(120, 132))

	local idx = self:EntIndex()
	local duration = self:SequenceDuration(self:GetSequence())
	timer.Create("pikmin_bulborb_larva_death_end_" .. idx, duration > 0 and duration + 0.05 or 1.45, 1, function()
		if not IsValid(self) then return end

		local carcass = ents.Create("prop_physics")
		if IsValid(carcass) then
			carcass:SetModel(self.CarcassModel or self:GetModel())
			carcass:SetPos(self:GetPos())
			carcass:SetAngles(self:GetAngles())
			self:SetNotSolid(true)
			carcass:Spawn()

			if IsValid(carcass) then
				carcass.CarryOnion = true
				PikminPrepareCarcass(carcass, 1, 2, 1)
				TransferUndoAndCleanup(self, carcass)
			end
		end

		self:Remove()
	end)
end

function ENT:OnRemove()
	timer.Remove("pikmin_bulborb_larva_death_end_" .. self:EntIndex())

	for _, child in ipairs(self:GetChildren()) do
		if child.Attacking and child.AttackTarget == self then
			local pos = child:GetPos()
			child:SetLatchedNonSolid(false)
			child:SetParent(nil)
			child:SetPos(pos + Vector(0, 0, 6))
			child.AttackTarget = nil
			child.Attacking = false
		end
	end
end
