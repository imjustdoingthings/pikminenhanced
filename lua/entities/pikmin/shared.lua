ENT.Type 			= "anim"
ENT.Base 			= "base_anim"
ENT.PrintName		= "#pikmin_entity"
ENT.Author			= "Aska & jasherton"
ENT.Purpose			= "Spawn a Pikmin companion."
ENT.Category		= "#pikmin"
ENT.SubCategory = "#spawnmenu.category.entities"

ENT.Spawnable			= true
ENT.AdminOnly			= false

-- networked vars
function ENT:SetupDataTables()
	self:NetworkVar("Entity", 0, "Olimar")
	self:NetworkVar("Bool",   0, "Thrown")
	self:NetworkVar("Bool",   1, "Crushed")
	self:NetworkVar("Bool",   2, "Buried")
	self:NetworkVar("Float",  0, "BuryStart")
end
