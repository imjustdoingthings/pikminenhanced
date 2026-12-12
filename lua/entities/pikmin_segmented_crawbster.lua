AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_segmented_crawbster"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.PikminBoss = true
ENT.Model = "models/pikmin/enemies/segmented_crawbster.mdl"
ENT.CarcassModel = "models/pikmin/enemies/segmented_crawbster_dead.mdl"
ENT.LifeGaugeHeight = 200

if SERVER then
	AddCSLuaFile("pikmin_crawbster_scales.lua")
end

local FX = "segmented_crawbster"
local SND = "pikmin/enemies/"..FX.."/"
local UP = Vector(0,0,1)
local HP = 3000

if CLIENT then
	local BONE_SCALES = include("pikmin_crawbster_scales.lua") or {}
	local scaleVec = Vector(1, 1, 1)

	local function SampleScale(keys, frame)
		local count = #keys
		if frame <= keys[1][1] then
			local k = keys[1]
			return k[2], k[3], k[4]
		end
		for i = 2, count do
			local b = keys[i]
			if frame <= b[1] then
				local a = keys[i - 1]
				local t = (frame - a[1]) / math.max(b[1] - a[1], 1e-6)
				return a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, a[4] + (b[4] - a[4]) * t
			end
		end
		local k = keys[count]
		return k[2], k[3], k[4]
	end

	function ENT:ApplyBoneScales()
		local seq = self:GetSequence()
		if seq ~= self.ScaleSeq then
			self.ScaleSeq = seq
			self.ScaleData = BONE_SCALES[self:GetSequenceName(seq)]
		end
		local data = self.ScaleData
		if not data then return end

		local ids = self.ScaleBoneIds
		if not ids then
			ids = {}
			self.ScaleBoneIds = ids
		end

		local frame = math.Clamp(self:GetCycle(), 0, 1) * (data.frames - 1)
		for bone, keys in pairs(data.bones) do
			local id = ids[bone]
			if id == nil then
				id = self:LookupBone(bone) or false
				ids[bone] = id
			end
			if id then
				local m = self:GetBoneMatrix(id)
				if m then
					scaleVec.x, scaleVec.y, scaleVec.z = SampleScale(keys, frame)
					m:Scale(scaleVec)
					self:SetBoneMatrix(id, m)
				end
			end
		end
	end

	function ENT:Initialize()
		self:AddCallback("BuildBonePositions", function(ent)
			ent:ApplyBoneScales()
		end)
	end

	-- Body tint loops over 32 frames with smoothed keys at 0, 16, and 32.
	local belly=CreateMaterial("pik_crawbster_belly","VertexLitGeneric",{
		["$basetexture"]="models/pikmin/enemies/segmented_crawbster/body",
		["$selfillummask"]="models/pikmin/enemies/segmented_crawbster/body",
		["$selfillum"]=1, ["$nocull"]=1,
		["$selfillumtint"]="[1 1 1]", ["$envmap"]="env_cubemap",
		["$envmaptint"]="[0.22 0.15 0.15]"
	})
	-- Compensate for the peach base texture when applying this tint.
	local function bellyColor()
		local f=(CurTime()*30)%32
		local t=math.min(f,32-f)/16
		local blend=t*t*(3-2*t)
		local curve=16*t*(1-t)*(1-2*t)
		return 197+58*blend+3*curve,116-56*blend-3*curve,45+133*blend+8*curve
	end
	local shade = CreateMaterial("pik_crawbster_shadow","UnlitGeneric",{
		["$basetexture"]="effects/pikmin/jpa/ip2_glow1_i_mask",
		["$vertexcolor"]=1,["$vertexalpha"]=1,["$translucent"]=1
	})
	function ENT:Draw()
		if self:GetNW2Bool("CrawHidden",true) then
			local size = self:GetNW2Float("CrawShadow",0)*360
			if size>0 then
				render.SetMaterial(shade)
				render.DrawQuadEasy(self:GetPos()+UP*2,UP,size,size,Color(0,0,0,215),0)
			end
			return
		end
		if self.BellyIndex==nil then
			for i,path in ipairs(self:GetMaterials()) do
				if path:lower():match("/body$") then self.BellyIndex=i-1 break end
			end
		end
		local r,g,b=bellyColor()
		if self.BellyIndex then
			belly:SetVector("$selfillumtint",Vector(r/255,g/178,b/145))
			render.MaterialOverrideByIndex(self.BellyIndex,belly)
		end
		self:DrawModel()
		if self.BellyIndex then render.MaterialOverrideByIndex(self.BellyIndex,nil) end
		if self:GetNW2Bool("CrawExposed",false) then
			local core=self:GetAttachment(self:LookupAttachment("core"))
			local light=core and DynamicLight(self:EntIndex())
			if light then
				light.pos=core.Pos+UP*34
				light.r,light.g,light.b=r,g,b
				light.brightness=1.25
				light.size=180
				light.decay=900
				light.dietime=CurTime()+0.1
			end
		end
	end

	function ENT:Think()
		if not PikminJPA then return end
		local rolling = self:GetNW2Bool("CrawRolling",false)
		if rolling and not self.Dust then
			self.Dust = PikminJPA.CreateSet(FX,{0x2A9,0x2AA},self:GetPos(),{ent=self})
		elseif not rolling and self.Dust then
			for _,em in ipairs(self.Dust) do em:Stop() end
			self.Dust = nil
		end
		local seq = self:GetSequenceName(self:GetSequence())
		local swing = seq=="attack_2" and self:GetCycle()*82>=26
		if swing and not self.Swing then
			self.Swing = PikminJPA.Create(FX,0x2A2,self:GetPos(),{ent=self,attachment="arm"})
		elseif not swing and self.Swing then
			self.Swing:Stop()
			self.Swing = nil
		end
	end
	function ENT:OnRemove()
		for _,em in ipairs(self.Dust or {}) do em:Stop() end
		if self.Swing then self.Swing:Stop() end
	end
	return
