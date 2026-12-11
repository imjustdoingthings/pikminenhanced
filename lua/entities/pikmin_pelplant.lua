AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_pelplant"
ENT.Category = "#pikmin"
ENT.SubCategory = "#spawnmenu.category.entities"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.Model = "models/pikmin/enemies/pelplant.mdl"
ENT.LifeGaugeHeight = 230
ENT.PelletSize = 1                               -- 1, 5, 10, or 20
ENT.PelletColor = nil                            -- nil cycles colors; 0 = blue, 1 = red, 2 = yellow

-- pellet color IDs and model skin order (blue, yellow, red)
local PEL_BLUE, PEL_RED, PEL_YELLOW = 0, 1, 2
local PELLET_SKIN = { [PEL_BLUE] = 0, [PEL_YELLOW] = 1, [PEL_RED] = 2 }
local PELLET_MODEL = {
	[1] = "models/pikmin/pellet_1.mdl",
	[5] = "models/pikmin/pellet_5.mdl",
	[10] = "models/pikmin/pellet_10.mdl",
	[20] = "models/pikmin/pellet_20.mdl",
}

local UNIT = 2                                   -- model units per game unit
-- flower head scale when a pellet is attached
local HEAD_SCALE = { [1] = 1, [5] = 2, [10] = 3.5, [20] = 4.8 }
-- neck {thickness, length} scale (bodyjnt1)
local NECK_SCALE = { [1] = { 1, 1 }, [5] = { 1, 1 }, [10] = { 1.5, 0.85 }, [20] = { 2, 0.75 } }
-- pellet offset along the head joint's forward axis
local PELLET_OFFSET = 12 * UNIT

if SERVER then
	AddCSLuaFile("pikmin_pelplant_scales.lua")
end

