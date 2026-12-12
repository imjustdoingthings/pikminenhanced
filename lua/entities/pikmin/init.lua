AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include("shared.lua")
include("sv_carrot.lua")
include("sv_walker.lua")
include("sv_carry_slots.lua")

-- cache ConVars used in the think loop
local cv_groundpound = GetConVar("pik_purple_groundpound")
local cv_mesh        = GetConVar("piki_mesh")
local cv_mesh_space  = GetConVar("piki_mesh_spacing")
local cv_mesh_shape  = GetConVar("piki_mesh_shape")
local cv_idle        = GetConVar("pik_idle")
local cv_crushing    = GetConVar("pik_enable_crushing")
local cv_whitepoison = GetConVar("pik_white_poisongas")
local cv_lod         = GetConVar("pik_lod")

-- lod distance thresholds for idle dismissed pikmin
local LOD_MID_SQR  = 1500 * 1500
local LOD_FAR_SQR  = 4000 * 4000

-- Don't treat other Pikmin as obstacles to hop over
local function NotPikmin(e) return e:GetClass() ~= "pikmin" end

-- Squad ordering by colour, used to sort the follow formation
-- note: come back to this later for Glow and Ice Pikmin
-- note 2: let's hope that time actually comes if the stupid animations ever port correctly
local MeshColorOrder = {
	[1] = 1, -- Red
	[2] = 2, -- Yellow
	[3] = 3, -- Blue
	[4] = 4, -- Purple
	[5] = 5, -- White
	[7] = 6, -- Winged
	[8] = 7, -- Rock
	[6] = 8, -- Bulbmin
	[9] = 9, -- Mushroom
	[10] = 10 -- Carrot
}

--[[
--//Animations//--
Running (1)
Idle (2)
Thrown (3)
Attacking (4)
Swimming (5)
Drowning (6)
Called (7)
Dismissed (8)
Drinking (9)
Burning (10)
Sway (11)
CarryIdle (12)
CarryRun (13)
--]]

-- 1=Red, 2=Yellow, 3=Blue, 4=Purple, 5=White, 6=Bulbmin, 7=Winged, 8=Rock, 9=Mushroom
local IDLE_ANIMS_STANDARD = { "stemfidget", "stretcharms", "chatting", "lookback", "stretch" }
local IDLE_ANIMS_HEAVY    = { "stemfidget", "stretcharms", "chatting", "sitnstand" }  -- Purple, Rock (there is no lookback animation, their sit replaced)
local IDLE_ANIMS_CARROT   = { "stemfidget", "lookback" }  -- Carrot
local IDLE_ANIMS_WHITE    = { "stemfidget", "stretchcharms", "chatting", "sitnstand" }  -- White (uses stretchcharms, they do not have a lookback animation)

-- Pikmin 1 idle anims
local IDLE_ANIMS_P1 = { "p1_akubi", "p1_chatting", "p1_furimuku", "p1_senobi", "p1_iraira", "p1_aogu" }

-- Which colors use which table
local function GetIdleAnimTable(color, p1)
	if p1 then return IDLE_ANIMS_P1 end
	if color == 4 or color == 8 then return IDLE_ANIMS_HEAVY
	elseif color == 5 then return IDLE_ANIMS_WHITE
	elseif color == 1 or color == 2 or color == 3 then return IDLE_ANIMS_STANDARD
	elseif color == 10 then return IDLE_ANIMS_CARROT
	else return nil  -- other colors use no idle anims for now
	end
end

-- SequenceDuration expects a numeric sequence id, not a name
local function PikSeqDur(self, mdl, anim)
	local id = mdl:LookupSequence(anim)
	if id and id >= 0 then return mdl:SequenceDuration(id) end
	return mdl:SequenceDuration(anim)
end

-- Returns true if this is a "sit" animation that has sitting hold and branch behavior
local function IsSitAnim(anim)
	return anim == "sitnstand"
end

-- Returns true if this is a lookback animation that needs to play forward then backward; so, a ping-pong animation 
local function IsLookbackAnim(anim) return anim == "lookback" or anim == "lookbehind" end

function ENT:SpawnFunction(ply,tr)
	ply:ConCommand("pikmin_menu")
end

--lua_run local ply = ents.FindByClass("player")[1] for i=1,20 do PikminCreate(ply,"",{"red"}) end

--lua_run local count = 0 for _,v in ipairs(ents.FindByClass("pikmin")) do v:Remove() count = count+1 if count >= 20 then break end end

hook.Add("ShouldCollide","PikiCollide",function(ent1,ent2)
	if ent1.PikMdl and ent2.PikMdl then return false end
	if ent1:GetParent() == ent2 or ent2:GetParent() == ent1 then return false end
	if (ent1.Attacking and ent1.AttackTarget == ent2) or (ent2.Attacking and ent2.AttackTarget == ent1) then return false end
	if (ent1.ShakingOff and ent2.PikminEnemy) or (ent2.ShakingOff and ent1.PikminEnemy) then return false end
	if ent1.PikMdl and ent2:IsPlayer() and ent1.Olimar == ent2 then local wep = ent2:GetActiveWeapon() if not IsValid(wep) or wep:GetClass() == "olimar_gun" then return false end end
end)

function ENT:KeyValue(key,value)
	if key == "model" then
		local idx = tonumber(value) or 0
		self.Color = math.floor(idx/3)+1
		self.Level = idx%3
	end
end

function ENT:Initialize()
	PikminRegister(self)
	if PikminCount+math.max(0,PikminSproutCount-1) > PikiMaxField then self:Remove() return end
	self.Color = self.Color or 1
	self:SetModel(ColorCollideTable[self.Color])
	self:SetMoveCollide(MOVECOLLIDE_FLY_SLIDE)
	self:PhysicsInit(SOLID_VPHYSICS)
	self:SetMoveType(MOVETYPE_VPHYSICS)
	self:SetSolid(SOLID_VPHYSICS)
	self:DrawShadow(false)
	self:StartMotionController()
	self:SetCustomCollisionCheck(true)
	local phys = self:GetPhysicsObject()
	self.Phys = phys
	if IsValid(phys) then
		phys:SetBuoyancyRatio(.375)
		phys:Wake()
	end
	self.Level = self.Level or 0
	local mdl = ents.Create("pikmin_model")
	mdl:SetModel(PikiModelPath(self.Color, self.Level, self.P1))
	mdl:SetPos(self:GetPos())
	mdl:SetAngles(self:GetAngles())
	mdl:SetParent(self)
	mdl:Spawn()
	mdl:Activate()
	mdl:SetPikLevel(math.min(2,self.Level))
	mdl:SetPikColor(self.Color)
	self.PikMdl = mdl
	self.WingedIdle = self.Color == 7 and "swimming" or "idle"
	self.PikHP = PikHealth[self.Color]
	self.Damage = PikDamage[self.Color]/PikDamageDivider
	self.Thrown = false
	self.AttackTarget = nil
	self.NextHop = CurTime()
	self.NextObHop = CurTime()
	self.NextAttack = CurTime()
	self.NextAI = CurTime()
	self.ThrowNext = CurTime()
	self.IdleSoundNext = CurTime() + math.random(5, 10)
	self.BaseMoveForce = GetConVar("pik_speed" .. self.Color):GetFloat()
	self.MoveForce = self.BaseMoveForce + self.Level*(self.Color == 5 and 320 or (self.Color == 4 or self.Color == 8) and 150 or 250)
	self.ZForceVector = (self.Color == 4 or self.Color == 8) and Vector(0,0,425) or self.Color == 7 and Vector(0,0,0) or Vector(0,0,325)
	self.JumpVector = Vector(0,0,(self.Color == 4 or self.Color == 8) and 2000 or 1750)
	self.HighJumpVector = self.JumpVector*2
	self.CarryForce = (self.Color == 4 or self.Color == 8) and 4000 or 50
	self.CarryWeight = self.Color == 4 and 10 or 1
	self.Called = false
	if not self.Olimar or self.Dismissed then self:Disband() end
	if self.Olimar and IsValid(self.Olimar) and self.Olimar:GetNWBool("ispikmin") then self:Disband() end
	self:SetOlimar(self.Olimar or NULL)
	--self.DrownCall = nil (used to help with drowning)
	--self.DismissPos = nil (use this to make them disband into groups)
end

function ENT:DisbandCarry()
	local obj = self.CarryObject
	obj.PikIgnore = true
	timer.Simple(0.5,function() if IsValid(obj) then obj.PikIgnore = false end end)
	self:Disband()
end

function ENT:Disband(pos, leader, offset)
	if self.Carrying or self.SlotObject then self:Drop() end
	self.Dismissed = true
	if IsValid(self.Olimar) then self.Olimar.PikiSquadDirty = true end
	self.Olimar = nil
	self:SetOlimar(self)
	self.AttackTarget = nil
	self.PikMdl:SetDismissed(true)
	self.MeshIndex = nil
	self.MeshSquadSize = nil

	-- new disband logic 
	-- Should look significantly better. 
	-- Thank goodness for https://wiki.facepunch.com/gmod/Enums/MASK . lifesaver

	if pos and IsValid(leader) then
		self.DismissTimer = CurTime() + 10
		self.DisbandLeader = leader
		self.DisbandOffset = offset or Vector(0,0,0)
		self.DisbandGathered = false
		self.DisbandSpreadTimer = nil
		
		if leader == self then
			self.IsDisbandLeader = true
			local tr = util.TraceLine({
				start = pos + Vector(0, 0, 150),
				endpos = pos - Vector(0, 0, 150),
				mask = MASK_SOLID_BRUSHONLY
			})
			if tr.Hit then
				pos.z = tr.HitPos.z
			end
			self.DismissPos = pos
		else
			self.IsDisbandLeader = false
			self.DismissPos = nil
		end
	else
		self.DismissTimer = nil
		self.DismissPos = nil
		self.DisbandLeader = nil
		self.IsDisbandLeader = false
		self.DisbandGathered = true
		self.DisbandSpreadTimer = nil
	end
end

-- wake up pikmin from idle/lod immediately
function ENT:Rouse()
	self.PhysIdle = false
	if IsValid(self.Phys) then self.Phys:Wake() end
	self:NextThink(CurTime())
end

function ENT:Join(parent)
	if self.Planted then self:CarrotCrush(true) return end
	if self.Dismissed then
		self.Dismissed = false
		self:Rouse()
		if IsValid(parent) then parent.PikiSquadDirty = true end
		self.Olimar = parent
		self:SetOlimar(parent)
		self.DisbandLeader = nil
		self.IsDisbandLeader = false
		self.DisbandGathered = true
		self.DisbandSpreadTimer = nil
		if IsValid(self.PikMdl) then
			self.PikMdl:SetAnim("join")
			self.PikMdl:SetDismissed(false)
		end
		if not self.Drowning and not self.BurnTick and not self.Poison then
			self.Called = true
			self:EmitSound(PikiSnd("pikmin/coming.wav", self.P1))
			timer.Simple(self.P1 and 0.5 or .325,function() self.Called = false end)
		end
	end
end

function ENT:SetLevel(lvl)
	if lvl > self.Level then self.PikHP = PikHealth[self.Color] end
	self.Level = lvl
	self.PikMdl:SetModel(PikiModelPath(self.Color, math.min(lvl, 2), self.P1))
	self.PikMdl:RefreshAnim() -- model changed, refresh anim
	self.PikMdl:SetPikLevel(lvl)
	self.MoveForce = self.BaseMoveForce + self.Level*(self.Color == 5 and 320 or (self.Color == 4 or self.Color == 8) and 150 or 250)
end

