-- PrivatePanel.lua - модуль Variable X (вкладка "Private Panel": Identity / Visuals / Camera & Utility + экран блокировки для Free)
-- Загружается из Core.lua: task.spawn(function() loadstring(game:HttpGet(".../PrivatePanel.lua"))() end)
-- Всё берёт из моста getgenv().VariableX, своих секретов и токенов не содержит.

local VX
do -- ждём, пока Core построит мост (HttpGet отвечает быстрее, чем Core успевает дойти до моста)
	local t0 = os.clock()
	repeat
		VX = getgenv().VariableX
		if VX and VX.Ready then
			break
		end
		task.wait(0.1)
	until os.clock() - t0 > 30
	if not (VX and VX.Ready) then
		return warn("[PrivatePanel] мост VariableX не найден: модуль не загружен")
	end
end
if VX.Modules.PrivatePanel then
	return -- защита от двойной загрузки
end
VX.Modules.PrivatePanel = true

-- ===== подключение моста =====
local Page = VX.Tabs.PrivatePanel -- { Name = "Private Panel", Left, Right, Cols }
local PAGE = Page.Name
local UI = VX.UI
local fx, cloud, lp, sfx = VX.fx, VX.cloud, VX.lp, VX.sfx
local connect, spawnT, later, connections, Notify = VX.connect, VX.spawnT, VX.later, VX.connections, VX.Notify
local new, corner, stroke, bind, tween, seq, nx = UI.new, UI.corner, UI.stroke, UI.bind, UI.tween, UI.seq, UI.nx
local divider, registerStroke, setCardStroke = UI.divider, UI.registerStroke, UI.setCardStroke
local makeButton, makeSwitch, notifyToggle, createCard = UI.makeButton, UI.makeSwitch, UI.notifyToggle, UI.createCard
local cols, colLeft, colRight = Page.Cols, Page.Left, Page.Right
local cards, cardRules, cardFx, C, live = UI.cards, UI.cardRules, UI.cardFx, UI.C, UI.live
local F_MED, F_SEMI, F_BOLD = UI.F.Med, UI.F.Semi, UI.F.Bold
local TELEGRAM_LINK, CurrentPlan = VX.TELEGRAM_LINK, VX.Plan
local updateCards = VX.UpdateCards
local function isUnloaded() return VX.State().unloaded end
local function curNav() return VX.State().nav end
local UIS, Players = game:GetService("UserInputService"), game:GetService("Players")
local RunService, TweenService = game:GetService("RunService"), game:GetService("TweenService")

if isUnloaded() then
	return
end

