-- Carrot Pikmin (Color 10) plant/crush behavior when thrown.
local cv_plant = GetConVar("pik_carrot_plant")

local PLANT_DEPTH = 8
local PLANT_TIME_MIN = 10
local PLANT_TIME_VAR = 3

-- plant thrown carrot when hitting the ground
function ENT:CarrotTryPlant()
	if self.Color ~= 10 or self.Planted or self.Dead or not self.Thrown or not cv_plant:GetBool() then return false end
	local pos = self:GetPos()
	local tr = util.TraceLine({
		start = pos + Vector(0, 0, 16),
		endpos = pos - Vector(0, 0, 32),
		mask = MASK_SOLID_BRUSHONLY,
	})
	if not tr.Hit or tr.HitNormal.z < 0.6 then return false end
	timer.Simple(0, function()
		if IsValid(self) then self:CarrotPlant(tr.HitPos) end
	end)
	return true
end

function ENT:CarrotPlant(groundPos)
	if self.Dead or self.Planted then return end
	self.Planted = true
	self.Thrown = false
	self.Attacking = false
	self.AttackTarget = nil
	self.IsHeldForThrow = false
	self:SetThrown(false)
	if self.Carrying then self:Drop() end
	self:Disband()

	self.PlantPos = groundPos - Vector(0, 0, PLANT_DEPTH)
	self.PlantEnd = CurTime() + PLANT_TIME_MIN + PLANT_TIME_VAR * math.random()
	self:SetAngles(Angle(0, math.random(0, 359), 0))
	self:SetPos(self.PlantPos)
	if IsValid(self.Phys) then
		self.Phys:SetVelocity(vector_origin)
		self.Phys:EnableMotion(false)
	end
	if IsValid(self.PikMdl) then
		-- freeze on wait pose
		self.PikMdl.Cycle = 0
		self.PikMdl:RefreshAnim("idle")
		self.PikMdl:SetRate(0)
	end
	self:EmitSound("pikmin/carrot_ground.wav", 72, 100)
	if PikminJPA then PikminJPA.Play("carrot", { 0x146, 0x147 }, groundPos, 1) end
end

-- wait out plant timer while planted
function ENT:CarrotThink()
	if CurTime() >= self.PlantEnd then
		self:CarrotCrush(false)
		return
	end
	if self.PlantPos and self:GetPos():DistToSqr(self.PlantPos) > 1 then self:SetPos(self.PlantPos) end
	self:NextThink(CurTime() + 0.1)
end

-- crush and remove carrot
function ENT:CarrotCrush(interrupted)
	if self.Dead then return end
	self.Dead = true
	local pos = self:GetPos() + Vector(0, 0, PLANT_DEPTH + 2)
	if PikminJPA then PikminJPA.Play("carrot", { interrupted and 0x275 or 0x276 }, pos, 1) end
	self:EmitSound("pikmin/carrot_crush.wav", 72, 100)
	if IsValid(self.PikMdl) then self.PikMdl:Remove() end
	self:Remove()
end

function ENT:CarrotThrown()
	self:EmitSound("pikmin/carrot_throw.wav", 70, 100)
end