if CLIENT then
	-- bone scale tracks from the animations (bud, neck, and flower grow by scale)
	local BONE_SCALES = include("pikmin_pelplant_scales.lua") or {}
	local scaleVec = Vector(1, 1, 1)
	local neckScale = Matrix()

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

	function ENT:LookupScaleBone(name)
		local ids = self.ScaleBoneIds
		if not ids then
			ids = {}
			self.ScaleBoneIds = ids
		end
		local id = ids[name]
		if id == nil then
			id = self:LookupBone(name) or false
			ids[name] = id
		end
		return id
	end

	function ENT:ApplyBoneScales()
		local seq = self:GetSequence()
		if seq ~= self.ScaleSeq then
			self.ScaleSeq = seq
			self.ScaleData = BONE_SCALES[self:GetSequenceName(seq)]
		end

		local data = self.ScaleData
		if data then
			local frame = math.Clamp(self:GetCycle(), 0, 1) * (data.frames - 1)
			for bone, keys in pairs(data.bones) do
				local id = self:LookupScaleBone(bone)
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

		-- scale up the flower and thicken/shorten the neck when a larger pellet is attached
		local attached = self:GetNWBool("PelAttached")
		local size = self:GetNWInt("PelSize", 1)
		local headScale = attached and HEAD_SCALE[size] or 1

		local head = self:LookupScaleBone("headjnt")
		if head then
			local m = self:GetBoneMatrix(head)
			if m then
				if headScale ~= 1 then
					scaleVec.x, scaleVec.y, scaleVec.z = headScale, headScale, headScale
					m:Scale(scaleVec)
					self:SetBoneMatrix(head, m)
				end
				self.HeadPos = m:GetTranslation()
				self.HeadFwd = m:GetForward():GetNormalized()
				self.HeadScale = headScale
			end
		end

		local neck = attached and NECK_SCALE[size]
		if neck and (neck[1] ~= 1 or neck[2] ~= 1) then
			local id = self:LookupScaleBone("bodyjnt1")
			local m = id and self:GetBoneMatrix(id)
			if m then
				-- scale horizontal axes by thickness and vertical by length
				neckScale:Identity()
				scaleVec.x, scaleVec.y, scaleVec.z = neck[1], neck[1], neck[2]
				neckScale:Scale(scaleVec)
				local t = m:GetTranslation()
				m = neckScale * m
				m:SetTranslation(t)
				self:SetBoneMatrix(id, m)
			end
		end
	end

	function ENT:Initialize()
		self:AddCallback("BuildBonePositions", function(ent)
			ent:ApplyBoneScales()
		end)
	end

	function ENT:RemovePelletModel()
		if IsValid(self.PelletCS) then self.PelletCS:Remove() end
		self.PelletCS = nil
		self.PelletCSModel = nil
	end

	-- Position the pellet for both drawing and measuring its bounds.
	function ENT:PreparePelletModel()
		if not self:GetNWBool("PelAttached") or not self.HeadPos then
			if self.PelletCS then self:RemovePelletModel() end
			return
		end

		local size = self:GetNWInt("PelSize", 1)
		local path = PELLET_MODEL[size] or PELLET_MODEL[1]
		if not IsValid(self.PelletCS) or self.PelletCSModel ~= path then
			self:RemovePelletModel()
			local cs = ClientsideModel(path, RENDERGROUP_OPAQUE)
			if not IsValid(cs) then return end
			cs:SetNoDraw(true)
			self.PelletCS = cs
			self.PelletCSModel = path
		end

		local cs = self.PelletCS
		local fwd = self.HeadFwd
		cs:SetPos(self.HeadPos + fwd * (PELLET_OFFSET * (self.HeadScale or 1)))
		-- Face the pellet's +Z out of the flower.
		local axis = fwd
		local top = Vector(0, 0, 1)
		if math.abs(axis.z) > 0.97 then top = self:GetForward() end   -- looking straight down the stem
		top = top - axis * top:Dot(axis)
		top:Normalize()
		-- In the idle pose the numeral's top is +X on 1, 5 and 20, and -Y on 10.
		local forward = size == 10 and axis:Cross(top) or top
		cs:SetAngles(forward:AngleEx(axis))
		cs:SetSkin(PELLET_SKIN[self:GetNWInt("PelColor", PEL_RED)] or 0)
		return cs
	end

	-- Project a bone-local box onto the plant's axes, preserving animated bone scale.
	local function IncludeBox(mins, maxs, transform, boxMin, boxMax)
		local center = transform * ((boxMax + boxMin) * 0.5)
		local half = (boxMax - boxMin) * 0.5
		for i = 1, 3 do
			local extent = math.abs(transform:GetField(i, 1)) * half.x
				+ math.abs(transform:GetField(i, 2)) * half.y
				+ math.abs(transform:GetField(i, 3)) * half.z
			mins[i] = math.min(mins[i], center[i] - extent)
			maxs[i] = math.max(maxs[i], center[i] + extent)
		end
	end

	function ENT:Think()
		-- A plant can grow into view even when its previous bounds are off screen.
		self:SetNextClientThink(CurTime() + 1 / 30)
		if self:IsDormant() then return true end
		local sequence, cycle = self:GetSequence(), self:GetCycle()
		local attached, size = self:GetNWBool("PelAttached"), self:GetNWInt("PelSize", 1)
		if self.BoundsSequence == sequence and self.BoundsCycle == cycle
			and self.BoundsAttached == attached and self.BoundsSize == size then return true end

		self:SetupBones()
		local toLocal = self:GetWorldTransformMatrix():GetInverseTR()
		local mins, maxs = Vector(), Vector()
		local count = self:GetHitBoxCount(0) or 0
		if count == 0 then return true end
		for i = 0, count - 1 do
			local matrix = self:GetBoneMatrix(self:GetHitBoxBone(i, 0))
			if not matrix then return true end
			-- A zero-scaled flower or bud is hidden, regardless of its bone position.
			if not matrix:GetScale():IsZero() then
				IncludeBox(mins, maxs, toLocal * matrix, self:GetHitBoxBounds(i, 0))
			end
		end
		local pellet = self:PreparePelletModel()
		if attached and not IsValid(pellet) then return true end
		if IsValid(pellet) then
			IncludeBox(mins, maxs, toLocal * pellet:GetWorldTransformMatrix(), pellet:GetModelBounds())
		end

		-- Round outward so tiny idle sway doesn't continually rebuild the shadow.
		for i = 1, 3 do
			mins[i] = math.floor(mins[i] / 4) * 4 - 2
			maxs[i] = math.ceil(maxs[i] / 4) * 4 + 2
		end
		if mins ~= self.BoundsMin or maxs ~= self.BoundsMax then
			self:SetRenderBounds(mins, maxs)
			self:MarkShadowAsDirty()
			self.BoundsMin, self.BoundsMax = mins, maxs
		end
		self.BoundsSequence, self.BoundsCycle = sequence, cycle
		self.BoundsAttached, self.BoundsSize = attached, size
		return true
	end

	function ENT:Draw()
		self:DrawModel()
		local pellet = self:PreparePelletModel()
		if IsValid(pellet) then pellet:DrawModel() end
	end

	function ENT:OnRemove()
		self:RemovePelletModel()
	end
	return