-- ======== PRIVATE LOUNGE (Private / Owner: контент, Free: экран блокировки) ========
-- VIP-страница ТОЛЬКО для плана Private. Здесь нет ни базы пользователей, ни обращений к GitHub, ни SetUserPlan:
-- Две подвкладки (Sub-tabs, Glass Pill):
--   Identity (по умолчанию): THANK YOU (слева), AVATAR MORPH + ANONYMOUS MODE (справа)
--   Visuals: GHOST (VISUAL) (слева), R15 ANIMATIONS (справа)
--   Camera & Utility: STRETCH & FOV (слева), CINEMATIC FREECAM (справа)
;(function()
	-- доступ определён по Gist ещё до построения UI; дальше его обновляет fx.setLoungeAccess
	fx.loungeAccess = (CurrentPlan == "Owner" or CurrentPlan == "Private")

	local GREEN = Color3.fromRGB(70, 215, 120)
	local BANNER_H, BANNER_GAP = 68, 16
	-- баннер виден на обеих подвкладках; карточки - каждая на своей (1 = Identity, 2 = Visuals, 3 = Camera & Utility)
	local function loungeAny(_, page)
		return (page == PAGE and fx.loungeAccess) and true or false
	end
	local function loungeIdentity(_, page, tabIndex)
		return (page == PAGE and tabIndex == 1 and fx.loungeAccess) and true or false
	end
	local function loungeVisuals(_, page, tabIndex)
		return (page == PAGE and tabIndex == 2 and fx.loungeAccess) and true or false
	end

	----------------------------------------------------------------
	-- Баннер: корона + заголовок слева, пульсирующий статус справа (всё в цвет Accent темы)
	----------------------------------------------------------------
	local banner = new("CanvasGroup", {
		Name = "PrivateBanner",
		Size = UDim2.new(1, 0, 0, BANNER_H),
		BackgroundColor3 = live.panel,
		BorderSizePixel = 0,
		Visible = false,
	}, cols)
	corner(banner, 10)
	bind(banner, "BackgroundColor3", "panel")
	local bannerStroke = new("UIStroke", {
		Color = live.accent,
		Thickness = 1.5,
		Transparency = 0.4,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	}, banner)
	bind(bannerStroke, "Color", "accent")
	registerStroke("window", bannerStroke, 0.4)

	local glow = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = live.accent,
		BorderSizePixel = 0,
	}, banner)
	bind(glow, "BackgroundColor3", "accent")
	new("UIGradient", { Transparency = seq({ 0, 0.78 }, { 0.6, 0.94 }, { 1, 0.85 }) }, glow)

	local crownBg = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.5, 0),
		Size = UDim2.fromOffset(40, 40),
		BackgroundColor3 = live.accent,
		BackgroundTransparency = 0.85,
		BorderSizePixel = 0,
	}, banner)
	corner(crownBg, 20)
	bind(crownBg, "BackgroundColor3", "accent")
	bind(stroke(crownBg, live.accent, 1, 0.5), "Color", "accent")
	local crownImg = new("ImageLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(22, 22),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScaleType = Enum.ScaleType.Fit,
		Image = "rbxassetid://10709818626",
		ImageColor3 = live.accent,
	}, crownBg)
	bind(crownImg, "ImageColor3", "accent")

	bind(new("TextLabel", {
		Position = UDim2.fromOffset(68, 14),
		Size = UDim2.new(1, -250, 0, 22),
		BackgroundTransparency = 1,
		Text = "Private Panel",
		FontFace = Font.fromEnum(Enum.Font.MontserratBlack),
		TextSize = 16,
		TextColor3 = live.activeText,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, banner), "TextColor3", "activeText")
	new("TextLabel", {
		Position = UDim2.fromOffset(68, 38),
		Size = UDim2.new(1, -250, 0, 16),
		BackgroundTransparency = 1,
		Text = "Exclusive area for Private members",
		FontFace = F_MED,
		TextSize = 12,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, banner)

	local pill = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -16, 0.5, 0),
		Size = UDim2.new(0, 0, 0, 26),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = live.accent,
		BackgroundTransparency = 0.86,
		BorderSizePixel = 0,
	}, banner)
	corner(pill, 13)
	bind(pill, "BackgroundColor3", "accent")
	bind(stroke(pill, live.accent, 1, 0.5), "Color", "accent")
	new("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, pill)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 7),
	}, pill)
	local pillDot = new("Frame", {
		Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = live.accent,
		BorderSizePixel = 0,
		LayoutOrder = 1,
	}, pill)
	corner(pillDot, 4)
	bind(pillDot, "BackgroundColor3", "accent")
	bind(new("TextLabel", {
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "PRIVATE ACTIVE",
		FontFace = F_BOLD,
		TextSize = 11,
		TextColor3 = live.accent,
		LayoutOrder = 2,
	}, pill), "TextColor3", "accent")
	spawnT(function()
		while not isUnloaded() and pillDot.Parent do
			local a = TweenService:Create(pillDot, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { BackgroundTransparency = 0.65 })
			a:Play()
			task.wait(0.9)
			local b = TweenService:Create(pillDot, TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { BackgroundTransparency = 0 })
			b:Play()
			task.wait(0.9)
		end
	end)

	-- регистрация в общей системе карточек: видимость, каскад появления, сдвиг колонок под баннер
	table.insert(cards, banner)
	cardFx.strokes[banner] = bannerStroke
	cardFx.visT[banner] = 0.4
	cardRules[banner] = function(_, page, tabIndex)
		local show = loungeAny(nil, page)
		if page ~= "Owner Panel" then -- на странице Owner Panel колонки ведёт баннер владельца
			local y = show and (BANNER_H + BANNER_GAP) or 0
			colLeft.Position = UDim2.new(0, 0, 0, y)
			colRight.Position = UDim2.new(0.5, 8, 0, y)
		end
		return show
	end

	----------------------------------------------------------------
	-- Карточка THANK YOU: благодарность, план и статус
	----------------------------------------------------------------
	local thanksClosed = false
	local bodyThanks, cardThanks = createCard(colLeft, "Thank You", {}, function(sec, page, tabIndex)
		return (not thanksClosed) and loungeIdentity(sec, page, tabIndex)
	end)

	-- кнопка закрытия (x, Lucide) в правом верхнем углу карточки
	do
		local closeBtn = new("TextButton", {
			Name = "CloseThanks",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -10, 0, 10),
			Size = UDim2.fromOffset(22, 22),
			BackgroundColor3 = live.accent,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			ZIndex = 10,
		}, cardThanks)
		corner(closeBtn, 6)
		local closeIcon = new("ImageLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(14, 14),
			BackgroundTransparency = 1,
			Image = "rbxassetid://10747384394",
			ImageColor3 = Color3.fromRGB(170, 175, 190),
			ZIndex = 11,
		}, closeBtn)
		connect(closeBtn.MouseEnter, function()
			closeBtn.BackgroundColor3 = live.accent
			tween(closeBtn, { BackgroundTransparency = 0.85 }, 0.15)
			tween(closeIcon, { ImageColor3 = live.accent }, 0.15)
		end)
		connect(closeBtn.MouseLeave, function()
			tween(closeBtn, { BackgroundTransparency = 1 }, 0.15)
			tween(closeIcon, { ImageColor3 = Color3.fromRGB(170, 175, 190) }, 0.15)
		end)
		local closing = false
		connect(closeBtn.MouseButton1Click, function()
			if closing then
				return
			end
			closing = true
			sfx.play("button")
			tween(cardThanks, { GroupTransparency = 1 }, 0.2) -- карточка плавно гаснет
			setCardStroke(cardThanks, 1, 0.2)
			later(0.2, function()
				thanksClosed = true
				updateCards() -- Visible = false: карточка скрыта, колонка Identity перестраивается через UIListLayout
			end)
		end)
	end

	local function paragraph(text, size, font, color, role)
		local l = new("TextLabel", {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Text = text,
			FontFace = font,
			TextSize = size,
			TextColor3 = color,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			LayoutOrder = nx(),
		}, bodyThanks)
		if role then
			bind(l, "TextColor3", role)
		end
		return l
	end
	paragraph("Thank you for supporting Variable X!", 16, F_BOLD, live.activeText, "activeText")
	paragraph("Your Private plan is active. Every Private-only feature in the menu is unlocked for you, and your support helps the project keep growing.", 12, F_MED, C.muted)
	divider(bodyThanks, { Size = UDim2.new(1, 0, 0, 1), LayoutOrder = nx() })

	local function infoRow(name)
		local row = new("Frame", { Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, LayoutOrder = nx() }, bodyThanks)
		new("TextLabel", {
			Size = UDim2.new(0.5, 0, 1, 0),
			BackgroundTransparency = 1,
			Text = name,
			FontFace = F_MED,
			TextSize = 13,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, row)
		return row
	end

	-- Plan: плашка PRIVATE (тот же стиль, что у бейджа плана в сайдбаре)
	do
		local row = infoRow("Plan")
		local badge = new("Frame", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, 0, 0.5, 0),
			Size = UDim2.new(0, 0, 0, 20),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = live.accent,
			BackgroundTransparency = 0.75,
			BorderSizePixel = 0,
		}, row)
		corner(badge, 5)
		bind(badge, "BackgroundColor3", "accent")
		bind(stroke(badge, live.accent, 1, 0.2), "Color", "accent")
		new("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }, badge)
		new("TextLabel", {
			Size = UDim2.new(0, 0, 1, 0),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			Text = "PRIVATE",
			FontFace = F_BOLD,
			TextSize = 11,
			TextColor3 = Color3.new(1, 1, 1),
		}, badge)
	end
	-- Status: зелёная точка и "Active"
	do
		local row = infoRow("Status")
		new("TextLabel", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, 0, 0, 0),
			Size = UDim2.new(0.5, 0, 1, 0),
			BackgroundTransparency = 1,
			Text = "\u{25CF} Active",
			FontFace = F_BOLD,
			TextSize = 13,
			TextColor3 = GREEN,
			TextXAlignment = Enum.TextXAlignment.Right,
		}, row)
	end
	-- Member: ник игрока
	do
		local row = infoRow("Member")
		local memberLbl = new("TextLabel", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, 0, 0, 0),
			Size = UDim2.new(0.5, 0, 1, 0),
			BackgroundTransparency = 1,
			Text = lp.DisplayName,
			FontFace = F_SEMI,
			TextSize = 13,
			TextColor3 = live.activeText,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, row)
		bind(memberLbl, "TextColor3", "activeText")
		fx.anonReg(memberLbl, function(on)
			return on and fx.anon.label or fx.anon.display
		end)
	end
	makeButton(bodyThanks, "Copy Telegram Link", nx(), UDim2.new(1, 0, 0, 32), function()
		if typeof(setclipboard) == "function" and pcall(setclipboard, TELEGRAM_LINK) then
			Notify("Telegram", "Invite link copied to clipboard!", 3)
		else
			Notify("Telegram", "Clipboard is not supported by this executor", 3.5)
		end
	end)

	----------------------------------------------------------------
	-- Карточка GHOST (VISUAL): переливающийся стеклянный скин (R6 и R15), только на клиенте
	----------------------------------------------------------------
	local ghost = { On = false, Shimmer = true, Transparency = 0.45 }
	-- gs хранит исходные значения для полного отката: parts / meshes (CharacterMesh) / hidden (одежда) / decals (лицо)
	local gs = { parts = {}, meshes = {}, hidden = {}, decals = {}, hb = nil, added = nil, acc = 0 }

	-- белый <-> Accent темы по синусоиде; при Chroma Mode live.accent сам идёт по радуге
	local function ghostColor()
		local t = ghost.Shimmer and (math.sin(tick() * 2.5) + 1) / 2 or 0.5
		return Color3.new(1, 1, 1):Lerp(live.accent, t)
	end

	local function ghostHandle(d)
		if d:IsA("BasePart") then -- Part (R6), MeshPart (R15), Accessory.Handle
			if d.Name == "HumanoidRootPart" or gs.parts[d] or d.Transparency >= 1 or d:GetAttribute("VXSkip") or d:GetAttribute("VXHidden") then -- скрытые / служебные детали не трогаем
				return
			end
			gs.parts[d] = { d.Material, d.Color, d.Transparency, d.Reflectance }
			d.Material = Enum.Material.ForceField
			d.Transparency = ghost.Transparency
			d.Reflectance = 0.2
			d.Color = ghostColor()
		elseif d:IsA("CharacterMesh") then -- R6: текстуры перекрыли бы ForceField
			if not gs.meshes[d] then
				gs.meshes[d] = { d.BaseTextureId, d.OverlayTextureId }
				d.BaseTextureId = 0
				d.OverlayTextureId = 0
			end
		elseif d:IsA("Shirt") or d:IsA("Pants") or d:IsA("ShirtGraphic") or d:IsA("SurfaceAppearance") then
			if not gs.hidden[d] and d.Parent then
				gs.hidden[d] = d.Parent -- запоминаем родителя и снимаем одежду
				d.Parent = nil
			end
		elseif d:IsA("Decal") then -- лицо
			if gs.decals[d] == nil then
				gs.decals[d] = d.Transparency
				d.Transparency = 1
			end
		end
	end

	local function ghostRestore()
		if gs.hb then
			gs.hb:Disconnect()
			gs.hb = nil
		end
		if gs.added then
			gs.added:Disconnect()
			gs.added = nil
		end
		for part, o in pairs(gs.parts) do
			if part.Parent then
				part.Material = o[1]
				part.Color = o[2]
				part.Transparency = o[3]
				part.Reflectance = o[4]
			end
		end
		for m, o in pairs(gs.meshes) do
			if m.Parent then
				m.BaseTextureId = o[1]
				m.OverlayTextureId = o[2]
			end
		end
		for inst, parent in pairs(gs.hidden) do
			-- вернуть одежду (если за время призрака на её место не надели новую)
			if parent.Parent and not parent:FindFirstChildOfClass(inst.ClassName) then
				inst.Parent = parent
			end
		end
		for d, t in pairs(gs.decals) do
			if d.Parent then
				d.Transparency = t
			end
		end
		table.clear(gs.parts)
		table.clear(gs.meshes)
		table.clear(gs.hidden)
		table.clear(gs.decals)
	end

	-- на персонаже: сразу всё существующее + всё, что игра / Avatar Morph добавит позже
	local function ghostEngage(char)
		if gs.added then
			gs.added:Disconnect()
		end
		for _, d in ipairs(char:GetDescendants()) do
			pcall(ghostHandle, d)
		end
		gs.added = char.DescendantAdded:Connect(function(d)
			if ghost.On then
				pcall(ghostHandle, d)
			end
		end)
	end

	-- живой перелив: Heartbeat работает, пока включён Enable Ghost
	local function ghostStartLoop()
		if gs.hb then
			return
		end
		gs.hb = RunService.Heartbeat:Connect(function(dt)
			if not ghost.On then
				return
			end
			if not ghost.Shimmer then
				gs.acc += dt -- без Shimmer цвет статичный (следует за темой), обновляем редко
				if gs.acc < 0.2 then
					return
				end
				gs.acc = 0
			end
			local col = ghostColor()
			for part in pairs(gs.parts) do
				if part.Parent then
					part.Color = col
				else
					gs.parts[part] = nil
				end
			end
		end)
		table.insert(connections, gs.hb)
	end

	local function ghostToggle()
		if ghost.On then
			if not fx.loungeAccess then
				ghost.On = false
				fx.gate(true)
				return
			end
			if lp.Character then
				ghostEngage(lp.Character)
			end
			ghostStartLoop()
		else
			ghostRestore()
		end
	end
	local function ghostRetint()
		if not ghost.On then
			return
		end
		for part in pairs(gs.parts) do
			if part.Parent and not part:GetAttribute("VXHidden") then -- скрытые детали остаются скрытыми
				part.Transparency = ghost.Transparency
			end
		end
	end

	-- авто-применение при респавне
	connect(lp.CharacterAdded, function(char)
		if not ghost.On then
			return
		end
		if gs.added then
			gs.added:Disconnect()
			gs.added = nil
		end
		table.clear(gs.parts) -- всё это принадлежало прежнему (уничтоженному) персонажу
		table.clear(gs.meshes)
		table.clear(gs.hidden)
		table.clear(gs.decals)
		ghostEngage(char)
	end)

	fx.ghostOff = function() -- вызывается из unload() (заодно сбрасывает R15 Animations)
		ghost.On = false
		ghostRestore()
		if fx.bodyOff then
			pcall(fx.bodyOff)
		end
	end

	local bodyGhost = createCard(colLeft, "Ghost (Visual)", {}, loungeVisuals)
	fx.toggle(bodyGhost, "Enable Ghost", ghost, "On", ghostToggle)
	fx.toggle(bodyGhost, "Iridescent Shimmer", ghost, "Shimmer", function()
		gs.acc = 1 -- сразу перекрасить
	end)
	fx.slider(bodyGhost, "Transparency", ghost, "Transparency", 0.1, 0.85, 0.01, ghostRetint)

	----------------------------------------------------------------
	-- Карточка AVATAR MORPH (VISUAL): клиентская смена внешности по нику / UserID
	----------------------------------------------------------------
	local morph = { orig = nil, desc = nil, busy = false, auto = true }

	-- исходный HumanoidDescription: снимается со своего персонажа (или с аккаунта) один раз и больше не перезаписывается
	local function captureOrig()
		if morph.orig then
			return morph.orig
		end
		local char = lp.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			local ok, d = pcall(hum.GetAppliedDescription, hum)
			if ok and d then
				morph.orig = d
				return d
			end
		end
		local ok, d = pcall(Players.GetHumanoidDescriptionFromUserId, Players, lp.UserId)
		if ok and d then
			morph.orig = d
		end
		return morph.orig
	end
	spawnT(function()
		if not lp.Character then
			lp.CharacterAdded:Wait()
		end
		task.wait(1.5)
		if not isUnloaded() then
			captureOrig()
		end
	end)

	local function fetchAsset(id)
		if not id or id == 0 then
			return nil
		end
		local ok, objs = pcall(game.GetObjects, game, "rbxassetid://" .. tostring(id))
		if ok and type(objs) == "table" then
			return objs[1]
		end
		return nil
	end

	-- 1) очистка: удалить все текущие аксессуары персонажа
	local function clearAccessories(char)
		for _, v in ipairs(char:GetChildren()) do
			if v:IsA("Accessory") then
				v:Destroy()
			end
		end
	end

	-- убрать все старые сварки Handle (в том числе от временной модели / автоприварки движка)
	local function clearHandleJoints(handle)
		for _, j in ipairs(handle:GetChildren()) do
			if j:IsA("JointInstance") or j:IsA("WeldConstraint") then
				j:Destroy()
			end
		end
	end

	-- ручное крепление на клиенте (AddAccessory здесь не работает): Handle -> Weld по Attachment персонажа
	local function attachAccessory(char, hum, acc)
		local handle = acc:FindFirstChild("Handle")
		if not (handle and handle:IsA("BasePart")) then
			acc:Destroy()
			return false
		end
		handle.CanCollide = false
		handle.Massless = true
		handle.Anchored = false
		clearHandleJoints(handle)

		local accAtt = handle:FindFirstChildOfClass("Attachment")
		local charAtt
		if accAtt then
			for _, v in ipairs(char:GetDescendants()) do
				if v:IsA("Attachment") and v.Name == accAtt.Name and not v:IsDescendantOf(acc) and v.Parent:IsA("BasePart") then
					charAtt = v
					break
				end
			end
		end

		acc.Parent = char
		clearHandleJoints(handle) -- если движок успел приварить сам, чистим перед своей сваркой

		local part0, c0, c1
		if charAtt then
			part0, c0, c1 = charAtt.Parent, charAtt.CFrame, accAtt.CFrame
			handle.CFrame = charAtt.WorldCFrame * accAtt.CFrame:Inverse() -- точное совпадение точек крепления
		else
			local head = char:FindFirstChild("Head")
			if not head then
				acc:Destroy()
				return false
			end
			-- запасной вариант: Head (шапка без подходящего Attachment - по макушке и AttachmentPoint)
			part0 = head
			c0 = CFrame.new(0, head.Size.Y / 2, 0)
			c1 = accAtt and accAtt.CFrame or acc.AttachmentPoint
			handle.CFrame = head.CFrame * c0 * c1:Inverse()
		end

		local weld = Instance.new("Weld")
		weld.Name = "AccessoryWeld"
		weld.Part0 = part0
		weld.Part1 = handle
		weld.C0 = c0
		weld.C1 = c1
		weld.Parent = handle

		for _, d in ipairs(acc:GetDescendants()) do
			if d:IsA("BasePart") then
				d.CanCollide = false
				d.Massless = true
			end
		end
		return true
	end

	-- 2-3) перенос аксессуаров, одежды, цветов тела и лица из эталонной модели на персонажа
	local function transferFromModel(char, hum, model)
		clearAccessories(char)
		for _, acc in ipairs(model:GetChildren()) do
			if acc:IsA("Accessory") then
				pcall(function()
					attachAccessory(char, hum, acc:Clone())
				end)
			end
		end
		for _, cls in ipairs({ "Shirt", "Pants", "ShirtGraphic", "BodyColors" }) do
			pcall(function()
				local src = model:FindFirstChildOfClass(cls)
				local cur = char:FindFirstChildOfClass(cls)
				if src then
					if cur then
						cur:Destroy()
					end
					src:Clone().Parent = char
				elseif cur and cls ~= "BodyColors" then
					cur:Destroy() -- у скина нет этой одежды
				end
			end)
		end
		pcall(function() -- лицо: Head.face.Texture
			local srcHead, dstHead = model:FindFirstChild("Head"), char:FindFirstChild("Head")
			local srcFace = srcHead and srcHead:FindFirstChildOfClass("Decal")
			if srcFace and dstHead then
				local dstFace = dstHead:FindFirstChildOfClass("Decal")
				if dstFace then
					dstFace.Texture = srcFace.Texture
				else
					srcFace:Clone().Parent = dstHead
				end
			end
		end)
	end

	-- эталонная модель встроенным API Roblox (по UserID, а для Reset - по сохранённому описанию)
	local function modelApply(char, hum, desc, userId)
		local model
		if userId then
			local ok, m = pcall(Players.CreateHumanoidModelFromUserId, Players, userId)
			if ok and typeof(m) == "Instance" then
				model = m
			end
		end
		if not model and desc then
			local ok, m = pcall(Players.CreateHumanoidModelFromDescription, Players, desc, hum.RigType)
			if ok and typeof(m) == "Instance" then
				model = m
			end
		end
		if not model then
			return false
		end
		local ok = pcall(transferFromModel, char, hum, model)
		pcall(function()
			model:Destroy() -- временная модель больше не нужна
		end)
		return ok
	end

	-- фоллбэк, если CreateHumanoidModel* заблокирован: ID из описания через game:GetObjects
	local function manualApply(char, hum, desc)
		local done = false
		local function try(fn)
			if pcall(fn) then
				done = true
			end
		end
		for _, cls in ipairs({ { "Shirt", "Shirt" }, { "Pants", "Pants" }, { "GraphicTShirt", "ShirtGraphic" } }) do
			try(function()
				local id = desc[cls[1]]
				local o = fetchAsset(id)
				local cur = char:FindFirstChildOfClass(cls[2])
				if o and o:IsA(cls[2]) then
					if cur then
						cur:Destroy()
					end
					o.Parent = char
				elseif id == 0 and cur then
					cur:Destroy()
				end
			end)
		end
		try(function() -- BodyColors
			local bc = char:FindFirstChildOfClass("BodyColors") or Instance.new("BodyColors", char)
			bc.HeadColor3 = desc.HeadColor
			bc.TorsoColor3 = desc.TorsoColor
			bc.LeftArmColor3 = desc.LeftArmColor
			bc.RightArmColor3 = desc.RightArmColor
			bc.LeftLegColor3 = desc.LeftLegColor
			bc.RightLegColor3 = desc.RightLegColor
		end)
		try(function() -- лицо
			local head = char:FindFirstChild("Head")
			local o = fetchAsset(desc.Face)
			local decal = head and head:FindFirstChildOfClass("Decal")
			if decal and o and o:IsA("Decal") then
				decal.Texture = o.Texture
			end
		end)
		try(function() -- аксессуары: очистка + game:GetObjects + ручная приварка Weld
			clearAccessories(char)
			for _, info in ipairs(desc:GetAccessories(true)) do
				local acc = fetchAsset(info.AssetId)
				if acc and acc:IsA("Accessory") then
					attachAccessory(char, hum, acc)
				end
			end
		end)
		return done
	end

	-- применить скин: userId (если известен) + desc. Порядок: эталонная модель -> ApplyDescription (с проверкой аксессуаров) -> ручной фоллбэк
	local function applyDesc(desc, userId)
		local char = lp.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hum then
			return false, "Character is not loaded"
		end
		if modelApply(char, hum, desc, userId) then
			return true
		end
		if pcall(hum.ApplyDescription, hum, desc) then
			local want, have = #desc:GetAccessories(true), 0
			for _, v in ipairs(char:GetChildren()) do
				if v:IsA("Accessory") then
					have += 1
				end
			end
			if want == 0 or have > 0 then
				return true -- ApplyDescription реально надел аксессуары
			end
		end
		if manualApply(char, hum, desc) then
			return true
		end
		return false, "The game blocks avatar changes"
	end

	-- ник или UserID -> userId, имя
	local function resolveTarget(raw)
		raw = string.gsub(raw or "", "^%s*(.-)%s*$", "%1")
		if raw == "" then
			return nil, "Enter a username or UserID"
		end
		local id = tonumber(raw)
		if id then
			id = math.floor(id)
		else
			local ok, res = pcall(Players.GetUserIdFromNameAsync, Players, raw)
			if not ok or type(res) ~= "number" then
				return nil, "User not found"
			end
			id = res
		end
		local okName, nm = pcall(Players.GetNameFromUserIdAsync, Players, id)
		return id, (okName and type(nm) == "string") and nm or raw
	end

	local bodyMorph = createCard(colRight, "Avatar Morph (Visual)", {}, loungeIdentity)

	local skinBox = new("TextBox", {
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundColor3 = Color3.fromRGB(30, 32, 40),
		BorderSizePixel = 0,
		Text = "",
		PlaceholderText = "Enter Roblox username or UserID...",
		PlaceholderColor3 = C.dim,
		ClearTextOnFocus = false,
		ClipsDescendants = true,
		FontFace = F_MED, -- основной шрифт интерфейса вместо моноширинного
		TextSize = 12,
		TextColor3 = C.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = nx(),
	}, bodyMorph)
	corner(skinBox, 6)
	fx.focusStroke(skinBox) -- 1px, подсветка акцентом на Focused / затухание на FocusLost
	new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, skinBox)

	local morphRow = new("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = nx() }, bodyMorph)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
	}, morphRow)

	fx.actionButton(morphRow, {
		text = "Apply Skin",
		order = 1,
		size = UDim2.new(0.5, -4, 1, 0),
		pal = fx.ACTION_PAL.green,
		sound = true,
		onClick = function()
			if not fx.loungeAccess then
				fx.gate(true)
				return
			end
			if morph.busy then
				return
			end
			local raw = skinBox.Text
			morph.busy = true
			spawnT(function()
				local id, targetName = resolveTarget(raw)
				if not id then
					morph.busy = false
					Notify("Avatar Morph", tostring(targetName), 3, "error")
					return
				end
				captureOrig() -- до первой подмены запоминаем родной скин
				local okD, desc = pcall(Players.GetHumanoidDescriptionFromUserId, Players, id)
				if not okD or not desc then
					morph.busy = false
					Notify("Avatar Morph", "Could not load the avatar of that user", 3.5, "error")
					return
				end
				local ok, err = applyDesc(desc, id)
				morph.busy = false
				if isUnloaded() then
					return
				end
				if ok then
					morph.desc = desc
					morph.userId = id
					Notify("Avatar Morph", "Applied visual skin of " .. targetName, 3)
				else
					Notify("Avatar Morph", tostring(err), 3.5, "error")
				end
			end)
		end,
	})
	fx.actionButton(morphRow, {
		text = "Reset Avatar",
		order = 2,
		size = UDim2.new(0.5, -4, 1, 0),
		pal = fx.ACTION_PAL.red,
		sound = true,
		onClick = function()
			if not fx.loungeAccess then
				fx.gate(true)
				return
			end
			if morph.busy then
				return
			end
			morph.busy = true
			spawnT(function()
				local orig = captureOrig()
				morph.desc = nil -- Auto-Reapply больше не вернёт чужой скин
				morph.userId = nil
				if not orig then
					morph.busy = false
					Notify("Avatar Morph", "Original avatar was not saved", 3.5, "error")
					return
				end
				local ok, err = applyDesc(orig)
				morph.busy = false
				if isUnloaded() then
					return
				end
				if ok then
					Notify("Avatar Morph", "Original avatar restored", 3)
				else
					Notify("Avatar Morph", tostring(err), 3.5, "error")
				end
			end)
		end,
	})

	-- Auto-Reapply on Respawn (по умолчанию включён)
	local autoRow = new("Frame", { Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1, LayoutOrder = nx() }, bodyMorph)
	new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(1, -54, 1, 0),
		BackgroundTransparency = 1,
		Text = "Auto-Reapply on Respawn",
		FontFace = F_MED,
		TextSize = 13,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, autoRow)
	local autoSw
	autoSw = makeSwitch(autoRow, function()
		morph.auto = not morph.auto
		autoSw.set(morph.auto)
		notifyToggle("Auto-Reapply on Respawn", morph.auto)
	end)
	autoSw.set(true, true)

	-- после респавна выбранный скин надевается заново
	connect(lp.CharacterAdded, function(char)
		if not (morph.auto and morph.desc) then
			return
		end
		local hum = char:WaitForChild("Humanoid", 10)
		if not hum then
			return
		end
		task.wait(1.2) -- дать игре дособрать стандартный внешний вид
		if isUnloaded() or lp.Character ~= char or not (morph.auto and morph.desc) then
			return
		end
		applyDesc(morph.desc, morph.userId)
	end)

	----------------------------------------------------------------
	-- Карточка ANONYMOUS MODE (STREAMER SPOOFER)
	----------------------------------------------------------------
	local A = fx.anon
	local scan = { conns = {}, hooked = {}, touched = {}, names = {}, token = 0 }

	local function escPat(str)
		return (string.gsub(str, "%W", "%%%0"))
	end
	-- реальные Name / DisplayName (длинные первыми), которые нужно скрывать
	local function nameList()
		local list = {}
		for _, n in ipairs({ A.name, A.display }) do
			if n and n ~= "" and n ~= A.label and not table.find(list, n) then
				table.insert(list, n)
			end
		end
		table.sort(list, function(a, b)
			return #a > #b
		end)
		return list
	end
	local function spoofText(str)
		local changed = false
		for _, n in ipairs(scan.names) do
			if string.find(str, n, 1, true) then
				str = string.gsub(str, escPat(n), function()
					return A.label
				end)
				changed = true
			end
		end
		return str, changed
	end
	local function processLabel(l)
		if A.reg[l] then
			return -- метки меню ведёт реестр fx.anonReg
		end
		local t = l.Text
		if t == "" then
			return
		end
		local fresh, changed = spoofText(t)
		if changed and fresh ~= t then
			scan.touched[l] = { orig = t, spoof = fresh }
			l.Text = fresh
		end
	end
	local function hookLabel(d)
		if scan.hooked[d] or not (d:IsA("TextLabel") or d:IsA("TextButton")) then
			return
		end
		scan.hooked[d] = d:GetPropertyChangedSignal("Text"):Connect(function()
			if A.on then
				processLabel(d) -- игра обновила текст (килл-фид, чат, таб-лист) - прячем ник снова
			end
		end)
		processLabel(d)
	end

	local function stopScan()
		scan.token += 1
		for _, c in ipairs(scan.conns) do
			pcall(function()
				c:Disconnect()
			end)
		end
		table.clear(scan.conns)
		for _, c in pairs(scan.hooked) do
			pcall(function()
				c:Disconnect()
			end)
		end
		table.clear(scan.hooked)
		for l, rec in pairs(scan.touched) do
			if l.Parent and l.Text == rec.spoof then
				l.Text = rec.orig -- вернуть исходный текст, если игра его не успела сменить
			end
		end
		table.clear(scan.touched)
	end

	-- скан PlayerGui и CoreGui (CoreGui - в pcall, прав может не быть)
	local function startScan()
		stopScan()
		scan.names = nameList()
		local token = scan.token
		local roots = {}
		local pg = lp:FindFirstChildOfClass("PlayerGui")
		if pg then
			table.insert(roots, pg)
		end
		local okCg, cg = pcall(game.GetService, game, "CoreGui")
		if okCg and cg then
			table.insert(roots, cg)
		end
		for _, root in ipairs(roots) do
			pcall(function()
				table.insert(scan.conns, root.DescendantAdded:Connect(hookLabel))
				table.insert(scan.conns, root.DescendantRemoving:Connect(function(d)
					local c = scan.hooked[d]
					if c then
						pcall(function()
							c:Disconnect()
						end)
						scan.hooked[d] = nil
					end
					scan.touched[d] = nil
				end))
			end)
			spawnT(function()
				local ok, list = pcall(root.GetDescendants, root)
				if not ok then
					return
				end
				for i, d in ipairs(list) do
					if token ~= scan.token or isUnloaded() then
						return
					end
					hookLabel(d)
					if i % 250 == 0 then
						task.wait() -- не вешаем кадр на больших интерфейсах
					end
				end
			end)
		end
	end

	local function setHumanoidName(char, on)
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			pcall(function()
				hum.DisplayName = on and A.label or A.display
			end)
		end
	end

	-- Переключатель Anonymous Mode: true - "Variable X" в меню и в игре, false - всё возвращается как было
	local function setAnonymous(on)
		on = on and true or false
		if on == A.on then
			return true
		end
		if on and not fx.loungeAccess then
			fx.gate(true)
			return false
		end
		A.on = on
		fx.anonRefresh() -- Watermark, шапка, Profile (ник и User ID -> "Hidden"), Thank You
		if on then
			pcall(function()
				lp.DisplayName = A.label
			end)
			setHumanoidName(lp.Character, true)
			startScan()
		else
			stopScan()
			pcall(function()
				lp.DisplayName = A.display
			end)
			setHumanoidName(lp.Character, false)
		end
		return true
	end
	fx.setAnonymous = setAnonymous
	fx.anonOff = function() -- вызывается из unload()
		if A.on then
			setAnonymous(false)
		end
	end

	-- после респавна имя на новом персонаже снова "Variable X"
	connect(lp.CharacterAdded, function(char)
		if not A.on then
			return
		end
		local hum = char:WaitForChild("Humanoid", 10)
		if hum and A.on then
			pcall(function()
				lp.DisplayName = A.label
			end)
			pcall(function()
				hum.DisplayName = A.label
			end)
		end
	end)

	local bodyAnon = createCard(colRight, "Anonymous Mode", {}, loungeIdentity)
	local anonRow = new("Frame", { Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1, LayoutOrder = nx() }, bodyAnon)
	new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(1, -56, 1, 0),
		BackgroundTransparency = 1,
		Text = "Replace your username everywhere in UI and game with Variable X",
		FontFace = F_MED,
		TextSize = 12,
		TextColor3 = C.muted,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	}, anonRow)
	local anonSw
	anonSw = makeSwitch(anonRow, function()
		setAnonymous(not A.on)
		anonSw.set(A.on)
		notifyToggle("Anonymous Mode", A.on)
	end)
	anonSw.set(A.on, true)




	----------------------------------------------------------------
	-- Карточка R15 ANIMATIONS (Visuals, правая колонка): Custom Animation Mixer R15 (только клиент)
	----------------------------------------------------------------
	local body = {
		Mix = { Idle = "Default", Walk = "Default", Run = "Default", Jump = "Default", Fall = "Default" },
	}
	local bs = { animBusy = false, pend = nil, dd = {} }
	local animOrig = setmetatable({}, { __mode = "k" }) -- Animation -> исходный AnimationId (на каждого персонажа свои экземпляры)

	----------------------------------------------------------------
	-- Custom Animation Mixer (R15): подмена отдельных веток Character.Animate
	----------------------------------------------------------------
	-- порядок: { idle1, idle2, walk, run, jump, fall, climb }
	local PACKS = {
		Astronaut = { 891621366, 891633237, 891667138, 891636393, 891627522, 891617961, 891609353 },
		Bubbly = { 910004836, 910009958, 910034870, 910025107, 910016857, 910001910, 909997997 },
		Cartoony = { 742637544, 742638445, 742640026, 742638842, 742637942, 742637151, 742636889 },
		Elder = { 845397899, 845400520, 845403856, 845386501, 845398858, 845396048, 845392038 },
		Knight = { 657595757, 657568135, 657552124, 657564596, 658409194, 657600338, 658360781 },
		Levitation = { 616006778, 616008087, 616013216, 616010382, 616008936, 616005863, 616003713 },
		Mage = { 707742142, 707855907, 707897309, 707861613, 707853694, 707829716, 707826056 },
		Ninja = { 656117400, 656118341, 656121766, 656118852, 656117878, 656115606, 656114359 },
		Oldschool = { 5319828216, 5319831086, 5319847204, 5319844329, 5319841935, 5319839762, 5319816685 },
		Pirate = { 750781874, 750782770, 750785693, 750783738, 750782230, 750780242, 750779899 },
		Robot = { 616088211, 616089559, 616095330, 616091570, 616090535, 616087089, 616086039 },
		Stylish = { 616136790, 616138447, 616146177, 616140816, 616139451, 616134815, 616133594 },
		Superhero = { 616111295, 616113536, 616122287, 616117076, 616115533, 616108001, 616104706 },
		Toy = { 782841498, 782845736, 782843345, 782842708, 782847020, 782846423, 782843869 },
		Vampire = { 1083445855, 1083450166, 1083473930, 1083462077, 1083455352, 1083443587, 1083439238 },
		Werewolf = { 1083195517, 1083214717, 1083178339, 1083216690, 1083218792, 1083189019, 1083182000 },
		Zombie = { 616158929, 616160636, 616168032, 616163682, 616161997, 616157476, 616156119 },
		Bold = { 16738333868, 16738334710, 16738340646, 16738337225, 16738336650, 16738333171, 16738332169 },
	}
	local PACK_LIST = { "Default", "Astronaut", "Bubbly", "Cartoony", "Elder", "Knight", "Levitation", "Mage", "Ninja", "Oldschool", "Pirate", "Robot", "Stylish", "Superhero", "Toy", "Vampire", "Werewolf", "Zombie", "Bold" }

	-- 5 независимых веток: key - поле body.Mix, slots - Animation внутри Animate, idx - позиция ID в PACKS
	local MIX = {
		{ key = "Idle", label = "Idle (Стойка)", slots = { { "idle", "Animation1" }, { "idle", "Animation2" } }, idx = { 1, 2 } },
		{ key = "Walk", label = "Walk (Ходьба)", slots = { { "walk", "WalkAnim" } }, idx = { 3 } },
		{ key = "Run", label = "Run (Бег)", slots = { { "run", "RunAnim" } }, idx = { 4 } },
		{ key = "Jump", label = "Jump (Прыжок)", slots = { { "jump", "JumpAnim" } }, idx = { 5 } },
		{ key = "Fall", label = "Fall (Падение)", slots = { { "fall", "FallAnim" } }, idx = { 6 } },
	}

	local function animSlot(animate, s)
		local folder = animate:FindFirstChild(s[1])
		local inst = folder and folder:FindFirstChild(s[2])
		return (inst and inst:IsA("Animation")) and inst or nil
	end

	local function numId(id)
		return string.match(tostring(id), "%d+") or ""
	end

	local function mixActive()
		for _, m in ipairs(MIX) do
			if body.Mix[m.key] ~= "Default" then
				return true
			end
		end
		return false
	end

	-- после подмены ID Animate не перезапускает текущую анимацию сам: гасим старые дорожки, перезапускаем Animate и пинаем состояние.
	-- Если список сменили, пока предыдущий перезапуск ещё идёт, ID копятся в очереди и обрабатываются следующим проходом
	local function animRestart(hum, animate, touched)
		bs.pend = bs.pend or {}
		for k in pairs(touched) do
			bs.pend[k] = true
		end
		if bs.animBusy then
			return
		end
		bs.animBusy = true
		task.spawn(function()
			while bs.pend do
				local t = bs.pend
				bs.pend = nil
				pcall(function()
					for _, tr in ipairs(hum:GetPlayingAnimationTracks()) do
						local a = tr.Animation
						if a and t[numId(a.AnimationId)] then
							tr:Stop(0.1)
						end
					end
					animate.Disabled = true
					task.wait()
					animate.Disabled = false
					task.wait(0.15)
					if hum.Parent and hum.FloorMaterial ~= Enum.Material.Air then
						hum:ChangeState(Enum.HumanoidStateType.Landed)
					end
				end)
			end
			bs.animBusy = false
		end)
	end

	-- применяет весь микс: для каждой ветки берётся ID из выбранного пака либо сохранённый исходный ID (Default)
	local function animApply(char)
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hum or hum.RigType ~= Enum.HumanoidRigType.R15 then
			return false
		end
		local animate = char:FindFirstChild("Animate")
		if not animate then
			return false
		end
		local touched, changed = {}, false
		for _, m in ipairs(MIX) do
			local pack = PACKS[body.Mix[m.key]]
			for n, s in ipairs(m.slots) do
				local inst = animSlot(animate, s)
				if inst then
					if not animOrig[inst] then
						animOrig[inst] = inst.AnimationId -- исходный ID запоминается один раз для каждого экземпляра Animation
					end
					local id = pack and ("rbxassetid://" .. tostring(pack[m.idx[n]])) or animOrig[inst]
					if inst.AnimationId ~= id then
						touched[numId(inst.AnimationId)] = true
						touched[numId(id)] = true
						inst.AnimationId = id
						changed = true
					end
				end
			end
		end
		if changed then
			animRestart(hum, animate, touched)
		end
		return true
	end

	-- Reset All Animations: все 5 списков -> Default
	bs.reset = function()
		if not mixActive() then
			return
		end
		for _, m in ipairs(MIX) do
			body.Mix[m.key] = "Default"
			if bs.dd[m.key] then
				bs.dd[m.key].paint()
			end
		end
		if lp.Character then
			animApply(lp.Character)
		end
	end

	-- авто-применение при респавне (выбранный микс хранится в body.Mix)
	connect(lp.CharacterAdded, function(char)
		table.clear(animOrig)
		if not mixActive() then
			return
		end
		char:WaitForChild("Humanoid", 10)
		char:WaitForChild("HumanoidRootPart", 10)
		if isUnloaded() or lp.Character ~= char then
			return
		end
		local animate = char:WaitForChild("Animate", 10)
		if animate then
			animate:WaitForChild("climb", 5)
			task.wait(0.5) -- дать Animate собрать стандартный набор
			if not isUnloaded() and lp.Character == char then
				animApply(char)
			end
		end
	end)

	fx.bodyOff = function() -- вызывается из unload() через fx.ghostOff
		if mixActive() then
			for _, m in ipairs(MIX) do
				body.Mix[m.key] = "Default"
			end
			pcall(animApply, lp.Character)
		end
	end

	----------------------------------------------------------------
	-- UI карточки
	----------------------------------------------------------------
	local bodyAnim = createCard(colRight, "R15 Animations", {}, loungeVisuals)

	-- Custom Animation Mixer: 5 независимых списков (Dropdown), каждый меняет только свою ветку Animate
	for _, m in ipairs(MIX) do
		bs.dd[m.key] = fx.dropdown(bodyAnim, m.label, body.Mix, m.key, PACK_LIST, function()
			if body.Mix[m.key] ~= "Default" and not fx.loungeAccess then
				body.Mix[m.key] = "Default"
				bs.dd[m.key].paint()
				fx.gate(true)
				return
			end
			local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
			if hum and hum.RigType ~= Enum.HumanoidRigType.R15 then
				Notify("Custom Animation Mixer", "Works only on R15 characters", 3, "error")
				return
			end
			animApply(lp.Character)
		end)
	end

	-- кнопка Reset All Animations (объёмный стиль fx.actionButton: верхний градиент, свечение, обводка)
	local mixResetRow = new("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = nx() }, bodyAnim)
	fx.actionButton(mixResetRow, {
		text = "Reset All Animations",
		order = 1,
		size = UDim2.new(1, 0, 1, 0),
		pal = fx.ACTION_PAL.cyan,
		sound = true,
		onClick = function()
			bs.reset()
		end,
	})

	----------------------------------------------------------------
	-- Карточка STRAFE RING (HVH) (Visuals, левая колонка): 3D-кольцо у ног из 2 x 48 Neon-сегментов в Workspace.CurrentCamera.
	-- Основной контур + мягкое свечение под ним; волна по высоте, вращение, градиент / Chroma. Только клиент
	----------------------------------------------------------------
	do -- своя область видимости: локальные переменные главного чанка не расходуются
		local SEG = 48
		local THICK, THICK_GLOW, GLOW_H = 0.045, 0.02, 0.22
		local LIFT = 0.14 -- контур приподнят на амплитуду волны: без волны низ свечения (LIFT - GLOW_H) ровно у земли
		local FADE_FROM, FADE_TO = 12, 50 -- выше FADE_FROM studs над землёй кольцо плавно тает, на FADE_TO исчезает полностью
		local MAIN_T, GLOW_T = 0.12, 0.72 -- базовая прозрачность контура и свечения
		local RING_NAME = "VariableX_StrafeRing"

		local sr = { On = false, Wave = true, Radius = 3.2, Speed = 2.2 }
		-- st: folder - контейнер в камере; parts[1..48] - контур, parts[49..96] - свечение; cfs - CFrame для BulkMoveTo
		local st = {
			folder = nil,
			parts = {},
			cfs = {},
			pts = {},
			conn = nil,
			rot = 0,
			floorY = nil,
			radius = nil,
			fade = 0,
			applied = 0, -- fade, с которым сейчас выставлена прозрачность деталей
			sw = nil,
			params = RaycastParams.new(),
		}
		st.params.FilterType = Enum.RaycastFilterType.Exclude

		local function makePart(name, transparency)
			local p = Instance.new("Part")
			p.Name = name
			p.Anchored = true
			p.CanCollide = false
			p.CanQuery = false -- рейкасты игры кольцо не видят
			p.CanTouch = false
			p.CastShadow = false
			p.Material = Enum.Material.Neon
			p.Transparency = transparency
			p.TopSurface = Enum.SurfaceType.Smooth
			p.BottomSurface = Enum.SurfaceType.Smooth
			return p
		end

		-- точная длина хорды между соседними точками окружности (+8% перекрытия, чтобы стыки были бесшовными)
		local function resize(R)
			st.radius = R
			local chord = 2 * R * math.sin(math.pi / SEG) * 1.08
			for i = 1, SEG do
				st.parts[i].Size = Vector3.new(THICK, THICK, chord)
				st.parts[SEG + i].Size = Vector3.new(THICK_GLOW, GLOW_H, chord)
			end
		end

		local function build()
			local folder = Instance.new("Folder")
			folder.Name = RING_NAME
			for i = 1, SEG do
				local main = makePart("Ring" .. i, MAIN_T)
				main.Parent = folder
				st.parts[i] = main
				local glow = makePart("Glow" .. i, GLOW_T)
				glow.Parent = folder
				st.parts[SEG + i] = glow
			end
			st.folder = folder
			resize(sr.Radius)
			folder.Parent = Workspace.CurrentCamera
		end

		local function stop()
			if st.conn then
				st.conn:Disconnect()
				st.conn = nil
			end
			if st.folder then
				st.folder:Destroy()
				st.folder = nil
			end
			table.clear(st.parts)
			table.clear(st.cfs)
			table.clear(st.pts)
			st.floorY, st.radius, st.fade, st.applied = nil, nil, 0, 0
		end

		local function step(dt)
			if isUnloaded() or not fx.loungeAccess then
				sr.On = false
				if st.sw then
					st.sw.set(false)
				end
				stop()
				return
			end
			local folder = st.folder
			local parts, cfs, pts = st.parts, st.cfs, st.pts
			local cam = Workspace.CurrentCamera
			local char = lp.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart")
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if not (folder and cam and hrp and hum) or hum.Health <= 0 then
				if folder then
					folder.Parent = nil -- нет персонажа: кольцо прячем, цикл остаётся
				end
				st.floorY, st.fade = nil, 0
				return
			end
			if folder.Parent ~= cam then
				folder.Parent = cam
			end
			if st.radius ~= sr.Radius then
				resize(sr.Radius)
			end

			-- Ground Projection: длинный рейкаст строго вниз от HumanoidRootPart (персонаж и камера исключены),
			-- кольцо лежит на земле под персонажем, даже когда он в прыжке
			st.params.FilterDescendantsInstances = { char, cam }
			local center = hrp.Position
			local hit = Workspace:Raycast(center, Vector3.new(0, -50, 0), st.params)
			local distanceToGround
			if hit then
				local baseY = hit.Position.Y + 0.08
				distanceToGround = center.Y - hit.Position.Y
				if not st.floorY or math.abs(baseY - st.floorY) > 60 then
					st.floorY = baseY -- первый кадр или телепорт: без перелёта через всю карту
				else
					st.floorY += (baseY - st.floorY) * math.clamp(dt * 18, 0, 1) -- мягко перетекает на ступеньки и ящики
				end
			else
				-- земли не видно в пределах 50 studs: высоту не трогаем (кольцо не едет за ногами), оно полностью тает
				distanceToGround = FADE_TO
				if not st.floorY then
					st.floorY = center.Y - hum.HipHeight - 1.9
				end
			end

			-- затухание: выше FADE_FROM над землёй прозрачность растёт пропорционально высоте (сглажено, без мигания)
			local fadeTarget = math.clamp((distanceToGround - FADE_FROM) / (FADE_TO - FADE_FROM), 0, 1)
			st.fade += (fadeTarget - st.fade) * math.clamp(dt * 12, 0, 1)
			if st.fade < 0.001 and fadeTarget == 0 then
				st.fade = 0
			end
			if st.fade ~= st.applied then
				st.applied = st.fade
				local mainT = MAIN_T + (1 - MAIN_T) * st.fade
				local glowT = GLOW_T + (1 - GLOW_T) * st.fade
				for i = 1, SEG do
					parts[i].Transparency = mainT
					parts[SEG + i].Transparency = glowT
				end
			end

			st.rot += dt * sr.Speed
			local t = os.clock()
			local R, speed, wave = sr.Radius, sr.Speed, sr.Wave
			local acc = live.accent
			local deep = acc:Lerp(Color3.new(0, 0, 0), 0.4)
			local light = acc:Lerp(Color3.new(1, 1, 1), 0.5)
			local chroma = fx.chroma.on

			for i = 1, SEG do
				local angle = (i / SEG) * math.pi * 2 + st.rot
				local waveY = wave and math.sin(angle * 3 - t * speed * 2) * 0.14 or 0
				pts[i] = Vector3.new(center.X + math.cos(angle) * R, st.floorY + LIFT + waveY, center.Z + math.sin(angle) * R)

				local c
				if wave then
					if chroma then
						c = Color3.fromHSV((i / SEG + t * 0.25) % 1, 0.85, 1)
					else
						c = deep:Lerp(light, 0.5 + 0.5 * math.sin(angle * 2 - t * speed * 1.5))
					end
				else
					c = acc
				end
				parts[i].Color = c
				parts[SEG + i].Color = c
			end

			for i = 1, SEG do
				local p1, p2 = pts[i], pts[i % SEG + 1]
				local cf = CFrame.lookAt((p1 + p2) / 2, p2)
				cfs[i] = cf
				cfs[SEG + i] = cf * CFrame.new(0, -GLOW_H / 2, 0) -- свечение сразу под контуром
			end
			Workspace:BulkMoveTo(parts, cfs, Enum.BulkMoveMode.FireCFrameChanged)
		end

		local function start()
			if st.conn then
				return
			end
			build()
			st.conn = RunService.RenderStepped:Connect(step)
			table.insert(connections, st.conn)
		end

		-- Unload: мгновенно удалить кольцо и отключить RenderStepped
		local prevBodyOff = fx.bodyOff
		fx.bodyOff = function()
			if prevBodyOff then
				pcall(prevBodyOff)
			end
			sr.On = false
			stop()
		end

		local bodyRing = createCard(colLeft, "Strafe Ring (HVH)", {}, loungeVisuals)
		st.sw = fx.toggle(bodyRing, "Enable Strafe Ring", sr, "On", function()
			if sr.On and not fx.loungeAccess then
				sr.On = false
				st.sw.set(false)
				fx.gate(true)
				return
			end
			if sr.On then
				start()
			else
				stop()
			end
		end)
		fx.toggle(bodyRing, "Sine Wave & Rainbow Flow", sr, "Wave", function() end)
		fx.slider(bodyRing, "Ring Radius", sr, "Radius", 2.0, 6.0, 0.1, function() end)
		fx.slider(bodyRing, "Rotation Speed", sr, "Speed", 0.5, 5.0, 0.1, function() end)
	end

	----------------------------------------------------------------
	-- Подвкладка CAMERA & UTILITY (3): STRETCH & FOV (слева), CINEMATIC FREECAM (справа). Только клиент
	----------------------------------------------------------------
	do -- своя область видимости: локальные переменные главного чанка не расходуются
		local function loungeCamera(_, page, tabIndex)
			return (page == PAGE and tabIndex == 3 and fx.loungeAccess) and true or false
		end

		local cam = {
			Stretch = false,
			Ratio = "4:3 (0.75)",
			Fov = false,
			FovValue = 90,
			Free = false,
			Speed = 45,
		}
		local RATIOS = { ["4:3 (0.75)"] = 0.75, ["5:4 (0.80)"] = 0.80, ["16:10 (0.88)"] = 0.88, ["Ultra (0.65)"] = 0.65 }
		local RATIO_LIST = { "4:3 (0.75)", "5:4 (0.80)", "16:10 (0.88)", "Ultra (0.65)" }
		local STEP_NAME = "VariableX_CameraMod"

		-- cs: состояние рендер-шага; fc: состояние свободной камеры
		local cs = { bound = false, origFov = nil, lastBase = nil, lastOut = nil, fovConn = nil, swFree = nil, slSpeed = nil }
		local fc = { rmb = false, vel = Vector3.zero, pos = Vector3.zero, yaw = 0, pitch = 0, spd = 45, target = 45 }

		-- камера без нашего сжатия (для чтения исходной ориентации)
		function cs.baseCFrame(c)
			if cs.lastOut and c.CFrame == cs.lastOut then
				return cs.lastBase
			end
			return c.CFrame
		end

		function cs.anchor(on)
			local ch = lp.Character
			local hrp = ch and ch:FindFirstChild("HumanoidRootPart")
			if hrp then
				hrp.Anchored = on
			end
		end

		----------------------------------------------------------------
		-- Freecam
		----------------------------------------------------------------
		function cs.freeOn()
			local c = Workspace.CurrentCamera
			if not c then
				cam.Free = false
				if cs.swFree then
					cs.swFree.set(false)
				end
				return
			end
			local pitch, yaw = cs.baseCFrame(c):ToOrientation()
			fc.pitch, fc.yaw, fc.pos = pitch, yaw, cs.baseCFrame(c).Position
			fc.vel = Vector3.zero
			fc.spd, fc.target = cam.Speed, cam.Speed
			c.CameraType = Enum.CameraType.Scriptable
			cs.anchor(true) -- персонаж стоит на месте, пока летает камера
		end

		function cs.freeOff()
			if fc.rmb then
				fc.rmb = false
				UIS.MouseBehavior = Enum.MouseBehavior.Default
			end
			local c = Workspace.CurrentCamera
			if c then
				c.CameraType = Enum.CameraType.Custom
				local hum = lp.Character and lp.Character:FindFirstChildOfClass("Humanoid")
				if hum then
					c.CameraSubject = hum
				end
			end
			cs.anchor(false)
		end

		function cs.freeStep(c, dt)
			if c.CameraType ~= Enum.CameraType.Scriptable then
				c.CameraType = Enum.CameraType.Scriptable
			end
			if fc.rmb then -- вращение: правая кнопка мыши зажата
				local d = UIS:GetMouseDelta()
				fc.yaw -= d.X * 0.003
				fc.pitch = math.clamp(fc.pitch - d.Y * 0.003, -1.55, 1.55)
			end
			local rot = CFrame.fromOrientation(fc.pitch, fc.yaw, 0)
			local mv, up = Vector3.zero, 0
			if not UIS:GetFocusedTextBox() then
				if UIS:IsKeyDown(Enum.KeyCode.W) then
					mv += Vector3.new(0, 0, -1)
				end
				if UIS:IsKeyDown(Enum.KeyCode.S) then
					mv += Vector3.new(0, 0, 1)
				end
				if UIS:IsKeyDown(Enum.KeyCode.A) then
					mv += Vector3.new(-1, 0, 0)
				end
				if UIS:IsKeyDown(Enum.KeyCode.D) then
					mv += Vector3.new(1, 0, 0)
				end
				if UIS:IsKeyDown(Enum.KeyCode.Space) or UIS:IsKeyDown(Enum.KeyCode.E) then
					up += 1
				end
				if UIS:IsKeyDown(Enum.KeyCode.LeftControl) or UIS:IsKeyDown(Enum.KeyCode.Q) then
					up -= 1
				end
			end
			local dir = rot:VectorToWorldSpace(mv) + Vector3.new(0, up, 0)
			if dir.Magnitude > 1 then
				dir = dir.Unit
			end
			fc.spd += (fc.target - fc.spd) * math.min(1, dt * 8) -- плавная смена скорости
			fc.vel = fc.vel:Lerp(dir * fc.spd, math.min(1, dt * 10)) -- плавный разгон / торможение
			fc.pos += fc.vel * dt
			c.CFrame = CFrame.new(fc.pos) * rot
		end

		----------------------------------------------------------------
		-- Общий рендер-шаг: Freecam -> FOV -> Stretch
		----------------------------------------------------------------
		function cs.step(dt)
			local c = Workspace.CurrentCamera
			if not c then
				return
			end
			if cam.Free then
				cs.freeStep(c, dt)
			end
			if cam.Fov and c.FieldOfView ~= cam.FovValue then
				c.FieldOfView = cam.FovValue -- игры со скриптами бега / прицеливания не вернут 70
			end
			if cam.Stretch then
				-- если игра не переписала CFrame (камера та же, что мы оставили) - берём несжатую базу, иначе сжатие копилось бы
				local base = cs.baseCFrame(c)
				cs.lastBase = base
				c.CFrame = base * CFrame.new(0, 0, 0, 1, 0, 0, 0, RATIOS[cam.Ratio] or 0.75, 0, 0, 0, 1)
				cs.lastOut = c.CFrame
			end
		end

		function cs.sync()
			local need = cam.Stretch or cam.Fov or cam.Free
			if need and not cs.bound then
				cs.bound = true
				RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Camera.Value + 1, cs.step)
			elseif not need and cs.bound then
				cs.bound = false
				pcall(function()
					RunService:UnbindFromRenderStep(STEP_NAME)
				end)
			end
		end

		-- мгновенный возврат FOV, если игра изменила его между рендер-шагами
		function cs.hookFov()
			if cs.fovConn then
				cs.fovConn:Disconnect()
				cs.fovConn = nil
			end
			local c = Workspace.CurrentCamera
			if c then
				cs.fovConn = c:GetPropertyChangedSignal("FieldOfView"):Connect(function()
					if cam.Fov and c.FieldOfView ~= cam.FovValue then
						c.FieldOfView = cam.FovValue
					end
				end)
				table.insert(connections, cs.fovConn)
			end
		end
		cs.hookFov()
		connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), cs.hookFov)

		-- ввод Freecam: ПКМ - вращение, колёсико - скорость
		connect(UIS.InputBegan, function(input, gp)
			if cam.Free and not gp and input.UserInputType == Enum.UserInputType.MouseButton2 then
				fc.rmb = true
				UIS.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
			end
		end)
		connect(UIS.InputEnded, function(input)
			if fc.rmb and input.UserInputType == Enum.UserInputType.MouseButton2 then
				fc.rmb = false
				UIS.MouseBehavior = Enum.MouseBehavior.Default
			end
		end)
		connect(UIS.InputChanged, function(input, gp)
			if cam.Free and not gp and input.UserInputType == Enum.UserInputType.MouseWheel then
				fc.target = math.clamp(fc.target * (1 + 0.12 * input.Position.Z), 10, 150)
				cam.Speed = math.clamp(math.round(fc.target), 10, 150)
				if cs.slSpeed then
					cs.slSpeed.paint()
				end
			end
		end)

		-- респавн во время Freecam: новый персонаж тоже замораживается
		connect(lp.CharacterAdded, function(char)
			if not cam.Free then
				return
			end
			local hrp = char:WaitForChild("HumanoidRootPart", 10)
			if hrp and cam.Free and not isUnloaded() and lp.Character == char then
				hrp.Anchored = true
			end
		end)

		-- полный откат (Unload): вызывается через fx.bodyOff -> fx.ghostOff
		function cs.off()
			if cam.Free then
				cam.Free = false
				cs.freeOff()
			end
			local c = Workspace.CurrentCamera
			if cam.Fov then
				cam.Fov = false
				if c then
					c.FieldOfView = cs.origFov or 70
				end
			end
			if cam.Stretch then
				cam.Stretch = false
				if c and cs.lastOut and c.CFrame == cs.lastOut then
					c.CFrame = cs.lastBase
				end
			end
			cs.lastBase, cs.lastOut = nil, nil
			cs.sync()
			if cs.fovConn then
				cs.fovConn:Disconnect()
				cs.fovConn = nil
			end
		end
		local prevBodyOff = fx.bodyOff
		fx.bodyOff = function()
			if prevBodyOff then
				pcall(prevBodyOff)
			end
			cs.off()
		end

		----------------------------------------------------------------
		-- Карточка STRETCH & FOV (слева)
		----------------------------------------------------------------
		local bodyStretch = createCard(colLeft, "Stretch & FOV", {}, loungeCamera)
		fx.toggle(bodyStretch, "Stretch Resolution", cam, "Stretch", function()
			if not cam.Stretch then
				local c = Workspace.CurrentCamera
				if c and cs.lastOut and c.CFrame == cs.lastOut then
					c.CFrame = cs.lastBase -- снять сжатие сразу, не дожидаясь следующего кадра
				end
				cs.lastBase, cs.lastOut = nil, nil
			end
			cs.sync()
		end)
		fx.dropdown(bodyStretch, "Aspect Ratio", cam, "Ratio", RATIO_LIST, function() end, { width = 140, padRight = 8 }) -- шире на 15 px и отступ справа 8
		fx.toggle(bodyStretch, "Custom FOV", cam, "Fov", function()
			local c = Workspace.CurrentCamera
			if cam.Fov then
				cs.origFov = c and c.FieldOfView or 70
			elseif c then
				c.FieldOfView = cs.origFov or 70
			end
			cs.sync()
		end)
		fx.slider(bodyStretch, "Field of View", cam, "FovValue", 70, 120, 1, function() end)

		----------------------------------------------------------------
		-- Карточка CINEMATIC FREECAM (справа)
		----------------------------------------------------------------
		local bodyFree = createCard(colRight, "Cinematic Freecam", {}, loungeCamera)
		cs.swFree = fx.toggle(bodyFree, "Enable Freecam", cam, "Free", function()
			if cam.Free then
				cs.freeOn()
			else
				cs.freeOff()
			end
			cs.sync()
		end)
		cs.slSpeed = fx.slider(bodyFree, "Camera Speed", cam, "Speed", 10, 150, 1, function()
			fc.target = cam.Speed
		end)
	end

	----------------------------------------------------------------
	-- PAYWALL для Free: по центру карточка-приглашение (MaxWidth 400) вместо баннера и карточек Lounge
	----------------------------------------------------------------
	local FUNPAY_LINK = "https://funpay.com/users/10971495/"
	local PW_MAX_W = 400

	local paywall = new("CanvasGroup", {
		Name = "LoungePaywall",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 28),
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = live.panel,
		BorderSizePixel = 0,
		Visible = false,
	}, cols)
	corner(paywall, 10)
	bind(paywall, "BackgroundColor3", "panel")
	new("UISizeConstraint", { MaxSize = Vector2.new(PW_MAX_W, math.huge) }, paywall)
	local pwStroke = new("UIStroke", {
		Color = live.accent,
		Thickness = 1.5,
		Transparency = 0.4,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	}, paywall)
	bind(pwStroke, "Color", "accent")
	registerStroke("window", pwStroke, 0.4)

	-- мягкий верхний градиент в цвет Accent
	local pwGlow = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = live.accent,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, paywall)
	bind(pwGlow, "BackgroundColor3", "accent")
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0.78 }, { 0.5, 0.94 }, { 1, 0.99 }) }, pwGlow)

	-- тонкий блик по верхней кромке
	local pwLine = new("Frame", {
		Position = UDim2.fromOffset(12, 1),
		Size = UDim2.new(1, -24, 0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 2,
	}, paywall)
	new("UIGradient", { Transparency = seq({ 0, 1 }, { 0.5, 0.82 }, { 1, 1 }) }, pwLine)

	local pwContent = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		ZIndex = 1,
	}, paywall)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 28),
		PaddingRight = UDim.new(0, 28),
		PaddingTop = UDim.new(0, 28),
		PaddingBottom = UDim.new(0, 28),
	}, pwContent)
	new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 12),
	}, pwContent)

	-- иконка-замок в тёмно-розовом круге 44x44 с тонкой светящейся обводкой
	local lockCircle = new("Frame", {
		Size = UDim2.fromOffset(44, 44),
		BackgroundColor3 = live.accent,
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
		LayoutOrder = 1,
	}, pwContent)
	corner(lockCircle, 22)
	bind(lockCircle, "BackgroundColor3", "accent")
	bind(stroke(lockCircle, live.accent, 1.5, 0.35), "Color", "accent")
	bind(new("ImageLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScaleType = Enum.ScaleType.Fit,
		Image = "rbxassetid://10723434711", -- Lucide lock
		ImageColor3 = live.accent,
	}, lockCircle), "ImageColor3", "accent")

	bind(new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundTransparency = 1,
		Text = "Private Panel Access",
		FontFace = F_BOLD,
		TextSize = 18,
		TextColor3 = live.activeText,
		TextXAlignment = Enum.TextXAlignment.Center,
		LayoutOrder = 2,
	}, pwContent), "TextColor3", "activeText")
	new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Text = "Members-only sanctuary. Upgrade your plan to unlock exclusive modules, custom visuals, and priority updates.",
		FontFace = F_MED,
		TextSize = 12,
		TextColor3 = C.muted,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
		LayoutOrder = 3,
	}, pwContent)
	new("Frame", { Size = UDim2.new(1, 0, 0, 2), BackgroundTransparency = 1, LayoutOrder = 4 }, pwContent) -- воздух перед кнопкой

	-- объёмная кнопка: глубокий фон, акцентный верхний градиент, рамка, подсветка при наведении
	local BTN_BG, BTN_BG_HOVER = Color3.fromRGB(22, 17, 28), Color3.fromRGB(34, 25, 44)
	local pwBtn = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundColor3 = BTN_BG,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = 5,
	}, pwContent)
	corner(pwBtn, 8)
	local pwBtnStroke = stroke(pwBtn, live.accent, 1, 0.35)
	bind(pwBtnStroke, "Color", "accent")
	local pwBtnScale = new("UIScale", { Scale = 1 }, pwBtn)
	local pwBtnTop = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = live.accent,
		BorderSizePixel = 0,
		ZIndex = 1,
	}, pwBtn)
	corner(pwBtnTop, 8)
	bind(pwBtnTop, "BackgroundColor3", "accent")
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0.55 }, { 0.55, 0.85 }, { 1, 0.95 }) }, pwBtnTop)
	bind(new("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "Upgrade to Private \u{2022} FunPay",
		FontFace = F_BOLD,
		TextSize = 13,
		TextColor3 = live.activeText,
		ZIndex = 3,
	}, pwBtn), "TextColor3", "activeText")

	local pwHover = false
	connect(pwBtn.MouseEnter, function()
		pwHover = true
		tween(pwBtn, { BackgroundColor3 = BTN_BG_HOVER }, 0.15)
		tween(pwBtnStroke, { Transparency = 0.05 }, 0.15)
		tween(pwBtnScale, { Scale = 1.02 }, 0.18, Enum.EasingStyle.Back)
	end)
	connect(pwBtn.MouseLeave, function()
		pwHover = false
		tween(pwBtn, { BackgroundColor3 = BTN_BG }, 0.15)
		tween(pwBtnStroke, { Transparency = 0.35 }, 0.15)
		tween(pwBtnScale, { Scale = 1 }, 0.18)
	end)
	connect(pwBtn.MouseButton1Down, function()
		tween(pwBtnScale, { Scale = 0.97 }, 0.08, Enum.EasingStyle.Quad)
	end)
	connect(pwBtn.MouseButton1Up, function()
		tween(pwBtnScale, { Scale = pwHover and 1.02 or 1 }, 0.15, Enum.EasingStyle.Back)
	end)
	connect(pwBtn.MouseButton1Click, function()
		sfx.play("button")
		if typeof(setclipboard) == "function" and pcall(setclipboard, FUNPAY_LINK) then
			Notify("FunPay", "FunPay link copied! Open it in your browser to upgrade.", 3.5)
		else
			Notify("FunPay", "Clipboard is not supported by this executor", 3.5)
		end
	end)

	-- регистрация в общей системе карточек (видимость, каскад появления, контур)
	table.insert(cards, paywall)
	cardFx.strokes[paywall] = pwStroke
	cardFx.visT[paywall] = 0.4
	cardRules[paywall] = function(_, page)
		return (page == PAGE and not fx.loungeAccess) and true or false
	end

	----------------------------------------------------------------
	-- Автоматическая разблокировка: после каждой успешной загрузки Gist роль пересчитывается,
	-- и замок сразу заменяется контентом Lounge (и наоборот при отзыве доступа).
	----------------------------------------------------------------
	fx.setLoungeAccess = function(plan)
		local on = (plan == "Owner" or plan == "Private")
		if fx.loungeAccess == on then
			return
		end
		fx.loungeAccess = on
		VX.IsPrivate = on -- живой флаг доступа для остальных модулей
		updateCards()
		if curNav() and curNav().text == PAGE and fx.replayCards then
			fx.replayCards() -- карточки проявляются тем же каскадом, что и при входе на страницу
		end
		if on then
			Notify("Private Panel", "Private access unlocked!", 3)
		end
	end

	do
		local rawFetch = cloud.fetch
		cloud.fetch = function(...)
			local ok, err = rawFetch(...)
			if ok then
				local plan = cloud.resolve(string.lower(lp.Name))
				if CurrentPlan ~= "Owner" then
					cloud.users = {} -- база пользователей нужна только владельцу: у остальных в памяти не хранится
				end
				fx.setLoungeAccess(plan)
			end
			return ok, err
		end
	end

	-- у Free список в Gist сам по себе не перечитывается: пока Lounge закрыт, раз в LOCK_POLL секунд проверяем роль
	local LOCK_POLL = 60
	spawnT(function()
		while not isUnloaded() and not fx.loungeAccess do
			task.wait(LOCK_POLL)
			if isUnloaded() or fx.loungeAccess then
				break
			end
			pcall(cloud.fetch)
		end
	end)
end)()

-- ===== обновление интерфейса через мост: карточки получают тему, видимость и каскад появления =====
do
	local bridge = getgenv().VariableX
	if bridge then
		if bridge.Refresh then
			bridge.Refresh("Private Panel")
		elseif bridge.UpdateCards then
			bridge.UpdateCards()
		end
	end
end
