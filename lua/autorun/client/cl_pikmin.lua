include("autorun/sh_pikmin.lua")

HideOlimarHUD = false
CreateConVar("pikmin_nohud","0",{FCVAR_ARCHIVE},"hide the weapon HUD")
cvars.AddChangeCallback("pikmin_nohud",function(name,ov,nv) HideOlimarHUD = nv == "1" and true or false end)

local PikiMenu = nil

local function SpawnPikminMenu(ply, cmd, args)
	if args[1] == "0" then if PikiMenu then PikiMenu:Close() end return end
	if PikiMenu then return end
	if args[1] == "2" and LocalPlayer():GetNWBool("ispikmin") then return end
	if not LocalPlayer():Alive() then return end
	local w, h = surface.ScreenWidth(), surface.ScreenHeight()
	local frame = vgui.Create("DFrame")
	
	local MenuType = tonumber(args[1]) or 0
	-- 6 / 7: Pikmin 1 Pikmin / sprout spawn windows
	local isP1 = MenuType == 6 or MenuType == 7
	
	if MenuType == 3 then
		frame:SetSize((w * .4), (h * .275))
	elseif isP1 then
		frame:SetSize((w * .5), (h * .35))
	else
		frame:SetSize((w * .98), (h * .35))
	end
	
	PikiMenu = frame
	
	local W = frame:GetWide();
	local H = frame:GetTall();
	
	function frame:OnClose()
		PikiMenu = nil
		gui.EnableScreenClicker(false)
	end
	frame:SetPos(((w * .5) - (W * .5)), (h * .125));
	frame:SetVisible(true);
	
	frame:SetTitle("#pikispawn")
	if MenuType ~= 0 then frame:SetTitle("#pikispawn"..MenuType) end
	
	if MenuType <= 2 or isP1 then
		local piktbl = isP1 and (MenuType == 7 and {"red", "yellow", "blue"} or {"red", "yellow", "blue", "puffmin"}) or {
			"red",
			"yellow",
			"blue",
			"purple",
			"white",
			"bulbmin",
			"pink",
			"rock",
			"mushroom",
			"carrot"
		}
		
		local qtySlider = nil
		if MenuType ~= 2 then
			qtySlider = vgui.Create("DNumSlider", frame)
			qtySlider:SetPos((W * .1), (H * .75))
			qtySlider:SetWide((W * .35))
			qtySlider:SetTall((H * .1))
			qtySlider:SetText("Quantity:")
			qtySlider:SetMin(1)
			qtySlider:SetMax(100)
			qtySlider:SetDecimals(0)
			qtySlider:SetValue(1)
		end
		
		local matCombo = vgui.Create("DComboBox", frame)
		matCombo:SetPos(MenuType == 2 and (W * .3) or (W * .55), (H * .77))
		matCombo:SetWide(MenuType == 2 and (W * .4) or (W * .35))
		matCombo:SetTall((H * .06))
		matCombo:SetValue("Leaf")
		matCombo:AddChoice("Leaf", "leaf")
		matCombo:AddChoice("Bud", "bud")
		matCombo:AddChoice("Flower", "flower")

		local inc = 0;
		local itemSpace = (W * 0.9) / #piktbl;
		
		local modelLookup = {bulbmin = "green", mushroom = "puffmin"}
		local createCmd = MenuType == 6 and "pikmin_createp1" or MenuType == 7 and "pikmin_createp1s"
			or ("pikmin_create" .. (MenuType == 1 and "s" or MenuType == 2 and "p" or ""))
		for i = 1, #piktbl do //lets do this neatly...
			local btn = vgui.Create("DModelPanel", frame);
			btn:SetPos(((W * .05) + inc), (H * .15));
			btn:SetWide(itemSpace * 0.95);
			btn:SetTall((H * .55));
			btn:SetModel("models/pikmin/" .. (isP1 and "p1/" or "") .. "pikmin_" .. (modelLookup[piktbl[i]] or piktbl[i]) .. "1.mdl");
			btn:SetLookAt(Vector(0, 0, 25));
			btn:SetFOV(56);
			btn:SetAmbientLight(Color(80, 80, 80));
			btn:SetCamPos(Vector(60, 15, 40));
			btn:SetAnimSpeed(math.Rand(.9, 1.2));
			btn:SetAnimated(true);
			if piktbl[i] == "pink" then
				btn.Entity:ResetSequence(btn.Entity:LookupSequence("idle"));
			else
				local seq = btn.Entity:LookupSequence("dismissed")
				if seq < 0 then seq = btn.Entity:LookupSequence("idle") end
				btn.Entity:ResetSequence(seq);
			end
			function btn:LayoutEntity(ent)
				self:RunAnimation();
			end
			function btn:DoClick()
				local _, mat = matCombo:GetSelected()
				mat = mat or "leaf"
				local qty = qtySlider and math.floor(qtySlider:GetValue()) or 1
				RunConsoleCommand(createCmd, piktbl[i], mat, qty)
				if MenuType == 2 then frame:Close() end
			end
			inc = inc + itemSpace;
		end
		
		local rand = vgui.Create("DButton", frame);
		rand:SetPos((W * .1), (H * .87));
		rand:SetWide((W * .8));
		rand:SetTall((H * .1));
		rand:SetText("#pikirand");
		rand.DoClick = function()
			local _, mat = matCombo:GetSelected()
			mat = mat or "leaf"
			local qty = qtySlider and math.floor(qtySlider:GetValue()) or 1
			RunConsoleCommand(createCmd, "random", mat, qty)
			if MenuType == 2 then frame:Close() end
		end
	elseif MenuType == 3 then
		local onionExist = {}
		for _,v in ipairs(ents.FindByClass("pikmin_onion")) do
			onionExist[v:GetSkin()] = true
		end
		local inc = 0
		-- old onions
		for i = 1,3 do
			if not onionExist[3-i] then
				local btn = vgui.Create("DModelPanel", frame);
				btn:SetPos(((W * .05) + inc), (H * .2))
				btn:SetWide((W * .35))
				btn:SetTall((H * .7))
				btn:SetModel("models/pikmin/onion.mdl")
				btn.Entity:SetSkin(3-i)
				btn:SetLookAt(Vector(0, 0, 25))
				btn:SetFOV(56)
				btn:SetAmbientLight(Color(80, 80, 80))
				btn:SetCamPos(Vector(500, 15, 500))
				btn:SetAnimSpeed(math.Rand(.9, 1.2))
				btn:SetAnimated(true)
				btn.Entity:ResetSequence(btn.Entity:LookupSequence("idle") or 1)
				function btn:LayoutEntity(ent) self:RunAnimation() end
				function btn:DoClick()
					RunConsoleCommand("pikmin_createo", 0, 3-i)
					frame:Close()
				end
				inc = (inc + (24 + (w * .1)))
			end
		end
	elseif MenuType == 5 then
		-- Pikmin 3 Onions
		local onionExist = {}
		for _,v in ipairs(ents.FindByClass("pikmin_onion_p3")) do
			onionExist[v:GetSkin()] = true
		end
		
		frame:SetSize((w * .6), (h * .4))
		W, H = frame:GetWide(), frame:GetTall()
		frame:SetPos(((w * .5) - (W * .5)), (h * .25))
		
		local inc = 0
		local itemSpace = (W * 0.9) / 6
		for i = 0, 4 do
			if not onionExist[i] then
				local btn = vgui.Create("DModelPanel", frame);
				btn:SetPos(((W * .05) + inc), (H * .25));
				btn:SetWide(itemSpace);
				btn:SetTall((H * .6));
				btn:SetModel("models/pikmin/onion_new.mdl");
				btn.Entity:SetSkin(i);
				btn:SetLookAt(Vector(0, 0, 40));
				btn:SetFOV(56);
				btn:SetAmbientLight(Color(80, 80, 80));
				btn:SetCamPos(Vector(250, 15, 250));
				btn:SetAnimated(true);
				function btn:LayoutEntity(ent) self:RunAnimation() end
				function btn:DoClick()
					RunConsoleCommand("pikmin_createo", 1, i)
					frame:Close()
				end
				inc = inc + itemSpace
			end
		end
		
		-- Master Onion (always show if not exists)
		local masterExists = #ents.FindByClass("pikmin_onion_master") > 0
		if not masterExists then
			local btn = vgui.Create("DModelPanel", frame);
			btn:SetPos(((W * .05) + inc), (H * .25));
			btn:SetWide(itemSpace);
			btn:SetTall((H * .6));
			btn:SetModel("models/pikmin/onion_large.mdl");
			btn:SetLookAt(Vector(0, 0, 80));
			btn:SetFOV(56);
			btn:SetAmbientLight(Color(80, 80, 80));
			btn:SetCamPos(Vector(600, 15, 600));
			btn:SetAnimated(true);
			function btn:LayoutEntity(ent) self:RunAnimation() end
			function btn:DoClick()
				RunConsoleCommand("pikmin_createo", 2, 0)
				frame:Close()
			end
		end



	elseif MenuType == 4 then
		local inc = 0
		for i = 1,5 do
			local btn = vgui.Create("DModelPanel", frame);
			btn:SetPos(inc, (H * .2))
			btn:SetWide((W * .2))
			btn:SetTall((H * .7))
			btn:SetModel("models/pikmin/pom.mdl")
			btn.Entity:SetSkin(i-1)
			btn:SetLookAt(Vector(0, 0, 25))
			btn:SetFOV(56)
			btn:SetAmbientLight(Color(80, 80, 80))
			btn:SetCamPos(Vector(140, 15, 140))
			btn:SetAnimSpeed(math.Rand(.9, 1.2))
			btn:SetAnimated(true)
			btn.Entity:ResetSequence(1)
			function btn:LayoutEntity(ent) self:RunAnimation() end
			function btn:DoClick() RunConsoleCommand("pikmin_createb",i) end
			inc = inc + W*.2
		end
	end
	frame:SizeToContents()
	gui.EnableScreenClicker(true)
