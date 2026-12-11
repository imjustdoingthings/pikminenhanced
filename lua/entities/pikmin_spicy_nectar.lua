AddCSLuaFile()

-- Ultra-spicy nectar drop: players absorb it on touch/use to gain an ultra-spicy spray.

ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "#pikmin_spicy_nectar"
ENT.Author = "Pikmin ENHANCED"
ENT.Purpose = "Drink it to get an ultra-spicy spray"
ENT.Category = "#pikmin"
ENT.SubCategory = "#spawnmenu.category.entities"
ENT.Spawnable = true
ENT.AdminOnly = false
ENT.PikIgnore = true -- not a target for Pikmin

-- red tint matched to the yellow nectar drop's brightness
local TINT = Color(255, 72, 86)
local ABSORB_TIME = 1.0

if CLIENT then return end

function ENT:Initialize()
	self:SetModel("models/pikmin/nectar.mdl")
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetColor(TINT)
	self:SetTrigger(true)
	self:SetUseType(SIMPLE_USE)
	local phys = self:GetPhysicsObject()
	if IsValid(phys) then
		phys:SetMass(500)
		phys:Wake()
	end
end

function ENT:SpawnFunction(ply, tr, class)
	if not tr.Hit then return end
	local ent = ents.Create(class)
	ent:SetPos(tr.HitPos + tr.HitNormal * 16)
	ent:Spawn()
	ent:Activate()
	return ent
end

-- splash and sound on landing
function ENT:PhysicsCollide(data)
	if self.Landed or data.Speed < 50 then return end
	self.Landed = true
	self:EmitSound("pikmin/spicy/honey_drop.wav", 70, 100)
	if PikminJPA and PikminJPA.Play then PikminJPA.Play("spicy", { 0xB4 }, data.HitPos, 1) end
end

function ENT:Absorb(ply)
	if self.Absorber or not IsValid(ply) or not ply:IsPlayer() or not ply:Alive() then return end
	self.Absorber = ply
	local phys = self:GetPhysicsObject()
	if IsValid(phys) then phys:EnableMotion(false) end
	self:SetNotSolid(true)
	ply:EmitSound("pikmin/spicy/touch_honey.wav", 70, 100)
	ply:EmitSound("pikmin/suck.wav", 70, 100)
	self:SetModelScale(0.01, ABSORB_TIME)
	timer.Simple(ABSORB_TIME, function()
		if not IsValid(self) then return end
		if IsValid(ply) and ply:Alive() and PikminSpicy then PikminSpicy.Give(ply, 1) end
		self:Remove()
	end)
end

function ENT:StartTouch(ent)
	if ent:IsPlayer() then self:Absorb(ent) end
end

function ENT:Use(activator)
	self:Absorb(activator)
end
