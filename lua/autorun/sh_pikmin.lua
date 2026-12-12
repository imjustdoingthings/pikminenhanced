--//Constants
ColorCollideTable = {
"models/pikmin/pikmin_collision.mdl",
"models/pikmin/pikmin_collision.mdl",
"models/pikmin/pikmin_collision.mdl",
"models/pikmin/pikmin_collisionp.mdl",
"models/pikmin/pikmin_collisionw.mdl",
"models/pikmin/pikmin_collision.mdl",
"models/pikmin/pikmin_collisionw.mdl",
"models/pikmin/pikmin_collisionp.mdl",
"models/pikmin/pikmin_collision.mdl",
"models/pikmin/pikmin_collision.mdl",
}

ColorModelTable = {
"models/pikmin/pikmin_red1.mdl",
"models/pikmin/pikmin_red2.mdl",
"models/pikmin/pikmin_red3.mdl",
"models/pikmin/pikmin_yellow1.mdl",
"models/pikmin/pikmin_yellow2.mdl",
"models/pikmin/pikmin_yellow3.mdl",
"models/pikmin/pikmin_blue1.mdl",
"models/pikmin/pikmin_blue2.mdl",
"models/pikmin/pikmin_blue3.mdl",
"models/pikmin/pikmin_purple1.mdl",
"models/pikmin/pikmin_purple2.mdl",
"models/pikmin/pikmin_purple3.mdl",
"models/pikmin/pikmin_white1.mdl",
"models/pikmin/pikmin_white2.mdl",
"models/pikmin/pikmin_white3.mdl",
"models/pikmin/pikmin_green1.mdl",
"models/pikmin/pikmin_green2.mdl",
"models/pikmin/pikmin_green3.mdl",
"models/pikmin/pikmin_pink1.mdl",
"models/pikmin/pikmin_pink2.mdl",
"models/pikmin/pikmin_pink3.mdl",
"models/pikmin/pikmin_rock1.mdl",
"models/pikmin/pikmin_rock2.mdl",
"models/pikmin/pikmin_rock3.mdl",
"models/pikmin/pikmin_puffmin1.mdl",
"models/pikmin/pikmin_puffmin2.mdl",
"models/pikmin/pikmin_puffmin3.mdl",
"models/pikmin/pikmin_carrot1.mdl",
"models/pikmin/pikmin_carrot2.mdl",
"models/pikmin/pikmin_carrot3.mdl",
}

-- reverse lookup so the weapon HUD doesn't scan ColorModelTable every frame
ColorModelIndex = {}
for i = 1, #ColorModelTable do ColorModelIndex[ColorModelTable[i]] = i end

-- Pikmin 1 variants share Color IDs with classic types; ent.P1 swaps models and anims
P1ColorNames = { [1] = "red", [2] = "yellow", [3] = "blue", [9] = "puffmin" }
P1SpawnKinds = { red = 1, yellow = 2, blue = 3 }

local p1ModelCache = {}
-- Fall back to classic model if the P1 model is missing
function PikiModelPath(color, level, p1)
	level = math.Clamp(level or 0, 0, 2)
	if p1 and P1ColorNames[color] then
		local path = "models/pikmin/p1/pikmin_" .. P1ColorNames[color] .. (level + 1) .. ".mdl"
		local ok = p1ModelCache[path]
		if ok == nil then ok = file.Exists(path, "GAME") p1ModelCache[path] = ok end
		if ok then return path end
	end
	return ColorModelTable[(color - 1) * 3 + level + 1]
end

-- Stored pikmin encode growth (0-2), plus 10 for Pikmin 1 variants
function PikiPackLevel(level, p1) return math.Clamp(level or 0, 0, 2) + (p1 and 10 or 0) end
function PikiUnpackLevel(v)
	v = tonumber(v) or 0
	if v >= 10 then return math.Clamp(v - 10, 0, 2), true end
	return math.Clamp(v, 0, 2), false
end

function PikiFindStored(list, p1)
	for i = #list, 1, -1 do
		if p1 == nil then return i end
		local _, isP1 = PikiUnpackLevel(list[i])
		if isP1 == p1 then return i end
	end
