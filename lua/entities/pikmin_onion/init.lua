AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")
-- small oopsy?
local function IsValidFood(obj)
	if not IsValid(obj) then return false end
	local class = obj:GetClass()
	return (class == "prop_physics" or class == "prop_ragdoll") and (table.KeyFromValue(PikiCarryOnionList,obj:GetModel()) or obj:GetNWBool("iscarry", false))
end

function ENT:Pull(obj)
	if not IsValidFood(obj) then return end
	if obj.PikAbducting then return end
	obj.PikAbducting = true
	
	timer.Simple(1.25, function()
		if IsValid(self) and IsValid(obj) then
			obj.PikIgnore = true
			table.insert(self.PullTable, obj)
			self:EmitSound("pikmin/abduction.wav")
		end
	end)
end

--[[
--//Animations//--
Ragdoll (0)
Full Idle (1)
Standard Idle (2)
Land (3)
Seed Spit (4)
Entity Inhaled (5)
--]]

ENT.CurAnim = 2
ENT.DoLand = true

function ENT:SpawnFunction(ply,tr)
	ply:ConCommand("pikmin_menu 3")
end

function ENT:KeyValue(key,value)
	if key == "hammerid" then self.WorldEnt = true end
	if key == "land" then self.DoLand = value == "1" end
	if key == "data" then
		if #value ~= 0 then
			self.SaveOnly = true
			local ntab = {}
			for _,v in ipairs(string.Split(value," ")) do table.insert(ntab,tonumber(v) or 0) end
			self.PikiList = ntab
		end
	end
	if key == "skin" then self.Skin = tonumber(value) or 0 end
	if string.Left(key,2) == "On" then
		self:StoreOutput(key,value)
	end
end

function ENT:Initialize()
	if #ents.FindByClass("pikmin_onion") >= 4 then self:Remove() return end
	local skin = self.Skin or math.random(0,2)
	local usedSkins = {}
	for _,v in ipairs(ents.FindByClass("pikmin_onion")) do
		if v ~= self then usedSkins[v:GetSkin()] = true end
	end
	if usedSkins[skin] then
		skin = -1
		repeat skin = skin + 1 until skin == 2 or not usedSkins[skin]
	end
	if self:WaterLevel() >= 1 then skin = 0 end
	if usedSkins[skin] then self:Remove() return end
	
	local exclude = {self}
	table.Add(exclude,ents.FindByClass("pikmin"))
	table.Add(exclude,ents.FindByClass("pikmin_sprout"))
	table.Add(exclude,ents.FindByClass("player"))
	local trace = util.QuickTrace(self:GetPos(),Vector(0,0,100000),ents.GetAll())
	if not trace.HitSky then
		self.DoLand = false
	end
	
	self.Skin = skin
	if not self.PikiList then self.PikiList = PIKIONIONDATA[skin] and table.Copy(PIKIONIONDATA[skin]) or {} end
	self.PullTable = {}
	self.EXID = 0
	
	if self:GetModel() == "models/error.mdl" then
		self:SetModel("models/pikmin/onion.mdl")
		self:SetSkin(skin)
	end
	
	self:SetColor(Color(255,255,255,0))
	self:SetRenderMode(RENDERMODE_TRANSCOLOR)
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:DrawShadow(true)
	
	self:SetModel("models/pikmin/onion.mdl")
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:DrawShadow(true)
	self:StartMotionController()
	
	self:SetUseType(SIMPLE_USE)
	self:SetCollisionGroup(COLLISION_GROUP_WORLD)
	self.Color = self.Skin == 2 and 1 or self.Skin == 1 and 2 or self.Skin == 0 and 3
	self.NextUse = CurTime()
	
	local phys = self:GetPhysicsObject()
	if IsValid(phys) then
		phys:SetBuoyancyRatio(0)
		phys:Wake()
	end

	
	timer.Create("vis"..self:EntIndex(), 0.5, 1, function() self:SetColor(Color(255,255,255,255)) end)
	if self.DoLand then
		self.CurAnim = 3
		timer.Create("land"..self:EntIndex(), 4.5, 1, function() self.CurAnim = 2 end)
	end
