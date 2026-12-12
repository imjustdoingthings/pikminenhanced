-- Shared Snagret behavior. Each entity gets its own motion and targeting tables.
local ENT = ENT
local pileated = ENT.Pileated
local scaleFile = pileated and "pikmin_pileated_snagret_scales.lua" or "pikmin_snagret_scales.lua"

if SERVER then
	AddCSLuaFile(scaleFile)
end

if CLIENT then
	-- bone scale tracks from the animations (beak slots on swallow, neck crumpling on death)
	local BONE_SCALES = include(scaleFile) or {}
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

	-- Dust rings while turning/surfaced and death feathers.
	local function SetForever(self, key, on, id)
		local em = self[key]
		if on then
			if not em and PikminJPA then
				self[key] = PikminJPA.Create("snagret", id, self:GetPos(), { ent = self })
			end
		elseif em then
			em:Stop()
			self[key] = nil
		end
	end

	function ENT:Think()
		SetForever(self, "RotFx", self:GetNW2Bool("SnagretRotFx", false), 0x0A9)
		SetForever(self, "WaitFx", self:GetNW2Bool("SnagretWaitFx", false), 0x0AA)
		local dead = self:GetNW2Float("SnagretDeadFx", 0)
		if dead > 0 and dead ~= self.DeadFxTime and PikminJPA then
			self.DeadFxTime = dead
			if pileated then
				PikminJPA.CreateSet("pileated_snagret", { 0x1F2, 0x1F3, 0x1F4, 0x1F5 }, self:GetPos(), { ent = self, attachment = "foot" })
			else
				PikminJPA.CreateSet("snagret", { 0x0A4, 0x0A5, 0x0A6, 0x0A7 }, self:GetPos(), { ent = self, attachment = "body3" })
			end
		end
		self:SetNextClientThink(CurTime())
		return true
	end

	function ENT:OnRemove()
		SetForever(self, "RotFx", false)
		SetForever(self, "WaitFx", false)
	end

	function ENT:Draw()
		-- Visibility travels with the pose. Server-side SetNoDraw would
		-- stop network updates while buried, including the move to the next hole.
		if self:GetSequenceName(self:GetSequence()) == "buried" then return end
		self:DrawModel()
	end
	return
end

-- Distances are game units scaled to model units by UNIT.

local UNIT = 2
local MAX_HEALTH = (pileated and 5000 or 1500)
local LIFE_INCREMENT = 10                         -- restored each time it surfaces
local TERRITORY_RADIUS = (pileated and 380 or 80) * UNIT
local MUSIC_RADIUS = 400 * UNIT
local SIGHT_RADIUS = (pileated and 400 or 150) * UNIT
local VIEW_ANGLE = math.rad(90)
local TURN_RATE = 0.1
local TURN_MAX = math.rad(10)
local TURN_END = math.rad(25)
local APPEAR_DISTANCE = 120 * UNIT
local UNDERGROUND_TIME = 2.5
local WAIT_TIME = (pileated and 0.5 or 2.5)
local FAST_APPEAR_CHANCE = 0.6                    -- chance for quick emerge vs struggle
local POISON_DAMAGE = (pileated and 400 or 200)                         -- per White Pikmin swallowed
local ATTACK_DAMAGE = 10                          -- beak strike on a player
local STRUGGLE_TIME = 1.5
local SHAKE_RANGE = 40 * UNIT
local SHAKE_KNOCKBACK = 200
local SHAKE_DAMAGE = 1
local UNLATCHED_DAMAGE_SCALE = 0.1                -- damage reduction for unlatched hits
local NECK_RADIUS = 17 * UNIT
local HEAD_RADIUS = (pileated and 25 or 20) * UNIT
local CARCASS_MIN_CARRIERS = 5
local CARCASS_MAX_CARRIERS = 10
local CARCASS_SPROUTS = (pileated and 25 or 15)

-- Shake-off thresholds: { stuck Pikmin limit, hits needed }
local SHAKE_OFF_TABLE = { { 4, 15 }, { 8, 25 }, { 12, 30 }, { math.huge, 35 } }

-- Attack zones around the face (zone i plays hit animation i)
local ZONES = {
	{ anim = "hit_near", center = { 40, 0 },   fwd = { 0, 80 },    side = { -30, 30 } },
	{ anim = "hit",      center = { 120, 0 },  fwd = { 80, 160 },  side = { -30, 30 } },
	{ anim = "hit_far",  center = { 190, 0 },  fwd = { 160, 220 }, side = { -30, 30 } },
	{ anim = "hit_r",    center = { 90, 80 },  fwd = { 50, 130 },  side = { 50, 110 } },
	{ anim = "hit_l",    center = { 90, -80 }, fwd = { 50, 130 },  side = { -110, -50 } },
}
if pileated then
	ZONES = {
		{ anim = "hit_near", center = { 60, 0 },    fwd = { 0, 120 },   side = { -30, 30 } },
		{ anim = "hit",      center = { 150, 0 },   fwd = { 120, 180 }, side = { -30, 30 } },
		{ anim = "hit_far",  center = { 220, 0 },   fwd = { 180, 260 }, side = { -30, 30 } },
		{ anim = "hit_r",    center = { 120, 80 },  fwd = { 80, 160 },  side = { 50, 110 } },
		{ anim = "hit_l",    center = { 120, -80 }, fwd = { 80, 160 },  side = { -110, -50 } },
	}
end
local ZONE_HEIGHT = 40 * UNIT

-- the hull only covers the base of the neck; the neck itself is the chain of n0..n8 attachments
ENT.CollisionMins = Vector(-30, -30, 0)
ENT.CollisionMaxs = Vector(30, 30, 120)
local NECK_ATTACHMENTS = { "n0", "n1", "n2", "n3", "n4", "n5", "n6", "n7", "n8", "kuti" }
if pileated then
	NECK_ATTACHMENTS = { "foot", "knee", "n3", "n4", "n5", "n6", "n7", "n8", "kuti" }
end
local HEAD_SEGMENT = #NECK_ATTACHMENTS - 1                            -- segment n8 -> kuti carries the 'head' part
local MOUTH_ATTACHMENTS = { "kamu1", "kamu2", "kamu3" }

local AI_DISABLED = GetConVar("ai_disabled")
local AI_IGNORE_PLAYERS = GetConVar("ai_ignoreplayers")

