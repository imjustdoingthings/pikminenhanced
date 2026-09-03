include("shared.lua")

-- Cached vectors to avoid allocating each frame
local VEC_ZERO = Vector(0, 0, 0)
local VEC_ONE = Vector(1, 1, 1)
local CRUSH_SCALE = Vector(2.2, 2.2, 0.001)

-- Max render distance for leaf and poison sprites
local SPRITE_DIST_SQR = 3000 * 3000

function ENT:Initialize()
	PikminModelRegister(self)
end

-- Cache bone IDs for the current model once available
function ENT:RefreshBones()
	local body = self:LookupBone("Pik_Body")
	if not body then return end
	self.BoneModel = self:GetModel()
	self.BodyBone = body
	self.LLegBone = self:LookupBone("Pik_LL")
	self.RLegBone = self:LookupBone("Pik_RL")
	self.LeafBone = self:LookupBone("piki_leaf")
	self.BudBone = self:LookupBone("piki_bud")
	self.FlowerBone = self:LookupBone("piki_flower")
end

function ENT:Think()
	local parent = self:GetParent()
	local pValid = IsValid(parent)

	-- sparkle trail while thrown
	if pValid and parent:GetNWBool("Thrown") then
		self.NextSparkle = self.NextSparkle or 0
		if CurTime() >= self.NextSparkle then
			self.NextSparkle = CurTime() + 0.04

			local col = DisbandColors[self:GetNWInt("Color", 1)] or Color(255, 255, 255)
			local pos = self:GetPos() + VectorRand() * 5

			if not self.Emitter or not self.Emitter:IsValid() then
				self.Emitter = ParticleEmitter(self:GetPos())
			end

			if self.Emitter then
				local part = self.Emitter:Add("sprites/light_glow02_add", pos)
				if part then
					part:SetDieTime(math.Rand(0.4, 0.7))
					part:SetStartAlpha(255)
					part:SetEndAlpha(0)
					part:SetStartSize(math.Rand(12, 22))
					part:SetEndSize(0)
					part:SetRoll(math.Rand(0, 360))
					part:SetRollDelta(math.Rand(-6, 6))
					part:SetColor(col.r, col.g, col.b)
					part:SetGravity(Vector(0, 0, -30))
					part:SetAirResistance(10)
					-- i looooooove particles
				end
			end
		end
	elseif self.Emitter and self.Emitter:IsValid() then
		self.Emitter:Finish()
		self.Emitter = nil
	end

	if self.BoneModel ~= self:GetModel() then self:RefreshBones() end
	local body = self.BodyBone
	if not body then return end

	local isCrushed = pValid and parent:GetNWBool("Crushed")
	local isBuried = pValid and parent:GetNWBool("Buried")
	local impactTime = self:GetNWFloat("GroundPoundImpactTime", 0)
	local poundDT = impactTime > 0 and (CurTime() - impactTime) or -1
	local pounding = poundDT >= 0 and poundDT < 0.35

	-- Reset bones back to normal once deformation ends
	if not isCrushed and not isBuried and not pounding then
		if self.DeformDirty then
			if self.MatrixApplied then
				self:DisableMatrix("RenderMultiply")
				self.MatrixApplied = nil
			end
			self:ManipulateBonePosition(body, VEC_ZERO)
			for i = 0, self:GetBoneCount() - 1 do
				self:ManipulateBoneScale(i, VEC_ONE)
			end
			self.DeformDirty = nil
		end
		return
	end

	-- Mark bones so they are reset when deformation ends
	self.DeformDirty = true

	-- the Pikmin 2 smush 
    -- it is a flat render matrix with default bones
	if isCrushed then
		if not self.MatrixApplied then
			local mat = Matrix()
			mat:Scale(CRUSH_SCALE)
			self:EnableMatrix("RenderMultiply", mat)
			self.MatrixApplied = true
		end
		for i = 0, self:GetBoneCount() - 1 do
			self:ManipulateBoneScale(i, VEC_ONE)
			self:ManipulateBonePosition(i, VEC_ZERO)
		end
		return
	end

	if self.MatrixApplied then
		self:DisableMatrix("RenderMultiply")
		self.MatrixApplied = nil
	end

	-- Rock Pikmin sinking animation calculated from BuryStart
	if isBuried then
		for i = 0, self:GetBoneCount() - 1 do
			self:ManipulateBoneScale(i, VEC_ONE)
		end
		local progress = 0
		if pValid then
			local start = parent:GetNWFloat("BuryStart", 0)
			if start > 0 then progress = math.Clamp((CurTime() - start) / 5.0, 0, 1) end
		end
		self:ManipulateBonePosition(body, Vector(Lerp(progress, -34, 0), 0, 0))
		return
	end

	-- procedural squash-and-stretch
	self:ManipulateBonePosition(body, VEC_ZERO)
	for i = 0, self:GetBoneCount() - 1 do
		self:ManipulateBoneScale(i, VEC_ONE)
	end

	local lLeg, rLeg = self.LLegBone, self.RLegBone
	local dt = poundDT
	if dt < 0.1 then
		local frac = dt / 0.1
		local z = Lerp(frac, 0.488, 0.514)
		local xy = Lerp(frac, 1.858, 1.794)
		self:ManipulateBoneScale(body, Vector(z, xy, xy))
		if lLeg then self:ManipulateBoneScale(lLeg, Vector(0.001, 0.001, 0.001)) end
		if rLeg then self:ManipulateBoneScale(rLeg, Vector(0.001, 0.001, 0.001)) end
	elseif dt < 0.2 then
		local frac = (dt - 0.1) / 0.1
		local z = Lerp(frac, 0.514, 0.582)
		local xy = Lerp(frac, 1.794, 1.636)
		self:ManipulateBoneScale(body, Vector(z, xy, xy))
		if lLeg then self:ManipulateBoneScale(lLeg, Vector(0.001, 0.001, 0.001)) end
		if rLeg then self:ManipulateBoneScale(rLeg, Vector(0.001, 0.001, 0.001)) end
	elseif dt < 0.3 then
		local frac = (dt - 0.2) / 0.1
		local z = Lerp(frac, 0.582, 1.0)
		local xy = Lerp(frac, 1.636, 1.0)
		local legFrac = Lerp(frac, 0.001, 1.0)
		self:ManipulateBoneScale(body, Vector(z, xy, xy))
		if lLeg then self:ManipulateBoneScale(lLeg, Vector(legFrac, legFrac, legFrac)) end
		if rLeg then self:ManipulateBoneScale(rLeg, Vector(legFrac, legFrac, legFrac)) end
	end
