AddCSLuaFile("pikmin_grow_up1.lua")
AddCSLuaFile("cl_init.lua")
AddCSLuaFile("shared.lua")
include('shared.lua')

ENT.CurAnim = "idle"

function ENT:Initialize()
	self:DrawShadow(false)
	self:SetPikColor(1)
	self.Cycle = self.Cycle or math.Rand(0,1)
	-- apply initial anim set before spawn
	self:ApplyAnim()
end

function ENT:ApplyAnim()
	self.LastAnim = self.CurAnim
	self:ResetSequence(self.CurAnim)
	if self.Cycle then self:SetCycle(self.Cycle) self.Cycle = nil end
	self:SetPlaybackRate((self.PlaybackRate or 1.0) * (self.DopeRate or 1))
end

function ENT:SetAnim(anim)
	self.CurAnim = anim
	if self.LastAnim ~= anim then self:ApplyAnim() end
end

-- re-apply animation unconditionally
function ENT:RefreshAnim(anim)
	if anim then self.CurAnim = anim end
	self:ApplyAnim()
end

function ENT:SetRate(rate)
	self.PlaybackRate = rate
	self:SetPlaybackRate(rate * (self.DopeRate or 1))
end

-- spiced Pikmin animate at 2x speed
function ENT:SetDopeRate(mult)
	self.DopeRate = mult
	self:SetPlaybackRate((self.PlaybackRate or 1.0) * mult)
end
function ENT:Think()
	self:NextThink(CurTime())
	return true
end