end

function ENT:Think()
	if self.LastAnim ~= self.CurAnim then
		self.LastAnim = self.CurAnim
		self:ResetSequence(self.CurAnim)
	end
	if self.CurAnim ~= 3 and self.CurAnim ~= 4 and self.CurAnim ~= 5 then
		self.CurAnim = #self.PikiList >= 100 and 1 or 2
	end
	local PullCenter = self:GetPos()+Vector(0,0,160)
	
	if (self.NextItemSearch or 0) < CurTime() then
		self.NextItemSearch = CurTime() + 0.5
		for _, v in ipairs(ents.FindInSphere(self:GetPos(), 200)) do
			if IsValidFood(v) and not v.PikIgnore then
				self:Pull(v)
			end
		end
	end

	for _,v in ipairs(self.PullTable) do
		if not IsValid(v) then table.remove(self.PullTable,table.KeyFromValue(self.PullTable,v)) continue end
		local phys = v.PikPhys
		if not phys then
			phys = v:GetPhysicsObject()
			phys:EnableGravity(false)
			v:SetCollisionGroup(COLLISION_GROUP_WORLD)
			v.PikPR = v:BoundingRadius()
			v.PikPhys = phys
			v:SetModelScale(0,v:GetPos():Distance(PullCenter)/math.min(200,5*v.PikPR))
		end
		local pos = v:GetPos()
		local speed = math.max((40000-pos:DistToSqr(PullCenter))/64,64)
		phys:SetVelocity((PullCenter-pos):GetNormalized()*speed)
		if pos:DistToSqr(PullCenter) <= v.PikPR then
			--produce seeds
			self.CurAnim = 5
			timer.Remove("suck"..self:EntIndex())
			timer.Create("suck"..self:EntIndex(),0.8,1,function() self.CurAnim = 4 end)
			self.EXID = self.EXID + 1
			
			local pikCount = v.PikiSproutsCount or PikiFueDict[v:GetModel()] or math.random(1,3)
			local sproutP1 = self.LastP1
			if PikiFueSDict[v:GetModel()] and v:GetSkin() == self.Skin then
				pikCount = pikCount * 2
			end
			timer.Create("expel"..self:EntIndex()..self.EXID,1.8,1,function()
				if self.CurAnim == 4 then
					self.CurAnim = 2
				end
				for i=1,pikCount do
					local rand = math.Rand(-10,10)
					local spawnPos = self:GetPos()+Vector(math.sin(rand)*150,math.cos(rand)*150,100)
					if not PikminCreateSproutServer(self,spawnPos,nil,sproutP1) then
						table.insert(self.PikiList,PikiPackLevel(0,sproutP1))
					end
				end
				self:TriggerOutput("OnCreate",self,pikCount)
				if self.EXID > 0 then self.EXID = self.EXID - 1 end
			end)
			v:Remove()
		end
	end
	self:NextThink(CurTime())
	return true
end

function ENT:CanProperty(ply,prop)
	if prop == "skin" then
		timer.Simple(0.1,function()
			self.Skin = self:GetSkin()
			self.Color = self.Skin == 2 and 1 or self.Skin == 1 and 2 or self.Skin == 0 and 3
		end)
	end
	return true
end