-- Ultra-spicy spray buff
local DOPE_DURATION = 30
local DOPE_DAMAGE = 25                   -- overrides normal per-type damage while active
local DOPE_SPEED_FROM_FLOWER = 70 / 50   -- spiced run speed bonus (190 vs 120 leaf / 170 flower)
local DOPE_ATTACK_INTERVAL = 0.375       -- attack animations run at 2x speed while spiced
local GROWUP_KEY = 14 / 30               -- frame 14 of 35 triggers the buff
local GROWUP_REST = (35 - 14) / 30 / 2   -- remaining frames play at 2x speed

function ENT:IsDoped() return self.DopeEnd ~= nil end

-- Only idle/walking squad Pikmin can take a fresh spray; already-spiced ones just refresh their timer.
function ENT:Spray()
	if self.Dead then return false end
	if self.DopeEnd then
		self.DopeEnd = CurTime() + DOPE_DURATION
		return false
	end
	if self.DopeQueued or self.Dismissed or self.Thrown or self.IsHeldForThrow or self.Carrying or self.Attacking
		or self.AttackTarget or self.Drinking or self.Drowning or self.BurnTick or self.Poison or self.Called
		or self.ShakingOff or self.IsGroundPounding or self:IsOnFire() or self:GetBuried() or self:GetCrushed() then
		return false
	end
	self.DopeQueued = true
	self.DopeAnimStart = CurTime() + math.Rand(0, 0.3)
	return true
end

function ENT:StopGrow()
	self.DopeQueued, self.DopeKick, self.DopeAnimEnd = nil, nil, nil
	if IsValid(self.PikMdl) then self.PikMdl:SetGrowStart(0) end
end

function ENT:StartDope()
	self.DopeEnd = CurTime() + DOPE_DURATION
	self:EmitSound(self.Color == 6 and "pikmin/spicy/bulb_doping.wav" or "pikmin/spicy/doping.wav", 65, math.random(97, 103))
	if self.Color ~= 6 then self:EmitSound("pikmin/spicy/doping_imi.wav", 65, 100) end
	if IsValid(self.PikMdl) then
		self.PikMdl:SetDoped(true)
		self.PikMdl:SetDopeRate(2)
	end
end

function ENT:EndDope(wornOff)
	self.DopeEnd = nil
	if wornOff then self:EmitSound(self.Color == 6 and "pikmin/spicy/bulb_end.wav" or "pikmin/spicy/dope_end.wav", 65, 100) end
	if IsValid(self.PikMdl) then
		self.PikMdl:SetDoped(false)
		self.PikMdl:SetDopeRate(1)
	end
end

function ENT:UpdateDope(now)
	if self.DopeQueued then
		if self.Thrown or self.IsHeldForThrow or self.Attacking or self.Carrying or self.Drowning or self.Dismissed then
			-- interrupted before the buff kicks in, so the spray is lost
			self:StopGrow()
		elseif not self.DopeAnimEnd then
			if now >= self.DopeAnimStart then
				if IsValid(self.PikMdl) then self.PikMdl:SetGrowStart(now) end
				self.DopeKick = now + GROWUP_KEY
				self.DopeAnimEnd = now + GROWUP_KEY + GROWUP_REST
			end
		else
			if self.DopeKick and now >= self.DopeKick then
				self.DopeKick = nil
				self:StartDope()
			end
			if self.DopeAnimEnd and now >= self.DopeAnimEnd then
				self:StopGrow()
			end
		end
	end
	if self.DopeEnd and now >= self.DopeEnd then self:EndDope(true) end
end

-- running force: spiced Pikmin outrun flowers by 1.4x the flower bonus, whatever their stage
function ENT:CurrentMoveForce()
	if not self.DopeEnd then return self.MoveForce end
	local step = self.Color == 5 and 320 or (self.Color == 4 or self.Color == 8) and 150 or 250
	return self.BaseMoveForce + step * 2 * DOPE_SPEED_FROM_FLOWER
end

function ENT:Charge(obj)
	if self.Carrying or self.Drinking or self.BurnTick or self.Drowning or self.Attacking or self.AttackTarget then return end
	if obj.PikIgnore then return end
	local carry = IsCarryObject(obj)
	if carry and not self:ReserveCarrySlot(obj) then return end
	self.IsCarry = carry
	self.AttackTarget = obj
	self:Rouse()
end

function ENT:SetLatchedNonSolid(nonSolid)
	if nonSolid then
		if self.LatchedNonSolid then return end
		self.LatchedNonSolid = true
		timer.Simple(0, function()
			if not IsValid(self) or not self.LatchedNonSolid then return end
			self:SetNotSolid(true)
			if IsValid(self.Phys) then self.Phys:EnableCollisions(false) end
			self:CollisionRulesChanged()
		end)
	elseif self.LatchedNonSolid then
		self.LatchedNonSolid = nil
		self:SetNotSolid(false)
		if IsValid(self.Phys) then self.Phys:EnableCollisions(true) end
		self:CollisionRulesChanged()
	end
end

function ENT:StopCarrying()
	self:FreeCarrySlot()
	local obj, wasCarrying = self.CarryObject, self.Carrying
	self.Carrying,self.CarryObject=false,nil
	if IsValid(self.CarryWeld) then self.CarryWeld:Remove() end
	self.CarryWeld=nil
	if wasCarrying then self:SetAngles(Angle(0, self:GetAngles().y, 0)) end
	if not IsValid(obj) then return end
	local count=math.max(0,obj:GetNWInt("piki",1)-1)
	local weight=math.max(0,obj:GetNWInt("weight")-self.CarryWeight)
	obj:SetNWInt("piki",count)
	obj:SetNWInt("weight",weight)
	obj.PikMove=count>0 and weight>=obj:GetNWInt("pikiweight")
	if count==0 then
		obj.CarryD,obj.CarryPath,obj.CarryTarget,obj.CarryRouting=nil,nil,nil,nil
		if obj.CarrySound then obj.CarrySound:Stop() end
	end
end

function ENT:Drop()
	self.IsCarry = nil
	self:SetLatchedNonSolid(false)
	if IsValid(self.AttackTarget) then
		self.Attacking = false
		if self:GetParent() == self.AttackTarget then
			local quickpos = self:GetPos()+Vector(0,0,8)
			self:SetParent()
			self:SetPos(quickpos)
		end
		self.AttackTarget = nil
	end
	self:StopCarrying()
end

function ENT:Carry(obj,goal,center)
	if self.Carrying or self.AttackTarget~=obj or self.SlotObject~=obj then return end
	local phys=obj:GetPhysicsObject()
	if obj.PikIgnore or not obj.IsCarry or not IsValid(phys) or not phys:IsMotionEnabled()
		or obj:GetNWInt("piki")>=obj:GetNWInt("pikimax") then self:Drop() return end

	local mass=phys:GetMass()
	local minWeight=obj:GetNWInt("pikiweight")
	local angle=Angle(0,(center-goal):Angle().y,0)
	self:SetPos(goal)
	self:SetAngles(angle)
	self:EnsureShadowParams().angle=angle
	self.Phys:SetVelocity(obj:GetVelocity())
	self.CarryWeld=constraint.Weld(self,obj,0,0,0,true,false)
	if not IsValid(self.CarryWeld) then self:Drop() return end
	self.IsCarry=nil
	obj:SetNWInt("piki",obj:GetNWInt("piki")+1)
	obj:SetNWInt("weight",obj:GetNWInt("weight")+self.CarryWeight)
	obj.PikMove = obj:GetNWInt("weight") >= minWeight
	self.Carrying = true
	self.AttackTarget = nil
	self.CarryObject = obj
	self.CarryMass = math.Clamp(mass,400,2000)/math.max(1,self.CarryWeight/3)
	self.CarryDist = 10000
	if not obj.CarrySound then obj.CarrySound = CreateSound(obj,"pikmin/carry.wav") end
	if not obj.CarryD or (self.Color ~= 3 and obj.CarryWater) then
		obj.CarryD = true
		obj.CarryWater = self.Color == 3
		if IsValid(obj.CarryTarget) and self.Color ~= 3 and obj.CarryTarget:WaterLevel() >= 1 then return end
		if not obj.CarryOnion then return end
		local pathent = ents.Create("pikmin_path")
		if obj:BoundingRadius() <= 60 then pathent:SetModel(obj:GetModel()) end
		pathent:Spawn()
		pathent:SetPos(obj:GetPos())
		pathent:Activate()
		obj.CarryRouting = true
		timer.Simple(0.1,function()
			if IsValid(obj) then obj.CarryRouting = nil end
			if IsValid(pathent) and IsValid(obj) and obj.CarryD then
				local TargetEntity = nil
				local dropTab = ents.FindByClass("pikmin_onion")
				table.Add(dropTab, ents.FindByClass("pikmin_onion_p3"))
				table.Add(dropTab, ents.FindByClass("pikmin_onion_master"))
				
				-- Prioritize Master Onion
				local masterOnions = ents.FindByClass("pikmin_onion_master")
				if #masterOnions > 0 then
					TargetEntity = masterOnions[1]
				else
					for _, v in ipairs(dropTab) do
						local color = 0
						if v:GetClass() == "pikmin_onion_p3" then
							local p3Colors = {1, 3, 2, 7, 8}
							color = p3Colors[v:GetSkin() + 1] or 0
						elseif v:GetClass() == "pikmin_onion" then
							color = v:GetSkin() == 2 and 1 or v:GetSkin() == 1 and 2 or v:GetSkin() == 0 and 3
						end
						
						if color == self.Color then
							TargetEntity = v
							break
						end
					end
				end
				
				local targetPosForPath = IsValid(TargetEntity) and TargetEntity:GetPos() or nil
				if IsValid(TargetEntity) and (TargetEntity:GetClass() == "pikmin_onion_master" or TargetEntity:GetClass() == "pikmin_onion" or TargetEntity:GetClass() == "pikmin_onion_p3") then
					local trGround = util.QuickTrace(TargetEntity:GetPos(), Vector(0,0,-2000), {TargetEntity})
					if trGround.Hit then targetPosForPath = trGround.HitPos end
				end
				
				if not IsValid(TargetEntity) and #dropTab ~= 0 then
					TargetEntity = dropTab[1]
					for _, v in ipairs(dropTab) do
						if v:WaterLevel() < 1 then
							TargetEntity = v
							break
						end
					end
					targetPosForPath = TargetEntity:GetPos()
				end
				if IsValid(TargetEntity) and (not obj.CarryWater and TargetEntity:WaterLevel() < 1 or obj.CarryWater) then
					obj.CarryTarget = TargetEntity
					if TargetEntity:GetPos():Distance(obj:GetPos()) >= 300 then
						local path = Path("Chase")
						path:SetMinLookAheadDistance(300)
						path:SetGoalTolerance(10)
						local valid = obj.CarryWater and path:Compute(pathent,targetPosForPath,function(...) return pathent:WaterPathFunc(...) end) or not obj.CarryWater and path:Compute(pathent,targetPosForPath,function(...) return pathent:PathFunc(...) end)
						local segments = valid and path:GetAllSegments()
						if segments and #segments>0 then
							local ntab = {}
							for _,v in ipairs(segments) do
								table.insert(ntab,v.pos)
							end
							if math.abs((ntab[1]-obj:GetPos()).Z) >= 1000 then
								obj.CarryPath = nil
							else
								obj.CarryPID = 1
								obj.CarryPath = ntab
							end
						else
							obj.CarryPID = 1
							obj.CarryPath = {TargetEntity:GetPos()}
						end
					else
						obj.CarryPID = 1
						obj.CarryPath = {TargetEntity:GetPos()}
					end
				else
					obj.CarryPath = nil
				end
			end
			if IsValid(pathent) then pathent:Remove() end
		end)
	end
end

