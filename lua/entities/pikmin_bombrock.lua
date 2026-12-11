AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "#pikmin_bombrock"
ENT.Author = "Pikmin ENHANCED"
ENT.Purpose = "Pikmin 2 bomb rock"
ENT.Category = "#pikmin"
ENT.SubCategory = "#spawnmenu.category.entities"
ENT.Spawnable = true
ENT.AdminOnly = false
ENT.AutomaticFrameAdvance = true
ENT.Model = "models/pikmin/bombrock.mdl"
ENT.PikminBombRock = true

-- pik_bombrock_mode:
--   0 = Pikmin 2: Pikmin attack it, one hit lights the fuse
--   1 = Pikmin 1: Yellow Pikmin carry it; thrown ones set it down lit
--   2 = Pikmin 3/4: any Pikmin can carry it the same way
local cv_mode = CreateConVar("pik_bombrock_mode", "0", FCVAR_ARCHIVE + FCVAR_REPLICATED,
	"Bomb rock rules: 0 = Pikmin 2 (hit to light), 1 = Pikmin 1 (Yellow Pikmin carry), 2 = Pikmin 3/4 (all Pikmin carry)", 0, 2)

if SERVER then
	AddCSLuaFile("pikmin_bombrock_scales.lua")
end

if CLIENT then
	-- glowing core starts scaled to 0 and swells out of the cracks once the fuse is lit
	local BONE_SCALES = include("pikmin_bombrock_scales.lua") or {}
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
		local frame = math.Clamp(self:GetCycle(), 0, 1) * math.max(data.frames - 1, 0)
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

	-- sparkler on the core attachment once fuse drops under 4s
	function ENT:Think()
		local lit = self:GetNWBool("PikBombLight", false) and not self:GetNoDraw()
		if lit and not self.LightFx and PikminJPA then
			self.LightFx = PikminJPA.Create("bombrock", 0x260, self:GetPos(), { ent = self, attachment = "core" })
		elseif not lit and self.LightFx then
			self.LightFx:Stop()
			self.LightFx = nil
		end
		if lit then
			local att = self:GetAttachment(self:LookupAttachment("core"))
			local dl = DynamicLight(self:EntIndex())
			if dl then
				dl.pos = att and att.Pos or self:WorldSpaceCenter()
				dl.r, dl.g, dl.b = 255, 150, 60
				dl.brightness = 1 + 0.5 * math.sin(CurTime() * 40)
				dl.decay = 1000
				dl.size = 140
				dl.dietime = CurTime() + 0.1
			end
		end
		self:SetNextClientThink(CurTime())
		return true
	end

	function ENT:OnRemove()
		if self.LightFx then
			self.LightFx:Stop()
			self.LightFx = nil
		end
	end

	function ENT:Draw()
		self:DrawModel()
	end
	return
end

-- Pikmin 2 bomb rock (30 Hz animation frame timings, UNIT scales game units to model units)

local UNIT = 2
local FUSE_LIFE = 4.5
local LIGHT_EFX_LIFE = 4.0            -- start sparkler when remaining fuse < 4s
local EXPLODE_DELAY = 10 / 30         -- 10 frames after fuse runs out
local BLAST_RADIUS = 90 * UNIT
local BLAST_HEIGHT = 50 * UNIT
local ENEMY_DAMAGE = 500
local BOSS_HEALTH_RATIO = 0.6
local NAVI_DAMAGE = 10                -- player damage
local DAMAGE_LIMIT = 1                -- hits needed to light
local TRIGGER_LIMIT = 15              -- chain reaction delay (frames)
local BITTER_HITS = 5                 -- hits to shatter when bittered
local PIKI_BLOW = 200 * UNIT
local NAVI_BLOW = 100 * UNIT
local START_SE_FRAME = 2
local HIT_START_FRAMES = 30
local HIT_LOOP_FRAMES = 8
local HOLD_HEIGHT = 30                -- carry height above Pikmin's head
local HOLD_SCALE = 0.75
local PICKUP_RANGE = 34

local SND_FUSE = "pikmin/bombrock/fuse.wav"
local SND_START = "pikmin/bombrock/start.wav"
local SND_EXPLODE = "pikmin/bombrock/explode.wav"
local SND_SWALLOWED = "pikmin/bombrock/bigenemy.wav"

local EXPLOSION_FX = { 0x008, 0x009, 0x00A, 0x00B, 0x00C, 0x00D, 0x00E, 0x00F }