end
function PikiCountStored(list)
	local c2, c1 = 0, 0
	for i = 1, #list do
		local _, isP1 = PikiUnpackLevel(list[i])
		if isP1 then c1 = c1 + 1 else c2 = c2 + 1 end
	end
	return c2, c1
end

-- Speed threshold for Pikmin 1 walk vs run
P1RunSpeed = 70

PikHealth = {
24,
18,
28,
40,
12,
18,
12,
40,
24,
24
}

PikDamage = {
15,
10,
10,
20,
10,
10,
10,
20,
15,
10
}

PikSpeed = {
	700,
	700,
	700,
	600,
	1000,
	700,
	700,
	600,
	700,
	700
}

--converting real pikmin damage to more source-appropriate damage
PikDamageDivider = 6

PikTypes = 10

PikDefaultTypeNames = {
"Red",
"Yellow",
"Blue",
"Purple",
"White",
"Bulbmin",
"Winged",
"Rock",
"Mushroom",
"Carrot"
}

DeathColorVectors = {
Vector(255,10,10),
Vector(255,255,10),
Vector(10,10,255),
Vector(150,10,150),
Vector(250,250,250),
Vector(0,0,0),
Vector(255,105,180),
Vector(100,100,100),
Vector(120,50,160),
Vector(255,140,20)
}

FlowerColorVectors = {
Vector(255, 255, 255),
Vector(255, 255, 255),
Vector(255, 255, 255),
Vector(220, 100, 150),
Vector(220, 100, 150),
Vector(255, 255, 255),
Vector(255, 255, 255),
Vector(220, 100, 150),
Vector(180, 100, 220),
Vector(255, 255, 255),
}

BaseShadowParams = {
	secondstoarrive = .2,
	maxangular = 5000,
	maxangulardamp = 10000,
	maxspeed = 0,
	maxspeeddamp = 0,
	dampfactor = 0.8,
	teleportdistance = 0,
}

--props that can be carried to any available onion
PikiCarryOnionList = {
"models/pikmin/pellet_1.mdl",
"models/pikmin/pellet_5.mdl",
"models/pikmin/pellet_10.mdl",
"models/pikmin/pellet_20.mdl"
}

--(MinWeight,MaxPiki)
PikiCarryDict = {
["models/pikmin/pellet_1.mdl"] = {1,2},
["models/pikmin/pellet_5.mdl"] = {5,10},
["models/pikmin/pellet_10.mdl"] = {10,20},
["models/pikmin/pellet_20.mdl"] = {20,40},
}

PikiFueDict = {
["models/pikmin/pellet_1.mdl"] = 1,
["models/pikmin/pellet_5.mdl"] = 5,
["models/pikmin/pellet_10.mdl"] = 10,
["models/pikmin/pellet_20.mdl"] = 20,
}

--multiply the count by 2 based on matching skin
PikiFueSDict = {
["models/pikmin/pellet_1.mdl"] = true,
["models/pikmin/pellet_5.mdl"] = true,
["models/pikmin/pellet_10.mdl"] = true,
["models/pikmin/pellet_20.mdl"] = true,
}

PikiSoundBurn = {
"pikmin/burn1.wav",
"pikmin/burn2.wav",
"pikmin/burn3.wav",
"pikmin/burn4.wav",
}

PikiSoundGas = {
"pikmin/poison1.wav",
"pikmin/poison2.wav",
"pikmin/poison3.wav",
}

PikiSoundIdle = {
"pikmin/idle1.wav",
"pikmin/idle2.wav",
"pikmin/idle3.wav",
"pikmin/idle4.wav",
"pikmin/idle5.wav",
}

-- Use Pikmin 1 sound override if present, otherwise use classic
local P1SndCache = {}
function PikiSnd(path, p1)
	if not p1 then return path end
	local c = P1SndCache[path]
	if c == nil then
		local alt = string.gsub(path, "^pikmin/", "pikmin/p1/")
		c = (alt ~= path and file.Exists("sound/" .. alt, "GAME")) and alt or false
		P1SndCache[path] = c
	end
	return c or path
