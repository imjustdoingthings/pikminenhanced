AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")

ENT.Planted = false

function ENT:KeyValue(key,value)
	if key == "model" then
		local idx = tonumber(value) or 0
		self.Color = math.floor(idx/3)+1
		self.Level = idx%3
	end
	if string.Left(key,2) == "On" then
		self:StoreOutput(key,value)
	end
end

function ENT:Initialize()
	PikminSproutRegister(self)
	if PikminCount >= PikiMaxField then self:Remove() return end
	if not self.Planted then
		local tr = util.QuickTrace(self:GetPos(), vector_up * -10000, ents.GetAll())
		if tr.HitWorld then
			self:SetPos(tr.HitPos + tr.HitNormal*-12)
		else
			self:Remove()
			return
		end
	end
	self.Color = self.Color or 1
	self.Level = self.StartLevel or 0 -- spawn windows can plant bud/flower sprouts
	self.NextBloom = CurTime()+math.random(6,10)
	self:SetSolid(SOLID_VPHYSICS)
	self:SetModel(ColorCollideTable[self.Color])
	self:DrawShadow(false)
	local mdl = ents.Create("pikmin_model")
	mdl:DrawShadow(false)
	-- classic models use numeric sequence indices; P1 uses sequence names
	mdl.CurAnim = self.P1 and "sway" or (self.Color == 7 and 2 or 11) -- applied on initialize
	mdl:SetModel(PikiModelPath(self.Color, self.Level, self.P1))
	mdl:SetPos(self:GetPos()-self:GetUp()*13)
	mdl:SetAngles(self:GetAngles())
	mdl:SetParent(self)
	if self.Color == 5 then self:SetPos(self:GetPos()+self:GetUp()*3.25) end
	mdl:Spawn()
	mdl:Activate()
	-- networkvars only register after spawn
	mdl:SetPikLevel(self.Level)
	mdl:SetPikColor(self.Color)
	mdl:SetDismissed(true)
	self.PikMdl = mdl
	if not self.SaveOnly then self:EmitSound("pikmin/burrow.wav", 100, math.random(98, 105)) end
end

function ENT:SpawnFunction(ply,tr)
	ply:ConCommand("pikmin_menu 1")
end

function ENT:OnRemove()
	PikminSproutUnregister(self)
end

function ENT:Think()
	if self.Level < 2 then
		if CurTime() >= self.NextBloom then
			self.NextBloom = CurTime()+math.random(8,14)
			self.Level = self.Level + 1
			self.PikMdl:SetModel(PikiModelPath(self.Color, self.Level, self.P1))
			self.PikMdl:SetPikLevel(self.Level)
			self.PikMdl:RefreshAnim() -- model changed, refresh anim
			self:EmitSound(self.Level == 2 and "pikmin/upgrade2.wav" or "pikmin/upgrade.wav", 100, math.random(98, 105))
			local effectdata = EffectData()
			effectdata:SetFlags(self.Level)
			effectdata:SetEntity(self.PikMdl)
			effectdata:SetStart(FlowerColorVectors[self.Color])
			util.Effect("pikmin_leveldown", effectdata)
		end
	end
	self:NextThink(CurTime())
	return true
end

function ENT:Pluck(owner,auto)
	if owner:IsPlayer() then
		self:TriggerOutput("OnPlucked",self)
		local args = {color=self.Color,level=self.Level,p1=self.P1}
		if auto then args.pos = self:GetPos()+Vector(0,0,28) end
		self:Remove()
		local ent = PikminCreateServer(owner,args)
		if ent then
			local snd = self.Color == 9 and "pikmin/infected.wav" or (cvars.Bool("pik_classicpluck") and "pikmin/pikmin_pluck.wav" or PikiSoundPluck[math.random(1, #PikiSoundPluck)])
			ent:EmitSound(PikiSnd(snd, self.P1))
		end
	end
end

function ENT:StartTouch(thing)
	if thing:IsPlayer() then
		self:Pluck(thing)
	end
end

function ENT:OnTakeDamage(DamageInfo)
	local dmg = DamageInfo:GetDamage()
	if dmg >= 80 then self:Remove() return end
	if self.Level > 0 then
		self.NextBloom = CurTime()+math.random(6,10)
		local effectdata = EffectData()
		local pos = self.PikMdl:GetBonePosition(self.PikMdl:LookupBone(self.Level == 1 and "piki_bud" or self.Level == 2 and "piki_flower"))
		effectdata:SetOrigin(pos)
		effectdata:SetStart(FlowerColorVectors[self.Color])
		util.Effect("pikmin_leveldown", effectdata)
		self.Level = dmg <= 10 and self.Level-1 or 0
		self.PikMdl:SetModel(PikiModelPath(self.Color, self.Level, self.P1))
		self.PikMdl:SetPikLevel(self.Level)
		self.PikMdl:RefreshAnim() -- model changed, refresh anim
	else
		local effectdata = EffectData()
		effectdata:SetOrigin(self:GetPos()+self:GetUp()*24)
		effectdata:SetStart(DeathColorVectors[self.Color])
		util.Effect("pikmin_leveldown", effectdata)
		self:Remove()
	end
end


--Duplicator/Save
function ENT:PreEntityCopy()
	local data = {
		Color=self.Color,
		Level=self.Level,
		P1=self.P1,
		Cycle=self.PikMdl:GetCycle(),
		BloomOffset=self.NextBloom-CurTime(),
		Pos=self:GetPos()
	}
	duplicator.StoreEntityModifier(self,"PikInfo",data)
end

function ENT:PostEntityPaste(ply,ent,created)
	local pikinfo = ent.EntityMods.PikInfo
	if pikinfo then
		self.Color = pikinfo.Color
		self.Level = pikinfo.Level
		self.P1 = pikinfo.P1
		self.NextBloom = CurTime()+pikinfo.BloomOffset
		self:SetModel(ColorCollideTable[self.Color])
		self.PikMdl:SetPikColor(self.Color)
		self.PikMdl:SetPikLevel(math.min(2,self.Level))
		self.PikMdl:SetModel(PikiModelPath(self.Color, self.Level, self.P1))
		self.PikMdl.Cycle = pikinfo.Cycle
		self.PikMdl:RefreshAnim() -- apply pasted cycle
		self:SetPos(pikinfo.Pos)
	end
	ent.EntityMods = nil
end