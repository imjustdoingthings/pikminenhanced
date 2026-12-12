AddCSLuaFile()

ENT.Type = "nextbot"
ENT.Base = "base_nextbot"
ENT.PrintName = "#pikmin_man_at_legs"
ENT.Category = "#pikmin"
ENT.SubCategory = "#pikmin.enemies"
ENT.Spawnable = true
ENT.PikminEnemy = true
ENT.PikminBoss = true
ENT.Model = "models/pikmin/enemies/man_at_legs.mdl"
ENT.LifeGaugeHeight = 330
ENT.RenderGroup = RENDERGROUP_BOTH

local FX = "man_at_legs"
local SND = "pikmin/enemies/"..FX.."/"
local UP = Vector(0,0,1)
ENT.Walker = {
	name=FX, hp=2800, radius=60, territory=1600, sight=1200, landingDamage=0.25,
	-- Source units from the first idle pose; limit stride distance to keep the trailing foot in reach.
	upper=141.074, lower=198.376, stance=228.3, sole=6.1, travel=145, turn=45,
	gait={speed=9, slow=-0.1, min=-2, accel=0.5, height=80},
	customDraw=true, footDebris=true, scales="pikmin_houdai_scales.lua", pose={stay="landing",stride="wait"},
	sounds={"metal","bare","b1","b2","b3","m1","m2","m3","steam","vent","wait","flick",
		"dead","explode","shot","impact","open","close","set","motor","beam","waterhit",
		"water","splash","swing","bomb","rumble","charge","smoke"}
}
if SERVER then
	AddCSLuaFile("pikmin_long_legs.lua")
	AddCSLuaFile(ENT.Walker.scales)
end
include("pikmin_long_legs.lua")

local setup = ENT.SetupDataTables
function ENT:SetupDataTables()
	setup(self)
	self:NetworkVar("Vector",4,"SightPoint")
	self:NetworkVar("Bool",0,"Tracking")
end

local function at(self,name)
	local id = self:LookupAttachment(name)
	local a = id and id>0 and self:GetAttachment(id)
	return a and a.Pos or self:GetPos()
end

-- Man-at-Legs shots move as points with a bright head and trailing stripe; the server checks hits in flight.
local SPEED = 1200
local MESSAGE = "PikminHoudaiShell"
local LIFETIME = 4
if CLIENT then
	local shells = {}
	local def = include("pikmin_fx/man_at_legs.lua")[0x9B]
	local tailTime = def.childShape.life / 30
	local function sprite(index)
		local tex = string.lower(def.textures[index+1])
		return CreateMaterial("houdai_"..tex,"UnlitGeneric",{
			["$basetexture"]="effects/pikmin/jpa/"..tex,
			["$vertexalpha"]=1, ["$vertexcolor"]=1, ["$additive"]=1, ["$nocull"]=1
		})
	end
	local head = sprite(def.baseShape.texIdx)
	local stripe = sprite(def.childShape.texIdx)
	local size = def.baseShape.baseSize[1]*100
	local orange = Color(unpack(def.baseShape.colorEnv))
	local yellow = Color(unpack(def.baseShape.colorPrm))

	net.Receive(MESSAGE,function()
		local id = net.ReadUInt(16)
		local pos = net.ReadVector()
		if net.ReadBool() then
			shells[id] = {start=pos,dir=net.ReadNormal(),born=CurTime()}
		elseif shells[id] then
			shells[id].hit = pos
			shells[id].ended = CurTime()
		end
	end)

	hook.Add("PostDrawTranslucentRenderables",MESSAGE,function(depth,sky,sky3d)
		if depth or sky or sky3d then return end
		local now = CurTime()
		for id,s in pairs(shells) do
			local age = now-s.born
			local fade = s.ended and (now-s.ended)/tailTime or 0
			if fade>=1 or age>LIFETIME+tailTime then
				shells[id] = nil
			else
				local pos = s.hit or s.start+s.dir*(age*SPEED)
				local length = math.min((pos-s.start):Length(),tailTime*SPEED)*(1-fade)
				local c = def.childShape.colorPrm
				render.SetMaterial(stripe)
				render.DrawBeam(pos,pos-s.dir*length,size*def.childShape.globalScale2D[1],0,1,
					Color(c[1],c[2],c[3],c[4]*(1-fade)))
				if not s.hit then
					render.SetMaterial(head)
					render.DrawSprite(pos,size*1.5,size*1.5,orange)
					render.DrawSprite(pos,size,size,yellow)
				end
			end
		end
	end)
