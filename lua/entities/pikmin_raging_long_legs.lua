AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_raging_long_legs"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.PikminBoss = true
ENT.Model = "models/pikmin/enemies/raging_long_legs.mdl"
ENT.LifeGaugeHeight = 425

ENT.Raging = true
if SERVER then AddCSLuaFile("pikmin_raging_scales.lua") end
if SERVER then AddCSLuaFile("pikmin_long_legs.lua") end
include("pikmin_long_legs.lua")