function ENT:SpawnFunction(ply, tr, class)
	if not tr.Hit then return end
	local ent = ents.Create(class)
	ent:SetPos(tr.HitPos + tr.HitNormal * 4)
	ent:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
	ent:Spawn()
	ent:Activate()
	return ent
end

function ENT:Initialize()
	self:SetModel(self.Model)
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetUseType(SIMPLE_USE)
	local phys = self:GetPhysicsObject()
	if IsValid(phys) then
		phys:SetMass(40)
		phys:SetDamping(0.5, 4)   -- keep it from rolling away on its own
		phys:Wake()
	end
	-- Pikmin only attack targets with health; the bomb never actually loses HP
	self:SetMaxHealth(1000)
	self:SetHealth(1000)

	self.Life = FUSE_LIFE
	self.Hits = 0
	self.BitterHits = 0
	self.ChainTimer = 0
	self:Transit("wait")
end

-- Animation (30 fps game frame counter)
function ENT:StartMotion(seq, frames, loop)
	self:ResetSequence(self:LookupSequence(seq))
	self:SetCycle(0)
	self:SetPlaybackRate(1)
	self.Seq, self.SeqFrames, self.SeqLoop, self.Frame = seq, frames, loop, 0
	self.Playing = true
end

function ENT:StopMotion()
	self:ResetSequence(self:LookupSequence("idle"))
	self:SetPlaybackRate(0)
	self:SetCycle(0)
	self.Playing = false
	self.Frame = 0
end

-- States
local STATES = {}

function ENT:Transit(name)
	local old = STATES[self.State]
	if old and old.cleanup then old.cleanup(self) end
	self.State = name
	local st = STATES[name]
	if st and st.init then st.init(self) end
end

-- sits still until hit, then plays hit_start and transitions to bomb
STATES.wait = {
	init = function(self)
		self:StopMotion()
		self.ExplodeDelay = 0
	end,
	exec = function(self, dt)
		if self.Playing then
			self:Burn(dt)
			if self.Frame >= START_SE_FRAME and not self.StartSE then
				self.StartSE = true
				self:EmitSound(SND_START, 75)
			end
			if self.Frame >= HIT_START_FRAMES - 1 then
				self:Transit("bomb")
			end
		elseif self:IsAnimStart(dt) then
			self:Light()
		end
	end,
}

-- hit_loop until fuse runs out, then 10 frame delay before exploding
STATES.bomb = {
	init = function(self)
		self:StartMotion("hit_loop", HIT_LOOP_FRAMES, true)
		self.ExplodeDelay = 0
	end,
	exec = function(self, dt)
		self:Burn(dt)
		if self.Life <= 0 then
			self.ExplodeDelay = self.ExplodeDelay + dt
			if self.ExplodeDelay >= EXPLODE_DELAY then
				self:Explode()
			end
		end
	end,
}

-- swallowed by Emperor Bulblax: hidden until it blows up inside
STATES.eaten = {
	init = function(self)
		self:StopMotion()
		self:StopFuse()
	end,
}

STATES.held = {
	init = function(self)
		self:StopMotion()
	end,
}

function ENT:IsLit()
	return self.Playing or self.State == "bomb"
end

-- alive and waiting (not lit or held)
function ENT:CanEat()
	return self.State == "wait" and not self.Playing and not self.Exploded and not IsValid(self.Holder)
end

function ENT:IsAnimStart(dt)
	if self.Hits >= DAMAGE_LIMIT then return true end
	if self.ChainTimer > 0 then
		self.ChainTimer = self.ChainTimer + dt * 30
		if self.ChainTimer > TRIGGER_LIMIT then
			self.ChainTimer = 0
			return true
		end
	end
	return false
end

-- light the fuse and make Pikmin let go
function ENT:Light()
	if self:IsLit() or self.Exploded then return end
	self:StartMotion("hit_start", HIT_START_FRAMES, false)
	self.StartSE = false
	self.PikIgnore = true
	self:ReleaseAttackers()
	if not self.FuseSound then
		self.FuseSound = CreateSound(self, SND_FUSE)
	end
	self.FuseSound:PlayEx(0.8, 100)
end

function ENT:StopFuse()
	if self.FuseSound then self.FuseSound:Stop() end
	self:SetNWBool("PikBombLight", false)
end

-- drain fuse timer
function ENT:Burn(dt)
	self.Life = self.Life - dt
	if self.Life < LIGHT_EFX_LIFE and not self:GetNWBool("PikBombLight", false) and not IsValid(self.Holder) then
		self:SetNWBool("PikBombLight", true)
	end
