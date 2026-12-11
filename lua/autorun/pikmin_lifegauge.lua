-- Pikmin 2 style enemy health wheel
-- Server networks each enemy's health ratio; client draws a camera-facing pie wheel above it
-- that steps down smoothly and turns yellow under 50% and red under 20%.

local NW_RATIO = "PikminLifeRatio"

if SERVER then
	AddCSLuaFile()

	local function UpdateRatio(ent)
		if not IsValid(ent) or not ent.PikminEnemy then return end
		local maxHealth = ent:GetMaxHealth()
		if maxHealth <= 0 then return end
		local ratio = math.Clamp(ent:Health() / maxHealth, 0, 1)
		if ent.Dying then ratio = 0 end
		ent:SetNW2Float(NW_RATIO, ratio)
	end

	hook.Add("PostEntityTakeDamage", "PikminLifeGauge", function(ent)
		UpdateRatio(ent)
	end)

	return
end

local cv_lifegauge = CreateClientConVar("pik_lifegauge", "1", true, false, "Show Pikmin 2 style health wheels above damaged enemies.", 0, 1)

local MAX_SEGMENTS = 32
local RED_RATIO = 0.2
local YELLOW_RATIO = 0.5
local COLOR_RED = Color(255, 0, 0)
local COLOR_YELLOW = Color(255, 255, 0)
local COLOR_GREEN = Color(0, 255, 0)
local COLOR_RIM = Color(0, 0, 0, 255)
local COLOR_BACK = Color(0, 0, 0, 119)

local WORLD_RADIUS = 10 * 1.7
local RIM_OUTER = 1.13                   -- outer rim relative to pie radius
local RIM_INNER = 0.98
local MIN_SCREEN_RADIUS = 9
local MAX_SCREEN_RADIUS = 30
local MAX_DRAW_DIST = 3000
local CIRCLE_STEPS = 48

-- segment edges start at the top and run counter-clockwise on screen
local SEG_COS, SEG_SIN = {}, {}
for i = 0, MAX_SEGMENTS do
	local a = -math.pi * 0.5 - math.pi * 2 * i / MAX_SEGMENTS
	SEG_COS[i], SEG_SIN[i] = math.cos(a), math.sin(a)
end
local CIRCLE_COS, CIRCLE_SIN = {}, {}
for i = 1, CIRCLE_STEPS do
	local a = math.pi * 2 * (i - 1) / CIRCLE_STEPS
	CIRCLE_COS[i], CIRCLE_SIN[i] = math.cos(a), math.sin(a)
end

local circlePoly = {}
for i = 1, CIRCLE_STEPS do circlePoly[i] = { x = 0, y = 0 } end
local triPoly = { { x = 0, y = 0 }, { x = 0, y = 0 }, { x = 0, y = 0 } }

local function DrawCircle(x, y, r, col)
	for i = 1, CIRCLE_STEPS do
		local p = circlePoly[i]
		p.x, p.y = x + CIRCLE_COS[i] * r, y + CIRCLE_SIN[i] * r
	end
	surface.SetDrawColor(col)
	surface.DrawPoly(circlePoly)
end

local quadPoly = { { x = 0, y = 0 }, { x = 0, y = 0 }, { x = 0, y = 0 }, { x = 0, y = 0 } }

local function DrawRing(x, y, inner, outer, col)
	surface.SetDrawColor(col)
	local p1, p2, p3, p4 = quadPoly[1], quadPoly[2], quadPoly[3], quadPoly[4]
	for i = 1, CIRCLE_STEPS do
		local j = i % CIRCLE_STEPS + 1
		-- clockwise winding for DrawPoly (y points down on screen)
		p1.x, p1.y = x + CIRCLE_COS[i] * outer, y + CIRCLE_SIN[i] * outer
		p2.x, p2.y = x + CIRCLE_COS[j] * outer, y + CIRCLE_SIN[j] * outer
		p3.x, p3.y = x + CIRCLE_COS[j] * inner, y + CIRCLE_SIN[j] * inner
		p4.x, p4.y = x + CIRCLE_COS[i] * inner, y + CIRCLE_SIN[i] * inner
		surface.DrawPoly(quadPoly)
	end