else
	util.AddNetworkString(MESSAGE)
end

if CLIENT then
	local beam = Material("cable/redlaser")
	local glow = Material("sprites/light_glow02_add")
	local red = Color(255,45,24,225)
	local pose = ENT.PoseLegs
	function ENT:PoseLegs()
		-- The idle clip plants all four feet while twisting the hips.
		if self:GetSequenceName(self:GetSequence())=="stride" then pose(self) end
		if not self:GetTracking() then return end
		local id = self:LookupBone("gun")
		local m = id and self:GetBoneMatrix(id)
		if m then
			m:SetAngles((self:GetSightPoint()-m:GetTranslation()):Angle())
			self:SetBoneMatrix(id,m)
		end
	end

	function ENT:Draw() self:DrawModel() end
	function ENT:DrawTranslucent()
		if not self:GetTracking() then return end
		local origin,point = at(self,"pivot"),self:GetSightPoint()
		render.SetMaterial(beam)
		render.DrawBeam(origin,point,2,0,1,red)
		render.SetMaterial(glow)
		render.DrawSprite(point+(origin-point):GetNormalized()*2,16,16,red)
	end

	-- Keep continuous emitters attached even when the model changes sequence.
	function ENT:Think()
		if not PikminJPA then return end
		local seq = self:GetSequenceName(self:GetSequence())
		local frame = self:GetCycle()*(seq=="landing" and 229 or 84)
		local dead = seq=="dead"
		local chimney = dead or seq=="landing" and frame>=54 and frame<84
			or seq=="flick" and frame>=40 and frame<68
		self.Vents = self.Vents or {}
		local function toggle(name,id,enabled)
			local key = name..id
			local em = self.Vents[key]
			if enabled and not em then
				self.Vents[key] = PikminJPA.Create(FX,id,self:GetPos(),{ent=self,attachment=name})
			elseif not enabled and em then
				em:Stop()
				self.Vents[key] = nil
			end
		end
		local smoke = not dead and self:GetNW2Float("PikminLifeRatio",1)<0.35
		for i=1,3 do
			toggle("vent"..i,0x20B,not dead)
			toggle("vent"..i,0x20D,chimney)
			toggle("leg"..i.."_2",0x27,smoke)
		end
		toggle("orb",0x20C,not dead and seq~="stay" and seq~="landing")
		if dead and not self.DeathFX then
			self.DeathFX = true
			PikminJPA.CreateSet(FX,{0x200,0x201,0x202},self:GetPos(),{ent=self,attachment="orb"})
		end
	end
	function ENT:OnRemove()
		for _,em in pairs(self.Vents or {}) do em:Stop() end
	end
	return
end

local function fx(ids,pos,dir)
	if PikminJPA then PikminJPA.Play(FX,ids,pos,1,dir) end
end
local function wet(pos)
	return bit.band(util.PointContents(pos+UP*3),CONTENTS_WATER)~=0
end
local function cue(self,name,pitch)
	self:EmitSound(SND..name..".wav",85,pitch or 100,1,CHAN_AUTO)
end
function ENT:Loop(name,pitch,volume)
	local patch = self.Loops[name]
	if not pitch then
		if patch then patch:Stop() self.Loops[name] = nil end
	elseif not patch then
		patch = CreateSound(self,SND..name..".wav")
		if patch then
			self.Loops[name] = patch
			patch:SetSoundLevel(85)
			patch:PlayEx(volume or 1,pitch)
		end
	end
end
function ENT:StopLoops()
	for name in pairs(self.Loops) do self:Loop(name) end
	self:SetTracking(false)
end
local serial = 0
local function announce(shell,dir)
	net.Start(MESSAGE)
	net.WriteUInt(shell.id,16)
	net.WriteVector(shell.pos)
	net.WriteBool(dir~=nil)
	if dir then net.WriteNormal(dir) end
	net.Broadcast()
end

function ENT:OnRemove()
	for _,shell in ipairs(self.Shells or {}) do announce(shell) end
	if self.Loops then self:StopLoops() end
	self:Release(false)
end

local init,woken,enter,event = ENT.Initialize,ENT.Woken,ENT.Enter,ENT.Event
function ENT:Initialize()
	self.Shells = {}
	self.Loops = {}
	self.QuietTime = 0
	init(self)
	self.PikIgnore = false
	self:SetNotSolid(false)
	self:DrawShadow(true)
	self:UpdateOrb()