end

local disabled,ignore = GetConVar("ai_disabled"),GetConVar("ai_ignoreplayers")
local function captain(p)
	return not ignore:GetBool() and p:Alive() and not p:GetNWBool("ispikmin")
end
local function live(p)
	return IsValid(p) and not p.Dead and not p.IsHeldForThrow and not p:GetCrushed() and not p:GetBuried()
end
local function at(self,name)
	local id = self:LookupAttachment(name)
	local a = id and id>0 and self:GetAttachment(id)
	return a and a.Pos or self:GetPos(),id,a
end
local function fx(ids,pos,scale,dir)
	if PikminJPA then PikminJPA.Play(FX,ids,pos,scale or 1,dir) end
end
local function shake(pos,power)
	util.ScreenShake(pos,power,7,0.35,1300)
end
local function flat(v) return Vector(v.x,v.y,0) end
local function cue(self,name,pitch,volume)
	self:EmitSound(SND..name..".wav",88,pitch or 100,volume or 1,CHAN_AUTO)
end
function ENT:Loop(name)
	if self.Patch then self.Patch:Stop() self.Patch=nil end
	if not name then return end
	self.Patch = CreateSound(self,SND..name..".wav")
	if self.Patch then
		self.Patch:SetSoundLevel(88)
		self.Patch:PlayEx(1,100)
	end
end
for _,n in ipairs({"fall","land","crash","roll","swing","slam","move","curl","uncurl","wait","dead","struggle","thud","recover","rock","egg","rockfall"}) do
	util.PrecacheSound(SND..n..".wav")
end

local function TransferUndoAndCleanup(fromEnt, toEnt)
	for _, playerUndos in pairs(undo.GetTable()) do
		for id, undoData in pairs(playerUndos) do
			if undoData.Entities then
				for key, ent in pairs(undoData.Entities) do
					if ent == fromEnt then
						undoData.Entities[key] = toEnt
						fromEnt:RemoveCallOnRemove("undo" .. id)
						if IsValid(undoData.Owner) then
							toEnt:CallOnRemove("undo" .. id, function(_, uid, ply)
								if IsValid(ply) then
									net.Start("Undo_Undone")
										net.WriteInt(uid, 16)
									net.Send(ply)
								end
							end, id, undoData.Owner)
						end
					end
				end
			end
		end
	end
	cleanup.ReplaceEntity(fromEnt, toEnt)