end

-- Pikmin 2 Pellet Posy (30 Hz animation timings; grows on timers since there's no Farm)

local MAX_HEALTH = 50
local GROW_SMALL_TO_MID = 90
local GROW_MID_TO_FULL = 60
local COLOR_CHANGE_TIME = 1.5
local HEAD_HIT_RADIUS = 10 * UNIT
local ANIM_FPS = 30
local SOUND_LEVEL = 80
local SOUNDS = {
	damage = "pikmin/enemies/pelplant/damage.wav",
	dead = "pikmin/enemies/pelplant/dead.wav",
	grow0 = "pikmin/enemies/pelplant/grow0.wav",
	grow1 = "pikmin/enemies/pelplant/grow1.wav",
	grow2 = "pikmin/enemies/pelplant/grow2.wav",
}

local ANIMS = {
	wait1 = { seq = "wait1", frames = 30, loop = true },
	wait2 = { seq = "wait2", frames = 30, loop = true },
	wait3 = { seq = "wait3", frames = 30, loop = true },
	grow1 = { seq = "grow1", frames = 30 },
	grow2 = { seq = "grow2", frames = 30 },
	bgrow = { seq = "bgrow", frames = 30 },
	damage = { seq = "damage", frames = 20 },
	dead = { seq = "dead", frames = 20 },
	bdead = { seq = "bdead", frames = 20 },
}
-- sound cues: { frame, sound }
local CUES = {
	grow1 = { { 0, "grow0" } },
	grow2 = { { 0, "grow1" }, { 20, "grow2" } },
	bgrow = { { 0, "grow1" }, { 20, "grow2" } },
	damage = { { 0, "damage" } },
	dead = { { 13, "dead" } },
	bdead = { { 13, "dead" } },
}

-- hull height per growth stage so Pikmin can latch onto the stem/flower
local STAGE_HULL_HEIGHT = {
	[0] = 50,
	[1] = 120,
	[2] = 175,
}
local FULL_HULL_HEIGHT = { [1] = 175, [5] = 185, [10] = 205, [20] = 230 }

ENT.CollisionMins = Vector(-18, -18, 0)
ENT.CollisionMaxs = Vector(18, 18, 50)

local cv_stage = CreateConVar("pikmin_pelplant_stage", "0", FCVAR_ARCHIVE,
	"Growth stage Pellet Posies spawn at (PelplantInitialParam::mInitialState): 0 sprout, 1 bud, 2 flower with pellet")
local cv_speed = CreateConVar("pikmin_pelplant_growth_speed", "1", FCVAR_ARCHIVE,
	"Multiplier on the Pellet Posy growth timers (90 s sprout to bud, 60 s bud to flower)", 0.01, 1000)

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

-- only flowering plants can be damaged; direct hits to the head are instant kills
hook.Add("EntityTakeDamage", "PikminPelplantDamage", function(ent, dmgInfo)
	if not ent.PikminPelplant then return end
	dmgInfo:SetDamageForce(vector_origin)
	if ent.State ~= "wait_big" and ent.State ~= "damage" then
		dmgInfo:SetDamage(0)
		return true
	end
	local inflictor = dmgInfo:GetInflictor()
	local hitPos = (IsValid(inflictor) and inflictor:GetClass() == "pikmin") and inflictor:GetPos() or dmgInfo:GetDamagePosition()
	if ent:IsHeadHit(hitPos) then
		dmgInfo:SetDamage(ent:GetMaxHealth())
	end
end)

function ENT:SpawnFunction(ply, tr, class)
	if not tr.Hit or tr.HitSky then return end

	local plant = ents.Create(class)
	if not IsValid(plant) then return end

	plant:SetPos(tr.HitPos + tr.HitNormal * 2)
	plant:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
	plant:Spawn()
	return plant
end

function ENT:Initialize()
	self:SetModel(self.Model)
	self:SetCollisionBounds(self.CollisionMins, self.CollisionMaxs)
	self:SetCustomCollisionCheck(true)
	self:SetMaxHealth(MAX_HEALTH)
	self:SetHealth(MAX_HEALTH)
	self.loco:SetStepHeight(0)
	self.loco:SetDeathDropHeight(0)

	self.PikminPelplant = true
	self.Size = self.PelletSize or 1
	self.ColorRandom = self.PelletColor == nil
	self.GrowTimer = 0
	self.ColorTimer = 0
	self.LastThink = CurTime()
	self.Growing = true
	self.FarmPow = 0

	-- snap to the floor
	local pos = self:GetPos()
	local floor = util.TraceLine({
		start = pos + Vector(0, 0, 32),
		endpos = pos - Vector(0, 0, 128),
		filter = self,
		mask = MASK_NPCSOLID_BRUSHONLY,
	})
	if floor.Hit and not floor.StartSolid then
		pos = floor.HitPos
		self:SetPos(pos)
	end
	self.Home = pos

	self:SetNWInt("PelSize", self.Size)
	self:SetNWInt("PelColor", PEL_RED)
	self:SetNWBool("PelAttached", false)

	-- initial growth stage
	local stage = math.Clamp(math.floor(cv_stage:GetInt()), 0, 2)
	if stage == 0 then
		self:Transit("wait_small")
	elseif stage == 1 then
		self:Transit("wait_middle")
	else
		self:AttachPellet()
		self:Transit("wait_big")
	end
end

-- Animator (frame-driven so loop ranges and cues stay synced)
function ENT:StartMotion(name)
	local def = ANIMS[name]
	self.AnimName = name
	self.AnimDef = def
	self.AnimFrame = 0
	self.AnimEnded = false
	self.AnimCues = CUES[name]

	local seq = self:LookupSequence(def.seq)
	if seq and seq >= 0 then
		self:ResetSequence(seq)
		self:ResetSequenceInfo()
	end
	self:SetPlaybackRate(0)
	self:ApplyAnimCycle()
	self:FireCues(-0.001, 0)
end

function ENT:ApplyAnimCycle()
	local def = self.AnimDef
	if not def then return end
	self:SetCycle(math.Clamp(self.AnimFrame / (def.frames - 1), 0, 1))
end

function ENT:FireCues(from, to)
	local cues = self.AnimCues
	if not cues then return end
	for _, cue in ipairs(cues) do
		if cue[1] > from and cue[1] <= to then
			local path = SOUNDS[cue[2]]
			if path then self:EmitSound(path, SOUND_LEVEL, 100, 1) end
		end
	end
end

-- returns "loop_end" or "end" when the animation hits its last frame
function ENT:AnimStep(dt)
	local def = self.AnimDef
	if not def or self.AnimEnded then return nil end

	local last = def.frames - 1
	local from = self.AnimFrame
	local to = from + dt * ANIM_FPS

	local event
	if to >= last then
		self:FireCues(from, last)
		if def.loop then
			self.AnimFrame = to - last
			self:FireCues(-0.001, self.AnimFrame)
			event = "loop_end"
		else
			self.AnimFrame = last
			self.AnimEnded = true
			event = "end"
		end
	else
		self:FireCues(from, to)
		self.AnimFrame = to
	end

	self:ApplyAnimCycle()
	return event
end

function ENT:BodyUpdate()
	-- cycle is driven manually by AnimStep
end

-- Helpers
function ENT:SetStageHull(height)
	local maxs = Vector(18, 18, height)
	self:SetCollisionBounds(self.CollisionMins, maxs)
end

local function GetHeadScale(self)
	return self:GetNWBool("PelAttached") and HEAD_SCALE[self.Size] or 1
end

function ENT:AttachPellet()
	if self:GetNWBool("PelAttached") then return end
	self:SetNWBool("PelAttached", true)
	-- random plants start on red
	self:SetNWInt("PelColor", self.PelletColor or PEL_RED)
end

-- random plants cycle red -> yellow -> blue while flowering
function ENT:ChangePelletColor(dt)
	if not self:GetNWBool("PelAttached") or not self.ColorRandom then return end
	if self.ColorTimer > COLOR_CHANGE_TIME then
		self:SetNWInt("PelColor", (self:GetNWInt("PelColor", PEL_RED) + 1) % 3)
		self.ColorTimer = 0
		return
	end
	if self.Growing then
		self.ColorTimer = self.ColorTimer + dt
	end
end

-- world position of the pellet inside the flower
function ENT:GetPelletPos()
	local att = self:LookupAttachment("head")
	local data = att and att > 0 and self:GetAttachment(att)
	if not data then return self:GetPos() + Vector(0, 0, 160) end
	return data.Pos + data.Ang:Forward() * (PELLET_OFFSET * GetHeadScale(self))
end

-- sphere check on the flower head tip (hits here kill the plant)
function ENT:IsHeadHit(pos)
	if not pos or pos:IsZero() then return false end
	local att = self:LookupAttachment("bodyeff")
	local data = att and att > 0 and self:GetAttachment(att)
	if not data then return false end
	local radius = HEAD_HIT_RADIUS * GetHeadScale(self) + 16
	return data.Pos:DistToSqr(pos) <= radius * radius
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

-- only targetable while flowering
function ENT:SetTargetable(on)
	self.PikIgnore = not on
	self:SetNW2Bool("PikminLifeHidden", not on)
end

-- States
local function MakeWait(stage)
	local anim = { [0] = "wait1", [1] = "wait2", [2] = "wait3" }
	return {
		init = function(self)
			self.Stage = stage
			self.Living = stage == 2
			self:StartMotion(anim[stage])
			if stage == 2 then
				self:SetStageHull(FULL_HULL_HEIGHT[self.Size] or 175)
			else
				self:SetStageHull(STAGE_HULL_HEIGHT[stage])
			end
			self:SetTargetable(stage == 2)
		end,
		exec = function(self, dt, event)
			if self.Growing then
				self.GrowTimer = self.GrowTimer + dt
			end

			if event == "loop_end" or event == "end" then
				local maxGrow = (stage == 0 and GROW_SMALL_TO_MID or GROW_MID_TO_FULL) / cv_speed:GetFloat()
				if self.GrowTimer > maxGrow or self.FarmPow > 0 then
					self.GrowTimer = 0
					if stage == 0 then
						self:Transit("grow_small_mid")
					elseif stage == 1 then
						self:Transit("grow_mid_full")
					end
				end
			else
				self:ChangePelletColor(dt)
				if self.Injured then
					self.Injured = false
					if stage == 2 then
						if self:Health() <= 0 then
							self:Transit("dead")
						else
							self:Transit("damage")
						end
					end
				end
			end
		end,
	}
end

local function MakeGrow(anim, nextState)
	return {
		init = function(self)
			self:SetTargetable(false)
			if anim == "grow2" then
				self:AttachPellet()
				self:SetStageHull(FULL_HULL_HEIGHT[self.Size] or 175)
				if self.Size == 10 or self.Size == 20 then
					self:StartMotion("bgrow")
					return
				end
			end
			self:StartMotion(anim)
		end,
		exec = function(self, dt, event)
			if event == "end" or event == "loop_end" then
				self:Transit(nextState)
			end
		end,
	}
end

local STATES = {
	wait_small = MakeWait(0),
	wait_middle = MakeWait(1),
	wait_big = MakeWait(2),
	grow_small_mid = MakeGrow("grow1", "wait_middle"),
	grow_mid_full = MakeGrow("grow2", "wait_big"),

	-- flinch and return to previous state
	damage = {
		init = function(self)
			self:StartMotion("damage")
		end,
		exec = function(self, dt, event)
			if event == "end" then
				self:Transit(self.PrevState or "wait_big")
			end
			self:ChangePelletColor(dt)
		end,
	},

	-- collapse and drop the pellet when the death animation finishes
	dead = {
		init = function(self)
			self:StartMotion((self.Size == 10 or self.Size == 20) and "bdead" or "dead")
			self.PikIgnore = true
			self:SetNW2Bool("PikminLifeHidden", true)
			self:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
			for _, pikmin in ipairs(self:GetAttackers()) do
				pikmin:Drop()
			end
		end,
		exec = function(self, dt, event)
			if event == "end" then
				self:ReleasePellet()
			end
		end,
	},
}

function ENT:Transit(name)
	if self.State == "dead" then return end
	local old = STATES[self.State]
	if old and old.cleanup then
		old.cleanup(self)
	end
	self.PrevState = self.State
	self.State = name
	STATES[name].init(self)
end

-- spawn the carryable pellet prop when the flower drops it
function ENT:ReleasePellet()
	if self.Released then return end
	self.Released = true

	local pellet
	if self:GetNWBool("PelAttached") then
		pellet = ents.Create("prop_physics")
		if IsValid(pellet) then
			pellet:SetModel(PELLET_MODEL[self.Size] or PELLET_MODEL[1])
			pellet:SetPos(self:GetPelletPos())
			pellet:SetAngles(Angle(math.random(-15, 15), math.random(-90, 90), math.random(-15, 15)))
			pellet:SetSkin(PELLET_SKIN[self:GetNWInt("PelColor", PEL_RED)] or 0)
			pellet:Spawn()
			pellet:Activate()
			pellet:EmitSound("pikmin/discover.wav")
			TransferUndoAndCleanup(self, pellet)
		end
	end
	self:SetNWBool("PelAttached", false)
	self:Remove()
end

-- Think
function ENT:Think()
	local now = CurTime()
	local dt = math.Clamp(now - (self.LastThink or now), 0, 0.1)
	self.LastThink = now

	-- rooted in place so nothing pushes it around
	self.loco:SetVelocity(vector_origin)
	if self.Home and self:GetPos():DistToSqr(self.Home) > 1 then
		self:SetPos(self.Home)
	end

	local state = STATES[self.State]
	if state then
		local event = self:AnimStep(dt)
		state.exec(self, dt, event)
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

-- flowering plants flinch or die on the next wait tick after taking damage
function ENT:OnInjured(dmgInfo)
	if self.State ~= "dead" then self.Injured = true end
end

function ENT:OnKilled()
	-- death anim is triggered from wait state; don't remove immediately
	if self.State ~= "dead" then self.Injured = true end
end

function ENT:OnContact(other)
	if self.State ~= "wait_big" and self.State ~= "damage" then return end
	if not IsValid(other) or other:GetClass() ~= "pikmin" or other.Dead then return end
	other:StartTouch(self)
	-- a Pikmin latching directly onto the flower head kills the plant immediately
	if other.Attacking and other.AttackTarget == self and self:IsHeadHit(other:GetPos()) then
		self:SetHealth(0)
		self.Injured = true
	end
end

function ENT:OnRemove()
	for _, pikmin in ipairs(self:GetAttackers()) do
		local pos = pikmin:GetPos()
		pikmin:SetLatchedNonSolid(false)
		pikmin:SetParent(nil)
		pikmin:SetPos(pos + Vector(0, 0, 8))
		pikmin.AttackTarget = nil
		pikmin.Attacking = false
	end
end