end

PikiSoundPluck = {
"pikmin/pikmin_pluck1.wav",
"pikmin/pikmin_pluck2.wav",
"pikmin/pikmin_pluck3.wav",
}

DisbandColors = {
	Color(255, 150, 150, 255),
	Color(255, 255, 150, 255),
	Color(150, 150, 255, 255),
	Color(225, 150, 225, 255),
	Color(255, 255, 255, 255),
	Color(0,255,0,255),
	Color(255, 105, 180, 255),
	Color(150, 150, 150, 255),
	Color(180, 100, 220, 255),
	Color(0, 255, 0, 255), -- Carrot
}

OrimaModel = {"models/player/orima.mdl","models/player/louie.mdl","models/player/chacho.mdl"}
OrimaLightMultX = {36,36,33}
PoisonMat = Material("particles/smokey")
DisbandLight = Material("pikmin/disband_light")
GlowLight = Material("pikmin/glow")
RayLight = Material("pikmin/ray")

PikiOnionP3Colors = {1, 3, 2, 7, 8} -- Red, Blue, Yellow, Winged, Rock
PikiOnionP3Models = {
	"models/pikmin/onion_new.mdl",
	"models/pikmin/onion_large.mdl"
}

PikiMaxField = 100
PikiAuto = 0
PikiDisband = 1

--//Live Pikmin registry
-- track active Pikmin and sprouts directly to avoid searching all entities every tick
if SERVER then
	local listIndex = {}    -- pikmin ent -> slot in PikminList
	local sproutIndex = {}  -- sprout ent -> slot in PikminSproutList

	PikminList, PikminCount = {}, 0
	PikminSproutList, PikminSproutCount = {}, 0

	-- add a guy if it's not already tracked
	function PikminRegister(ent)
		if listIndex[ent] then return end
		PikminCount = PikminCount + 1
		PikminList[PikminCount] = ent
		listIndex[ent] = PikminCount
	end

	-- fast removal 
	function PikminUnregister(ent)
		local slot = listIndex[ent]
		if not slot then return end
		local last = PikminList[PikminCount]
		PikminList[slot] = last
		listIndex[last] = slot
		PikminList[PikminCount] = nil
		listIndex[ent] = nil
		PikminCount = PikminCount - 1
	end

	function PikminSproutRegister(ent)
		if sproutIndex[ent] then return end
		PikminSproutCount = PikminSproutCount + 1
		PikminSproutList[PikminSproutCount] = ent
		sproutIndex[ent] = PikminSproutCount
	end

	function PikminSproutUnregister(ent)
		local slot = sproutIndex[ent]
		if not slot then return end
		local last = PikminSproutList[PikminSproutCount]
		PikminSproutList[slot] = last
		sproutIndex[last] = slot
		PikminSproutList[PikminSproutCount] = nil
		sproutIndex[ent] = nil
		PikminSproutCount = PikminSproutCount - 1
	end

	-- NPCs
	local npcIndex = {}
	PikminNPCList, PikminNPCCount = {}, 0

	function PikminNPCRegister(ent)
		if npcIndex[ent] then return end
		PikminNPCCount = PikminNPCCount + 1
		PikminNPCList[PikminNPCCount] = ent
		npcIndex[ent] = PikminNPCCount
	end

	function PikminNPCUnregister(ent)
		local slot = npcIndex[ent]
		if not slot then return end
		local last = PikminNPCList[PikminNPCCount]
		PikminNPCList[slot] = last
		npcIndex[last] = slot
		PikminNPCList[PikminNPCCount] = nil
		npcIndex[ent] = nil
		PikminNPCCount = PikminNPCCount - 1
	end

	hook.Add("OnEntityCreated", "PikminNPCRegistry", function(ent)
		if not IsValid(ent) or not ent:IsNPC() then return end
		PikminNPCRegister(ent)
	end)

	hook.Add("EntityRemoved", "PikminNPCRegistry", function(ent)
		PikminNPCUnregister(ent)
	end)

	-- cache player positions once per tick for pikmin lod
	local plyPos, plyPosTime, plyPosCount = {}, -1, 0

	function PikminPlayerPositions()
		local now = CurTime()
		if plyPosTime ~= now then
			plyPosTime = now
			local n = 0
			for _, ply in ipairs(player.GetAll()) do
				if IsValid(ply) and ply:Alive() then
					n = n + 1
					plyPos[n] = ply:GetPos()
				end
			end
			for i = n + 1, plyPosCount do plyPos[i] = nil end
			plyPosCount = n
		end
		return plyPos, plyPosCount
	end

	-- squared distance to nearest living player
	function PikminNearestPlayerDistSqr(pos)
		local list, n = PikminPlayerPositions()
		if n == 0 then return nil end
		local best = math.huge
		for i = 1, n do
			local d = pos:DistToSqr(list[i])
			if d < best then best = d end
		end
		return best
	end

	-- Catch up on existing entities if scripts have reloaded
	for _, e in ipairs(ents.FindByClass("pikmin")) do PikminRegister(e) end
	for _, e in ipairs(ents.FindByClass("pikmin_sprout")) do PikminSproutRegister(e) end
	for _, e in ipairs(ents.GetAll()) do
		if IsValid(e) and e:IsNPC() then PikminNPCRegister(e) end
	end