end
concommand.Add("pikmin_menu", SpawnPikminMenu)

concommand.Add("pikmin_p3ospawnmenu", function(ply, cmd, args)
	SpawnPikminMenu(ply, cmd, {5, args[1], args[2], args[3], args[4]})
end)

local function PikminOnionMenu(ply,cmd,args)
	if not args[1] or not args[2] or not args[3] then return end
	--local tr = util.QuickTrace(ply:GetShootPos(), (ply:GetAimVector() * 200), ply)
	--if IsValid(tr.Entity) and tr.Entity:GetClass() == "pikmin_onion" then
	args[1] = tonumber(args[1])
	args[2] = tonumber(args[2])
	args[3] = tonumber(args[3])
	local onionColors = {
		[0] = Color(0, 0, 150, 250),    -- Legacy Blue
		[1] = Color(150, 150, 0, 250),  -- Legacy Yellow
		[2] = Color(150, 0, 0, 250),    -- Legacy Red
		[3] = Color(150, 0, 0, 250),    -- P3 Red
		[4] = Color(0, 0, 150, 250),    -- P3 Blue
		[5] = Color(150, 150, 0, 250),  -- P3 Yellow
		[6] = Color(255, 100, 150, 250),-- P3 Winged
		[7] = Color(80, 80, 80, 250),   -- P3 Rock
		[8] = Color(150, 150, 150, 250),-- Master Onion (Fallback)
	}
	local frameColor = onionColors[args[1]] or Color(100, 100, 100, 250)
	
	local w, h = surface.ScreenWidth(), surface.ScreenHeight()
	local frame = vgui.Create("DFrame")
	frame:SetSize((w * .3), (h * .5))
	
	local W = frame:GetWide()
	local H = frame:GetTall()
	frame.Paint = function()
		draw.RoundedBox(8,0,0,frame:GetWide(),frame:GetTall(),frameColor)
	end
	
	frame:SetPos(((w * .5) - (W * .5)), (h * .5) - (H * .5))
	frame:SetVisible(true)
	frame:MakePopup()
	frame:SetTitle("#pikionionmenu")
	
	local label = vgui.Create("DLabel",frame)
	label:SetPos(0,H*0.1)
	label:SetSize(W,H*0.1)
	label:SetText(args[2]..language.GetPhrase("pikmin_count"))
	label:SetFont("DermaLarge")
	label:SetTextColor(Color(255,255,255,255))
	label:SetContentAlignment(5)
	
	local call_slider = nil
	local send_slider = nil
	local act_button = nil
	
	if (args[2] ~= 0 and not args[4]) or args[3] ~= 0 then
		act_button = vgui.Create("DButton", frame)
		act_button:SetPos((W * .1), (H * .8))
		act_button:SetWide((W * .8))
		act_button:SetTall((H * .1))
		act_button:SetText("#pikicall")
		act_button.DoClick = function()
			if call_slider and send_slider then
				ply:ConCommand("pikmin_call "..math.floor(call_slider:GetValue()).." "..math.floor(send_slider:GetValue()))
			elseif call_slider then
				ply:ConCommand("pikmin_call "..math.floor(call_slider:GetValue()))
			elseif send_slider then
				ply:ConCommand("pikmin_call 0 "..math.floor(send_slider:GetValue()))
			end
			frame:Close()
		end
	end
	
	local CallTotal = math.min(100-#ents.FindByClass("pikmin")-#ents.FindByClass("pikmin_sprout"),args[2])
	
	if CallTotal ~= 0 then
		call_slider = vgui.Create("DNumSlider",frame)
		call_slider:SetMinMax(0,CallTotal)
		call_slider:SetPos(W*-0.18, H*0.6)
		call_slider:SetSize(W, H*0.1)
		call_slider:SetValue(0)
		call_slider:SetDecimals(0)
		function call_slider:OnValueChanged(val)
			if send_slider then
				label:SetText(args[2]-math.floor(val)+math.floor(send_slider:GetValue())..language.GetPhrase("pikmin_count"))
			else
				label:SetText(args[2]-math.floor(val)..""..language.GetPhrase("pikmin_count"))
			end
		end
	end
	
	if args[3] ~= 0 then
		act_button:SetText("#pikisend")
		send_slider = vgui.Create("DNumSlider",frame)
		send_slider:SetPos(W*-0.18, H*0.6)
		if call_slider then
			send_slider:SetPos(W*-0.18, H*0.4)
			act_button:SetText("#pikicallsend")
		end
		send_slider:SetMinMax(0,args[3])
		send_slider:SetSize(W, H*0.1)
		send_slider:SetValue(0)
		send_slider:SetDecimals(0)
		function send_slider:OnValueChanged(val)
			if call_slider then
				label:SetText(args[2]-math.floor(call_slider:GetValue())+math.floor(val)..language.GetPhrase("pikmin_count"))
			else
				label:SetText(args[2]+math.floor(val)..language.GetPhrase("pikmin_count"))
			end
		end
	end
	
	frame:SizeToContents()
	--end
end
concommand.Add("pikmin_omenu", PikminOnionMenu)

-- Onion menu with P2 / P1 switcher
local function PikminOnionMenuSplit(ply, cmd, args)
	local skin, stored2, stored1, field2, field1 = tonumber(args[1]), tonumber(args[2]), tonumber(args[3]), tonumber(args[4]), tonumber(args[5])
	if not (skin and stored2 and stored1 and field2 and field1) then return end
	local tooMany = args[6] ~= nil and args[6] ~= "0"
	local onionColors = {
		[0] = Color(0, 0, 150, 250), [1] = Color(150, 150, 0, 250), [2] = Color(150, 0, 0, 250),
		[3] = Color(150, 0, 0, 250), [4] = Color(0, 0, 150, 250), [5] = Color(150, 150, 0, 250),
		[6] = Color(255, 100, 150, 250), [7] = Color(80, 80, 80, 250), [8] = Color(150, 150, 150, 250),
	}
	local frameColor = onionColors[skin] or Color(100, 100, 100, 250)

	local w, h = surface.ScreenWidth(), surface.ScreenHeight()
	local frame = vgui.Create("DFrame")
	frame:SetSize(w * .3, h * .5)
	local W, H = frame:GetWide(), frame:GetTall()
	frame.Paint = function() draw.RoundedBox(8, 0, 0, frame:GetWide(), frame:GetTall(), frameColor) end
	frame:SetPos((w * .5) - (W * .5), (h * .5) - (H * .5))
	frame:SetVisible(true)
	frame:MakePopup()
	frame:SetTitle("#pikionionmenu")

	local label = vgui.Create("DLabel", frame)
	label:SetPos(0, H * 0.1)
	label:SetSize(W, H * 0.1)
	label:SetFont("DermaLarge")
	label:SetTextColor(color_white)
	label:SetContentAlignment(5)

	local combo = vgui.Create("DComboBox", frame)
	combo:SetPos(W * .1, H * .21)
	combo:SetSize(W * .8, H * .06)
	combo:AddChoice(language.GetPhrase("pikmin_variant_p2") .. " (" .. stored2 .. ")", false, true)
	combo:AddChoice(language.GetPhrase("pikmin_variant_p1") .. " (" .. stored1 .. ")", true)

	local kids = {}
	local function Populate(p1)
		for _, k in ipairs(kids) do if IsValid(k) then k:Remove() end end
		kids = {}
		local stored = p1 and stored1 or stored2
		local field = p1 and field1 or field2
		label:SetText(stored .. language.GetPhrase("pikmin_count"))

		local callMax = tooMany and 0 or math.min(100 - #ents.FindByClass("pikmin") - #ents.FindByClass("pikmin_sprout"), stored)
		local callSlider, sendSlider, button
		if callMax > 0 or field > 0 then
			button = vgui.Create("DButton", frame)
			button:SetPos(W * .1, H * .8)
			button:SetSize(W * .8, H * .1)
			button:SetText("#pikicall")
			kids[#kids + 1] = button
		end
		if callMax > 0 then
			callSlider = vgui.Create("DNumSlider", frame)
			callSlider:SetMinMax(0, callMax)
			callSlider:SetPos(W * -0.18, H * 0.6)
			callSlider:SetSize(W, H * 0.1)
			callSlider:SetDecimals(0)
			callSlider:SetValue(0)
			kids[#kids + 1] = callSlider
		end
		if field > 0 then
			button:SetText("#pikisend")
			sendSlider = vgui.Create("DNumSlider", frame)
			sendSlider:SetPos(W * -0.18, callSlider and H * 0.4 or H * 0.6)
			if callSlider then button:SetText("#pikicallsend") end
			sendSlider:SetMinMax(0, field)
			sendSlider:SetSize(W, H * 0.1)
			sendSlider:SetDecimals(0)
			sendSlider:SetValue(0)
			kids[#kids + 1] = sendSlider
		end
		local function Refresh()
			local c = callSlider and math.floor(callSlider:GetValue()) or 0
			local s = sendSlider and math.floor(sendSlider:GetValue()) or 0
			label:SetText((stored - c + s) .. language.GetPhrase("pikmin_count"))
		end
		if callSlider then callSlider.OnValueChanged = Refresh end
		if sendSlider then sendSlider.OnValueChanged = Refresh end
		if button then
			button.DoClick = function()
				local c = callSlider and math.floor(callSlider:GetValue()) or 0
				local s = sendSlider and math.floor(sendSlider:GetValue()) or 0
				ply:ConCommand("pikmin_call " .. c .. " " .. s .. " -1 " .. (p1 and "1" or "0"))
				frame:Close()
			end
		end
	end
	function combo:OnSelect(_, _, data) Populate(data and true or false) end
	-- default to whichever variant has pikmin
	local startP1 = (stored1 + field1 > 0) and (stored2 + field2 == 0)
	if startP1 then combo:ChooseOptionID(2) else Populate(false) end
end
concommand.Add("pikmin_omenu2", PikminOnionMenuSplit)

local function PikminMasterOnionMenu(onion, counts, oncounts, TooMany)
	local w, h = surface.ScreenWidth(), surface.ScreenHeight()
	local frame = vgui.Create("DFrame")
	frame:SetSize((w * .7), (h * .6))
	
	local W = frame:GetWide()
	local H = frame:GetTall()
	frame.Paint = function()
		draw.RoundedBox(8,0,0,W,H,Color(100,100,100,250))
	end
	
	frame:SetPos(((w * .5) - (W * .5)), (h * .5) - (H * .5))
	frame:SetVisible(true)
	frame:MakePopup()
	frame:SetTitle("Master Onion")
	
	local theme = CreateSound(LocalPlayer(), "pikmin/theme.wav")
	theme:Play()
	
	function frame:OnClose()
		theme:Stop()
	end
	
	local inc = 0
	local itemSpace = (W * 0.9) / #PikiOnionP3Colors
	local sliders = {}
	
	for k,c in ipairs(PikiOnionP3Colors) do
		local panel = vgui.Create("DPanel", frame)
		panel:SetPos((W * .05) + inc, H * 0.1)
		panel:SetSize(itemSpace * 0.95, H * 0.7)
		panel.Paint = function() end
		
		local label = vgui.Create("DLabel", panel)
		label:SetPos(0, 0)
		label:SetSize(panel:GetWide(), H * 0.05)
		label:SetText(oncounts[c] .. " / " .. counts[c])
		label:SetContentAlignment(5)
		
		local btn = vgui.Create("DModelPanel", panel)
		btn:SetPos(0, H * 0.05)
		btn:SetSize(panel:GetWide(), H * 0.35)
		btn:SetModel("models/pikmin/pikmin_" .. (c == 8 and "rock" or c == 7 and "pink" or c == 1 and "red" or c == 2 and "yellow" or c == 3 and "blue" or "red") .. "1.mdl")
		btn:SetLookAt(Vector(0, 0, 25))
		btn:SetFOV(56)
		btn:SetCamPos(Vector(60, 15, 40))
		btn:SetAnimated(true)
		local seq = (c == 7) and btn.Entity:LookupSequence("swimming") or btn.Entity:LookupSequence("idle")
		btn.Entity:ResetSequence(seq or 2)
		function btn:LayoutEntity(ent) self:RunAnimation() end
		
		local call_slider = vgui.Create("DNumSlider", panel)
		call_slider:SetPos(0, H * 0.45)
		call_slider:SetSize(panel:GetWide(), H * 0.05)
		call_slider:SetMinMax(0, oncounts[c])
		call_slider:SetDecimals(0)
		call_slider:SetText("Call")
		
		local send_slider = vgui.Create("DNumSlider", panel)
		send_slider:SetPos(0, H * 0.5)
		send_slider:SetSize(panel:GetWide(), H * 0.05)
		send_slider:SetMinMax(0, counts[c])
		send_slider:SetDecimals(0)
		send_slider:SetText("Send")
		
		sliders[c] = {call = call_slider, send = send_slider}
		
		inc = inc + itemSpace
	end
	
	local go_btn = vgui.Create("DButton", frame)
	go_btn:SetPos(W * .1, H * .85)
	go_btn:SetSize(W * .8, H * .1)
	go_btn:SetText("Go!")
	go_btn:SetFont("DermaLarge")
	go_btn.DoClick = function()
		local activeTransfers = {}
		for _,c in ipairs(PikiOnionP3Colors) do
			local slidersForColor = sliders[c]
			local callVal = math.floor(slidersForColor.call:GetValue())
			local sendVal = math.floor(slidersForColor.send:GetValue())
			if callVal > 0 or sendVal > 0 then
				table.insert(activeTransfers, {color = c, call = callVal, send = sendVal})
			end
		end
		
		if #activeTransfers > 0 then
			net.Start("PikiMasterOnionGo")
			net.WriteEntity(onion)
			net.WriteInt(#activeTransfers, 8)
			for _, t in ipairs(activeTransfers) do
				net.WriteInt(t.color, 8)
				net.WriteInt(t.call, 32)
				net.WriteInt(t.send, 32)
			end
			net.SendToServer()
		end
		frame:Close()
	end
end

net.Receive("PikiMasterOnionMenu", function()
	local onion = net.ReadEntity()
	local counts = {}
	local oncounts = {}
	for _,c in ipairs(PikiOnionP3Colors) do
		counts[c] = net.ReadInt(32)
		oncounts[c] = net.ReadInt(32)
	end
	local TooMany = net.ReadString()
	PikminMasterOnionMenu(onion, counts, oncounts, TooMany)
end)


-- temp fix until next gmod update to display olimar gun info properly (https://github.com/Facepunch/garrysmod-issues/issues/5186)
language.Add("olimar_gun",language.GetPhrase("olimar_gun"))
language.Add("olimar_gun.purpose",language.GetPhrase("olimar_gun.purpose"))
language.Add("olimar_gun.info1",language.GetPhrase("olimar_gun.info1"))
language.Add("olimar_gun.info2",language.GetPhrase("olimar_gun.info2"))
language.Add("olimar_gun.info3",language.GetPhrase("olimar_gun.info3"))
language.Add("olimar_gun.info4",language.GetPhrase("olimar_gun.info4"))
language.Add("olimar_gun.info5",language.GetPhrase("olimar_gun.info5"))

-- gamemode-specific features
hook.Add("PreGamemodeLoaded","PikiGMPreLoad",function()
	if GAMEMODE.FolderName == "sandbox" then include("pikmin_sandbox_cl.lua") end
end)

-- hooks
local function GetPlayerColor(ply)
	if not IsValid(ply) then return end
	if ply:IsBot() then return Color(0,0,0,30) end
	local val = Vector(ply:GetInfo("cl_playercolor")):ToColor()
	local r,g,b,a = val:Unpack()
	val:SetUnpacked(r,g,b,30)
	return val
end

hook.Add("PostPlayerDraw", "PikiGlow", function(ply)
	local idx = table.KeyFromValue(OrimaModel,ply:GetModel())
	if not idx then return end
	if ply:GetBodygroup(1) ~= 0 then return end
	local bone = ply:LookupBone("ValveBiped.Bip01_Head1")
	if not bone then return end
	local pos,ang = ply:GetBonePosition(bone)
	pos = pos + ang:Forward()*OrimaLightMultX[idx] - ang:Right()*21
	local color = ply.PikiColor
	if not color then color = GetPlayerColor(ply) ply.PikiColor = color end
	render.SetMaterial(GlowLight)
	render.DrawSprite(pos, 18, 18, color)
	local EyeNormal = (EyePos() - pos):GetNormal()
	EyeNormal.z = 0
	render.SetMaterial(RayLight)
	local rad = 22 + math.sin(CurTime()*2.5)
	render.DrawQuadEasy(pos, EyeNormal, rad, rad, color_white, CurTime() * 22)
	local dlight = DynamicLight(ply:EntIndex())
	if not dlight then return end
	dlight.pos = pos
	dlight.r,dlight.g,dlight.b = color.r,color.g,color.b
	dlight.brightness = 1
	dlight.Decay = 1000
	dlight.Size = 100
	dlight.DieTime = CurTime() + 0.1
end)

hook.Add("ShouldCollide","PikiCollide",function(ent1,ent2)
	-- runs on every collision pair, so check the datatable accessor instead of GetClass
	if not ent1.GetOlimar then return end
	if ent2.GetOlimar then return false end
	if ent2:IsPlayer() and ent1:GetOlimar() == ent2 then local wep = ent2:GetActiveWeapon() if not IsValid(wep) or wep:GetClass() == "olimar_gun" then return false end end
end)

gameevent.Listen("player_spawn")
hook.Add("player_spawn","PikiGlowPre",function(data)
	local ply = Player(data.userid)
	ply.PikiColor = GetPlayerColor(ply)
end)

-- pikmin camera
CreateConVar("pikmin_camera", "0", {FCVAR_ARCHIVE, FCVAR_USERINFO}, "Enable third-person Pikmin camera")
CreateConVar("pikmin_camera_zoom", "2", {FCVAR_ARCHIVE, FCVAR_USERINFO}, "Pikmin camera zoom level (1=closest, 2=closer, 3=furthest)")
CreateConVar("pikmin_camera_birds", "1", {FCVAR_ARCHIVE, FCVAR_USERINFO}, "Pikmin camera angle (1=behind, 2=overhead, 3=legacy top-down)")

-- play sound on convar changes
local function PlayCameraAdjustSound()
	surface.PlaySound("pikmin/camera.wav") -- ugh it's peak
end
cvars.AddChangeCallback("pikmin_camera", PlayCameraAdjustSound, "PikCamToggleSound")
cvars.AddChangeCallback("pikmin_camera_zoom", PlayCameraAdjustSound, "PikCamZoomSound")
cvars.AddChangeCallback("pikmin_camera_birds", PlayCameraAdjustSound, "PikCamBirdsSound")

-- cycle commands
concommand.Add("pikmin_camera_toggle", function()
	local cv = GetConVar("pikmin_camera")
	local nextVal = cv:GetBool() and "0" or "1"
	cv:SetString(nextVal)
end)

concommand.Add("pikmin_camera_zoom_cycle", function()
	local cv = GetConVar("pikmin_camera_zoom")
	local curVal = cv:GetInt()
	local nextVal = curVal >= 3 and 1 or (curVal + 1)
	cv:SetInt(nextVal)
end)

concommand.Add("pikmin_camera_birds_cycle", function()
	local cv = GetConVar("pikmin_camera_birds")
	local curVal = cv:GetInt()
	local nextVal = curVal == 1 and 2 or 1
	cv:SetInt(nextVal)
end)

hook.Add("InitPostEntity", "PikminCameraWelcome", function()
	timer.Simple(5, function()
		if IsValid(LocalPlayer()) then
			LocalPlayer():ChatPrint("[Pikmin Camera] Binds available: bind KEY pikmin_camera_toggle, +pikmin_camera_zoom, pikmin_camera_birds_cycle, +pikmin_camera_center")
		end
	end)
end)

include("pikmin_camera.lua")

hook.Add("UpdateAnimation", "PikminAlwaysLookStraight", function(ply, velocity, maxseqgroundspeed)
	if not IsValid(ply) or ply:GetNWBool("ispikmin") then return end
	
	local wep = ply:GetActiveWeapon()
	if IsValid(wep) and wep:GetClass() == "olimar_gun" and GetConVar("pikmin_camera"):GetBool() then
		ply:SetPoseParameter("aim_pitch", 0)
		ply:SetPoseParameter("head_pitch", 0)
	end
end)

-- always render carry amount
if CLIENT then
	surface.CreateFont("PIKICARRYBIG",
	{
		font = "Roboto",
		size = 52,
		weight = 500,
		antialias = true,
		blursize = 0,
		scanlines = 0,
		outline = false,
	})
	surface.CreateFont("PIKICARRY",
	{
		font = "Roboto",
		size = 32,
		weight = 500,
		antialias = true,
		blursize = 0,
		scanlines = 0,
		outline = false,
	})
end

local color_white = Color(255, 255, 255, 255)
local function DrawCarryOverlay(ent)
	cam.IgnoreZ(true)
	local pos = ent:WorldSpaceCenter()
	local _, max = ent:WorldSpaceAABB()
	
	local ply = LocalPlayer()
	-- Billboard against the rendered view, even while aiming off-axis.
	local view=EyeAngles()
	local ang=Angle(0,view.y-90,90-view.p)
	local scale=math.Clamp(pos:Distance(EyePos())/256,0.25,0.7)
	pos = Vector(pos.x, pos.y, max.z + 60 * scale)
	
	cam.Start3D2D(pos, ang, scale)
	surface.SetTextColor(color_white)
	surface.SetDrawColor(color_white)
	
	local req = ent:GetNWInt("pikiweight", 1)
	local cur = ent:GetNWInt("weight", 0)
	
	surface.SetFont("PIKICARRYBIG")
	local w1, h1 = surface.GetTextSize(req)
	surface.SetTextPos(-w1 / 2, -h1 / 2)
	surface.DrawText(req)
	
	surface.SetFont("PIKICARRY")
	local w2, h2 = surface.GetTextSize(cur)
	surface.DrawRect(-w1 / 2 - 4, h1 / 2 - 4, w1 + 8, 2)
	surface.SetTextPos(-w2 / 2, h1 / 2 - 2)
	surface.DrawText(cur)
	
	cam.End3D2D()
	cam.IgnoreZ(false)
end

-- cache carryable props and refresh periodically instead of scanning every frame
local cv_showcarry = GetConVar("pik_always_show_carry")
local carryProps, carryPropCount, nextCarryScan = {}, 0, 0

local function RefreshCarryProps()
	local n = 0
	local props=ents.FindByClass("prop_physics")
	table.Add(props,ents.FindByClass("prop_ragdoll"))
	for _, ent in ipairs(props) do
		if IsValid(ent) and (ent:GetNWBool("iscarry") or (PikiCarryDict and PikiCarryDict[ent:GetModel()])) then
			n = n + 1
			carryProps[n] = ent
		end
	end
	for i = n + 1, carryPropCount do carryProps[i] = nil end
	carryPropCount = n
end

hook.Add("PreDrawEffects", "PikminAlwaysShowCarry", function()
	if not cv_showcarry:GetBool() then return end
	
	local localPly = LocalPlayer()
	if not IsValid(localPly) then return end
	
	local now = CurTime()
	if now >= nextCarryScan then
		nextCarryScan = now + 0.5
		RefreshCarryProps()
	end
	
	local maxDrawDist = 800 * 800
	local plyPos = localPly:GetPos()
	local activeToolEnt = EntityDraw
	
	for i = 1, carryPropCount do
		local ent = carryProps[i]
		if IsValid(ent) and ent ~= activeToolEnt and ent:GetPos():DistToSqr(plyPos) <= maxDrawDist then
			DrawCarryOverlay(ent)
		end
	end
end)

local cv_bossmusic = CreateClientConVar("pik_bossmusic", "1", true, false, "Play the Pikmin 2 boss theme near Pikmin bosses.")
local cv_bossmusic_volume = CreateClientConVar("pik_bossmusic_volume", "0.6", true, false, "Volume of the Pikmin 2 boss theme.", 0, 1)
local cv_bossmusic_debug = CreateClientConVar("pik_bossmusic_debug", "0", false, false, "Print boss theme section changes to the console.")

-- Pikmin 2 boss theme: section switches wait for the next beat, and "pre" parts
-- chain straight into their loop when they finish.
local BOSS_MUSIC_DIR = "sound/pikmin/music/"
local BOSS_BEAT = 60 / 156
local TITAN = "pikmin_titan_dweevil"
local TITAN_BEAT = 60 / 163
-- parts with a "boss" field belong to that boss's own theme and are only used for it
local BOSS_PARTS = {
	intro       = { file = "boss_intro",       len = 8.47,     layers = true, next = "main_loop" },
	main_pre    = { file = "boss_main_pre",    len = 1.93,     layers = true, next = "main_loop" },
	main_loop   = { file = "boss_main_loop",   len = 46.15249, layers = true, loop = true },
	prep_pre    = { file = "boss_prep_pre",    len = 5.00748,  layers = true, next = "prep_loop" },
	prep_loop   = { file = "boss_prep_loop",   len = 3.84501,  layers = true, loop = true },
	attack_pre  = { file = "boss_attack_pre",  len = 7.7,      next = "attack_loop" },
	attack_loop = { file = "boss_attack_loop", len = 7.69249,  loop = true },
	-- one-bar stings that jump into the second half of the main loop
	hit_attack  = { file = "boss_hit_attack",  len = 3.85249,  layers = true, next = "main_loop", nextOffset = 46.15249 * 9600 / 14400 },
	hit_attack2 = { file = "boss_hit_attack2", len = 3.85249,  layers = true, next = "main_loop", nextOffset = 46.15249 * 9600 / 14400 },
	hit_attack3 = { file = "boss_hit_attack3", len = 3.85249,  layers = true, next = "main_loop", nextOffset = 46.15249 * 9600 / 14400 },
	hit_attack4 = { file = "boss_hit_attack4", len = 3.85249,  layers = true, next = "main_loop", nextOffset = 46.15249 * 9600 / 14400 },
	hit_flick   = { file = "boss_hit_flick",   len = 3.85249,  layers = true, next = "main_loop", nextOffset = 46.15249 * 9600 / 14400 },
	ww_pre      = { file = "boss_ww_pre",     len = 5.00748,  layers = true, next = "ww_loop", boss = "pikmin_waterwraith" },
	ww_loop     = { file = "boss_ww_loop",    len = 30.77,    layers = true, loop = true, boss = "pikmin_waterwraith" },
	ww_flick    = { file = "boss_ww_flick",   len = 3.85249,  layers = true, next = "ww_loop", boss = "pikmin_waterwraith" },
	-- Titan Dweevil theme (163 BPM): one section per weapon count, attack prep,
	-- one per attack, the no-weapons flick sting (runs into the no-weapons loop), and the defeat jingle
	ti_w4_pre     = { file = "boss_ti_w4_pre",        len = 5.89748,  next = "ti_w4_loop", nextOffset = 5.89, boss = TITAN, beat = TITAN_BEAT },
	ti_w4_loop    = { file = "boss_ti_w4_loop",       len = 49.32499, loop = true, boss = TITAN, beat = TITAN_BEAT },
	ti_w3_pre     = { file = "boss_ti_w3_pre",        len = 7.37,     next = "ti_w3_loop", nextOffset = 7.36249, boss = TITAN, beat = TITAN_BEAT },
	ti_w3_loop    = { file = "boss_ti_w3_loop",       len = 49.32499, loop = true, boss = TITAN, beat = TITAN_BEAT },
	ti_w2_pre     = { file = "boss_ti_w2_pre",        len = 7.37,     next = "ti_w2_loop", nextOffset = 7.36249, boss = TITAN, beat = TITAN_BEAT },
	ti_w2_loop    = { file = "boss_ti_w2_loop",       len = 49.32499, loop = true, boss = TITAN, beat = TITAN_BEAT },
	ti_w1_pre     = { file = "boss_ti_w1_pre",        len = 4.42499,  next = "ti_w1_loop", nextOffset = 4.41751, boss = TITAN, beat = TITAN_BEAT },
	ti_w1_loop    = { file = "boss_ti_w1_loop",       len = 49.32499, loop = true, boss = TITAN, beat = TITAN_BEAT },
	ti_w0_pre     = { file = "boss_ti_w0_pre",        len = 4.79249,  layers = true, next = "ti_w0_loop", nextOffset = 4.41751, boss = TITAN, beat = TITAN_BEAT },
	ti_w0_loop    = { file = "boss_ti_w0_loop",       len = 35.33751, layers = true, loop = true, boss = TITAN, beat = TITAN_BEAT },
	ti_prep_pre   = { file = "boss_ti_prep_pre",      len = 3.32,     next = "ti_prep_loop", nextOffset = 0, boss = TITAN, beat = TITAN_BEAT },
	ti_prep_loop  = { file = "boss_ti_prep_loop",     len = 2.94499,  loop = true, boss = TITAN, beat = TITAN_BEAT },
	ti_fire_pre   = { file = "boss_ti_fire_pre",      len = 9.21,     next = "ti_fire_loop", nextOffset = 0, boss = TITAN, beat = TITAN_BEAT },
	ti_fire_loop  = { file = "boss_ti_fire_loop",     len = 8.83499,  loop = true, boss = TITAN, beat = TITAN_BEAT },
	ti_gas_pre    = { file = "boss_ti_gas_pre",       len = 5.89748,  next = "ti_gas_loop", nextOffset = 0, boss = TITAN, beat = TITAN_BEAT },
	ti_gas_loop   = { file = "boss_ti_gas_loop",      len = 5.52,     loop = true, boss = TITAN, beat = TITAN_BEAT },
	ti_water_pre  = { file = "boss_ti_water_pre",     len = 6.63249,  next = "ti_water_loop", nextOffset = 0, boss = TITAN, beat = TITAN_BEAT },
	ti_water_loop = { file = "boss_ti_water_loop",    len = 6.62751,  loop = true, boss = TITAN, beat = TITAN_BEAT },
	ti_elec_pre   = { file = "boss_ti_elec_pre",      len = 7.00249,  next = "ti_elec_loop", nextOffset = 0, boss = TITAN, beat = TITAN_BEAT },
	ti_elec_loop  = { file = "boss_ti_elec_loop",     len = 6.62499,  loop = true, boss = TITAN, beat = TITAN_BEAT },
	ti_flick      = { file = "boss_ti_flick",         len = 9.57748,  layers = true, next = "ti_w0_loop", nextOffset = 7.36249, boss = TITAN, beat = TITAN_BEAT },
	ti_defeated   = { file = "boss_ti_defeated",      len = 4.50381,  boss = TITAN, beat = TITAN_BEAT },
	defeated    = { file = "boss_defeated",    len = 6.85442 },
}
local BOSS_SECTION_OF = {
	ww_pre = "ww", ww_loop = "ww", ww_flick = "ww",
	ti_w4_pre = "ti_w4", ti_w4_loop = "ti_w4", ti_w3_pre = "ti_w3", ti_w3_loop = "ti_w3",
	ti_w2_pre = "ti_w2", ti_w2_loop = "ti_w2", ti_w1_pre = "ti_w1", ti_w1_loop = "ti_w1",
	ti_w0_pre = "ti_w0", ti_w0_loop = "ti_w0", ti_flick = "ti_w0",
	ti_prep_pre = "ti_prep", ti_prep_loop = "ti_prep",
	ti_fire_pre = "ti_fire", ti_fire_loop = "ti_fire", ti_gas_pre = "ti_gas", ti_gas_loop = "ti_gas",
	ti_water_pre = "ti_water", ti_water_loop = "ti_water", ti_elec_pre = "ti_elec", ti_elec_loop = "ti_elec",
	ti_defeated = "ti_defeated",
	intro = "main", main_pre = "main", main_loop = "main",
	prep_pre = "prep", prep_loop = "prep",
	attack_pre = "attack", attack_loop = "attack",
	hit_attack = "main", hit_attack2 = "main", hit_attack3 = "main", hit_attack4 = "main", hit_flick = "main",
	defeated = "defeated",
}
local BOSS_SECTION_START = { ww = "ww_pre", intro = "intro", main = "main_pre", prep = "prep_pre", attack = "attack_pre", defeated = "defeated" }
BOSS_SECTION_START.ti_w4, BOSS_SECTION_START.ti_w3 = "ti_w4_pre", "ti_w3_pre"
BOSS_SECTION_START.ti_w2, BOSS_SECTION_START.ti_w1, BOSS_SECTION_START.ti_w0 = "ti_w2_pre", "ti_w1_pre", "ti_w0_pre"
BOSS_SECTION_START.ti_prep, BOSS_SECTION_START.ti_fire, BOSS_SECTION_START.ti_gas = "ti_prep_pre", "ti_fire_pre", "ti_gas_pre"
BOSS_SECTION_START.ti_water, BOSS_SECTION_START.ti_elec = "ti_water_pre", "ti_elec_pre"
BOSS_SECTION_START.ti_defeated = "ti_defeated"

-- Titan Dweevil theme transitions: starts in the section matching how many
-- weapons are still attached, switches to prep/element sections on attack,
-- then returns to the current weapon count when the attack finishes
local TITAN_WEAPON_SECTIONS = { [0] = "ti_w0", "ti_w1", "ti_w2", "ti_w3", "ti_w4" }
local TITAN_ATTACK_SECTIONS = { "ti_elec", "ti_fire", "ti_gas", "ti_water" } -- AttackIndex ELEC/FIRE/GAS/WATER

local function TitanSection(ent, state)
	if state == "prep" then return "ti_prep" end
	if state == "attack" then
		return TITAN_ATTACK_SECTIONS[ent.GetAttackIndex and ent:GetAttackIndex() or 0] or "ti_fire"
	end
	local held = ent.GetHeld and ent:GetHeld() or 0
	local count = 0
	for k = 0, 3 do
		if bit.band(held, bit.lshift(1, k)) ~= 0 then count = count + 1 end
	end
	return TITAN_WEAPON_SECTIONS[count]
end

-- distance falloff and fade timings
local BOSS_MAX_DIST = 1700
local BOSS_FADE_DIST = 1020
local BOSS_DIRECT_DIST = 510
local BOSS_MASTER_FADE_TIME = 40 / 60
local BOSS_LAYER_FADE_TIME = 100 / 60 -- pikmin-attack and close-up layers
local BOSS_SWITCH_FADE_TIME = 0.25
local BOSS_STOP_FADE_TIME = 2.0

local BOSS_CACHE_DIR = "pikmin_music/"
local bossChannels = {}     -- file -> IGModAudioChannel
local bossChannelState = {} -- file -> "loading" | "ready" | "failed"
local bossCurrent = nil     -- playing part instance
local bossFading = {}       -- part instances fading out
local bossMaster = 0
local bossLayerPikmin = 0
local bossLayerExcite = 0
local bossTarget = { section = nil, master = 0, pikmin = 0, excite = 0 }
local bossPendingSection = nil
local bossPendingBeat = nil
local bossIntroUsed = {}    -- boss -> true once its intro has started (or been skipped)
local bossJumpSeen = {}     -- boss -> last PikminBossMusicJump id handled
local bossPendingJump = nil -- sting part waiting for the next beat
-- attack stings cycle through the 4 mixes; flick sting waits until after the intro and an attack mix
local BOSS_ATTACK_MIXES = { "hit_attack2", "hit_attack3", "hit_attack4", "hit_attack" }
local bossAttackMix = 0
local bossAppearTime = {}   -- boss -> RealTime its theme started
local bossHasReset = {}     -- boss -> true once an attack mix has played
local bossAvoidJumpUntil = 0
local bossDefeatHandled = {}
local bossDefeatUntil = 0
local nextBossScan = 0

local function BossEnsureCached(name)
	local gamePath = BOSS_MUSIC_DIR .. name .. ".ogg"
	if not file.Exists(gamePath, "GAME") then
		return nil, "missing from GAME"
	end

	local srcSize = file.Size(gamePath, "GAME")
	for _, ext in ipairs({ ".ogg", ".dat" }) do
		local rel = BOSS_CACHE_DIR .. name .. ext
		if srcSize > 0 and file.Exists(rel, "DATA") and file.Size(rel, "DATA") == srcSize then
			return "data/" .. rel
		end
	end

	local raw = file.Read(gamePath, "GAME")
	if not raw or #raw == 0 then
		return nil, "file.Read failed"
	end

	file.CreateDir("pikmin_music")
	for _, ext in ipairs({ ".ogg", ".dat" }) do
		local rel = BOSS_CACHE_DIR .. name .. ext
		file.Write(rel, raw)
		if file.Exists(rel, "DATA") and file.Size(rel, "DATA") == #raw then
			return "data/" .. rel
		end
	end
	return nil, "file.Write failed"
end

local function BossLoadChannel(name)
	local state = bossChannelState[name]
	if state == "ready" then
		local chan = bossChannels[name]
		if IsValid(chan) then return chan end
		bossChannelState[name] = nil
	elseif state then
		return nil
	end

	local function onReady(chan)
		chan:SetVolume(0)
		bossChannels[name] = chan
		bossChannelState[name] = "ready"
	end

	bossChannelState[name] = "loading"
	local gamePath = BOSS_MUSIC_DIR .. name .. ".ogg"
	sound.PlayFile(gamePath, "noplay", function(chan, errID, errName)
		if IsValid(chan) then
			onReady(chan)
			return
		end

		if cv_bossmusic_debug:GetBool() then
			print(string.format("[PikminBossMusic] direct load failed for %s (%s: %s), trying data cache",
				gamePath, tostring(errID), tostring(errName)))
		end

		-- BASS often fails to stream directly from mounted Workshop .gma files;
		-- cache a local copy under data/ once and stream from disk instead.
		local cachePath, cacheErr = BossEnsureCached(name)
		if not cachePath then
			bossChannelState[name] = "failed"
			print(string.format("[PikminBossMusic] failed to load %s (%s: %s; %s)",
				gamePath, tostring(errID), tostring(errName), tostring(cacheErr)))
			return
		end

		sound.PlayFile(cachePath, "noplay", function(cachedChan, err2, name2)
			if IsValid(cachedChan) then
				onReady(cachedChan)
			else
				bossChannelState[name] = "failed"
				print(string.format("[PikminBossMusic] cached load failed for %s (%s: %s)",
					cachePath, tostring(err2), tostring(name2)))
			end
		end)
	end)
	return nil
end

local function BossPreloadAll(class)
	for _, part in pairs(BOSS_PARTS) do
		if not part.boss or part.boss == class then
			BossLoadChannel(part.file)
			if part.layers then
				BossLoadChannel(part.file .. "_pikmin")
				BossLoadChannel(part.file .. "_excite")
			end
		end
	end
end

local function BossInstanceChannels(inst)
	return inst.base, inst.pikmin, inst.excite
end

local function BossPauseInstance(inst)
	for _, chan in ipairs({ inst.base, inst.pikmin, inst.excite }) do
		if IsValid(chan) then
			chan:SetVolume(0)
			chan:Pause()
		end
	end
	inst.dead = true
end

local function BossReleaseConflicts(file)
	if bossCurrent and bossCurrent.part.file == file then
		BossPauseInstance(bossCurrent)
		bossCurrent = nil
	end
	for i = #bossFading, 1, -1 do
		local inst = bossFading[i]
		if inst.part.file == file then
			BossPauseInstance(inst)
			table.remove(bossFading, i)
		end
	end
end

local function BossPartReady(name)
	local part = BOSS_PARTS[name]
	if not BossLoadChannel(part.file) then return false end
	if part.layers then
		if not BossLoadChannel(part.file .. "_pikmin") then return false end
		if not BossLoadChannel(part.file .. "_excite") then return false end
	end
	return true
end

local function BossStartPart(name, offset)
	local part = BOSS_PARTS[name]
	if not BossPartReady(name) then return nil end
	BossReleaseConflicts(part.file)

	local inst = { name = name, part = part, fade = 1, fadeSpeed = 0 }
	inst.base = bossChannels[part.file]
	if part.layers then
		inst.pikmin = bossChannels[part.file .. "_pikmin"]
		inst.excite = bossChannels[part.file .. "_excite"]
	end
	for _, chan in ipairs({ inst.base, inst.pikmin, inst.excite }) do
		chan:EnableLooping(part.loop == true)
		chan:SetVolume(0)
		chan:SetTime(offset or 0)
		chan:Play()
	end
	if cv_bossmusic_debug:GetBool() then
		print(string.format("[PikminBossMusic] %.2f start %s at %.3f", CurTime(), name, offset or 0))
	end
	return inst
end

local function BossFadeOut(inst, seconds)
	if not inst or inst.dead then return end
	inst.fadeSpeed = -1 / math.max(seconds, 0.01)
	bossFading[#bossFading + 1] = inst
end

local function BossStopAll()
	if cv_bossmusic_debug:GetBool() and bossCurrent then
		print(string.format("[PikminBossMusic] %.2f stop", CurTime()))
	end
	if bossCurrent then BossPauseInstance(bossCurrent) end
	for _, inst in ipairs(bossFading) do BossPauseInstance(inst) end
	bossCurrent = nil
	bossFading = {}
	bossPendingSection = nil
	bossPendingBeat = nil
	bossPendingJump = nil
	bossMaster = 0
end

local function BossApplyVolume(inst)
	local vol = bossMaster * inst.fade
	if IsValid(inst.base) then inst.base:SetVolume(vol) end
	if IsValid(inst.pikmin) then inst.pikmin:SetVolume(vol * bossLayerPikmin) end
	if IsValid(inst.excite) then inst.excite:SetVolume(vol * bossLayerExcite) end
end

local function BossBeatIndex(inst)
	if not inst or not IsValid(inst.base) then return 0 end
	return math.floor(inst.base:GetTime() / (inst.part.beat or BOSS_BEAT))
end

-- follow the nearest active (or just defeated) boss
local function BossScan()
	local ply = LocalPlayer()
	if not IsValid(ply) then return end
	local eye = ply:EyePos()

	local best, bestDist, bestState = nil, math.huge, nil
	local defeated = nil
	for _, ent in ents.Iterator() do
		if ent.PikminBoss and IsValid(ent) then
			BossPreloadAll(ent:GetClass())
			local dist = eye:Distance(ent:GetPos())
			if ent:GetNWBool("PikminBossActive", false) then
				local state = ent:GetNWString("PikminBossMusicState", "")
				if state == "" then
					bossIntroUsed[ent] = nil
				elseif dist < bestDist then
					best, bestDist, bestState = ent, dist, state
				end
			elseif ent:GetNWBool("PikminBossDefeated", false) and not bossDefeatHandled[ent] then
				bossDefeatHandled[ent] = true
				if dist < BOSS_MAX_DIST then
					defeated = ent
				end
			end
		end
	end

	if defeated and (bossCurrent or best) then
		local defeatPart = defeated:GetClass() == TITAN and "ti_defeated" or "defeated"
		bossDefeatUntil = CurTime() + BOSS_PARTS[defeatPart].len + 0.5
		bossTarget.section = BOSS_SECTION_OF[defeatPart]
		bossTarget.master = 1
		bossTarget.pikmin = 0
		bossTarget.excite = 0
		return
	end
	if CurTime() < bossDefeatUntil then return end

	if not best then
		bossTarget.section = nil
		bossTarget.master = 0
		return
	end

	local master
	if bestDist < BOSS_FADE_DIST then
		master = 1
	elseif bestDist < BOSS_MAX_DIST then
		master = 1 - (bestDist - BOSS_FADE_DIST) / (BOSS_MAX_DIST - BOSS_FADE_DIST)
	else
		master = 0
	end

	local titan = best:GetClass() == TITAN
	local section = bestState
	if titan then
		-- the Titan has no intro: its theme starts in the weapon-count section
		section = TitanSection(best, bestState)
		bossIntroUsed[best] = true
		-- attack sections arm the shake-off sting
		if bestState == "attack" then bossHasReset[best] = true end
	elseif section == "intro" then
		-- only play the intro when the boss first wakes up in range
		if bossIntroUsed[best] or master <= 0 then
			bossIntroUsed[best] = true
			section = "main"
		end
	end

	bossTarget.section = section
	bossTarget.master = master
	bossTarget.boss = best
	-- one-shot stings triggered when the boss bumps PikminBossMusicJump
	local jumpId = best:GetNWInt("PikminBossMusicJump", 0)
	if bossJumpSeen[best] == nil then
		bossJumpSeen[best] = jumpId
		bossAppearTime[best] = RealTime()
	elseif bossJumpSeen[best] ~= jumpId then
		bossJumpSeen[best] = jumpId
		local to = best:GetNWString("PikminBossMusicJumpTo", "attack")
		local part, avoid
		if titan then
			-- only play the flick sting if an attack section ran first; treasure drops
			-- just update the weapon count section
			if to == "flick" and bossHasReset[best] then
				part, avoid = "ti_flick", 90 / 60
			end
		elseif to == "ww_flick" then
			part, avoid = "ww_flick", 90 / 60
		elseif to == "attack" then
			bossAttackMix = bossAttackMix % #BOSS_ATTACK_MIXES + 1
			part, avoid = BOSS_ATTACK_MIXES[bossAttackMix], 50 / 60
			bossHasReset[best] = true
		elseif to == "flick" and bossHasReset[best] and RealTime() - (bossAppearTime[best] or 0) >= 400 / 60 then
			part, avoid = "hit_flick", 90 / 60
		end
		if part and RealTime() >= bossAvoidJumpUntil and bossCurrent
			and BOSS_SECTION_OF[bossCurrent.name] == BOSS_SECTION_OF[part] and master > 0 then
			bossPendingJump = part
			bossPendingBeat = BossBeatIndex(bossCurrent)
			bossAvoidJumpUntil = RealTime() + avoid
		end
	end
	bossTarget.pikmin = best:GetNWInt("PikminBossStuck", 0) > 0 and 1 or 0
	bossTarget.excite = bestDist < BOSS_DIRECT_DIST and 1 or 0
end

local function Approach(cur, target, speed, dt)
	if cur < target then return math.min(target, cur + speed * dt) end
	return math.max(target, cur - speed * dt)
end

hook.Add("Think", "PikminBossMusicThink", function()
	if not cv_bossmusic:GetBool() then
		if bossCurrent or #bossFading > 0 then BossStopAll() end
		return
	end

	local now = CurTime()
	if now >= nextBossScan then
		nextBossScan = now + 0.2
		BossScan()
	end

	local dt = RealFrameTime()
	local wantSection = bossTarget.section
	local volume = cv_bossmusic_volume:GetFloat()

	-- fade out when nothing is playing or the boss is out of range
	local masterTarget = wantSection and bossTarget.master * volume or 0
	local masterFade = wantSection and BOSS_MASTER_FADE_TIME or BOSS_STOP_FADE_TIME
	bossMaster = Approach(bossMaster, masterTarget, math.max(volume, 0.01) / masterFade, dt)
	bossLayerPikmin = Approach(bossLayerPikmin, bossTarget.pikmin or 0, 1 / BOSS_LAYER_FADE_TIME, dt)
	bossLayerExcite = Approach(bossLayerExcite, bossTarget.excite or 0, 1 / BOSS_LAYER_FADE_TIME, dt)

	if bossCurrent and masterTarget <= 0 and bossMaster <= 0 then
		BossStopAll()
		if bossTarget.boss then bossIntroUsed[bossTarget.boss] = true end
	end

	-- chain "pre" parts into their loops and finish one-shot tracks
	if bossCurrent and IsValid(bossCurrent.base) then
		local part = bossCurrent.part
		local t = bossCurrent.base:GetTime()
		if part.next and t >= part.len then
			local nextInst = BossStartPart(part.next, (part.nextOffset or 0) + t - part.len)
			if nextInst then
				BossFadeOut(bossCurrent, 0.08)
				bossCurrent = nextInst
				if bossPendingSection then bossPendingBeat = -1 end
			end
		elseif not part.next and not part.loop and (t >= part.len or bossCurrent.base:GetState() == GMOD_CHANNEL_STOPPED) then
			-- clear the request after a one-shot finishes so it doesn't replay
			if bossTarget.section == BOSS_SECTION_OF[bossCurrent.name] then
				bossTarget.section = nil
				bossTarget.master = 0
				wantSection = nil
			end
			BossPauseInstance(bossCurrent)
			bossCurrent = nil
		end
	end

	-- play pending sting on the next beat
	if bossPendingJump then
		if not bossCurrent or BOSS_SECTION_OF[bossCurrent.name] ~= BOSS_SECTION_OF[bossPendingJump] or not wantSection then
			bossPendingJump = nil
		elseif BossBeatIndex(bossCurrent) > (bossPendingBeat or -1) then
			local inst = BossStartPart(bossPendingJump, 0)
			if inst then
				BossFadeOut(bossCurrent, 0.08)
				bossCurrent = inst
				bossPendingJump = nil
				bossPendingBeat = nil
			end
		end
	end

	-- start or switch sections on the next beat
	if wantSection and masterTarget > 0 then
		local curSection = bossCurrent and BOSS_SECTION_OF[bossCurrent.name]
		local wanted = wantSection == "intro" and "main" or wantSection
		if not bossCurrent then
			local inst = BossStartPart(BOSS_SECTION_START[wantSection], 0)
			if inst then
				bossCurrent = inst
				bossPendingSection = nil
				if wantSection == "intro" and bossTarget.boss then bossIntroUsed[bossTarget.boss] = true end
			end
		elseif curSection ~= wanted then
			if bossPendingSection ~= wanted then
				bossPendingSection = wanted
				bossPendingBeat = BossBeatIndex(bossCurrent)
			end
			if bossPendingBeat == -1 or BossBeatIndex(bossCurrent) > bossPendingBeat then
				local inst = BossStartPart(BOSS_SECTION_START[wanted], 0)
				if inst then
					BossFadeOut(bossCurrent, BOSS_SWITCH_FADE_TIME)
					bossCurrent = inst
					bossPendingSection = nil
				end
			end
		else
			bossPendingSection = nil
		end
	end

	if bossCurrent then BossApplyVolume(bossCurrent) end
	for i = #bossFading, 1, -1 do
		local inst = bossFading[i]
		inst.fade = inst.fade + inst.fadeSpeed * dt
		if inst.fade <= 0 or inst.dead then
			BossPauseInstance(inst)
			table.remove(bossFading, i)
		else
			BossApplyVolume(inst)
		end
	end
end)

hook.Add("ShutDown", "PikminBossMusicCleanup", BossStopAll)