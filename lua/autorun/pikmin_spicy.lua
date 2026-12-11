-- Ultra-spicy spray: players gain sprays from ultra-spicy nectar (pikmin_spicy_nectar)
-- and spray their active squad for 30s (see ENT:Spray in entities/pikmin/init.lua).
-- Controls: flashlight key with the Olimar Gun equipped, or bind a key to "pikmin_spray".

PikminSpicy = PikminSpicy or {}

local SPRAY_COOLDOWN = 1.0

function PikminSpicy.GetCount(ply)
	return IsValid(ply) and ply:GetNWInt("PikminSprays", 0) or 0
end

if SERVER then
	AddCSLuaFile()

	function PikminSpicy.Give(ply, n)
		ply:SetNWInt("PikminSprays", math.max(0, PikminSpicy.GetCount(ply) + (n or 1)))
	end

	-- active squad following this player
	local function party(ply)
		local out = {}
		for i = 1, PikminCount or 0 do
			local v = PikminList[i]
			if IsValid(v) and v.Olimar == ply and not v.Dismissed and not v.Dead then out[#out + 1] = v end
		end
		return out
	end

	-- returns true when a spray was used
	function PikminSpicy.Use(ply)
		if not IsValid(ply) or not ply:Alive() then return false end
		if PikminSpicy.GetCount(ply) <= 0 then return false end
		if CurTime() < (ply.PikminSprayNext or 0) then return false end
		local pikis = party(ply)
		-- don't waste a spray if no Pikmin are following
		if #pikis == 0 then return false end
		ply.PikminSprayNext = CurTime() + SPRAY_COOLDOWN

		local naviPos = ply:GetPos()
		local center = Vector(0, 0, 0)
		for _, v in ipairs(pikis) do center:Add(v:GetPos()) end
		center:Div(#pikis)
		local dir = center - naviPos
		if dir:LengthSqr() < 1 then dir = ply:GetForward() end
		dir:Normalize()

		ply:EmitSound("pikmin/spicy/spray.wav", 75, 100)
		ply:SetAnimation(PLAYER_ATTACK1)
		if PikminJPA and PikminJPA.Play then
			-- spray mist aimed toward the squad center
			PikminJPA.Play("spicy", { 0x45, 0x44 }, naviPos, 1, dir)
		end
		for _, v in ipairs(pikis) do v:Spray() end
		PikminSpicy.Give(ply, -1)
		return true
	end

	concommand.Add("pikmin_spray", function(ply) PikminSpicy.Use(ply) end)

	-- the flashlight key sprays while the Olimar Gun is out and a spray is in stock
	hook.Add("PlayerSwitchFlashlight", "PikminSpicySpray", function(ply, enabled)
		local wep = ply:GetActiveWeapon()
		if not IsValid(wep) or wep:GetClass() ~= "olimar_gun" then return end
		if PikminSpicy.GetCount(ply) <= 0 then return end
		PikminSpicy.Use(ply)
		return false
	end)
	return
end

-- HUD: spray stock, drawn by the Olimar Gun next to the Pikmin count
local SprayIcon = Material("pikmin/hud/spicy_spray.png", "smooth")
local BoxColor = Color(0, 0, 0, 100)
local TextColor = Color(255, 255, 255, 255)

function PikminSpicy.DrawHUD(ply, right, bottom)
	local n = PikminSpicy.GetCount(ply)
	if n <= 0 then return end
	local w, h = 104, 48
	local x, y = right - w, bottom - h
	draw.RoundedBox(8, x, y, w, h, BoxColor)
	surface.SetMaterial(SprayIcon)
	surface.SetDrawColor(255, 255, 255, 255)
	surface.DrawTexturedRect(x + 6, y + 9, 48, 30)
	draw.DrawText("×" .. n, "DermaLarge", x + w - 10, y + 9, TextColor, TEXT_ALIGN_RIGHT)
end