end

function ENT:Draw()
	self:DrawModel()

	local dismissed = self:GetNWBool("Dismissed")
	local poison = self:GetNWBool("Poison")
	if not dismissed and not poison then return end

	-- Skip bone lookup and sprite drawing if out of range
	if EyePos():DistToSqr(self:GetPos()) > SPRITE_DIST_SQR then return end

	if self.BoneModel ~= self:GetModel() then self:RefreshBones() end

	local lvl = self:GetNWInt("Level", 0)
	local bone = (lvl == 1 and self.BudBone) or (lvl == 2 and self.FlowerBone) or self.LeafBone
	if not bone then return end

	local pos = self:GetBonePosition(bone)
	if pos == self:GetPos() then
		local mat = self:GetBoneMatrix(bone)
		if mat then pos = mat:GetTranslation() end
	end

	if dismissed then
		render.SetMaterial(DisbandLight)
		render.DrawSprite(pos, 28, 28, DisbandColors[self:GetNWInt("Color", 1)])
	end
	if poison then
		render.SetMaterial(PoisonMat)
		local sizevar = math.sin(CurTime() * 12) * 4
		render.DrawQuadEasy(pos, (EyePos() - pos):GetNormal(), 24 + sizevar, 24 + sizevar, Color(175, 25, 175), math.sin(CurTime() * 10) * 8)
	end
end

function ENT:OnRemove()
	PikminModelUnregister(self)
	if self.Emitter and self.Emitter:IsValid() then
		self.Emitter:Finish()
	end
end
