-- Virtual carry ring around carryable props and carcasses; only final grip welds to the object.
local tau = 2*math.pi
local function active(p,obj)
	return IsValid(p) and not p.Dead and (p.CarryObject==obj or
		(p.AttackTarget==obj and p.IsCarry and not p.IsHeldForThrow))
end

function ENT:FreeCarrySlot()
	local obj,i = self.SlotObject,self.CarrySlot
	if IsValid(obj) and obj.PikRing and obj.PikRing.slots[i]==self then
		obj.PikRing.slots[i]=nil
		if not next(obj.PikRing.slots) then obj.PikRing=nil end
	end
	self.SlotObject,self.CarrySlot,self.SlotBest,self.SlotDeadline,self.SlotOrbiting=nil,nil,nil,nil,nil
end

local function geometry(obj,n,pos)
	local center,base,radius,rx,ry
	if obj.PikminCarcassPrepared and obj:GetClass()=="prop_physics" then
		-- Fit the carry ring tightly around box-shaped carcasses using their local footprint.
		local a,b=obj:OBBMins(),obj:OBBMaxs()
		base=Vector((a.x+b.x)*0.5,(a.y+b.y)*0.5,a.z)
		center=obj:LocalToWorld(base)
		local hx,hy=(b.x-a.x)*0.5,(b.y-a.y)*0.5
		local pad=math.max(10,(n*12-4*(hx+hy))/8)
		rx,ry=hx+pad,hy+pad
	else
		local lo,hi=obj:WorldSpaceAABB()
		center=(lo+hi)*0.5
		center.z=lo.z
		base=obj:WorldToLocal(center)
		-- Include foot clearance and leave room for a full complement on small props.
		radius=math.max((hi.x-lo.x)*0.5+8,(hi.y-lo.y)*0.5+8,12,n*12/tau)
	end
	local delta=pos-center
	return {slots={},n=n,radius=radius,rx=rx,ry=ry,base=base,
		phase=math.atan2(delta.y,delta.x)-math.rad(obj:GetAngles().y)}
end

local function ringRadius(ring,angle,obj)
	if not ring.rx then return ring.radius end
	local localAng=angle-math.rad(obj:GetAngles().y)
	return 1/math.max(math.abs(math.cos(localAng))/ring.rx,math.abs(math.sin(localAng))/ring.ry)
end

local function claim(ring,obj,pos,center,angle)
	-- Pick the middle of the widest open arc, breaking ties by shortest approach.
	local slots,n=ring.slots,ring.n
	local first
	for i,p in pairs(slots) do
		if not active(p,obj) then slots[i]=nil
		elseif not first then first=i end
	end
	local from=math.atan2(pos.y-center.y,pos.x-center.x)
	local best,score,prev=nil,-math.huge,first or 0
	for step=1,n do
		local i=((first or 0)+step)%n
		if not first or slots[i] then
			local gap=(i-prev)%n
			if first and gap==0 then gap=n end
			if not first or gap>1 then
				local a=first and prev+math.floor(gap/2) or i
				local b=first and prev+math.ceil(gap/2) or i
				for k=a,b do
					local s=gap*3+math.cos(angle+tau*k/n-from)
					if s>score then best,score=k%n,s end
				end
			end
			prev=i
		end
	end
	return best
end

function ENT:ReserveCarrySlot(obj)
	self:FreeCarrySlot()
	local phys=obj:GetPhysicsObject()
	if not IsValid(phys) or not phys:IsMotionEnabled() then return false end
	local info=PikiCarryDict[obj:GetModel()]
	local n=obj:GetNWInt("pikimax")
	if n<=0 then
		n=info and info[2] or math.max(1,math.floor(phys:GetMass()/10)*2)
		obj:SetNWInt("pikimax",n)
	end
	if obj:GetNWInt("pikiweight")<=0 then
		obj:SetNWInt("pikiweight",info and info[1] or math.max(1,math.floor(phys:GetMass()/10)))
	end
	if obj:GetNWInt("piki")>=n then return false end
	local pos=self:GetPos()
	-- A tool edit must not renumber the grips of existing carriers.
	local ring=obj.PikRing
	if not ring or (ring.n~=n and not next(ring.slots)) then
		ring=geometry(obj,math.min(n,128),pos)
		obj.PikRing=ring
	end
	local i=claim(ring,obj,pos,obj:LocalToWorld(ring.base),ring.phase+math.rad(obj:GetAngles().y))
	if not i then return false end
	ring.slots[i]=self
	self.CarrySlot,self.SlotObject=i,obj
	return true
