include("shared.lua")

-- cached vectors to avoid allocating each frame
local VEC_ZERO = Vector(0, 0, 0)
local VEC_ONE = Vector(1, 1, 1)
local CRUSH_SCALE = Vector(2.2, 2.2, 0.001)
local VEC_TINY = Vector(0.001, 0.001, 0.001)

-- max render distance for leaf and poison sprites
local SPRITE_DIST_SQR = 3000 * 3000

-- Bake grow_up1 bone offsets once per rig and share across Pikmin.
local grow = include("pikmin_grow_up1.lua")
local function affine(v)
	return Matrix({
		{v[1],v[2],v[3],v[4]},
		{v[5],v[6],v[7],v[8]},
		{v[9],v[10],v[11],v[12]},
		{0,0,0,1}
	})
end

local function prepareRig(rig)
	local tracks = {}
	for name,entry in pairs(rig) do
		if name ~= "scale" then
			local offset = affine(entry[2])
			local track = {}
			for f,pose in ipairs(grow.frames) do
				local m = affine(pose[entry[1]]) * offset
				m:SetTranslation(m:GetTranslation() * rig.scale)
				track[f] = m
			end
			tracks[name] = track
		end
	end
	rig.tracks = tracks
end

local function growPose(ent)
	local start = ent:GetGrowStart()
	if start == 0 or ent.DeformDirty then return end
	local elapsed = (CurTime()-start)*30
	local frame = elapsed + math.max(0,elapsed-14)
	if frame < 0 or frame >= 35 then return end
	local model = ent:GetModel()
	local rig = grow.rigs[model]
	if not rig then return end
	if not rig.tracks then prepareRig(rig) end
	if ent.GrowModel ~= model then
		ent.GrowModel,ent.GrowTracks = model,{}
		for name,track in pairs(rig.tracks) do
			local id = ent:LookupBone(name)
			-- Pik_hattachment is an attachment-only helper, not writable during mesh draw.
			if id and ent:BoneHasFlag(id,BONE_USED_BY_VERTEX_LOD0) then
				ent.GrowTracks[id] = track
			end
		end
	end
	local world = Matrix()
	world:SetAngles(ent:GetAngles())
	world:SetTranslation(ent:GetPos())
	local i = math.floor(frame)+1
	local t = frame%1
	for id,track in pairs(ent.GrowTracks) do
		-- Skip missing bones on partial passes.
		if ent:GetBoneMatrix(id) then
			local a,b = track[i],track[math.min(i+1,35)]
			-- Interpolate the full transform to retain the squash and stretch.
			local pose = Matrix()
			for row=1,3 do
				for col=1,4 do
					pose:SetField(row,col,Lerp(t,a:GetField(row,col),b:GetField(row,col)))
				end
			end
			if id == ent.DopeHiddenBone then pose:Scale(VEC_TINY) end
			ent:SetBoneMatrix(id,world * pose)
		end
	end
end

function ENT:Initialize()
	self:AddCallback("BuildBonePositions",growPose)
	PikminModelRegister(self)
end

-- cache bone ids for current model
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
	self.StemTipBone = self:LookupBone("Piki_attachment")
end

-- Ultra-spicy spray hides the leaf/bud/flower and puts a red glow at the stem tip.
function ENT:UpdateDopeFx()
	local doped = self:GetDoped()
	-- Clear stale emitters left behind by a Lua refresh.
	if self.DopeFx and (not doped or not self.DopeFx.pinToDraw or not self.DopeFx:IsAlive()) then
		self.DopeFx:Kill()
		self.DopeFx = nil
	end
	if doped and not self.DopeFx and PikminJPA then
		self.DopeFx = PikminJPA.Create("spicy", 0x15B, self:GetPos(), {ent=self, pinToDraw=true})
	end
	if not doped and self.DopeHiddenBone then
		if self.DopeHiddenModel == self:GetModel() then self:ManipulateBoneScale(self.DopeHiddenBone, VEC_ONE) end
		self.DopeHiddenBone = nil
	end
end

