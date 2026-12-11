-- Keeps regular Pikmin enemies on the ground while Pikmin attack them, since damage force
-- and nextbot step-up onto Pikmin bodies under their hull otherwise lift them into the air.
-- Bosses handle this themselves (see PinToGround in pikmin_empress_bulblax.lua).

hook.Add("EntityTakeDamage", "PikminEnemyNoDamagePush", function(ent, dmgInfo)
	if ent.PikminEnemy then
		dmgInfo:SetDamageForce(vector_origin)
	end
end)

local enemies = {}
local nextScan = 0

local UNDER_UP = Vector(0, 0, 2)
local UNDER_DOWN = Vector(0, 0, -10)
local GROUND_UP = Vector(0, 0, 8)
local GROUND_DOWN = Vector(0, 0, -512)

local function IsPikmin(ent)
	return IsValid(ent) and ent:GetClass() == "pikmin"
end

local function KeepGrounded(ent)
	local loco = ent.loco
	if not loco then return end
	local pos = ent:GetPos()
	local mins, maxs = ent:OBBMins(), ent:OBBMaxs()

	-- check what the hull is resting on
	local under = util.TraceHull({
		start = pos + UNDER_UP,
		endpos = pos + UNDER_DOWN,
		mins = Vector(mins.x, mins.y, 0),
		maxs = Vector(maxs.x, maxs.y, 1),
		filter = ent,
		mask = MASK_NPCSOLID,
	})
	if not (under.Hit and IsPikmin(under.Entity)) then return end

	-- standing on a Pikmin, drop back to the floor below it
	local ground = util.TraceLine({
		start = pos + GROUND_UP,
		endpos = pos + GROUND_DOWN,
		filter = ent,
		mask = MASK_NPCSOLID_BRUSHONLY,
	})
	if ground.Hit and not ground.StartSolid and pos.z - ground.HitPos.z > 1 then
		ent:SetPos(ground.HitPos)
	end
	local vel = loco:GetVelocity()
	if vel.z > 0 then
		loco:SetVelocity(Vector(vel.x, vel.y, 0))
	end
end

hook.Add("Think", "PikminEnemyKeepGrounded", function()
	local now = CurTime()
	if now >= nextScan then
		nextScan = now + 1
		enemies = {}
		for _, ent in ents.Iterator() do
			if ent.PikminEnemy and not ent.PikminBoss and ent.loco then
				enemies[#enemies + 1] = ent
			end
		end
	end

	for i = 1, #enemies do
		local ent = enemies[i]
		if IsValid(ent) and not ent.Dying and ent:Health() > 0 then
			KeepGrounded(ent)
		end
	end
end)
