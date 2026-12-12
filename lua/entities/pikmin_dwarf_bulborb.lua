AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_dwarf_bulborb"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.Model = "models/pikmin/enemies/dwarf_bulborb.mdl"
ENT.CarcassModel = "models/pikmin/enemies/dwarf_bulborb_dead.mdl"

if CLIENT then
	function ENT:Draw()
		self:DrawModel()
	end
	return
end

ENT.CollisionMins = Vector(-20, -20, 0)
ENT.CollisionMaxs = Vector(34, 20, 56)
ENT.SequenceNames = {
	idle = "idle",
	run = "run",
	attack = "attack",
	flick = "flick",
	dead = "dead",
}
ENT.BiteSound = "pikmin/enemies/dwarf_bulborb/bite.wav"
ENT.ShakeSound = "pikmin/enemies/dwarf_bulborb/shake.wav"
ENT.DeathStartSound = "pikmin/enemies/dwarf_bulborb/death2.wav"
ENT.DeathEndSound = "pikmin/enemies/dwarf_bulborb/death1.wav"

local BITE_RANGE = 68
local SENSE_RANGE = 420
local LEASH_RANGE = 650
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
	self:SetMaxHealth(120)
	self:SetHealth(self:GetMaxHealth())
	self.Home = self:GetPos()
	self.NextSense = 0
	self.NextPath = 0
	self.NextShake = 0
	self.loco:SetStepHeight(22)
	self.loco:SetDeathDropHeight(48)

	self.MovePath = Path("Follow")
	self.MovePath:SetMinLookAheadDistance(48)
	self.MovePath:SetGoalTolerance(24)

	self.Animations = {}
	for state, sequence in pairs(self.SequenceNames) do
		self.Animations[state] = self:LookupSequence(sequence)
	end
	self:PlayBulborbAnimation("idle")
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
		start = enemy:WorldSpaceCenter(),
		endpos = target:WorldSpaceCenter(),
		filter = {enemy, target},
		mask = MASK_SOLID_BRUSHONLY,
	}).Hit
end

local function NearestTarget(enemy, candidates, count, origin)
	local nearest, best = nil, SENSE_RANGE * SENSE_RANGE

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

