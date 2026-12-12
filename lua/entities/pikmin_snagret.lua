AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_snagret"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.PikminBoss = true
ENT.Model = "models/pikmin/enemies/snagret.mdl"
ENT.CarcassModel = "models/pikmin/enemies/snagret_dead.mdl"
ENT.LifeGaugeHeight = 100

ENT.Pileated = false

if SERVER then AddCSLuaFile("pikmin_snagret_base.lua") end
include("pikmin_snagret_base.lua")
