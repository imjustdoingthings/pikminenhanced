-- Guide Winged Pikmin toward walker contact points using their normal flight path.
function ENT:GuideToWalker(walker,goal,radius)
	if walker.PikIgnore or walker:Health() <= 0 or self.Attacking or self.PikPly
		or self.Called or self.Dismissed or self.ShakingOff or self.Carrying or self.Drinking
		or self.BurnTick or self.Poison or self.Drowning or self.Bubble then return end
	if self.AttackTarget and self.AttackTarget ~= walker then return end

	local center = self:WorldSpaceCenter()
	local delta = goal-center
	local contact = delta:LengthSqr() < (radius+14)^2
	if not self.AttackTarget then
		if not self.Thrown and not (IsValid(self.Olimar) and self.Olimar.SwarmVec) then return end
		if delta.x^2+delta.y^2 > (radius+90)^2 or math.abs(delta.z) > 650 then return end
	end
	if not self.AttackTarget or contact then
		if util.TraceLine({start=center,endpos=goal,mask=MASK_SOLID_BRUSHONLY}).Hit then return end
	end
	if not self.AttackTarget then
		self:Charge(walker)
		if self.AttackTarget ~= walker then return end
	end
	self.WingedWalker,self.WingedGoal = walker,goal
	if self.Thrown then
		self.Thrown = false
		if IsValid(self.Phys) then
			self.Phys:EnableGravity(false)
			self.Phys:SetVelocity(delta:GetNormalized()*math.min(240,delta:Length()*2))
		end
	end
	if contact then self:StartTouch(walker) end
end
