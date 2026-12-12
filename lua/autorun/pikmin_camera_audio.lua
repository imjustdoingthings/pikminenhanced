-- Compensate 3D sound attenuation for the third-person Pikmin camera without affecting music or UI cues.
if SERVER then AddCSLuaFile() end
local message="PikminCameraCue"
local function spatial(data)
	local name=data.SoundName
	if not name or not data.SoundLevel or data.SoundLevel<=0 or data.SoundLevel>255 then return end
	-- Keep stop, change-volume and change-pitch messages on the original channel.
	if bit.band(data.Flags or 0,7)~=0 then return end
	local path=name:lower():gsub("^[^%w]+","")
	if path:sub(1,7)~="pikmin/" or path:sub(1,13)=="pikmin/music/" or
		path=="pikmin/theme.wav" or path=="pikmin/camera.wav" then return end
	if IsValid(data.Entity) and not data.Entity:IsWorld() then return data.Entity:GetPos() end
	return data.Pos
end

if SERVER then
	util.AddNetworkString(message)
	-- Server-only sounds don't reliably reach the client EntityEmitSound hook,
	-- so forward starts to nearby third-person players for local attenuation.
	hook.Add("EntityEmitSound",message,function(data)
		local pos=spatial(data)
		if not pos or (data.SoundTime or 0)>CurTime() then return end
		local recipients=RecipientFilter()
		recipients:AddPAS(pos)
		local needed=false
		for _,ply in ipairs(recipients:GetPlayers()) do
			if ply:GetInfoNum("pikmin_camera",0)==1 and ply:Alive() and not ply:GetNWBool("ispikmin") then
				needed=true
				break
			end
		end
		if not needed then return end
		net.Start(message)
		net.WriteString(data.SoundName)
		net.WriteVector(pos)
		net.WriteEntity(IsValid(data.Entity) and data.Entity or NULL)
		net.WriteInt(data.Channel or CHAN_AUTO,16)
		net.WriteFloat(data.Volume or 1)
		net.WriteUInt(data.SoundLevel,8)
		net.WriteUInt(data.Flags or 0,16)
		net.WriteUInt(data.Pitch or 100,8)
		net.WriteUInt(data.DSP or 0,8)
		net.Send(recipients)
		return false
	end)
	return
end

local eye,listener,updated
function PikminUpdateSoundCamera(origin,forward,boom,vfov)
	-- Place the virtual sound listener partway along the camera boom using vertical FOV.
	eye=origin-forward*boom
	listener=origin-forward*(boom*math.tan(math.rad(vfov)*0.5))
	updated=CurTime()
end

local function adjusted(level,pos)
	if not listener or CurTime()-updated>0.25 or not GetConVar("pikmin_camera"):GetBool() then return level end
	local ply=LocalPlayer()
	if not IsValid(ply) or not ply:Alive() or ply:GetNWBool("ispikmin") or ply:InVehicle() or ply:GetViewEntity()~=ply then return level end
	-- Keep emitter entity, stereo pan, and moving channels intact; clamp max-volume floor to 240 units.
	local distance=math.max(240,listener:Distance(pos))
	local ratio=eye:Distance(pos)/distance
	if ratio<=1 then return level end
	local db=20*math.log(ratio)/math.log(10)
	return level+math.min(24,math.floor(db+0.5))
end

local replaying=false
hook.Add("EntityEmitSound",message,function(data)
	if replaying then return end
	local pos=spatial(data)
	if not pos then return end
	local level=adjusted(data.SoundLevel,pos)
	if level==data.SoundLevel then return end
	data.SoundLevel=level
	return true
end)

net.Receive(message,function()
	local name,pos,ent=net.ReadString(),net.ReadVector(),net.ReadEntity()
	local channel,volume,level=net.ReadInt(16),net.ReadFloat(),net.ReadUInt(8)
	local flags,pitch,dsp=net.ReadUInt(16),net.ReadUInt(8),net.ReadUInt(8)
	local index=IsValid(ent) and ent:EntIndex() or 0
	replaying=true
	EmitSound(name,pos,index,channel,volume,adjusted(level,pos),flags,pitch,dsp)
	replaying=false
end)