end
function ENT:SpawnFunction(ply, tr, class)
	if not tr.Hit or tr.HitSky then return end

	local enemy = ents.Create(class)
	if not IsValid(enemy) then return end

	enemy:SetPos(tr.HitPos + tr.HitNormal * 4)
	enemy:SetAngles(Angle(0, ply:EyeAngles().y + 180, 0))
	enemy:Spawn()
	return enemy
end

function ENT:Initialize()
	self:SetModel(self.Model)
	self:SetMoveType(MOVETYPE_NONE)
	self:SetCollisionBounds(Vector(-75,-75,0),Vector(75,75,155))
	self:SetSurroundingBounds(Vector(-500,-500,-80),Vector(500,500,2750))
	self:SetMaxHealth(HP)
	self:SetHealth(HP)
	self:SetNotSolid(true)
	self:DrawShadow(false)
	self.PikIgnore = true
	self.Home = self:GetPos()
	self.LastThink = CurTime()
	self:SetNWBool("PikminBossActive",true)
	self:SetNWBool("PikminBossDefeated",false)
	self:SetNWString("PikminBossMusicState","")
	self:SetNW2Bool("PikminLifeHidden",true)
	self:SetNW2Bool("CrawHidden",true)
	self:Enter("stay")
end

function ENT:Nearest(range,preferCaptain)
	local best,dist = nil,range*range
	local function test(p)
		local d = p:GetPos():DistToSqr(self:GetPos())
		if d<dist then best,dist=p,d end
	end
	for _,p in player.Iterator() do if captain(p) then test(p) end end
	if preferCaptain and best then return best end
	for i=1,PikminCount do
		local p=PikminList[i]
		if live(p) and not p.Attacking then test(p) end
	end
	return best
end

local function impact(self,p,damage)
	local d=DamageInfo()
	d:SetDamage(damage)
	d:SetAttacker(self)
	d:SetInflictor(self)
	d:SetDamageType(DMG_CRUSH)
	p:TakeDamageInfo(d)
end
local function swat(self,p)
	local dir=flat(p:GetPos()-self:GetPos()):GetNormalized()+UP
	if p:IsPlayer() then
		impact(self,p,10)
		p:SetVelocity(dir*300)
	else
		if p.Attacking then p:ShakeOff() end
		local purple = p.Color==4
		if not purple and p.Level>0 then p:SetLevel(0) end
		if IsValid(p.Phys) then p.Phys:SetVelocity(dir*(purple and 200 or 600)) end
		impact(self,p,purple and 1 or 10)
	end
end

function ENT:Release(flick)
	for _,p in ipairs(self:GetChildren()) do
		if p.Attacking and p.AttackTarget==self then
			-- Closing the belly shakes riders loose without a claw hit.
			if flick then p:ShakeOff() else p:Drop() end
		end
	end
	self.Latched = {}
	self:SetNWInt("PikminBossStuck",0)
end

-- The two body hit spheres ride on the animated stomach bone.
function ENT:Expose(open)
	self:SetNW2Bool("CrawExposed",open)
	self.PikIgnore = not open
	self:SetNotSolid(not open)
	if not open then self:Release(self:Health()>0) end
end
function ENT:Belly()
	local a,id,att=at(self,"belly")
	local b,id2,att2=at(self,"belly2")
	local mid=(a+b)*0.5-self:GetPos()
	local half=Vector(54,54,46)
	self:SetCollisionBounds(mid-half,mid+half)
	for i=PikminCount,1,-1 do
		local p=PikminList[i]
		if live(p) and not p.Attacking and (p.Thrown or p.IsGroundPounding) then
			local pos=p:WorldSpaceCenter()
			if math.min(pos:DistToSqr(a),pos:DistToSqr(b))<65^2 then p:StartTouch(self) end
		end
	end
	local stuck,count={},0
	for _,p in ipairs(self:GetChildren()) do
		if p.Attacking and p.AttackTarget==self then
			if not self.Latched[p] and att and att2 then
				local pos=p:WorldSpaceCenter()
				local near=pos:DistToSqr(a)<pos:DistToSqr(b)
				local bone=near and att or att2
				local offset=pos-bone.Pos
				offset.z=math.max(6,offset.z)
				local l=WorldToLocal(bone.Pos+offset:GetNormalized()*51,angle_zero,bone.Pos,bone.Ang)
				p:SetParent(self,near and id or id2)
				p:SetLocalPos(l)
				p:SetLocalAngles((-l):Angle())
			end
			stuck[p]=true
			count=count+1
		end
	end
	self.Latched=stuck
	self:SetNWInt("PikminBossStuck",count)