end
function ENT:WalkerHit() self.QuietTime = 0 end
function ENT:Woken() return self:Health()<self.Walker.hp or woken(self) end
function ENT:ShouldFlick()
	local n = self:GetNWInt("PikminBossStuck",0)
	return n>0 and cvars.Bool("pik_shakeoff",true) and self.Hits>(n<30 and 10 or n<37 and 15 or n<50 and 25 or 30)
end

function ENT:Lift(i)
	self.ActiveLeg,self.Ratio,self.Accel = i,0,0
	self.From = self.Feet[i]
	local hp = self:Health()/self.Walker.hp
	cue(self,(i==1 and "m" or "b")..(hp<0.175 and 3 or hp<0.35 and 2 or 1))
end
function ENT:FootDown(pos,i)
	local metal = (i or self.ActiveLeg)==1
	local water = wet(pos)
	if metal then
		fx(water and {0x28,0x29,0x2A} or {0x115,0x116},pos)
	else
		if PikminJPA then PikminJPA.Play(FX,water and {0x54,0x55,0x56} or {0x53},pos,0.3) end
		if self.Smoking then fx({0x203},at(self,"leg"..(i or self.ActiveLeg).."_2")) end
	end
	if water then sound.Play(SND..(metal and "splash" or "water")..".wav",pos,83,metal and 80 or 120,1) end
	sound.Play(SND..(metal and "metal" or "bare")..".wav",pos,83,100,1)
end

function ENT:Enter(state)
	self:StopLoops()
	enter(self,state)
	if state=="landing" then
		self:SetNW2Bool("PikminLifeHidden",false)
		self:Loop("steam",90,0.63)
		self:Loop("rumble",21)
		fx({0x206,0x207,0x208,0x209},self:GetPos())
		util.ScreenShake(self:GetPos(),3,6,1,1000)
	elseif state=="wait" then
		self.Duration = math.Rand(1.5,3)
		cue(self,"wait")
	elseif state=="stride" then
		self.Duration = math.Rand(3.5,7)
	elseif state=="attack" then
		self.Phase = "open"
		self.QuietTime = 0
		self:SetNWString("PikminBossMusicState","prep")
		cue(self,"open")
		fx({0x20A},at(self,"head"))
	elseif state=="dead" then
		for i=1,4 do
			for j=1,2 do fx({0x1C},at(self,"leg"..i.."_"..j)) end
			if i<=3 then fx({0x1D},at(self,"leg"..i.."_2")) end
		end
	end
end

local ignore = GetConVar("ai_ignoreplayers")
local function eligible(p,self)
	return IsValid(p) and not p.Dead and not p.IsHeldForThrow and not p:GetBuried()
		and not p:GetCrushed() and p:GetParent()~=self
end
function ENT:Track(dt)
	local origin = at(self,"pivot")
	local best,dist = nil,1600^2
	local function consider(p)
		local d = self.Center:DistToSqr(p:GetPos())
		if d<dist then best,dist = p,d end
	end
	if not ignore:GetBool() then
		for _,p in player.Iterator() do
			if p:Alive() and not p:GetNWBool("ispikmin") then consider(p) end
		end
	end
	for i=1,PikminCount do
		local p = PikminList[i]
		if eligible(p,self) then consider(p) end
	end
	if best then
		self.Goal = best:WorldSpaceCenter()
		self.Search = 0
	elseif not self.Goal or self.Search<=0 then
		self.Search = 1
		self.Goal = self.Center+Angle(0,math.Rand(0,360),0):Forward()*math.Rand(100,1600)
	else
		self.Search = self.Search-dt
	end
	self.Focus = LerpVector(1-math.exp(-5*dt),self.Focus or self.Goal,self.Goal)
	-- Clip the warning line now. Each moving shell tests the world again during flight.
	local tr = util.TraceLine({start=origin,endpos=self.Focus,filter=self,mask=MASK_SHOT})
	self:SetSightPoint(tr.HitPos)
	return origin
end

