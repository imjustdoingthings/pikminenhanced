-- Align the reticle ring, forward arrow, and marker with the aimed surface slope.
local parts = include("pikmin_reticle_mesh.lua")
local white = CreateMaterial("pikmin_aim_white", "UnlitGeneric", {
	["$basetexture"] = "models/debug/debugwhite",
	["$vertexcolor"] = "1",
	["$nocull"] = "1"
})

-- Cursor colors matching addon Pikmin types plus the four extras.
local colors = {
	[0] = Color(255,255,255),
	Color(255,30,0), Color(255,210,0), Color(0,50,255),
	Color(120,0,250), Color(255,230,255), Color(255,140,0),
	Color(255,115,190), Color(145,145,160), Color(180,90,200), Color(255,110,20)
}

local function build(part)
	local triangles = {}
	for i, index in ipairs(part.indices) do
		local v = part.vertices[index]
		triangles[i] = {
			pos = Vector(v[1], v[2], v[3]), u = 0, v = 0,
			color = Color(v[4], v[4], v[4])
		}
	end
	part.mesh = Mesh()
	part.mesh:BuildFromTriangles(triangles)
end

return function(ply, tr, kind)
	if not tr.Hit or tr.HitSky then return end
	local up = tr.HitNormal:GetNormalized()
	local forward = tr.HitPos - ply:GetPos()
	forward = forward - up * forward:Dot(up)
	if forward:LengthSqr() < 0.0001 then
		local axis = math.abs(up.z) < 0.99 and Vector(0,0,1) or Vector(1,0,0)
		forward = axis - up * axis:Dot(up)
	end
	local transform = Matrix()
	transform:SetAngles(forward:AngleEx(up))
	transform:SetTranslation(tr.HitPos + up * 2)

	if not parts[1].mesh then
		for _, part in ipairs(parts) do build(part) end
	end

	-- Smooth pulse between pink and white for the ring border.
	local t = 1 - math.abs(CurTime() % 1 * 2 - 1)
	local green = (168 / 255) * t * t * (3 - 2 * t)
	local tint = colors[kind] or colors[0]
	local r,g,b = render.GetColorModulation()
	cam.PushModelMatrix(transform)
	render.SetMaterial(white)
	render.SetColorModulation(1, green, 1)
	parts[1].mesh:Draw()
	render.SetColorModulation(1, 0, 1)
	parts[2].mesh:Draw()
	render.SetColorModulation(tint.r / 255, tint.g / 255, tint.b / 255)
	parts[3].mesh:Draw()
	render.SetColorModulation(r,g,b)
	cam.PopModelMatrix()
end