end
hook.Add("EntityTakeDamage","PikminCrawbsterDamage",function(ent,dmg)
	if ent:GetClass()~="pikmin_segmented_crawbster" then return end
	dmg:SetDamageForce(vector_origin)
	if ent.PikIgnore or ent:Health()<=0 then return true end
	local p=dmg:GetInflictor()
	if IsValid(p) and p:GetClass()=="pikmin" and p:GetParent()~=ent then
		local pos=p:WorldSpaceCenter()
		if not ent.Latched[p] and math.min(pos:DistToSqr(at(ent,"belly")),pos:DistToSqr(at(ent,"belly2")))>68^2 then return true end
	end
	if dmg:GetDamage()>0 and CurTime()>=(ent.NextSpark or 0) then
		ent.NextSpark=CurTime()+0.1
		fx({0x2A5},(at(ent,"core")))
	end
	if dmg:GetDamage()>=ent:Health() then
		ent:SetHealth(0)
		dmg:SetDamage(0)
		return true
	end
end)

local function obstacle(e)
	return e:GetClass()=="prop_physics" or e:GetClass()=="prop_dynamic" or e:GetClass()=="prop_static"
end
local function floorAt(pos)
	local tr=util.TraceLine({start=pos+UP*45,endpos=pos-UP*100,mask=MASK_SOLID_BRUSHONLY})
	if tr.Hit and not tr.StartSolid and (not tr.HitNormal or tr.HitNormal.z>0.65) then return tr.HitPos end
end

function ENT:DropDebris()
	local target=self:Nearest(1000,true)
	local center=target and target:GetPos() or self.Home
	local base=math.Rand(0,180)
	local function drop(pos,egg)
		local floor=floorAt(pos)
		if not floor then return end
		local ceiling=util.TraceLine({start=floor+UP*5,endpos=floor+UP*1205,mask=MASK_SOLID_BRUSHONLY})
		local height=ceiling.Hit and ceiling.HitPos.z-floor.z-105 or 1100
		if height<80 then return end
		local obj=ents.Create("pikmin_crawbster_drop")
		if not IsValid(obj) then return end
		obj:SetPos(floor)
		obj:SetAngles(Angle(0,math.Rand(0,360),0))
		obj:SetOwner(self)
		obj:SetModel("models/pikmin/enemies/crawbster_"..(egg and "egg" or "rock")..".mdl")
		obj:SetDropHeight(height)
		obj:SetDropTime(CurTime()+math.Rand(0,1.5))
		obj:SetEggDrop(egg)
		obj:Spawn()
		self:DeleteOnRemove(obj)
	end
	for j=0,9 do
		local offset=j==0 and 0 or j<4 and 140 or 280
		local angle=base+(j<4 and 120*j+math.Rand(0,57) or 60*j+29+math.Rand(0,29))
		drop(center+Angle(0,angle,0):Forward()*(offset+math.Rand(0,30)),false)
	end
	local following=0
	for i=1,PikminCount do
		local p=PikminList[i]
		if live(p) and IsValid(p.Olimar) and not p.Dismissed then following=following+1 end
	end
	if following>0 and math.Rand(0,1)<following/PikminCount then drop(self.Home,true) end
end

function ENT:Crush()
	local center=self:GetPos()
	local function under(p,r)
		local v=p:GetPos()-center
		return v.z>=-18 and v.z<55 and flat(v):LengthSqr()<r*r
	end
	for i=PikminCount,1,-1 do
		local p=PikminList[i]
		if live(p) and not p.Thrown and not p.Attacking and p.Color~=7 and p.Color~=8 and under(p,104) then
			p:Squish(self)
		end
	end
	for _,p in player.Iterator() do
		if captain(p) and under(p,120) and (self.Pressed[p] or 0)<=CurTime() then
			self.Pressed[p]=CurTime()+1
			impact(self,p,10)
		end
	end
