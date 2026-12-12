AddCSLuaFile()

-- Hostile Pikmin 1 Puffmin: hunts players, latches on, and can be shaken off by jumping.
ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_p1_puffmin"
ENT.Category = "#pikmin_p1"
ENT.SubCategory = "#spawnmenu.category.entities"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.LifeGaugeHeight = 40

if CLIENT then
	function ENT:Draw() self:DrawModel() end
	return
end

local P1_MODEL = "models/pikmin/p1/pikmin_puffmin1.mdl"
local CLASSIC_MODEL = "models/pikmin/pikmin_puffmin1.mdl"

local MAX_HEALTH = 20
local SENSE_RANGE = 700
local LATCH_RANGE = 34
local CHASE_SPEED = 130
local WANDER_SPEED = 45
local DRAIN_DAMAGE = 3
local DRAIN_INTERVAL = 0.5
local FLICK_JUMPS = 4
local FLICK_WINDOW = 3
local FLICK_STUN = 1.5

local AI_DISABLED = GetConVar("ai_disabled")
local AI_IGNORE_PLAYERS = GetConVar("ai_ignoreplayers")

function ENT:SpawnFunction(ply, tr, class)
	if not tr.Hit or tr.HitSky then return end
	local ent = ents.Create(class)
	if not IsValid(ent) then return end
	ent:SetPos(tr.HitPos + tr.HitNormal * 2)
	ent:SetAngles(Angle(0, ply:EyeAngles().y, 0))
	ent:Spawn()
	return ent
end

function ENT:Initialize()
	self:SetModel(file.Exists(P1_MODEL, "GAME") and P1_MODEL or CLASSIC_MODEL)
	self:SetCollisionBounds(Vector(-6, -6, 0), Vector(6, 6, 28))
	self:SetCustomCollisionCheck(true)
	self:SetMaxHealth(MAX_HEALTH)
	self:SetHealth(MAX_HEALTH)
	self.loco:SetStepHeight(12)
	self.loco:SetDeathDropHeight(120)
	self.Seq = {}
	for _, name in ipairs({"idle", "walking", "running", "attack", "p1_dead"}) do
		self.Seq[name] = self:LookupSequence(name)
	end
	self.NextSense = 0
	self.NextWander = 0
	self:PlayAnim("idle")
end

function ENT:PlayAnim(name)
	if self.Anim == name then return end
	local seq = self.Seq[name] or -1
	if seq < 0 then seq = self.Seq.idle or -1 end
	if seq >= 0 then self:ResetSequence(seq) self:SetCycle(0) end
	self.Anim = name
end

function ENT:BodyUpdate() self:FrameAdvance() end

local function CanHunt(ply)
	return IsValid(ply) and ply:IsPlayer() and ply:Alive() and not ply:GetNWBool("ispikmin")
end

function ENT:FindPrey()
	if AI_IGNORE_PLAYERS:GetBool() then return nil end
	local best, bestD = nil, SENSE_RANGE * SENSE_RANGE
	for _, ply in ipairs(player.GetAll()) do
		if CanHunt(ply) then
			local d = self:GetPos():DistToSqr(ply:GetPos())
			if d < bestD then best, bestD = ply, d end
		end
	end
	return best
end

-- Count jump presses to shake off latched Puffmin
local jumps = {}
hook.Add("KeyPress", "PikminP1PuffminFlick", function(ply, key)
	if key ~= IN_JUMP then return end
	local latched = false
	for _, ent in ipairs(ents.FindByClass("pikmin_p1_puffmin")) do
		if ent.LatchedTo == ply then latched = true break end
	end
	if not latched then jumps[ply] = nil return end
	local now = CurTime()
	local rec = jumps[ply]
	if not rec or now - rec.first > FLICK_WINDOW then rec = {first = now, n = 0} jumps[ply] = rec end
	rec.n = rec.n + 1
	if rec.n >= FLICK_JUMPS then
		jumps[ply] = nil
		for _, ent in ipairs(ents.FindByClass("pikmin_p1_puffmin")) do
			if ent.LatchedTo == ply then ent:Flick(ply) end
		end
	end
end)

function ENT:Latch(ply)
	self.LatchedTo = ply
	self.NextDrain = CurTime() + DRAIN_INTERVAL
	self:PlayAnim("attack")
	self.loco:SetDesiredSpeed(0)
	self:EmitSound(PikiSnd("pikmin/puffmin_attack.wav", true), 75, math.random(98, 105))
end

function ENT:Flick(ply)
	self.LatchedTo = nil
	self.StunUntil = CurTime() + FLICK_STUN
	local dir = (self:GetPos() - ply:GetPos()):GetNormalized()
	dir.z = 0.6
	self.loco:Jump()
	self.loco:SetVelocity(dir * 260 + Vector(0, 0, 220))
	self:PlayAnim("idle")
end

function ENT:RunBehaviour()
	while not self.Dying do
		local now = CurTime()
		if AI_DISABLED:GetBool() or now < (self.StunUntil or 0) then
			self.loco:SetDesiredSpeed(0)
			self:PlayAnim("idle")
		elseif IsValid(self.LatchedTo) and CanHunt(self.LatchedTo) then
			-- stay latched and drain health
			local ply = self.LatchedTo
			self:SetPos(ply:GetPos() + Vector(0, 0, 36))
			if now >= self.NextDrain then
				self.NextDrain = now + DRAIN_INTERVAL
				local dmg = DamageInfo()
				dmg:SetDamage(DRAIN_DAMAGE)
				dmg:SetDamageType(DMG_SLASH)
				dmg:SetAttacker(self)
				dmg:SetInflictor(self)
				ply:TakeDamageInfo(dmg)
				self:EmitSound(PikiSnd("pikmin/hit.wav", true), 60, math.random(98, 105))
			end
		else
			self.LatchedTo = nil
			if now >= self.NextSense then
				self.NextSense = now + 0.25
				self.Prey = self:FindPrey()
			end
			local prey = self.Prey
			if CanHunt(prey) then
				if self:GetPos():DistToSqr(prey:GetPos()) <= LATCH_RANGE * LATCH_RANGE then
					self:Latch(prey)
				else
					self.loco:SetDesiredSpeed(CHASE_SPEED)
					self:PlayAnim("running")
					self.loco:FaceTowards(prey:GetPos())
					self.loco:Approach(prey:GetPos(), 1)
				end
			else
				-- wander when no player target
				if now >= self.NextWander then
					self.NextWander = now + math.Rand(2, 5)
					self.WanderGoal = self:GetPos() + Vector(math.Rand(-1, 1), math.Rand(-1, 1), 0) * 120
				end
				if self.WanderGoal and self:GetPos():DistToSqr(self.WanderGoal) > 24 * 24 then
					self.loco:SetDesiredSpeed(WANDER_SPEED)
					self:PlayAnim("walking")
					self.loco:FaceTowards(self.WanderGoal)
					self.loco:Approach(self.WanderGoal, 1)
				else
					self.loco:SetDesiredSpeed(0)
					self:PlayAnim("idle")
				end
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

function ENT:OnKilled(dmginfo)
	if self.Dying then return end
	self.Dying = true
	self.LatchedTo = nil
	self:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	self.loco:SetDesiredSpeed(0)
	for _, child in ipairs(self:GetChildren()) do
		if child.Attacking and child.AttackTarget == self and child.Drop then child:Drop() end
	end
	self:PlayAnim("p1_dead")
	self:EmitSound(PikiSnd("pikmin/pikmin_die.wav", true), 70, math.random(80, 90))
	timer.Simple(1.5, function() if IsValid(self) then self:Remove() end end)
end
