AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_beady_long_legs"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.PikminBoss = true
ENT.Model = "models/pikmin/enemies/beady_long_legs.mdl"
ENT.LifeGaugeHeight = 425

if SERVER then AddCSLuaFile("pikmin_long_legs.lua") end
include("pikmin_long_legs.lua")