end

function ENT:Swing()
	local hand=at(self,"hand")
	local wrist=at(self,"wrist")
	local arm=at(self,"arm")
	local tr=util.TraceLine({start=self.LastHand or wrist,endpos=hand,mask=MASK_SOLID,filter=obstacle})
	self.LastHand=hand
	if tr.Hit and tr.HitNormal.z<0.6 then
		fx({0x2AD},tr.HitPos)
		cue(self,"slam")
		shake(tr.HitPos,5)
		self:Enter("wait")
		return
	end
	local function hit(p)
		if self.Swatted[p] then return end
		local pos=p:WorldSpaceCenter()
		local segment=hand-wrist
		local t=math.Clamp((pos-wrist):Dot(segment)/math.max(1,segment:LengthSqr()),0,1)
		if pos:DistToSqr(wrist+segment*t)<70^2 or pos:DistToSqr(arm)<55^2 then
			self.Swatted[p]=true
			swat(self,p)
		end
	end
	for _,p in player.Iterator() do if captain(p) then hit(p) end end
	for i=PikminCount,1,-1 do
		local p=PikminList[i]
		-- Do not catch riders still tumbling from this boss's recovery.
		if live(p) and not (p.ShakingOff and p.ShakeOffPrevTarget==self) then hit(p) end
	end
end

-- Resolve ground and walls explicitly so the roll works on maps without a navmesh.
function ENT:Travel(dt)
	local rolling=self.Rolling
	local target=self:Nearest(rolling and 2400 or 1000,rolling)
	local pos=self:GetPos()
	local goal=target and target:GetPos() or (rolling and pos+self:GetForward()*400 or self.Goal)
	local delta=flat(goal-pos)
	local yaw=self:GetAngles().y
	local angle=math.NormalizeAngle(delta:Angle().y-yaw)
	local rate=rolling and 3 or 5
	local turn=math.Clamp(angle*(rolling and 0.03 or 0.05),-rate,rate)*dt*30
	self:SetAngles(Angle(0,yaw+turn,0))
	if not rolling then
		if target and math.abs(angle)<=15 and delta:LengthSqr()<600^2 then self.NextState="attack" return end
		if not target and (delta:LengthSqr()<55^2 or self.Elapsed>10) then self.NextState="wait" return end
		if math.abs(angle)>(target and 15 or 30) then return end
	end
	local dir=self:GetForward()
	local step=dir*((rolling and 400 or 100)*dt)
	local radius=rolling and 112 or 85
	local tr=util.TraceHull({start=pos,endpos=pos+step,mins=Vector(-radius,-radius,26),
		maxs=Vector(radius,radius,rolling and 215 or 148),mask=MASK_SOLID,filter=obstacle})
	if tr.Hit or tr.StartSolid then
		local normal=tr.HitNormal or -dir
		-- The curl widens the hull. Resolve close walls from the center
		-- instead of letting a starting overlap carry the boss through them.
		if tr.StartSolid then
			local probe=util.TraceLine({start=pos+UP*85,endpos=pos+UP*85+dir*(radius+step:Length()),
				mask=MASK_SOLID,filter=obstacle})
			if probe.Hit and not probe.StartSolid then
				normal=probe.HitNormal
				tr.HitPos=probe.HitPos+normal*radius-UP*85
			else
				if rolling then self.RollTime=15 else self.NextState="wait" end
				return
			end
		end
		if rolling and dir:Dot(normal)<-0.5 then
			fx({0x2A3,0x2A4},tr.HitPos-normal*radius+UP*95,1,normal)
			self:Enter("turn")
			return
		elseif rolling then
			self.RollTime=self.RollTime+dt*4
			step=step-normal*step:Dot(normal)
			local slide=util.TraceHull({start=pos,endpos=pos+step,mins=Vector(-radius,-radius,26),
				maxs=Vector(radius,radius,215),mask=MASK_SOLID,filter=obstacle})
			if slide.Hit or slide.StartSolid then return end
		else self.NextState="wait" return end
	end
	local floor=floorAt(pos+step)
	if floor then self:SetPos(floor) elseif rolling then self.RollTime=15 else self.NextState="wait" end
	if rolling then
		self.RollTime=self.RollTime+dt
		self:Crush()
	end