function ENT:FindBulborbTarget()
	local origin = self:GetPos()
	local target = NearestTarget(self, PikminList, PikminCount, origin)
	if target or AI_IGNORE_PLAYERS:GetBool() then return target end

	local players = player.GetAll()
	return NearestTarget(self, players, #players, origin)
end

function ENT:MoveTowards(goal, now)
	local pos = self:GetPos()

	if navmesh.GetNavAreaCount() > 0 then
		local path = self.MovePath
		if now >= self.NextPath and (not path:IsValid() or self.LastGoal:DistToSqr(goal) >= 48 * 48) then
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
	local ahead = pos + direction:GetNormalized() * 28
	local step = Vector(0, 0, 16)
	local ground = util.TraceLine({
		start = ahead + step,
		endpos = ahead - Vector(0, 0, 36),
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

function ENT:Bite(target)
	self.loco:SetDesiredSpeed(0)
	self.loco:FaceTowards(target:GetPos())
	self:PlayBulborbAnimation("attack", true)
	-- The jaw lunge snaps shut at frame 12 (0.40s at 30fps).
	coroutine.wait(0.40)
	if self.Dying then return end
	self:EmitSound(self.BiteSound, 75, math.random(96, 104))

	if not AI_DISABLED:GetBool() and CurTime() >= (self.StunnedUntil or 0)
		and CanTarget(target, self) then
		local offset = target:WorldSpaceCenter() - self:WorldSpaceCenter()
		if offset:LengthSqr() <= BITE_RANGE * BITE_RANGE and offset:GetNormalized():Dot(self:GetForward()) > 0.35
			and HasClearAttack(self, target) then
			local damage = DamageInfo()
			damage:SetDamage(28)
			damage:SetDamageType(DMG_SLASH)
			damage:SetAttacker(self)
			damage:SetInflictor(self)
			damage:SetDamagePosition(target:WorldSpaceCenter())
			target:TakeDamageInfo(damage)
		end
	end

	coroutine.wait(1.80)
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
	self:EmitSound(self.ShakeSound, 74, math.random(95, 105))
	-- Peak body shake occurs at frame 30 (1.00s at 30fps).
	coroutine.wait(1.00)
	if self.Dying then return end

	if not AI_DISABLED:GetBool() and cvars.Bool("pik_shakeoff")
		and CurTime() >= (self.StunnedUntil or 0) then
		for _, pikmin in ipairs(self:GetAttackers()) do
			pikmin:ShakeOff()
		end
	end

	coroutine.wait(1.50)
	if not self.Dying then self:PlayBulborbAnimation("idle") end
end

function ENT:RunBehaviour()
	while not self.Dying do
		local now = CurTime()
		local pos = self:GetPos()
		if AI_DISABLED:GetBool() or now < (self.StunnedUntil or 0) then
			self.loco:SetDesiredSpeed(0)
			self:PlayBulborbAnimation("idle")
		else
			local shook = false
			if now >= self.NextSense then
				self.NextSense = now + 0.2
				local target = self:FindBulborbTarget()
				if target ~= self.BulborbTarget then self.MovePath:Invalidate() end
				self.BulborbTarget = target
				if cvars.Bool("pik_shakeoff") and now >= self.NextShake and #self:GetAttackers() >= 3 then
					self.NextShake = now + 4.5
					self:ShakeAttackers()
					shook = true
				end
			end

			if not shook and not self.Dying then
				local target = self.BulborbTarget
				if CanTarget(target, self) then
					if self:WorldSpaceCenter():DistToSqr(target:WorldSpaceCenter()) <= (BITE_RANGE - 10) ^ 2
						and HasClearAttack(self, target) then
						self:Bite(target)
					else
						self.loco:SetDesiredSpeed(145)
						self:PlayBulborbAnimation("run")
						self:MoveTowards(target:GetPos(), now)
					end
				elseif pos:DistToSqr(self.Home) >= 24 * 24 then
					self.loco:SetDesiredSpeed(105)
					self:PlayBulborbAnimation("run")
					self:MoveTowards(self.Home, now)
				else
					self.loco:SetDesiredSpeed(0)
					self:PlayBulborbAnimation("idle")
				end

				if not self.Dying and self.loco:IsStuck() then self:HandleStuck() end
			end
		end
		coroutine.yield()
	end
end

function ENT:HandleStuck()
	self.MovePath:Invalidate()
	self.loco:ClearStuck()
end

function ENT:OnContact(other)
	if self.Dying or not IsValid(other) or other:GetClass() ~= "pikmin" or other.Dead then return end
	other:StartTouch(self)
end

function ENT:OnKilled()
	if self.Dying then return end
	self.Dying = true
	self.PikIgnore = true
	self:SetHealth(0)
	self:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	self.loco:SetDesiredSpeed(0)

	for _, pikmin in ipairs(self:GetAttackers()) do
		pikmin:Drop()
	end

	self:PlayBulborbAnimation("dead", true)
	self:EmitSound(self.DeathStartSound, 78, math.random(96, 104))

	local idx = self:EntIndex()
	timer.Create("pikmin_dwarf_death_sfx_" .. idx, 1.85, 1, function()
		if IsValid(self) then
			self:EmitSound(self.DeathEndSound, 78, math.random(96, 104))
		end
	end)

	local duration = self:SequenceDuration(self:GetSequence())
	timer.Create("pikmin_dwarf_death_end_" .. idx, duration > 0 and duration + 0.05 or 2.85, 1, function()
		if not IsValid(self) then return end

		local carcass = ents.Create("prop_physics")
		if IsValid(carcass) then
			carcass:SetModel(self.CarcassModel or self:GetModel())
			-- Seat the baked collision hull on the same floor as the final frame.
			carcass:SetPos(self:GetPos() - Vector(0, 0, 1.5741))
			carcass:SetAngles(self:GetAngles())
			self:SetNotSolid(true)
			carcass:Spawn()

			if IsValid(carcass) then
				carcass.CarryOnion = true
				PikminPrepareCarcass(carcass, 3, 6, 4)
				TransferUndoAndCleanup(self, carcass)
			end
		end

		self:Remove()
	end)
end

function ENT:OnRemove()
	local idx = self:EntIndex()
	timer.Remove("pikmin_dwarf_death_sfx_" .. idx)
	timer.Remove("pikmin_dwarf_death_end_" .. idx)

	-- Undo and map cleanup can remove a live Dwarf Bulborb while Pikmin are attached.
	for _, pikmin in ipairs(self:GetAttackers()) do
		local pos = pikmin:GetPos()
		pikmin:SetLatchedNonSolid(false)
		pikmin:SetParent(nil)
		pikmin:SetPos(pos + Vector(0, 0, 8))
		pikmin.AttackTarget = nil
		pikmin.Attacking = false
	end
end
