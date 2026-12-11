AddCSLuaFile()

-- Giant Breadbug: shares the Breadbug's AI with its own model, stats, animations, and sounds.
ENT.Type = "nextbot"
ENT.Base = "pikmin_breadbug"
ENT.PrintName = "#pikmin_giant_breadbug"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.Model = "models/pikmin/enemies/giant_breadbug.mdl"
ENT.CarcassModel = "models/pikmin/enemies/giant_breadbug_dead.mdl"
ENT.NestModel = "models/pikmin/enemies/breadbug_nest.mdl"
ENT.ScaleFile = "pikmin_giant_breadbug_scales.lua"
ENT.LifeGaugeHeight = 175

if CLIENT then return end

ENT.P = {
	health = 2000,
	moveSpeed = 85,
	turnRate = 0.1,
	turnMax = 2,
	fastTurnRate = 0.2,
	fastTurnMax = 5,
	carrySpeed = 45,
	suckDamage = 1000,
	pressDamage = 100,
	waitTime = 0,
	hideTime = 150,
	maxCarryWeight = 1,
	homeRadius = 30,
	searchDistance = 300,
	searchAngle = 120,
	walkAnimSpeed = 1,
	nestScale = 2,
	carrySizeDiff = 40,
	slowRange = 150,
	bounceEffect = 0.9,
	appearEffect = 1.6,
	giant = true,
	soundLevel = 85,
	hullRadius = 48,
	hullHeight = 112,
	carcassMin = 10,
	carcassMax = 20,
	carcassSprouts = 4,
}

-- Giant Breadbug can carry anything with weight >= maxCarryWeight (1 = everything)
function ENT:CanTargetWeight(minWeight)
	return self.P.maxCarryWeight <= minWeight
end

ENT.ANIMS = {
	dead   = { seq = "dead",   frames = 99, keys = { [70] = 2 } },
	walk   = { seq = "walk",   frames = 54, loop = { 10, 39 } },
	back   = { seq = "back",   frames = 49, loop = { 10, 39 } },
	pulled = { seq = "pulled", frames = 49, loop = { 5, 10 } },
	appear = { seq = "appear", frames = 70 },
	hide   = { seq = "hide",   frames = 49, keys = { [20] = 2 } },
	damage = { seq = "damage", frames = 24 },
	carry  = { seq = "carry",  frames = 39, loop = { 10, 29 } },
	wait   = { seq = "wait",   frames = 59, loop = { 10, 49 } },
}

local SND = "pikmin/enemies/giant_breadbug/"
ENT.SOUNDS = {
	walk_r = SND .. "walk_r.wav",
	walk_l = SND .. "walk_l.wav",
	flick1 = SND .. "flick1.wav",
	flick2 = SND .. "flick2.wav",
	down = SND .. "down.wav",
	bound = SND .. "bound.wav",
	voice = SND .. "voice.wav",
	voice_dead = SND .. "voice_dead.wav",
	down_new = SND .. "down_new.wav",
	hippa = SND .. "hippa.wav",
	loose_item = SND .. "loose_item.wav",
}
ENT.CUES = {
	dead = { { 16, "bound", 1.0, 127 }, { 70, "voice_dead", 0.852, 127 } },
	walk = { { 13, "walk_r", 1.0, 127 }, { 29, "walk_l", 1.0, 127 }, { 47, "walk_r", 1.0, 127 } },
	back = { { 24, "walk_r", 1.0, 127 }, { 38, "walk_l", 1.0, 127 } },
	appear = {
		{ 12.5, "bound", 0.724, 127 }, { 25, "flick1", 1.2, 127 }, { 27, "flick2", 1.2, 127 },
		{ 30, "flick1", 1.0, 127 }, { 32, "flick2", 1.0, 127 }, { 56, "voice", 1.0, 127 }, { 62, "voice", 0.98, 127 },
	},
	hide = { { 16, "walk_r", 0.95, 127 }, { 35, "walk_r", 0.85, 127 } },
	damage = { { 1, "down", 1.0, 127 } },
	wait = { { 16, "voice", 1.0, 127 }, { 22, "voice", 0.95, 127 }, { 38, "voice", 1.01, 127 } },
}