-- Animations (30 fps): keys = { [frame] = key event number }, loop = { start, end } until finished
local ANIM_FPS = 30
local ANIMS = {
	buried   = { seq = "buried",   frames = 2 },
	dead     = { seq = "dead",     frames = 165, keys = { [67] = 2, [75] = 2, [110] = 5, [131] = 3, [143] = 4, [149] = 4 } },
	appear1  = { seq = "appear1",  frames = 55,  keys = { [14] = 2 } },
	appear2  = { seq = "appear2",  frames = 165, keys = { [20] = 2, [58] = 3, [115] = 4, [141] = 5 } },
	dive     = { seq = "dive",     frames = 36,  keys = { [12] = 2, [28] = 3 } },
	hit_near = { seq = "hit_near", frames = 81,  keys = { [33] = 2, [36] = 3, [48] = 4 } },
	hit      = { seq = "hit",      frames = 80,  keys = { [32] = 2, [34] = 3, [48] = 4 } },
	hit_far  = { seq = "hit_far",  frames = 80,  keys = { [32] = 2, [36] = 3, [48] = 4 } },
	hit_r    = { seq = "hit_r",    frames = 75,  keys = { [28] = 2, [32] = 3, [48] = 4 } },
	hit_l    = { seq = "hit_l",    frames = 75,  keys = { [28] = 2, [32] = 3, [48] = 4 } },
	wait     = { seq = "wait",     frames = 50,  loop = { 0, 49 } },
	eat      = { seq = "eat",      frames = 70,  keys = { [42] = 2 } },
	struggle = { seq = "struggle", frames = 20,  loop = { 0, 19 } },
}

if pileated then
	ANIMS.jump = { seq = "jump", frames = 45, loop = { 10, 34 }, keys = { [10] = 2, [32] = 3 } }
	ANIMS.dead = { seq = "dead", frames = 146, keys = { [65] = 5, [89] = 2, [118] = 3, [131] = 4 } }
	ANIMS.dive = { seq = "dive", frames = 50, keys = { [12] = 2, [31] = 3, [33] = 4, [45] = 5 } }
	ANIMS.hit_near.frames = 80
	ANIMS.appear1.keys = { [13] = 2, [17] = 3, [30] = 4 }
	ANIMS.appear2.keys = { [20] = 2, [58] = 3, [115] = 4, [145] = 5, [159] = 6 }
end

-- Sound cues: { frame, sound, pitch, volume (0-127) }
local SND = "pikmin/enemies/snagret/"
local SOUNDS = {
	appear = SND .. "appear.wav",
	dig = SND .. "dig.wav",
	shout = SND .. "shout.wav",
	eat = SND .. "eat.wav",
	drink = SND .. "drink.wav",
	turn = SND .. "turn.wav",
	mogaku = SND .. "mogaku.wav",
	dead1 = SND .. "dead1.wav",
	dead2 = SND .. "dead2.wav",
	rumble = SND .. "rumble.wav",
	fall1 = SND .. "fall1.wav",
	fall2 = SND .. "fall2.wav",
	land = SND .. "land.wav",
}
if pileated then
	for _, clip in ipairs({ "jump", "foot", "dive", "down", "settle" }) do
		SOUNDS[clip] = "pikmin/enemies/pileated_snagret/" .. clip .. ".wav"
	end
end
for _, path in pairs(SOUNDS) do util.PrecacheSound(path) end

local CUES = {
	appear1 = { { 2, "appear", 1.0, 127 } },
	appear2 = {
		{ 1, "rumble", 1.0, 127 }, { 2, "dig", 1.0, 127 }, { 55, "appear", 1.0, 80 },
		{ 91, "shout", 1.05, 127 }, { 130, "appear", 0.943, 127 }, { 141.2, "shout", 1.034, 127 },
	},
	dead = {
		{ 11.4, "dead1", 1.0, 127 }, { 68.4, "dead2", 0.775, 127 }, { 112, "fall1", 0.745, 127 },
		{ 117, "fall1", 0.761, 127 }, { 122, "fall1", 0.715, 127 }, { 127, "fall1", 0.745, 127 },
		{ 131, "fall2", 0.73, 127 },
	},
	dive = { { 1, "dig", 1.0, 127 }, { 16, "appear", 0.821, 90 } },
	hit = { { 7.3, "shout", 0.988, 127 }, { 34.4, "eat", 1.0, 127 } },
	hit_far = { { 7, "shout", 1.034, 127 }, { 35.6, "eat", 1.0, 127 } },
	hit_l = { { 7.1, "shout", 0.958, 127 }, { 33.1, "eat", 1.0, 127 } },
	hit_near = { { 7.4, "shout", 1.0, 127 }, { 33.3, "eat", 1.0, 127 } },
	hit_r = { { 6.8, "shout", 0.958, 127 }, { 32.8, "eat", 1.0, 127 } },
	eat = { { 14.6, "eat", 1.0, 33 }, { 26.1, "drink", 1.0, 127 } },
	struggle = { { 0, "mogaku", 1.0, 127 } },
}
if pileated then
	CUES.appear1 = { { 2, "appear", 1, 127 }, { 31, "foot", 1.263, 127 } }
	CUES.appear2 = {
		{ 1, "rumble", 1, 127 }, { 2, "dig", 1, 127 }, { 55, "appear", 1, 105 },
		{ 91, "shout", 1.05, 127 }, { 116.1, "dig", 0.943, 127 },
		{ 141.2, "shout", 1.034, 127 }, { 160, "foot", 1.263, 127 },
	}
	CUES.jump = { { 5, "jump", 1, 127 }, { 31, "foot", 1.263, 127 } }
	CUES.dive = { { 10, "jump", 1, 127 }, { 31, "dive", 1, 127 }, { 32, "dig", 1, 127 } }
	CUES.dead = {
		{ 11.4, "dead1", 1, 127 }, { 69, "fall1", 0.745, 127 }, { 74, "fall1", 0.745, 127 },
		{ 79, "fall1", 0.745, 127 }, { 84, "fall1", 1, 127 }, { 89, "fall2", 0.745, 127 },
		{ 118, "down", 0.775, 127 }, { 134, "settle", 0.775, 93 },
	}
end
local SOUND_LEVEL = 90

-- particle sets (lua/pikmin_fx/snagret.lua)
local DIVE_FX = { 0x0A0, 0x0A1, 0x0A2, 0x0A3 }
local DEAD_HANE_FX = { 0x0A8 }
local DOWN_SMOKE_FX = { 0x053 }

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

