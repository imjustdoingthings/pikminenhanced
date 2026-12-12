-- Third-person Pikmin camera presets and behavior (distances, pitch angles, FOV, height, captain weight, max squad offset).
local behind = {
	{600,20,10,25,1000,17.5}, {600,21,23,38,500,55}, {900,25,26,40,400,130}
}
local overhead = {
	{900,60,10,40,1000,27.5}, {900,60,20,70,500,75}, {1200,60,30,100,200,165}
}
local close = {250,12,35,10,1000,27.5}
local unit = 2
local enabled = GetConVar("pikmin_camera")
local zoom = GetConVar("pikmin_camera_zoom")
local birds = GetConVar("pikmin_camera_birds")
local cam,zoomStart,centerUntil,centering
local squad,nextScan = {},0

concommand.Add("+pikmin_camera_zoom", function()
	if enabled:GetBool() and not zoomStart then
		zoomStart=CurTime()
		zoom:SetInt(zoom:GetInt()%3+1)
	end
end)
concommand.Add("-pikmin_camera_zoom", function() zoomStart=nil end)

local function center()
	centerUntil=CurTime()+0.6
end
concommand.Add("pikmin_camera_center",center)
concommand.Add("+pikmin_camera_center",function() center() centering=true end)
concommand.Add("-pikmin_camera_center",function() centering=false end)

-- Compute camera target point weighted toward the player's active following squad.
local function focus(ply,pos,preset,now)
	if now>=nextScan then
		squad=ents.FindByClass("pikmin")
		nextScan=now+0.15
	end
	local sum,weight=Vector(),preset[5]
	for _,p in ipairs(squad) do
		if IsValid(p) and p:GetOlimar()==ply and not p:GetThrown() and not p:GetBuried()
			and not p:GetCrushed() and not p:GetNWBool("PikminBusy") and not IsValid(p:GetParent()) then
			sum=sum+(p:GetPos()-pos)
			weight=weight+1
		end
	end
	local offset=sum/weight
	local limit=preset[6]*unit
	if offset:LengthSqr()>limit*limit then offset=offset:GetNormalized()*limit end
	return pos+offset+Vector(0,0,preset[4]*unit)
end

-- Step along the ground below the camera arc so slopes lift the pitch cleanly;
-- wall and ceiling clipping are handled separately below.
local function terrain(goal,yaw,pitch,radius)
	local angle=math.rad(pitch)
	local back=-Angle(0,yaw,0):Forward()
	for i=1,15 do
		local r=radius*unit*i/15
		local point=goal+back*(r*math.cos(angle))+Vector(0,0,r*math.sin(angle))
		local clearance=i*5*unit
		local tr=util.TraceLine({start=point+Vector(0,0,128),endpos=point-Vector(0,0,clearance),
			mask=MASK_SOLID_BRUSHONLY})
		if tr.Hit and not tr.StartSolid and tr.HitNormal.z>0 then
			angle=math.max(angle,math.atan2(tr.HitPos.z+clearance-goal.z,r))
		end
	end
	return math.deg(angle)
end

local hull=Vector(8,8,8)
local function sweep(from,to)
	return util.TraceHull({start=from,endpos=to,mins=-hull,maxs=hull,mask=MASK_SOLID_BRUSHONLY})
end
local function blend(rate,frames) return 1-(1-rate)^frames end

hook.Add("CalcView","PikminThirdPersonCamera",function(ply,pos,angles,fov)
	if not enabled:GetBool() or not ply:Alive() or ply:GetNWBool("ispikmin")
		or ply:InVehicle() or ply:GetViewEntity()~=ply then
		cam,zoomStart,centerUntil,centering=nil,nil,nil,nil
		return
	end
	local now=CurTime()
	local feet=ply:GetPos()
	local level=math.Clamp(zoom:GetInt(),1,3)
	local mode=birds:GetInt()
	local held=zoomStart and now-zoomStart>=1
	local preset=held and close or (mode==1 and behind or overhead)[level]
	local target=focus(ply,feet,preset,now)
	local pitch=not held and mode==3 and 82 or preset[2]
	local yaw=ply:EyeAngles().y
	local wep=ply:GetActiveWeapon()
	local captain=IsValid(wep) and wep:GetClass()=="olimar_gun"
	if not cam or cam.player~=ply or cam.feet:DistToSqr(feet)>600^2 or now-cam.time>0.5 then
		cam={player=ply,time=now,focus=target,yaw=yaw,goalYaw=yaw,speed=0,
			distance=preset[1]*unit,pitch=pitch,fov=preset[3],clearance=0,boom=preset[1]*unit}
	end
	local frames=math.Clamp((now-cam.time)*30,0,4)
	cam.time,cam.feet=now,feet
	-- Mouse aim controls the whistle independently of the camera; tap center to snap
	-- behind Olimar, or hold center and strafe to orbit.
	if not captain or (centerUntil and now<centerUntil) then
		cam.goalYaw=yaw
		cam.speed=0
	else
		local stick=0
		if centering then
			stick=(ply:KeyDown(IN_MOVELEFT) and 1 or 0)-(ply:KeyDown(IN_MOVERIGHT) and 1 or 0)
		end
		cam.speed=math.Clamp(cam.speed+stick*0.005*frames,-0.9/30,0.9/30)
		cam.goalYaw=math.NormalizeAngle(cam.goalYaw+math.deg(cam.speed)*frames)
		cam.speed=cam.speed*0.85^frames
	end
	cam.yaw=math.NormalizeAngle(cam.yaw+math.AngleDifference(cam.goalYaw,cam.yaw)*blend(0.15,frames))
	if held~=cam.held then
		if held then surface.PlaySound("pikmin/camera.wav") end
		cam.held=held
	end
	local correction=0
	if mode==1 or held then
		correction=terrain(target,cam.goalYaw,pitch,held and 250 or 300)-pitch
	end
	cam.clearance=math.Approach(cam.clearance,correction,math.deg(0.005)*frames)
	local rate=blend(0.1,frames)
	cam.pitch=Lerp(rate,cam.pitch,pitch+cam.clearance)
	cam.distance=Lerp(rate,cam.distance,preset[1]*unit)
	cam.fov=Lerp(rate,cam.fov,preset[3])
	cam.focus=LerpVector(held and blend(0.175,frames) or rate,cam.focus,target)
	local view=Angle(cam.pitch,cam.yaw,0)
	local forward=view:Forward()
	-- Keep the pivot reachable when a squad is on the other side of a wall.
	local pivot=sweep(pos,cam.focus)
	local origin=pivot.StartSolid and pos or pivot.HitPos
	local trace=sweep(origin,origin-forward*cam.distance)
	local room=trace.StartSolid and 0 or trace.Fraction*cam.distance
	-- Apply extra damping only when coming out of cover, not on normal zoom.
	cam.obstruction=math.max(1-room/cam.distance,(cam.obstruction or 0)*0.8^frames)
	cam.boom=cam.distance*(1-cam.obstruction)
	-- Source takes horizontal FOV at 4:3. Widen it when forced against a wall.
	local span=math.tan(math.rad(cam.fov)*0.5)*cam.distance
	if PikminUpdateSoundCamera then PikminUpdateSoundCamera(origin,forward,cam.boom,cam.fov) end
	local hfov=math.deg(2*math.atan(span*4/3/math.max(1,cam.boom)))
	return {origin=origin-forward*cam.boom,angles=view,fov=math.min(100,hfov),drawviewer=true}
end)