end

function ENT:GetAttackers()
	local out = {}
	for i = 1, (PikminCount or 0) do
		local pik = PikminList[i]
		if IsValid(pik) and pik.AttackTarget == self then out[#out + 1] = pik end
	end
	return out
end

function ENT:ReleaseAttackers()
	for _, pik in ipairs(self:GetAttackers()) do
		pik.Attacking = false
		pik.AttackTarget = nil
		if pik:GetParent() == self then
			local pos = pik:GetPos()
			pik:SetLatchedNonSolid(false)
			pik:SetParent()
			pik:SetPos(pos + Vector(0, 0, 8))
		end
	end
end

-- any hit counts toward lighting the bomb
function ENT:OnTakeDamage(dmg)
	if self.Exploded or self.State == "eaten" then return 0 end
	if IsValid(self.Holder) then return 0 end
	local attacker = dmg:GetAttacker()
	if IsValid(attacker) and attacker:IsPlayer() then self.Lighter = attacker end
	local inflictor = dmg:GetInflictor()
	if IsValid(inflictor) and inflictor:GetClass() == "pikmin" and IsValid(inflictor.Olimar) then
		self.Lighter = inflictor.Olimar
	end
	if self.Bittered then
		self.BitterHits = self.BitterHits + 1
		if self.BitterHits >= BITTER_HITS then self:Fizzle() end
		return 0
	end
	-- in carry modes Pikmin don't attack bomb rocks, though other hits still light them
	self.Hits = self.Hits + 1
	return 0
end

-- petrified bombs shatter after 5 hits without exploding
function ENT:Fizzle()
	self.Exploded = true
	self:StopFuse()
	local ed = EffectData()
	ed:SetOrigin(self:WorldSpaceCenter())
	util.Effect("GlassImpact", ed)
	self:Remove()
end

-- chain reaction from another bomb (closer = shorter delay)
function ENT:ChainFrom(other)
	if self:IsLit() or self.Exploded or self.State == "eaten" or self.ChainTimer ~= 0 then return end
	local d2 = self:GetPos():DistToSqr(other:GetPos()) / (UNIT * UNIT)
	local r2 = (BLAST_RADIUS / UNIT) ^ 2
	self.ChainTimer = math.floor((1 - d2 / r2) * TRIGGER_LIMIT) + 1
	self.Lighter = self.Lighter or other.Lighter
	if IsValid(self.Holder) then self:Drop(true) end
end

-- explosion: damages enemies, kills Pikmin, knocks players back, chains other bombs
function ENT:Explode()
	if self.Exploded then return end
	self.Exploded = true
	self:StopFuse()
	self:SetNWBool("PikBombLight", false)

	local pos = self:WorldSpaceCenter()
	if IsValid(self.Holder) then pos = self.Holder:GetPos() + Vector(0, 0, 10) end
	if PikminJPA and PikminJPA.Play then PikminJPA.Play("bombrock", EXPLOSION_FX, pos, 1) end
	sound.Play(SND_EXPLODE, pos, 100, 100, 1)
	util.ScreenShake(pos, 8, 20, 0.6, 1200)
	if self:WaterLevel() > 0 then
		local ed = EffectData()
		ed:SetOrigin(pos)
		ed:SetScale(30)
		util.Effect("watersplash", ed)
	end

	local attacker = IsValid(self.Lighter) and self.Lighter or self
	local minZ, maxZ = pos.z - BLAST_HEIGHT, pos.z + BLAST_HEIGHT
	for _, ent in ipairs(ents.FindInSphere(pos, BLAST_RADIUS)) do
		if ent ~= self and IsValid(ent) then
			local epos = ent:GetPos()
			if epos.z <= maxZ and epos.z >= minZ then
				self:BlastHit(ent, pos, attacker)
			end
		end
	end
	self:Remove()
end

local function Blow(pos, from, speed)
	local dir = pos - from
	dir.z = 0
	if dir:LengthSqr() < 1 then dir = VectorRand() dir.z = 0 end
	dir:Normalize()
	return dir * speed + Vector(0, 0, speed)
end

function ENT:BlastHit(ent, pos, attacker)
	local class = ent:GetClass()
	if ent.PikminBombRock then
		ent:ChainFrom(self)
		return
	end
	if class == "pikmin" then
		if ent.Dead then return end
		-- launch Pikmin and kill them (Bulbmin survive)
		if ent.Attacking then
			ent.Attacking = false
			ent.AttackTarget = nil
			ent:SetLatchedNonSolid(false)
			ent:SetParent()
		end
		if ent.Carrying then ent:Drop() end
		ent.Thrown = false
		if IsValid(ent.Phys) then
			ent.Phys:EnableMotion(true)
			ent.Phys:Wake()
			ent.Phys:SetVelocity(Blow(ent:GetPos(), pos, PIKI_BLOW))
		end
		if ent.Color ~= 6 then
			timer.Simple(0.5, function()
				if IsValid(ent) and not ent.Dead then
					local d = DamageInfo()
					d:SetDamage(10000)
					d:SetDamageType(DMG_BLAST)
					d:SetAttacker(attacker)
					d:SetInflictor(self)
					ent:TakeDamageInfo(d)
					if IsValid(ent) and not ent.Dead and ent.Die then ent:Die() end
				end
			end)
		end
		return
	end
	if ent:IsPlayer() then
		if not ent:Alive() then return end
		local d = DamageInfo()
		d:SetDamage(NAVI_DAMAGE)
		d:SetDamageType(DMG_BLAST)
		d:SetAttacker(attacker)
		d:SetInflictor(self)
		ent:TakeDamageInfo(d)
		ent:SetVelocity(Blow(ent:GetPos(), pos, NAVI_BLOW * 2))
		return
	end
	if ent.PikminEnemy or ent:IsNPC() or ent:IsNextBot() then
		if ent:Health() <= 0 then return end
		local d = DamageInfo()
		d:SetDamage(ENEMY_DAMAGE * (ent.PikminBoss and BOSS_HEALTH_RATIO or 1))
		d:SetDamageType(DMG_BLAST)
		d:SetAttacker(attacker)
		d:SetInflictor(self)
		d:SetDamagePosition(pos)
		ent:TakeDamageInfo(d)
		return
	end
	-- shove physics props and damage breakables
	local phys = ent:GetPhysicsObject()
	if IsValid(phys) and ent:GetMoveType() == MOVETYPE_VPHYSICS then
		local dir = ent:WorldSpaceCenter() - pos
		dir:Normalize()
		phys:ApplyForceCenter(dir * phys:GetMass() * 600)
	end
	if ent:Health() > 0 and class ~= "pikmin_onion" and class ~= "pikmin_onion_master" and class ~= "pikmin_onion_p3" then
		local d = DamageInfo()
		d:SetDamage(100)
		d:SetDamageType(DMG_BLAST)
		d:SetAttacker(attacker)
		d:SetInflictor(self)
		ent:TakeDamageInfo(d)
	end
end

-- Emperor Bulblax swallow handling (see pikmin_emperor_bulblax.lua)
function ENT:StickToMouth(eater)
	if not self:CanEat() then return false end
	self:Transit("eaten")
	self.EatenBy = eater
	self:SetNoDraw(true)
	self:SetNotSolid(true)
	local phys = self:GetPhysicsObject()
	if IsValid(phys) then phys:EnableMotion(false) end
	self:SetParent(eater)
	self.PikIgnore = true
	self:ReleaseAttackers()
	return true
end

function ENT:BlowInMouth()
	if self.Exploded then return end
	self.Exploded = true
	self:StopFuse()
	sound.Play(SND_SWALLOWED, self:GetPos(), 90, 100, 1)
	self:Remove()
end

function ENT:SpitOut(pos, vel)
	if self.State ~= "eaten" then return end
	self:SetParent()
	self:SetPos(pos)
	self:SetNoDraw(false)
	self:SetNotSolid(false)
	self.EatenBy = nil
	self.PikIgnore = nil
	local phys = self:GetPhysicsObject()
	if IsValid(phys) then
		phys:EnableMotion(true)
		phys:Wake()
		if vel then phys:SetVelocity(vel) end
	end
	self:Transit("wait")
end

-- Pikmin 1 / 3 / 4 carry rules: squad Pikmin carry bomb rocks overhead, set them down lit
-- when thrown (or unlit when dismissed), and blow up if eaten while holding one.
function ENT:CanBeHeldBy(pik)
	local mode = cv_mode:GetInt()
	if mode == 0 then return false end
	if mode == 1 and pik.Color ~= 2 then return false end
	return not pik.Dead and not pik.Dismissed and IsValid(pik.Olimar) and not pik.Thrown
		and not pik.Attacking and not pik.Carrying and not pik.Drinking and not pik.Drowning
		and not pik.BurnTick and not pik.Poison and not IsValid(pik.HeldBombRock) and not IsValid(pik:GetParent())
end

function ENT:PickUp(pik)
	self.Holder = pik
	pik.HeldBombRock = self
	self.HolderWasThrown = false
	self:Transit("held")
	local phys = self:GetPhysicsObject()
	if IsValid(phys) then phys:EnableMotion(false) end
	self:SetNotSolid(true)
	self:SetModelScale(HOLD_SCALE, 0.15)
	self:SetPos(pik:GetPos() + Vector(0, 0, HOLD_HEIGHT))
	self:SetAngles(Angle(0, pik:GetAngles().y, 0))
	self:SetParent(pik)
	self.PikIgnore = true
	pik:EmitSound("pikmin/hit.wav", 70, 130)
end

function ENT:Drop(lit, pos)
	local pik = self.Holder
	self.Holder = nil
	if IsValid(pik) then pik.HeldBombRock = nil end
	local at = pos or (IsValid(pik) and pik:GetPos() + Vector(0, 0, 12)) or self:GetPos()
	self:SetParent()
	self:SetPos(at)
	self:SetAngles(Angle(0, self:GetAngles().y, 0))
	self:SetModelScale(1, 0.15)
	self:SetNotSolid(false)
	local phys = self:GetPhysicsObject()
	if IsValid(phys) then
		phys:EnableMotion(true)
		phys:Wake()
	end
	self.PikIgnore = cv_mode:GetInt() ~= 0 or nil
	self.State = "wait"
	if lit then
		self:Light()
		self:SetNWBool("PikBombLight", false)
	end
end

function ENT:UpdateCarry()
	local pik = self.Holder
	if IsValid(pik) then
		if pik.Dead then
			self:Drop(true)
		elseif pik.Thrown then
			self.HolderWasThrown = true
		elseif pik.Attacking or (self.HolderWasThrown and not pik.Thrown) then
			self:Drop(true)
		elseif pik.Dismissed or pik.Carrying then
			self:Drop(false)
		end
		return
	elseif self.State == "held" then
		self:Drop(true)
		return
	end

	-- Pikmin only attack bomb rocks under Pikmin 2 rules (and only while unlit)
	if self.State == "wait" and not self:IsLit() then
		local ignore = cv_mode:GetInt() ~= 0 or nil
		if ignore and not self.PikIgnore then self:ReleaseAttackers() end
		self.PikIgnore = ignore
	end

	if self.State ~= "wait" or self:IsLit() or cv_mode:GetInt() == 0 then return end
	if (self.NextPickupScan or 0) > CurTime() then return end
	self.NextPickupScan = CurTime() + 0.15
	local mine = self:GetPos()
	for i = 1, (PikminCount or 0) do
		local pik = PikminList[i]
		if IsValid(pik) and pik:GetPos():DistToSqr(mine) < (PICKUP_RANGE + 26) ^ 2 and self:CanBeHeldBy(pik) then
			self:PickUp(pik)
			return
		end
	end
end

-- if a carrier dies to an enemy bite, detonate immediately in their mouth
hook.Add("EntityTakeDamage", "PikminBombRockCarrier", function(ent, dmg)
	local bomb = ent.HeldBombRock
	if not IsValid(bomb) or ent:GetClass() ~= "pikmin" then return end
	local attacker = dmg:GetAttacker()
	if IsValid(attacker) and (attacker.PikminEnemy or attacker:IsNPC()) and dmg:GetDamage() >= (ent.PikHP or 1) then
		bomb:Explode()
	end
end)

function ENT:Think()
	local now = CurTime()
	local dt = math.Clamp(now - (self.LastThink or now), 0, 0.2)
	self.LastThink = now

	if self.Playing then
		self.Frame = self.Frame + dt * 30
		if self.SeqLoop and self.Frame >= self.SeqFrames then
			self.Frame = self.Frame % self.SeqFrames
		end
	end

	self:UpdateCarry()
	local st = STATES[self.State]
	if st and st.exec and IsValid(self) and not self.Exploded then
		st.exec(self, dt)
	end

	self:NextThink(now)
	return true
end

function ENT:OnRemove()
	self:StopFuse()
	if IsValid(self.Holder) then self.Holder.HeldBombRock = nil end
	if self.State ~= "eaten" then self:ReleaseAttackers() end
end