function ENT:Pulse(origin)
	self:Release(true)
	local function jitter() return math.Rand(-0.004,0.004) end
	local dir = ((self.Focus-origin):GetNormalized()+Vector(jitter(),jitter(),jitter())):GetNormalized()
	serial = (serial+1)%65536
	local shell = {id=serial,pos=origin,dir=dir,last=CurTime(),expires=CurTime()+LIFETIME,ignore={self}}
	self.Shells[#self.Shells+1] = shell
	local flash = origin+dir*42
	sound.Play(SND.."shot.wav",flash,85,100,1)
	fx({0x9C,0x9D,0x9E,0x247},flash,dir)
	-- Check the initial offset too, so close cover cannot be skipped.
	if self:MoveShell(shell,90) then
		announce(shell,dir)
	else
		table.remove(self.Shells)
	end
end

local extent = Vector(20,20,20)
-- Test one shell radius below each creature's center so a hull sweep doesn't clip the floor before small Pikmin.
local function checkPikmin(self,shell,finish,direct)
	local start = shell.pos-UP*20
	local length = (finish-shell.pos):Length()
	if length<=0 then return end
	-- Die unregisters Pikmin, so iterate the packed list backwards.
	for i=PikminCount,1,-1 do
		local p = PikminList[i]
		if p~=direct and IsValid(p) and p:GetPos():DistToSqr(start)<=(length+20)^2 and eligible(p,self) then
			local pos = p:GetPos()
			local along = math.Clamp((pos-start):Dot(shell.dir),0,length)
			local closest = start+shell.dir*along
			if pos:DistToSqr(closest)<=20*20 then
				-- Only count contact on the exposed side of props and walls.
				local tr = util.TraceLine({start=closest+UP*20,endpos=p:WorldSpaceCenter(),
					mask=MASK_SOLID,filter=shell.ignore})
				if not tr.Hit or tr.Entity==p then p:Die() end
			end
		end
	end
end

function ENT:MoveShell(shell,distance)
	local dest = shell.pos+shell.dir*distance
	-- Like the original, a shell can cross several creatures before hitting terrain.
	-- Ignore each contacted actor for the remainder of this shell's flight.
	for i=1,128 do
		local tr = util.TraceHull({start=shell.pos,endpos=dest,mins=-extent,maxs=extent,
			filter=shell.ignore,mask=MASK_SHOT})
		-- Leave the traced entity for the direct contact handler below.
		checkPikmin(self,shell,tr.Hit and tr.HitPos or dest,tr.Entity)
		if not tr.Hit then
			shell.pos = dest
			local delta = dest-self:GetPos()
			return math.abs(delta.x)<=3000 and math.abs(delta.y)<=3000 and math.abs(delta.z)<=2000
		end
		shell.pos = tr.HitPos
		if tr.HitSky then return false end
		local p = tr.Entity
		local valid = IsValid(p)
		local pik = valid and p:GetClass()=="pikmin"
		local captain = valid and p:IsPlayer()
		if not (pik or captain or (valid and p.PikminEnemy)) then
			local water = wet(shell.pos-UP*20)
			local wall = tr.HitNormal and tr.HitNormal.z<0.5
			local pos = shell.pos-(tr.HitNormal or UP)*20
			fx(water and {0x97,0x98,0x99,0x9A} or wall and {0x91,0x92,0x93}
				or tr.MatType==MAT_METAL and {0x94,0x95,0x96} or {0x8D,0x8E,0x8F,0x90},pos,tr.HitNormal)
			sound.Play(SND..(water and "waterhit" or "impact")..".wav",pos,80,100,1)
			return false
		end
		shell.ignore[#shell.ignore+1] = p
		if pik then
			if eligible(p,self) then p:Die() end
		elseif (captain and not ignore:GetBool() and p:Alive()
			and not p:GetNWBool("ispikmin")) or p.PikminEnemy then
			local damage = DamageInfo()
			damage:SetAttacker(self)
			damage:SetInflictor(self)
			damage:SetDamageType(DMG_GENERIC)
			damage:SetDamage(captain and 10 or 500)
			p:TakeDamageInfo(damage)
		end
	end
	return false
end

local walkerThink = ENT.Think
function ENT:Think()
	local now = CurTime()
	for i=#self.Shells,1,-1 do
		local shell = self.Shells[i]
		local distance = (now-shell.last)*SPEED
		shell.last = now
		if now>=shell.expires or not self:MoveShell(shell,distance) then
			announce(shell)
			table.remove(self.Shells,i)
		end
	end
	return walkerThink(self)
end

-- firing sequence holds at 33, loops 34..38, then holds at 39 before retracting
function ENT:AttackFrame(dt)
	local phase = self.Phase
	local frame = self.Frame+dt*30
	if phase=="open" then
		if frame<33 then return frame end
		self.Phase,self.Timer = "lock",2
		self.Goal,self.Focus = nil,self.Center+self:GetForward()*100
		self:Track(dt)
		self:SetTracking(true)
		self:Loop("motor",100)
		self:Loop("beam",100)
		return 33
	elseif phase=="close" then
		return frame
	elseif phase=="return" then
		self.Timer = self.Timer-dt
		if self.Timer>0 then return 39 end
		self.Phase = "close"
		self:Loop("motor")
		return 39
	end
	local origin = self:Track(dt)
	self.Timer = self.Timer-dt
	if phase~="lock" then
		self.Remaining = self.Remaining-dt
		if self.Remaining<=0 then
			self.Phase,self.Timer = "return",2
			self:SetTracking(false)
			self:Loop("beam")
			self:Loop("motor",100)
			self:SetNWString("PikminBossMusicState","main")
			return 39
		end
	end
	if phase=="lock" or phase=="pause" then
		if self.Timer>0 then return self.Frame end
		if phase=="lock" then
			self.Remaining = 7
			self:SetNWString("PikminBossMusicState","attack")
		end
		self.Phase,self.Timer = "burst",math.Rand(0.5,2.5)
		self:Loop("motor")
		return 34
	end
	if self.Frame<35 and frame>=35 then self:Pulse(origin) end
	if frame>=37 and self.Timer<=0 and self.Remaining>1 then
		self.Phase,self.Timer = "pause",math.Rand(0.06,1)
		self:Loop("motor",100)
		return 37
	end
	if frame>=38 then
		frame = frame-4
		if frame>=35 then self:Pulse(origin) end
	end
	return frame
end

local last = {landing=229,wait=39,flick=84,attack=69,dead=139}
local keys = {
	landing={{54,"vent"},{54,"release"},{58,"steam"},{59,"steam",100},{96,"m3",79},
		{100,"release"},{100,"rise",1},{130,"release"},{130,"plant"},{130,"rise",3},{130,"rise",2},
		{145,"b3",69},{150,"release"},{150,"debris"},{150,"rise",4},{176,"bare"},
		{185,"b3",65},{198,"bare"},{200,"b3",67},{215,"bare"}},
	wait={},
	flick={{2,"flick"},{39,"swing",81},{40,"vent",146},{45,"shake"}},
	attack={{1,"set"},{41,"set"},{48,"close"}},
	dead={{1,"bomb",220},{2,"dead"},{2,"vent",149},{6,"bomb",220},{11,"bomb",220},
		{16,"bomb",220},{16,"charge",26},{138,"charge"}}
}
function ENT:Event(name,arg)
	if name=="release" then self:Release(true)
	elseif name=="shake" or name=="smoke" then event(self,name,arg)
	elseif name=="charge" or name=="steam" then self:Loop(name,arg,name=="charge" and 0.57 or 1)
	elseif name=="rise" then
		local p = at(self,"leg"..arg.."_3")
		fx({0x205},Vector(p.x,p.y,self.Center.z))
	elseif name=="plant" then self:FootDown(at(self,"leg1_3"),1)
	elseif name=="debris" then fx({0x204},at(self,"orb"))
	else cue(self,name,arg) end
end
function ENT:Animate(dt)
	local state = self.State
	if self:Health()<=0 and state~="dead" and state~="landing" then self:Enter("dead") return end
	local old = self.Frame
	self.Frame = math.min(last[state],state=="attack" and self:AttackFrame(dt) or old+dt*30)
	self:SetCycle(self.Frame/last[state])
	for _,key in ipairs(keys[state]) do
		if old<key[1] and self.Frame>=key[1] then self:Event(key[2],key[3]) end
	end
	if self.Frame<last[state] then return end
	if state=="dead" then
		local pos = at(self,"orb")
		sound.Play(SND.."explode.wav",pos,95,100,1)
		fx({0x1F9,0x1FA,0x1FB,0x1FC},pos)
		for i=1,4 do
			for j=1,3 do fx(i==1 and {0x1FE,0x1FF} or {0x1FD},at(self,"leg"..i.."_"..j)) end
		end
		util.ScreenShake(pos,7,8,0.7,1600)
		self:Remove()
	elseif self:Health()<=0 then self:Enter("dead")
	elseif state=="landing" then
		self:Release(true)
		self:PlantFeet()
		self:SetNWString("PikminBossMusicState","intro")
		self:Enter("wait")
	elseif state=="flick" then self:Enter("attack")
	elseif state=="wait" and self:ShouldFlick() then self:Enter("flick")
	elseif state=="wait" and self.QuietTime>40 then self:Enter("attack")
	elseif state=="wait" and self.Elapsed<self.Duration then
		self.Frame = 0
		self:SetCycle(0)
		cue(self,"wait")
	else self:Enter("stride") end
end
