AddCSLuaFile()
ENT.Type="anim"
ENT.Base="base_anim"
ENT.Spawnable=false
ENT.PikIgnore=true
local UP=Vector(0,0,1)
local warning=1/0.6
local speed=2000
-- Keep client and server synced with networked launch timing so late-joining views match.
function ENT:SetupDataTables()
	self:NetworkVar("Float",0,"DropTime")
	self:NetworkVar("Float",1,"DropHeight")
	self:NetworkVar("Bool",0,"EggDrop")
end
local function impactAge(height) return warning+height/speed end
if CLIENT then
	local function groundMaterial(name,tex)
		return CreateMaterial(name,"UnlitGeneric",{
			["$basetexture"]="effects/pikmin/jpa/"..tex,
			["$vertexcolor"]=1,["$vertexalpha"]=1,["$translucent"]=1
		})
	end
	local shadow=groundMaterial("pik_crawbster_drop_shadow","ip2_glow1_i_mask")
	local ring=groundMaterial("pik_crawbster_drop_ring","ip2_hamon2_ia_mask")
	function ENT:Initialize()
		self:SetRenderBounds(Vector(-140,-140,-20),Vector(140,140,1350))
	end
	function ENT:Draw()
		local height=self:GetDropHeight()
		local age=CurTime()-self:GetDropTime()
		if height<=0 or age<0 then return end
		local pos=self:GetPos()
		local egg=self:GetEggDrop()
		local duration=impactAge(height)
		local t=math.min(age/warning,1)
		local size=80+140*t
		render.SetMaterial(shadow)
		render.DrawQuadEasy(pos+UP*2,UP,size,size,Color(0,0,0,135+115*t),0)
		if not egg then
			render.SetMaterial(ring)
			render.DrawQuadEasy(pos+UP*3,UP,168,168,Color(255,169,60,160+85*t),0)
		end

		-- Start rocks earlier, keeping the exact impact time and egg flight.
		local flight=egg and height/speed or math.min(1.35,0.7+height/1500)
		local progress=1-(duration-age)/flight
		if progress<0 then return end
		local z=height*math.max(0,1-progress)
		self:SetRenderOrigin(pos+UP*z)
		if not egg then self:SetRenderAngles(Angle(0,self:GetAngles().y+progress*230,0)) end
		-- Network origin stays at the landing spot; update bone transforms around the visual position.
		self:InvalidateBoneCache()
		self:SetupBones()
		self:DrawModel()
		self:SetRenderOrigin()
		if not egg then self:SetRenderAngles() end
	end
	return
end
function ENT:Initialize()
	self:SetMoveType(MOVETYPE_NONE)
	self:SetSolid(SOLID_NONE)
	self:DrawShadow(false)
end
function ENT:Think()
	local now=CurTime()
	local start=self:GetDropTime()
	if now<start then self:NextThink(start) return true end
	if not self.Warned and not self:GetEggDrop() then
		self.Warned=true
		sound.Play("pikmin/enemies/segmented_crawbster/rockfall.wav",self:GetPos(),75,100,0.48)
	end
	local when=start+impactAge(self:GetDropHeight())
	if now<when then self:NextThink(when) return true end
	local boss=self:GetOwner()
	if not IsValid(boss) then self:Remove() return end
	local pos=self:GetPos()
	local soundName=self:GetEggDrop() and "egg" or "rock"
	sound.Play("pikmin/enemies/segmented_crawbster/"..soundName..".wav",pos,82,100,1)
	if PikminJPA then PikminJPA.Play("segmented_crawbster",self:GetEggDrop() and {0x49} or {0x1A6,0x1A7,0x1A8},pos,1) end
	if self:GetEggDrop() then
		local nectar=ents.Create("pikmin_nectar")
		if IsValid(nectar) then
			nectar:SetPos(pos+UP*16)
			nectar:Spawn()
			cleanup.ReplaceEntity(self,nectar)
		end
	else
		util.ScreenShake(pos,2,8,0.2,450)
		for i=PikminCount,1,-1 do
			local p=PikminList[i]
			if IsValid(p) and not p.Dead and not p.Thrown and not p.Attacking and not p.IsHeldForThrow
				and p.Color~=7 and p.Color~=8 and not p:GetBuried() and p:GetPos():DistToSqr(pos)<52^2 then
				p:Squish(boss)
			end
		end
		if not GetConVar("ai_ignoreplayers"):GetBool() then
			for _,p in player.Iterator() do
				if p:Alive() and not p:GetNWBool("ispikmin") and p:GetPos():DistToSqr(pos)<66^2 then
					p:TakeDamage(10,boss,boss)
				end
			end
		end
	end
	self:Remove()
end
