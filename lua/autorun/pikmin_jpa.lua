-- Pikmin 2 particle runtime: plays converted JPA emitters from lua/pikmin_fx/<set>.lua
-- using sprites in materials/effects/pikmin/jpa/.
--
-- Client API:
--   local em = PikminJPA.Create(set, id, pos, opts)   opts: scale, ent, attachment (name or id),
--                                                     offset (local Vector), dir (Vector, emitter up)
--   PikminJPA.CreateSet(set, {ids}, pos, opts)        -> list of emitters
--   em:Stop()   stop creating particles (existing ones live out their life)
--   em:Kill()   remove now
-- Server: PikminJPA.Play(set, {ids}, pos, scale, dir, maxFrame)  broadcasts a one-shot to nearby clients
--   (dir: optional GMod Vector for emitter up; maxFrame: optional emission length in 30 Hz frames).

PikminJPA = PikminJPA or {}

if SERVER then
	AddCSLuaFile()
	for _, f in ipairs(file.Find("pikmin_fx/*.lua", "LUA")) do
		AddCSLuaFile("pikmin_fx/" .. f)
	end
	util.AddNetworkString("PikminJPA")
	function PikminJPA.Play(set, ids, pos, scale, dir, maxFrame)
		net.Start("PikminJPA")
		net.WriteString(set)
		net.WriteUInt(#ids, 6)
		for _, id in ipairs(ids) do net.WriteUInt(id, 16) end
		net.WriteVector(pos)
		net.WriteFloat(scale or 1)
		net.WriteBool(dir ~= nil)
		if dir then net.WriteNormal(dir) end
		net.WriteUInt(maxFrame or 0, 16)
		net.SendPVS(pos)
	end
	return
end

local UNIT = 2          -- game units -> addon model units
local FPS = 30          -- JPA ticks once per 30 Hz game frame
local TAU = math.pi * 2
local MAX_PARTICLES = 3000

local sets = {}
local emitters = {}
local particleCount = 0

local function getSet(name)
	local s = sets[name]
	if s == nil then
		s = include("pikmin_fx/" .. name .. ".lua") or false
		sets[name] = s
	end
	return s or nil
end

-- game (x, y up, z) -> GMod (x, y, z up)
local function G(x, y, z) return Vector(z, x, y) end
local function rnd() return math.random() end
local function r_zp() return math.random() * 2 - 1 end
local function r_zh() return math.random() - 0.5 end

local function normToLengthAdd(dst, v, len)
	local l = v:Length()
	if l > 1e-6 then dst:Add(v * (len / l)) end
end

-- Materials: <tex> (rgb = color/intensity, a = alpha), _inv (1 - rgb), _mask (white)
local mats = {}
local function getMat(tex, suffix, additive)
	local key = tex .. suffix .. (additive and "+" or "")
	local m = mats[key]
	if not m then
		m = CreateMaterial("pikjpa_" .. string.lower(tex) .. suffix .. (additive and "_add" or "_blend"), "UnlitGeneric", {
			["$basetexture"] = "effects/pikmin/jpa/" .. string.lower(tex) .. suffix,
			["$vertexcolor"] = 1,
			["$vertexalpha"] = 1,
			["$translucent"] = additive and 0 or 1,
			["$additive"] = additive and 1 or 0,
			["$nocull"] = 1,
		})
		mats[key] = m
	end
	return m
end

-- TEV color passes: out = d + lerp(a, b, c) where C0 = prm, C1 = env.
local PASSES = {
	[0] = { { "", "white" } },                       -- tex
	[1] = { { "", "prm" } },                         -- prm * tex
	[2] = { { "_inv", "prm" }, { "", "white" } },    -- lerp(prm, 1, tex)
	[3] = { { "_inv", "env" }, { "", "prm" } },      -- lerp(env, prm, tex)
	[4] = { { "_mask", "env" }, { "", "prm" } },     -- env + tex * prm
	[5] = { { "_mask", "prm" } },                    -- prm
}

-- Key curves (KFA1): hermite between keys {time, value, tanIn, tanOut}
local KEY_FIELD = { [0] = "rate", [1] = "volumeSize", [2] = "volumeSweep", [3] = "volumeMinRad",
	[4] = "lifeTime", [6] = "velOmni", [7] = "velAxis", [8] = "velDir", [9] = "spread", [10] = "scale" }

local function evalKeys(keys, t, loop)
	local n = #keys
	if n == 0 then return nil end
	if loop and n > 1 then
		local span = keys[n][1] - keys[1][1]
		if span > 0 then t = keys[1][1] + (t - keys[1][1]) % span end
	end
	if t <= keys[1][1] then return keys[1][2] end
	if t >= keys[n][1] then return keys[n][2] end
	for i = 1, n - 1 do
		local a, b = keys[i], keys[i + 1]
		if t <= b[1] then
			local d = b[1] - a[1]
			local s = d > 0 and (t - a[1]) / d or 0
			local s2, s3 = s * s, s * s * s
			return (2 * s3 - 3 * s2 + 1) * a[2] + (s3 - 2 * s2 + s) * d * a[4]
				+ (-2 * s3 + 3 * s2) * b[2] + (s3 - s2) * d * b[3]
		end
	end
	return keys[n][2]
end

local function colorAt(tbl, maxFrame, calcType, age, time, phase, default)
	if not tbl then return default end
	local idx
	if calcType == 1 then idx = (math.floor(age) + phase) % (maxFrame + 1)
	elseif calcType == 2 then
		local p = (math.floor(age) + phase) % (2 * maxFrame)
		idx = p <= maxFrame and p or 2 * maxFrame - p
	elseif calcType == 3 then idx = (math.floor(time * (maxFrame + 1)) + phase) % (maxFrame + 1)
	elseif calcType == 4 then idx = phase % (maxFrame + 1)
	else idx = math.min(maxFrame, math.floor(age)) end
	-- table entries are keyed colors; lerp between them
	local prev = tbl[1]
	if idx <= prev.frame then return prev.rgba end
	for i = 2, #tbl do
		local e = tbl[i]
		if idx <= e.frame then
			local f = (idx - prev.frame) / math.max(1, e.frame - prev.frame)
			local a, b = prev.rgba, e.rgba
			return { a[1] + (b[1] - a[1]) * f, a[2] + (b[2] - a[2]) * f, a[3] + (b[3] - a[3]) * f, a[4] + (b[4] - a[4]) * f }
		end
		prev = e
	end
	return prev.rgba
end

local EM = {}
EM.__index = EM

function EM:Stop() self.stopped = true end
function EM:Kill() self.dead = true end
function EM:IsAlive() return not self.dead end

function EM:Param(field)
	local k = self.keyed[field]
	if k then return evalKeys(k.keys, self.frame, k.loop) end
	if field == "scale" then return 1 end
	return self.def.dynamics[field]
end

function EM:Center()
	return self.center
end

function EM:UpdateFollow()
	local ent = self.ent
	if ent == nil then return true end
	if not IsValid(ent) then return false end
	local pos, ang
	if self.attachment then
		local att = ent:GetAttachment(self.attachment)
		if att then pos, ang = att.Pos, att.Ang end
	end
	if not pos then pos, ang = ent:GetPos(), ent:GetAngles() end
	if self.offset then pos = LocalToWorld(self.offset, angle_zero, pos, ang) end
	self.center = pos
	return true
end

-- returns local position and omni / axis direction vectors in game axes
function EM:Volume(dyn, volumeSize, sweep, minRad)
	local vol = dyn.volume
	local fixedInterval = bit.band(dyn.flags, 2) ~= 0
	local fixedDensity = bit.band(dyn.flags, 1) ~= 0
	if vol == "Point" then
		local o = Vector(r_zh(), r_zh(), r_zh())
		return Vector(0, 0, 0), o, Vector(o.x, 0, o.z)
	elseif vol == "Sphere" then
		local angle, x
		if fixedInterval then
			local w = self.work
			angle = math.pi
			if w.angleMax > 1 then angle = angle + sweep * (w.angleCount / (w.angleMax - 1)) * TAU end
			x = math.pi * 0.5 + (w.xCount / math.max(1, dyn.divNumber - 1)) * math.pi
			w.angleCount = w.angleCount + 1
			if w.angleCount == w.angleMax then
				w.angleCount = 0
				w.xCount = w.xCount + 1
				if w.xCount * 2 < dyn.divNumber then
					w.angleMax = (w.angleMax ~= 1) and w.angleMax + 4 or w.angleMax + 3
				else
					w.angleMax = (w.angleMax ~= 4) and w.angleMax - 4 or 1
				end
			end
		else
			angle = sweep * r_zh() * TAU
			x = rnd() * math.pi
		end
		local dist = rnd()
		if fixedDensity then dist = 1 - dist ^ 3 end
		local size = volumeSize * Lerp(dist, minRad, 1)
		local p = Vector(size * math.cos(x) * math.sin(angle), size * math.sin(x), size * math.cos(x) * math.cos(angle))
		return p, p, Vector(p.x, 0, p.z)
	elseif vol == "Circle" then
		local angle
		if fixedInterval then
			local w = self.work
			local idx = w.emitIdx
			w.emitIdx = idx + 1
			angle = sweep * (idx / math.max(1, w.emitCount) - 0.5) * TAU
		else
			angle = sweep * r_zh() * TAU
		end
		local dist = rnd()
		if fixedDensity then dist = 1 - dist * dist end
		local size = volumeSize * Lerp(dist, minRad, 1)
		local p = Vector(size * math.sin(angle), 0, size * math.cos(angle))
		return p, p, Vector(p.x, 0, p.z)
	elseif vol == "Cylinder" then
		local dist = rnd()
		if fixedDensity then dist = 1 - dist * dist end
		local size = volumeSize * Lerp(dist, minRad, 1)
		local angle = sweep * r_zh() * TAU
		local p = Vector(size * math.sin(angle), volumeSize * r_zp(), size * math.cos(angle))
		return p, p, Vector(p.x, 0, p.z)
	elseif vol == "Line" then
		local p = Vector(0, 0, volumeSize * r_zh())
		return p, p, Vector(0, 0, p.z)
	else -- Cube / Torus (approximated as a cube)
		local p = Vector(r_zh() * volumeSize, r_zh() * volumeSize, r_zh() * volumeSize)
		return p, p, Vector(p.x, 0, p.z)
	end
end

function EM:CreateParticle()
	if particleCount >= MAX_PARTICLES then return end
	local def, dyn, esp, bsp = self.def, self.def.dynamics, self.def.extraShape, self.def.baseShape
	local vpos, omni, axis = self:Volume(dyn, self:Param("volumeSize"), self:Param("volumeSweep"), self:Param("volumeMinRad"))
	local scale = self.scale * self:Param("scale")
	local p = {
		age = self.birthAge or 0,
		life = math.max(1, self:Param("lifeTime") * (1 - rnd() * dyn.lifeTimeRndm)),
		local_ = vpos * scale,
		baseVel = Vector(0, 0, 0),
		fieldAccel = Vector(0, 0, 0),
		airResist = math.min(dyn.airResist, 1),
		moment = 1 - dyn.momentRndm * rnd(),
		anmRandom = math.floor(rnd() * bsp.anmRndm) % 256,
		scaleOut = 1,
		rot = 0, rotSpeed = 0,
		scale = scale,
	}
	local vo, va, vd, vr = self:Param("velOmni"), self:Param("velAxis"), self:Param("velDir"), dyn.velRndm
	if vo ~= 0 then normToLengthAdd(p.baseVel, omni, vo) end
	if va ~= 0 then normToLengthAdd(p.baseVel, axis, va) end
	if vd ~= 0 then
		-- emitter direction tilted by a random spread cone
		local spread = self:Param("spread")
		local tilt = spread * r_zp() * math.pi
		local spin = rnd() * math.pi * 2
		local d = self.gameDir
		local perp = math.abs(d.y) < 0.99 and d:Cross(Vector(0, 1, 0)) or d:Cross(Vector(1, 0, 0))
		perp:Normalize()
		local perp2 = d:Cross(perp)
		local off = perp * math.cos(spin) + perp2 * math.sin(spin)
		p.baseVel:Add((d * math.cos(tilt) + off * math.sin(tilt)) * vd)
	end
	if vr ~= 0 then p.baseVel:Add(Vector(r_zh(), r_zh(), r_zh()) * vr) end
	p.baseVel:Mul((1 + r_zp() * dyn.velRatio) * scale)
	if esp then
		if esp.scaleEnabled then p.scaleOut = 1 + esp.scaleOutRandom * r_zp() end
		if esp.rotateEnabled then
			p.rot = esp.rotateAngle + (rnd() - 0.5) * esp.rotateAngleRandom
			p.rotSpeed = esp.rotateSpeed * (1 + esp.rotateSpeedRandom * r_zp())
			if r_zp() >= esp.rotateDirection then p.rotSpeed = -p.rotSpeed end
		end
	end
	p.pos = self:ToWorld(p.local_)
	self.particles[#self.particles + 1] = p
	particleCount = particleCount + 1
	return p
end

function EM:ToWorld(gameLocal)
	return self.center + G(gameLocal.x, gameLocal.y, gameLocal.z) * UNIT
end

function EM:Emit()
	local dyn = self.def.dynamics
	if bit.band(dyn.flags, 2) ~= 0 then
		local n = dyn.volume == "Sphere" and (dyn.divNumber * dyn.divNumber * 4 + 2) or dyn.divNumber
		self.work.emitIdx, self.work.emitCount = 0, n
		for _ = 1, n do self:CreateParticle() end
	else
		self.emitCount = self.emitCount + self:Param("rate") * (1 + dyn.rateRndm * r_zp())
		if self.first and self:Param("rate") ~= 0 and self.emitCount < 1 then self.emitCount = 1 end
		while self.emitCount >= 1 do
			self:CreateParticle()
			self.emitCount = self.emitCount - 1
		end
	end
	self.first = false
end

local function fieldVec(field, p, em)
	local t = field.type
	if t == "Gravity" then
		local d = field.dir
		return Vector(d[1], d[2], d[3]) * field.param[1]
	elseif t == "Spin" then
		-- rotate the local position about the field axis (y in game space) by param1 radians
		local a = field.param[1]
		local l = p.local_
		local c, s = math.cos(a), math.sin(a)
		return Vector(l.x * c + l.z * s - l.x, 0, -l.x * s + l.z * c - l.z)
	elseif t == "Drag" then
		return nil
	end
	return nil
end

function EM:StepParticle(p, df)
	local def = self.def
	p.age = p.age + df
	if p.age >= p.life + 1e-4 then return false end -- small tolerance for frame accumulation drift
	p.time = p.age / p.life
	local fieldVel = Vector(0, 0, 0)
	for _, f in ipairs(def.fields) do
		local v = fieldVec(f, p, self)
		if v then
			if f.addType == 0 then p.fieldAccel:Add(v * df)
			elseif f.addType == 1 then p.baseVel:Add(v * df)
			else fieldVel:Add(v * df) end
		end
	end
	p.baseVel:Mul(p.airResist ^ df)
	local vel = (p.baseVel + p.fieldAccel + fieldVel) * p.moment
	p.local_:Add(vel * df)
	p.vel = vel
	if bit.band(def.dynamics.flags, 8) ~= 0 or self.ent == nil then
		p.pos = self:ToWorld(p.local_)
	else
		p.pos = (p.pos or self:ToWorld(p.local_)) + G(vel.x, vel.y, vel.z) * (UNIT * df)
	end
	p.rot = p.rot + p.rotSpeed * df
	return true
end

function EM:Think(df)
	if self.dead then return false end
	if not self:UpdateFollow() then self.stopped = true end
	local dyn = self.def.dynamics
	if self.frame >= dyn.startFrame and not self.stopped then
		local maxF = self.maxFrame or dyn.maxFrame
		local f0 = math.floor(self.frame)
		local f1 = math.floor(self.frame + df)
		if self.first then f0 = f0 - 1 end
		for f = f0 + 1, f1 do
			if maxF > 0 and f >= maxF then self.stopped = true break end
			-- offset birthAge so a 1-frame particle survives until the next frame even at high FPS
			self.birthAge = self.frame - f
			if (dyn.rateStep or 0) == 0 or f % (dyn.rateStep + 1) == 0 then self:Emit() end
		end
	end
	self.frame = self.frame + df
	local ps = self.particles
	local j = 0
	for i = 1, #ps do
		local p = ps[i]
		if self:StepParticle(p, df) then
			j = j + 1
			ps[j] = p
			if self.def.childShape and not self.waterDrop then self:Children(p, df) end
		else
			particleCount = particleCount - 1
		end
	end
	for i = j + 1, #ps do ps[i] = nil end
	local kids = self.children
	if kids then
		local k = 0
		for i = 1, #kids do
			local c = kids[i]
			c.age = c.age + df
			if c.age < c.life then
				c.vel.y = c.vel.y - c.gravity * df
				c.pos = c.pos + G(c.vel.x, c.vel.y, c.vel.z) * (UNIT * df)
				k = k + 1
				kids[k] = c
			else
				particleCount = particleCount - 1
			end
		end
		for i = k + 1, #kids do kids[i] = nil end
	end
	if self.stopped and #ps == 0 and (not kids or #kids == 0) then return false end
	return true
end

-- SSP1 child particles: spawned every `step` frames once the parent passes `timing`
function EM:Children(p, df)
	local c = self.def.childShape
	if p.time < c.timing then return end
	local step = math.max(1, c.step)
	if math.floor(p.age / step) == math.floor((p.age - df) / step) and p.age > df then return end
	self.children = self.children or {}
	for _ = 1, c.rate do
		if particleCount >= MAX_PARTICLES then return end
		local v = (p.vel or Vector(0, 0, 0)) * c.velInfRate + Vector(r_zh(), r_zh(), r_zh()) * (c.baseVel * (1 + c.baseVelRndm * r_zp()))
		local pos = p.pos
		if c.posRndm ~= 0 then pos = pos + G(r_zh(), r_zh(), r_zh()) * (c.posRndm * UNIT * p.scale) end
		self.children[#self.children + 1] = {
			age = 0, life = math.max(1, c.life), pos = pos, vel = v, gravity = c.gravity,
			parentScale = c.inheritScale_ and p.lastScale or 1, scale = p.scale,
			prm = c.inheritRGB_ and p.lastPrm or c.colorPrm, env = c.colorEnv,
			alpha = c.inheritAlpha_ and (p.lastAlpha or 1) * c.inheritAlpha or 1,
		}
		particleCount = particleCount + 1
	end
end

-- Drawing
local function toColor(c, a)
	return Color(math.Clamp(c[1], 0, 255), math.Clamp(c[2], 0, 255), math.Clamp(c[3], 0, 255), math.Clamp(a * 255, 0, 255))
end

local UP = Vector(0, 0, 1)
local WHITE = { 255, 255, 255, 255 }

local function drawQuad(mat, pos, normal, w, h, col, rot)
	render.SetMaterial(mat)
	render.DrawQuadEasy(pos, normal, w, h, col, rot)
end

-- Grab a screen snapshot once per view when a distortion particle is drawn.
local refractReady = false
local function rippleMaterial(name)
	if not render.UpdateRefractTexture then return end
	local enabled = GetConVar("mat_refractenable")
	if enabled and not enabled:GetBool() then return end
	local mat = mats[name]
	if not mat then
		mat = CreateMaterial("pikjpa_" .. name, "Refract", {
			["$normalmap"] = "effects/pikmin/jpa/" .. name,
			["$refractamount"] = 0.01,
			["$refracttint"] = "[1 1 1]",
			["$translucent"] = 1,
			["$nocull"] = 1,
		})
		mats[name] = mat
	end
	if mat:IsError() then return end
	if not refractReady then
		render.UpdateRefractTexture()
		refractReady = true
	end
	return mat
end

local function scaleFade(esp, t, inValue, rate)
	if t < esp.scaleInTiming then
		return (1 - inValue) / math.max(esp.scaleInTiming, 1e-4) * t + inValue
	elseif t > esp.scaleOutTiming then
		return (t - esp.scaleOutTiming) * ((rate - 1) / math.max(1 - esp.scaleOutTiming, 1e-4)) + 1
	end
	return 1
end

local function alphaFade(esp, t)
	if t < esp.alphaInTiming then
		return esp.alphaInValue + t * (esp.alphaBaseValue - esp.alphaInValue) / math.max(esp.alphaInTiming, 1e-4)
	elseif t > esp.alphaOutTiming then
		return esp.alphaBaseValue + (t - esp.alphaOutTiming) * (esp.alphaOutValue - esp.alphaBaseValue) / math.max(1 - esp.alphaOutTiming, 1e-4)
	end
	return esp.alphaBaseValue
end

-- Pin stationary glow to the bone pose for this render frame even if the model detaches or teleports.
function EM:PinToDraw(pos)
	self.drawFrame = pos and FrameNumber() or nil
	if not pos then return end
	self.center = pos
	for _,p in ipairs(self.particles) do p.pos = pos end
end

function EM:Draw(eye)
	if self.dead then return end
	if self.pinToDraw and (self.drawFrame ~= FrameNumber() or not IsValid(self.ent)) then return end
	local def = self.def
	local bsp, esp = def.baseShape, def.extraShape
	local tex = def.textures[(bsp.texIdx or 0) + 1] or def.textures[1]
	if not tex then return end
	-- Fallback for screen-distortion particles: draw a translucent droplet with its glint.
	if self.waterDrop then tex = "IP2_mizutama1_ia" end
	local additive = bsp.blendMode == 1113 or bit.band(bit.rshift(bsp.blendMode, 6), 0xF) == 1
	local passes = PASSES[bsp.colorInSelect] or PASSES[1]
	local shape = bsp.shape
	local baseW = 25 * bsp.baseSize[1] * UNIT
	local baseH = 25 * bsp.baseSize[2] * UNIT
	local stripe = shape == "Stripe" or shape == "StripeCross"
	local ps = self.particles
	if stripe then
		-- Need at least two trail points to draw a segment.
		if #ps < 2 then return end
		local p0 = ps[1]
		local prm = colorAt(bsp.colorPrmAnim, bsp.colorAnimMaxFrame, bsp.colorCalcIdxType, p0.age, p0.time or 0, 0, bsp.colorPrm)
		local env = colorAt(bsp.colorEnvAnim, bsp.colorAnimMaxFrame, bsp.colorCalcIdxType, p0.age, p0.time or 0, 0, bsp.colorEnv)
		local alpha = (prm[4] / 255) * (esp and esp.alphaEnabled and alphaFade(esp, p0.time or 0) or 1)
		for _, pass in ipairs(passes) do
			local src = pass[2] == "prm" and prm or pass[2] == "env" and env or WHITE
			render.SetMaterial(getMat(tex, pass[1], additive))
			render.StartBeam(#ps)
			for i, p in ipairs(ps) do
				local sc = p.scale * p.scaleOut * (esp and esp.scaleEnabled and scaleFade(esp, p.time or 0, esp.scaleInValueX, esp.scaleOutValueX) or 1)
				render.AddBeam(p.pos, baseW * 2 * sc, (i - 1) / (#ps - 1), toColor(src, alpha))
			end
			render.EndBeam()
		end
		return
	end
	for _, p in ipairs(ps) do
		local t = p.time or 0
		local phase = bit.band(p.anmRandom, bsp.colorLoopOfstMask or 0)
		local prm = colorAt(bsp.colorPrmAnim, bsp.colorAnimMaxFrame, bsp.colorCalcIdxType, p.age, t, phase, bsp.colorPrm)
		local env = colorAt(bsp.colorEnvAnim, bsp.colorAnimMaxFrame, bsp.colorCalcIdxType, p.age, t, phase, bsp.colorEnv)
		local sx, sy = p.scaleOut, p.scaleOut
		local alpha = prm[4] / 255
		if esp then
			if esp.scaleEnabled then
				sx = p.scaleOut * scaleFade(esp, t, esp.scaleInValueX, esp.scaleOutValueX)
				sy = esp.diffXY and p.scaleOut * scaleFade(esp, t, esp.scaleInValueY, esp.scaleOutValueY) or sx
			end
			if esp.alphaEnabled then alpha = alpha * alphaFade(esp, t) end
		end
		p.lastScale, p.lastPrm, p.lastAlpha = sx, prm, alpha
		if alpha > 0.004 then
			local w, h = baseW * sx * p.scale, baseH * sy * p.scale
			local toEye = eye - p.pos
			toEye:Normalize()
			if def.normalMap then
				local mat = rippleMaterial(def.normalMap)
				if mat then
					mat:SetFloat("$refractamount", 0.016 * alpha)
					drawQuad(mat, p.pos, toEye, 2 * w, 2 * h, toColor(WHITE, 1), p.rot)
				else
					drawQuad(getMat(tex, "", true), p.pos, toEye, 2 * w, 2 * h, toColor(WHITE, alpha * 0.12), p.rot)
				end
			elseif self.spicyCloud then
				-- Rotate ground-plane smoke using the baked soft-masked cloud texture.
				local pos = p.pos + UP * (def.dynamics.trans[2] * UNIT * self.scale)
				drawQuad(getMat("IP2_spicy_cloud", "", false), pos, UP, 2 * w, 2 * h, toColor(WHITE, alpha), p.rot)
			elseif self.waterDrop then
				drawQuad(getMat(tex, "", false), p.pos, toEye, 2 * w, 2 * h, toColor(prm, alpha * 0.38), p.rot)
				local c = def.childShape
				local glint = def.textures[c.texIdx + 1]
				drawQuad(getMat(glint, "", true), p.pos, toEye, 2 * w * c.inheritScale, 2 * h * c.inheritScale,
					toColor(c.colorPrm, alpha * c.inheritAlpha), p.rot)
			elseif shape == "Direction" or shape == "DirectionCross" or shape == "DirBillboard" then
				local d
				local dt = bsp.dirType
				if dt == 1 or dt == 2 then
					d = p.pos - self.center
					if dt == 2 then d = -d end
				elseif dt == 3 then
					d = G(self.gameDir.x, self.gameDir.y, self.gameDir.z)
				else
					local v = p.vel or Vector(0, 0, 1)
					d = G(v.x, v.y, v.z)
				end
				if d:LengthSqr() < 1e-6 then d = Vector(0, 0, 1) end
				d:Normalize()
				local pivot = esp and esp.pivot and esp.pivot[2] or 1
				local a, b
				if pivot == 0 then a, b = p.pos - d * (2 * h), p.pos
				elseif pivot == 2 then a, b = p.pos, p.pos + d * (2 * h)
				else a, b = p.pos - d * h, p.pos + d * h end
				for _, pass in ipairs(passes) do
					local src = pass[2] == "prm" and prm or pass[2] == "env" and env or WHITE
					render.SetMaterial(getMat(tex, pass[1], additive))
					render.DrawBeam(a, b, 2 * w, 0, 1, toColor(src, alpha))
				end
			else
				for _, pass in ipairs(passes) do
					local src = pass[2] == "prm" and prm or pass[2] == "env" and env or WHITE
					drawQuad(getMat(tex, pass[1], additive), p.pos, toEye, 2 * w, 2 * h, toColor(src, alpha), p.rot)
				end
			end
		end
	end
	-- children
	local c = def.childShape
	if c and self.children then
		local ctex = def.textures[(c.texIdx or 0) + 1] or tex
		for _, k in ipairs(self.children) do
			local t = k.age / k.life
			local a = k.alpha * (c.alphaOut and (1 - t) or 1) * (k.prm[4] / 255)
			local s = k.parentScale * (c.inheritScale_ and c.inheritScale or 1) * (c.scaleOut and (1 - t) or 1) * k.scale
			local w, h = baseW * c.globalScale2D[1] * s, baseH * c.globalScale2D[2] * s
			local toEye = eye - k.pos
			toEye:Normalize()
			drawQuad(getMat(ctex, "", additive), k.pos, toEye, 2 * w, 2 * h, toColor(k.prm, a), 0)
		end
	end
end

function PikminJPA.Create(setName, id, pos, opts)
	local set = getSet(setName)
	local def = set and set[id]
	if not def then return nil end
	opts = opts or {}
	local em = setmetatable({
		spicyCloud = setName == "spicy" and id == 0x45,
		waterDrop = setName == "waterwraith" and def.textures[(def.baseShape.texIdx or 0) + 1] == "IP2_dummy",
		def = def, frame = 0, first = true, emitCount = 0, particles = {},
		scale = opts.scale or 1, center = pos or Vector(0, 0, 0),
		ent = opts.ent, offset = opts.offset, maxFrame = opts.maxFrame,
		pinToDraw = opts.pinToDraw,
		work = { angleCount = 0, angleMax = 1, xCount = 0, emitIdx = 0, emitCount = 0 },
		keyed = {},
	}, EM)
	if opts.ent and opts.attachment then
		em.attachment = isnumber(opts.attachment) and opts.attachment or opts.ent:LookupAttachment(opts.attachment)
		if em.attachment and em.attachment <= 0 then em.attachment = nil end
	end
	-- emitter direction in game space (from emitter data or explicit GMod vector)
	local d = def.dynamics.dir
	local gd = Vector(d[1], d[2], d[3])
	if opts.dir then gd = Vector(opts.dir.y, opts.dir.z, opts.dir.x) end
	if gd:LengthSqr() < 1e-9 then gd = Vector(0, 1, 0) end
	gd:Normalize()
	em.gameDir = gd
	for _, k in ipairs(def.keys or {}) do
		local field = KEY_FIELD[k.type]
		if field then em.keyed[field] = { keys = k.keys, loop = k.loop } end
	end
	em:UpdateFollow()
	emitters[#emitters + 1] = em
	return em
end

function PikminJPA.CreateSet(setName, ids, pos, opts)
	local out = {}
	for _, id in ipairs(ids) do
		local em = PikminJPA.Create(setName, id, pos, opts)
		if em then out[#out + 1] = em end
	end
	return out
end

net.Receive("PikminJPA", function()
	local set = net.ReadString()
	local n = net.ReadUInt(6)
	local ids = {}
	for i = 1, n do ids[i] = net.ReadUInt(16) end
	local pos = net.ReadVector()
	local scale = net.ReadFloat()
	local dir = net.ReadBool() and net.ReadNormal() or nil
	local maxFrame = net.ReadUInt(16)
	PikminJPA.CreateSet(set, ids, pos, { scale = scale, dir = dir, maxFrame = maxFrame > 0 and maxFrame or nil })
end)

hook.Add("Think", "PikminJPA", function()
	if #emitters == 0 then return end
	local df = math.min(FrameTime() * FPS, 4)
	if df <= 0 then return end
	local j = 0
	for i = 1, #emitters do
		local em = emitters[i]
		if em:Think(df) then
			j = j + 1
			emitters[j] = em
		else
			particleCount = particleCount - #em.particles - (em.children and #em.children or 0)
			em.particles, em.children, em.dead = {}, nil, true
		end
	end
	for i = j + 1, #emitters do emitters[i] = nil end
	if particleCount < 0 then particleCount = 0 end
end)

hook.Add("PostDrawTranslucentRenderables", "PikminJPA", function(depth, skybox, skybox3d)
	if skybox or skybox3d or depth or #emitters == 0 then return end
	refractReady = false
	local eye = EyePos()
	for i = 1, #emitters do
		emitters[i]:Draw(eye)
	end
end)