-- called from Draw before DrawModel to shrink the leaf/bud/flower joint
function ENT:HideHappa()
	if self.BoneModel ~= self:GetModel() then self:RefreshBones() end
	local happa = self.LeafBone or self.BudBone or self.FlowerBone
	if not happa then return end
	self.DopeHiddenBone, self.DopeHiddenModel = happa, self:GetModel()
	self:ManipulateBoneScale(happa, VEC_TINY)
end

-- called from Draw after DrawModel (bones are set up then): move the glow to the stem tip
function ENT:PlaceDopeFx()
	local fx = self.DopeFx
	if not fx or not fx.pinToDraw then return end
	local mat = self.StemTipBone and self:GetBoneMatrix(self.StemTipBone)
	fx:PinToDraw(mat and mat:GetTranslation())
end

function ENT:Think()
	local parent = self:GetParent()
	local pik = IsValid(parent) and parent.GetThrown and parent or nil

	self:UpdateDopeFx()

	-- sparkle trail while thrown
	if pik and pik:GetThrown() then
		self.NextSparkle = self.NextSparkle or 0
		if CurTime() >= self.NextSparkle then
			self.NextSparkle = CurTime() + 0.04

			local col = DisbandColors[self:GetPikColor()] or Color(255, 255, 255)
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

	local isCrushed = pik and pik:GetCrushed()
	local isBuried = pik and pik:GetBuried()
	local impactTime = self:GetGroundPoundImpactTime()
	local poundDT = impactTime > 0 and (CurTime() - impactTime) or -1
	local pounding = poundDT >= 0 and poundDT < 0.35

	-- skip the model/bone checks when nothing is deforming (unless we need to reset)
	if not isCrushed and not isBuried and not pounding then
		if self.DeformDirty then
			if self.BoneModel ~= self:GetModel() then self:RefreshBones() end
			if self.MatrixApplied then
				self:DisableMatrix("RenderMultiply")
				self.MatrixApplied = nil
			end
			if self.BodyBone then self:ManipulateBonePosition(self.BodyBone, VEC_ZERO) end
			for i = 0, self:GetBoneCount() - 1 do
				self:ManipulateBoneScale(i, VEC_ONE)
			end
			self.DeformDirty = nil
		end
		return
	end

	if self.BoneModel ~= self:GetModel() then self:RefreshBones() end
	local body = self.BodyBone
	if not body then return end

	-- mark bones for reset when deformation ends
	self.DeformDirty = true

	-- pikmin 2 flat crush matrix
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

	-- rock pikmin sink animation calculated from burystart
	if isBuried then
		for i = 0, self:GetBoneCount() - 1 do
			self:ManipulateBoneScale(i, VEC_ONE)
		end
		local progress = 0
		if pik then
			local start = pik:GetBuryStart()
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
	local doped = self.DopeFx ~= nil
	if doped then self:HideHappa() end
	self:DrawModel()
	if doped then self:PlaceDopeFx() end

	local dismissed = self:GetDismissed()
	local poison = self:GetPoison()
	if not dismissed and not poison then return end

	-- skip sprites if out of range
	if EyePos():DistToSqr(self:GetPos()) > SPRITE_DIST_SQR then return end

	if self.BoneModel ~= self:GetModel() then self:RefreshBones() end

	local lvl = self:GetPikLevel()
	local bone = (lvl == 1 and self.BudBone) or (lvl == 2 and self.FlowerBone) or self.LeafBone
	if not bone then return end

	local pos = self:GetBonePosition(bone)
	if pos == self:GetPos() then
		local mat = self:GetBoneMatrix(bone)
		if mat then pos = mat:GetTranslation() end
	end

	if dismissed then
		render.SetMaterial(DisbandLight)
		render.DrawSprite(pos, 28, 28, DisbandColors[self:GetPikColor()] or color_white)
	end
	if poison then
		render.SetMaterial(PoisonMat)
		local sizevar = math.sin(CurTime() * 12) * 4
		render.DrawQuadEasy(pos, (EyePos() - pos):GetNormal(), 24 + sizevar, 24 + sizevar, Color(175, 25, 175), math.sin(CurTime() * 10) * 8)
	end
end

function ENT:OnRemove()
	PikminModelUnregister(self)
	if self.DopeFx then self.DopeFx:Kill() self.DopeFx = nil end
	if self.Emitter and self.Emitter:IsValid() then
		self.Emitter:Finish()
	end
end
