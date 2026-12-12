AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_emperor_bulblax"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.PikminBoss = true
ENT.Model = "models/pikmin/enemies/emperor_bulblax.mdl"
ENT.CarcassModel = "models/pikmin/enemies/emperor_bulblax_dead.mdl"
ENT.LifeGaugeHeight = 250

if SERVER then
	AddCSLuaFile("pikmin_emperor_scales.lua")
end

if CLIENT then
	-- bone scale tracks from the animations (tongue tucked in at 0.28 until attack, body sags on death)
	local BONE_SCALES = include("pikmin_emperor_scales.lua") or {}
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

	function ENT:Draw()
		self:DrawModel()
	end
	return
end

-- Emperor Bulblax (30 Hz animation timings, UNIT scales game units to model units)

local UNIT = 2
local BIG_SCALE = 1
local MAX_HEALTH = 1300 * 0.6
local MOVE_SPEED = 45 * UNIT
local TURN_RATE = 0.02
local TURN_MAX = math.rad(30)
local TERRITORY_RADIUS = 300 * UNIT
local HOME_RADIUS = 30 * UNIT
local SEARCH_DISTANCE = 500 * UNIT
local SEARCH_ANGLE = math.rad(120)
local SIGHT_RADIUS = 500 * UNIT                  -- lose target beyond this
local ATTACK_RANGE = 130 * UNIT
local ATTACK_ANGLE = math.rad(30)
local INVISIBLE_RANGE = 80 * UNIT                -- blind spot directly under the body
local REQUIRED_TURN = math.rad(60)
local TURN_END = math.rad(40)
local SPAWN_DISTANCE = 60 * UNIT * BIG_SCALE     -- proximity to emerge from underground
local TRAMPLE_RANGE = 45 * UNIT * BIG_SCALE
local APPEAR_SHAKE_RANGE = 100 * UNIT
local ROAR_RANGE = 300 * UNIT
local SHAKE_RANGE = 60 * UNIT * BIG_SCALE
local FLICK_SHOUT_RATE = 0.5
local INCUBATION_TIME = 500 / 30                 -- seconds without a target before diving back down
local STUN_TIME = 180 / 30                       -- bomb rock stun duration
local MOUTH_RADIUS = 25 * UNIT * BIG_SCALE
local TONGUE_DAMAGE = 30
local WHITE_POISON_DAMAGE = 200 * 0.6            -- damage per White Pikmin eaten
local BLAST_DAMAGE_SCALE = 0.25
local BOMB_DAMAGE = 200 * 0.6                    -- damage per swallowed bomb rock
local EAT_BOMB_FX = { 0x21A, 0x21B, 0x21C, 0x21D }
local CARCASS_OFFSET = Vector(-26 * BIG_SCALE * UNIT / 2, 0, 0)
local CARCASS_MIN_CARRIERS = 20
local CARCASS_MAX_CARRIERS = 30

-- shake-off thresholds: { stuck Pikmin limit, hits needed }
local SHAKE_OFF_TABLE = { { 5, 6 }, { 10, 12 }, { 20, 17 }, { math.huge, 22 } }

-- movement hull only covers the legs so Pikmin can run under the belly;
-- body hits/latching use an ellipsoid fitted to the mesh
ENT.CollisionMins = Vector(-64, -64, 0)
ENT.CollisionMaxs = Vector(64, 64, 210)
local BODY_CENTER = Vector(10, 0, 120)
local BODY_RADII = Vector(125, 95, 90)
local BODY_LATCH_Z = { -70, 60 }
local BACK_DAMAGE_SCALE = 0.25                   -- hits from behind deal quarter damage (face takes full)

local AI_DISABLED = GetConVar("ai_disabled")
local AI_IGNORE_PLAYERS = GetConVar("ai_ignoreplayers")

-- Animations (30 fps): keys = { [frame] = key event number }
local ANIM_FPS = 30
local ANIMS = {
	attack   = { seq = "attack",   frames = 95,  keys = { [25] = 2, [40] = 3, [70] = 4, [86] = 5, [92] = 6 } },
	cry      = { seq = "cry",      frames = 138, keys = { [33] = 2, [38] = 3, [65] = 4, [100] = 5, [103] = 6 } },
	damage   = { seq = "damage",   frames = 135, loop = { 65, 94 }, keys = { [12] = 2, [14] = 3, [15] = 4, [46] = 5, [60] = 6 } },
	dead     = { seq = "dead",     frames = 200, keys = { [185] = 2 } },
	dive     = { seq = "dive",     frames = 142, keys = { [58] = 2, [60] = 3, [90] = 4 } },
	flick    = { seq = "flick",    frames = 70,  keys = { [30] = 2, [35] = 3 } },
	walk     = { seq = "walk",     frames = 80,  loop = { 15, 54 } },
	swallow  = { seq = "swallow",  frames = 45 },
	eat      = { seq = "eat",      frames = 35 },
	appear   = { seq = "appear",   frames = 75,  keys = { [3] = 2, [55] = 3, [58] = 4 } },
	hidewait = { seq = "hidewait", frames = 40,  loop = { 0, 39 } },
	turn     = { seq = "turn",     frames = 50,  loop = { 10, 33 } },
	caution  = { seq = "caution",  frames = 60 },
}

