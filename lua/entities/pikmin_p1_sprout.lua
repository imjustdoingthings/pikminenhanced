AddCSLuaFile()

-- Opens the Pikmin 1 sprout spawn window
ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "#pikmin_p1_sprout"
ENT.Category = "#pikmin_p1"
ENT.SubCategory = "#spawnmenu.category.entities"
ENT.Spawnable = true
ENT.AdminOnly = false

function ENT:SpawnFunction(ply, tr)
	ply:ConCommand("pikmin_menu 7")
end