function ENT:Think()
	-- Cleared up
	self.PhysIdle = false
	if self.Dead then return end
	if self.Planted then self:CarrotThink() return true end
	if self.DopeQueued or self.DopeEnd then self:UpdateDope(CurTime()) end
	if self.IsHeldForThrow then
		if IsValid(self.PikMdl) then
			self.PikMdl:SetAnim("drowning")
		end
		return
	end
	if self.LastNWThrown ~= self.Thrown then
		self.LastNWThrown = self.Thrown
		self:SetThrown(self.Thrown or false)
		if self.Thrown and self.Color == 10 then self:CarrotThrown() end
	end
	
	-- height detection for Purple Pikmin's groundpound
	if self.Color == 4 and self.Thrown and cv_groundpound:GetBool() then
		local phys = self:GetPhysicsObject()
		if IsValid(phys) then
			local vel = phys:GetVelocity()
			if self.IsGroundPounding then
				-- gradual downward acceleration (just adds negative vertical velocity each tick)
				local newZ = math.max(vel.z - 80, -900)
				phys:SetVelocity(Vector(vel.x, vel.y, newZ))
			else
				if vel.z < -10 then
					self.IsGroundPounding = true
					if IsValid(self.PikMdl) then
						self.PikMdl:SetAnim("groundpound")
					end
				end
			end
		end
	else
		self.IsGroundPounding = false
	end

	-- skip all AI if crushed/squished
	if self:GetCrushed() then
		self:NextThink(CurTime() + 0.03)
		return true
	end

	-- skip all AI if buried (Rock Pikmin)
	if self:GetBuried() then
		-- Client handles sink animation from BuryStart
		local elapsed = CurTime() - (self.BuryTime or CurTime())

		if elapsed >= 5.0 then
			self.Buried = false
			self:SetBuried(false)
			self:EmitSound("pikmin/burrowpull.wav", 80, 100)
			
			if IsValid(self.Phys) then
				self.Phys:EnableMotion(true)
				self.Phys:Wake()
			end
			-- then resume follow/squad behavior
			local prevOlimar = self.BuryOlimar
			self.BuryOlimar = nil
			if IsValid(prevOlimar) and prevOlimar:Alive() then
				self.Olimar = prevOlimar
				self.Dismissed = false
				self:SetOlimar(prevOlimar)
				if IsValid(self.PikMdl) then self.PikMdl:SetDismissed(false) end
			else
				self:Disband()
			end
		end
		
		self:NextThink(CurTime() + 0.03)
		return true
	end

	-- skip all AI while Pikmin is stunned, handle recovery
	if self.ShakingOff then
		if self.ShakeOffLanded and CurTime() >= (self.ShakeOffLandTime or 0) + (self.ShakeOffStunDur or 2.5) then
			local prevTarget = self.ShakeOffPrevTarget
			local prevOlimar = self.ShakeOffOlimar
			self.ShakingOff     = nil
			self.ShakeOffLanded  = nil
			self.ShakeOffLandTime = nil
			self.ShakeOffStunDur  = nil
			self.ShakeOffPrevTarget = nil
			self.ShakeOffOlimar   = nil
			self.ShakeGetUpAnim   = nil
			if IsValid(self.PikMdl) then
				self.PikMdl:SetRate(1.0)
			end
			-- Re-enable physics so the Pikmin can move again
			if IsValid(self.Phys) then
				self.Phys:EnableMotion(true)
				self.Phys:Wake()
			end
			-- 45% chance to play a sound on get-up
			if math.random() < 0.45 then
				self:EmitSound("pikmin/prepare1.wav", 75, math.random(100, 115))
			end
			-- Recovery
			if IsValid(prevTarget) and not prevTarget.PikIgnore and prevTarget:Health() > 0
				and self:GetPos():Distance(prevTarget:GetPos()) < 600 then
				self:Charge(prevTarget)
			elseif IsValid(prevOlimar) and prevOlimar:Alive()
				and self:GetPos():Distance(prevOlimar:GetPos()) < 800 then
				self.Olimar = prevOlimar
				self.Dismissed = false
				self:SetOlimar(prevOlimar)
				if IsValid(self.PikMdl) then self.PikMdl:SetDismissed(false) end
			else
				self:Disband()
			end
		end
		self:NextThink(CurTime() + 0.03)
		return true
	end

	if not self.Dismissed and not self.Attacking and (not IsValid(self.Olimar) or not self.Olimar:Alive()) then self:Disband() end
	if not IsValid(self.AttackTarget) or self.AttackTarget.PikIgnore then self.AttackTarget = nil end
	if self.SlotObject and self.SlotObject~=self.AttackTarget and not self.Carrying then
		self:FreeCarrySlot()
		self.IsCarry=nil
	end
	local busy=self.Carrying or self.AttackTarget~=nil or self.Attacking or false
	if busy~=self.CameraBusy then
		self.CameraBusy=busy
		self:SetNWBool("PikminBusy",busy)
	end
	
	local pos = self:GetPos()
	local speed = self:GetVelocity():Length()
	local targetPos = pos
	local minDist = 200
	local CTime = CurTime()
	local olimar = self.Olimar
	if IsValid(olimar) then
		local isOlimarPlayer = olimar:IsPlayer() -- Lots of fixes had to be made related to this throughout the addon
		local activeWep = isOlimarPlayer and olimar:GetActiveWeapon()
		local isSwarming = IsValid(activeWep) and activeWep:GetClass() == "olimar_gun" and activeWep.Swarm
		local isPlayAsPikmin = isOlimarPlayer and olimar:GetNWBool("ispikmin", false)
		local useMesh = cv_mesh:GetBool() and not self.Dismissed and not self.Attacking and not self.Carrying and not self.Poison and not olimar.SwarmVec and not isSwarming and not isPlayAsPikmin
		if useMesh then
			-- Rebuilding and sorting the squad is O(n log n) 
			local held = olimar:GetNWEntity("piki")
			local selectedColor = (IsValid(held) and held.Color) or olimar:GetNWInt("SelectedPikiColor", 0)
			if olimar.PikiSquadColor ~= selectedColor then olimar.PikiSquadDirty = true end
			if not self.MeshIndex then olimar.PikiSquadDirty = true end

			if olimar.PikiSquadDirty or not olimar.NextSquadSort or CTime >= olimar.NextSquadSort then
				olimar.PikiSquadDirty = nil
				olimar.PikiSquadColor = selectedColor
				olimar.NextSquadSort = CTime + 0.25

				local squad = {}
				for i = 1, PikminCount do
					local p = PikminList[i]
					if IsValid(p) and p.Olimar == olimar and not p.Dismissed and not p.Attacking and not p.Carrying and not p.Poison and not p.Dead then
						squad[#squad + 1] = p
					end
				end
				
				-- Collapse colour priority / level / entindex into one number so the
				-- comparator is one compare
				for i = 1, #squad do
					local p = squad[i]
					local pri = (p.Color == selectedColor) and 0 or (MeshColorOrder[p.Color] or 99)
					p.MeshSortKey = pri * 1000000000 + math.min(p.Level or 0, 99) * 10000000 + p:EntIndex()
				end
				table.sort(squad, function(a, b) return a.MeshSortKey < b.MeshSortKey end)
				
				local squadSize = #squad
				olimar.PikiSquadSize = squadSize
				for k = 1, squadSize do
					local p = squad[k]
					p.MeshIndex = k
					p.MeshSquadSize = squadSize
				end
			end

			-- the smoothed heading is shared by the whole squad, so step it once per tick
			if olimar.LastMeshAngleUpdate ~= CTime then
				olimar.LastMeshAngleUpdate = CTime
				local targetYaw = olimar:GetAngles().y
				if not olimar.PikiMeshAngle then olimar.PikiMeshAngle = targetYaw end
				olimar.PikiMeshAngle = math.ApproachAngle(olimar.PikiMeshAngle, targetYaw, FrameTime() * 120 * (olimar.PikiSquadSize or 1))
				local smoothedAng = Angle(0, olimar.PikiMeshAngle, 0)
				olimar.PikiMeshForward = smoothedAng:Forward()
				olimar.PikiMeshRight = smoothedAng:Right()
			end
			-- ok crazy math time 

			if self.MeshIndex then
				local k = self.MeshIndex
				local squadSize = self.MeshSquadSize or 1
				local spacingScale = cv_mesh_space:GetFloat()
				local shape = cv_mesh_shape:GetString()

				-- This slot's offset only depends on these four inputs
				if self.MeshCacheK ~= k or self.MeshCacheN ~= squadSize
					or self.MeshCacheShape ~= shape or self.MeshCacheSpacing ~= spacingScale then
					self.MeshCacheK, self.MeshCacheN = k, squadSize
					self.MeshCacheShape, self.MeshCacheSpacing = shape, spacingScale
					local squadScale = 0.9 + math.min(100, squadSize) / 200
				
					local localX, localY = 0, 0
				
					if shape == "circle" then
						local ring = 0
						local ringIndex = 1
						local ringCount = 1
						local remaining = k
						while remaining > 0 do
							local ringCapacity = (ring == 0) and 1 or (ring * 6)
							if remaining <= ringCapacity then
								ringIndex = remaining
								ringCount = ringCapacity
								remaining = 0
							else
								remaining = remaining - ringCapacity
								ring = ring + 1
							end
						end
						local rVal = (ring == 0) and 0 or (28 + ring * 22) * squadScale * spacingScale
						local theta = (ringCount == 1) and 0 or (ringIndex / ringCount) * 2 * math.pi
						localX = -70 * squadScale * spacingScale + rVal * math.cos(theta)
						localY = rVal * math.sin(theta)
					elseif shape == "square" then
						local width = math.ceil(math.sqrt(squadSize))
						local r = math.floor((k - 1) / width) + 1
						local c = ((k - 1) % width) + 1
						local col_centered = c - (width + 1) / 2
						localX = -45 * squadScale * spacingScale - (r - 1) * 18 * squadScale * spacingScale
						localY = col_centered * 18 * squadScale * spacingScale
					elseif shape == "diamond" then
						local width = math.ceil(math.sqrt(squadSize))
						local r = math.floor((k - 1) / width) + 1
						local c = ((k - 1) % width) + 1
						local row_centered = r - (width + 1) / 2
						local col_centered = c - (width + 1) / 2
						local gridX = row_centered * 18 * squadScale * spacingScale
						local gridY = col_centered * 18 * squadScale * spacingScale
						local rotX = (gridX - gridY) * 0.7071
						local rotY = (gridX + gridY) * 0.7071
						localX = -70 * squadScale * spacingScale + rotX
						localY = rotY
					elseif shape == "triangle" then
						local r = 1
						local col = 1
						local remaining = k
						while remaining > 0 do
							local rowCapacity = 1 + r * 2
							if remaining <= rowCapacity then
								col = remaining
								remaining = 0
							else
								remaining = remaining - rowCapacity
								r = r + 1
							end
						end
						local rowCapacityReal = 1 + r * 2
						local col_centered = col - (rowCapacityReal + 1) / 2
						localX = -35 * squadScale * spacingScale - (r - 1) * 18 * squadScale * spacingScale
						localY = col_centered * 18 * squadScale * spacingScale
					elseif shape == "hexagon" then
						local width = math.ceil(math.sqrt(squadSize))
						local r = math.floor((k - 1) / width) + 1
						local c = ((k - 1) % width) + 1
						local col_centered = c - (width + 1) / 2
						local colSpacing = 18 * squadScale * spacingScale
						local rowSpacing = 15.588 * squadScale * spacingScale
						local shift = (r % 2 == 0) and 0.5 or 0
						localX = -45 * squadScale * spacingScale - (r - 1) * rowSpacing
						localY = (col_centered + shift) * colSpacing
					else -- default: wedge
						local r = 1
						local col = 1
						local remaining = k
						while remaining > 0 do
							local rowCapacity = 1 + r * 2
							if remaining <= rowCapacity then
								col = remaining
								remaining = 0
							else
								remaining = remaining - rowCapacity
								r = r + 1
							end
						end
						local rowCapacityReal = 1 + r * 2
						local col_centered = col - (rowCapacityReal + 1) / 2
						local rVal = (35 + r * 18) * squadScale * spacingScale
						local thetaDiv = 0.7 + 0.14 * r
						local theta = math.pi + (col_centered * (0.32 * squadScale * spacingScale) / thetaDiv)
						localX = rVal * math.cos(theta)
						localY = rVal * math.sin(theta)
					end
					self.MeshLocalX, self.MeshLocalY = localX, localY
				end

				local localX, localY = self.MeshLocalX, self.MeshLocalY
				
				local yMul = self.Color == 4 and 1.25 or 1.0 -- Purples spread a bit more
				targetPos = olimar:GetPos() + olimar.PikiMeshForward * localX + olimar.PikiMeshRight * (localY * yMul)
				minDist = 8
			else
				targetPos = olimar:GetPos()
				minDist = 80
			end
		else
			self.MeshIndex = nil
			self.MeshSquadSize = nil
			
			targetPos = olimar:GetPos()
			if olimar.SwarmVec then
				targetPos = targetPos + olimar.SwarmVec
				minDist = 50
			else
				local tpik = olimar:GetNWEntity("piki")
				if IsValid(tpik) and tpik ~= olimar then
					if tpik.Color ~= self.Color or tpik.Level ~= self.Level then
						minDist = 50
						targetPos = targetPos - olimar:GetAngles():Forward()*120
					else
						minDist = 80
					end
				end
			end
		end
	end
	
	if IsValid(olimar) and olimar.SwarmVec and not self.AttackTarget and not self.Carrying
		and not self.Attacking and not self.Thrown and not self.Called and not self.ShakingOff
		and not self.Poison and not self.Bubble and not self.PikPly then
		self:FindSwarmLoad(pos,CTime)
	end
	local grip
	if self.IsCarry and self.AttackTarget and not self.Thrown and not self.Called and not self.Drinking
		and not self.BurnTick and not self.Poison and not self.Drowning and not self.Bubble then
		grip=self:ApproachCarrySlot(self.AttackTarget,pos,CTime)
	end
	if self.Carrying then
		self.AttackTarget = nil
		minDist = 300
		if not IsValid(self.CarryObject) then
			self:StopCarrying()
		else
			local obj = self.CarryObject
			local waitingRoute = obj.CarryRouting or (IsValid(obj.CarryTarget) and not obj.CarryPath)
			if not obj.PikMove or waitingRoute then targetPos = pos end
			if not IsValid(self.CarryWeld) or obj.PikIgnore or not obj.IsCarry or not obj.CarryD or math.abs(self:GetAngles()[3]) >= 75 then self:Drop() end
			if self.CarryObject and obj.PikMove and not waitingRoute then
				if obj.CarryPath then
					local pid = obj.CarryPID
					targetPos = obj.CarryPath[pid]
					minDist = 0

					-- Winged Pikmin lift from the carried object's center of mass so rim welds don't tip it
					if self.Color == 7 then
						local isLastSegment = pid >= #obj.CarryPath
						if not isLastSegment then
							targetPos = targetPos + Vector(0, 0, 150)
							if CTime >= (obj.NextWingLift or 0) then
								obj.NextWingLift = CTime + 0.03
								local objPhys = obj:GetPhysicsObject()
								if IsValid(objPhys) then
									local gravity = math.abs(physenv.GetGravity().z)
									local dz = targetPos.z - obj:GetPos().z
									local vz = objPhys:GetVelocity().z
									local accel = gravity + math.Clamp(dz * 8 - vz * 4, -gravity * 0.6, gravity * 1.2)
									objPhys:Wake()
									objPhys:ApplyForceCenter(Vector(0, 0, objPhys:GetMass() * math.max(0, accel) * 0.03))
								end
							end
						end
					end

					if math.abs((targetPos-pos).Z) >= 1000 then
						targetPos = pos
						self:Drop()
					end
					if self.CarryObject and obj:GetPos():DistToSqr(targetPos) <= (self.Color == 7 and 50000 or self.CarryDist) then
						local nid = pid + 1
						local c = #obj.CarryPath
						if nid > c then
							obj.CarryPath = nil
							if IsValid(obj.CarryTarget) then
								if obj.CarryTarget.Pull then
									obj.CarryTarget:Pull(obj)
								end
							end
						elseif nid == c then
							self.CarryDist = 8000
						end
						obj.CarryPID = nid
					end
					-- All carriers pull in parallel, even on opposite sides of a wide load.
					if self.CarryObject then targetPos=targetPos+(pos-obj:GetPos()) end
				elseif IsValid(olimar) then
					targetPos = olimar:GetPos() + (pos - obj:GetPos())
				else
					targetPos = pos
				end
			end
		end
	end
	
	if self.WingedWalker and self.WingedWalker ~= self.AttackTarget then
		self.WingedWalker,self.WingedGoal = nil,nil
	end
	if self.AttackTarget then
		targetPos = self.AttackTarget:GetPos()
		if self.WingedGoal then
			targetPos = Vector(self.WingedGoal)
		elseif self.IsCarry then
			targetPos = grip or pos
		end
		minDist = 0
	end
	
	if self.DismissPos and self.Dismissed then targetPos = self.DismissPos minDist = 50 end
	
	if self.Color == 7 then
		local isSwarming = IsValid(self.Olimar) and self.Olimar.SwarmVec
		-- Only add the hover offset when NOT in a structured disband (the disband
		-- target already has the +75 baked in via terrain projection).
		local inStructuredDisband = self.Dismissed and IsValid(self.DisbandLeader)
		if not isSwarming and not self.AttackTarget and not self.PikPly and not inStructuredDisband then
			targetPos = targetPos + Vector(0,0,75)
		end
		local shouldFloat = not self.Thrown and not self.Dead and not self.ShakingOff
		if IsValid(self.Phys) then
			if self.Phys:IsGravityEnabled() == shouldFloat then
				self.Phys:EnableGravity(not shouldFloat)
			end
			if shouldFloat then
				local vel = self.Phys:GetVelocity()
				-- Use the same friction during disband so Winged Pikmin decelerate properly
				local friction = (not self.Carrying and not self.Attacking) and 0.5 or 0.15
				self.Phys:ApplyForceCenter(-vel * friction)
			end
		end
	end
	
	local OnFire = self:IsOnFire()
	local InWater = self:WaterLevel() >= 1
	
	if self.Poison then
		if OnFire then self:Extinguish() end
		if self.Carrying then self:Drop() end
		if not self.GasTick then
			self.GasTick = CTime + 5
			self.GasCryNext = CTime
			self.PikMdl:SetPoison(true)
		end
		if CTime >= self.GasTick then
			self:Die()
		end
		if CTime >= self.GasCryNext then
			self.GasCryNext = CTime + math.Rand(0.3,0.8)
			self:EmitSound(PikiSoundGas[math.random(1,#PikiSoundGas)])
		end
		targetPos = pos + Vector(math.Rand(-500,500), math.Rand(-500,500), 0)
	else
		if self.GasTick then self.GasTick = nil self.PikMdl:SetPoison(false) end
	end
	
	if OnFire then
		if self.Color == 1 or self.Color == 6 or self.Color == 9 then
			self:Extinguish()
		else
			if self.Poison then self.Poison = false end
			if self.Thrown then self.Thrown = false end
			if self.Carrying then self:Drop() end
			if not self.BurnTick then
				self.BurnTick = CTime + 5
				self.BurnCryNext = CTime
			end
			if CTime >= self.BurnTick then
				self:Die()
			end
			if CTime >= self.BurnCryNext then
				self.BurnCryNext = CTime + math.Rand(0.5,1)
				self:EmitSound(PikiSoundBurn[math.random(1,#PikiSoundBurn)])
			end
			targetPos = pos + Vector(math.Rand(-500,500), math.Rand(-500,500), 0)
		end
	else
		if self.BurnTick then self.BurnTick = nil end
	end
	
	if InWater then
		if OnFire then self:Extinguish() end
		if self.Poison then self.Poison = false end
		if self.Thrown then self.Thrown = false end
		if not (self.Color == 3 or self.Color == 6 or self.Color == 9 or self.Color == 7) then
			minDist = 30
			if self.Carrying then self:Drop() end
			self.Drowning = true
			self.Phys:ApplyForceCenter(Vector(0, 0, (self.Color == 4 or self.Color == 8) and 70 or self.Color == 5 and 40 or 50))
			if not self.DrownTick then
				self.DrownCall = CTime
				self:EmitSound("pikmin/drowning.wav")
				self.DrownTick = CTime + 5
			end
			if CTime >= self.DrownTick then
				self:Die()
			end
		end
	else
		if self.DrownTick then
			self.DrownTick = nil
			self.Drowning = false
			self.DrownCall = nil
			self:StopSound("pikmin/drowning.wav")
		end
	end
	
	-- Water bubble (Titan Dweevil's Monster Pump): panic and drown on dry land unless whistled.
	if self.Bubble then
		if InWater or self.Color == 3 or self.Color == 6 or self.Color == 9 or self.Color == 7 or (self.DrownCall and self.DrownCall > CTime) then
			self:PopBubble()
		else
			minDist = 30
			if OnFire then self:Extinguish() end
			if self.Poison then self.Poison = false end
			if self.Thrown then self.Thrown = false end
			if self.Carrying then self:Drop() end
			self.Drowning = true
			targetPos = pos + Vector(math.Rand(-500,500), math.Rand(-500,500), 0)
			if CTime >= self.Bubble then
				self:Die()
				self.Bubble = nil
				self:SetNW2Bool("PikminBubble", false)
			end
		end
	end
	
	if self.Attacking then
		if self.AttackTarget:IsOnFire() and not OnFire and not (self.Color == 1 or self.Color == 6 or self.Color == 9) then self:Ignite(1000,0) end
		if self.Poison or OnFire or self.DrownTick or self.Bubble then
			self.Attacking = false
			self.AttackTarget = nil
			self:SetLatchedNonSolid(false)
			local quickpos = self:GetPos() + Vector(0, 0, 8)
			self:SetParent()
			self:SetPos(quickpos)
		else
			if CTime >= self.NextAttack then
				local doped = self.DopeEnd ~= nil
				self.NextAttack = CTime + (doped and DOPE_ATTACK_INTERVAL or 0.75)
				local dmg = self.Damage ~= 0 and (doped and DOPE_DAMAGE / PikDamageDivider or self.Damage) + self.Level*2 or 0
				if doped and PikminJPA and PikminJPA.Play then
					-- spicy hit spark
					PikminJPA.Play("spicy", { 0x149 }, self:WorldSpaceCenter(), 1)
				end
				if self.AttackTarget:Health() - dmg <= 0 then
					for i = 1, PikminCount do
						local v = PikminList[i]
						if IsValid(v) and v ~= self and v.AttackTarget == self.AttackTarget then
							v.Attacking = false
							v.AttackTarget = nil
							v:SetLatchedNonSolid(false)
							local quickpos = v:GetPos() + Vector(0, 0, 8)
							v:SetParent()
							v:SetPos(quickpos)
						end
					end
					self.Attacking = false
					self:SetLatchedNonSolid(false)
					local quickpos = self:GetPos() + Vector(0, 0, 8)
					self:SetParent()
					self:SetPos(quickpos)
					self.AttackTarget:TakeDamage(dmg, self.PikPly and self or self.Olimar, self)
					self.AttackTarget = nil
				else
					self.AttackTarget:TakeDamage(dmg, self.PikPly and self or self.Olimar, self)
				end
				self:EmitSound(PikiSnd("pikmin/hit.wav", self.P1), 100, math.random(98, 105))
			end
		end
	end
	
	-- base animation selection
	local baseAnim = self.DopeAnimEnd and "idle" or self.Called and "join" or self.Attacking and "attack" or self.Drinking and "nectar" or (self.IsGroundPounding and "groundpound") or (self.ShakingOff and self.ShakeGetUpAnim) or self.Thrown and "thrown" or (OnFire or self.Poison) and "onfire" or self.Drowning and "drowning" or InWater and "swimming" or speed >= 6 and (self.Color == 7 and self.WingedIdle or (self.P1 and speed < P1RunSpeed and "walking" or "running")) or (self.Dismissed and (self.Color == 7 and self.WingedIdle or "dismissed") or self.WingedIdle)

	-- Idle animation state
	local isDoingIdleStuff = self.Dismissed and (baseAnim == "dismissed" or baseAnim == "idle" or baseAnim == self.WingedIdle) and speed < 30
	if not isDoingIdleStuff then
		-- Interrupt any plaaying idle animation when the Pikmin has something to do or is moving/squaded.
		if self.IdleAnimState then
			self.IdleAnimState = nil
			self.IdleAnimEnd = nil
			self.IdleAnimSitMidDone = nil
			self.IdleAnimCurrent = nil
			self.IdleAnimIsBackward = nil
			if IsValid(self.PikMdl) then
				self.PikMdl:SetRate(1.0)
			end
		end
	end

	if self.IdleAnimState then
		local mdl = self.PikMdl
		if IsValid(mdl) then
			if self.IdleAnimState == "playing" then
				-- end non-looping idle clips at the last frame (sit clips pause mid-way)
				local curIdle = self.IdleAnimCurrent or ""
				local isSit = IsSitAnim(curIdle)
				local onClip = mdl.LastAnim == curIdle
				local sitFreeze = (self.Color == 4 or self.Color == 8 or self.Color == 5) and 0.5 or 0.4
				local clipDone = not self.IdleAnimIsBackward and (not isSit or self.IdleAnimSitMidDone)
					and self.IdleAnimStart and (CTime - self.IdleAnimStart) > 0.25 and onClip and mdl:GetCycle() >= 0.97
				local timeUp = CTime >= (self.IdleAnimEnd or 0)
				if isSit and not self.IdleAnimSitMidDone then
					-- wait until sit intro reaches the seated pose
					clipDone = onClip and mdl:GetCycle() >= sitFreeze
					timeUp = CTime >= (self.IdleAnimEnd or 0) + 0.5
				end
				if clipDone or timeUp then
					-- lookback animations need to play both forward and then backwards
					if IsLookbackAnim(self.IdleAnimCurrent or "") and not self.IdleAnimIsBackward then
						self.IdleAnimIsBackward = true
						
						local fullDur = PikSeqDur(self, mdl, self.IdleAnimCurrent) or 2.0
						if fullDur <= 0 then fullDur = 2.0 end
						self.IdleAnimEnd = CTime + (fullDur / 0.85)
						
						mdl:SetCycle(1.0) -- Start backward playback from the end frame
					-- Check for the sit animation'
					elseif IsSitAnim(self.IdleAnimCurrent or "") and not self.IdleAnimSitMidDone then
						-- intro finished, choose next state
						local sitHoldDur = self.IdleAnimSitHoldDur or math.Rand(1.0, 2.0)
						if self.Color == 4 or self.Color == 8 or self.Color == 5 then
							-- Purple, Rock, White have branching choices
							-- the rest will likely not as their animations are totally screwed
							local branchChance = math.random()
							if branchChance < 0.5 then
								-- choose sitlean or sitlookup
								local branchAnim = "sitlean"
								if self.Color == 5 and math.random() < 0.5 then
									branchAnim = "sitlookup"
								end
								
								self.IdleAnimCurrent = branchAnim
								self.IdleAnimState = "sitting_branch"
								
								local branchDur = PikSeqDur(self, mdl, branchAnim) or 1.5
								if branchDur <= 0 then branchDur = 1.5 end
								self.IdleAnimEnd = CTime + (branchDur / 0.85)
								self.IdleAnimSitMidDone = true
							else
								-- Stay sitting
								self.IdleAnimState = "sitting_hold" -- Good boy
								self.IdleAnimEnd = CTime + sitHoldDur
								self.IdleAnimSitMidDone = true
							end
						else
							-- Red, Blue, Yellow stay sitting
							self.IdleAnimState = "sitting_hold" -- Good boy
							self.IdleAnimEnd = CTime + sitHoldDur
							self.IdleAnimSitMidDone = true
						end
					else
						-- end idle animation
						self.IdleAnimState = nil
						self.IdleAnimEnd = nil
						self.IdleAnimSitMidDone = nil
						self.IdleAnimCurrent = nil
						self.IdleAnimIsBackward = nil
					end
				end
			elseif self.IdleAnimState == "sitting_hold" then
				if CTime >= (self.IdleAnimEnd or 0) then
					-- the sitting hold finished, so play stand-up outro
					self.IdleAnimState = "playing"
					local sitAnim = (self.Color == 4 or self.Color == 8 or self.Color == 5) and "sitnstand" or "stretch"
					self.IdleAnimCurrent = sitAnim
					
					-- resume sit-up from current cycle
					local fullDur = PikSeqDur(self, mdl, sitAnim) or 2.0
					if fullDur <= 0 then fullDur = 2.0 end
					
					local outroDur = (1.0 - mdl:GetCycle()) * fullDur
					self.IdleAnimEnd = CTime + (outroDur / 0.85) + 0.3
					self.IdleAnimSitMidDone = true
				end
			elseif self.IdleAnimState == "sitting_branch" then
				if CTime >= (self.IdleAnimEnd or 0) then
					-- stand-up outro 2
					self.IdleAnimState = "playing"
					local sitAnim = "sitnstand"
					self.IdleAnimCurrent = sitAnim
					
					mdl.Cycle = 0.5
					
					local fullDur = PikSeqDur(self, mdl, sitAnim) or 2.0
					if fullDur <= 0 then fullDur = 2.0 end
					
					local outroDur = 0.5 * fullDur
					self.IdleAnimEnd = CTime + (outroDur / 0.85)
					self.IdleAnimSitMidDone = true
				end
			end
		end
	end

	if self.IdleAnimCurrent and self.IdleAnimState then
		self.PikMdl:SetAnim(self.IdleAnimCurrent)

		if self.IdleAnimState == "sitting_hold" then
			self.PikMdl:SetRate(0)
			local freezeCycle = (self.Color == 4 or self.Color == 8 or self.Color == 5) and 0.5 or 0.4
			local holdCycle = self.PikMdl:GetCycle()
			if math.abs(holdCycle - freezeCycle) > 0.12 then
				self.PikMdl:SetCycle(freezeCycle)
			end
		else
			-- Set playback rate to negative for backward phase
			local rate = self.IdleAnimIsBackward and -0.85 or 0.85
			self.PikMdl:SetRate(rate)
		end
	else
		self.PikMdl:SetAnim(baseAnim)
		if IsValid(self.PikMdl) then
			if baseAnim == "groundpound" then
				local cycle = self.PikMdl:GetCycle()
				if cycle >= 0.95 then
					self.PikMdl:SetRate(0)
					self.PikMdl:SetCycle(0.99)
				else
					self.PikMdl:SetRate(1.0)
				end
			elseif self.ShakingOff then
				self.PikMdl:SetRate(0)
				self.PikMdl:SetCycle(0)
			else
				self.PikMdl:SetRate(1.0) -- reset playback rate
			end
		end
	end

	-- idle sounds
	if cv_idle:GetBool() and CTime >= (self.IdleSoundNext or 0) then
		local nextIdle = IsValid(self.Olimar) and self.Olimar.NextPikiIdle or PIKI_GLOBAL_NEXT_IDLE or 0
		if CTime >= nextIdle then
			local idleChance = self.Color == 9 and 0.07 or 0.05
			local canIdle = self.Color == 9 or self.Dismissed or speed < 5
			if canIdle and not self.Thrown and not OnFire and not self.Poison and not self.Drowning and not self.Attacking and not self.Drinking and math.random() < idleChance then
				local snd = self.Color == 9 and "pikmin/puffmin_idle.wav" or PikiSoundIdle[math.random(1, #PikiSoundIdle)]
				self:EmitSound(PikiSnd(snd, self.P1), 60, math.random(95, 110))
				self.IdleSoundNext = CTime + 15
				local nextVal = CTime + math.random(5, 15)
				if IsValid(self.Olimar) then
					self.Olimar.NextPikiIdle = nextVal
				else
					PIKI_GLOBAL_NEXT_IDLE = nextVal
				end
			end
		end
	end

	-- idle animation trigger block
	if isDoingIdleStuff and not self.IdleAnimState then
		self.NextIdleAnimCheck = self.NextIdleAnimCheck or (CTime + math.random(3, 8))
		if CTime >= self.NextIdleAnimCheck then
			-- reset check timer 
			self.NextIdleAnimCheck = CTime + math.random(4, 8)
			
			--  every Pikmin has a 40% chance of starting an idle animation when check timer fires
			if math.random() < 0.4 then
				local animTable = GetIdleAnimTable(self.Color, self.P1)
				if animTable then
					local anim = animTable[math.random(#animTable)]
					self.IdleAnimCurrent = anim
					self.IdleAnimSitMidDone = false
					self.IdleAnimIsBackward = false
					
					local mdl = self.PikMdl
					local seqDur = IsValid(mdl) and PikSeqDur(self, mdl, anim) or 2.0
					if seqDur <= 0 then seqDur = 2.0 end
					
					if IsSitAnim(anim) then
						self.IdleAnimState = "playing"
						local sitIntroRatio = (self.Color == 4 or self.Color == 8 or self.Color == 5) and 0.5 or 0.4
						self.IdleAnimEnd = CTime + (sitIntroRatio * seqDur / 0.85)
						self.IdleAnimSitHoldDur = math.Rand(1.0, 2.0) -- Sitting duration is multiplied by 1-2x
					else
						self.IdleAnimState = "playing"
						self.IdleAnimEnd = CTime + (seqDur / 0.85)
					end
					self.IdleAnimStart = CTime
					if IsValid(mdl) then
						-- start the clip immediately to stay in sync with the timer
						mdl.Cycle = 0
						mdl:SetAnim(anim)
						mdl:SetRate(0.85)
					end
					
					-- Set NextIdleAnimCheck to  after the animation finishes plus a cooldown
					self.NextIdleAnimCheck = self.IdleAnimEnd + math.random(6, 15)
				end
			end
		end
	elseif not isDoingIdleStuff then
		self.NextIdleAnimCheck = nil
	end
	if not self.Called and not self.Drinking and not self.Attacking and not self.DopeAnimEnd then
		if self.Dismissed then
			minDist = 30
			if IsValid(self.DisbandLeader) then
				if self.IsDisbandLeader then
					if self.DismissPos then
						targetPos = self.DismissPos
						minDist = 32
						if pos:Distance(self.DismissPos) <= 32 or (self.DismissTimer and CTime >= self.DismissTimer) then
							self.DismissPos = nil
							self.DismissTimer = nil
						end
					else
						targetPos = pos
					end
				else
					if not self.DisbandGathered then
						local leaderPos = self.DisbandLeader:GetPos()
						if self.DisbandLeader.Color == 7 then
							leaderPos = leaderPos - Vector(0, 0, 75)
						end
						targetPos = leaderPos
						if self.Color == 7 then
							targetPos = targetPos + Vector(0, 0, 75)
						end
						
						local leaderArrived = not self.DisbandLeader.DismissPos or self.DisbandLeader:GetPos():Distance(self.DisbandLeader.DismissPos) <= 50
						if (leaderArrived and pos:Distance(leaderPos) <= 80) or (self.DismissTimer and CTime >= self.DismissTimer) then
							self.DisbandGathered = true
							self.DisbandSpreadTimer = CTime + 1.5
						end
					else
						if CTime < (self.DisbandSpreadTimer or 0) then
							local leaderPos = self.DisbandLeader:GetPos()
							if self.DisbandLeader.Color == 7 then
								leaderPos = leaderPos - Vector(0, 0, 75)
							end
							local targetGround = leaderPos + self.DisbandOffset
							
							-- project oonto terrain slopes
							local tr = util.TraceLine({
								start = targetGround + Vector(0, 0, 150),
								endpos = targetGround - Vector(0, 0, 150),
								mask = MASK_SOLID_BRUSHONLY
							})
							if tr.Hit then
								targetGround.z = tr.HitPos.z
							end
							
							targetPos = targetGround
							if self.Color == 7 then
								targetPos = targetPos + Vector(0, 0, 75)
							end
						else
							targetPos = pos
							self.DisbandLeader = nil
						end
					end
				end
			else
				if self.DismissPos then
					targetPos = self.DismissPos
					minDist = 32
					if pos:Distance(self.DismissPos) <= 32 or (self.DismissTimer and CTime >= self.DismissTimer) then
						self.DismissPos = nil
						self.DismissTimer = nil
					end
				else
					targetPos = pos
				end
			end
		end

		local targetDist = pos:Distance(targetPos)
		
		if targetDist >= 1400 and not self.Attacking and not self.AttackTarget and not self.Dismissed and not self.Drowning and not (OnFire or self.Poison) and (not self.Carrying or minDist ~= 0) then if self.Carrying then self:DisbandCarry() else self:Disband() end end
		
		-- I removed whatever comment was here it didn't seem important
		
		local isMovingDisband = self.DismissPos or (IsValid(self.DisbandLeader) and (not self.DisbandGathered or CTime < (self.DisbandSpreadTimer or 0)))
		if not self.Thrown and (not self.Dismissed or isMovingDisband or OnFire or self.Carrying or self.Poison) and targetDist >= minDist and CTime >= self.NextHop then
			self.NextHop = CTime + 0.1
			-- may have been asleep; force is ignored on a sleeping object
			self.PhysIdle = false
			self.Phys:Wake()
			
			if self.Carrying and self.CarryObject:GetVelocity():Length() >= 5 and not self.CarryObject.CarrySound:IsPlaying() then
				self.CarryObject.CarrySound:Play()
			end
			
			local dirVec = targetPos - pos
			local dist = dirVec:Length()
			
			local finalSpeed = self:CurrentMoveForce()
			if self.Dismissed then
				if not self.IsDisbandLeader and (not self.DisbandGathered or (self.DisbandSpreadTimer and CTime < self.DisbandSpreadTimer)) then
					finalSpeed = self.BaseMoveForce * 0.6
				elseif not self.DismissPos and not OnFire and not self.Carrying then
					finalSpeed = 400
				end
			end
			if self.Carrying then finalSpeed = self.CarryMass*self.CarryWeight*4 + self:CurrentMoveForce() end
			
			-- Cap White Pikmin speed when far from their mesh position to prevent aimless running
			local isSwarming = false
			local isPlayAsPikmin = false
			local olimar = self.Olimar
			if IsValid(olimar) then
				local isOlimarPlayer = olimar:IsPlayer()
				local activeWep = isOlimarPlayer and olimar:GetActiveWeapon()
				isSwarming = IsValid(activeWep) and activeWep:GetClass() == "olimar_gun" and activeWep.Swarm
				isPlayAsPikmin = isOlimarPlayer and olimar:GetNWBool("ispikmin", false) -- small fixes 
			end
			local useMesh = cv_mesh:GetBool() and IsValid(olimar) and not self.Dismissed and not self.Attacking and not self.Carrying and not self.Poison and not (olimar and olimar.SwarmVec) and not isSwarming and not isPlayAsPikmin
			if useMesh and self.Color == 5 and dist > 50 then
				finalSpeed = math.min(finalSpeed, 700)
			end
			
			if self.Color == 7 then
				local pointContents = util.PointContents(targetPos - Vector(0, 0, 20))
				if bit.band(pointContents, CONTENTS_WATER) != 0 then
					local waterTr = util.TraceLine({
						start = targetPos + Vector(0, 0, 500),
						endpos = targetPos - Vector(0, 0, 200),
						mask = MASK_WATER
					})
					if waterTr.Hit then
						targetPos.z = waterTr.HitPos.z + 50
						dirVec = targetPos - pos
						dist = dirVec:Length()
					end
				end
			end

			-- Distance-based deceleration/damping to prevent overshooting/jiggling
			local easeDist = self.Color == 7 and 60 or 32
			if dist < easeDist then
				finalSpeed = finalSpeed * (dist / easeDist)
			end
			
			if speed <= math.max(50, finalSpeed / 4) then
				if InWater and self.Color ~= 7 then
					self.Phys:ApplyForceCenter(dirVec * (self.Color == 3 and 10 or self.Color == 6 and 30 or self.Color == 9 and 10 or (self.DrownCall and CTime < self.DrownCall and 5 or 0)))
				else
					local finalVec = Vector(dirVec.X,dirVec.Y,self.Color == 7 and dirVec.Z or 0):GetNormalized()
					self.Phys:ApplyForceCenter(finalVec * finalSpeed + self.ZForceVector)
				end
			end
			if CTime >= self.NextObHop then
				self.NextObHop = CTime + 1.5
				if not InWater then
					local qpos = pos + Vector(0,0,4)
					local tr = util.QuickTrace(qpos, self:GetForward() * 20, NotPikmin)
					if self.Carrying and not tr.HitWorld then tr = util.QuickTrace(qpos, self:GetForward() * -30, NotPikmin) end
					if tr.HitWorld then
						if self.Carrying and IsValid(self.CarryObject) then
							local obj = self.CarryObject
							if CTime >= (obj.NextObHop or 0) then
								obj.NextObHop = CTime + 1.5
								local objPhys = obj:GetPhysicsObject()
								if IsValid(objPhys) then
									objPhys:Wake()
									objPhys:ApplyForceCenter(Vector(0, 0, objPhys:GetMass() * 140))
								end
							end
						else
							self.Phys:ApplyForceCenter(self.JumpVector)
						end
					end
				end
			end
		else
			if self.Carrying and self.CarryObject:GetVelocity():Length() < 5 and self.CarryObject.CarrySound:IsPlaying() then self.CarryObject.CarrySound:FadeOut(0.1) end
		end
	end
	
	if CTime >= self.NextAI then
		self.NextAI = CTime + 0.5
		if self.IsCarry and self.AttackTarget then
			local max = self.AttackTarget:GetNWInt("pikimax")
			if max ~= 0 and self.AttackTarget:GetNWInt("piki") >= self.AttackTarget:GetNWInt("pikimax") then self:Drop() end
		end
	end
	if self.Dismissed and not self.PikPly and self.Color ~= 7 and speed < 5
		and not self.Thrown and not self.Attacking and not self.Carrying and not self.Drowning
		and not self.Poison and not self.ShakingOff and not OnFire
		and not IsValid(self.AttackTarget) and not self.DismissPos and not IsValid(self.DisbandLeader) then
		self.PhysIdle = true
	end

	self:UpdateShadowAngle()

	-- slow down ticks for idle pikmin far from players, keep normal rate during idle anims
	local rate = 0.03
	if self.PhysIdle and not self.IdleAnimState and cv_lod:GetBool() then
		local distSqr = PikminNearestPlayerDistSqr(pos)
		if not distSqr or distSqr > LOD_FAR_SQR then
			rate = 0.5
		elseif distSqr > LOD_MID_SQR then
			rate = 0.2
		else
			rate = 0.06
		end
	end

	self:NextThink(CurTime() + rate)
	return true
end

function ENT:CreatePikRagdoll(dis)
	local mdl = self.PikMdl
	--w00t at TetaBonita for the ragdoll code!
	local rag = ents.Create("prop_ragdoll")
	rag:SetModel(mdl:GetModel())
	rag:SetPos(mdl:GetPos())
	rag:SetAngles(mdl:GetAngles())
	rag:Spawn()
	if not IsValid(rag) then
		return
	end
	rag:SetCollisionGroup(COLLISION_GROUP_DEBRIS)
	local entvel = self:GetVelocity()
	local entphys = self.Phys
	if IsValid(entphys) then entvel = entphys:GetVelocity() end
	for i = 1, rag:GetPhysicsObjectCount() do
		local bone = rag:GetPhysicsObjectNum(i)
		if IsValid(bone) then
			local bonepos,boneang = mdl:GetBonePosition(rag:TranslatePhysBoneToBone(i))
			bone:SetPos(bonepos)
			bone:SetAngles(boneang)
			if (dis) then --is this for the dissolve effect?
				bone:ApplyForceOffset(self:GetVelocity() * 0.04, self:GetPos())
				bone:AddVelocity(entvel * 0.05)
				bone:AddVelocity(Vector(0,0,10))
				bone:EnableGravity(false)
			else
				bone:ApplyForceOffset(self:GetVelocity(), self:GetPos())
				bone:AddVelocity(entvel)
			end
		end
	end
	rag:SetSkin(mdl:GetSkin())
	rag:SetColor(mdl:GetColor())
	rag:SetMaterial(mdl:GetMaterial())
	rag:Activate()
	return rag
end

local function CreateDeathSoul(pos,color)
	if color:Length() ~= 0 then
		local effectdata = EffectData()
		effectdata:SetOrigin(pos + Vector(0,0,15))
		effectdata:SetStart(color/2)
		util.Effect("pikmin_deathsoul",effectdata)
	end
end

local function DeathRagdoll(ent, pikColor, silent)
	if IsValid(ent) then
		local pos = ent:GetPos()
		CreateDeathSoul(pos,DeathColorVectors[pikColor])
		if not silent then
			if pikColor == 7 then
				sound.Play("pikmin/pikmin_pink_die.wav", pos, 100, math.random(95, 110), 1)
			elseif pikColor == 8 then
				sound.Play("pikmin/pikmin_rock_die.wav", pos, 100, math.random(95, 110), 1)
			else
				sound.Play(PikiSnd("pikmin/pikmin_pop.wav", ent.P1), pos, 100, math.random(95, 110), 1)
			end
		end
	end
end

function ENT:SetBubble(time)
	if self.Bubble then return end
	self.Bubble = CurTime() + time
	self.DrownCall = nil
	self:SetNW2Bool("PikminBubble", true)
	self:EmitSound("pikmin/drowning.wav")
end

function ENT:PopBubble()
	if not self.Bubble then return end
	self.Bubble = nil
	self:SetNW2Bool("PikminBubble", false)
	if not self.DrownTick then
		self.Drowning = false
		self.DrownCall = nil
		self:StopSound("pikmin/drowning.wav")
	end
end

function ENT:Die()
	if self.Dead then return end
	self.Dead = true
	if self.DopeEnd then self:EndDope(false) end
	self:StopGrow()
	self:StopCarrying()
	
	local pikColor = self.Color
	self.Olimar = nil
	self:StopSound("pikmin/drowning.wav")
	self:SetCollisionGroup(COLLISION_GROUP_WORLD)
	
	self:EmitSound(PikiSnd(self.Shock and "pikmin/pikmin_shock.wav" or
	(self.BurnTick or self.Poison) and "pikmin/pikmin_die3.wav" or
	self.Drowning and "pikmin/pikmin_die2.wav" or "pikmin/pikmin_die.wav", self.P1))
	
	local isCrushed = self:GetCrushed()
	if self.Shock or isCrushed then
		if self.Shock then
			if IsValid(self.PikMdl) then self.PikMdl:Remove() end
			local effectdata = EffectData()
			effectdata:SetOrigin(self:GetPos())
			util.Effect("pikmin_shock",effectdata)
			timer.Simple(0.25,function() if not IsValid(self) then return end DeathRagdoll(self, pikColor, false) self:Remove() end)
		else
			-- keep model visible on the ground for 0.25s during fade/ghost release
			timer.Simple(0.25, function()
				if not IsValid(self) then return end
				DeathRagdoll(self, pikColor, false) -- plays default pop sound
				if IsValid(self.PikMdl) then self.PikMdl:Remove() end
				self:Remove()
			end)
		end
		return
	end
	
	local rag = self:CreatePikRagdoll(false)
	if self.BurnTick and IsValid(rag) then rag:Ignite(math.Rand(8,10),0) end
	
	timer.Simple(math.Rand(1.6, 2.5),function() if not IsValid(rag) then return end DeathRagdoll(rag, pikColor, false) rag:Remove() end)
	if pikColor == 5 then
		if IsValid(self.PikMdl) then self.PikMdl:Remove() end
	end
	self:Remove()
end

function ENT:OnRemove()
	PikminUnregister(self)
	if IsValid(self.Olimar) then self.Olimar.PikiSquadDirty = true end
	self:StopCarrying()
end

function ENT:OnTakeDamage(DMGInfo)
	if self.Dead then return end
	if self.Planted then self:CarrotCrush(true) return end
	self:Rouse()
	local dmg,dmgType = DMGInfo:GetDamage(),DMGInfo:GetDamageType()
	
	if DMGInfo:IsDamageType(DMG_BURN) then if not (self.Color == 1 or self.Color == 6 or self.Color == 9) then self:Ignite(1000,0) end return end
	
	if DMGInfo:IsDamageType(DMG_SHOCK) or DMGInfo:IsDamageType(DMG_ENERGYBEAM) then
		if self.Color == 2 or self.Color == 6 or self.Color == 9 then return end
		self.Shock = true
		self:Die()
		return
	end
	
	local inflict = DMGInfo:GetInflictor()
	if DMGInfo:IsDamageType(DMG_POISON) and (inflict:GetClass() == "pikmin_gas" or inflict:GetClass() == "pikmin") then
		if not (self.Color == 5 or self.Color == 6) then self.Poison = true end
		return
	end
	
	self.PikHP = self.PikHP - dmg
	if self.PikHP <= 0 then
		if self.Color == 5 and not self.Shock and cv_whitepoison:GetBool() then --Poison the bastards that killed us
			local ef = EffectData()
			ef:SetOrigin(self:GetPos())
			util.Effect("pikmin_poison", ef)
			local poisonpos = self:GetPos()
			local pikolimar = self.Olimar
			local poisonrep = math.random(10,12)
			timer.Create("PikPoison"..self:EntIndex(), 0.9, poisonrep, function()
				if not IsValid(self) then return end
				local dmg = DamageInfo()
				dmg:SetDamage(math.random(1,2))
				dmg:SetAttacker(pikolimar or self)
				dmg:SetInflictor(self)
				dmg:SetDamageType(DMG_POISON)
				for k,v in ipairs(ents.FindInSphere(poisonpos, 125)) do
					if v:IsPlayer() or v:IsNPC() or v.PikminEnemy or v:GetClass() == "pikmin" then
						v:TakeDamageInfo(dmg)
					end
				end
				poisonrep = poisonrep - 1
				if poisonrep <= 0 then self:Remove() end
			end)
			undo.ReplaceEntity(self,nil)
		end
		self:Die()
	else
		if self.Level > 0 then
			local effectdata = EffectData()
			effectdata:SetFlags(self.Level-1)
			effectdata:SetEntity(self.PikMdl)
			effectdata:SetStart(FlowerColorVectors[self.Color])
			util.Effect("pikmin_leveldown", effectdata)
			self:SetLevel(self.Level-1)
		end
	end
end

function ENT:IsValidVictim(ent)
	if ent:Health() <= 0 then return false end
	if ent.Breakable then return true end
	local class = ent:GetClass()
	if string.sub(class,1,4) == "func" then return false end
	if (IsValid(self.Olimar) and ent == self.Olimar) or ent.PikIgnore or class == "pikmin_nectar" or class == "pikmin" or class == "pikmin_onion" or class == "prop_physics" or class == "pikmin_model" or class == "prop_ragdoll" or class == "npc_rollermine" then return false end
	return true
end

function IsCarryObject(ent)
	if ent.IsCarry then return true end
	if ent:GetClass() == "prop_physics" and table.KeyFromValue(PikiCarryOnionList,ent:GetModel()) then
		ent.IsCarry = true
		ent.CarryOnion = true
		return true
	end
	return false
end

function ENT:DoGroundPoundSlam(impactPos)
	self.IsGroundPounding = false
	self.Thrown = false
	-- Only disband AI-controlled Pikmin; player-controlled Pikmin can't be dismissed
	-- Can't believe I had to add this but hooray
	if not self.PikPly then self:Disband() end
	
	-- Sound
	self:EmitSound("pikmin/groundslam.wav", 100, 100)
	
	-- Particles (HL2 Thumper Dust ring)
	local effect = EffectData()
	effect:SetOrigin(impactPos)
	effect:SetScale(2.5)
	util.Effect("ThumperDust", effect) 
	
	-- Screen shake
	util.ScreenShake(impactPos, 8, 5, 0.5, 300)
	
	-- damage + stun in radius (120 units)
	local radius = 120
	local damage = 100
	
	-- calculate damage and apply stun
	for _, v in ipairs(ents.FindInSphere(impactPos, radius)) do
		-- Never affect: self, Olimar, other Pikmin entities, or any player (allies, Olimar, Pikmin-players)
		if not IsValid(v) then continue end
		if v == self then continue end
		if v:IsPlayer() then continue end
		if v:GetClass() == "pikmin" or v:GetClass() == "pikmin_model" then continue end
		
		local targetPos = v:NearestPoint(impactPos)
		local dist = targetPos:Distance(impactPos)
		local fraction = math.Clamp(1.0 - (dist / radius), 0, 1)
		local finalDamage = math.Round(damage * fraction)
		
		if finalDamage > 0 then
			local dmgInfo = DamageInfo()
			dmgInfo:SetDamage(finalDamage)
			dmgInfo:SetAttacker(IsValid(self.Olimar) and self.Olimar or self)
			dmgInfo:SetInflictor(self)
			dmgInfo:SetDamageType(DMG_BLAST)
			v:TakeDamageInfo(dmgInfo)
		end
		
		if IsValid(v) and v.PikminEnemy then
			v.StunnedUntil = CurTime() + 1.5
		elseif IsValid(v) and v:IsNPC() then
			if COND_NPC_FREEZE then
				v:SetCondition(COND_NPC_FREEZE)
				local npc = v
				timer.Simple(2.5, function()
					if IsValid(npc) then
						npc:ClearCondition(COND_NPC_FREEZE)
					end
				end)
			else
				-- fallback stun
				v:SetNPCState(NPC_STATE_LOST)
			end
		end
	end
	
	-- trigger procedural squash-and-stretch 
	local mdl = self.PikMdl
	if IsValid(mdl) then
		mdl:SetGroundPoundImpactTime(CurTime())
	end
end

function ENT:ShakeOff()
	if not self.Attacking then return end
	self.ShakeOffPrevTarget = self.AttackTarget
	self.ShakeOffOlimar     = self.Olimar

	-- Detach from victim
	self.Attacking   = false
	self.AttackTarget = nil
	self:SetLatchedNonSolid(false)
	local quickpos = self:GetPos() + Vector(0, 0, 8)
	self:SetParent()
	self:SetPos(quickpos)
	if IsValid(self.Phys) then
		self.Phys:EnableMotion(true)
		if self.Color == 7 then
			self.Phys:EnableGravity(true)
		end
		local randDir  = VectorRand():GetNormalized()
		randDir.z = math.Clamp(randDir.z + 0.4, 0.2, 0.9)  -- bias upward
		randDir:Normalize()
		local force = math.Rand(4000, 10000)
		self.Phys:SetVelocity(Vector(0, 0, 0))
		self.Phys:ApplyForceCenter(randDir * force)
	end

	local getupAnim
	if self.Color == 5 then                          -- White
		getupAnim = "shakegetup"
	elseif self.Color == 4 or self.Color == 8 then  -- Purple, Rock
		getupAnim = "fallgetup"
	else
		getupAnim = "getup"
	end
	self.ShakeGetUpAnim   = getupAnim
	self.ShakingOff       = true
	self.ShakeOffLanded   = false
	self.ShakeOffStunDur  = math.Rand(1.9, 3.0)

	if IsValid(self.PikMdl) then
		self.PikMdl.Cycle = 0 -- start at frame 0 for refreshanim
		self.PikMdl:RefreshAnim(getupAnim)
		self.PikMdl:SetRate(0)
	end
end

--// squish/crush Pikmin when a prop or physics object falls on them
function ENT:Squish(prop)
	if self.Dead or self:GetCrushed() then return end
	
	self:SetCrushed(true)
	self:EmitSound("pikmin/crush.wav", 80, 100)

	self.Squished = true
	self.Attacking = false
	self.AttackTarget = nil
	self:SetLatchedNonSolid(false)
	self:SetParent() -- detach
	
	if IsValid(self.Phys) then
		self.Phys:SetVelocity(Vector(0,0,0))
		self.Phys:EnableMotion(false)
	end
	
	-- trigger death sequence after 2.5 seconds
	timer.Create("PikminCrushDeath_" .. self:EntIndex(), 2.5, 1, function()
		if IsValid(self) then
			self:Die()
		end
	end)
end

--// bury Rock Pikmin into the ground
function ENT:Bury()
	if self.Dead or self:GetBuried() then return end
	
	self:SetBuried(true)
	-- Let the client interpolate sink depth from the start time
	self:SetBuryStart(CurTime())
	self:EmitSound("pikmin/burrow.wav", 80, 100)

	-- disable movement and physics while buried
	self.Buried = true
	self.BuryTime = CurTime()
	self.Attacking = false
	self.AttackTarget = nil
	self:SetLatchedNonSolid(false)
	self:SetParent() -- Detach if parented
	
	-- make them impervious to control
	self.BuryOlimar = self.Olimar
	self.Olimar = nil
	self:SetOlimar(NULL)
	if IsValid(self.PikMdl) then self.PikMdl:SetDismissed(true) end
	
	if IsValid(self.Phys) then
		self.Phys:SetVelocity(Vector(0,0,0))
		self.Phys:EnableMotion(false)
	end
end

function ENT:LatchOn(ent)
	if self.IsGroundPounding or (self.Color == 4 and self.Thrown and cv_groundpound:GetBool()) then
		self:DoGroundPoundSlam(self:GetPos())
		return
	end
	if not self:IsValidVictim(ent) then return end
	if ent:GetClass() == "pikmin_gas" and not (self.Color == 5 or self.Color == 6) then self.Poison = true return end
	if self.Color == 8 then
		if (self.NextRockHit or 0) > CurTime() then return end
		self.NextRockHit = CurTime() + 0.5
		
		local dmg = self.Damage ~= 0 and self.Damage+self.Level*2 or 0
		if self.Thrown then
			dmg = dmg * 3
		end
		ent:TakeDamage(dmg, self.PikPly and self or self.Olimar, self)
		self:EmitSound("physics/body/body_medium_impact_hard" .. math.random(4, 6) .. ".wav")
		
		self.Thrown = false
		self.AttackTarget = ent
		
		local dir = (self:GetPos() - ent:GetPos()):GetNormalized()
		dir.Z = math.max(dir.Z, 0.5)
		if IsValid(self.Phys) then
			self.Phys:SetVelocity(Vector(0,0,0))
			self.Phys:ApplyForceCenter(dir * self.MoveForce * 3 + Vector(0,0,3000))
		end
		return
	end
	
	if self.Color == 4 and self.Thrown then
		ent:TakeDamage(10,self,self)
		self:EmitSound("physics/body/body_medium_impact_hard" .. math.random(4, 6) .. ".wav")
	end
	self.Thrown = false
	self.AttackTarget = ent
	local pos = self:GetPos()
	local epos = ent:GetPos()
	local dir = (epos - pos):Angle()
	if ent.Breakable then dir = Angle(0,dir.Y,0) end
	self.Attacking = true
	if self.DopeEnd then self:EmitSound(self.Color == 6 and "pikmin/spicy/bulb_attack.wav" or "pikmin/spicy/dope_attack.wav", 65, math.random(97, 103)) end
	self.Victim = ent
	self:SetAngles(dir)
	self:SetParent(ent)
	if ent.PikminEnemy then self:SetLatchedNonSolid(true) end
end

--//Shadow control params.
function ENT:EnsureShadowParams()
	local params = self.params
	if not params then
		params = table.Copy(BaseShadowParams)
		self.params = params
	end
	-- pos is always the origin, so allocate it once
	if not isvector(params.pos) then params.pos = Vector(0, 0, 0) end
	-- angle is written in place, so it has to survive a duplicator paste as a real Angle
	if not isangle(params.angle) then params.angle = self:GetAngles() end
	return params
end

function ENT:UpdateShadowAngle()
	local params = self:EnsureShadowParams()
	local angle = params.angle
	-- lock angle so the Pikmin tumbles freely and doesn't have shadow control fighting the physics
	if not (self.Dismissed or self.Thrown or self.Attacking or self.Carrying or self.ShakingOff) then
		local target = IsValid(self.AttackTarget) and self.AttackTarget or (IsValid(self.Olimar) and self.Olimar or nil)
		if target then
			local mypos, tpos = self:GetPos(), target:GetPos()
			local dx, dy = tpos.x - mypos.x, tpos.y - mypos.y
			-- straight to the yaw; the old (tpos-mypos):Angle() allocated two Vectors and an Angle
			angle:SetUnpacked(0, (dx == 0 and dy == 0) and 0 or math.deg(math.atan2(dy, dx)), 0)
		else
			angle:SetUnpacked(0, 0, 0)
		end
	end
	angle.p = self.Color == 7 and 25 or 0
end

function ENT:PhysicsSimulate(phys, delta)
	if self.PhysIdle or self.Carrying then return end
	local params = self:EnsureShadowParams()
	phys:Wake()
	params.deltatime = delta
	phys:ComputeShadowControl(params)
end

local ValidEnemyList = {
"pikmin_fire",
"pikmin_gas",
"pikmin_wire",
}

--//Used to detect a collision when thrown; stopping the spin animation
function ENT:PhysicsCollide(data,phys)
	-- prop crush/bury logic
	local hitEnt = data.HitEntity
	if cv_crushing:GetBool() and IsValid(hitEnt) and not hitEnt.PikminCarcassPrepared and not self:GetCrushed() and not self:GetBuried() then
		local class = hitEnt:GetClass()
		if (class == "prop_physics" or class == "prop_physics_multiplayer") and not hitEnt:IsPlayer() and not hitEnt:IsNPC() then
			-- Prop must be falling/moving downwards and be physically above the Pikmin
			if data.TheirOldVelocity.z < -15 and hitEnt:WorldSpaceCenter().z > self:WorldSpaceCenter().z then
				if self.Color == 7 then
					-- Winged Pikmin are immune to crushing
					return
				elseif self.Color == 8 then
					self:Bury()
				else
					self:Squish(hitEnt) --bye
				end
				return
			end
		end
	end

	if self.IsGroundPounding or (self.Color == 4 and self.Thrown and cv_groundpound:GetBool()) then
		self:DoGroundPoundSlam(data.HitPos)
		return
	end
	-- freeze in place on ground contact
	if self.ShakingOff and not self.ShakeOffLanded then
		local hitEnt = data.HitEntity
		if hitEnt:IsWorld() or (IsValid(hitEnt:GetPhysicsObject()) and not hitEnt:GetPhysicsObject():IsMotionEnabled()) then
			self.ShakeOffLanded  = true
			self.ShakeOffLandTime = CurTime()
			if IsValid(self.Phys) then
				self.Phys:SetVelocity(Vector(0, 0, 0))
				self.Phys:EnableMotion(false)
			end
		end
		return
	end
	-- under Pikmin 2 rules, Pikmin attack unlit bomb rocks like enemies
	if IsValid(hitEnt) and (hitEnt.PikminEnemy or (hitEnt.PikminBombRock and not hitEnt.PikIgnore)) and hitEnt:Health() > 0
		and (self.Thrown or self.AttackTarget == hitEnt) then
		timer.Simple(0, function()
			if IsValid(self) and not self.Dead and IsValid(hitEnt) then self:StartTouch(hitEnt) end
		end)
		return
	end
	if data.HitEntity.Breakable and (self.AttackTarget == data.HitEntity or self.Thrown) then timer.Simple(0,function() self:LatchOn(data.HitEntity) end) return end
	if self.Thrown then
		if self.Color == 10 and data.HitEntity:IsWorld() and self:CarrotTryPlant() then return end
		local validcarry = IsCarryObject(data.HitEntity)
		if data.HitEntity:IsWorld() or (not data.HitEntity:IsNPC() and not data.HitEntity:IsPlayer()) or validcarry then
			if validcarry then self:Charge(data.HitEntity) self.NextHop = CurTime()+1 end
			if table.KeyFromValue(ValidEnemyList,data.HitEntity:GetClass()) and data.HitEntity:Health() > 0 then return end
			if not self.PikPly and not data.HitEntity.PikInteract and not self.AttackTarget then self:Disband() end
			self.Thrown = false
		end
	end
end

function ENT:StartTouch(obj)
	-- Don't let brushing the near side override a reserved carry spot.
	if self.CarryObject==obj or (self.IsCarry and self.AttackTarget==obj) then return end
	if obj == self.AttackTarget and obj.Breakable and not self.Thrown then
		self:LatchOn(obj)
		return
	end
	if not (self.AttackTarget or self.Thrown) then
		if obj:IsPlayer() then
			if self.Dismissed then
				self:Join(obj)
			end
		end
		if not self.AttackTarget and IsValid(self.Olimar) and self.Olimar.SwarmVec then
			if self:IsValidVictim(obj) then
				self.AttackTarget = obj
				self:LatchOn(obj)
			elseif IsCarryObject(obj) then
				self:Charge(obj)
			end
		end
	else
		if (obj == self.AttackTarget or self.Thrown or SwarmTouch) and not self.Attacking and self:IsValidVictim(obj) then
			self.AttackTarget = obj
			self:LatchOn(obj)
		end
	end
	if (obj:GetClass() == "prop_combine_ball") then
		if IsValid(self) and not self.Dissolving and not (self.Color == 2 or self.Color == 6 or self.Color == 9) then
			self.Dissolving = true
			self:EmitSound(PikiSnd("pikmin/pikmin_die.wav", self.P1), 100, math.random(95, 110))
			local mdl = self:CreatePikRagdoll(true)
			local dissolve = ents.Create("env_entity_dissolver")
			dissolve:SetPos(mdl:GetPos())
			mdl:SetName(tostring(mdl))
			dissolve:SetKeyValue("target", mdl:GetName())
			dissolve:SetKeyValue("dissolvetype", "0")
			dissolve:Spawn()
			dissolve:Fire("Dissolve", "", 0)
			dissolve:Fire("kill", "", 1)
			dissolve:EmitSound(Sound("NPC_CombineBall.KillImpact"))
			mdl:Fire("sethealth", "0", 0)
			self:Remove()
		end
	end
end

--Duplicator/Save support
function ENT:PreEntityCopy()
	local data = {
		Drinking=self.Drinking,
		Dead=self.Dead,
		Color=self.Color,
		Level=self.Level,
		P1=self.P1,
		params=self.params
	}
	if not self.PikPly then
		data.Olimar=IsValid(self.Olimar) and self.Olimar:UserID()
	end
	if not self.Dead then
		data.Cycle=self.PikMdl:GetCycle()
		local parent = self:GetParent()
		if IsValid(parent) then data.Parent = parent:EntIndex() data.ppos = self:GetPos()-parent:GetPos() end
		if self.CarryObject and IsValid(self.CarryObject) then data.CarryObject = self.CarryObject:EntIndex() end
		if self.AttackTarget and IsValid(self.AttackTarget) then data.AttackTarget = self.AttackTarget:EntIndex() end
	end
	duplicator.StoreEntityModifier(self,"PikInfo",data)
end

function ENT:PostEntityPaste(ply,ent,created)
	local pikinfo = ent.EntityMods.PikInfo
	if pikinfo then
		if self.PikPly then self:Remove() return end
		if pikinfo.Dead then self:Remove() return end
		self.Color = pikinfo.Color
		self.Level = pikinfo.Level
		self.P1 = pikinfo.P1
		self:SetModel(ColorCollideTable[self.Color])
		self.PikMdl:SetPikColor(self.Color)
		self.PikMdl:SetPikLevel(math.min(2,self.Level))
		self.PikMdl:SetModel(PikiModelPath(self.Color, self.Level, self.P1))
		self.PikMdl.Cycle = pikinfo.Cycle
		self.PikMdl:RefreshAnim() -- apply pasted cycle
		self.BaseMoveForce = GetConVar("pik_speed" .. self.Color):GetFloat()
		self.MoveForce = self.BaseMoveForce + self.Level*(self.Color == 5 and 320 or (self.Color == 4 or self.Color == 8) and 150 or 250)
		self.ZForceVector = (self.Color == 4 or self.Color == 8) and Vector(0,0,425) or self.Color == 7 and Vector(0,0,0) or Vector(0,0,325)
		self.JumpVector = Vector(0,0,(self.Color == 4 or self.Color == 8) and 2000 or 1750)
		self.HighJumpVector = self.JumpVector*2
		self.CarryForce = (self.Color == 4 or self.Color == 8) and 4000 or 50
		self.CarryWeight = (self.Color == 4 or self.Color == 8) and 10 or 1
		self.Called = false
		
		local time = CurTime()
		self.NextHop = time
		self.NextObHop = time
		self.NextAttack = time
		self.ThrowNext = time
		self.DismissTimer = time
		
		if pikinfo.Olimar then
			local ply = Player(pikinfo.Olimar)
			if IsValid(ply) then
				self.Dismissed = false
				self.Olimar = ply
				self.PikMdl:SetDismissed(false)
			end
		end
		
		self.params = pikinfo.params
		
		if pikinfo.CarryObject then
			self.Carrying = false
			timer.Simple(0.1,function()
				local find = constraint.Find(self,created[pikinfo.CarryObject],"Weld",0,0)
				if find then find:Remove() end
				self:Charge(created[pikinfo.CarryObject])
			end)
		end
		
		if pikinfo.AttackTarget then
			self.AttackTarget = created[pikinfo.AttackTarget]
			if self.Attacking then
				self:SetPos(self.AttackTarget:GetPos()+pikinfo.ppos)
				self:SetParent(self.AttackTarget)
			end
		end
		
		if pikinfo.Drinking and pikinfo.Parent then
			local parent = created[pikinfo.Parent]
			parent:StartTouch(self)
		end
		
		if self.BurnTick then
			self.BurnTick = nil
			self:Ignite(1000,0)
		end
		if self.GasTick then
			self.GasTick = nil
		end
		if self.DrownTick then
			self.DrownTick = nil
			self.Drowning = false
		end
	end
	ent.EntityMods = nil
end

-- this code is so chonky, I wonder if we can cut down.
-- mfw it got bigger