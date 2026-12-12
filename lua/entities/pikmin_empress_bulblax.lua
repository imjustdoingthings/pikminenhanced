AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_empress_bulblax"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.PikminBoss = true
ENT.Model = "models/pikmin/enemies/empress_bulblax.mdl"
ENT.CarcassModel = "models/pikmin/enemies/empress_bulblax_dead.mdl"

if SERVER then
	AddCSLuaFile("pikmin_queen_scales.lua")
end

if CLIENT then
	-- bone scale tracks from the animations (breathing, eye squints, deflating on death)
	local BONE_SCALES = include("pikmin_queen_scales.lua") or {}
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

	function ENT:ApplyQueenBoneScales()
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
					local sx, sy, sz = SampleScale(keys, frame)
					scaleVec.x, scaleVec.y, scaleVec.z = sx, sy, sz
					m:Scale(scaleVec)
					self:SetBoneMatrix(id, m)
				end
			end
		end
	end

	function ENT:Initialize()
		self:AddCallback("BuildBonePositions", function(ent)
			ent:ApplyQueenBoneScales()
		end)
	end

	function ENT:Draw()
		self:DrawModel()
	end
	return
end

-- Empress Bulblax (30 Hz animation timings, distances scaled by GAME_SCALE)

ENT.CollisionMins = Vector(-180, -180, 0)
ENT.CollisionMaxs = Vector(180, 180, 260)

local GAME_SCALE = 1.7
local MAX_HEALTH = 3000
local CARCASS_OFFSET = Vector(416, 0, 0)
local CARCASS_MIN_CARRIERS = 20
local CARCASS_MAX_CARRIERS = 30
local TERRITORY_RADIUS = 200 * GAME_SCALE
local HOME_RADIUS = 25 * GAME_SCALE
local ROLL_SPEED = 125 * GAME_SCALE
local ROLLING_TIME = 3.5
local WAKE_DISTANCE = 300                       -- player proximity to wake up
local DETECT_DISTANCE = 1200                    -- keeps her awake while a player is nearby
local SLEEP_TIMEOUT = 30.0                      -- goes back to sleep after 30s alone
local BIRTH_INTERVAL = 7.0
local MAX_ACTIVE_LARVAE = 6
local MIN_ACTIVE_LARVAE = 3                     -- resume birthing once active larvae drop to 3
local SLEEP_DAMAGE_SCALE = 0.1
local FLICK_DAMAGE_SCALE = 0.2

-- shake-off thresholds: { stuck Pikmin limit, hits needed }
local SHAKE_OFF_TABLE = { { 5, 30 }, { 10, 35 }, { 15, 45 }, { math.huge, 50 } }

local AI_DISABLED = GetConVar("ai_disabled")
local AI_IGNORE_PLAYERS = GetConVar("ai_ignoreplayers")

-- Animations (30 fps): loop = {start, end}, keys = frames that fire key event 2
local ANIM_FPS = 30
local ANIMS = {
	sleep     = { seq = "sleep",     frames = 210, loop = { 59, 118 }, keys = { 120 } },
	wait      = { seq = "idle",      frames = 30,  loop = { 0, 29 } },
	damage    = { seq = "damage",    frames = 50,  loop = { 10, 29 } },
	flick     = { seq = "flick",     frames = 60,  keys = { 40 } },
	rolling_l = { seq = "rolling_l", frames = 110, loop = { 20, 69 }, keys = { 67 }, cues = "rolling" },
	rolling_r = { seq = "rolling_r", frames = 110, loop = { 20, 69 }, keys = { 67 }, cues = "rolling" },
	born      = { seq = "born",      frames = 28,  keys = { 24 } },
	dead      = { seq = "dead",      frames = 140, keys = { 60, 73, 86, 99 } },
}

