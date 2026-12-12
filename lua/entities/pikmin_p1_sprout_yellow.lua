AddCSLuaFile()

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "#pikmin_p1_sprout_yellow"
ENT.Category = "#pikmin_p1"
ENT.SubCategory = "#spawnmenu.category.entities"
ENT.Spawnable = true
ENT.AdminOnly = false

function ENT:SpawnFunction(ply, tr)
	PikminCreateSproutP1(ply, "yellow", tr)
end