end

function ENT:ApproachCarrySlot(obj,pos,now)
	local ring=obj.PikRing
	local i=self.CarrySlot
	if self.SlotObject~=obj or not ring or ring.slots[i]~=self then
		if not self:ReserveCarrySlot(obj) then self:Drop() return end
		ring,i=obj.PikRing,self.CarrySlot
	end
	local center=obj:LocalToWorld(ring.base)
	local angle=ring.phase+math.rad(obj:GetAngles().y)+tau*i/ring.n
	local function point(a,extra)
		local r=ringRadius(ring,a,obj)+(extra or 0)
		return center+Vector(math.cos(a)*r,math.sin(a)*r,1-self:OBBMins().z)
	end
	local goal=point(angle)
	local d=goal-pos
	local dist=d:Length()
	local here=math.atan2(pos.y-center.y,pos.x-center.x)
	local delta=math.atan2(math.sin(angle-here),math.cos(angle-here))
	local rHere=ringRadius(ring,here,obj)
	local arc=math.acos(math.min(1,rHere/math.max(1,(pos-center):Length2D())))
	local bend=math.min(0.38,math.acos(rHere/(rHere+8)))
	local orbiting=math.abs(delta)>arc+bend
	-- Track angle while circling wide carcasses so far-side slots don't time out.
	if self.SlotOrbiting~=orbiting then self.SlotOrbiting,self.SlotBest=orbiting,nil end
	local prog=orbiting and math.abs(delta)*100 or dist
	local step=orbiting and 2 or 3
	if not self.SlotBest or prog<self.SlotBest-step then
		self.SlotBest,self.SlotDeadline=prog,now+4
	elseif now>self.SlotDeadline then
		self:Drop()
		return
	end
	if d.x*d.x+d.y*d.y<=16^2 and math.abs(d.z)<32 then
		-- Require clear space for the last short step, even on non-touching ragdolls.
		local mins=self:OBBMins()
		if obj.PikminCarcassPrepared then
			-- Project each grip to its own patch of floor. A settled physics
			-- box can extend a few units below the map or sit on a slope.
			local floor=util.TraceLine({start=goal+Vector(0,0,16),endpos=goal-Vector(0,0,24),
				mask=MASK_SOLID_BRUSHONLY})
			if floor.Hit and not floor.StartSolid and floor.HitNormal.z>0.65 then
				goal.z=floor.HitPos.z+1-mins.z
			end
		end
		mins.z=mins.z+2 -- tolerate the resting contact with the floor
		local tr=util.TraceHull({start=pos,endpos=goal,mins=mins,maxs=self:OBBMaxs(),
			filter={self,obj},mask=MASK_SOLID_BRUSHONLY})
		if not tr.Hit and not tr.StartSolid then
			self:Carry(obj,goal,center)
			return
		end
	end
	-- Follow a tangent until a direct approach would clear the payload.
	if orbiting then
		return point(here+(delta<0 and -1 or 1)*(arc+bend),10)
	end
	return goal
end

-- Swarming past the flank of a carcass may never generate StartTouch.
-- Only recruit within arm's reach and on the same side of world geometry.
function ENT:FindSwarmLoad(pos,now)
	if now<(self.NextLoadScan or 0) then return end
	self.NextLoadScan=now+0.2
	local best,dist=nil,24^2
	for _,obj in ipairs(ents.FindInSphere(pos,24)) do
		local class=obj:GetClass()
		if (class=="prop_physics" or class=="prop_ragdoll") and not obj.PikIgnore
			and IsCarryObject(obj) and (obj:GetNWInt("pikimax")==0 or obj:GetNWInt("piki")<obj:GetNWInt("pikimax")) then
			local near=obj:NearestPoint(pos)
			local d=near:DistToSqr(pos)
			if d<dist and not util.TraceLine({start=pos,endpos=near,mask=MASK_SOLID_BRUSHONLY}).Hit then
				best,dist=obj,d
			end
		end
	end
	if best then self:Charge(best) end
end