-- Sound cues: { frame, sound, pitch, volume (0-127), loopEndFrame }
local SND = "pikmin/enemies/emperor_bulblax/"
local SOUNDS = {
	walk = SND .. "walk.wav",
	ready = SND .. "ready.wav",
	bero = SND .. "bero.wav",
	cry = SND .. "cry.wav",
	burp = SND .. "burp.wav",
	drink = SND .. "drink.wav",
	eat = SND .. "eat.wav",
	cheek = SND .. "cheek.wav",
	name = SND .. "name.wav",
	hip = SND .. "hip.wav",
	dead1 = SND .. "dead1.wav",
	dead2 = SND .. "dead2.wav",
	appear = SND .. "appear.wav",
	drool = SND .. "drool.wav",
	bomb = SND .. "bomb.wav",
	steam = SND .. "steam.wav",
	flick1 = SND .. "flick1.wav",
	flick2 = SND .. "flick2.wav",
	voice = SND .. "voice.wav",
	voice_dead = SND .. "voice_dead.wav",
	jump = SND .. "jump.wav",
}
for _, path in pairs(SOUNDS) do util.PrecacheSound(path) end

local CUES = {
	attack = {
		{ 4.3, "ready", 1.0, 127 }, { 37.9, "bero", 1.0, 127 }, { 40, "drool", 1.0, 127, 86 },
		{ 43, "walk", 1.0, 50 }, { 58.1, "name", 1.0, 127 }, { 93.9, "walk", 1.0, 37 },
	},
	cry = { { 11, "voice_dead", 0.442, 127 }, { 34, "cry", 1.0, 127 } },
	damage = {
		{ 11, "bomb", 1.0, 127 }, { 13, "ready", 1.608, 127 }, { 14, "steam", 0.782, 127, 99 },
		{ 48, "hip", 1.0, 127 }, { 112, "flick1", 0.502, 127 }, { 120, "flick2", 0.517, 127 },
	},
	dead = {
		{ 1, "drool", 1.0, 127, 186 }, { 1.5, "dead1", 1.0, 127 }, { 15, "walk", 1.0, 31 },
		{ 26, "walk", 1.0, 30 }, { 33, "ready", 0.882, 127 }, { 44, "walk", 1.0, 30 },
		{ 87, "cry", 0.812, 127 }, { 153, "walk", 1.107, 43 }, { 166, "walk", 1.062, 41 },
		{ 187, "dead2", 0.649, 127 },
	},
	dive = { { 3, "voice_dead", 0.487, 127 }, { 18, "burp", 0.797, 127 } },
	flick = { { 16, "jump", 0.9, 127 }, { 34, "hip", 1.0, 127 } },
	walk = { { 18, "walk", 1.0, 127 }, { 38, "walk", 1.0, 127 }, { 58, "walk", 1.0, 127 } },
	swallow = { { 13, "name", 1.0, 127 }, { 30, "drink", 1.0, 127 } },
	eat = { { 3, "eat", 1.0, 127 }, { 23, "cheek", 1.0, 127 } },
	appear = { { 4, "ready", 1.566, 127 }, { 58.2, "walk", 1.0, 100 }, { 58.5, "walk", 1.0, 100 } },
	turn = { { 13, "walk", 1.0, 101 }, { 25, "walk", 1.0, 100 }, { 38, "walk", 1.0, 127 } },
	caution = { { 13, "voice", 0.473, 127 }, { 31, "voice", 0.487, 127 }, { 34, "name", 1.0, 127 } },
}
local SOUND_LEVEL = 95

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