-- invulnerable underground and while dying; Pikmin hitting it without being stuck on it deal 10%
hook.Add("EntityTakeDamage", pileated and "PikminPileatedSnagretDamage" or "PikminSnagretDamage", function(ent, dmgInfo)
	if not ent.PikminSnagret or ent.Pileated ~= pileated then return end
	dmgInfo:SetDamageForce(vector_origin)
	if ent.Underground or ent.State == "dead" or ent:Health() <= 0 then
		dmgInfo:SetDamage(0)
		return true
	end
	local inflictor = dmgInfo:GetInflictor()
	local fromPikmin = IsValid(inflictor) and inflictor:GetClass() == "pikmin"
	if fromPikmin and inflictor:GetParent() ~= ent then
		dmgInfo:ScaleDamage(UNLATCHED_DAMAGE_SCALE)
	end
	-- running out of health isn't an engine death: the states notice it at their next decision
	-- point, and resurfacing restores 10, as in the game
	if dmgInfo:GetDamage() >= ent:Health() then
		if fromPikmin then ent.HitCounter = (ent.HitCounter or 0) + 1 end
		ent:SetHealth(0)
		dmgInfo:SetDamage(0)
		return true
	end
end)

function ENT:SpawnFunction(ply, tr, class)
	if not tr.Hit or tr.HitSky then return end

	local enemy = ents.Create(class)
	if not IsValid(enemy) then return end

	enemy:SetPos(tr.HitPos + tr.HitNormal * 2)
	enemy:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
	enemy:Spawn()
	return enemy
end

function ENT:Initialize()
	self:SetModel(self.Model)
	self:SetCollisionBounds(self.CollisionMins, self.CollisionMaxs)
	self:SetMaxHealth(MAX_HEALTH)
	self:SetHealth(MAX_HEALTH)
	self:SetNWBool("PikminBossActive", true)
	self:SetNWBool("PikminBossDefeated", false)
	self:SetNWString("PikminBossMusicState", "")
	self:SetNWInt("PikminBossStuck", 0)

	self.PikminSnagret = true
	self.Home = self:GetPos()
	self.HitCounter = 0
	self.StuckCount = 0
	self.Mouth = {}
	self.FirstAttackBGM = true
	self.ZoneGround = {}
	self.NextPlayerHit = {}
	self.LastThink = CurTime()

	self.loco:SetStepHeight(18)
	self.loco:SetDeathDropHeight(400)

	self:Transit("stay")
end

-- Animator (frame-driven)
function ENT:StartMotion(name, startFrame)
	local def = ANIMS[name]
	self.AnimName = name
	self.AnimDef = def
	self.AnimFrame = startFrame or 0
	self.AnimFinishing = false
	self.AnimEnded = false
	self.AnimCues = CUES[name]
	self.AnimStopped = false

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

function ENT:IsFinishMotion()
	return self.AnimFinishing
end

function ENT:ApplyAnimCycle()
	local def = self.AnimDef
	if not def then return end
	self:SetCycle(math.Clamp(self.AnimFrame / (def.frames - 1), 0, 1))
end

function ENT:PlayCue(cue)
	local path = SOUNDS[cue[2]]
	if not path then return end
	local pitch = math.Clamp(math.Round(cue[3] * 100), 1, 255)
	self:EmitSound(path, SOUND_LEVEL, pitch, math.Clamp(cue[4] / 127, 0, 1))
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
	if def.keys then
		-- A slow tick can cross both the windup and the strike.
		for frame = math.floor(from) + 1, math.floor(to) do
			local kind = def.keys[frame]
			if kind then self:QueueAnimEvent(kind) end
		end
	end
end