end

if CLIENT then
	-- Track Pikmin models on the client for the weapon HUD
	local modelIndex = {}
	PikminModelList, PikminModelCount = {}, 0

	function PikminModelRegister(ent)
		if modelIndex[ent] then return end
		PikminModelCount = PikminModelCount + 1
		PikminModelList[PikminModelCount] = ent
		modelIndex[ent] = PikminModelCount
	end

	function PikminModelUnregister(ent)
		local slot = modelIndex[ent]
		if not slot then return end
		local last = PikminModelList[PikminModelCount]
		PikminModelList[slot] = last
		modelIndex[last] = slot
		PikminModelList[PikminModelCount] = nil
		modelIndex[ent] = nil
		PikminModelCount = PikminModelCount - 1
	end

	for _, e in ipairs(ents.FindByClass("pikmin_model")) do PikminModelRegister(e) end
end

--//Physics Fix
--sv_crazyphysics_defuse 0
--sv_crazyphysics_remove 0
--sv_crazyphysics_warning 0

--//Functions
local ViewEntity = nil
local function PikiRagViewFunc(ply,pos,angles,fov,znear,zfar)
	if not IsValid(ViewEntity) then return end
	pos = ViewEntity:GetPos() + Vector(0,0,30)
	local pushLook = -angles:Forward()*100
	local trace = util.QuickTrace(pos,pushLook,ents.GetAll())
	local view = {
		origin = trace.HitWorld and trace.HitPos+trace.HitNormal*5 or pos+pushLook,
		angles = angles,
		fov = fov,
		drawviewer = true,
	}
	return view
end

--//Networking
if SERVER then
	util.AddNetworkString("RagColorPly")
	util.AddNetworkString("PikiMasterOnionMenu")
else
	net.Receive("RagColorPly",function()
		local ply = net.ReadEntity()
		local ragIdx = net.ReadInt(32)
		local rag = Entity(ragIdx)
		if not IsValid(rag) then
			local hookname = "pkrg"..ragIdx
			hook.Add("Think",hookname,function()
				rag = Entity(ragIdx)
				if IsValid(rag) then
					rag.GetPlayerColor = function() return ply:GetPlayerColor() end
					hook.Remove("Think",hookname)
				end
			end)
			return
		end
		rag.GetPlayerColor = function() return ply:GetPlayerColor() end
	end)
end