-- invulnerable while buried; explosions deal 25% damage and trigger the stunned state
hook.Add("EntityTakeDamage", "PikminEmperorBulblaxDamage", function(ent, dmgInfo)
	if not ent.PikminKing then return end
	dmgInfo:SetDamageForce(vector_origin)
	if ent.State == "hidewait" or ent.State == "dead" then
		dmgInfo:SetDamage(0)
		return true
	end
	if dmgInfo:IsDamageType(DMG_BLAST) then
		local inflictor = dmgInfo:GetInflictor()
		-- bomb rocks stun it when swallowed; other explosions stun directly
		if dmgInfo:GetDamage() >= 50 and not (IsValid(inflictor) and inflictor.PikminBombRock) then
			ent.BlastStunRequested = true
		end
		dmgInfo:ScaleDamage(BLAST_DAMAGE_SCALE)
		return
	end
	-- face is the weak spot; damage falls off toward the back (25% at the rear)
	local inflictor = dmgInfo:GetInflictor()
	local hitPos = (IsValid(inflictor) and inflictor:GetClass() == "pikmin") and inflictor:GetPos() or dmgInfo:GetDamagePosition()
	if hitPos and not hitPos:IsZero() then
		local dir = ent:WorldToLocal(hitPos) - BODY_CENTER
		dir.z = 0
		if dir:LengthSqr() > 1 then
			dir:Normalize()
			if dir.x < 0 then
				dmgInfo:ScaleDamage(1 + (BACK_DAMAGE_SCALE - 1) * -dir.x)
			end
		end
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
	self:SetModel(self.Model)
	self:SetCollisionBounds(self.CollisionMins, self.CollisionMaxs)
	self:SetCustomCollisionCheck(true)
	self:SetMaxHealth(MAX_HEALTH)
	self:SetHealth(MAX_HEALTH)
	self:SetNWBool("PikminBossActive", true)
	self:SetNWBool("PikminBossDefeated", false)
	self:SetNWString("PikminBossMusicState", "")
	self:SetNWInt("PikminBossStuck", 0)

	self.PikminKing = true
	self.Home = self:GetPos()
	self.Goal = self:GetPos()
	self.HitCounter = 0
	self.StuckCount = 0
	self.SearchDelay = 0
	self.NoTargetTime = 0
	self.WalkCheckTime = 0
	self.WalkCheckPos = self:GetPos()
	self.NextPlayerHit = {}
	self.LastThink = CurTime()

	self.loco:SetStepHeight(24)
	self.loco:SetDeathDropHeight(400)
	self.loco:SetAcceleration(400)
	self.loco:SetDeceleration(800)

	self:Transit("hidewait")
end

-- Animator (frame-driven)
function ENT:StartMotion(name, startFrame)
	local def = ANIMS[name]
	self:StopLoopCue(0.2)

	self.AnimName = name
	self.AnimDef = def
	self.AnimFrame = startFrame or 0
	self.AnimFinishing = false
	self.AnimEnded = false
	self.AnimCues = CUES[name]
	self.AnimRate = 1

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
	local path = SOUNDS[cue[2]]
	if not path then return end
	local pitch = math.Clamp(math.Round(cue[3] * 100), 1, 255)
	local volume = math.Clamp(cue[4] / 127, 0, 1)

	if cue[5] then
		if self.LoopCue == cue and self.LoopPatch and self.LoopPatch:IsPlaying() then return end
		self:StopLoopCue(0.1)
		local patch = CreateSound(self, path)
		patch:SetSoundLevel(SOUND_LEVEL)
		patch:PlayEx(volume, pitch)
		self.LoopPatch = patch
		self.LoopCue = cue
	else
		self:EmitSound(path, SOUND_LEVEL, pitch, volume)
	end
end

function ENT:StopLoopCue(fade)
	if self.LoopPatch then
		if fade and fade > 0 then
			self.LoopPatch:FadeOut(fade)
		else
			self.LoopPatch:Stop()
		end
	end
	self.LoopPatch = nil
	self.LoopCue = nil
end

function ENT:FireAnimRange(from, to)
	local cues = self.AnimCues
	if cues then
		for _, cue in ipairs(cues) do
			if cue[1] > from and cue[1] <= to then
				self:PlayCue(cue)
			end
			if cue[5] and self.LoopCue == cue and cue[5] > from and cue[5] <= to then
				self:StopLoopCue(0.25)
			end
		end
	end

	local def = self.AnimDef
	if def.keys then
		for frame, kind in pairs(def.keys) do
			if frame > from and frame <= to then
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

function ENT:DistTo2D(pos)
	return Flat(pos - self:GetPos()):Length()
end

function ENT:IsOutOfTerritory(scale)
	return Flat(self:GetPos() - self.Home):LengthSqr() > (TERRITORY_RADIUS * scale) ^ 2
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

-- nearest captain in view, or nearest Pikmin not hiding under the belly
function ENT:SearchTarget()
	self.Target = nil
	if self.SearchDelay > 0 then return end
	if self.GoingHome and self:IsOutOfTerritory(0.8) then return end

	local best, bestDist = nil, SEARCH_DISTANCE
	for _, ply in player.Iterator() do
		if IsLivePlayer(ply) then
			local d = self:DistTo2D(ply:GetPos())
			if d < bestDist and math.abs(self:AngleTo(ply:GetPos())) <= SEARCH_ANGLE then
				best, bestDist = ply, d
			end
		end
	end
	if not best then
		local z = self:GetPos().z
		for i = 1, PikminCount do
			local pik = PikminList[i]
			if IsLivePikmin(pik, self) then
				local p = pik:GetPos()
				if math.abs(p.z - z) <= 50 * UNIT then
					local d = self:DistTo2D(p)
					if d < bestDist and d > INVISIBLE_RANGE and math.abs(self:AngleTo(p)) <= SEARCH_ANGLE then
						best, bestDist = pik, d
					end
				end
			end
		end
	end

	self.Target = best
	if best then
		self.Goal = best:GetPos()
	end
end

function ENT:TargetValid()
	local t = self.Target
	if not IsValid(t) then return false end
	if t:IsPlayer() then return IsLivePlayer(t) end
	return IsLivePikmin(t, self)
end

function ENT:SetNextGoal()
	if self:IsOutOfTerritory(1) then
		self.Goal = self.Home
		return
	end
	if self:TargetValid() then
		self.Goal = self.Target:GetPos()
		return
	end
	local rad = TERRITORY_RADIUS * (0.3 + math.random())
	local ang = math.random() * math.pi * 2
	self.Goal = self.Home + Vector(math.sin(ang) * rad, math.cos(ang) * rad, 0)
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
	return diff - step
end

function ENT:WalkFunc(dt)
	self:SearchTarget()
	local goal = self.Target and self.Target:GetPos() or self.Goal
	self:TurnTowards(goal, dt)
	self.loco:SetDesiredSpeed(MOVE_SPEED)
	self.loco:Approach(self:GetPos() + self:GetForward() * 128, 1)

	-- stuck for 4s: drop target and head home
	self.WalkCheckTime = self.WalkCheckTime + dt
	if self.WalkCheckTime > 4 then
		if Flat(self:GetPos() - self.WalkCheckPos):LengthSqr() < (30 * UNIT) ^ 2 then
			self.SearchDelay = 4
			self.Target = nil
			self.Goal = self.Home
		end
		self.WalkCheckPos = self:GetPos()
		self.WalkCheckTime = 0
	end
end

function ENT:StopMoving()
	self.loco:SetDesiredSpeed(0)
	self.loco:SetVelocity(vector_origin)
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

-- players standing under the belly also build up the shake-off counter
function ENT:CheckFlick(dt)
	for _, ply in player.Iterator() do
		if IsLivePlayer(ply) and self:DistTo2D(ply:GetPos()) < INVISIBLE_RANGE then
			self.HitCounter = self.HitCounter + 0.1 * dt * 30
		end
	end
	if not self:IsStartFlick() then return false end
	if self:Health() < 0.5 * MAX_HEALTH and math.random() < FLICK_SHOUT_RATE then
		self:Transit("cry")
	else
		self:Transit("flick")
	end
	return true
end

function ENT:CheckAttack()
	if not self:TargetValid() then return false end
	local pos = self.Target:GetPos()
	local d = self:DistTo2D(pos)
	if d > SIGHT_RADIUS then
		self.Target = nil
		return false
	end
	if d <= ATTACK_RANGE and math.abs(self:AngleTo(pos)) <= ATTACK_ANGLE then
		self.Target = nil
		if d > INVISIBLE_RANGE then
			self:Transit("attack")
			return true
		end
	end
	return false
end

-- go for unlit bomb rocks sitting in front of it
function ENT:CheckAttackBombs()
	for _, bomb in ipairs(ents.FindByClass("pikmin_bombrock")) do
		if bomb:CanEat() then
			local pos = bomb:GetPos()
			local d = self:DistTo2D(pos)
			if d <= ATTACK_RANGE and d > INVISIBLE_RANGE and math.abs(self:AngleTo(pos)) <= ATTACK_ANGLE
				and math.abs(pos.z - self:GetPos().z) < 60 * UNIT then
				self.Target = nil
				self:Transit("attack")
				return true
			end
		end
	end
	return false
end

function ENT:CheckTurn()
	local goal = self:TargetValid() and self.Target:GetPos() or self.Goal
	if math.abs(self:AngleTo(goal)) > REQUIRED_TURN then
		self:Transit("turn")
		return true
	end
	return false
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

function ENT:FlickStuckPikmin()
	if not cvars.Bool("pik_shakeoff", true) then return end
	for _, pik in ipairs(self:GetAttackers()) do
		pik:ShakeOff()
	end
	self.HitCounter = 0
end

function ENT:FlickNearby(range, power, damage)
	local pos = self:GetPos()
	for i = PikminCount, 1, -1 do
		local pik = PikminList[i]
		if IsLivePikmin(pik, self) and math.abs(pik:GetPos().z - pos.z) < 60 * UNIT
			and self:DistTo2D(pik:GetPos()) < range then
			KnockPikmin(pik, pos, 4000 + power * 25)
		end
	end
	if AI_IGNORE_PLAYERS:GetBool() then return end
	for _, ply in player.Iterator() do
		if IsLivePlayer(ply) and self:DistTo2D(ply:GetPos()) < range then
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

-- crush anything under the feet during the flick stomp
function ENT:Trample()
	local foot = self:GetPos() - self:GetForward() * 10 * UNIT
	local z = self:GetPos().z
	for i = PikminCount, 1, -1 do
		local pik = PikminList[i]
		if IsValid(pik) and not pik.Dead and not pik.IsHeldForThrow and not pik:GetCrushed() and not pik:GetBuried() then
			local p = pik:GetPos()
			if p.z < z + 30 * UNIT and p.z > z - 5 * UNIT and Flat(p - foot):Length() < TRAMPLE_RANGE then
				if pik.Color ~= 7 and pik.Color ~= 8 then
					pik:Squish(self)
				end
			end
		end
	end
	if AI_IGNORE_PLAYERS:GetBool() then return end
	for _, ply in player.Iterator() do
		if IsLivePlayer(ply) and Flat(ply:GetPos() - foot):Length() < TRAMPLE_RANGE
			and ply:GetPos().z < z + 25 * UNIT then
			local dmg = DamageInfo()
			dmg:SetDamage(40)
			dmg:SetDamageType(DMG_CRUSH)
			dmg:SetAttacker(self)
			dmg:SetInflictor(self)
			ply:TakeDamageInfo(dmg)
		end
	end
end

-- roar scatters nearby Pikmin
function ENT:Roar()
	local pos = self:GetPos()
	for i = PikminCount, 1, -1 do
		local pik = PikminList[i]
		if IsLivePikmin(pik, self) and not pik.Attacking and math.abs(pik:GetPos().z - pos.z) < 30 * UNIT
			and self:DistTo2D(pik:GetPos()) < ROAR_RANGE and IsValid(pik.Olimar) and pik.Olimar:IsPlayer() then
			pik:Disband()
		end
	end
end

-- catch Pikmin/bombs swept by the tongue and damage players
function ENT:TongueSweep()
	local points = {}
	for i = 1, 9 do
		local att = self:GetAttachment(self:LookupAttachment("kamu" .. i))
		if att then points[#points + 1] = att.Pos end
	end
	local tongue = self:GetAttachment(self:LookupAttachment("tongue"))
	if tongue then points[#points + 1] = tongue.Pos end
	if #points == 0 then return end
	local r2 = MOUTH_RADIUS * MOUTH_RADIUS

	local function Near(p)
		for _, q in ipairs(points) do
			if p:DistToSqr(q) < r2 then return true end
		end
		return false
	end

	for _, bomb in ipairs(ents.FindByClass("pikmin_bombrock")) do
		if bomb:CanEat() and Near(bomb:WorldSpaceCenter()) and bomb:StickToMouth(self) then
			self.EatenBombs[bomb] = true
			self.EatenBombCount = self.EatenBombCount + 1
		end
	end

	for i = PikminCount, 1, -1 do
		local pik = PikminList[i]
		if IsLivePikmin(pik, self) and not self.Eaten[pik] and Near(pik:WorldSpaceCenter()) then
			if pik.Attacking then pik:ShakeOff() end
			self.Eaten[pik] = true
			self.EatenCount = self.EatenCount + 1
			-- held in the mouth until swallow finishes
			if IsValid(pik.Phys) then
				pik.Phys:SetVelocity(vector_origin)
				pik.Phys:EnableMotion(false)
			end
			pik:SetNoDraw(true)
			if IsValid(pik.PikMdl) then pik.PikMdl:SetNoDraw(true) end
			pik.EatenBy = self
		end
	end

	if AI_IGNORE_PLAYERS:GetBool() then return end
	local now = CurTime()
	for _, ply in player.Iterator() do
		if IsLivePlayer(ply) and now >= (self.NextPlayerHit[ply] or 0) and Near(ply:WorldSpaceCenter()) then
			self.NextPlayerHit[ply] = now + 3
			local dmg = DamageInfo()
			dmg:SetDamage(TONGUE_DAMAGE)
			dmg:SetDamageType(DMG_SLASH)
			dmg:SetAttacker(self)
			dmg:SetInflictor(self)
			ply:TakeDamageInfo(dmg)
			ply:SetVelocity(self:GetForward() * 350 + Vector(0, 0, 200))
		end
	end
end

-- kill everything caught in the mouth
function ENT:KillEaten()
	local eaten = self.Eaten
	self.Eaten = {}
	self.EatenCount = 0
	if not eaten then return 0 end
	local count, whites = 0, 0
	for pik in pairs(eaten) do
		if IsValid(pik) and not pik.Dead then
			count = count + 1
			if pik.Color == 5 then whites = whites + 1 end
			pik:SetNoDraw(false)
			if IsValid(pik.PikMdl) then pik.PikMdl:SetNoDraw(false) end
			pik:SetPos(self:GetPos() + Vector(0, 0, 40))
			local dmg = DamageInfo()
			dmg:SetDamage(1000)
			dmg:SetDamageType(DMG_SLASH)
			dmg:SetAttacker(self)
			dmg:SetInflictor(self)
			pik:TakeDamageInfo(dmg)
		end
	end
	-- White Pikmin poison it when swallowed
	if whites > 0 and self.State ~= "dead" then
		local dmg = DamageInfo()
		dmg:SetDamage(WHITE_POISON_DAMAGE * whites)
		dmg:SetDamageType(DMG_POISON)
		dmg:SetAttacker(self)
		dmg:SetInflictor(self)
		self:TakeDamageInfo(dmg)
	end
	return count
end

-- detonate swallowed bomb rocks inside the mouth
function ENT:BlowEatenBombs()
	local bombs = self.EatenBombs or {}
	self.EatenBombs = {}
	self.EatenBombCount = 0
	local count, attacker = 0, nil
	for bomb in pairs(bombs) do
		if IsValid(bomb) then
			count = count + 1
			if IsValid(bomb.Lighter) then attacker = bomb.Lighter end
			bomb:BlowInMouth()
		end
	end
	if count > 0 and self.State ~= "dead" then
		local dmg = DamageInfo()
		dmg:SetDamage(BOMB_DAMAGE * count)
		dmg:SetDamageType(DMG_GENERIC)
		dmg:SetAttacker(attacker or self)
		dmg:SetInflictor(self)
		self:TakeDamageInfo(dmg)
	end
	return count
end

function ENT:ReleaseEatenBombs()
	local bombs = self.EatenBombs or {}
	self.EatenBombs = {}
	self.EatenBombCount = 0
	local mouth = self:GetAttachment(self:LookupAttachment("mouth"))
	local pos = mouth and mouth.Pos or (self:GetPos() + Vector(0, 0, 100))
	for bomb in pairs(bombs) do
		if IsValid(bomb) then bomb:SpitOut(pos, self:GetForward() * 200 + Vector(0, 0, 150)) end
	end
end

-- spit out anything held if stunned or killed before swallowing
function ENT:ReleaseEaten()
	local eaten = self.Eaten
	self.Eaten = {}
	self.EatenCount = 0
	if not eaten then return end
	local mouth = self:GetAttachment(self:LookupAttachment("mouth"))
	local pos = mouth and mouth.Pos or (self:GetPos() + Vector(0, 0, 100))
	for pik in pairs(eaten) do
		if IsValid(pik) and not pik.Dead then
			pik:SetNoDraw(false)
			if IsValid(pik.PikMdl) then pik.PikMdl:SetNoDraw(false) end
			pik.EatenBy = nil
			pik:SetPos(pos)
			KnockPikmin(pik, self:GetPos(), 4000)
		end
	end
end

function ENT:SetHidden(hidden)
	self.Hidden = hidden
	self.PikIgnore = hidden
	self:SetNotSolid(hidden)
	self:SetNW2Bool("PikminLifeHidden", hidden)
end

-- Boss BGM
function ENT:SetMusicState(state)
	self:SetNWString("PikminBossMusicState", state)
end

-- trigger a one-shot attack/flick sting on the next beat
function ENT:MusicJump(to)
	self:SetNWString("PikminBossMusicJumpTo", to)
	self:SetNWInt("PikminBossMusicJump", self:GetNWInt("PikminBossMusicJump", 0) + 1)
end

-- State machine
local STATES = {}

STATES.hidewait = {
	init = function(self)
		self:StartMotion("hidewait")
		self:StopMoving()
		self:SetHidden(true)
		self:SetMusicState("")
	end,
	exec = function(self)
		local now = CurTime()
		if now < (self.NextSpawnCheck or 0) then return end
		self.NextSpawnCheck = now + 0.2
		local pos = self:GetPos()
		for _, ply in player.Iterator() do
			if IsLivePlayer(ply) and ply:GetPos():DistToSqr(pos) < SPAWN_DISTANCE ^ 2 then
				self:Transit("appear")
				return
			end
		end
		for i = 1, PikminCount do
			local pik = PikminList[i]
			if IsLivePikmin(pik, self) and pik:GetPos():DistToSqr(pos) < SPAWN_DISTANCE ^ 2 then
				self:Transit("appear")
				return
			end
		end
	end,
}

STATES.appear = {
	init = function(self)
		self:SetHidden(false)
		self:StartMotion("appear")
		self:SearchTarget()
		self:PlayCue({ 0, "appear", 1.0, 127 })
		util.ScreenShake(self:GetPos(), 6, 10, 0.8, 1600)
		self:SetMusicState("intro")
	end,
	event = function(self, kind)
		if kind == 3 then
			self:FlickNearby(APPEAR_SHAKE_RANGE, 200, 0)
		elseif kind == 4 then
			util.ScreenShake(self:GetPos(), 4, 10, 0.5, 1400)
		elseif kind == "end" then
			self:Transit("caution")
		end
	end,
}

STATES.caution = {
	init = function(self)
		self:StartMotion("caution")
		self:StopMoving()
	end,
	event = function(self, kind)
		if kind == "end" then self:Transit("walk") end
	end,
}

STATES.walk = {
	init = function(self)
		self:StartMotion("walk")
		self.NextState = nil
		self.GoingHome = false
		if self:TargetValid() then self.NoTargetTime = 0 end
		self:SetMusicState("main")
	end,
	exec = function(self, dt)
		if self.NextState then
			self:StopMoving()
			return
		end
		if not self:TargetValid() and Flat(self:GetPos() - self.Goal):Length() < 20 * UNIT and not self.GoingHome then
			self:SetNextGoal()
		end
		self:WalkFunc(dt)
		if self:CheckTurn() then return end

		if not self.Target then
			self.NoTargetTime = self.NoTargetTime + dt
		end
		if self:IsOutOfTerritory(1) or self.NoTargetTime > INCUBATION_TIME then
			self.Goal = self.Home
			self.GoingHome = true
			self.NoTargetTime = INCUBATION_TIME
			if Flat(self:GetPos() - self.Home):Length() < HOME_RADIUS then
				self.NextState = "dive"
				self.NoTargetTime = 0
				self:FinishMotion()
			end
		elseif Flat(self:GetPos() - self.Goal):Length() < 20 * UNIT then
			self:SetNextGoal()
		end

		if self:CheckFlick(dt) then return end
		if self:CheckAttack() then return end
		self:CheckAttackBombs()
	end,
	event = function(self, kind)
		if kind == "end" and self.NextState then
			self:Transit(self.NextState)
		end
	end,
	cleanup = function(self)
		self:StopMoving()
	end,
}

STATES.turn = {
	init = function(self)
		self:StartMotion("turn")
		self:StopMoving()
	end,
	exec = function(self, dt)
		local threshold = self:TargetValid() and TURN_END or 0.5
		local goal = self:TargetValid() and self.Target:GetPos() or self.Goal
		local left = self:TurnTowards(goal, dt)
		if math.abs(left) < threshold then
			self:FinishMotion()
		end
		self:CheckFlick(dt)
	end,
	event = function(self, kind)
		if kind == "end" then self:Transit("walk") end
	end,
}

STATES.attack = {
	init = function(self)
		self:StartMotion("attack")
		self:StopMoving()
		self.Eaten = {}
		self.EatenCount = 0
		self.EatenBombs = {}
		self.EatenBombCount = 0
		self.CheckEat = false
	end,
	exec = function(self)
		if self.CheckEat then
			self:TongueSweep()
		end
	end,
	event = function(self, kind)
		if kind == 2 then
			self:MusicJump("attack")
		elseif kind == 3 then
			self.CheckEat = true
		elseif kind == "end" then
			-- if a bomb rock was caught, chew it first then detonate
			if self.EatenBombCount > 0 then
				self:Transit("eat")
			else
				self:Transit(self.EatenCount > 0 and "swallow" or "walk")
			end
		end
	end,
	cleanup = function(self)
		self.CheckEat = false
	end,
}

STATES.swallow = {
	init = function(self)
		self:StartMotion("swallow")
	end,
	event = function(self, kind)
		if kind == "end" then
			self:KillEaten()
			self:Transit("walk")
		end
	end,
}

STATES.flick = {
	init = function(self)
		self:StartMotion("flick")
		self:StopMoving()
	end,
	event = function(self, kind)
		if kind == 2 then
			util.ScreenShake(self:GetPos(), 5, 10, 0.5, 1400)
			self:MusicJump("flick")
		elseif kind == 3 then
			self:Trample()
			self:FlickNearby(SHAKE_RANGE, 200, 1)
			self:FlickStuckPikmin()
		elseif kind == "end" then
			self:Transit("walk")
		end
	end,
}

STATES.cry = {
	init = function(self)
		self:StartMotion("cry")
		self:StopMoving()
	end,
	event = function(self, kind)
		if kind == 3 then
			util.ScreenShake(self:GetPos(), 10, 12, 1.2, 2200)
		elseif kind == 4 then
			self:Roar()
			self:FlickStuckPikmin()
			self:FlickNearby(SHAKE_RANGE, 200, 1)
		elseif kind == "end" then
			self:Transit("walk")
		end
	end,
}

-- chew swallowed bombs before they blow up
STATES.eat = {
	init = function(self)
		self:StartMotion("eat")
		self:StopMoving()
	end,
	event = function(self, kind)
		if kind == "end" then
			if (self.EatenBombCount or 0) > 0 then
				self:Transit("damage")
			else
				self:Transit(self.EatenCount > 0 and "swallow" or "walk")
			end
		end
	end,
}

-- stunned after a swallowed bomb or explosion
STATES.damage = {
	init = function(self)
		self:StartMotion("damage")
		self:StopMoving()
		self:ReleaseEaten()
		self.StunTime = nil
	end,
	exec = function(self, dt)
		if self.StunTime then
			self.StunTime = self.StunTime + dt
			if self.StunTime > STUN_TIME then
				self:FinishMotion()
			end
		end
	end,
	event = function(self, kind)
		if kind == 2 and (self.EatenBombCount or 0) > 0 then
			local mouth = self:GetAttachment(self:LookupAttachment("mouth"))
			if PikminJPA and PikminJPA.Play then
				PikminJPA.Play("kingchappy", EAT_BOMB_FX, mouth and mouth.Pos or self:WorldSpaceCenter(), BIG_SCALE)
			end
		elseif kind == 4 then
			self:BlowEatenBombs()
			self.HitCounter = 0
		elseif kind == 6 then
			self.StunTime = 0
		elseif kind == "end" then
			self:Transit("walk")
		end
	end,
}

STATES.dive = {
	init = function(self)
		self:StartMotion("dive")
		self:StopMoving()
		util.ScreenShake(self:GetPos(), 4, 10, 0.5, 1400)
	end,
	event = function(self, kind)
		if kind == 2 then
			self:PlayCue({ 0, "appear", 1.0, 127 })
		elseif kind == "end" then
			self:Transit("hidewait")
		end
	end,
}

STATES.dead = {
	init = function(self)
		self:StartMotion("dead")
		self:StopMoving()
		self:ReleaseEatenBombs()
		util.ScreenShake(self:GetPos(), 6, 8, 0.8, 1600)
	end,
	event = function(self, kind)
		if kind == 2 then
			util.ScreenShake(self:GetPos(), 4, 10, 0.5, 1400)
		elseif kind == "end" then
			self.CarcassAt = CurTime() + 0.15
		end
	end,
	exec = function(self)
		if self.CarcassAt and CurTime() >= self.CarcassAt then
			self:FinishDeath()
		end
	end,
}

function ENT:Transit(name, arg)
	-- don't let anything transition out of dead (e.g. White Pikmin poison killing it mid-swallow)
	if self.Dying and name ~= "dead" then return end
	if self.State == "dead" then return end
	local old = STATES[self.State]
	if old and old.cleanup then
		old.cleanup(self)
	end
	self.State = name
	self.AnimEvents = nil
	local new = STATES[name]
	if new and new.init then
		new.init(self, arg)
	end
end

-- Think
function ENT:InsideBody(worldPos, pad)
	local l = self:WorldToLocal(worldPos) - BODY_CENTER
	return (l.x / (BODY_RADII.x + pad)) ^ 2 + (l.y / (BODY_RADII.y + pad)) ^ 2 + (l.z / (BODY_RADII.z + pad)) ^ 2 <= 1
end

function ENT:CatchThrownPikmin()
	local center = self:LocalToWorld(BODY_CENTER)
	for i = 1, PikminCount do
		local pik = PikminList[i]
		if IsValid(pik) and not pik.Dead and not pik.Attacking and not pik:GetCrushed() and not pik:GetBuried()
			and (pik.Thrown or pik.IsGroundPounding) and pik:GetPos():DistToSqr(center) < 220 * 220
			and self:InsideBody(pik:GetPos(), 12) then
			pik:StartTouch(self)
		end
	end
end

-- snap newly latched Pikmin onto the body ellipsoid surface facing inward
function ENT:SnapToBody(pik)
	local l = pik:GetLocalPos() - BODY_CENTER
	local lz = math.Clamp(l.z, BODY_LATCH_Z[1], BODY_LATCH_Z[2])
	local dx, dy = l.x, l.y
	if dx * dx + dy * dy < 1 then dx, dy = 1, 0 end
	local ring = math.sqrt(math.max(1 - (lz / BODY_RADII.z) ^ 2, 0.05))
	local t = ring / math.sqrt((dx / BODY_RADII.x) ^ 2 + (dy / BODY_RADII.y) ^ 2)
	local len = math.sqrt(dx * dx + dy * dy)
	local outX, outY = dx / len, dy / len
	local surf = BODY_CENTER + Vector(dx * t + outX * 4, dy * t + outY * 4, lz)
	pik:SetLocalPos(surf)
	pik:SetLocalAngles(Angle(0, math.deg(math.atan2(-outY, -outX)), 0))
end

function ENT:SnapLatchedPikmin(attackers)
	local prev = self.LatchedSet or {}
	local now = {}
	for _, pik in ipairs(attackers) do
		now[pik] = true
		if not prev[pik] then
			self:SnapToBody(pik)
		end
	end
	self.LatchedSet = now
end

function ENT:Think()
	local now = CurTime()
	local dt = math.Clamp(now - (self.LastThink or now), 0, 0.1)
	self.LastThink = now

	-- keep hits from launching it into the air
	local vel = self.loco:GetVelocity()
	if vel.z > 0 then
		self.loco:SetVelocity(Vector(vel.x, vel.y, 0))
	end

	if self.State ~= "dead" and not self.Hidden then
		self:CatchThrownPikmin()
		local attackers = self:GetAttackers()
		self:SnapLatchedPikmin(attackers)
		local stuck = #attackers
		self.StuckCount = stuck
		if self:GetNWInt("PikminBossStuck", 0) ~= stuck then
			self:SetNWInt("PikminBossStuck", stuck)
		end
	end
	self.SearchDelay = math.max(0, self.SearchDelay - dt)

	local aiOff = AI_DISABLED:GetBool()
	if aiOff and self.State ~= "dead" then
		self:StopMoving()
	else
		if self.BlastStunRequested then
			self.BlastStunRequested = false
			if self.State ~= "dead" and self.State ~= "damage" and not self.Hidden then
				self:Transit("damage")
			end
		end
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
	if self.State == "dead" then return end
	self.HitCounter = self.HitCounter + 1
end

function ENT:OnContact(other)
	if self.State == "dead" or self.Hidden or not IsValid(other) then return end
	if other:GetClass() == "pikmin" and not other.Dead then
		other:StartTouch(self)
	end
end

function ENT:OnKilled()
	if self.Dying then return end
	self.Dying = true
	self.PikIgnore = true
	self:SetNWBool("PikminBossDefeated", true)
	self:SetNWBool("PikminBossActive", false)
	self:SetHealth(0)
	self:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	self:StopMoving()

	for _, pikmin in ipairs(self:GetAttackers()) do
		pikmin:Drop()
	end
	self:ReleaseEaten()
	self:SetNWInt("PikminBossStuck", 0)

	self:Transit("dead")

	timer.Create("pikmin_emperor_bulblax_death_end_" .. self:EntIndex(), 9, 1, function()
		if IsValid(self) then self:FinishDeath() end
	end)
end

-- spawn the carry carcass aligned with the death pose
function ENT:FinishDeath()
	if self.DeathFinished then return end
	self.DeathFinished = true
	self:StopLoopCue()

	local carcass = ents.Create("prop_physics")
	if IsValid(carcass) then
		carcass:SetModel(self.CarcassModel)
		carcass:SetPos(self:LocalToWorld(CARCASS_OFFSET))
		carcass:SetAngles(self:GetAngles())
		self:SetNotSolid(true)
		carcass:Spawn()

		if IsValid(carcass) then
			carcass.CarryOnion = true
			PikminPrepareCarcass(carcass, CARCASS_MIN_CARRIERS, CARCASS_MAX_CARRIERS, 25)
			TransferUndoAndCleanup(self, carcass)
		end
	end

	self:Remove()
end

function ENT:OnRemove()
	timer.Remove("pikmin_emperor_bulblax_death_end_" .. self:EntIndex())
	self:StopLoopCue()
	self:SetNWBool("PikminBossActive", false)
	self:ReleaseEaten()
	self:ReleaseEatenBombs()

	for _, pikmin in ipairs(self:GetAttackers()) do
		local pos = pikmin:GetPos()
		pikmin:SetLatchedNonSolid(false)
		pikmin:SetParent(nil)
		pikmin:SetPos(pos + Vector(0, 0, 8))
		pikmin.AttackTarget = nil
		pikmin.Attacking = false
	end
end