end

local function DrawPie(x, y, r, segments, col)
	surface.SetDrawColor(col)
	local c, b, a = triPoly[1], triPoly[2], triPoly[3]
	c.x, c.y = x, y
	for i = 0, segments - 1 do
		-- clockwise winding for DrawPoly: center, segment end, segment start
		b.x, b.y = x + SEG_COS[i + 1] * r, y + SEG_SIN[i + 1] * r
		a.x, a.y = x + SEG_COS[i] * r, y + SEG_SIN[i] * r
		surface.DrawPoly(triPoly)
	end
end

local gauges = setmetatable({}, { __mode = "k" }) -- ent -> { segments, timer }
local enemies = {}
local nextScan = 0

-- step towards the target a few segments at a time, never showing 0 segments while alive
local function UpdateGauge(g, ratio, dt)
	local target = math.Round(MAX_SEGMENTS * ratio)
	if g.segments ~= target then
		local delta = math.abs((target - g.segments) / MAX_SEGMENTS) * (dt * 150)
		if delta < 0.4 then delta = 0.4 end
		g.timer = g.timer + delta
		if g.timer > 1 then
			local steps = math.floor(g.timer)
			if target > g.segments then
				g.segments = math.min(target, g.segments + steps)
			else
				g.segments = math.max(target, g.segments - steps)
			end
			g.timer = g.timer - steps
		end
		if g.segments == 0 and ratio > 0 then g.segments = 1 end
	end
end

local function GaugeColor(ratio)
	if ratio < RED_RATIO then return COLOR_RED end
	if ratio < YELLOW_RATIO then return COLOR_YELLOW end
	return COLOR_GREEN
end

hook.Add("HUDPaint", "PikminLifeGauge", function()
	if not cv_lifegauge:GetBool() then return end

	local now = RealTime()
	if now >= nextScan then
		nextScan = now + 0.5
		enemies = {}
		for _, ent in ents.Iterator() do
			if ent.PikminEnemy then enemies[#enemies + 1] = ent end
		end
	end

	local eye = EyePos()
	local right = EyeAngles():Right()
	local dt = math.min(RealFrameTime(), 0.1)
	local maxDistSqr = MAX_DRAW_DIST * MAX_DRAW_DIST

	draw.NoTexture()
	for i = 1, #enemies do
		local ent = enemies[i]
		if IsValid(ent) and not ent:IsDormant() then
			local ratio = ent:GetNW2Float(NW_RATIO, 1)
			local g = gauges[ent]
			if not g then
				g = { segments = MAX_SEGMENTS, timer = 0 }
				gauges[ent] = g
			end
			UpdateGauge(g, ratio, dt)

			-- shown once hurt, hidden when dead
			if ratio < 1 and ratio > 0 and not ent:GetNW2Bool("PikminLifeHidden", false) then
				local pos = ent:GetPos()
				pos.z = pos.z + (ent.LifeGaugeHeight or (ent:OBBMaxs().z + 16))
				if pos:DistToSqr(eye) < maxDistSqr then
					local sp = pos:ToScreen()
					if sp.visible then
						local edge = (pos + right * WORLD_RADIUS):ToScreen()
						local r = math.Clamp(math.abs(edge.x - sp.x), MIN_SCREEN_RADIUS, MAX_SCREEN_RADIUS)
						DrawRing(sp.x, sp.y, r * RIM_INNER, r * RIM_OUTER, COLOR_RIM)
						DrawCircle(sp.x, sp.y, r * RIM_INNER, COLOR_BACK)
						DrawPie(sp.x, sp.y, r * RIM_INNER, g.segments, GaugeColor(ratio))
					end
				end
			end
		end
	end
end)