-- Sound cues: { frame, sound, pitch, volume (0-127), loopEndFrame }
local SND = "pikmin/enemies/empress_bulblax/"
local SOUNDS = {
	damage      = SND .. "damage.wav",
	death       = SND .. "death.wav",
	death_bomb1 = SND .. "death_bomb1.wav",
	death_bomb2 = SND .. "death_bomb2.wav",
	crush       = SND .. "crush.wav",
	roll_ground = SND .. "roll_ground.wav",
	roll_wind   = SND .. "roll_wind.wav",
	birth       = SND .. "birth.wav",
	flick       = SND .. "flick.wav",
	sleep       = SND .. "sleep.wav",
	wake1       = SND .. "wake1.wav",
	wake2       = SND .. "wake2.wav",
	born_bound  = SND .. "born_bound.wav",
}
for _, path in pairs(SOUNDS) do util.PrecacheSound(path) end

local CUES = {
	sleep = {
		{ 11, "damage", 0.708, 127 },
		{ 25, "roll_ground", 0.635, 78, 45 },
		{ 85, "sleep", 0.812, 101 },
		{ 144, "wake1", 1.476, 89 },
		{ 149, "wake2", 1.476, 86 },
		{ 163, "roll_ground", 0.649, 80, 196 },
	},
	damage = {
		{ 10, "roll_ground", 1.195, 90, 45 },
		{ 11, "damage", 1.0, 127 },
	},
	flick = {
		{ 10, "roll_ground", 0.812, 127, 45 },
		{ 20, "flick", 0.745, 127 },
	},
	rolling = {
		{ 8, "damage", 1.343, 127 },
		{ 15, "roll_wind", 0.708, 127 },
		{ 20, "roll_ground", 1.0, 116, 75 },
		{ 50, "roll_wind", 0.715, 127 },
	},
	born = {
		{ 10, "born_bound", 0.812, 109 },
		{ 20, "birth", 0.693, 127 },
	},
	dead = {
		{ 1, "death", 0.837, 127 },
		{ 2, "roll_ground", 0.826, 97, 45 },
		{ 61, "death_bomb1", 0.791, 97 },
		{ 74, "death_bomb1", 0.897, 104 },
		{ 87, "death_bomb1", 0.988, 127 },
		{ 100, "death_bomb2", 0.928, 127 },
	},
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

-- Pikmin hits barely hurt her while sleeping or shaking them off
hook.Add("EntityTakeDamage", "PikminEmpressBulblaxDamageScale", function(ent, dmgInfo)
	if not ent.PikminQueen then return end
	-- no knockback from damage (especially thrown Rock Pikmin)
	dmgInfo:SetDamageForce(vector_origin)
	local inflictor = dmgInfo:GetInflictor()
	if not IsValid(inflictor) or inflictor:GetClass() ~= "pikmin" then return end
	if ent.State == "sleep" then
		dmgInfo:ScaleDamage(SLEEP_DAMAGE_SCALE)
	elseif ent.State == "flick" then
		dmgInfo:ScaleDamage(FLICK_DAMAGE_SCALE)
	end
end)

function ENT:SpawnFunction(ply, tr, class)
	if not tr.Hit or tr.HitSky then return end

	local enemy = ents.Create(class)
	if not IsValid(enemy) then return end

	enemy:SetPos(tr.HitPos + tr.HitNormal * 4)
	local toward = ply:GetPos() - enemy:GetPos()
	toward.z = 0
	local yaw = toward:LengthSqr() > 0.001 and toward:Angle().y or ply:EyeAngles().y + 180
	enemy:SetAngles(Angle(0, yaw, 0))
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

	self.PikminQueen = true
	self.Home = self:GetPos()
	self.HitCounter = 0        -- +1 per hit, reset after a roll
	self.PrevHitNum = 0
	self.WaitTimer = 0
	self.BirthTimer = 0
	self.RoomForLarva = true
	self.DoEasyRoll = true
	self.IsAppearBGM = false
	self.IsAttackLoopBGM = false
	self.SpawnedLarvae = {}
	self.NextPlayerCrush = {}
	self.NextSense = 0
	self.StuckCount = 0
	self.LastThink = CurTime()

	self.loco:SetStepHeight(36)
	self.loco:SetDeathDropHeight(120)

	-- spawn already dozing inside the sleep loop
	self:Transit("sleep", { startFrame = ANIMS.sleep.loop[1] })
end

-- Animator (frame-driven so loop ranges and cues stay synced)
function ENT:StartMotion(name, startFrame)
	local def = ANIMS[name]
	self:StopLoopCue(0.2)

	self.AnimName = name
	self.AnimDef = def
	self.AnimFrame = startFrame or 0
	self.AnimFinishing = false
	self.AnimEnded = false
	self.AnimCues = CUES[def.cues or name]

	local seq = self:LookupSequence(def.seq)
	if seq and seq >= 0 then
		self:ResetSequence(seq)
		self:ResetSequenceInfo()
		self.AnimSeq = seq
	end
	self:SetPlaybackRate(0)
	self:ApplyAnimCycle()

	-- fire any cues on the starting frame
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
		-- looping sound with an end frame (ground rumble)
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

-- fire sound cues and key events in (from, to]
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
	if def.loop and def.loop[1] > from and def.loop[1] <= to then
		self:QueueAnimEvent(0)
	end
	if def.keys then
		for _, frame in ipairs(def.keys) do
			if frame > from and frame <= to then
				self:QueueAnimEvent(2)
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
	local to = from + dt * ANIM_FPS

	if def.loop and not self.AnimFinishing and from <= def.loop[2] and to > def.loop[2] then
		-- loop back to start of loop range
		self:FireAnimRange(from, def.loop[2])
		local over = to - def.loop[2]
		from = def.loop[1]
		to = def.loop[1] + over
		self.AnimFrame = to
		if self.AnimSeq then
			-- reset sequence so clients don't interpolate backward across non-loop frames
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

-- Sensing helpers
function ENT:IsPointInsideBody(worldPos, padSide, padFwd, minZ, maxZ)
	local offset = worldPos - self:GetPos()
	if offset.z < (minZ or -20) or offset.z > (maxZ or 280) then return false end
	local lf = offset:Dot(self:GetForward())
	local ls = offset:Dot(self:GetRight())
	return math.abs(lf) <= (padFwd or 440) and math.abs(ls) <= (padSide or 170)
end

-- horizontal distance to her body box
function ENT:DistanceToBody(worldPos)
	local offset = worldPos - self:GetPos()
	local lf = math.max(math.abs(offset:Dot(self:GetForward())) - 440, 0)
	local ls = math.max(math.abs(offset:Dot(self:GetRight())) - 170, 0)
	return math.sqrt(lf * lf + ls * ls)
end

local function IsLivePlayer(ply)
	return IsValid(ply) and ply:Alive() and not AI_IGNORE_PLAYERS:GetBool()
end

local function CanTarget(target, enemy)
	if not IsValid(target) or target:GetParent() == enemy then return false end
	if target:IsPlayer() then
		return IsLivePlayer(target) and not target:GetNWBool("ispikmin")
	end

	return not target.Dead and not target.IsHeldForThrow and not target:GetCrushed() and not target:GetBuried()
end

function ENT:IsPlayerWithin(dist)
	for _, ply in player.Iterator() do
		if IsLivePlayer(ply) and self:DistanceToBody(ply:GetPos()) <= dist then
			return true
		end
	end
	return false
end

function ENT:HasTargetWithin(dist)
	if self:IsPlayerWithin(dist) then return true end
	for i = 1, PikminCount do
		local pik = PikminList[i]
		if CanTarget(pik, self) and self:DistanceToBody(pik:GetPos()) <= dist then
			return true
		end
	end
	return false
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

function ENT:IsStunned()
	return CurTime() < (self.StunnedUntil or 0)
end

function ENT:IsHitCounterUp()
	return self.HitCounter > self.PrevHitNum
end

function ENT:IsStartFlick()
	if self:IsStunned() then return false end
	local hits = math.floor(self.HitCounter + 0.5)
	for _, row in ipairs(SHAKE_OFF_TABLE) do
		if self.StuckCount < row[1] then
			return hits > row[2]
		end
	end
	return false
end

function ENT:CountActiveLarvae()
	local alive = {}
	for _, larva in ipairs(self.SpawnedLarvae) do
		if IsValid(larva) and not larva.Dying then
			alive[#alive + 1] = larva
		end
	end
	self.SpawnedLarvae = alive
	return #alive
end

function ENT:UpdateCreateBaby(dt)
	if self.State == "sleep" or self.State == "dead" then return end
	self.BirthTimer = self.BirthTimer + dt
	local count = self:CountActiveLarvae()
	if count >= MAX_ACTIVE_LARVAE then
		self.RoomForLarva = false
	elseif count <= MIN_ACTIVE_LARVAE then
		self.RoomForLarva = true
	end
end

-- only spawn larvae when a target is nearby
function ENT:IsCreateBaby()
	if not self.RoomForLarva or self.BirthTimer <= BIRTH_INTERVAL then return false end
	local now = CurTime()
	if now >= (self.NextBabySense or 0) then
		self.NextBabySense = now + 0.5
		self.BabyTargetNear = self:HasTargetWithin(900)
	end
	return self.BabyTargetNear
end

-- Boss BGM state
function ENT:SetMusicState(state)
	self:SetNWString("PikminBossMusicState", state)
end

function ENT:SetMidBossAppearBGM()
	if not self.IsAppearBGM then
		self.IsAppearBGM = true
		self:SetMusicState("intro")
	end
end

function ENT:StartBossChargeBGM()
	self:SetMusicState("prep")
end

function ENT:StartBossAttackLoopBGM()
	if not self.IsAttackLoopBGM then
		self.IsAttackLoopBGM = true
		self:SetMusicState("attack")
	end
end

function ENT:FinishBossAttackLoopBGM()
	if self.IsAttackLoopBGM then
		self.IsAttackLoopBGM = false
		self:SetMusicState("main")
	end
end

-- Actions
function ENT:FlickAttachedPikmin()
	if AI_DISABLED:GetBool() or not cvars.Bool("pik_shakeoff") then return end
	if self:IsStunned() then return end

	for _, pikmin in ipairs(self:GetAttackers()) do
		pikmin:ShakeOff()
	end
end

-- first roll goes away from the nearest player
function ENT:ChooseRollDirectionLeft()
	if self.DoEasyRoll then
		self.DoEasyRoll = false
		local nearestPly = nil
		local bestDist = math.huge
		for _, ply in player.Iterator() do
			if CanTarget(ply, self) then
				local d = self:GetPos():DistToSqr(ply:GetPos())
				if d < bestDist then
					bestDist = d
					nearestPly = ply
				end
			end
		end
		if IsValid(nearestPly) and (nearestPly:GetPos() - self:GetPos()):Dot(-self:GetRight()) > 0 then
			return false
		end
		return true
	end

	return math.random() < 0.5
end

local LARVA_HULL_MINS = Vector(-18, -18, 0)
local LARVA_HULL_MAXS = Vector(18, 18, 32)

-- spawn a larva behind her in a free spot so they don't overlap
function ENT:CreateBabyChappy()
	local yaw = self:GetAngles().y + 180
	local rear = self:GetPos() - self:GetForward() * 435
	local right = self:GetRight()

	local spawnPos
	for attempt = 1, 8 do
		local side = (attempt == 1) and math.Rand(-40, 40) or math.Rand(-110, 110)
		local back = math.Rand(0, 20 + attempt * 12)
		local candidate = rear + right * side - self:GetForward() * back
		local ground = util.TraceLine({
			start = candidate + Vector(0, 0, 64),
			endpos = candidate - Vector(0, 0, 128),
			filter = self,
			mask = MASK_NPCSOLID_BRUSHONLY,
		})
		if ground.Hit and not ground.StartSolid then
			local pos = ground.HitPos + Vector(0, 0, 2)
			local hull = util.TraceHull({
				start = pos,
				endpos = pos,
				mins = LARVA_HULL_MINS,
				maxs = LARVA_HULL_MAXS,
				filter = self,
				mask = MASK_NPCSOLID,
			})
			if not hull.Hit then
				spawnPos = pos
				break
			end
		end
	end
	if not spawnPos then return end

	local larva = ents.Create("pikmin_bulborb_larva")
	if not IsValid(larva) then return end

	local rearAng = Angle(0, yaw + math.Rand(-25, 25), 0)
	larva:SetPos(spawnPos)
	larva:SetAngles(rearAng)
	larva:Spawn()
	if larva.StartBorn then
		larva:StartBorn(rearAng:Forward() * 140)
	end
	self.SpawnedLarvae[#self.SpawnedLarvae + 1] = larva
end

-- crush Pikmin and players under the rolling body
function ENT:CrushUnderBody()
	if AI_DISABLED:GetBool() then return end

	local pos = self:GetPos()
	local fwd = self:GetForward()
	local right = self:GetRight()
	local now = CurTime()

	for i = PikminCount, 1, -1 do
		local pik = PikminList[i]
		if IsValid(pik) and not pik.Dead and not pik.IsHeldForThrow
			and not pik:GetCrushed() and not pik:GetBuried() and pik:GetParent() ~= self then
			local offset = pik:GetPos() - pos
			if math.abs(offset.z) <= 120 then
				local lf = offset:Dot(fwd)
				local ls = offset:Dot(right)
				if math.abs(lf) <= 415 and math.abs(ls) <= 155 then
					-- Rock (8) and Winged (7) Pikmin can't be crushed
					if pik.Color ~= 7 and pik.Color ~= 8 then
						pik:Squish(self)
					end
				end
			end
		end
	end

	if AI_IGNORE_PLAYERS:GetBool() then return end
	for _, ply in player.Iterator() do
		if CanTarget(ply, self) and now >= (self.NextPlayerCrush[ply] or 0) then
			local offset = ply:GetPos() - pos
			if math.abs(offset.z) <= 130 then
				local lf = offset:Dot(fwd)
				local ls = offset:Dot(right)
				if math.abs(lf) <= 415 and math.abs(ls) <= 155 then
					self.NextPlayerCrush[ply] = now + 0.6
					local dmg = DamageInfo()
					dmg:SetDamage(35)
					dmg:SetDamageType(DMG_CRUSH)
					dmg:SetAttacker(self)
					dmg:SetInflictor(self)
					dmg:SetDamagePosition(ply:WorldSpaceCenter())
					ply:TakeDamageInfo(dmg)
					ply:SetVelocity(right * (ls >= 0 and 280 or -280) + Vector(0, 0, 180))
				end
			end
		end
	end
end

function ENT:GetRollDirection()
	local dir = self.RollLeft and -self:GetRight() or self:GetRight()
	dir.z = 0
	dir:Normalize()
	return dir
end

function ENT:GetRollDot()
	local sep = self:GetPos() - self.Home
	sep.z = 0
	return sep:Dot(self:GetRollDirection())
end

-- move toward the territory edge on the rolling side
function ENT:RollStep(dt)
	if self:IsStunned() then return end

	local pos = self:GetPos()
	local dir = self:GetRollDirection()
	if self:GetRollDot() > TERRITORY_RADIUS then return end

	local goal = self.Home + dir * (TERRITORY_RADIUS + 10 * GAME_SCALE)
	local move = goal - pos
	move.z = 0
	if move:LengthSqr() < 1 then return end
	move:Normalize()
	local delta = move * (ROLL_SPEED * dt)

	local wallTrace = util.TraceHull({
		start = pos + Vector(0, 0, 40),
		endpos = pos + Vector(0, 0, 40) + delta,
		mins = Vector(-140, -140, 0),
		maxs = Vector(140, 140, 180),
		filter = self,
		mask = MASK_NPCSOLID_BRUSHONLY,
	})
	local nextPos = pos + delta
	local ground = util.TraceLine({
		start = nextPos + Vector(0, 0, 64),
		endpos = nextPos - Vector(0, 0, 96),
		filter = self,
		mask = MASK_NPCSOLID_BRUSHONLY,
	})

	if wallTrace.Hit or not ground.Hit or ground.HitNormal.z < 0.6 then
		-- hit a wall or ledge, treat it like reaching the territory edge
		self.RollBlocked = true
		return
	end
	self:SetPos(ground.HitPos)
end

-- State machine
local STATES = {}

STATES.sleep = {
	init = function(self, arg)
		self.NextState = nil
		self.IsAttackLoopBGM = false
		self.WaitTimer = 0
		self.PrevHitNum = self.HitCounter
		self.WakeRequested = false
		self.Sleeping = true
		self:StartMotion("sleep", arg and arg.startFrame)
	end,
	exec = function(self, dt)
		if not self.AnimFinishing then
			local wake = self:IsHitCounterUp() or self.WakeRequested or self.StuckCount > 0
			if not wake and CurTime() >= self.NextSense then
				self.NextSense = CurTime() + 0.25
				wake = self:IsPlayerWithin(WAKE_DISTANCE)
			end
			if wake then
				self:FinishMotion()
			end
		end

		if self.AnimFinishing then
			if self:IsStartFlick() then
				self.NextState = "flick"
			elseif self.StuckCount > 0 then
				self.NextState = "damage"
			else
				self.NextState = "wait"
			end
		end
	end,
	event = function(self, kind)
		if kind == 2 then
			-- start boss music on wake-up key frame
			self:SetMidBossAppearBGM()
		elseif kind == "end" then
			self:Transit(self.NextState or "wait")
		end
	end,
	cleanup = function(self)
		self.Sleeping = false
		self.WakeRequested = false
		if not self.Dying then
			self:SetMidBossAppearBGM()
		end
	end,
}

STATES.wait = {
	init = function(self)
		self.NextState = nil
		self.IsAttackLoopBGM = false
		self.WaitTimer = 0
		self.PrevHitNum = self.HitCounter
		self:StartMotion("wait")
	end,
	exec = function(self, dt)
		-- go back to sleep after 30s with no players around
		local now = CurTime()
		if now >= self.NextSense then
			self.NextSense = now + 0.25
			self.PlayerNearby = self:IsPlayerWithin(DETECT_DISTANCE)
		end
		if self.PlayerNearby or self.StuckCount > 0 then
			self.WaitTimer = 0
		else
			self.WaitTimer = self.WaitTimer + dt
		end

		local createBaby = self:IsCreateBaby()
		if not createBaby and self.WaitTimer > SLEEP_TIMEOUT then
			self.NextState = "sleep"
			self:FinishMotion()
		end
		if self:IsHitCounterUp() then
			self.NextState = "damage"
			self:FinishMotion()
		end
		if createBaby then
			self.NextState = "born"
			self:FinishMotion()
		end
		if self:IsStartFlick() then
			self.NextState = "flick"
			self:FinishMotion()
		end
	end,
	event = function(self, kind)
		if kind == "end" then
			if self.NextState == "sleep" then
				-- fade theme when she goes back to sleep so the intro can replay next wake-up
				self.IsAppearBGM = false
				self:SetMusicState("")
			end
			self:Transit(self.NextState or "wait")
		end
	end,
}

STATES.damage = {
	init = function(self)
		self.NextState = nil
		self.IsAttackLoopBGM = false
		self.WaitTimer = 0
		self:StartMotion("damage")
	end,
	exec = function(self, dt)
		if self:IsCreateBaby() then
			self.NextState = "born"
			self:FinishMotion()
		end
		if self.StuckCount == 0 then
			self.NextState = "wait"
			self:FinishMotion()
		end
		if self:IsStartFlick() then
			self.NextState = "flick"
			self:FinishMotion()
		end
	end,
	event = function(self, kind)
		if kind == "end" then
			self:Transit(self.NextState or "wait")
		end
	end,
}

STATES.flick = {
	init = function(self)
		self.NextState = nil
		self.IsAttackLoopBGM = false
		self.WaitTimer = 0
		self:StartMotion("flick")
		self:StartBossChargeBGM()
	end,
	event = function(self, kind)
		if kind == 2 then
			self:FlickAttachedPikmin()
		elseif kind == "end" then
			self:Transit("rolling", { left = self:ChooseRollDirectionLeft() })
		end
	end,
}

STATES.rolling = {
	init = function(self, arg)
		self.NextState = nil
		self.NextRollLeft = nil
		self.IsRolling = false
		self.RollBlocked = false
		self.RollLeft = arg and arg.left or false
		self:StartMotion(self.RollLeft and "rolling_l" or "rolling_r")
	end,
	exec = function(self, dt)
		if not self.IsRolling then return end
		self:RollStep(dt)
		self:FlickAttachedPikmin()
		self:CrushUnderBody()
		self.WaitTimer = self.WaitTimer + dt
		util.ScreenShake(self:GetPos(), 3.5, 6, 0.25, 900)
	end,
	event = function(self, kind)
		if kind == 0 then
			-- start rolling and attack music on loop-start key
			if not self.IsRolling then
				self.IsRolling = true
				self:StartBossAttackLoopBGM()
			end
		elseif kind == 2 then
			local dot = self:GetRollDot()
			if dot > TERRITORY_RADIUS - 50 * GAME_SCALE or self.RollBlocked then
				-- hit territory edge: slam and roll back the other way
				if self.IsRolling then
					util.ScreenShake(self:GetPos(), 10, 8, 1.0, 1200)
				end
				self.IsRolling = false
				self.NextState = "rolling"
				self.NextRollLeft = not self.RollLeft
				self:FinishMotion()
				self:EmitSound(SOUNDS.crush, SOUND_LEVEL, 100, 1)
			elseif self.WaitTimer > ROLLING_TIME and dot > -(50 * GAME_SCALE + HOME_RADIUS) and dot < 50 * GAME_SCALE then
				-- back home after rolling long enough
				if self.IsRolling then
					self:FinishBossAttackLoopBGM()
				end
				self.IsRolling = false
				self.NextState = "wait"
				self:FinishMotion()
			end
		elseif kind == "end" then
			if self.NextState == "rolling" then
				self:Transit("rolling", { left = self.NextRollLeft })
			else
				self:Transit(self.NextState or "wait")
			end
		end
	end,
	cleanup = function(self)
		self.HitCounter = 0
		self.PrevHitNum = 0
		self.IsRolling = false
	end,
}

STATES.born = {
	init = function(self)
		self.NextState = nil
		self.IsAttackLoopBGM = false
		self.WaitTimer = 0
		self:StartMotion("born")
	end,
	event = function(self, kind)
		if kind == 2 then
			if not AI_DISABLED:GetBool() then
				self:CreateBabyChappy()
			end
		elseif kind == "end" then
			self:Transit("wait")
		end
	end,
	cleanup = function(self)
		self.BirthTimer = 0
	end,
}

STATES.dead = {
	init = function(self)
		self:StartMotion("dead")
	end,
	event = function(self, kind)
		if kind == 2 then
			util.ScreenShake(self:GetPos(), 6, 8, 0.6, 1400)
		elseif kind == "end" then
			-- hold the last frame briefly so clients catch up before swapping to carcass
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
	local old = STATES[self.State]
	if old and old.cleanup then
		old.cleanup(self)
	end
	self.State = name
	self.AnimEvents = nil
	local new = STATES[name]
	if new.init then
		new.init(self, arg)
	end
end

-- Think
function ENT:CatchThrownPikmin()
	-- NextBot bounds are axis-aligned and smaller than her 900-unit body, so catch throws along the whole length
	local pos = self:GetPos()
	local maxReachSqr = 500 * 500
	for i = 1, PikminCount do
		local pik = PikminList[i]
		if IsValid(pik) and not pik.Dead and not pik.Attacking
			and not pik:GetCrushed() and not pik:GetBuried()
			and (pik.Thrown or pik.IsGroundPounding) then
			local pPos = pik:GetPos()
			if pos:DistToSqr(pPos) <= maxReachSqr and self:IsPointInsideBody(pPos, 175, 445, -24, 290) then
				self.WakeRequested = true
				pik:StartTouch(self)
			end
		end
	end
end

-- only RollStep moves her, so strip any locomotor velocity and keep her on the floor
local PIN_UP = Vector(0, 0, 16)
local PIN_DOWN = Vector(0, 0, -4096)
function ENT:PinToGround()
	local loco = self.loco
	local vel = loco:GetVelocity()
	if vel.x ~= 0 or vel.y ~= 0 or vel.z > 0 then
		loco:SetVelocity(Vector(0, 0, math.min(vel.z, 0)))
	end

	local pos = self:GetPos()
	local tr = util.TraceLine({
		start = pos + PIN_UP,
		endpos = pos + PIN_DOWN,
		filter = self,
		mask = MASK_NPCSOLID_BRUSHONLY,
	})
	if tr.Hit and not tr.StartSolid and pos.z - tr.HitPos.z > 2 then
		self:SetPos(tr.HitPos)
		loco:SetVelocity(vector_origin)
	end
end

function ENT:Think()
	local now = CurTime()
	local dt = math.Clamp(now - (self.LastThink or now), 0, 0.1)
	self.LastThink = now
	self:PinToGround()

	if self.State ~= "dead" then
		self:CatchThrownPikmin()

		local stuck = #self:GetAttackers()
		self.StuckCount = stuck
		if self:GetNWInt("PikminBossStuck", 0) ~= stuck then
			self:SetNWInt("PikminBossStuck", stuck)
		end
	end

	local aiOff = AI_DISABLED:GetBool()
	if not aiOff then
		self:UpdateCreateBaby(dt)
	end

	self:AnimStep(dt)

	local state = STATES[self.State]
	if state and state.exec and (not aiOff or self.State == "dead") then
		state.exec(self, dt)
	end

	-- fire key events after exec so state transitions happen on the next step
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

	self:NextThink(now)
	return true
end

function ENT:RunBehaviour()
	-- logic runs in Think to stay synced with animation frames
	while true do
		self.loco:SetDesiredSpeed(0)
		coroutine.wait(1)
	end
end

-- Damage / contact / death
function ENT:OnInjured(dmgInfo)
	if self.State == "dead" then return end
	self.HitCounter = self.HitCounter + 1
	if self.Sleeping then
		self.WakeRequested = true
	end
end

function ENT:OnContact(other)
	if self.State == "dead" or not IsValid(other) then return end
	if other:GetClass() == "pikmin" and not other.Dead then
		if self.Sleeping then
			self.WakeRequested = true
		end
		other:StartTouch(self)
	elseif other:IsPlayer() and IsLivePlayer(other) and not other:GetNWBool("ispikmin") then
		if self.Sleeping then
			self.WakeRequested = true
		end
	end
end

function ENT:OnKilled()
	if self.Dying then return end
	self.Dying = true
	self.Sleeping = false
	self.PikIgnore = true
	self:SetNWBool("PikminBossDefeated", true)
	self:SetNWBool("PikminBossActive", false)
	self:SetHealth(0)
	self:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	self.loco:SetDesiredSpeed(0)

	for _, pikmin in ipairs(self:GetAttackers()) do
		pikmin:Drop()
	end
	self:SetNWInt("PikminBossStuck", 0)

	self:Transit("dead")

	-- fallback timer in case Think stops before the death anim finishes
	timer.Create("pikmin_empress_bulblax_death_end_" .. self:EntIndex(), 6, 1, function()
		if IsValid(self) then self:FinishDeath() end
	end)
end

function ENT:FinishDeath()
	if self.DeathFinished then return end
	self.DeathFinished = true
	self:StopLoopCue()

	-- spawn the carry prop aligned with where her head ends up in the death anim
	local carcass = ents.Create("prop_physics")
	if IsValid(carcass) then
		carcass:SetModel(self.CarcassModel or self:GetModel())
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
	timer.Remove("pikmin_empress_bulblax_death_end_" .. self:EntIndex())
	self:StopLoopCue()
	self:SetNWBool("PikminBossActive", false)

	for _, pikmin in ipairs(self:GetAttackers()) do
		local pos = pikmin:GetPos()
		pikmin:SetLatchedNonSolid(false)
		pikmin:SetParent(nil)
		pikmin:SetPos(pos + Vector(0, 0, 8))
		pikmin.AttackTarget = nil
		pikmin.Attacking = false
	end
end