--//CVars
CreateConVar("pik_auto",tostring(PikiAuto),{FCVAR_REPLICATED, FCVAR_ARCHIVE},"use special Pikmin logic (might cause lag)")
CreateConVar("pik_field",tostring(PikiMaxField),{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Maximum Pikmin")
CreateConVar("pik_drops",0,{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Enable NPC Drops")
CreateConVar("pik_idle","1",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Play Pikmin idle sounds")
CreateConVar("pik_classicpluck","0",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Use classic Pikmin spawn sounds")
CreateConVar("pik_admin","1",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Restrict Pikmin entities to admins")
CreateConVar("pik_disband","1",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"enable Pikmin grouping on disband")
CreateConVar("pik_white_poisongas","1",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Enable White Pikmin poison gas on death")
CreateConVar("pik_purple_groundpound","1",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Enable Purple Pikmin ground pound on throw")
CreateConVar("pik_superthrow","0",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"you can do this now")
CreateConVar("pik_shakeoff","1",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Allow players and NPCs to shake off latched Pikmin")
CreateConVar("pik_npc_target_pikmin","0",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"NPCs prioritize attacking Pikmin over players")
CreateConVar("pik_lod","1",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Slow down the AI tick of idle dismissed Pikmin that are far from every player")
CreateConVar("piki_mesh","0",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Enable PikiMesh squad formation")
CreateConVar("piki_mesh_spacing","1.0",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"PikiMesh spacing multiplier (0.1 to 5.0)")
CreateConVar("piki_mesh_shape","wedge",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"PikiMesh formation shape (wedge, circle, square, diamond, triangle, hexagon)")
CreateConVar("pik_enable_crushing","1",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Enable falling props to crush soft-bodied Pikmin or bury Rock Pikmin")
CreateConVar("pik_carrot_plant","1",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Thrown Carrot Pikmin plant themselves where they land and crush after 10-13 seconds, like the Piklopedia carrots")
CreateConVar("pik_carry_all","0",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Automatically make all physics props carryable by Pikmin")
CreateConVar("pik_always_show_carry","0",{FCVAR_REPLICATED, FCVAR_ARCHIVE},"Always display carry weight/minimum above carryable props")


local PikminAdminRestrictedClasses = {
	["pikmin"] = true,
	["pikmin_bud"] = true,
	["pikmin_nectar"] = true,
	["pikmin_spicy_nectar"] = true,
	["pikmin_onion"] = true,
	["pikmin_onion_master"] = true,
	["pikmin_onion_p3"] = true,
	["pikmin_sprout"] = true,
	["bulbmin"] = true
}

hook.Add("PlayerSpawnSENT", "PikminAdminRestrict", function(ply, class)
	if PikminAdminRestrictedClasses[class] and cvars.Bool("pik_admin") and not ply:IsAdmin() then
		ply:ChatPrint("This entity is restricted to admins!")
		return false
	end
end)
if SERVER then
	cvars.AddChangeCallback("pik_auto", function(name,ov,nv)
		PikiAuto = math.Clamp(math.floor(tonumber(nv) or 0),0,1)
		if PikiAuto == 1 and #ents.FindByClass("pikmin_logic") == 0 then
			ents.Create("pikmin_logic"):Spawn()
		elseif PikiAuto == 0 then
			local find = ents.FindByClass("pikmin_logic")
			if find[1] then find[1]:Remove() end
		end
	end)
	cvars.AddChangeCallback("pik_field", function(name,ov,nv) PikiMaxField = math.max(0, math.floor(tonumber(nv) or 0)) end)
	cvars.AddChangeCallback("pik_disband", function(name,ov,nv) PikiDisband = math.Clamp(math.floor(tonumber(nv) or 0),0,1) end)
	
	PikiAuto = math.Clamp(math.floor(GetConVar("pik_auto"):GetInt()), 0, 1)
	PikiMaxField = math.max(0, math.floor(GetConVar("pik_field"):GetInt()))
	PikiDisband = math.Clamp(math.floor(GetConVar("pik_disband"):GetInt()), 0, 1)
end

for i=1,PikTypes do
	CreateConVar("pik_damage"..i,tostring(PikDamage[i]),{FCVAR_REPLICATED, FCVAR_ARCHIVE},PikDefaultTypeNames[i].." Damage")
	CreateConVar("pik_health"..i,tostring(PikHealth[i]),{FCVAR_REPLICATED, FCVAR_ARCHIVE},PikDefaultTypeNames[i].." Health")
	CreateConVar("pik_speed"..i,tostring(PikSpeed[i]),{FCVAR_REPLICATED, FCVAR_ARCHIVE},PikDefaultTypeNames[i].." Base Speed")
	if SERVER then
		cvars.AddChangeCallback("pik_damage"..i, function(name,ov,nv)
			nv = math.Clamp(math.floor(tonumber(nv) or 0),0,40)
			PikDamage[i] = nv
			for k = 1, PikminCount do
				local v = PikminList[k]
				if IsValid(v) and v.Color == i then
					v.Damage = nv/PikDamageDivider
				end
			end
		end)
		cvars.AddChangeCallback("pik_health"..i, function(name,ov,nv)
			ov = math.Clamp(math.floor(tonumber(ov) or 0),1,100)
			nv = math.Clamp(math.floor(tonumber(nv) or 0),1,100)
			PikHealth[i] = nv
			for k = 1, PikminCount do
				local v = PikminList[k]
				if IsValid(v) and v.Color == i and v.PikHP >= ov then
					v.PikHP = nv
				end
			end
		end)
		cvars.AddChangeCallback("pik_speed"..i, function(name,ov,nv)
			nv = math.Clamp(math.floor(tonumber(nv) or 0),50,3000)
			PikSpeed[i] = nv
			for k = 1, PikminCount do
				local v = PikminList[k]
				if IsValid(v) and v.Color == i then
					v.BaseMoveForce = nv
					v.MoveForce = v.BaseMoveForce + v.Level*(v.Color == 5 and 320 or (v.Color == 4 or v.Color == 8) and 150 or 250)
				end
			end
		end)
	end
end

--//Hooks
local NoPickupList = {
"pikmin_fire",
"pikmin_gas",
"pikmin_wire",
"pikmin_model",
"pikmin_sprout",
"pikmin_bud"
}

hook.Add("PhysgunPickup","PikiPhys",function(ply,ent)
	if ent.PikIgnore or table.KeyFromValue(NoPickupList,ent:GetClass()) then return false end
	return GAMEMODE:PhysgunPickup(ply,ent)
end)

--//Playermodels
player_manager.AddValidModel("Olimar","models/player/orima.mdl")
player_manager.AddValidModel("Louie","models/player/louie.mdl")
player_manager.AddValidModel("The President","models/player/chacho.mdl")

--//Duplicator
duplicator.Allow("pikmin")
duplicator.Allow("pikmin_onion")
duplicator.Allow("pikmin_bud")
duplicator.RegisterEntityClass("pikmin_model", function(ply,data) return end, "Data")
duplicator.RegisterEntityClass("pikmin_logic", function(ply,data) return end, "Data")
duplicator.RegisterEntityClass("pikmin_player", function(ply,data) return end, "Data")
duplicator.RegisterEntityClass("pikmin_bud", function(ply,data)
	data.CurAnim = 1
	data.LastAnim = nil
	data.SpitNext = nil
	local ent = ents.Create("pikmin_bud")
	duplicator.DoGeneric(ent,data)
	if data.CurPiki ~= 0 then
		ent.SpitNext = CurTime()+2 ent.CurPiki = data.CurPiki
	end
	if data.EntityMods and data.EntityMods.PikInfo then
		ent.Cycle = data.EntityMods.PikInfo.Cycle
	end
	ent:Spawn()
	ent:Activate()
	return ent
end, "Data")
duplicator.RegisterEntityClass("pikmin_nectar", function(ply,data)
	data.Debounce = false
	return duplicator.GenericDuplicatorFunction(ply,data)
end, "Data")
duplicator.RegisterEntityClass("pikmin_sprout", function(ply,data)
	local ent = ents.Create("pikmin_sprout")
	duplicator.DoGeneric(ent,data)
	ent.Planted = true
	ent.SaveOnly = true
	ent:Spawn()
	ent:Activate()
	return ent
end, "Data")