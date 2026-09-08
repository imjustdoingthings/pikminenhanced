AddCSLuaFile()
ENT.Type = "point"
ENT.Base = "base_entity"
ENT.Spawnable = false

local CELL = 16

-- First squadmate of pik1 sitting within 1 unit of pos
local function FindOverlap(grid, posOf, pik1, pos)
	local px, py, pz = pos.x, pos.y, pos.z
	for gx = math.floor((px - 1) / CELL), math.floor((px + 1) / CELL) do
		local cx = grid[gx]
		if cx then
			for gy = math.floor((py - 1) / CELL), math.floor((py + 1) / CELL) do
				local cy = cx[gy]
				if cy then
					for gz = math.floor((pz - 1) / CELL), math.floor((pz + 1) / CELL) do
						local bucket = cy[gz]
						if bucket then
							for k = 1, #bucket do
								local v = bucket[k]
								if v ~= pik1 and posOf[v]:DistToSqr(pos) <= 1 then return v end
							end
						end
					end
				end
			end
		end
	end
end

function ENT:Initialize()
end

function ENT:Think()
	-- Separation logic is server-only
	if SERVER and PikminCount ~= 0 then
		local pikDict = {}
		for i = 1, PikminCount do
			local v = PikminList[i]
			if IsValid(v) and IsValid(v.Olimar) and not v.Drowning and not v.Attacking and not v.Drinking and not v.Carrying then
				local t = pikDict[v.Olimar]
				if not t then t = {} pikDict[v.Olimar] = t end
				t[#t+1] = v
			end
		end
		for ply,pikt in pairs(pikDict) do
			local n = #pikt
			if n == 1 then continue end

			-- Bucket the squad into a coarse grid
			local grid, posOf = {}, {}
			for i = 1, n do
				local pk = pikt[i]
				local p = pk:GetPos()
				posOf[pk] = p
				local cx = grid[math.floor(p.x / CELL)]
				if not cx then cx = {} grid[math.floor(p.x / CELL)] = cx end
				local cy = cx[math.floor(p.y / CELL)]
				if not cy then cy = {} cx[math.floor(p.y / CELL)] = cy end
				local cz = cy[math.floor(p.z / CELL)]
				if not cz then cz = {} cy[math.floor(p.z / CELL)] = cz end
				cz[#cz+1] = pk
			end

			for i = 1, n do
				local pik1 = pikt[i]
				local pos = posOf[pik1]
				local pik2 = IsValid(pik1.Phys) and FindOverlap(grid, posOf, pik1, pos)
				if pik2 then
					local other = posOf[pik2]
					-- push apart horizontally only
					pik1.Phys:ApplyForceCenter(Vector((pos.x-other.x)*100, (pos.y-other.y)*100, 0))
				end
			end
		end
	end
	self:NextThink(CurTime()+0.1)
	return true
end