function ENT:QueueAnimEvent(kind)
	self.AnimEvents = self.AnimEvents or {}
	self.AnimEvents[#self.AnimEvents + 1] = kind
end

function ENT:AnimStep(dt)
	local def = self.AnimDef
	if not def or self.AnimEnded or self.AnimStopped then return end

	local lastFrame = def.frames - 1
	local from = self.AnimFrame
	local to = from + dt * ANIM_FPS

	if def.loop and not self.AnimFinishing and from <= def.loop[2] and to > def.loop[2] then
		self:FireAnimRange(from, def.loop[2])
		local over = to - def.loop[2]
		from = def.loop[1]
		to = def.loop[1] + over
		self.AnimFrame = to
		if self.AnimSeq then
			self:ResetSequence(self.AnimSeq)
			self:ResetSequenceInfo()
			self:SetPlaybackRate(0)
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

-- Sensing
local function IsLivePlayer(ply)
	return IsValid(ply) and ply:Alive() and not AI_IGNORE_PLAYERS:GetBool() and not ply:GetNWBool("ispikmin")
end

local function IsLivePikmin(pik, enemy)
	return IsValid(pik) and not pik.Dead and not pik.IsHeldForThrow and not pik:GetCrushed()
		and not pik:GetBuried() and pik:GetParent() ~= enemy
end

local function Flat(v)
	return Vector(v.x, v.y, 0)
end

-- signed yaw offset from facing direction to pos
function ENT:AngleTo(pos)
	local d = Flat(pos - self:GetPos())
	if d:LengthSqr() < 1 then return 0 end
	return math.rad(math.NormalizeAngle(d:Angle().y - self:GetAngles().y))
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

local function GroundZ(pos, fallback)
	local tr = util.TraceLine({
		start = pos + Vector(0, 0, 120),
		endpos = pos - Vector(0, 0, 400),
		mask = MASK_SOLID_BRUSHONLY,
	})
	if tr.Hit and not tr.StartSolid then return tr.HitPos.z end
	return fallback
end

-- ground height under each attack zone, taken when the snagret settles into a pose
function ENT:SetAttackPosition()
	local pos, fwd, right = self:GetPos(), Flat(self:GetForward()):GetNormalized(), Flat(self:GetRight()):GetNormalized()
	for i, zone in ipairs(ZONES) do
		local p = pos + fwd * (zone.center[1] * UNIT) + right * (zone.center[2] * UNIT)
		self.ZoneGround[i] = GroundZ(p, pos.z) - pos.z
	end
end

function ENT:InZone(pos, first, last)
	local sep = pos - self:GetPos()
	local fwd, right = Flat(self:GetForward()):GetNormalized(), Flat(self:GetRight()):GetNormalized()
	local f, s = fwd:Dot(sep), right:Dot(sep)
	for i = first, last do
		local zone = ZONES[i]
		local h = self.ZoneGround[i] or 0
		if (f > zone.fwd[1] * UNIT or (pileated and f == zone.fwd[1] * UNIT and f > 0)) and f < zone.fwd[2] * UNIT and s > zone.side[1] * UNIT and s < zone.side[2] * UNIT
			and sep.z > h - ZONE_HEIGHT and sep.z < h + ZONE_HEIGHT then
			return i
		end
	end
	return nil
end

-- Find Pikmin inside strike zone (nil checks any zone and sets AttackZone)
function ENT:GetAttackPiki(zone)
	local first, last = zone or 1, zone or #ZONES
	for i = 1, PikminCount do
		local pik = PikminList[i]
		if IsLivePikmin(pik, self) then
			local z = self:InZone(pik:GetPos(), first, last)
			if z then
				self.AttackZone = z
				return pik
			end
		end
	end
end

function ENT:GetAttackNavi(zone)
	local first, last = zone or 1, zone or #ZONES
	for _, ply in player.Iterator() do
		if IsLivePlayer(ply) then
			local z = self:InZone(ply:GetPos(), first, last)
			if z then
				self.AttackZone = z
				return ply
			end
		end
	end
end

function ENT:HasAttackTarget()
	return self:GetAttackPiki() ~= nil or self:GetAttackNavi() ~= nil
end

-- Nearest visible target by 2D distance in the view cone
function ENT:NearestTarget()
	local pos = self:GetPos()
	local best, bestDist = nil, SIGHT_RADIUS * SIGHT_RADIUS
	local function Consider(ent)
		local d = Flat(ent:GetPos() - pos):LengthSqr()
		if d < bestDist and ((pileated and self.StuckCount > 0) or math.abs(self:AngleTo(ent:GetPos())) <= VIEW_ANGLE) then
			best, bestDist = ent, d
		end
	end
	for _, ply in player.Iterator() do
		if IsLivePlayer(ply) then Consider(ply) end
	end
	for i = 1, PikminCount do
		local pik = PikminList[i]
		if IsLivePikmin(pik, self) then Consider(pik) end
	end
	return best
end

function ENT:TurnTowards(pos, dt)
	local diff = self:AngleTo(pos)
	local frames = dt * 30
	local step = diff * (1 - (1 - TURN_RATE) ^ frames)
	step = math.Clamp(step, -TURN_MAX * frames, TURN_MAX * frames)
	local ang = self:GetAngles()
	ang.y = ang.y + math.deg(step)
	ang.p, ang.r = 0, 0
	self:SetAngles(ang)
	return math.abs(diff) <= TURN_END
end

function ENT:IsStartFlick()
	local hits = math.floor(self.HitCounter + 0.5)
	for _, row in ipairs(SHAKE_OFF_TABLE) do
		if self.StuckCount < row[1] then
			return hits > row[2]
		end
	end
	return false
end

-- Neck geometry: chain of attachment positions from the base to the beak
function ENT:NeckPoints()
	if self.NeckCacheTime == CurTime() then return self.NeckCache end
	local pts = {}
	for i, name in ipairs(NECK_ATTACHMENTS) do
		local id = self.NeckIds and self.NeckIds[i]
		if id == nil then
			self.NeckIds = self.NeckIds or {}
			id = self:LookupAttachment(name)
			self.NeckIds[i] = id
		end
		local att = id and id > 0 and self:GetAttachment(id)
		pts[i] = att or { Pos = self:GetPos(), Ang = self:GetAngles() }
	end
	self.NeckCache = pts
	self.NeckCacheTime = CurTime()
	return pts
end

-- nearest neck segment to a point: segment index, squared distance, fraction along it
function ENT:NearestSegment(p)
	local pts = self:NeckPoints()
	local bestI, bestD, bestT = 1, math.huge, 0
	for i = 1, #pts - 1 do
		local a, b = pts[i].Pos, pts[i + 1].Pos
		local ab = b - a
		local len2 = ab:LengthSqr()
		if len2 > 1 then                          -- bodychn1 and bodyjnt1 share a position
			local t = math.Clamp((p - a):Dot(ab) / len2, 0, 1)
			local d = (a + ab * t):DistToSqr(p)
			if d < bestD then bestI, bestD, bestT = i, d, t end
		end
	end
	return bestI, bestD, bestT
end

function ENT:CatchThrownPikmin()
	local center = self:GetPos()
	for i = 1, PikminCount do
		local pik = PikminList[i]
		if IsValid(pik) and not pik.Dead and not pik.Attacking and not pik:GetCrushed() and not pik:GetBuried()
			and (pik.Thrown or pik.IsGroundPounding) and pik:GetPos():DistToSqr(center) < 600 * 600 then
			local seg, d2 = self:NearestSegment(pik:WorldSpaceCenter())
			local r = (seg == HEAD_SEGMENT and HEAD_RADIUS or NECK_RADIUS) + 10
			if d2 < r * r then
				pik:StartTouch(self)
			end
		end
	end
end

-- move a newly latched Pikmin onto the surface of the nearest neck segment, riding that joint
function ENT:SnapToNeck(pik)
	local seg, _, t = self:NearestSegment(pik:WorldSpaceCenter())
	local pts = self:NeckPoints()
	local id = self.NeckIds[seg]
	if not id or id <= 0 then return end
	local a, b = pts[seg], pts[seg + 1]
	local len = a.Pos:Distance(b.Pos)
	local lp = WorldToLocal(pik:WorldSpaceCenter(), angle_zero, a.Pos, a.Ang)
	-- joints run along their local +X; push the Pikmin out radially from that axis
	local radial = Vector(0, lp.y, lp.z)
	if radial:LengthSqr() < 1 then radial = Vector(0, 0, 1) end
	radial:Normalize()
	local r = seg == HEAD_SEGMENT and HEAD_RADIUS or NECK_RADIUS
	local x = math.Clamp(t * len, 0, len)
	pik:SetParent(self, id)
	pik:SetLocalPos(Vector(x, 0, 0) + radial * r)
	pik:SetLocalAngles((-radial):Angle())
	pik.SnagretSegment = seg
end

function ENT:SnapLatchedPikmin(attackers)
	local prev = self.LatchedSet or {}
	local now = {}
	for _, pik in ipairs(attackers) do
		now[pik] = true
		if not prev[pik] then
			self:SnapToNeck(pik)
		end
	end
	self.LatchedSet = now
end

-- Count Pikmin latched onto the head segment
function ENT:StickHeadCount()
	local n = 0
	for _, pik in ipairs(self:GetAttackers()) do
		if pik.SnagretSegment == HEAD_SEGMENT then n = n + 1 end
	end
	return n
end

-- Actions
local function KnockPikmin(pik, from, power)
	if pik.Attacking then
		pik:ShakeOff()
		return
	end
	if pik.ShakingOff or not IsValid(pik.Phys) then return end
	if pik.Carrying then pik:Drop() end
	pik.ShakeOffPrevTarget = nil
	pik.ShakeOffOlimar = pik.Olimar
	local dir = Flat(pik:GetPos() - from)
	if dir:LengthSqr() < 1 then dir = VectorRand() dir.z = 0 end
	dir:Normalize()
	dir.z = 0.7
	pik.Phys:EnableMotion(true)
	pik.Phys:SetVelocity(vector_origin)
	pik.Phys:ApplyForceCenter(dir * power)
	pik.ShakeGetUpAnim = pik.Color == 5 and "shakegetup" or ((pik.Color == 4 or pik.Color == 8) and "fallgetup" or "getup")
	pik.ShakingOff = true
	pik.ShakeOffLanded = false
	pik.ShakeOffStunDur = math.Rand(1.9, 3.0)
	if IsValid(pik.PikMdl) then
		pik.PikMdl.Cycle = 0
		pik.PikMdl:RefreshAnim(pik.ShakeGetUpAnim)
		pik.PikMdl:SetRate(0)
	end
end

-- Shake off all attached Pikmin
function ENT:FlickStuckPikmin()
	if not cvars.Bool("pik_shakeoff", true) then return end
	for _, pik in ipairs(self:GetAttackers()) do
		pik:ShakeOff()
	end
end

-- Knock nearby Pikmin away
function ENT:FlickNearby(range, power, damage)
	local pos = self:GetPos()
	for i = PikminCount, 1, -1 do
		local pik = PikminList[i]
		if IsLivePikmin(pik, self) and math.abs(pik:GetPos().z - pos.z) < 60 * UNIT
			and Flat(pik:GetPos() - pos):Length() < range then
			KnockPikmin(pik, pos, 4000 + power * 25)
		end
	end
	if AI_IGNORE_PLAYERS:GetBool() then return end
	for _, ply in player.Iterator() do
		if IsLivePlayer(ply) and Flat(ply:GetPos() - pos):Length() < range then
			local dir = Flat(ply:GetPos() - pos):GetNormalized()
			ply:SetVelocity(dir * power * 2.5 + Vector(0, 0, 220))
			if damage > 0 then
				local dmg = DamageInfo()
				dmg:SetDamage(damage)
				dmg:SetDamageType(DMG_CLUB)
				dmg:SetAttacker(self)
				dmg:SetInflictor(self)
				ply:TakeDamageInfo(dmg)
			end
		end
	end
end

-- Beak (mouth slots kamujnt1..3): a struck Pikmin is held flailing in the beak until swallowed
function ENT:FreeMouthSlot()
	for i = 1, #MOUTH_ATTACHMENTS do
		if not IsValid(self.Mouth[i]) then return i end
	end
end

function ENT:IsSwallowPikmin()
	for i = 1, #MOUTH_ATTACHMENTS do
		if IsValid(self.Mouth[i]) then return true end
	end
	return false
end

function ENT:HoldInMouth(pik, slot)
	if pik.Attacking or pik.Carrying then pik:Drop() end
	pik.IsHeldForThrow = true
	pik.ThrowNext = math.huge                     -- captains can't pull it out of the beak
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

-- Swallow held Pikmin; White Pikmin poison the Snagret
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
			KnockPikmin(pik, self:GetPos(), 4000)
		end
	end
end

-- Strike keyframe: grab a Pikmin in the zone, or bite a player
function ENT:Strike()
	local zone = self.AttackZone
	local pik = self:GetAttackPiki(zone)
	if pik then
		local slot = self:FreeMouthSlot()
		if slot then self:HoldInMouth(pik, slot) end
		return
	end
	local ply = self:GetAttackNavi(zone)
	if ply and CurTime() >= (self.NextPlayerHit[ply] or 0) then
		self.NextPlayerHit[ply] = CurTime() + 0.5
		local dmg = DamageInfo()
		dmg:SetDamage(ATTACK_DAMAGE)
		dmg:SetDamageType(DMG_SLASH)
		dmg:SetAttacker(self)
		dmg:SetInflictor(self)
		ply:TakeDamageInfo(dmg)
		ply:SetVelocity(Flat(ply:GetPos() - self:GetPos()):GetNormalized() * 200 + Vector(0, 0, 150))
	end
	self:FinishMotion()
end

function ENT:Attach(name)
	local id = self:LookupAttachment(name)
	local att = id and id > 0 and self:GetAttachment(id)
	return att and att.Pos or self:WorldSpaceCenter()
end

-- Head ground impact smoke and thud sound (pitch scales down with size)
function ENT:DownHead(scale)
	local pos = self:Attach("kuti")
	pos.z = GroundZ(pos, self:GetPos().z)
	if PikminJPA then PikminJPA.Play("snagret", DOWN_SMOKE_FX, pos, scale) end
	local pitch = 1.5 + (math.Clamp(scale, 0.3, 0.7) - 0.3) / 0.4 * (0.6 - 1.5)
	sound.Play(SOUNDS.land, pos, SOUND_LEVEL, math.Round(pitch * 100), 1)
end

function ENT:DiveFx(maxFrame)
	if PikminJPA then PikminJPA.Play("snagret", DIVE_FX, self:GetPos(), 1, nil, maxFrame) end
end

function ENT:SetUnderground(under)
	self.Underground = under
	self.PikIgnore = under
	self:DrawShadow(not under)
	self:SetNotSolid(under)
	self:SetNW2Bool("PikminLifeHidden", under)
end

function ENT:SetTurning(on)
	self:SetNW2Bool("SnagretRotFx", on)
	if on and not self.TurnPatch then
		self.TurnPatch = CreateSound(self, SOUNDS.turn)
		self.TurnPatch:SetSoundLevel(SOUND_LEVEL)
		self.TurnPatch:PlayEx(1, 100)
	elseif not on and self.TurnPatch then
		self.TurnPatch:FadeOut(0.15)
		self.TurnPatch = nil
	end
end

function ENT:Shake(amp, dur)
	util.ScreenShake(self:GetPos(), amp, 12, dur, 1200)
end

-- Boss BGM
function ENT:SetMusicState(state)
	self:SetNWString("PikminBossMusicState", state)
end

function ENT:MusicJump(to)
	self:SetNWString("PikminBossMusicJumpTo", to)
	self:SetNWInt("PikminBossMusicJump", self:GetNWInt("PikminBossMusicJump", 0) + 1)
end

-- Skip attack sting on the very first surfacing
function ENT:StartBossAttackBGM()
	if self.FirstAttackBGM then
		self.FirstAttackBGM = false
	else
		self:MusicJump("attack")
	end
end

-- Pick next state after emerging/waiting/eating/struggling
function ENT:OutsideHome()
	return Flat(self:GetPos() - self.Home):LengthSqr() > TERRITORY_RADIUS ^ 2
end

function ENT:NextAction(allowStruggle)
	if pileated and self:OutsideHome() then
		self:Transit("home")
	elseif self:HasAttackTarget() then
		if allowStruggle and self:StickHeadCount() > 0 then
			self:Transit("struggle")
		else
			self:Transit("attack")
		end
	elseif pileated and self:NearestTarget() then
		self:Transit("walk")
	else
		self:Transit("wait")
	end
end

-- State machine
local STATES = {}

STATES.stay = {
	init = function(self)
		self.StateTimer = 0
		-- Hitboxes go entirely below the map in this pose. Keep the hole
		-- and the whole emergence in the server bounds until the neck settles.
		self:SetSurroundingBounds(Vector(-400, -400, -64), Vector(400, 400, 600))
		self:StartMotion("buried")
		self.AnimStopped = true
		self:SetUnderground(true)
	end,
	exec = function(self, dt)
		local target
		if self.StateTimer > UNDERGROUND_TIME then
			local home = self.Home
			local nearby = false
			for i = 1, PikminCount do
				local pik = PikminList[i]
				if IsLivePikmin(pik, self) then
					local d = pik:GetPos():DistToSqr(home)
					if d < TERRITORY_RADIUS ^ 2 then target = pik break end
					if d < MUSIC_RADIUS ^ 2 then nearby = true end
				end
			end
			if not target then
				for _, ply in player.Iterator() do
					if IsLivePlayer(ply) then
						local d = ply:GetPos():DistToSqr(home)
						if d < TERRITORY_RADIUS ^ 2 then target = ply break end
						if d < MUSIC_RADIUS ^ 2 then nearby = true end
					end
				end
			end
			if not target and not nearby then
				self:SetMusicState("")
			end
		end
		self.StateTimer = self.StateTimer + dt
		if target then
			self:AppearNearTarget(target)
			if self:GetNWString("PikminBossMusicState", "") == "" then self:SetMusicState("intro") end
			self:Transit(math.random() < FAST_APPEAR_CHANCE and "appear1" or "appear2")
		end
	end,
	cleanup = function(self)
		self:SetUnderground(false)
		-- restore a bit of health when resurfacing
		self:SetHealth(math.min(MAX_HEALTH, self:Health() + LIFE_INCREMENT))
		self:SetNW2Float("PikminLifeRatio", self:Health() / MAX_HEALTH)
		self.HitCounter = 0
	end,
}

-- Surface 120 units away facing the target, staying on the home side if near the edge
function ENT:AppearNearTarget(target)
	local tpos = target:GetPos()
	local yaw = math.random() * 360
	local pos = tpos - Angle(0, yaw, 0):Forward() * APPEAR_DISTANCE
	if Flat(pos - self.Home):LengthSqr() > TERRITORY_RADIUS ^ 2 then
		local away = Flat(tpos - self.Home)
		yaw = (away:LengthSqr() > 0 and away:Angle().y or yaw) + math.Rand(-90, 90)
		pos = tpos - Angle(0, yaw, 0):Forward() * APPEAR_DISTANCE
	end
	pos.z = GroundZ(pos, tpos.z)
	self:SetPos(pos)
	self:SetAngles(Angle(0, yaw, 0))
	self.loco:SetVelocity(vector_origin)
end

local function AppearEnd(self)
	self:SetAttackPosition()
	if self:Health() <= 0 then
		self:Transit("dead")
		return
	end
	self:NextAction(true)
end

local function AppearCleanup(self)
	self:SetSurroundingBoundsType(BOUNDS_HITBOXES)
	if not pileated then self:SetNW2Bool("SnagretWaitFx", true) end
end

STATES.appear1 = {
	init = function(self)
		self:StartMotion("appear1")
		self:DiveFx(40)
		self:Shake(4, 0.4)
	end,
	event = function(self, kind)
		if kind == (pileated and 3 or 2) then
			self:StartBossAttackBGM()
			if pileated then self:Shake(2, 0.2) end
		elseif pileated and kind == 4 then
			self:Shake(2, 0.2)
		elseif kind == "end" then
			AppearEnd(self)
		end
	end,
	cleanup = AppearCleanup,
}

STATES.appear2 = {
	init = function(self)
		self:StartMotion("appear2")
		self:DiveFx(65)
		self:Shake(4, 1.2)
	end,
	event = function(self, kind)
		if kind == 3 then
			self:StartBossAttackBGM()
		elseif kind == 4 then
			self:DiveFx(35)
			self:Shake(5, 0.5)
		elseif kind == 5 then
			self:Shake(5, 0.5)
		elseif pileated and kind == 6 then
			self:Shake(2, 0.2)
		elseif kind == "end" then
			AppearEnd(self)
		end
	end,
	cleanup = AppearCleanup,
}

STATES.wait = {
	init = function(self)
		self.StateTimer = 0
		self:StartMotion("wait")
	end,
	exec = function(self, dt)
		local target = self:NearestTarget()
		if target then
			self.StateTimer = 0
			self:SetTurning(not self:TurnTowards(target:GetPos(), dt))
		else
			self.StateTimer = self.StateTimer + dt
			self:SetTurning(false)
		end
		if not self:IsFinishMotion() and (self:Health() <= 0 or self.StateTimer > WAIT_TIME
			or self:IsStartFlick() or self:HasAttackTarget()) then
			self:FinishMotion()
		end
	end,
	event = function(self, kind)
		if kind ~= "end" then return end
		if self:Health() <= 0 then
			self:Transit("dead")
		elseif self.StateTimer > WAIT_TIME or self:IsStartFlick() then
			self:Transit("disappear")
		else
			self:NextAction(true)
		end
	end,
	cleanup = function(self)
		self:SetTurning(false)
	end,
}

STATES.attack = {
	init = function(self)
		self:StartMotion(ZONES[self.AttackZone or 2].anim)
	end,
	exec = function(self)
		if not self:IsFinishMotion() then self:SetAttackPosition() end
		if self:Health() <= 0 then self:FinishMotion() end
	end,
	event = function(self, kind)
		if kind == 3 then
			self:Strike()
		elseif kind == 4 then
			-- another strike at the same zone while the beak has room and something is in reach
			if not self:IsFinishMotion() and self:FreeMouthSlot() and self:HasAttackTarget() then
				local def = ANIMS[ZONES[self.AttackZone].anim]
				local first = math.huge
				for frame in pairs(def.keys) do first = math.min(first, frame) end
				self:StartMotion(ZONES[self.AttackZone].anim, first)
			end
		elseif kind == "end" then
			if self:Health() <= 0 then
				self:Transit("dead")
			elseif self:IsSwallowPikmin() then
				self:Transit("eat")
			elseif self:IsStartFlick() then
				self:Transit("disappear")
			elseif pileated then
				self:NextAction(true)
			elseif self:HasAttackTarget() then
				self:Transit("attack")
			else
				self:Transit("wait")
			end
		end
	end,
}

STATES.eat = {
	init = function(self)
		self:StartMotion("eat")
	end,
	event = function(self, kind)
		if kind == 2 then
			self:SwallowPikmin()
		elseif kind == "end" then
			if self:Health() <= 0 then
				self:Transit("dead")
			elseif self:IsStartFlick() then
				self:Transit("disappear")
			else
				self:NextAction(true)
			end
		end
	end,
}

STATES.struggle = {
	init = function(self)
		self.StateTimer = 0
		self:StartMotion("struggle")
	end,
	exec = function(self, dt)
		if self.StateTimer > STRUGGLE_TIME then self:FinishMotion() end
		self.StateTimer = self.StateTimer + dt
	end,
	event = function(self, kind)
		if kind ~= "end" then return end
		if self:Health() <= 0 then
			self:Transit("dead")
		elseif self:IsStartFlick() then
			self:Transit("disappear")
		else
			self:NextAction(false)
		end
	end,
}

STATES.disappear = {
	init = function(self)
		self:StartMotion("dive")
		if not pileated then
			self:DiveFx(30)
			self:Shake(4, 0.4)
		end
	end,
	exec = function(self)
		-- A lethal hit before the invulnerability key must not be undone
		-- by the next emergence's life increment.
		if self:Health() <= 0 then self:Transit("dead") end
	end,
	event = function(self, kind)
		if kind == 2 then
			self:FlickNearby(SHAKE_RANGE, SHAKE_KNOCKBACK, SHAKE_DAMAGE)
			self:FlickStuckPikmin()
			self:SetNW2Bool("SnagretWaitFx", false)
			self:MusicJump("flick")
		elseif pileated and kind == 4 then
			self:DiveFx(30)
			self:Shake(4, 0.4)
		elseif kind == (pileated and 5 or 3) then
			-- The tail of the dive still draws. Stop collisions and latches now,
			-- before the final frames take the neck below ground.
			self:FlickStuckPikmin()
			-- Even with pik_shakeoff disabled, never take riders underground.
			for _, pik in ipairs(self:GetAttackers()) do pik:Drop() end
			self:SetUnderground(true)
			self.HitCounter = 0
		elseif kind == "end" then
			self:Transit("stay")
		end
	end,
}

STATES.dead = {
	init = function(self)
		self.Dying = true
		self.PikIgnore = true
		self:SetNW2Bool("PikminLifeHidden", true)
		self:SetNWBool("PikminBossDefeated", true)
		self:SetNWBool("PikminBossActive", false)
		self:SetNWInt("PikminBossStuck", 0)
		self:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
		for _, pik in ipairs(self:GetAttackers()) do
			pik:Drop()
		end
		self:ReleaseMouth()
		self:StartMotion("dead")
		self:SetNW2Float("SnagretDeadFx", CurTime())
		self:Shake(3, 0.6)
	end,
	event = function(self, kind)
		if pileated and kind == 2 then
			if PikminJPA then PikminJPA.Play("pileated_snagret", { 0x1F6 }, self:Attach("kuti"), 1) end
		elseif pileated and (kind == 3 or kind == 4) then
			self:StepFx(kind == 3 and 0.9 or 0.75)
			self:Shake(3, 0.3)
		elseif kind == 2 then
			self:DownHead(0.65)
		elseif kind == 3 then
			if PikminJPA then PikminJPA.Play("snagret", DEAD_HANE_FX, self:Attach("kuti"), 1) end
			self:SetNW2Bool("SnagretWaitFx", false)
			self:Shake(3, 0.6)
		elseif kind == 4 then
			self:DownHead(0.5)
		elseif kind == 5 then
			self:Shake(4, 1.2)
		elseif kind == "end" then
			self:FinishDeath()
		end
	end,
}

if pileated then
	function ENT:StepFx(scale)
		if not PikminJPA then return end
		local water = bit.band(util.PointContents(self:GetPos() + Vector(0, 0, 4)), CONTENTS_WATER) ~= 0
		PikminJPA.Play("pileated_snagret", water and { 0x54, 0x55, 0x56 } or { 0x53 }, self:GetPos(), scale)
	end

	local function FinishStep(self)
		if self:Health() <= 0 then
			self:Transit("dead")
		elseif self.Blocked or self:IsStartFlick() or (self.State == "wait" and self.StateTimer > WAIT_TIME) then
			self:Transit("disappear")
		elseif self.State == "home" then
			self:Transit("wait")
		else
			self:NextAction(true)
		end
	end

	STATES.wait = {
		init = function(self)
			self.StateTimer = 0
			self:SetAttackPosition()
			self:StartMotion("wait")
		end,
		exec = function(self, dt)
			if self:IsFinishMotion() then return end
			if self:Health() <= 0 or self:IsStartFlick() or self:OutsideHome()
				or self:HasAttackTarget() or self:NearestTarget() then
				self:FinishMotion()
			else
				self.StateTimer = self.StateTimer + dt
				if self.StateTimer > WAIT_TIME then self:FinishMotion() end
			end
		end,
		event = function(self, kind)
			if kind == "end" then FinishStep(self) end
		end,
	}

	-- run1 carries the vertical arc; shift the origin horizontally between takeoff and landing
	local function BeginHop(self, goal)
		local origin = self:GetPos()
		local delta = Flat(goal - origin)
		local yaw = self:GetAngles().y
		local turn = math.NormalizeAngle(delta:Angle().y - yaw)
		local stride = 0
		if math.abs(turn) <= 30 then
			stride = math.min(delta:Length(), 1000 * UNIT) * (22 / ANIM_FPS) ^ 2
		end
		self.Hop = { origin = origin, yaw = yaw, turn = math.Clamp(turn, -90, 90),
			move = delta:GetNormalized() * stride }
	end

	local function MoveHop(self, t)
		local hop = self.Hop
		if not hop then return end
		self:SetAngles(Angle(0, hop.yaw + hop.turn * t, 0))
		if hop.move:LengthSqr() == 0 then return end
		local pos = self:GetPos()
		local dest = hop.origin + hop.move * t
		dest.z = pos.z
		local floor = GroundZ(dest)
		if floor and math.abs(floor - pos.z) <= 18 then
			dest.z = floor
			local tr = util.TraceHull({ start = pos, endpos = dest, mask = MASK_SOLID_BRUSHONLY,
				mins = Vector(-30, -30, 18), maxs = Vector(30, 30, 140) })
			if not tr.Hit and not tr.StartSolid then
				self:SetPos(dest)
				return
			end
		end
		self.Hop = nil
		self.Blocked = true
		self:FinishMotion()
	end

	STATES.walk = {
		init = function(self)
			self:StartMotion("jump")
		end,
		exec = function(self)
			if self.Hop and self.AnimFrame >= 10 then
				MoveHop(self, math.Clamp((self.AnimFrame - 10) / 22, 0, 1))
			end
			if self:IsFinishMotion() then return end
			self:SetAttackPosition()
			local home = self.State == "home"
			if self:Health() <= 0 or self:IsStartFlick()
				or (home and Flat(self:GetPos() - self.Home):LengthSqr() < (100 * UNIT) ^ 2)
				or (not home and (self:OutsideHome() or self:HasAttackTarget())) then
				self:FinishMotion()
			end
		end,
		event = function(self, kind)
			if kind == 2 then
				local target = self.State ~= "home" and self:NearestTarget()
				if self.State == "home" then
					BeginHop(self, self.Home)
				elseif target then
					BeginHop(self, target:GetPos())
				else
					self:FinishMotion()
				end
				self:StepFx(0.75)
			elseif kind == 3 then
				MoveHop(self, 1)
				self.Hop = nil
				self:StepFx(0.75)
				self:Shake(2, 0.2)
			elseif kind == "end" then
				FinishStep(self)
			end
		end,
		cleanup = function(self)
			self.Hop, self.Blocked = nil, nil
		end,
	}
	STATES.home = STATES.walk
end

function ENT:Transit(name)
	if self.State == "dead" then return end
	local old = STATES[self.State]
	if old and old.cleanup then
		old.cleanup(self)
	end
	self.State = name
	self.AnimEvents = nil
	local new = STATES[name]
	if new and new.init then
		new.init(self)
	end
end

-- Think
function ENT:Think()
	local now = CurTime()
	local dt = math.Clamp(now - (self.LastThink or now), 0, 0.1)
	self.LastThink = now

	-- rooted in place: no sliding from hits
	self.loco:SetVelocity(vector_origin)

	if self.State ~= "dead" and not self.Underground then
		self:CatchThrownPikmin()
		local attackers = self:GetAttackers()
		self:SnapLatchedPikmin(attackers)
		local stuck = #attackers
		self.StuckCount = stuck
		if self:GetNWInt("PikminBossStuck", 0) ~= stuck then
			self:SetNWInt("PikminBossStuck", stuck)
		end
	elseif self:GetNWInt("PikminBossStuck", 0) ~= 0 then
		self:SetNWInt("PikminBossStuck", 0)
	end

	if AI_DISABLED:GetBool() and self.State ~= "dead" then
		self:SetTurning(false)
	else
		self:AnimStep(dt)
		local state = STATES[self.State]
		if state and state.exec then
			state.exec(self, dt)
		end

		local events = self.AnimEvents
		if events then
			self.AnimEvents = nil
			local stateName = self.State
			for _, kind in ipairs(events) do
				if self.State ~= stateName then break end
				local st = STATES[self.State]
				if st and st.event then
					st.event(self, kind)
				end
			end
		end
	end

	self:NextThink(now)
	return true
end

function ENT:RunBehaviour()
	-- logic runs in Think to stay synced with animation frames
	while true do
		coroutine.wait(1)
	end
end

-- Damage / contact / death
function ENT:OnInjured(dmgInfo)
	if self.State == "dead" or self.Underground then return end
	local inflictor = dmgInfo:GetInflictor()
	if IsValid(inflictor) and inflictor:GetClass() == "pikmin" then
		self.HitCounter = self.HitCounter + 1
	end
end

function ENT:OnContact(other)
	if self.State == "dead" or self.Underground or not IsValid(other) then return end
	if other:GetClass() == "pikmin" and not other.Dead and not other.IsHeldForThrow then
		other:StartTouch(self)
	end
end

-- the damage hook keeps health from reaching zero through the engine; this only catches strays
function ENT:OnKilled()
	self:SetHealth(0)
end

-- spawn the carry carcass in the final pose
function ENT:FinishDeath()
	if self.DeathFinished then return end
	self.DeathFinished = true

	local carcass = ents.Create("prop_physics")
	if IsValid(carcass) then
		carcass:SetModel(self.CarcassModel)
		-- Only the burrowing head was recentered when baking the carry mesh.
		carcass:SetPos(pileated and self:GetPos() or self:GetPos() + self:GetForward() * 245)
		carcass:SetAngles(self:GetAngles())
		self:SetNotSolid(true)
		carcass:Spawn()

		if IsValid(carcass) then
			carcass.CarryOnion = true
			PikminPrepareCarcass(carcass, CARCASS_MIN_CARRIERS, CARCASS_MAX_CARRIERS, CARCASS_SPROUTS)
			TransferUndoAndCleanup(self, carcass)
		end
	end

	self:Remove()
end

function ENT:OnRemove()
	self:SetTurning(false)
	self:SetNWBool("PikminBossActive", false)
	self:ReleaseMouth()

	for _, pikmin in ipairs(self:GetAttackers()) do
		local pos = pikmin:GetPos()
		pikmin:SetLatchedNonSolid(false)
		pikmin:SetParent(nil)
		pikmin:SetPos(pos + Vector(0, 0, 8))
		pikmin.AttackTarget = nil
		pikmin.Attacking = false
	end
end