end

local last={fly=89,wait=39,move=19,attack=139,turn=116,recover=22,attack_2=82,dead=179}
local keys={
	fly={{13,"landFX"},{14,"land"},{30,"intro"},{35,"bounce"},{36,"slam",100,0.79},{40,"wait",80}},
	wait={{1,"wait"}},move={{1,"move"},{8,"foot"},{9,"slam",120,0.55}},
	attack={{1,"curl"},{6,"bounce"},{7,"slam",100,0.55},{17,"charge"},{23,"roll"},
		{105,"uncurl"},{118,"bounce"},{120,"land",90,0.79}},
	turn={{1,"crash"},{10,"struggle"},{32,"open"},{108,"close"},{110,"swing",120,0.87},
		{114,"flip"},{116,"slam",120,0.75}},
	recover={{2,"recoverLoop"},{6,"move",70},{15,"quiet"},{20,"flick"}},
	attack_2={{1,"wait",140},{26,"swat"},{26,"swing"},{32,"stop"},{38,"swat"},{43,"swing"},
		{50,"stop"},{57,"swat"},{60,"swing"},{65,"stop"}},
	dead={{1,"dead"},{32,"steam"},{40,"burst"},{50,"thud",60,0.75}}
}
function ENT:Enter(state)
	self:Loop()
	if self.Rolling then self:SetNW2Bool("CrawRolling",false) end
	self.Rolling,self.Swatted,self.NextState=false,nil,nil
	self.State,self.Frame,self.Elapsed=state,0,0
	self:ResetSequence(self:LookupSequence(state=="stay" and "fly" or state))
	self:ResetSequenceInfo()
	self:SetPlaybackRate(0)
	self:SetCycle(0)
	if state=="fly" then
		self:SetNW2Bool("CrawHidden",false)
		self:DrawShadow(true)
	elseif state=="move" then
		self.Goal=self.Home+Angle(0,math.Rand(0,360),0):Forward()*math.Rand(200,300)
	elseif state=="attack" then
		self:SetNWString("PikminBossMusicState","prep")
	elseif state=="turn" then
		shake(self:GetPos(),9)
		self:SetNWString("PikminBossMusicState","main")
		self:DropDebris()
	elseif state=="dead" then
		self.Dying=true
		self:Expose(false)
		self:SetNWBool("PikminBossActive",false)
		self:SetNWBool("PikminBossDefeated",true)
		self:SetNW2Bool("PikminLifeHidden",true)
	end
end

function ENT:Event(name,pitch,vol)
	local pos=self:GetPos()
	if name=="landFX" then
		fx({0x2B1,0x2B2,0x2B3},pos)
		shake(pos,7)
	elseif name=="intro" then self:SetNWString("PikminBossMusicState","intro")
	elseif name=="foot" then fx({0x53},(at(self,"wrist")),0.68)
	elseif name=="roll" then
		self.Rolling,self.RollTime,self.Pressed=true,0,{}
		self:SetNW2Bool("CrawRolling",true)
		self:Loop("roll")
	elseif name=="open" then
		self.Latched={}
		self:Expose(true)
		self:SetNW2Bool("PikminLifeHidden",false)
	elseif name=="close" then self:Loop() self:Expose(false)
	elseif name=="flip" then fx({0x2AB,0x2AC},pos) shake(pos,5)
	elseif name=="recoverLoop" then self:Loop("recover")
	elseif name=="quiet" then self:Loop()
	elseif name=="swat" then self.Swatted={} self.LastHand=nil
	elseif name=="stop" then self.Swatted=nil shake(pos,3)
	elseif name=="steam" then fx({0x2A8},(at(self,"core")))
	elseif name=="burst" then fx({0x2A6,0x2A7},(at(self,"core"))) shake(pos,7)
	elseif name=="dead" then sound.Play(SND.."dead.wav",pos,88,100,1)
	elseif name=="bounce" or name=="struggle" or name=="charge" or name=="flick" then
		fx({0x53},pos,1.3)
		shake(pos,4)
		if name=="struggle" then self:Loop("struggle")
		elseif name=="charge" then self:SetNWString("PikminBossMusicState","attack")
		elseif name=="flick" then
			self:SetNWString("PikminBossMusicJumpTo","flick")
			self:SetNWInt("PikminBossMusicJump",self:GetNWInt("PikminBossMusicJump",0)+1)
		end
	else cue(self,name,pitch,vol) end
