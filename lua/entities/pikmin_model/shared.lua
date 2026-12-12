ENT.Type 			= "anim";
ENT.Base 			= "base_anim";
ENT.PrintName		= "Pikmin Model";
ENT.Author			= "Aska";
ENT.Purpose			= "Model for the Pikmin SEnt.";
ENT.Category		= "#pikmin"

ENT.AutomaticFrameAdvance = true
ENT.Spawnable			= false
ENT.AdminOnly		= false

function ENT:SetupDataTables()
	self:NetworkVar("Int",   0, "PikColor")
	self:NetworkVar("Int",   1, "PikLevel")
	self:NetworkVar("Bool",  0, "Dismissed")
	self:NetworkVar("Bool",  1, "Poison")
	self:NetworkVar("Bool",  2, "Doped") -- ultra-spicy spray: leaf hidden, red glow at the stem tip
	self:NetworkVar("Float", 0, "GroundPoundImpactTime")
	self:NetworkVar("Float", 1, "GrowStart")
end