function ENT:Call(ply,call,send,color,variant)
	local targetColor = color or self.Color
	if call > 0 or send > 0 then self.NextUse = CurTime() + 0.5 end
	if send > 0 then
		local pikiCount = 0
		for _,v in ipairs(ents.FindByClass("pikmin")) do
			if not v.PikPly and v.Color == targetColor and (variant == nil or (v.P1 or false) == variant) and v.Olimar == ply and (v.PikMdl.CurAnim == "running" or v.PikMdl.CurAnim == "idle" or v.PikMdl.CurAnim == v.WingedIdle) then
				pikiCount = pikiCount + 1
				self.LastP1 = v.P1 or false -- track last returned variant for new sprouts
				if self.IsMasterOnion then
					table.insert(self.PikiListMaster[targetColor],PikiPackLevel(v.Level,v.P1))
				else
					table.insert(self.PikiList,PikiPackLevel(v.Level,v.P1))
				end
				v:Remove()
				if pikiCount == send then break end
			end
		end
		if pikiCount > 0 then self:TriggerOutput("OnReturn",self,pikiCount) end
	end
	
	local list = self.IsMasterOnion and self.PikiListMaster[targetColor] or self.PikiList
	local available = variant == nil and #list or select(variant and 2 or 1, PikiCountStored(list))
	if call > 0 and available >= call then
		timer.Create("call"..self:EntIndex(),0.1,1,function()
			for i=1,call do
				local idx = PikiFindStored(list,variant)
				if not idx then break end
				local lvl,p1 = PikiUnpackLevel(list[idx])
				if PikminCreateServer(ply,{level=lvl,color=targetColor,p1=p1}) then
					table.remove(list,idx)
				end
			end
		end)
		self:TriggerOutput("OnCall",self,call)
	end
end

function ENT:Use(activator,caller)
	if CurTime() < self.NextUse then return end
	if activator:IsPlayer() then
		local field2, field1 = 0, 0
		for _,v in ipairs(ents.FindByClass("pikmin")) do
			if not v.PikPly and v.Color == self.Color and v.Olimar == activator and (v.PikMdl.CurAnim == "running" or v.PikMdl.CurAnim == "idle" or v.PikMdl.CurAnim == v.WingedIdle) then
				if v.P1 then field1 = field1 + 1 else field2 = field2 + 1 end
			end
		end
		local TooMany = #ents.FindByClass("pikmin")+#ents.FindByClass("pikmin_sprout") >= PikiMaxField and " 1" or ""
		local stored2, stored1 = PikiCountStored(self.PikiList)
		activator:ConCommand("pikmin_omenu2 "..self:GetSkin().." "..stored2.." "..stored1.." "..field2.." "..field1..TooMany)
	end
end

function ENT:PreEntityCopy()
	local data = {Skin=self.Skin, PikiList=self.PikiList}
	if self.IsMasterOnion then
		data.PikiListMaster = self.PikiListMaster
	end
	duplicator.StoreEntityModifier(self,"PikInfo",data)
	self.SaveOnly = true
end

function ENT:PostEntityPaste(ply,ent,created)
	local pikinfo = ent.EntityMods.PikInfo
	if pikinfo then
		self.Skin = pikinfo.Skin
		self:SetSkin(self.Skin)
		self.PikiList = pikinfo.PikiList
		if pikinfo.PikiListMaster then
			self.PikiListMaster = pikinfo.PikiListMaster
		end
		self.PullTable = {}
		self.EXID = 0
		
		if self.IsMasterOnion then
			self.Color = 0
		elseif self.IsP3Onion then
			self.PikiColor = PikiOnionP3Colors[self:GetBodygroup(1)+1] or 1
			self.Color = self.PikiColor
		else
			self.Color = self.Skin == 2 and 1 or self.Skin == 1 and 2 or self.Skin == 0 and 3
		end
		self.SaveOnly = true
	end
	ent.EntityMods = nil
end

function ENT:OnRemove()
	local idx = self:EntIndex()
	timer.Remove("vis"..idx)
	timer.Remove("land"..idx)
	timer.Remove("call"..idx)
	timer.Remove("suck"..idx)
	for i=1,self.EXID do
		timer.Remove("expel"..idx..i)
	end
	if not self.SaveOnly then
		if self.IsMasterOnion then
		else
			SetPikiOnionData(self.Skin,self.PikiList)
		end
	end
end