end

function ENT:FinishDeath()
	local body=ents.Create("prop_physics")
	if IsValid(body) then
		body:SetModel(self.CarcassModel)
		body:SetPos(self:GetPos())
		body:SetAngles(self:GetAngles())
		self:SetNotSolid(true)
		body:Spawn()
		if IsValid(body) then
			body.CarryOnion=true
			PikminPrepareCarcass(body,20,30,30)
			TransferUndoAndCleanup(self,body)
		end
	end
	self:Remove()
end

function ENT:Animate(dt)
	local state=self.State
	local old=self.Frame
	local frame=math.min(last[state],old+dt*30)
	self.Frame=frame
	self:SetCycle(frame/last[state])
	for _,k in ipairs(keys[state]) do
		if old<k[1] and frame>=k[1] then self:Event(k[2],k[3],k[4]) end
	end
	if state=="attack" and old<100 and frame>=100 then
		if self.RollTime<15 then self.Frame=frame-50
		else
			self.Rolling=false
			self:SetNW2Bool("CrawRolling",false)
			self:Loop()
			self:SetNWString("PikminBossMusicState","main")
		end
	elseif state=="turn" and old<81 and frame>=81 and self.Elapsed<7.5 and self:Health()>0 then
		self.Frame=frame-49
	end
	if self.Swatted then self:Swing() end
	if self.State~=state or frame<last[state] then return end
	if state=="dead" then self:FinishDeath()
	elseif state=="turn" then self:Enter(self:Health()<=0 and "dead" or "recover")
	elseif state=="recover" then
		self:SetAngles(Angle(0,self:GetAngles().y+180,0))
		self:Enter("attack_2")
	elseif state=="move" then
		if self.NextState then self:Enter(self.NextState) else self.Frame=0 end
	elseif state=="fly" or state=="wait" then
		local target=self:Nearest(1000)
		if target then
			local delta=flat(target:GetPos()-self:GetPos())
			local angle=math.NormalizeAngle(delta:Angle().y-self:GetAngles().y)
			self:Enter(math.abs(angle)<15 and delta:LengthSqr()<600^2 and "attack" or "move")
		elseif state=="fly" then self:Enter("wait")
		elseif self.Elapsed>=3 then self:Enter("move")
		else self.Frame=0 end
	else self:Enter("wait") end
end

function ENT:Think()
	local now=CurTime()
	local dt=math.Clamp(now-self.LastThink,0,0.1)
	self.LastThink=now
	if self.Dying or not disabled:GetBool() then
		self.Elapsed=self.Elapsed+dt
		if self.State=="stay" then
			if not self.ShadowSize and self:Nearest(300) then
				self.ShadowSize=0
				cue(self,"fall")
			end
			if self.ShadowSize then
				self.ShadowSize=self.ShadowSize+dt*0.6
				self:SetNW2Float("CrawShadow",self.ShadowSize)
				if self.ShadowSize>=1 then self:Enter("fly") end
			end
		else
			if self.State=="move" or self.Rolling then self:Travel(dt) end
			self:Animate(dt)
			if not IsValid(self) then return end
			if not self.PikIgnore and self:Health()>0 then self:Belly() end
			self:SetNW2Float("PikminLifeRatio",math.max(0,self:Health()/HP))
		end
	end
	self:NextThink(now)
	return true
end
function ENT:RunBehaviour() while true do coroutine.wait(1) end end
function ENT:BodyUpdate() end
function ENT:OnKilled() self:SetHealth(0) end
function ENT:OnRemove()
	self:Loop()
	self:Release(false)
end
