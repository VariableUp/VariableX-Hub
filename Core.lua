-- Variable X (LocalScript)
-- Куда положить: StarterPlayer > StarterPlayerScripts
-- Перенос HTML-шаблона Variable X в Roblox: сайдбар, хедер, подвкладки, карточки со свечением.
-- RightShift - показать/скрыть окно. Окно перетаскивается за хедер.
-- Watermark (капсула FPS/Ping сверху по центру) включается в Settings > General.

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local GuiService = game:GetService("GuiService")
local MarketplaceService = game:GetService("MarketplaceService")
local HttpService = game:GetService("HttpService")
local Stats = game:GetService("Stats")

local lp = Players.LocalPlayer

-- Лимит кадров 120 FPS сразу при старте (защищённый вызов: без setfpscap в экзекьюторе просто ничего не происходит)
pcall(function()
	setfpscap(120)
end)

----------------------------------------------------------------------
-- УЧЁТ ПОДКЛЮЧЕНИЙ И ПОТОКОВ (нужен для Unload)
-- Все события подключаем через connect(), все потоки запускаем через spawnT()/later().
----------------------------------------------------------------------
local connections = {}
local threads = {}

local function connect(signal, fn)
	local c = signal:Connect(fn)
	table.insert(connections, c)
	return c
end

local function spawnT(fn)
	local th
	th = task.spawn(function()
		fn()
		if th then
			threads[th] = nil
		end
	end)
	if coroutine.status(th) ~= "dead" then
		threads[th] = true
	end
	return th
end

local function later(t, fn)
	local th
	th = task.delay(t, function()
		threads[th] = nil
		fn()
	end)
	threads[th] = true
	return th
end

----------------------------------------------------------------------
-- НАСТРОЙКИ
----------------------------------------------------------------------
local toggleKey = Enum.KeyCode.RightShift -- текущая клавиша показа/скрытия (по умолчанию RightShift, меняется в General > Menu Toggle Key)
local LICENSE_KEY = "A7K9P-3M8X2" -- рабочий ключ для окна Key System
local TELEGRAM_LINK = "https://t.me/+l4cBhm51XLphYzUy" -- ссылка, которая копируется по клику на карточку Telegram
local WEBHOOK_URL = (getgenv and getgenv().VX_WEBHOOK_URL) or "https://variablex-proxy.an459226.workers.dev" -- прокси Cloudflare Workers (Discord Webhook "Variable Bot" спрятан за ним): логгер запусков и форма отзывов
-- Планы доступа (сравнение по string.lower(LocalPlayer.Name)): Owner > Private > Free
local OWNER_USERS = { ["weesanua"] = true } -- Owner: Key System пропускается автоматически (ники в нижнем регистре)
local GIST_ID = "83fef12b4f631e7fec52cb2dadd564f2" -- Gist со списком подписок (файл variablex_users.json: { ["nick"] = "Private" })
local GITHUB_TOKEN = (getgenv and getgenv().VX_GITHUB_TOKEN) or "" -- токен ТОЛЬКО для записи (Owner Panel). В публичном коде пусто: владелец задаёт getgenv().VX_GITHUB_TOKEN = "ghp_..." у себя локально

-- ======== ОБЛАКО: подписки через GitHub Gist API ========
-- cloud.users - актуальный список { [ник_в_нижнем_регистре] = "Private" | "Owner" }. Нет ника в списке = Free.
local cloud = { file = "variablex_users.json", users = {}, ok = false, err = nil, busy = false }

-- Маска ключа: первые 4 и последние 4 символа -> XXXX••••XXXX
cloud.mask = function(s)
	s = tostring(s or "")
	if s == "Unavailable" or #s <= 8 then
		return s
	end
	return string.upper(string.sub(s, 1, 4)) .. "\u{2022}\u{2022}\u{2022}\u{2022}" .. string.upper(string.sub(s, -4))
end

-- ======== ИДЕНТИФИКАЦИЯ: Executor и HWID (безопасные вызовы, без ошибок на любом экзекьюторе) ========
-- Лежит в cloud, а не в локальных переменных: у главного чанка почти исчерпан лимит локальных.
cloud.CurrentExecutor, cloud.CurrentHWID = "Roblox Studio", "Unavailable"
do
	local function try(fn)
		if typeof(fn) ~= "function" then
			return nil
		end
		local ok, r = pcall(fn)
		if ok and type(r) == "string" then
			r = string.gsub(r, "^%s+", "")
			r = string.gsub(r, "%s+$", "")
			if r ~= "" then
				return r
			end
		end
		return nil
	end
	cloud.CurrentExecutor = try(identifyexecutor) or try(getexecutorname) or "Roblox Studio"
	cloud.CurrentHWID = try(gethwid)
		or try(function()
			return game:GetService("RbxAnalyticsService"):GetClientId()
		end)
		or "Unavailable"
end

-- HTTP-запрос через функцию экзекьютора. Возвращает true, тело ответа | false, причина.
cloud.call = function(method, url, body)
	local req = request or http_request or (syn and syn.request) or (fluxus and fluxus.request)
	if not req then
		return false, "HTTP requests are not supported by this executor"
	end
	local ok, res = pcall(req, {
		Url = url,
		Method = method,
		Headers = {
			["Accept"] = "application/vnd.github+json",
			["User-Agent"] = "VariableX",
			["Content-Type"] = "application/json",
			["Authorization"] = (GITHUB_TOKEN ~= "") and ("token " .. GITHUB_TOKEN) or nil,
		},
		Body = body,
	})
	if not ok then
		return false, tostring(res)
	end
	if type(res) ~= "table" then
		return false, "empty response"
	end
	local code = tonumber(res.StatusCode)
	if (code and (code < 200 or code >= 300)) or res.Success == false then
		return false, "HTTP " .. tostring(code or res.StatusMessage)
	end
	return true, res.Body
end

-- Чтение подписок БЕЗ токена: публичный Gist через game:HttpGet (raw, резерв - публичный API GitHub) -> variablex_users.json в cloud.users
cloud.gistUser = "VariableUp" -- владелец Gist (поменяйте, если Gist лежит под другим аккаунтом)
cloud.fetch = function()
	local content
	local okR, raw = pcall(function()
		return game:HttpGet("https://gist.githubusercontent.com/" .. cloud.gistUser .. "/" .. GIST_ID .. "/raw/" .. cloud.file .. "?t=" .. os.time())
	end)
	if okR and type(raw) == "string" and string.find(raw, "^%s*[{%[]") then
		content = raw
	else
		local okA, body = pcall(function()
			return game:HttpGet("https://api.github.com/gists/" .. GIST_ID)
		end)
		if not okA then
			return false, tostring(body)
		end
		local okJ, data = pcall(HttpService.JSONDecode, HttpService, body)
		if not okJ or type(data) ~= "table" or type(data.files) ~= "table" then
			return false, "bad gist response"
		end
		local f = data.files[cloud.file]
		if type(f) ~= "table" then
			return false, "file " .. cloud.file .. " not found in gist"
		end
		content = f.content
	end
	if type(content) ~= "string" or string.match(content, "^%s*$") then
		content = "{}"
	end
	local okU, users = pcall(HttpService.JSONDecode, HttpService, content)
	if not okU or type(users) ~= "table" then
		return false, "bad users json"
	end
	local clean = {}
	for k, v in pairs(users) do
		if type(k) == "string" and (v == "Private" or v == "Owner") then
			clean[string.lower(k)] = v
		end
	end
	cloud.users = clean
	return true
end

-- Роль игрока: Owner (локальный список имеет приоритет, работает даже без ответа GitHub) > Private > Free
cloud.resolve = function(nameLower)
	if OWNER_USERS[nameLower] then
		return "Owner"
	end
	local v = cloud.users[nameLower]
	if v == "Owner" or v == "Private" then
		return v
	end
	-- Private также выдаётся по UserId или по HWID из списка Gist (Owner только по нику)
	if cloud.users[tostring(lp.UserId)] == "Private" then
		return "Private"
	end
	if cloud.CurrentHWID ~= "Unavailable" and cloud.users[string.lower(cloud.CurrentHWID)] == "Private" then
		return "Private"
	end
	return "Free"
end

local CurrentPlan = "Free"
do
	local okCall, ok, err = pcall(cloud.fetch)
	if not okCall then
		ok, err = false, tostring(ok)
	end
	cloud.ok, cloud.err = ok and true or false, err
	CurrentPlan = cloud.resolve(string.lower(lp.Name))
	if CurrentPlan ~= "Owner" then
		cloud.users = {} -- база пользователей нужна только владельцу: у остальных в памяти она не хранится
	end
end
local listeningForKey = false -- true, пока кнопка-биндер ждёт новую клавишу
local setListening -- функция биндера, задаётся в карточке General
local SHOW_PLACEHOLDERS = false -- серые заглушки внутри карточек (true вернёт их, если передать phLayout в createCard)

-- Меню слева. Второй элемент - имя иконки (layout-dashboard, bar-chart, crosshair, users, globe, sliders, settings, palette, folder).
local NAV = {
	{ title = "Overview", items = {
		{ "Dashboard", "layout-dashboard" },
		{ "Analytics", "bar-chart" },
	} },
	{ title = "Features", items = {
		{ "Targets", "crosshair" },
		{ "Players", "users" },
		{ "World", "globe" },
		{ "More", "sliders" },
	} },
	{ title = "Settings", items = {
		{ "General", "settings" },
		{ "Themes", "palette" },
		{ "Effects", "sparkles" },
	} },
}
-- Owner Panel: пункт меню виден ТОЛЬКО владельцу (CurrentPlan == "Owner")
-- VIP-вкладка стоит САМОЙ ПЕРВОЙ, выше Dashboard: Owner -> "Owner Panel", Private -> "Private Panel", Free -> вкладки нет вообще
if CurrentPlan == "Owner" then
	table.insert(NAV, 1, { title = "Owner", noTitle = true, items = { { "Owner Panel", "owner-crown" } } })
end
-- Private Panel виден ВСЕМ (у Free внутри экран блокировки): у Owner сразу под Owner Panel, у остальных - первым
table.insert(NAV, (CurrentPlan == "Owner") and 2 or 1, { title = "Private", noTitle = true, items = { { "Private Panel", "owner-crown" } } })
local DEFAULT_PAGE = "Dashboard"
local TABS = { "Tab 1", "Tab 2", "Tab 3" }

----------------------------------------------------------------------
-- ЦВЕТА
----------------------------------------------------------------------
local THEMES = {
	sakura = {
		name = "Sakura Neon",
		bg = Color3.fromHex("#110D13"),
		panel = Color3.fromHex("#19131C"),
		accent = Color3.fromHex("#FF7EB6"),
		base = Color3.fromRGB(52, 38, 48), -- неактивная часть анимированной рамки
		activeText = Color3.fromHex("#FDF2F8"),
	},
	carbon = {
		name = "Carbon Noir",
		bg = Color3.fromRGB(0, 0, 0), -- #000000
		panel = Color3.fromRGB(0, 0, 0), -- #000000
		accent = Color3.fromRGB(255, 255, 255), -- #ffffff
		base = Color3.fromRGB(48, 48, 52), -- неактивная часть анимированной рамки
		activeText = Color3.fromRGB(255, 255, 255), -- текст активных вкладок
	},
	emerald = {
		name = "Emerald Jade",
		bg = Color3.fromHex("#0B110F"),
		panel = Color3.fromHex("#121B18"),
		accent = Color3.fromHex("#10B981"),
		base = Color3.fromRGB(34, 50, 44),
		activeText = Color3.fromHex("#ECFDF5"),
	},
	arctic = {
		name = "Arctic Cyan",
		bg = Color3.fromHex("#0A1116"),
		panel = Color3.fromHex("#111B22"),
		accent = Color3.fromHex("#00E5FF"),
		base = Color3.fromRGB(32, 48, 56),
		activeText = Color3.fromHex("#ECFEFF"),
	},
	amethyst = {
		name = "Royal Amethyst",
		bg = Color3.fromHex("#110D17"),
		panel = Color3.fromHex("#1A1424"),
		accent = Color3.fromHex("#A855F7"),
		base = Color3.fromRGB(44, 36, 60),
		activeText = Color3.fromHex("#FAF5FF"),
	},
}
local DEFAULT_THEME = "sakura"
local THEME_ROLES = { "bg", "panel", "accent", "base", "activeText" }
local EDITABLE_ROLES = { "accent", "bg", "panel", "activeText" } -- эти 4 редактируются в ColorPicker
local ROLE_TITLES = { accent = "ACCENT COLOR", bg = "WINDOW COLOR", panel = "CARDS COLOR", activeText = "TEXT COLOR" }

-- live = текущие (в том числе промежуточные при переходе) цвета темы
local live = { chromaOn = false } -- chromaOn: зеркало fx.chroma.on для кода, объявленного раньше fx
for _, r in ipairs(THEME_ROLES) do
	live[r] = THEMES[DEFAULT_THEME][r]
end

-- Всё, что перекрашивается темой: bind(объект, "Свойство", "роль")
local themeBinds = {} -- { inst, prop, role }
local themeSteps = {} -- функции, которые вызываются на каждом шаге перехода
local themeListeners = {} -- функции(key), вызываются при смене темы
local function bind(inst, prop, role)
	table.insert(themeBinds, { inst, prop, role })
	return inst
end

local C = {
	bg = live.bg,
	panel = live.panel,
	text = Color3.fromRGB(236, 238, 243),
	muted = Color3.fromRGB(122, 126, 140),
	dim = Color3.fromRGB(91, 95, 108),
	accent = live.accent,
	white = Color3.new(1, 1, 1),
}

-- Шрифты (FontFace). Если указан ID семейства - берётся Font.fromId(ID, вес),
-- иначе встроенное семейство: Gotham (стиль Fluent) для интерфейса, Roboto Mono для цифр.
-- Чтобы взять облачный шрифт (например Gotham по ID или JetBrains Mono), впишите проверенный ID семейства сюда:
local FONT_UI_ID = nil -- например 12345678901
local FONT_MONO_ID = nil -- например 12345678901

local function mkFont(id, fallbackEnum, weight)
	if id then
		return Font.fromId(id, weight)
	end
	return Font.new(Font.fromEnum(fallbackEnum).Family, weight)
end

local F_MED = mkFont(FONT_UI_ID, Enum.Font.Gotham, Enum.FontWeight.Medium) -- GothamMedium: неактивное меню, подвкладки, настройки, кнопки, Watermark
local F_SEMI = mkFont(FONT_UI_ID, Enum.Font.Gotham, Enum.FontWeight.SemiBold) -- GothamSemibold: шапка, активная подвкладка
local F_BOLD = mkFont(FONT_UI_ID, Enum.Font.Gotham, Enum.FontWeight.Bold) -- GothamBold: логотип, заголовки карточек и категорий, активный пункт меню
local F_MONO = mkFont(FONT_MONO_ID, Enum.Font.RobotoMono, Enum.FontWeight.Medium) -- HEX, клавиша, поля ввода, лог лоадера

-- Числовые показатели (время, FPS, Ping, Player Count, Place ID, User ID, слайдеры, проценты, Watermark): Montserrat Black.
-- NUM.fmt(text) делает RichText: цифры ярко-белые, единицы измерения (FPS, ms, %, m, s, /, players, ping) в цвет Accent темы
-- (на белой теме - серебристые 215,220,230). Обновляемые метки задаются через NUM.set(метка, текст).
-- Метка должна иметь RichText = true и FontFace = NUM.font.
local NUM = {
	font = Font.fromEnum(Enum.Font.MontserratBlack),
	digit = Color3.new(1, 1, 1),
	unit = Color3.fromRGB(140, 145, 162),
}
NUM.rgb = function(c)
	return string.format("rgb(%d,%d,%d)", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end
NUM.esc = function(t)
	return (tostring(t):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end
NUM.num = function(t) -- ярко-белый фрагмент
	return '<font color="' .. NUM.rgb(NUM.digit) .. '">' .. NUM.esc(t) .. "</font>"
end
NUM.unitColor = function() -- единицы измерения: Accent текущей темы; на белом/слишком тёмном Accent - светло-серебристый
	local a = live.accent
	if live.chromaOn then
		return a -- Chroma Mode: всегда текущий радужный цвет (серебристая подмена на ярких оттенках давала белые вспышки)
	end
	local lum = 0.299 * a.R + 0.587 * a.G + 0.114 * a.B
	if lum > 0.88 or lum < 0.25 then
		return Color3.fromRGB(215, 220, 230)
	end
	return a
end
NUM.suffix = function(t) -- единица измерения (fps, ping, ms, %, M, S ...): того же размера, что и цифры, цвет Accent
	return '<font color="' .. NUM.rgb(NUM.unitColor()) .. '">' .. NUM.esc(t) .. "</font>"
end
-- Между числом и единицей всегда есть пробел: "4%" -> "4 %", "120fps" -> "120 fps".
-- Единицы времени (h / m / s) пишутся заглавными: "02m 49s" -> "02 M 49 S". Размер шрифта единиц не уменьшается.
NUM.fmt = function(text)
	text = tostring(text)
	local out, pos, afterNum = {}, 1, false
	while pos <= #text do
		local a, b = string.find(text, "%-?%d[%d%.,]*", pos)
		local piece = string.sub(text, pos, a and a - 1 or #text)
		if piece ~= "" then
			if afterNum and string.find(piece, "^[%a%%]") then
				piece = " " .. piece -- воздух между цифрой и единицей
			end
			if string.find(piece, "^%s*[hmsHMS]%s*$") then
				piece = string.upper(piece) -- время: M / S / H
			end
			table.insert(out, NUM.suffix(piece))
		end
		if not a then
			break
		end
		table.insert(out, NUM.num(string.sub(text, a, b)))
		afterNum = true
		pos = b + 1
	end
	return table.concat(out)
end
-- Метки, подписи которых перекрашиваются вместе с темой (единицы измерения следуют за Accent)
-- ВАЖНО: ключи СИЛЬНЫЕ. Со слабыми ключами (__mode = "k") Lua-обёртка метки без локальной ссылки (User ID, Place ID и др.,
-- созданные прямо в NUM.track(new(...))) уничтожалась сборщиком мусора, запись пропадала и метка переставала перекрашиваться.
NUM.labels = {}
NUM.last = ""
NUM.render = function(l, e)
	l.Text = e.plain and NUM.num(e.raw) or NUM.fmt(e.raw)
end
NUM.set = function(l, raw, plain) -- plain = true: весь текст белый (например "Unlimited")
	local e = { raw = raw, plain = plain }
	NUM.labels[l] = e
	NUM.render(l, e)
end
NUM.track = function(l, raw) -- статичная метка, уже созданная с Text = NUM.fmt(raw)
	NUM.labels[l] = { raw = raw }
	return l
end
table.insert(themeSteps, function()
	local key = NUM.rgb(NUM.unitColor())
	if key == NUM.last then
		return
	end
	NUM.last = key
	for l, e in pairs(NUM.labels) do
		if l.Parent then
			NUM.render(l, e)
		else
			NUM.labels[l] = nil -- метку уничтожили: запись больше не нужна
		end
	end
end)

-- Размер текста в пикселях (GetTextSize не работает с FontFace, поэтому GetTextBoundsAsync).
-- width - ширина для переноса; при ошибке возвращается грубая оценка.
local function measure(text, size, fontFace, width)
	local ok, v = pcall(function()
		local p = Instance.new("GetTextBoundsParams")
		p.Text = text
		p.Font = fontFace
		p.Size = size
		p.Width = width or 10000
		return TextService:GetTextBoundsAsync(p)
	end)
	if ok and typeof(v) == "Vector2" then
		return v
	end
	local w = #text * size * 0.55
	local lines = width and math.max(1, math.ceil(w / width)) or 1
	return Vector2.new(math.min(w, width or w), lines * size * 1.2)
end

----------------------------------------------------------------------
-- ХЕЛПЕРЫ
----------------------------------------------------------------------
local function new(class, props, parent)
	local inst = Instance.new(class)
	for k, v in pairs(props) do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local function corner(inst, r)
	return new("UICorner", { CornerRadius = UDim.new(0, r) }, inst)
end

local function stroke(inst, color, thickness, transparency)
	return new("UIStroke", {
		Color = color,
		Thickness = thickness or 1,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, inst)
end

local function tween(inst, props, t, style)
	local tw = TweenService:Create(
		inst,
		TweenInfo.new(t or 0.18, style or Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
		props
	)
	tw:Play()
	return tw
end

local function seq(...)
	local pts = {}
	for _, p in ipairs({ ... }) do
		table.insert(pts, NumberSequenceKeypoint.new(p[1], p[2]))
	end
	return NumberSequence.new(pts)
end

local order = 0
local function nx()
	order += 1
	return order
end

local function isPointer(i)
	return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch
end
local function isMove(i)
	return i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch
end

-- Тонкая светящаяся линия по верхнему краю + мягкое свечение под ней
local function glowTop(parent, lineWidth)
	lineWidth = lineWidth or 0.8
	local layers = { { 18, 0.95 }, { 9, 0.9 }, { 4, 0.8 } }
	for _, l in ipairs(layers) do
		local f = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 0),
			Size = UDim2.new(lineWidth, 0, 0, l[1]),
			BackgroundColor3 = C.accent,
			BackgroundTransparency = 1, -- видимость только через UIGradient ниже, без плотного фона под ним
			BorderSizePixel = 0,
		}, parent)
		bind(f, "BackgroundColor3", "accent")
		new("UIGradient", { Transparency = seq({ 0, 1 }, { 0.5, l[2] }, { 1, 1 }) }, f)
	end
	local line = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 0),
		Size = UDim2.new(lineWidth, 0, 0, 1),
		BackgroundColor3 = C.accent,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, parent)
	bind(line, "BackgroundColor3", "accent")
	new("UIGradient", { Transparency = seq({ 0, 1 }, { 0.5, 0 }, { 1, 1 }) }, line)
end

-- Анимированная обводка: яркий акцентный участок бежит по контуру. Все градиенты крутятся одним циклом.
-- fx - общее состояние визуальных эффектов меню (Settings > Effects). Поля заполняются в разделе EFFECTS:
--   period - секунд на полный оборот градиента (больше = медленнее и спокойнее)
--   animBorder - переливается ли неоновая рамка; openAnim - анимация открытия/закрытия окна
--   onOpen(v) / reset() / applyBorder() - хуки, которые задаёт раздел EFFECTS
--   dropdown / toggle - виджеты из раздела WORLD, которые переиспользуются в карточках Effects
local fx = { period = 8, animBorder = true, openAnim = true, locked = true, animOverride = setmetatable({}, { __mode = "k" }) } -- locked: меню закрыто, пока не пройден Key System

-- ======== DISCORD WEBHOOK (Variable Bot) ========
-- POST через функцию HTTP-запроса экзекьютора. Возвращает true или false + причина. Всё в pcall: ошибка сети не ломает меню.
fx.postWebhook = function(embed)
	if WEBHOOK_URL == "" then
		return true -- вебхук не задан (публичная сборка): запрос не отправляется, ошибок нет
	end
	local req = request or http_request or (syn and syn.request) or (fluxus and fluxus.request)
	if not req then
		return false, "HTTP requests are not supported by this executor"
	end
	local ok, res = pcall(function()
		return req({
			Url = WEBHOOK_URL,
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json" },
			Body = HttpService:JSONEncode({
				username = "Variable Bot",
				allowed_mentions = { parse = {} }, -- текст игрока не может пинговать @everyone / роли
				embeds = { embed },
			}),
		})
	end)
	if not ok then
		return false, tostring(res)
	end
	if type(res) == "table" and type(res.StatusCode) == "number" and (res.StatusCode < 200 or res.StatusCode >= 300) then
		return false, "HTTP " .. tostring(res.StatusCode)
	end
	return true
end

-- "Name (@user) | ID: 123" со ссылкой на профиль Roblox
fx.playerField = function()
	return "[" .. lp.DisplayName .. " (@" .. lp.Name .. ")](https://www.roblox.com/users/" .. lp.UserId .. "/profile) | ID: " .. lp.UserId
end

fx.gameField = function()
	local ok, name = pcall(function()
		return MarketplaceService:GetProductInfo(game.PlaceId).Name
	end)
	return ((ok and type(name) == "string" and name ~= "") and name or "Unknown place") .. " (" .. game.PlaceId .. ")"
end

-- Лог запуска: один раз за сессию, в фоне (меню не ждёт ответа сервера)
fx.logLaunch = function()
	if fx.launchLogged then
		return
	end
	fx.launchLogged = true
	spawnT(function()
		fx.postWebhook({
			title = "Variable X \u{2022} Script Executed",
			color = 1052688,
			fields = {
				{ name = "Player", value = fx.playerField(), inline = false },
				{ name = "Plan", value = CurrentPlan, inline = true },
				{ name = "Game", value = fx.gameField(), inline = false },
				{ name = "Server JobId", value = "`" .. tostring(game.JobId) .. "`", inline = false },
				{ name = "Time", value = os.date("%Y-%m-%d %H:%M:%S"), inline = false },
			},
		})
	end)
end
local animGradients = {}
-- Chroma / Rainbow Mode (Settings > Themes): пока on = true, Accent перекрывает цикл HSV (см. stepTheme и раздел CHROMA).
-- ui - виджеты карточек тем, listeners - функции, которые вызываются при включении/выключении режима.
fx.chroma = { on = false, hue = 0, speed = 0.5, color = Color3.fromHSV(0, 0.8, 1), ui = {}, listeners = {} }
-- ActiveAccent: ЕДИНЫЙ источник текущего Accent. Chroma выкл. - цвет темы/колорпикера, Chroma вкл. - Color3.fromHSV(hue, 0.8, 1).
-- Обновляется только в stepTheme; Watermark, тумблеры и NUM-метки читают его отсюда.
fx.ActiveAccent = live.accent
-- Внешние обводки, которые надо гасить первыми при закрытии (UIStroke не следует за GroupTransparency CanvasGroup и
-- иначе остаётся на экране белым контуром). group: "window" (окно и его карточки) / "wm" (Watermark).
-- Запись: { stroke, base = исходная прозрачность, tw = текущий твин }
local strokeGroups = { window = {}, wm = {} }
local function registerStroke(group, s, base)
	table.insert(strokeGroups[group], { stroke = s, base = base or 0 })
end
-- hide = true: прозрачность до 1 за dur секунд (0 / nil = мгновенно); hide = false: вернуть исходную прозрачность
local function fadeStrokes(group, hide, dur)
	for _, e in ipairs(strokeGroups[group]) do
		if e.tw then
			e.tw:Cancel()
			e.tw = nil
		end
		local target = hide and 1 or e.base
		if dur and dur > 0 then
			e.tw = TweenService:Create(
				e.stroke,
				TweenInfo.new(dur, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
				{ Transparency = target }
			)
			e.tw:Play()
		else
			e.stroke.Transparency = target
		end
	end
end
-- ColorSequence не твинится TweenService, поэтому градиент пересобирается из live-цветов на каждом шаге перехода темы
local function strokeSeq()
	local base, accent = live.base, live.accent
	if not fx.animBorder then
		return ColorSequence.new(accent) -- статичная рамка: сплошной цвет Accent
	end
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, base),
		ColorSequenceKeypoint.new(0.3, base),
		ColorSequenceKeypoint.new(0.5, accent),
		ColorSequenceKeypoint.new(0.7, base),
		ColorSequenceKeypoint.new(1, base),
	})
end

local function animatedStroke(inst, thickness, group)
	local s = new("UIStroke", {
		Color = C.white,
		Thickness = thickness or 1.5,
		Transparency = 0,
		-- Contextual вместо Border: Border может вылезать за скругление UICorner на CanvasGroup -
		-- отсюда был красноватый "выступ" на верхнем крае карточки, когда бегущий акцент попадал в угол
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	}, inst)
	local g = new("UIGradient", { Color = strokeSeq() }, s)
	table.insert(animGradients, g)
	registerStroke(group or "window", s, 0)
	return s
end

connect(RunService.RenderStepped, function()
	if not fx.animBorder then
		return
	end
	local rot = (os.clock() * 360 / fx.period) % 360
	for _, g in ipairs(animGradients) do
		g.Rotation = rot
	end
end)

local function divider(parent, props)
	props.BackgroundColor3 = C.white
	props.BackgroundTransparency = 0.94
	props.BorderSizePixel = 0
	return new("Frame", props, parent)
end

-- Иконки в стиле Lucide. Рисуются из Frame в сетке 24x24 (масштабируются под любой размер) и красятся одним цветом.
-- Для иконок сайдбара, шапки и кнопки Unload используются PNG Lucide из ICON_IMAGES (ImageLabel 16x16, ScaleType Fit),
-- и красятся через ImageColor3 (icon.set / icon.fade при смене вкладок, темы и ховере). Запись со спрайтом:
--   ["settings"] = { id = "rbxassetid://123456", offset = Vector2.new(0, 0), size = Vector2.new(48, 48) }
local ICON_IMAGES = {
	["layout-dashboard"] = { id = "rbxassetid://10723424646" }, -- Dashboard
	["bar-chart"] = { id = "rbxassetid://10709770317" }, -- Analytics
	["crosshair"] = { id = "rbxassetid://10709818534" }, -- Targets
	["users"] = { id = "rbxassetid://7743876054" }, -- Players
	["globe"] = { id = "rbxassetid://7733954760" }, -- World
	["sliders"] = { id = "rbxassetid://7743878358" }, -- More
	["settings"] = { id = "rbxassetid://7734053495" }, -- General
	["palette"] = { id = "rbxassetid://7733666258" }, -- Themes
	["sparkles"] = { id = "rbxassetid://10734966248" }, -- Effects (Lucide sparkles)
	["log-out"] = { id = "rbxassetid://10723434906" }, -- Unload
	["refresh"] = { id = "rbxassetid://7734051052", px = 15 }, -- Rejoin (refresh-cw)
	["owner-crown"] = { id = "rbxassetid://10709818626", px = 16 }, -- Owner Panel (корона Lucide, 16x16)
	-- Owner Panel (проверенные Lucide-иконки; размер под конкретное место уточняется в самом блоке)
	["op-cloud"] = { id = "rbxassetid://10709806740", px = 14 }, -- cloud
	["op-search"] = { id = "rbxassetid://10734943674", px = 15 }, -- search
	["op-user-plus"] = { id = "rbxassetid://10747372702", px = 16 }, -- user-plus
	["op-user-x"] = { id = "rbxassetid://10747372992", px = 16 }, -- user-x
	["op-refresh"] = { id = "rbxassetid://10734933222", px = 14 }, -- refresh-cw
	["op-users"] = { id = "rbxassetid://10747375274", px = 16 }, -- users
	["op-users-empty"] = { id = "rbxassetid://10747373426", px = 28 }, -- users (пустое состояние)
	["op-x"] = { id = "rbxassetid://10747384394", px = 12 }, -- x
	["op-shield"] = { id = "rbxassetid://10734951847", px = 16 }, -- shield (HWID License)
}

local function drawIcon(holder, kind, size, color)
	local parts = {} -- { инстанс, свойство цвета }

	local img = ICON_IMAGES[kind]
	if img and img.id and img.id ~= "" then
		local il = new("ImageLabel", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(img.px or 16, img.px or 16),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScaleType = Enum.ScaleType.Fit,
			Image = img.id,
			ImageColor3 = color,
		}, holder)
		if img.offset then
			il.ImageRectOffset = img.offset
			il.ImageRectSize = img.size or Vector2.zero
		end
		table.insert(parts, { il, "ImageColor3" })
		return parts
	end

	local u = size / 24 -- пикселей в одной единице сетки
	local sw = math.max(1, 1.75 * u) -- толщина линий

	local function add(inst, prop)
		table.insert(parts, { inst, prop })
	end
	-- заливка (x, y, w, h, радиус - всё в единицах сетки)
	local function fillRect(x, y, w, h, r)
		local f = new("Frame", {
			Position = UDim2.fromOffset(x * u, y * u),
			Size = UDim2.fromOffset(w * u, h * u),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
		}, holder)
		if r and r > 0 then
			corner(f, r * u)
		end
		add(f, "BackgroundColor3")
		return f
	end
	local function dot(cx, cy, d)
		fillRect(cx - d / 2, cy - d / 2, d, d, d / 2)
	end
	-- контур: границу рисует UIStroke снаружи рамки, поэтому сама рамка уменьшена на толщину линии
	local function ringRect(x, y, w, h, r)
		local f = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset((x + w / 2) * u, (y + h / 2) * u),
			Size = UDim2.fromOffset(math.max(w * u - 2 * sw, 1), math.max(h * u - 2 * sw, 1)),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, holder)
		corner(f, math.max(r * u - sw, 0))
		add(stroke(f, color, sw), "Color")
		return f
	end
	local function ringCircle(cx, cy, d)
		ringRect(cx - d / 2, cy - d / 2, d, d, d / 2)
	end
	-- заливка, центрированная по (cx, cy) через AnchorPoint 0.5, без поворота (единицы сетки)
	local function rectC(cx, cy, w, h, r)
		local f = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = (cx == 12 and cy == 12) and UDim2.fromScale(0.5, 0.5) or UDim2.fromOffset(cx * u, cy * u),
			Size = UDim2.fromOffset(w * u, h * u),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
		}, holder)
		if r and r > 0 then
			corner(f, r * u)
		end
		add(f, "BackgroundColor3")
		return f
	end
	local tw = sw / u -- толщина линии в единицах сетки
	-- отрезок со скруглёнными концами. Горизонтальные и вертикальные рисуются БЕЗ поворота,
	-- поворачиваются только диагональные
	local function line(x1, y1, x2, y2)
		local ax, ay, bx, by = x1 * u, y1 * u, x2 * u, y2 * u
		local dx, dy = bx - ax, by - ay
		local len = math.sqrt(dx * dx + dy * dy)
		local w, h, rot = len + sw, sw, 0
		if math.abs(dx) < 1e-6 then
			w, h = sw, len + sw
		elseif math.abs(dy) >= 1e-6 then
			rot = math.deg(math.atan2(dy, dx))
		end
		local f = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset((ax + bx) / 2, (ay + by) / 2),
			Size = UDim2.fromOffset(w, h),
			Rotation = rot,
			BackgroundColor3 = color,
			BorderSizePixel = 0,
		}, holder)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, f)
		add(f, "BackgroundColor3")
	end

	if kind == "layout-dashboard" then
		ringRect(2.5, 2.5, 8, 10, 2)
		ringRect(13.5, 2.5, 8, 6, 2)
		ringRect(13.5, 11.5, 8, 10, 2)
		ringRect(2.5, 15.5, 8, 6, 2)
	elseif kind == "bar-chart" then
		-- 3 столбика шириной 3, высотой 8 / 16 / 11, общая нижняя линия y = 20
		rectC(6, 20 - 8 / 2, 3, 8, 1)
		rectC(12, 20 - 16 / 2, 3, 16, 1)
		rectC(18, 20 - 11 / 2, 3, 11, 1)
	elseif kind == "crosshair" then
		ringCircle(12, 12, 16) -- кольцо строго по центру
		rectC(12, 4.5, tw, 5) -- риска сверху
		rectC(12, 19.5, tw, 5) -- снизу
		rectC(4.5, 12, 5, tw) -- слева
		rectC(19.5, 12, 5, tw) -- справа
		rectC(12, 12, 2, 2, 1) -- точка 2x2 в центре
	elseif kind == "users" then
		ringCircle(9, 7.5, 8) -- голова основного человека
		ringRect(2, 14.5, 14, 13, 6) -- его плечи (низ обрезается рамкой иконки)
		ringCircle(18, 8.5, 5) -- голова второго, чуть меньше и правее
		ringRect(17, 15.5, 6, 12, 3) -- его плечи, не заходят на первого
	elseif kind == "globe" then
		ringCircle(12, 12, 20) -- внешний круг
		ringRect(8, 2, 8, 20, 100) -- вертикальный овал-меридиан по центру (радиус больше половины = полная капсула)
		rectC(12, 12, 18, tw) -- экватор строго посередине
	elseif kind == "sliders" then
		for _, row in ipairs({ { 5, 15 }, { 12, 8 }, { 19, 17 } }) do
			line(2.5, row[1], 21.5, row[1])
			dot(row[2], row[1], 6)
		end
	elseif kind == "settings" then
		ringCircle(12, 12, 13)
		ringCircle(12, 12, 5.5)
		for i = 0, 7 do -- 8 зубцов шестерёнки
			local ang = i * 45
			local rad = math.rad(ang)
			local tooth = new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset((12 + 9 * math.cos(rad)) * u, (12 + 9 * math.sin(rad)) * u),
				Size = UDim2.fromOffset(4.4 * u, 3.4 * u),
				Rotation = ang,
				BackgroundColor3 = color,
				BorderSizePixel = 0,
			}, holder)
			corner(tooth, 0.8 * u)
			add(tooth, "BackgroundColor3")
		end
	elseif kind == "palette" then
		ringCircle(12, 12, 20)
		dot(7.5, 12.5, 2.8)
		dot(9.5, 7.5, 2.8)
		dot(14.5, 7.2, 2.8)
		dot(17, 12, 2.8)
	elseif kind == "folder" then
		ringRect(2.5, 6.5, 19, 14, 2.5)
		fillRect(2.5, 3.5, 8, 4.5, 1.5)
	elseif kind == "sparkles" then
		-- большая искра слева (плюс + ромб в центре), две маленькие справа
		line(10, 5.5, 10, 20.5)
		line(2.5, 13, 17.5, 13)
		rectC(10, 13, 6, 6, 1).Rotation = 45
		line(19, 2.5, 19, 7.5)
		line(16.5, 5, 21.5, 5)
		line(19, 16, 19, 20)
		line(17, 18, 21, 18)
	elseif kind == "x" then
		line(6, 6, 18, 18)
		line(18, 6, 6, 18)
	elseif kind == "send" then -- бумажный самолётик
		line(22, 2, 11, 13)
		line(22, 2, 15, 22)
		line(15, 22, 11, 13)
		line(11, 13, 2, 9)
		line(2, 9, 22, 2)
	elseif kind == "log-out" then
		line(4.5, 4, 4.5, 20)
		line(4.5, 4, 10.5, 4)
		line(4.5, 20, 10.5, 20)
		line(10, 12, 20.5, 12)
		line(15.5, 7.5, 20.5, 12)
		line(15.5, 16.5, 20.5, 12)
	else -- неизвестное имя: нейтральная рамка
		ringRect(5, 5, 14, 14, 3)
	end
	return parts
end

-- Иконка-контейнер: setKind(имя, цвет) рисует нужную иконку, set(цвет) красит мгновенно, fade(цвет) - плавно (TweenService)
local function makeIcon(parent, size)
	local holder = new("Frame", {
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
	}, parent)
	local obj = { holder = holder, kind = nil, color = C.muted, parts = {} }

	function obj.set(color)
		obj.color = color
		for _, p in ipairs(obj.parts) do
			p[1][p[2]] = color
		end
	end
	function obj.fade(color)
		obj.color = color
		for _, p in ipairs(obj.parts) do
			tween(p[1], { [p[2]] = color }, 0.22)
		end
	end
	function obj.setKind(kind, color)
		obj.color = color or obj.color
		if obj.kind ~= kind then
			holder:ClearAllChildren()
			obj.kind = kind
			obj.parts = drawIcon(holder, kind, size, obj.color)
		else
			obj.set(obj.color)
		end
	end
	return obj
end

----------------------------------------------------------------------
-- ОКНО
----------------------------------------------------------------------
local gui = new("ScreenGui", {
	Name = "VariableX",
	ResetOnSpawn = false,
	DisplayOrder = 60,
	IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, lp:WaitForChild("PlayerGui"))

----------------------------------------------------------------------
-- ЗВУКИ ИНТЕРФЕЙСА (UI Sounds): один тактильный клик, разные громкость и тональность для разных действий.
-- Единственный объект Sound лежит в SoundService (не в 3D-пространстве, слышно всегда) и удаляется в unload()
-- через sfx.destroy(). Переключатель "UI Sounds" (Settings > General) = sfx.enabled.
--   tab      - вкладки и подвкладки
--   toggle   - тумблеры (ON = выше и быстрее, OFF = ниже и медленнее; скорость задаёт sfx.toggle)
--   button   - обычные кнопки; dropdown - открытие списка и выбор пункта
--   notify   - появление уведомлений и верный ключ в Key System
--   error    - неверный ключ (тот же клик, но ниже по тону)
-- Перед каждым :Play() звук перематывается на 0, поэтому при быстрых кликах он не обрывается на середине.
----------------------------------------------------------------------
local sfx = { enabled = true, dead = false, sound = nil, defs = {} }
sfx.SOUND_ID = "rbxassetid://6895079853"
sfx.TOGGLE_ON, sfx.TOGGLE_OFF = 1.25, 0.9 -- PlaybackSpeed тумблера во включённом / выключенном состоянии
sfx.defs = {
	tab = { vol = 0.5, speed = 1.0 },
	toggle = { vol = 0.45, speed = 1.0 }, -- скорость подменяется в sfx.toggle
	button = { vol = 0.45, speed = 1.1 },
	dropdown = { vol = 0.45, speed = 1.1 },
	notify = { vol = 0.55, speed = 1.35 },
	error = { vol = 0.5, speed = 0.8 },
}
sfx.sound = new("Sound", {
	Name = "VariableX_UiClick",
	SoundId = sfx.SOUND_ID,
	Volume = 0.5,
	PlaybackSpeed = 1,
}, SoundService)
-- диагностика: если звук не загрузился (ID удалён или недоступен), через 6 сек в консоль пишется предупреждение
spawnT(function()
	task.wait(6)
	local s = sfx.sound
	if s and s.Parent and not s.IsLoaded then
		warn("[VariableX] UI click sound did not load: " .. sfx.SOUND_ID)
	end
end)
-- name - ключ из sfx.defs; speed - необязательная скорость вместо стандартной (для тумблеров)
function sfx.play(name, speed)
	if sfx.dead or not sfx.enabled then
		return
	end
	local s, d = sfx.sound, sfx.defs[name]
	if not s or not s.Parent or not d then
		return
	end
	s.Volume = d.vol
	s.PlaybackSpeed = speed or d.speed
	s.TimePosition = 0 -- быстрый повторный клик: начинаем звук заново, а не обрываем
	s:Play()
end
-- звук тумблера: ON = 1.25, OFF = 0.9
function sfx.toggle(on)
	sfx.play("toggle", on and sfx.TOGGLE_ON or sfx.TOGGLE_OFF)
end
-- полное удаление звукового объекта (Unload)
function sfx.destroy()
	sfx.dead = true
	local s = sfx.sound
	sfx.sound = nil
	if s then
		pcall(function()
			s:Stop()
			s:Destroy()
		end)
	end
end

-- ======== КНОПКИ ДЕЙСТВИЙ (стиль Grant Private / Revoke Access) ========
-- Хранится в fx (а не в локальных переменных): у главного чанка почти исчерпан лимит локальных.
-- Палитры: bg/bgHover/bgPress - заливка, line/lineHover - обводка и верхнее свечение, fg/fgHover - текст и иконка.
fx.ACTION_PAL = {
	green = { -- Rejoin / Rejoin Server (как Grant Private)
		bg = Color3.fromRGB(16, 38, 29), bgHover = Color3.fromRGB(22, 56, 41), bgPress = Color3.fromRGB(19, 46, 34),
		line = Color3.fromRGB(52, 211, 153), lineT = 0.55, lineHover = Color3.fromRGB(90, 240, 185),
		fg = Color3.fromRGB(52, 211, 153), fgHover = Color3.fromRGB(150, 245, 210),
	},
	red = { -- Unload и другие опасные кнопки (как Revoke Access)
		bg = Color3.fromRGB(38, 19, 24), bgHover = Color3.fromRGB(58, 26, 34), bgPress = Color3.fromRGB(46, 22, 29),
		line = Color3.fromRGB(200, 60, 75), lineT = 0.45, lineHover = Color3.fromRGB(255, 92, 112),
		fg = Color3.fromRGB(255, 107, 122), fgHover = Color3.fromRGB(255, 160, 170),
	},
	cyan = { -- Server Hop
		bg = Color3.fromRGB(14, 32, 40), bgHover = Color3.fromRGB(20, 46, 58), bgPress = Color3.fromRGB(17, 38, 48),
		line = Color3.fromRGB(56, 189, 248), lineT = 0.55, lineHover = Color3.fromRGB(125, 211, 252),
		fg = Color3.fromRGB(56, 189, 248), fgHover = Color3.fromRGB(165, 225, 252),
	},
}

-- o: text, order, size (UDim2), pal (fx.ACTION_PAL.*), icon (имя иконки или nil), onClick, sound (true - sfx.play("button") перед onClick)
fx.actionButton = function(parent, o)
	local pal = o.pal
	local btn = new("TextButton", {
		Size = o.size,
		BackgroundColor3 = pal.bg,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = o.order,
	}, parent)
	corner(btn, 8)
	local scale = new("UIScale", { Scale = 1 }, btn)

	-- объём: светлее сверху, темнее снизу (оттенок кнопки не меняется)
	new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 176, 176)),
	}, btn)

	-- верхнее внутреннее свечение в цвет кнопки: ~18% сверху, к середине растворяется, внизу прозрачно.
	-- Форма задана градиентом (0 -> 0.5 -> 1), яркость - BackgroundTransparency (его и твиним на hover)
	local GLOW_T, GLOW_T_HOVER = 0.82, 0.66
	local glow = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = pal.line,
		BackgroundTransparency = GLOW_T,
		BorderSizePixel = 0,
		Active = false,
	}, btn)
	corner(glow, 8)
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0 }, { 0.5, 0.5 }, { 1, 1 }) }, glow)

	-- обводка 1px в цвет кнопки: сверху ярче, снизу прозрачнее
	local st = stroke(btn, pal.line, 1, pal.lineT)
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0 }, { 1, 0.6 }) }, st)

	local content = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Active = false }, btn)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 6),
	}, content)
	local icon
	if o.icon then
		icon = makeIcon(content, 16)
		icon.holder.LayoutOrder = 1
		icon.setKind(o.icon, pal.fg)
	end
	local label = new("TextLabel", {
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = o.text,
		FontFace = F_BOLD,
		TextSize = 13,
		TextColor3 = pal.fg,
		LayoutOrder = 2,
	}, content)

	local hovered, pressed = false, false
	local function paint(dur)
		local fg = hovered and pal.fgHover or pal.fg
		tween(btn, { BackgroundColor3 = pressed and pal.bgPress or (hovered and pal.bgHover or pal.bg) }, dur)
		tween(label, { TextColor3 = fg }, dur)
		if icon then
			icon.fade(fg)
		end
		tween(st, { Color = hovered and pal.lineHover or pal.line, Transparency = hovered and 0.1 or pal.lineT }, dur)
		tween(glow, { BackgroundTransparency = hovered and GLOW_T_HOVER or GLOW_T }, dur)
		if pressed then
			tween(scale, { Scale = 0.96 }, 0.08, Enum.EasingStyle.Quad)
		else
			tween(scale, { Scale = hovered and 1.02 or 1 }, 0.2, Enum.EasingStyle.Back)
		end
	end
	connect(btn.MouseEnter, function()
		hovered = true
		paint(0.2)
	end)
	connect(btn.MouseLeave, function()
		hovered, pressed = false, false
		paint(0.2)
	end)
	connect(btn.MouseButton1Down, function()
		pressed = true
		paint(0.08)
	end)
	connect(btn.MouseButton1Up, function()
		pressed = false
		paint(0.12)
	end)
	connect(btn.MouseButton1Click, function()
		-- мягкая вспышка свечения при клике
		glow.BackgroundTransparency = 0.4
		tween(glow, { BackgroundTransparency = hovered and GLOW_T_HOVER or GLOW_T }, 0.3)
		if o.sound then
			sfx.play("button")
		end
		o.onClick()
	end)
	return btn
end

-- ======== ОБЪЁМНЫЕ КНОПКИ С ВЕРХНИМ СВЕЧЕНИЕМ В ЦВЕТ ACCENT (Apply Custom Sky / Reset / Auto) ========
-- o: text, order, size, anchor, position, radius, font, textSize, glowT, glowTHover, lineT, lineB, neutral, sound, onClick
-- neutral = true: в покое серебристый блик и рамка, при наведении плавно переходят в цвет Accent темы.
-- Всё считается из одного значения hover (0..1) и live-цветов, поэтому переход темы и Chroma не конфликтуют с твинами.
fx.glowButton = function(parent, o)
	local glowT, glowTHover = o.glowT or 0.82, o.glowTHover or 0.62
	local lineT, lineB = o.lineT or 0.25, o.lineB or 0.8
	local SILVER, BLACK, WHITE = Color3.fromRGB(205, 210, 222), Color3.new(0, 0, 0), Color3.new(1, 1, 1)
	local radius = o.radius or 8

	local btn = new("TextButton", {
		AnchorPoint = o.anchor or Vector2.zero,
		Position = o.position or UDim2.new(),
		Size = o.size,
		BackgroundColor3 = BLACK,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = o.order or 0,
	}, parent)
	corner(btn, radius)
	-- объём: светлее сверху, темнее снизу
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(WHITE, Color3.fromRGB(176, 176, 176)) }, btn)

	-- верхнее свечение: сверху ~18%, к середине растворяется, внизу прозрачно
	local glow = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = live.accent,
		BackgroundTransparency = glowT,
		BorderSizePixel = 0,
		Active = false,
	}, btn)
	corner(glow, radius)
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0 }, { 0.5, 0.5 }, { 1, 1 }) }, glow)

	-- обводка 1px: итоговая прозрачность сверху lineT, снизу lineB (градиент множится на базовую прозрачность)
	local st = stroke(btn, live.accent, 1, lineT)
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0 }, { 1, 1 - (1 - lineB) / (1 - lineT) }) }, st)

	local label = new("TextLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = o.text,
		FontFace = o.font or F_BOLD,
		TextSize = o.textSize or 13,
		TextColor3 = WHITE,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		Active = false,
	}, btn)

	local hv = new("NumberValue", { Value = 0 }, btn) -- 0 = покой, 1 = hover
	local function render()
		local h, a = hv.Value, live.accent
		local tint = o.neutral and SILVER:Lerp(a, h) or a
		local base = live.panel:Lerp(a, 0.07):Lerp(BLACK, 0.5) -- глубокая тёмная база, подстроенная под карточку
		btn.BackgroundColor3 = base:Lerp(a:Lerp(BLACK, 0.55), h * 0.6)
		glow.BackgroundColor3 = tint
		glow.BackgroundTransparency = glowT + (glowTHover - glowT) * h
		st.Color = tint
		st.Transparency = lineT + (0.05 - lineT) * h
		local lit = a:Lerp(WHITE, 0.7 + 0.2 * h)
		label.TextColor3 = o.neutral and SILVER:Lerp(lit, h) or lit
	end
	render()
	connect(hv.Changed, render)
	table.insert(themeSteps, render) -- смена темы / Chroma

	connect(btn.MouseEnter, function() tween(hv, { Value = 1 }, 0.2) end)
	connect(btn.MouseLeave, function() tween(hv, { Value = 0 }, 0.2) end)
	connect(btn.MouseButton1Click, function()
		if o.sound ~= false then
			sfx.play("button")
		end
		if o.onClick then
			o.onClick()
		end
	end)
	return btn, label
end

-- Обводка поля ввода: 1px, на Focused плавно (0.2s) в цвет Accent, на FocusLost обратно
fx.focusStroke = function(box)
	local st = stroke(box, C.white, 1, 0.9)
	local focused = false
	connect(box.Focused, function()
		focused = true
		tween(st, { Color = live.accent, Transparency = 0.15 }, 0.2)
	end)
	connect(box.FocusLost, function()
		focused = false
		tween(st, { Color = C.white, Transparency = 0.9 }, 0.2)
	end)
	table.insert(themeSteps, function()
		if focused then
			st.Color = live.accent -- пока поле в фокусе, обводка следует за темой
		end
	end)
	return st
end

-- Масштаб появления окна (0.92 -> 1): твиним NumberValue, а UIScale окна считается из него и из подгонки под экран
local popValue = new("NumberValue", { Name = "Pop", Value = 0.92 }, gui)

-- Движок тем: один NumberValue (0 -> 1) твинится через TweenService за 0.3 сек,
-- на каждом шаге все цвета считаются как Lerp(старая тема, новая тема, значение)
local themeMix = new("NumberValue", { Name = "ThemeMix", Value = 1 }, gui)
local themeFrom, themeTo = {}, THEMES[DEFAULT_THEME]
for _, r in ipairs(THEME_ROLES) do
	themeFrom[r] = live[r]
end
local currentThemeKey = DEFAULT_THEME
local themeTween

local function stepTheme(v)
	for _, r in ipairs(THEME_ROLES) do
		live[r] = themeFrom[r]:Lerp(themeTo[r], v)
	end
	if fx.chroma.on then
		live.accent = fx.chroma.color -- Chroma Mode: Accent крутится по кругу HSV, а не берётся из темы
	end
	fx.ActiveAccent = live.accent
	for _, b in ipairs(themeBinds) do
		b[1][b[2]] = live[b[3]]
	end
	local colors = strokeSeq()
	for _, g in ipairs(animGradients) do
		g.Color = (fx.animOverride[g] and fx.animOverride[g]()) or colors
	end
	for _, fn in ipairs(themeSteps) do
		fn()
	end
end
connect(themeMix.Changed, stepTheme)

-- Плавный переход (0.3 сек) от текущих цветов к цветам темы key
local function transitionTo(key)
	for _, r in ipairs(THEME_ROLES) do
		themeFrom[r] = live[r] -- стартуем с текущих цветов, даже если прошлый переход не закончился
	end
	themeTo = THEMES[key]
	if themeTween then
		themeTween:Cancel()
	end
	themeMix.Value = 0
	themeTween = tween(themeMix, { Value = 1 }, 0.3)
end

----------------------------------------------------------------------
-- УВЕДОМЛЕНИЯ (Toast). Контейнер лежит внутри gui и удаляется вместе с ним при Unload.
-- Notify(title, text, duration) - новые карточки появляются снизу и толкают старые вверх.
----------------------------------------------------------------------
local NOTIFY_WIDTH = 300
local NOTIFY_GAP = 10
local NOTIFY_MAX = 5 -- больше одновременно не показываем: самое старое закрывается
local NOTIFY_RADIUS = 18 -- скругление карточки уведомления
local toasts = {}
local notifyDead = false
local notifyOrder = 0

local notifyHolder = new("Frame", {
	Name = "Notifications",
	ZIndex = 1000, -- уведомления поверх Loader / Key System / списков
	AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -20, 1, -20),
	Size = UDim2.new(0, NOTIFY_WIDTH, 1, -40),
	BackgroundTransparency = 1,
}, gui)
new("UIListLayout", {
	SortOrder = Enum.SortOrder.LayoutOrder,
	FillDirection = Enum.FillDirection.Vertical,
	HorizontalAlignment = Enum.HorizontalAlignment.Right,
	VerticalAlignment = Enum.VerticalAlignment.Bottom,
	Padding = UDim.new(0, NOTIFY_GAP),
}, notifyHolder)

local function removeToast(t)
	if t.closing then
		return
	end
	t.closing = true
	if t.progress then
		t.progress:Cancel()
	end
	tween(t.card, { Position = UDim2.new(0, NOTIFY_WIDTH + 30, 1, 0), GroupTransparency = 1 }, 0.28)
	later(0.22, function()
		tween(t.slot, { Size = UDim2.new(0, NOTIFY_WIDTH, 0, 0) }, 0.2)
	end)
	later(0.46, function()
		local i = table.find(toasts, t)
		if i then
			table.remove(toasts, i)
		end
		t.slot:Destroy()
	end)
end

-- sound: nil = клик уведомления (тон 1.35); false = без звука (когда действие уже озвучено, например тумблер);
-- строка = имя другого звука из sfx.defs (например "error")
local function Notify(title, text, duration, sound)
	if notifyDead then
		return
	end
	duration = tonumber(duration) or 3
	title = tostring(title or "")
	text = tostring(text or "")

	local alive = {}
	for _, t in ipairs(toasts) do
		if not t.closing then
			table.insert(alive, t)
		end
	end
	while #alive >= NOTIFY_MAX do
		removeToast(table.remove(alive, 1))
	end

	local innerW = NOTIFY_WIDTH - 42
	local descH = 0
	if text ~= "" then
		descH = math.ceil(measure(text, 12, F_MED, innerW).Y)
	end
	local height = 16 + 18 + (descH > 0 and (4 + descH) or 0) + 14 + 4 + 14
	if notifyDead then
		return -- пока измеряли текст, меню могли выгрузить
	end

	notifyOrder += 1
	local slot = new("Frame", {
		Size = UDim2.new(0, NOTIFY_WIDTH, 0, 0),
		BackgroundTransparency = 1,
		LayoutOrder = notifyOrder,
	}, notifyHolder)
	local card = new("CanvasGroup", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, NOTIFY_WIDTH + 30, 1, 0),
		Size = UDim2.new(1, 0, 0, height),
		BackgroundColor3 = live.panel,
		BorderSizePixel = 0,
		GroupTransparency = 1,
	}, slot)
	corner(card, NOTIFY_RADIUS)
	local cardStroke = new("UIStroke", {
		Color = live.accent,
		Thickness = 1,
		Transparency = 0.55,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	}, card)

	-- мягкое неоновое свечение у левого края + скруглённая светящаяся полоска
	local accents = {}
	for _, g in ipairs({ { 36, 0.88 }, { 16, 0.72 } }) do
		local glow = new("Frame", {
			Size = UDim2.new(0, g[1], 1, 0),
			BackgroundColor3 = live.accent,
			BorderSizePixel = 0,
		}, card)
		new("UIGradient", { Transparency = seq({ 0, g[2] }, { 1, 1 }) }, glow)
		table.insert(accents, glow)
	end
	local pill = new("Frame", {
		Position = UDim2.new(0, 10, 0, 14),
		Size = UDim2.new(0, 4, 1, -28),
		BackgroundColor3 = live.accent,
		BorderSizePixel = 0,
	}, card)
	corner(pill, 2)
	table.insert(accents, pill)

	local titleLabel = new("TextLabel", {
		Position = UDim2.new(0, 26, 0, 16),
		Size = UDim2.new(1, -42, 0, 18),
		BackgroundTransparency = 1,
		Text = title,
		FontFace = F_BOLD,
		TextSize = 14,
		TextColor3 = live.activeText,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, card)
	if descH > 0 then
		new("TextLabel", {
			Position = UDim2.new(0, 26, 0, 38),
			Size = UDim2.new(1, -42, 0, descH),
			BackgroundTransparency = 1,
			Text = text,
			FontFace = F_MED,
			TextSize = 12,
			TextColor3 = C.muted,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
		}, card)
	end

	-- закруглённая полоска прогресса внизу: плавно уменьшается за duration
	local track = new("Frame", {
		Position = UDim2.new(0, 26, 1, -18),
		Size = UDim2.new(1, -46, 0, 4),
		BackgroundColor3 = C.white,
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
	}, card)
	corner(track, 2)
	local bar = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = live.accent,
		BorderSizePixel = 0,
	}, track)
	corner(bar, 2)
	table.insert(accents, bar)

	local t = {
		slot = slot,
		card = card,
		stroke = cardStroke,
		title = titleLabel,
		accents = accents,
		closing = false,
	}
	table.insert(toasts, t)

	if sound ~= false then
		sfx.play(sound or "notify")
	end
	tween(slot, { Size = UDim2.new(0, NOTIFY_WIDTH, 0, height) }, 0.3)
	tween(card, { Position = UDim2.new(0, 0, 1, 0), GroupTransparency = 0 }, 0.4)
	t.progress = tween(bar, { Size = UDim2.fromScale(0, 1) }, duration, Enum.EasingStyle.Linear)
	later(duration, function()
		removeToast(t)
	end)
end

-- Для будущих тумблеров функций: notifyToggle("Aimbot", true) -> "Aimbot / Enabled"
local function notifyToggle(name, on)
	Notify(name, on and "Enabled" or "Disabled", 2.5, false) -- тумблер уже сам играет свой звук
end

-- ======== PRIVATE ONLY: блокировка VIP-функций для плана Free ========
-- Передайте privateOnly = true последним аргументом в makeSwitch / makeButton / fx.toggle / fx.master:
-- у Free элемент не срабатывает по клику, получает мини-бейдж "PRIVATE" и показывает уведомление. Owner и Private - без ограничений.
fx.GOLD, fx.GOLD_DIM = Color3.fromRGB(255, 214, 102), Color3.fromRGB(196, 158, 62) -- золото Owner Panel
fx.gate = function(privateOnly) -- true = действие заблокировано (уведомление уже показано)
	if privateOnly and CurrentPlan == "Free" then
		Notify("Private Feature", "Get Private plan in our Telegram to unlock!", 3, "error")
		return true
	end
	return false
end
fx.privateBadge = function(parent, rightOffset)
	local b = new("Frame", {
		Name = "PrivateBadge",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, rightOffset or 0, 0.5, 0),
		Size = UDim2.new(0, 0, 0, 14),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = live.accent,
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
		ZIndex = 6,
	}, parent)
	corner(b, 4)
	bind(b, "BackgroundColor3", "accent")
	bind(stroke(b, live.accent, 1, 0.45), "Color", "accent")
	new("UIPadding", { PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5) }, b)
	bind(new("TextLabel", {
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "PRIVATE",
		FontFace = F_BOLD,
		TextSize = 9,
		TextColor3 = live.accent,
		ZIndex = 7,
	}, b), "TextColor3", "accent")
	return b
end

-- Цвета активных уведомлений следуют за темой (в том числе при движении ползунков ColorPicker)
table.insert(themeSteps, function()
	for _, t in ipairs(toasts) do
		t.card.BackgroundColor3 = live.panel
		t.stroke.Color = live.accent
		t.title.TextColor3 = live.activeText
		for _, a in ipairs(t.accents) do
			a.BackgroundColor3 = live.accent
		end
	end
end)

local function destroyNotifications()
	notifyDead = true
	for _, t in ipairs(toasts) do
		if t.progress then
			t.progress:Cancel()
		end
	end
	table.clear(toasts)
	notifyHolder:Destroy()
end

local function applyTheme(key)
	if key == currentThemeKey or not THEMES[key] then
		return
	end
	currentThemeKey = key
	transitionTo(key)
	for _, fn in ipairs(themeListeners) do
		fn(key)
	end
	Notify("Theme Changed", THEMES[key].name .. " enabled", 3, false) -- переключатель темы уже сыграл звук тумблера
end

-- Правка цвета темы (ColorPicker): у активной темы цвета и свечение рамок обновляются мгновенно, без твина.
-- role - один из EDITABLE_ROLES ("accent" / "bg" / "panel" / "activeText")
local function setThemeColor(key, role, color)
	THEMES[key][role] = color
	if key == currentThemeKey then
		stepTheme(themeMix.Value)
	end
end

----------------------------------------------------------------------
-- CHROMA / RAINBOW MODE
-- Цикл RenderStepped (подключён через connect(), поэтому Unload его отключает) вращает hue и пересчитывает тему:
-- через stepTheme перекрашиваются все bind() на роль accent, бегущие рамки, плашка вкладки, частицы, Watermark и уведомления.
----------------------------------------------------------------------
do
	local ch = fx.chroma
	local CHROMA_STEP = 1 / 40 -- перекраска не чаще 40 раз в секунду (оттенок при этом считается каждый кадр)
	local acc = 0
	connect(RunService.RenderStepped, function(dt)
		if not ch.on then
			return
		end
		ch.hue = (ch.hue + dt * ch.speed * 0.2) % 1 -- speed 1.0 = оборот за 5 секунд
		acc += dt
		if acc < CHROMA_STEP then
			return
		end
		acc = 0
		ch.color = Color3.fromHSV(ch.hue, 0.8, 1)
		stepTheme(themeMix.Value)
	end)

	ch.set = function(v, silent)
		v = v and true or false
		if ch.on == v then
			return
		end
		ch.on = v
		live.chromaOn = v
		if v then
			ch.hue = select(1, live.accent:ToHSV()) -- старт с оттенка текущего Accent: без скачка цвета
			ch.color = Color3.fromHSV(ch.hue, 0.8, 1)
		end
		for _, sw in ipairs(fx.switches) do -- твины включённых тумблеров не должны спорить с Chroma
			if sw.trackTw then
				sw.trackTw:Cancel()
				sw.trackTw = nil
			end
		end
		stepTheme(themeMix.Value) -- при выключении вернётся Accent, выбранный в палитре темы
		for _, fn in ipairs(ch.listeners) do
			fn()
		end
		if not silent then
			notifyToggle("Chroma Mode", v)
		end
	end
	-- все переключатели Chroma (по одному в каждой карточке темы) показывают одно состояние
	table.insert(ch.listeners, function()
		for _, u in ipairs(ch.ui) do
			u.sw.set(ch.on)
		end
	end)
end

-- Watermark: сам объект создаётся ниже (раздел WATERMARK), здесь только объявлен, чтобы unload() мог его удалить
local wmRoot
local worldReset -- сброс визуалов мира (задаётся в разделе WORLD)

-- ======== LOW GRAPHICS / FPS BOOST ========
-- Включено: тени и туман выключены, постэффекты, частицы, следы, дым, огонь и искры отключены,
-- материалы всех BasePart заменены на SmoothPlastic. Исходные значения хранятся в таблицах (слабые ключи,
-- поэтому удалённые объекты не копятся) и возвращаются при выключении и при Unload.
-- Новые объекты, появившиеся в Workspace/Lighting, пока режим включён, обрабатываются сразу.
local Lighting = game:GetService("Lighting")
local MENU_BLUR_NAME = "VariableX_MenuBlur" -- наш BlurEffect меню: FPS Boost и World его не трогают
local LOW_FX_CLASSES = {
	"ParticleEmitter", "Trail", "Smoke", "Fire", "Sparkles",
	"BlurEffect", "SunRaysEffect", "ColorCorrectionEffect", "BloomEffect",
}
local lowGfx = {
	on = false,
	gen = 0, -- номер запуска: старый проход по Workspace прерывается, если режим переключили
	lighting = nil,
	conns = {},
	parts = setmetatable({}, { __mode = "k" }), -- BasePart -> исходный Material
	fx = setmetatable({}, { __mode = "k" }), -- эффект/частицы -> исходный Enabled
}
local lowSwitch -- переключатель из карточки General (создаётся ниже)

local function lowApplyInst(inst)
	if inst.Name == MENU_BLUR_NAME or inst.Name == "VariableX_LauncherBlur" then
		return -- BlurEffect меню не выключаем в режиме Low Graphics
	end
	if inst:IsA("BasePart") then
		if not inst:IsA("Terrain") and lowGfx.parts[inst] == nil and inst.Material ~= Enum.Material.SmoothPlastic then
			lowGfx.parts[inst] = inst.Material
			inst.Material = Enum.Material.SmoothPlastic
		end
	elseif lowGfx.fx[inst] == nil then
		for _, cls in ipairs(LOW_FX_CLASSES) do
			if inst:IsA(cls) then
				lowGfx.fx[inst] = inst.Enabled
				inst.Enabled = false
				break
			end
		end
	end
end

local function lowEnable()
	if lowGfx.on then
		return
	end
	lowGfx.on = true
	lowGfx.gen += 1
	local gen = lowGfx.gen
	lowGfx.lighting = { GlobalShadows = Lighting.GlobalShadows, FogEnd = Lighting.FogEnd }
	Lighting.GlobalShadows = false
	Lighting.FogEnd = 9e9
	lowGfx.conns = {
		Lighting.DescendantAdded:Connect(function(i)
			pcall(lowApplyInst, i)
		end),
		workspace.DescendantAdded:Connect(function(i)
			pcall(lowApplyInst, i)
		end),
	}
	-- проход по существующим объектам порциями, чтобы не замораживать кадр
	spawnT(function()
		local n = 0
		for _, root in ipairs({ Lighting, workspace }) do
			for _, inst in ipairs(root:GetDescendants()) do
				if gen ~= lowGfx.gen then
					return
				end
				pcall(lowApplyInst, inst)
				n += 1
				if n % 1500 == 0 then
					task.wait()
				end
			end
		end
	end)
end

local function lowDisable()
	if not lowGfx.on then
		return
	end
	lowGfx.on = false
	lowGfx.gen += 1
	for _, c in ipairs(lowGfx.conns) do
		c:Disconnect()
	end
	lowGfx.conns = {}
	if lowGfx.lighting then
		Lighting.GlobalShadows = lowGfx.lighting.GlobalShadows
		Lighting.FogEnd = lowGfx.lighting.FogEnd
		lowGfx.lighting = nil
	end
	for inst, mat in pairs(lowGfx.parts) do
		pcall(function()
			inst.Material = mat
		end)
	end
	for inst, enabled in pairs(lowGfx.fx) do
		pcall(function()
			inst.Enabled = enabled
		end)
	end
	table.clear(lowGfx.parts)
	table.clear(lowGfx.fx)
end

local function setLowGraphics(v, instant)
	v = v and true or false
	if v then
		lowEnable()
	else
		lowDisable()
	end
	if lowSwitch then
		lowSwitch.set(v, instant)
	end
end
-- ===========================================

-- ======== FPS CAP / UNLOCK FPS ========
-- Лимит кадров через setfpscap экзекьютора. Слайдер 60..360: 360 = Unlimited (в setfpscap уходит 0).
-- По умолчанию 120 FPS (применяется при старте); при Unload возвращается стандартный лимит 60.
local FPS_MIN, FPS_MAX = 60, 360
local FPS_PRESETS = { 60, 120, 144, 240, 360 } -- значения, к которым слайдер "прилипает"
local fpsCap = 120 -- значение по умолчанию (Default = 120)
local fpsSlider -- слайдер из карточки General (создаётся ниже)

local function fpsText(v)
	return v >= FPS_MAX and "Unlimited" or (tostring(v) .. " FPS")
end

-- Защищённый вызов setfpscap: true, если функция есть и отработала без ошибок
local function callSetFpsCap(value)
	if typeof(setfpscap) ~= "function" then
		return false
	end
	return (pcall(setfpscap, value))
end

-- silent = без уведомления (старт и автозагрузка конфига)
local function applyFpsCap(v, silent)
	v = math.clamp(math.floor((tonumber(v) or FPS_MIN) + 0.5), FPS_MIN, FPS_MAX)
	fpsCap = v
	if fpsSlider then
		fpsSlider.set(v)
	end
	local ok = callSetFpsCap(v >= FPS_MAX and 0 or v)
	if silent then
		return
	end
	if ok then
		Notify("FPS Unlocker", "FPS limit set to " .. (v >= FPS_MAX and "Unlimited" or tostring(v)), 2.5)
	else
		Notify("FPS Unlocker", "setfpscap is not supported by this executor", 3.5)
	end
end

local function resetFpsCap()
	callSetFpsCap(60)
end
-- ======================================

-- Полная выгрузка: отключаем все события, останавливаем потоки, удаляем интерфейс
local unloaded = false
local function unload()
	if unloaded then
		return
	end
	unloaded = true
	fx.chroma.on = false -- остановить Chroma Mode (цикл RenderStepped отключается ниже вместе с остальными connect)
	lowDisable() -- вернуть освещение, эффекты и материалы
	if worldReset then
		worldReset() -- вернуть все визуалы мира (World)
	end
	if fx.reset then
		fx.reset() -- убрать частицы и размытие Background Blur (Effects)
	end
	if fx.launcherReset then
		fx.launcherReset() -- размытие лаунчера (Loader / Key System)
	end
	if fx.anonOff then
		pcall(fx.anonOff) -- Anonymous Mode: вернуть ник, DisplayName и тексты в игре
	end
	if fx.ghostOff then
		pcall(fx.ghostOff) -- Ghost (Visual): вернуть материалы, цвета, текстуры и одежду
	end
	resetFpsCap() -- вернуть стандартный лимит 60 FPS
	for _, c in ipairs(connections) do
		c:Disconnect()
	end
	table.clear(connections)
	for th in pairs(threads) do
		pcall(task.cancel, th)
	end
	table.clear(threads)
	table.clear(animGradients)
	table.clear(strokeGroups.window)
	table.clear(strokeGroups.wm)
	table.clear(themeBinds)
	table.clear(themeSteps)
	table.clear(themeListeners)
	sfx.destroy() -- все звуковые объекты (UI Sounds) удаляются полностью
	destroyNotifications()
	if wmRoot then
		wmRoot:Destroy()
		wmRoot = nil
	end
	if gui and gui.Parent then
		gui:Destroy()
	end
end

local window = new("CanvasGroup", {
	Name = "Window",
	Visible = false, -- главное окно откроется только после Key System
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromOffset(960, 600),
	BackgroundColor3 = C.bg,
	BorderSizePixel = 0,
	GroupTransparency = 1,
}, gui)
corner(window, 12)
bind(window, "BackgroundColor3", "bg")
-- внешняя обводка окна: базовый цвет - Accent текущей темы (без белого), следует за темой через bind()
local windowStroke = stroke(window, live.accent, 1, 0.88)
bind(windowStroke, "Color", "accent")
registerStroke("window", windowStroke, 0.88)

local fit = new("UIScale", { Scale = 1 }, window)
local fitBase = 1
local function applyScale()
	fit.Scale = fitBase * (fx.userScale or 1) * popValue.Value -- fx.userScale: ползунок UI Scale (Settings > General)
end
local function refit()
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local vp = cam.ViewportSize
	fitBase = math.clamp(math.min(vp.X / 1000, vp.Y / 640), 0.5, 1)
	applyScale()
end
refit()
connect(popValue.Changed, applyScale)
if workspace.CurrentCamera then
	connect(workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"), refit)
end

-- ======== ANONYMOUS MODE: реестр меток с ником игрока ========
-- Каждая метка меню, где показан ник / User ID, регистрируется через fx.anonReg(метка, function(on) return текст end).
-- fx.setAnonymous(on) (раздел Private Panel) переключает fx.anon.on и вызывает fx.anonRefresh(): все метки перерисовываются.
fx.anon = { on = false, label = "Variable X", name = lp.Name, display = lp.DisplayName, userId = lp.UserId, reg = {} }
fx.anonReg = function(inst, getText)
	fx.anon.reg[inst] = getText
	inst.Text = getText(fx.anon.on)
	return inst
end
fx.anonRefresh = function()
	for inst, fn in pairs(fx.anon.reg) do
		if inst.Parent then
			inst.Text = fn(fx.anon.on)
		else
			fx.anon.reg[inst] = nil
		end
	end
end

----------------------------------------------------------------------
-- WATERMARK: капсула статуса сверху по центру (ник | сервер | FPS | Ping)
-- Лежит в gui рядом с окном, поэтому остаётся на экране, когда меню закрыто клавишей,
-- и удаляется (Destroy) в unload(). Цвета берутся из активной темы через bind()/themeSteps.
----------------------------------------------------------------------
local WM_NICK = "VariableX" -- что показывать в первом блоке (можно заменить на lp.DisplayName)
local WM_NAME_MAX = 40 -- предел длины названия сервера (длиннее - обрезается с многоточием); капсула растёт по ширине сама
local WM_TOP = 12 -- отступ капсулы от верхнего края экрана
local wmEnabled = true
local wmSwitch -- переключатель из карточки General (создаётся ниже)

wmRoot = new("CanvasGroup", {
	Name = "Watermark",
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, WM_TOP),
	Size = UDim2.new(0, 0, 0, 34),
	AutomaticSize = Enum.AutomaticSize.X,
	BackgroundColor3 = live.bg,
	BackgroundTransparency = 0.15,
	BorderSizePixel = 0,
	GroupTransparency = 0,
}, gui)
new("UICorner", { CornerRadius = UDim.new(1, 0) }, wmRoot)
bind(wmRoot, "BackgroundColor3", "bg")
animatedStroke(wmRoot, 1.2, "wm") -- тонкая обводка, по которой бежит акцентный участок

-- мягкий акцентный перелив по фону капсулы (слева сильнее, к центру гаснет)
local wmGlow = new("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = live.accent,
	BorderSizePixel = 0,
}, wmRoot)
bind(wmGlow, "BackgroundColor3", "accent")
new("UIGradient", { Transparency = seq({ 0, 0.8 }, { 0.5, 1 }, { 1, 0.9 }) }, wmGlow)

local wmRow = new("Frame", {
	Size = UDim2.new(0, 0, 1, 0),
	AutomaticSize = Enum.AutomaticSize.X,
	BackgroundTransparency = 1,
}, wmRoot)
new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 16) }, wmRow)
new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	SortOrder = Enum.SortOrder.LayoutOrder,
	VerticalAlignment = Enum.VerticalAlignment.Center,
	Padding = UDim.new(0, 10),
}, wmRow)

-- Круглый логотип "V" на акцентном фоне. Цвет буквы подбирается по яркости акцента (на белом - тёмная, на цветном - белая)
local wmLogo = new("Frame", {
	Size = UDim2.fromOffset(22, 22),
	BackgroundColor3 = live.accent,
	BorderSizePixel = 0,
	LayoutOrder = 1,
}, wmRow)
corner(wmLogo, 11)
bind(wmLogo, "BackgroundColor3", "accent")
local wmLogoText = new("TextLabel", {
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	Text = "V",
	FontFace = F_BOLD,
	TextSize = 13,
	TextColor3 = C.white,
}, wmLogo)
local function wmLogoColor()
	local a = live.accent
	local lum = 0.299 * a.R + 0.587 * a.G + 0.114 * a.B
	wmLogoText.TextColor3 = lum > 0.55 and Color3.fromRGB(12, 12, 16) or C.white
end
wmLogoColor()
table.insert(themeSteps, wmLogoColor)

-- Кольцо 1.5px + мягкий ореол вокруг логотипа V (как у аватарки в шапке), цвета по роли
do
	local WM_RING = {
		Owner = { c = Color3.fromHex("#F59E0B"), g0 = Color3.fromHex("#FDE047"), g1 = Color3.fromHex("#D97706") },
		Private = {
			c = Color3.fromHex("#EC4899"):Lerp(Color3.fromHex("#A855F7"), 0.5),
			g0 = Color3.fromHex("#EC4899"),
			g1 = Color3.fromHex("#A855F7"),
		},
	}
	local wmRole = WM_RING[CurrentPlan] and CurrentPlan or "Free"

	-- внутреннее кольцо 1.5px по краю круга V
	local ring = stroke(wmLogo, live.accent, 1.5, 0)
	local ringGrad = new("UIGradient", { Rotation = 45, Enabled = false }, ring)

	-- внешний ореол: круг 22 + 5 = 27px. Лежит в wmRoot (не в wmLogo), чтобы заливка не тонировала саму V.
	-- Центр логотипа: PaddingLeft 6 + 11 = 17 по X, 34 / 2 = 17 по Y
	local halo = new("Frame", {
		Name = "RoleGlow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(17, 17),
		Size = UDim2.fromOffset(27, 27),
		BackgroundColor3 = live.accent,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
		ZIndex = 0, -- под wmRow (там логотип)
	}, wmRoot)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, halo)
	local haloStroke = stroke(halo, live.accent, 1, 0.72)

	local function wmApplyRole(plan)
		wmRole = WM_RING[plan] and plan or "Free"
		local r = WM_RING[wmRole]
		if r then
			ringGrad.Color = ColorSequence.new(r.g0, r.g1)
			ringGrad.Enabled = true
			ring.Color = Color3.new(1, 1, 1) -- цвет кольца целиком задаёт UIGradient
			ring.Transparency = 0
			halo.BackgroundColor3 = r.c
			haloStroke.Color = r.c
		else
			ringGrad.Enabled = false
			ring.Color = live.accent
			ring.Transparency = 0.4
			halo.BackgroundColor3 = live.accent
			haloStroke.Color = live.accent
		end
	end
	wmApplyRole(wmRole)
	fx.wmApplyRole = wmApplyRole -- вызывается из applyRole профиля при каждой смене роли

	-- Free: кольцо и ореол следуют за Accent темы / Chroma Mode
	table.insert(themeSteps, function()
		if wmRole == "Free" then
			ring.Color = live.accent
			halo.BackgroundColor3 = live.accent
			haloStroke.Color = live.accent
		end
	end)
end

-- Тонкий вертикальный разделитель 1x14
local function wmSeparator(layoutOrder)
	return new("Frame", {
		Size = UDim2.fromOffset(1, 14),
		BackgroundColor3 = C.white,
		BackgroundTransparency = 0.85,
		BorderSizePixel = 0,
		LayoutOrder = layoutOrder,
	}, wmRow)
end

-- Иконки Watermark: PNG Lucide через ImageLabel 14x14, красятся через ImageColor3 в цвет Accent темы (bind на роль accent).
local WM_ICONS = {
	user = "rbxassetid://7743875962", -- пользователь (рядом с VariableX)
	globe = "rbxassetid://7733954760", -- сервер / глобус (рядом с названием плейса)
	cpu = "rbxassetid://7733658504", -- Lucide: чип / активность (рядом с fps)
	signal = "rbxassetid://7733674319", -- сигнал (рядом с ping)
}
local function wmIcon(parent, kind, layoutOrder)
	local il = new("ImageLabel", {
		Size = UDim2.fromOffset(14, 14),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScaleType = Enum.ScaleType.Fit,
		Image = WM_ICONS[kind] or WM_ICONS.signal,
		ImageColor3 = live.accent,
		LayoutOrder = layoutOrder,
	}, parent)
	bind(il, "ImageColor3", "accent")
	return il
end

-- Информационный блок: иконка + текст. fixedW - фиксированная ширина текста (чтобы капсула не "дрожала" при смене цифр)
local function wmBlock(kind, text, layoutOrder, fixedW, fontFace)
	local blk = new("Frame", {
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		LayoutOrder = layoutOrder,
	}, wmRow)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 6),
	}, blk)
	wmIcon(blk, kind, 1)
	local lbl = new("TextLabel", {
		Size = UDim2.fromOffset(fixedW or 0, 16),
		AutomaticSize = fixedW and Enum.AutomaticSize.None or Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = text,
		FontFace = fontFace or F_MED,
		TextSize = 12,
		TextColor3 = live.activeText,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 2,
	}, blk)
	bind(lbl, "TextColor3", "activeText")
	return lbl
end

local fpsW = math.ceil(measure("999 fps", 12, NUM.font, 400).X) + 2
local pingW = math.ceil(measure("9999 ping", 12, NUM.font, 400).X) + 2

wmSeparator(2)
fx.anonReg(wmBlock("user", WM_NICK, 3), function(on)
	return on and fx.anon.label or WM_NICK
end)
wmSeparator(4)
local wmServerLabel = wmBlock("globe", "Server", 5)
wmServerLabel.AutomaticSize = Enum.AutomaticSize.X -- блок с названием плейса растёт по тексту
wmServerLabel.TextTruncate = Enum.TextTruncate.None
wmServerLabel.Parent.AutomaticSize = Enum.AutomaticSize.X
wmRow.AutomaticSize = Enum.AutomaticSize.X
wmRoot.AutomaticSize = Enum.AutomaticSize.X
wmSeparator(6)
local wmFpsLabel = wmBlock("cpu", NUM.fmt("-- fps"), 7, fpsW, NUM.font)
wmFpsLabel.RichText = true
wmSeparator(8)
local wmPingLabel = wmBlock("signal", NUM.fmt("-- ping"), 9, pingW, NUM.font)
wmPingLabel.RichText = true

-- Название сервера: имя текущего плейса (до WM_NAME_MAX символов); если не удалось получить - "Server"
spawnT(function()
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfo(game.PlaceId)
	end)
	local name = ok and type(info) == "table" and info.Name or nil
	if type(name) == "string" and name ~= "" then
		local len = utf8.len(name)
		if len then
			if len > WM_NAME_MAX then
				name = string.sub(name, 1, utf8.offset(name, WM_NAME_MAX + 1) - 1) .. "\u{2026}"
			end
		else
			name = string.sub(name, 1, WM_NAME_MAX)
		end
		wmServerLabel.Text = name
	end
end)

-- FPS (раз в 0.5 сек, по реальным кадрам) и Ping (раз в 1 сек, Stats.Network.ServerStatsItem["Data Ping"])
local fpsAcc, fpsFrames, pingAcc = 0, 0, 1 -- pingAcc = 1: первое значение пинга появляется сразу
local lastFps, lastPing = nil, nil -- последние измеренные значения (их читает и страница Dashboard)
local function readPing()
	local ok, v = pcall(function()
		return Stats.Network.ServerStatsItem["Data Ping"]:GetValue()
	end)
	if ok and tonumber(v) then
		return math.floor(v + 0.5)
	end
	return nil
end
connect(RunService.Heartbeat, function(dt)
	fpsAcc += dt
	fpsFrames += 1
	pingAcc += dt
	if fpsAcc >= 0.5 then
		lastFps = math.floor(fpsFrames / fpsAcc + 0.5)
		if wmEnabled then
			NUM.set(wmFpsLabel, string.format("%d fps", lastFps))
		end
		fpsAcc, fpsFrames = 0, 0
	end
	if pingAcc >= 1 then
		pingAcc = 0
		lastPing = readPing()
		if wmEnabled then
			NUM.set(wmPingLabel, lastPing and string.format("%d ping", lastPing) or "-- ping")
		end
	end
end)

-- Показ/скрытие watermark (плавно). instant = без анимации (старт и загрузка конфига)
local wmGen = 0
local function setWatermark(v, instant)
	wmEnabled = v and true or false
	if wmSwitch then
		wmSwitch.set(wmEnabled, instant)
	end
	if not wmRoot then
		return
	end
	wmGen += 1
	local gen = wmGen
	if wmEnabled then
		wmRoot.Visible = true
		if instant then
			wmRoot.GroupTransparency = 0
			wmRoot.Position = UDim2.new(0.5, 0, 0, WM_TOP)
			fadeStrokes("wm", false)
		else
			tween(wmRoot, { GroupTransparency = 0, Position = UDim2.new(0.5, 0, 0, WM_TOP) }, 0.25)
			fadeStrokes("wm", false, 0.25) -- обводка возвращается вместе с капсулой
		end
	else
		if instant then
			fadeStrokes("wm", true) -- обводка пропадает первой
			wmRoot.GroupTransparency = 1
			wmRoot.Visible = false
		else
			fadeStrokes("wm", true, 0.1) -- обводка гаснет первой, раньше самой капсулы
			tween(wmRoot, { GroupTransparency = 1, Position = UDim2.new(0.5, 0, 0, WM_TOP - 8) }, 0.2)
			later(0.2, function()
				if gen == wmGen and wmRoot and not wmEnabled then
					wmRoot.Visible = false
				end
			end)
		end
	end
end
setWatermark(false, true) -- Watermark скрыт до прохождения Key System

----------------------------------------------------------------------
-- САЙДБАР
----------------------------------------------------------------------
local sidebar = new("Frame", {
	Name = "Sidebar",
	Size = UDim2.new(0, 220, 1, 0),
	BackgroundColor3 = C.panel,
	BorderSizePixel = 0,
}, window)
bind(sidebar, "BackgroundColor3", "panel")
divider(sidebar, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 0), Size = UDim2.new(0, 1, 1, 0) })

-- Шапка сайдбара с логотипом: картинка на фоне и чистая надпись поверх.
-- Слои по ZIndex: 1 картинка, 3 текст. ClipsDescendants не даёт картинке выйти за границы шапки.
-- Всё внутри do-блока (лимит локальных переменных главного чанка); цвета обновляются своим шагом темы.
do
	local LOGO_IMAGE = "rbxassetid://82465617740333"
	local logoHeader = new("Frame", {
		Name = "LogoHeader",
		Size = UDim2.new(1, -1, 0, 64),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, sidebar)

	local logoImage = new("ImageLabel", {
		Name = "LogoImage",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, -2, 0.5, 0), -- чуть за левым краем: ClipsDescendants обрезает белый пиксель
		Size = UDim2.new(0, 52, 1, -6),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Image = LOGO_IMAGE,
		ImageColor3 = Color3.new(1, 1, 1),
		ImageTransparency = 0,
		ScaleType = Enum.ScaleType.Fit, -- персонаж целиком, без обрезки
		ZIndex = 1,
	}, logoHeader)

	-- шрифт логотипа: Montserrat Black (ближе всего к фирменному шрифту Discord)
	local LOGO_FONT = Font.fromEnum(Enum.Font.MontserratBlack)

	-- слово "Variable" ярко-белое, буква "X" окрашена в Accent активной темы
	local function logoRichText()
		local a, w = live.accent, Color3.new(1, 1, 1)
		return string.format(
			'<font color="rgb(%d,%d,%d)">Variable </font><font color="rgb(%d,%d,%d)">X</font>',
			math.floor(w.R * 255 + 0.5), math.floor(w.G * 255 + 0.5), math.floor(w.B * 255 + 0.5),
			math.floor(a.R * 255 + 0.5), math.floor(a.G * 255 + 0.5), math.floor(a.B * 255 + 0.5)
		)
	end

	local logo = new("TextLabel", {
		Name = "LogoText",
		Position = UDim2.new(0, 52, 0, 11), -- рядом с персонажем (он заканчивается на 50 px); под заголовком строка профиля
		Size = UDim2.new(0, 0, 0, 22),
		AutomaticSize = Enum.AutomaticSize.X, -- ширина = ширина текста (блик пробегает ровно по буквам)
		BackgroundTransparency = 1,
		RichText = true,
		Text = logoRichText(),
		FontFace = LOGO_FONT,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextStrokeTransparency = 1, -- без обводки текста: никакого эффекта двойного сдвига/3D
		ZIndex = 3,
	}, logoHeader)
	table.insert(themeSteps, function()
		logo.Text = logoRichText() -- Variable = Accent, X = белая; считается на каждом шаге перехода темы
	end)

	-- Shimmer: поверх букв лежит белая копия надписи, видимая только внутри узкой полосы UIGradient (Rotation = 15).
	-- Раз в 4 секунды Offset полосы пробегает слева направо за 1.2 сек (TweenService), остальное время копия прозрачна.
	-- Копия нужна потому, что UIGradient умножает цвет текста и не может сделать буквы ярче исходного цвета.
	local shine = new("TextLabel", {
		Name = "LogoShine",
		Position = UDim2.new(0, 52, 0, 11),
		Size = UDim2.new(0, 0, 0, 22),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "Variable X",
		FontFace = LOGO_FONT,
		TextSize = 18,
		TextColor3 = Color3.new(1, 1, 1),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 4,
	}, logoHeader)
	local shineGrad = new("UIGradient", {
		Rotation = 15,
		Offset = Vector2.new(-1, 0),
		Transparency = seq({ 0, 1 }, { 0.38, 1 }, { 0.5, 0.05 }, { 0.62, 1 }, { 1, 1 }),
	}, shine)
	spawnT(function()
		while not unloaded and shine.Parent do
			shineGrad.Offset = Vector2.new(-1, 0)
			local tw = TweenService:Create(shineGrad, TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Offset = Vector2.new(1, 0) })
			tw:Play()
			task.wait(4)
		end
	end)

	-- под заголовком: плашка плана (Owner / Private / Free), левый край ровно по букве "V" (x = 52, как у логотипа)
	local subRow = new("Frame", {
		Name = "LogoSubRow",
		Position = UDim2.new(0, 52, 0, 36),
		Size = UDim2.new(0, 0, 0, 16),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		ZIndex = 3,
	}, logoHeader)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 6),
	}, subRow)
	-- плашка плана: Owner (премиум, золото/пурпур) / Private (Accent) / Free (строгая тёмная)
	local planBadge = new("Frame", {
		Name = "PlanBadge",
		LayoutOrder = 1,
		Size = UDim2.new(0, 0, 0, 18),
		AutomaticSize = Enum.AutomaticSize.X,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, subRow)
	corner(planBadge, 5)
	new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, planBadge)
	local planText = new("TextLabel", {
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		TextSize = 10,
		ZIndex = 4,
	}, planBadge)

	if CurrentPlan == "Owner" then
		planBadge.BackgroundColor3 = Color3.new(1, 1, 1)
		new("UIGradient", {
			Rotation = 20,
			Color = ColorSequence.new(Color3.fromRGB(45, 20, 65), Color3.fromRGB(60, 42, 15)),
		}, planBadge)
		-- переливающийся золотисто-розовый контур: градиент на UIStroke медленно вращается
		local ownerStroke = stroke(planBadge, Color3.new(1, 1, 1), 1.2, 0)
		local strokeGrad = new("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 205, 85)),
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 140, 190)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 205, 85)),
			}),
		}, ownerStroke)
		spawnT(function()
			while not unloaded and planBadge.Parent do
				strokeGrad.Rotation = 0
				TweenService:Create(strokeGrad, TweenInfo.new(3, Enum.EasingStyle.Linear), { Rotation = 360 }):Play()
				task.wait(3)
			end
		end)
		planText.Text = "OWNER"
		planText.FontFace = LOGO_FONT -- Montserrat Black
		planText.TextColor3 = Color3.new(1, 1, 1)
		new("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.fromRGB(255, 240, 170), Color3.fromRGB(255, 190, 60)),
		}, planText)
	elseif CurrentPlan == "Private" then
		planBadge.BackgroundColor3 = live.accent
		planBadge.BackgroundTransparency = 0.75
		bind(planBadge, "BackgroundColor3", "accent")
		bind(stroke(planBadge, live.accent, 1, 0.2), "Color", "accent")
		planText.Text = "PRIVATE"
		planText.FontFace = F_BOLD
		planText.TextColor3 = Color3.new(1, 1, 1)
	else
		planBadge.BackgroundColor3 = Color3.fromRGB(22, 24, 32) -- #161820
		stroke(planBadge, Color3.fromRGB(75, 79, 94), 1, 0.2)
		planText.Text = "FREE"
		planText.FontFace = F_BOLD
		planText.TextColor3 = Color3.fromRGB(145, 150, 165)
	end
end
divider(sidebar, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 0, 64), Size = UDim2.new(1, 0, 0, 1) }) -- нижний край блока высотой 64 (y 63..64), как у линии шапки

-- Скользящая плашка активной вкладки: ОДНА общая плашка на всё меню. Лежит в отдельном контейнере, созданном раньше
-- списка пунктов (nav), поэтому рисуется строго под текстом и иконками. Положение считается по AbsolutePosition кнопки.
do
	local pillClip = new("Frame", {
		Name = "NavPillClip",
		Position = UDim2.new(0, 0, 0, 65),
		Size = UDim2.new(1, -1, 1, -65),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, sidebar)
	local pill = new("Frame", {
		Name = "NavPill",
		Size = UDim2.fromOffset(195, 34),
		BackgroundColor3 = live.accent,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 1,
	}, pillClip)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, pill) -- форма пилюля
	bind(pill, "BackgroundColor3", "accent")
	-- мягкое свечение: слева 0.82, к правому краю растворяется в полную прозрачность (замкнутой рамки больше нет)
	new("UIGradient", { Rotation = 0, Transparency = seq({ 0, 0.82 }, { 1, 1 }) }, pill)
	-- тонкая обводка в цвет акцента: слева чёткая (0.25), к середине 0.7, к правому краю растворяется (1)
	local pillStroke = new("UIStroke", {
		Color = live.accent,
		Thickness = 1,
		Transparency = 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, pill)
	bind(pillStroke, "Color", "accent")
	new("UIGradient", { Rotation = 0, Transparency = seq({ 0, 0.25 }, { 0.5, 0.7 }, { 1, 1 }) }, pillStroke)
	registerStroke("window", pillStroke, 0) -- обводка гаснет вместе с остальными, когда меню закрыто

	local np = { current = nil, slideEnd = 0, tw = nil }
	fx.navPill = np
	-- цель плашки в локальных пикселях (делим на масштаб окна: UIScale меняет AbsolutePosition, но не Offset)
	local function targetOf(entry)
		local k = sidebar.AbsoluteSize.X / 220
		if k <= 0 or entry.btn.AbsoluteSize.X <= 0 then
			return nil
		end
		local b = entry.btn
		local pos = (b.AbsolutePosition - pillClip.AbsolutePosition) / k
		return UDim2.fromOffset(pos.X, pos.Y), UDim2.fromOffset(b.AbsoluteSize.X / k, b.AbsoluteSize.Y / k)
	end
	-- instant = без анимации (старт, прокрутка списка, пересчёт после layout)
	np.move = function(entry, instant)
		np.current = entry
		local pos, size = targetOf(entry)
		if not pos then
			return -- layout ещё не посчитан: плашку поставит np.snap, когда кнопка получит позицию
		end
		if np.tw then
			np.tw:Cancel()
			np.tw = nil
		end
		if instant or not pill.Visible then
			pill.Visible = true
			pill.Position, pill.Size = pos, size
			return
		end
		np.slideEnd = os.clock() + 0.3
		np.tw = tween(pill, { Position = pos, Size = size }, 0.25, Enum.EasingStyle.Quint)
	end
	np.snap = function()
		if np.current and os.clock() > np.slideEnd then
			np.move(np.current, true)
		end
	end
end

local nav = new("ScrollingFrame", {
	Position = UDim2.new(0, 0, 0, 65),
	Size = UDim2.new(1, -1, 1, -65),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollBarThickness = 0,
}, sidebar)
new("UIPadding", {
	PaddingLeft = UDim.new(0, 12),
	PaddingRight = UDim.new(0, 12),
	PaddingTop = UDim.new(0, 4),
	PaddingBottom = UDim.new(0, 14),
}, nav)
new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 5) }, nav)

----------------------------------------------------------------------
-- ОСНОВНАЯ ЗОНА: хедер, подвкладки, рабочая область
----------------------------------------------------------------------
local main = new("Frame", {
	Name = "Main",
	Position = UDim2.new(0, 220, 0, 0),
	Size = UDim2.new(1, -220, 1, 0),
	BackgroundTransparency = 1,
}, window)

-- Хедер
local header = new("Frame", { Size = UDim2.new(1, 0, 0, 64), BackgroundTransparency = 1 }, main)
glowTop(header, 0.84)
divider(header, { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, 0), Size = UDim2.new(1, 0, 0, 1) }) -- нижний край блока высотой 64 (y 63..64)

local crumbIcon = makeIcon(header, 22)
crumbIcon.holder.AnchorPoint = Vector2.new(0, 0.5)
crumbIcon.holder.Position = UDim2.new(0, 24, 0.5, 0)

local crumbText = new("TextLabel", {
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 56, 0.5, 0),
	Size = UDim2.new(0, 0, 0, 24),
	AutomaticSize = Enum.AutomaticSize.X,
	BackgroundTransparency = 1,
	Text = "",
	FontFace = F_BOLD,
	TextSize = 20,
	TextColor3 = live.activeText,
}, header)
bind(crumbText, "TextColor3", "activeText")

-- Блок профиля справа: ник + круглая аватарка, весь блок кликабельный (клик -> Dashboard).
-- Блок обёрнут в do ... end: у главного чанка лимит локальных переменных почти исчерпан.
do
	-- роли: цвета, подписи и градиент кольца. Роль берётся из CurrentPlan (результат проверки Gist) и обновляется после каждого успешного cloud.fetch
	local ROLES = {
		Owner = {
			text = "Owner \u{2022} Verified",
			color = Color3.fromHex("#F59E0B"),
			glow = Color3.fromHex("#F59E0B"),
			g0 = Color3.fromHex("#FDE047"),
			g1 = Color3.fromHex("#D97706"),
		},
		Private = {
			text = "Private Member",
			color = Color3.fromHex("#EC4899"),
			glow = Color3.fromHex("#EC4899"):Lerp(Color3.fromHex("#A855F7"), 0.5),
			g0 = Color3.fromHex("#EC4899"),
			g1 = Color3.fromHex("#A855F7"),
		},
		Free = { text = "Free Plan" },
	}
	local role = ROLES[CurrentPlan] and CurrentPlan or "Free"

	local profile = new("TextButton", {
		Name = "ProfileButton",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -24, 0.5, 0),
		Size = UDim2.fromOffset(0, 34),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		ZIndex = 5,
	}, header)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 10),
	}, profile)

	-- слева от аватарки: ник по вертикальному центру, выровнен по правому краю
	local textCol = new("Frame", {
		LayoutOrder = 1,
		Size = UDim2.fromOffset(0, 34),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		ZIndex = 6,
	}, profile)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Vertical,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 0),
	}, textCol)

	local nameLabel = new("TextLabel", {
		LayoutOrder = 1,
		Size = UDim2.new(0, 0, 1, 0), -- высота = высоте textCol (34), ширина считается по тексту
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = lp.DisplayName,
		FontFace = F_SEMI,
		TextSize = 13,
		TextColor3 = C.white,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.None, -- без "..." даже для длинных DisplayName
		TextWrapped = false,
		ZIndex = 6,
	}, textCol)
	fx.anonReg(nameLabel, function(on)
		return on and fx.anon.label or fx.anon.display
	end)

	-- аватарка: контейнер 34x34 = аватарка 28 + 6px под ореол
	local avatarWrap = new("Frame", {
		LayoutOrder = 2,
		Size = UDim2.fromOffset(34, 34),
		BackgroundTransparency = 1,
		ZIndex = 6,
	}, profile)

	-- внешнее мягкое свечение (ореол): круг +6px, лёгкая заливка и полупрозрачная обводка в цвет роли
	local glow = new("Frame", {
		Name = "RoleGlow",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 5,
	}, avatarWrap)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, glow)
	local glowStroke = stroke(glow, Color3.new(1, 1, 1), 1, 0.72)

	local avatar = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(28, 28),
		BackgroundColor3 = Color3.fromRGB(42, 45, 58),
		ClipsDescendants = true,
		ZIndex = 6,
	}, avatarWrap)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, avatar)
	-- внутреннее кольцо 1.5px: у Owner / Private - градиент роли, у Free - цвет Accent темы
	local avatarStroke = stroke(avatar, live.accent, 1.5, 0.4)
	local ringGrad = new("UIGradient", { Rotation = 45, Enabled = false }, avatarStroke)
	local avatarImg = new("ImageLabel", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Image = "",
		ZIndex = 7,
	}, avatar)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, avatarImg)

	-- онлайн-точка в правом нижнем углу аватарки (вне avatar, поэтому не обрезается)
	local dot = new("Frame", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.fromOffset(32, 32),
		Size = UDim2.fromOffset(7, 7),
		BackgroundColor3 = Color3.fromRGB(52, 211, 153),
		BorderSizePixel = 0,
		ZIndex = 9,
	}, avatarWrap)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, dot)
	bind(stroke(dot, live.bg, 1.5, 0), "Color", "bg")

	local hovered = false
	local function ringBase()
		return role == "Free" and 0.4 or 0
	end

	-- применить роль: подпись, цвета кольца и ореола
	local function applyRole(plan)
		role = ROLES[plan] and plan or "Free"
		local r = ROLES[role]
		if role == "Free" then
			ringGrad.Enabled = false
			avatarStroke.Color = live.accent
			glow.Visible = false
		else
			ringGrad.Color = ColorSequence.new(r.g0, r.g1)
			ringGrad.Enabled = true
			avatarStroke.Color = Color3.new(1, 1, 1) -- цвет кольца целиком задаёт UIGradient
			glow.BackgroundColor3 = r.glow
			glowStroke.Color = r.glow
			glow.Visible = true
		end
		avatarStroke.Transparency = hovered and 0 or ringBase()
		glowStroke.Transparency = hovered and 0.5 or 0.72
		if fx.wmApplyRole then
			fx.wmApplyRole(role) -- кольцо и ореол логотипа V в Watermark
		end
	end
	applyRole(role)
	fx.setProfileRole = applyRole

	-- роль обновляется после каждой успешной загрузки списка из GitHub Gist
	do
		local rawFetch = cloud.fetch
		cloud.fetch = function(...)
			local ok, err = rawFetch(...)
			if ok then
				pcall(applyRole, cloud.resolve(string.lower(lp.Name)))
			end
			return ok, err
		end
	end

	-- подсветка при наведении: ник -> Accent, кольцо ярче и толще, ореол плотнее
	local function setHover(on)
		hovered = on
		tween(nameLabel, { TextColor3 = on and live.accent or C.white }, 0.15)
		tween(avatarStroke, { Transparency = on and 0 or ringBase(), Thickness = on and 2 or 1.5 }, 0.15)
		tween(glowStroke, { Transparency = on and 0.5 or 0.72 }, 0.15)
	end
	connect(profile.MouseEnter, function() setHover(true) end)
	connect(profile.MouseLeave, function() setHover(false) end)
	-- цвет ника (при наведении) и кольцо Free следуют за Accent при смене темы / Chroma
	table.insert(themeSteps, function()
		if hovered then
			nameLabel.TextColor3 = live.accent
		end
		if role == "Free" then
			avatarStroke.Color = live.accent
		end
	end)

	connect(profile.MouseButton1Click, function()
		sfx.play("tab") -- мягкий звук клика
		if fx.goDashboard then
			fx.goDashboard() -- если Dashboard уже открыт, ничего не перезапускается
		end
	end)

	spawnT(function()
		local ok, url = pcall(function()
			return Players:GetUserThumbnailAsync(lp.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
		end)
		if ok and avatarImg.Parent then
			avatarImg.Image = url
		end
	end)
end

-- Подвкладки
local subbar = new("Frame", {
	Position = UDim2.new(0, 0, 0, 64),
	Size = UDim2.new(1, 0, 0, 46),
	BackgroundTransparency = 1,
}, main)

local tabsHolder = new("Frame", {
	Position = UDim2.new(0, 24, 0, 0),
	Size = UDim2.new(0.7, 0, 1, 0),
	BackgroundTransparency = 1,
}, subbar)
new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	SortOrder = Enum.SortOrder.LayoutOrder,
	Padding = UDim.new(0, 4),
}, tabsHolder)

-- Рабочая область
local work = new("ScrollingFrame", {
	Position = UDim2.new(0, 0, 0, 110),
	Size = UDim2.new(1, 0, 1, -110),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollBarThickness = 4,
	VerticalScrollBarInset = Enum.ScrollBarInset.None,
	ScrollBarImageColor3 = Color3.fromRGB(58, 62, 76),
	ScrollingDirection = Enum.ScrollingDirection.Y,
}, main)
-- Отступы делаем на обычном Frame-обёртке: UIPadding прямо в ScrollingFrame не сужает масштабные размеры,
-- из-за чего правая колонка вылезала за край окна.
local workWrap = new("Frame", {
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	BackgroundTransparency = 1,
}, work)
new("UIPadding", {
	PaddingLeft = UDim.new(0, 24),
	PaddingRight = UDim.new(0, 24),
	PaddingTop = UDim.new(0, 18),
	PaddingBottom = UDim.new(0, 24),
}, workWrap)

local cols = new("Frame", {
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	BackgroundTransparency = 1,
}, workWrap)

-- Колонки стоят по явным позициям (без горизонтального UIListLayout): левая 0..50%, правая 50%..100%, зазор 16px
local function makeColumn(xScale, xOffset)
	local col = new("Frame", {
		Position = UDim2.new(xScale, xOffset, 0, 0),
		Size = UDim2.new(0.5, -8, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, cols)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 16) }, col)
	return col
end
local colLeft = makeColumn(0, 0)
local colRight = makeColumn(0.5, 8)

----------------------------------------------------------------------
-- КАРТОЧКИ
----------------------------------------------------------------------
local cards = {}
-- Внешние UIStroke карточек не следуют за GroupTransparency CanvasGroup: ими управляем отдельно (иначе белая вспышка контура при смене вкладки)
local cardFx = { strokes = setmetatable({}, { __mode = "k" }), tw = {}, visT = setmetatable({}, { __mode = "k" }) }

-- Правила видимости карточек: rule(section, page, tabIndex) -> bool
local cardRules = {}
local currentNav, currentTab -- выбранная страница сайдбара и подвкладка

local function showOutsideThemes(_, page)
	return page ~= "Themes"
end

-- target: 1 = контур скрыт, 0 = виден; dur = плавно, без dur = мгновенно
local function setCardStroke(card, target, dur)
	local st = cardFx.strokes[card]
	if not st then
		return
	end
	if target == 0 then
		target = cardFx.visT[card] or 0 -- у карточки Profile (Owner) золотая обводка с Transparency 0.45
	end
	local old = cardFx.tw[card]
	if old then
		old:Cancel()
		cardFx.tw[card] = nil
	end
	if dur and dur > 0 then
		local tw = TweenService:Create(st, TweenInfo.new(dur, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), { Transparency = target })
		cardFx.tw[card] = tw
		tw:Play()
	else
		st.Transparency = target
	end
end

local function updateCards()
	local section = currentNav and currentNav.section or ""
	local page = currentNav and currentNav.text or ""
	local tabIndex = currentTab and currentTab.index or 1
	-- 1) решаем, какие карточки сменят видимость, и СРАЗУ гасим их контур (до любого переключения Visible)
	local want = {}
	for card, rule in pairs(cardRules) do
		local vis = rule(section, page, tabIndex) and true or false
		want[card] = vis
		if card.Visible ~= vis then
			setCardStroke(card, 1)
		end
	end
	-- 2) применяем цвета активной темы ко всем элементам (в том числе новой вкладки) до показа
	stepTheme(themeMix.Value)
	-- 3) только теперь переключаем Visible
	for card, vis in pairs(want) do
		card.Visible = vis
	end
end

local function placeholder(parent, widthScale, height, dashed)
	local f = new("Frame", {
		Size = UDim2.new(widthScale, 0, 0, height),
		BackgroundColor3 = C.white,
		BackgroundTransparency = dashed and 1 or 0.955,
		BorderSizePixel = 0,
		LayoutOrder = nx(),
	}, parent)
	corner(f, dashed and 8 or 5)
	if dashed then
		stroke(f, C.white, 1, 0.92)
	end
	return f
end

-- Возвращает Body: сюда кладите свои элементы
local function createCard(parent, title, phLayout, rule)
	local card = new("CanvasGroup", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.panel,
		BorderSizePixel = 0,
		ClipsDescendants = true, -- подстраховка: слои свечения строго обрезаются по скруглению карточки
		LayoutOrder = nx(),
	}, parent)
	corner(card, 10)
	bind(card, "BackgroundColor3", "panel")
	cardFx.strokes[card] = animatedStroke(card, 1.5)
	glowTop(card, 0.8)

	local content = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, card)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 16),
		PaddingRight = UDim.new(0, 16),
		PaddingTop = UDim.new(0, 16),
		PaddingBottom = UDim.new(0, 16),
	}, content)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 14) }, content)

	new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Text = string.upper(title),
		FontFace = F_BOLD,
		TextSize = 11,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 0,
	}, content)

	local body = new("Frame", {
		Name = "Body",
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, content)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 12) }, body)

	if SHOW_PLACEHOLDERS then
		for _, p in ipairs(phLayout or {}) do
			placeholder(body, p[1], p[2], p[3])
		end
	end

	table.insert(cards, card)
	cardRules[card] = rule or showOutsideThemes
	return body, card
end

-- ======== ВАШ КОНТЕНТ: добавляйте элементы в эти Body ========
-- Пустые карточки Main / Display / Advanced убраны: добавляйте их обратно через createCard(колонка, "Название"), когда появятся настройки
-- Карточки General (Menu Toggle Key, Watermark) и Script (Unload) видны ТОЛЬКО на Settings > General, подвкладка Tab 1.
-- Если пользователь ушёл со страницы, пока биндер ждёт клавишу ("..."), ожидание отменяется.
local function generalOnly(section, page, tabIndex)
	local show = section == "Settings" and page == "General" and tabIndex == 1
	if not show and listeningForKey and setListening then
		setListening(false)
	end
	return show
end
-- Раскладка Settings > General (все карточки с AutomaticSize.Y, видны только на этой странице):
--   ЛЕВАЯ колонка:  INTERFACE (Menu Toggle Key, Watermark) -> SCALE & AUDIO (UI Scale, UI Sounds)
--   ПРАВАЯ колонка: PERFORMANCE (Low Graphics, FPS Cap) -> ANTI-AFK -> SYSTEM (Rejoin / Unload)
-- Порядок карточек в колонке = порядок создания (LayoutOrder через nx()), поэтому правая колонка создаётся здесь по порядку,
-- а строки в них добавляются ниже (после того как определены makeSwitch и слайдеры).
local bodyGeneral = createCard(colLeft, "Interface", {}, generalOnly)
local bodyScale = createCard(colLeft, "Scale & Audio", {}, generalOnly) -- сразу под Interface
local bodyPerf = createCard(colRight, "Performance", {}, generalOnly)
local bodyAfk = createCard(colRight, "Anti-AFK", {}, generalOnly)

-- Menu Toggle Key: строка с кнопкой-биндером в карточке General (LayoutOrder 0 = самая верхняя строка)
do
	local KEY_BG = Color3.fromRGB(30, 32, 40)
	local KEY_BG_LISTEN = Color3.fromRGB(38, 41, 54)

	local keyRow = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, LayoutOrder = 0 }, bodyGeneral)
	new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "Menu Toggle Key",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, keyRow)

	local keyBtn = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(112, 28),
		BackgroundColor3 = KEY_BG,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = toggleKey.Name,
		FontFace = NUM.font, -- Montserrat Black: единый шрифт клавиши во всех кнопках Keybind
		TextSize = 12,
		TextColor3 = C.text,
	}, keyRow)
	corner(keyBtn, 6)
	local keyStroke = stroke(keyBtn, C.white, 1, 0.9)

	local hover = false
	setListening = function(v)
		listeningForKey = v
		keyBtn.Text = v and "..." or toggleKey.Name
		tween(keyStroke, {
			Color = v and live.accent or C.white,
			Transparency = v and 0.1 or (hover and 0.75 or 0.9),
		}, 0.15)
		tween(keyBtn, {
			BackgroundColor3 = v and KEY_BG_LISTEN or KEY_BG,
			TextColor3 = v and live.accent or C.text,
		}, 0.15)
	end

	-- Пока ждём клавишу, рамка и текст кнопки следуют за акцентом темы
	table.insert(themeSteps, function()
		if listeningForKey then
			keyStroke.Color = live.accent
			keyBtn.TextColor3 = live.accent
		end
	end)

	connect(keyBtn.MouseEnter, function()
		hover = true
		if not listeningForKey then
			tween(keyStroke, { Transparency = 0.75 }, 0.15)
		end
	end)
	connect(keyBtn.MouseLeave, function()
		hover = false
		if not listeningForKey then
			tween(keyStroke, { Transparency = 0.9 }, 0.15)
		end
	end)
	connect(keyBtn.MouseButton1Click, function()
		sfx.play("button")
		setListening(not listeningForKey) -- повторный клик отменяет ожидание
	end)
end

-- Карточка с кнопкой Unload: показывается ТОЛЬКО на странице Settings > General
local bodyScript, cardScript = createCard(colRight, "System", {}, generalOnly)
do
	local GREEN = Color3.fromRGB(70, 215, 120)

	-- бейдж статуса справа в ряду заголовка карточки
	local titleLbl = bodyScript.Parent:FindFirstChildOfClass("TextLabel")
	local badge = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.new(0, 0, 0, 18),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = GREEN,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
	}, titleLbl)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, badge)
	stroke(badge, GREEN, 1, 0.65)
	new("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, badge)
	new("TextLabel", {
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "\u{25CF} Loaded",
		FontFace = F_MED,
		TextSize = 11,
		TextColor3 = GREEN,
	}, badge)

	-- ряд из двух кнопок: по (50% - 4px), зазор 8px
	local row = new("Frame", { Size = UDim2.new(1, 0, 0, 36), BackgroundTransparency = 1, LayoutOrder = 1 }, bodyScript)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
	}, row)

	-- кнопки в стиле Grant Private / Revoke Access (общий хелпер fx.actionButton)
	local function sysButton(order, text, iconKind, pal, onClick)
		return fx.actionButton(row, {
			text = text,
			order = order,
			size = UDim2.new(0.5, -4, 1, 0),
			pal = pal,
			icon = iconKind,
			onClick = onClick,
		})
	end

	local rejoinBusy = false
	sysButton(1, "Rejoin", "refresh", fx.ACTION_PAL.green, function()
		sfx.play("button")
		if rejoinBusy then
			return
		end
		rejoinBusy = true
		Notify("Rejoin", "Rejoining the current server...", 3, false)
		local ok, err = pcall(function()
			game:GetService("TeleportService"):TeleportToPlaceInstance(game.PlaceId, game.JobId, lp)
		end)
		if not ok then
			Notify("Rejoin Failed", tostring(err), 4)
		end
		later(3, function()
			rejoinBusy = false
		end)
	end)

	sysButton(2, "Unload", "log-out", fx.ACTION_PAL.red, unload) -- без звука: unload() сразу удаляет звуковые объекты
end

-- ======== ТЕМЫ (Settings > Themes) ========
local SW_OFF = Color3.fromRGB(44, 47, 58)
local SW_KNOB_OFF = Color3.fromRGB(150, 154, 170)
local themeSwitches = {} -- key -> { sw = переключатель, label = подпись }
local pickerBusy = false -- true, пока тянется ползунок ColorPicker (окно в это время не таскается)

-- Переключатель (toggle). Цвет включённого состояния берётся из live.accent
-- Кружок включённого тумблера: на светлом Accent (Carbon Noir и т.п.) - тёмный, иначе белый
fx.switches = {}
fx.knobOnColor = function()
	if fx.chroma.on then
		return Color3.fromRGB(15, 16, 20) -- Chroma Mode: кружок всегда тёмный, без перескока белый/тёмный по яркости оттенка
	end
	local a = fx.ActiveAccent
	local isLight = (a.R * 0.299 + a.G * 0.587 + a.B * 0.114) > 0.65
	return isLight and Color3.fromRGB(15, 16, 20) or Color3.new(1, 1, 1)
end
-- при смене темы / движении ползунков палитры / Chroma: включённые тумблеры перекрашивают кружок по яркости Accent
table.insert(themeSteps, function()
	local col = fx.knobOnColor()
	for _, s in ipairs(fx.switches) do
		if s.on and s.knob.Parent then
			s.knob.BackgroundColor3 = col
			if fx.chroma.on and s.track.Parent then
				s.track.BackgroundColor3 = fx.ActiveAccent -- напрямую, без твинов
			end
		end
	end
end)

local function makeSwitch(parent, onClick, privateOnly)
	local track = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(42, 22),
		BackgroundColor3 = SW_OFF,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
	}, parent)
	corner(track, 11)
	stroke(track, C.white, 1, 0.9)
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 3, 0.5, 0),
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = SW_KNOB_OFF,
		BorderSizePixel = 0,
	}, track)
	corner(knob, 8)

	local sw = { on = false, track = track, knob = knob }
	table.insert(fx.switches, sw)
	local locked = privateOnly and CurrentPlan == "Free"
	if locked then
		fx.privateBadge(parent, -50) -- бейдж слева от тумблера
		track.BackgroundTransparency = 0.35
	end
	function sw.set(v, instant)
		sw.on = v
		local trackCol = v and fx.ActiveAccent or SW_OFF
		local knobCol = v and fx.knobOnColor() or SW_KNOB_OFF
		local knobPos = v and UDim2.new(0, 23, 0.5, 0) or UDim2.new(0, 3, 0.5, 0)
		if sw.trackTw then
			sw.trackTw:Cancel()
			sw.trackTw = nil
		end
		if instant then
			track.BackgroundColor3 = trackCol
			knob.BackgroundColor3 = knobCol
			knob.Position = knobPos
		elseif v and fx.chroma.on then
			-- Chroma Mode: заливку включённого тумблера не твиним (её каждый шаг красит themeSteps из ActiveAccent)
			track.BackgroundColor3 = trackCol
			tween(knob, { BackgroundColor3 = knobCol, Position = knobPos }, 0.2)
		else
			sw.trackTw = tween(track, { BackgroundColor3 = trackCol }, 0.2)
			tween(knob, { BackgroundColor3 = knobCol, Position = knobPos }, 0.2)
		end
	end
	connect(track.MouseButton1Click, function()
		if locked then
			fx.gate(true)
			return
		end
		local before = sw.on
		onClick()
		-- звук тумблера по итоговому состоянию: ON = 1.15, OFF = 0.9 (если клик ничего не изменил - тишина)
		if sw.on ~= before then
			sfx.toggle(sw.on)
		end
	end)
	return sw
end

-- Watermark: строка с переключателем в карточке General (под Menu Toggle Key). По умолчанию включён.
do
	local wmToggleRow = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, LayoutOrder = 1 }, bodyGeneral)
	new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "Watermark",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, wmToggleRow)
	wmSwitch = makeSwitch(wmToggleRow, function()
		setWatermark(not wmEnabled)
		notifyToggle("Watermark", wmEnabled)
	end)
	wmSwitch.set(wmEnabled, true)
	-- включённый переключатель следует за акцентом темы (в том числе при движении ползунков ColorPicker)
	table.insert(themeSteps, function()
		if wmSwitch and wmSwitch.on then
			wmSwitch.track.BackgroundColor3 = live.accent
		end
	end)
end

-- Low Graphics / FPS Boost: строка с переключателем в карточке General (под Watermark). По умолчанию выключен.
do
	local row = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, LayoutOrder = 1 }, bodyPerf)
	new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0.6, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "Low Graphics / FPS Boost",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	lowSwitch = makeSwitch(row, function()
		setLowGraphics(not lowGfx.on)
		Notify("FPS Boost", lowGfx.on and "Low graphics mode enabled" or "Default graphics restored", 3)
	end)
	lowSwitch.set(lowGfx.on, true)
	table.insert(themeSteps, function()
		if lowSwitch and lowSwitch.on then
			lowSwitch.track.BackgroundColor3 = live.accent
		end
	end)
end

-- Координаты указателя в системе ScreenGui с IgnoreGuiInset = true (с учётом UIScale окна: берём AbsolutePosition/AbsoluteSize)
local function pointerPos(input)
	if input.UserInputType == Enum.UserInputType.Touch then
		local inset = gui.IgnoreGuiInset and GuiService:GetGuiInset() or Vector2.zero
		return Vector2.new(input.Position.X, input.Position.Y) + inset
	end
	return UIS:GetMouseLocation()
end

-- Перетаскиваемая область: onDrag(x, y) получает позицию курсора внутри frame в долях 0..1.
-- Все события идут через connect(), поэтому Unload их отключает.
local function makeDragArea(frame, onDrag, onEnd)
	frame.Active = true -- не пропускаем ввод к ScrollingFrame под ним
	local dragging = false
	local function update(input)
		local p = pointerPos(input)
		local ap, as = frame.AbsolutePosition, frame.AbsoluteSize
		if as.X <= 0 or as.Y <= 0 then
			return
		end
		onDrag(math.clamp((p.X - ap.X) / as.X, 0, 1), math.clamp((p.Y - ap.Y) / as.Y, 0, 1))
	end
	connect(frame.InputBegan, function(input)
		if isPointer(input) then
			dragging = true
			pickerBusy = true
			work.ScrollingEnabled = false -- чтобы на тачскрине не скроллилась рабочая область
			update(input)
		end
	end)
	connect(UIS.InputChanged, function(input)
		if dragging and isMove(input) then
			update(input)
		end
	end)
	connect(UIS.InputEnded, function(input)
		if dragging and isPointer(input) then
			dragging = false
			pickerBusy = false
			work.ScrollingEnabled = true
			if onEnd then
				onEnd()
			end
		end
	end)
end

-- FPS Cap / Unlock FPS: слайдер 60..360 в карточке General (под Low Graphics). 360 = Unlimited.
-- Во время перетаскивания меняется только подпись, лимит применяется при отпускании.
do
	local row = new("Frame", { Size = UDim2.new(1, 0, 0, 52), BackgroundTransparency = 1, LayoutOrder = 2 }, bodyPerf)
	new("TextLabel", {
		Position = UDim2.new(0, 0, 0, 0),
		Size = UDim2.new(0.6, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = "FPS Cap / Unlock FPS",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	local valueLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0.4, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = fpsCap >= FPS_MAX and NUM.num("Unlimited") or NUM.fmt(fpsText(fpsCap)),
		FontFace = NUM.font,
		RichText = true,
		TextSize = 13,
		TextColor3 = live.accent,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, row)
	bind(valueLabel, "TextColor3", "accent")

	local hit = new("Frame", {
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
	}, row)
	local track = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = C.white,
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
	}, hit)
	corner(track, 3)
	local fill = new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = live.accent,
		BorderSizePixel = 0,
	}, track)
	corner(fill, 3)
	bind(fill, "BackgroundColor3", "accent")
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = C.white,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, track)
	corner(knob, 7)
	bind(stroke(knob, live.accent, 2, 0), "Color", "accent")

	local function paint(v)
		local f = (v - FPS_MIN) / (FPS_MAX - FPS_MIN)
		NUM.set(valueLabel, fpsText(v), v >= FPS_MAX)
		fill.Size = UDim2.fromScale(f, 1)
		knob.Position = UDim2.new(f, 0, 0.5, 0)
	end
	fpsSlider = { set = paint }
	paint(fpsCap)

	local pending
	makeDragArea(hit, function(x)
		local v = math.floor(FPS_MIN + x * (FPS_MAX - FPS_MIN) + 0.5)
		for _, p in ipairs(FPS_PRESETS) do
			if math.abs(v - p) <= 4 then
				v = p
				break
			end
		end
		pending = v
		paint(v)
	end, function()
		if pending then
			local v = pending
			pending = nil
			applyFpsCap(v)
		end
	end)
end

-- UI Sounds: строка с переключателем в карточке Scale & Audio (под UI Scale). Включён по умолчанию.
-- Управляет ВСЕМИ звуками меню: вкладки, тумблеры и кнопки, списки, уведомления, Key System (sfx.enabled).
do
	local row = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, LayoutOrder = 2 }, bodyScale)
	new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0.6, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "UI Sounds",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	local sw
	sw = makeSwitch(row, function()
		sfx.enabled = not sfx.enabled
		sw.set(sfx.enabled)
		notifyToggle("UI Sounds", sfx.enabled)
	end)
	sw.set(sfx.enabled, true)
	table.insert(themeSteps, function()
		if sw.on then
			sw.track.BackgroundColor3 = live.accent
		end
	end)
end

-- UI Scale: слайдер 85%..125% (шаг 1%, по умолчанию 100%) в карточке Scale & Audio. Меняет масштаб главного окна
-- (множитель fx.userScale в applyScale, поверх подгонки под экран). Масштаб применяется в реальном времени, пока ползунок
-- тянется: каждое новое значение запускает короткий твин (0.1 сек, Quad Out), поэтому окно плавно растёт/уменьшается под курсором.
do
	local SC_MIN, SC_MAX, SC_STEP = 85, 125, 1
	local row = new("Frame", { Size = UDim2.new(1, 0, 0, 52), BackgroundTransparency = 1, LayoutOrder = 1 }, bodyScale)
	new("TextLabel", {
		Size = UDim2.new(0.6, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = "UI Scale",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	local valueLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0.4, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = NUM.fmt("100%"),
		FontFace = NUM.font,
		RichText = true,
		TextSize = 13,
		TextColor3 = live.accent,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, row)
	bind(valueLabel, "TextColor3", "accent")

	local hit = new("Frame", {
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
	}, row)
	local track = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = C.white,
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
	}, hit)
	corner(track, 3)
	local fill = new("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = live.accent,
		BorderSizePixel = 0,
	}, track)
	corner(fill, 3)
	bind(fill, "BackgroundColor3", "accent")
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = C.white,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, track)
	corner(knob, 7)
	bind(stroke(knob, live.accent, 2, 0), "Color", "accent")

	local function paint(v)
		local f = (v - SC_MIN) / (SC_MAX - SC_MIN)
		NUM.set(valueLabel, v .. "%")
		fill.Size = UDim2.fromScale(f, 1)
		knob.Position = UDim2.new(f, 0, 0.5, 0)
	end
	paint(100)

	-- NumberValue в gui: твин плавно меняет множитель, Changed пересчитывает UIScale окна (удаляется вместе с gui при Unload)
	local scaleValue = new("NumberValue", { Name = "UiScale", Value = 1 }, gui)
	connect(scaleValue.Changed, function(v)
		fx.userScale = v
		applyScale()
	end)

	-- каждое изменение значения: отменяем предыдущий твин и запускаем новый короткий (множитель идёт в UIScale окна через applyScale)
	local scaleTween, lastTarget
	local function applyTarget(v)
		if v == lastTarget then
			return
		end
		lastTarget = v
		if scaleTween then
			scaleTween:Cancel()
		end
		scaleTween = TweenService:Create(scaleValue, TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = v / 100 })
		scaleTween:Play()
	end
	makeDragArea(hit, function(x)
		local v = SC_MIN + math.floor(x * (SC_MAX - SC_MIN) / SC_STEP + 0.5) * SC_STEP
		v = math.clamp(v, SC_MIN, SC_MAX)
		paint(v)
		applyTarget(v)
	end)
end

-- Anti-AFK: защита от кика за бездействие (20 минут). Когда Roblox шлёт LocalPlayer.Idled, имитируем ввод через VirtualUser.
-- Подключение одно и живёт до Unload (connect), а сам переключатель просто включает и выключает реакцию на Idled.
do
	local VirtualUser = game:GetService("VirtualUser")
	local afk = { on = false }

	new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Text = "Prevents the idle kick by simulating input when Roblox marks you as AFK.",
		FontFace = F_MED,
		TextSize = 12,
		TextColor3 = C.dim,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 0,
	}, bodyAfk)

	connect(lp.Idled, function()
		if not afk.on then
			return
		end
		pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new())
		end)
	end)

	local row = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, LayoutOrder = 1 }, bodyAfk)
	new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0.6, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "Enable Anti-AFK",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	local sw
	sw = makeSwitch(row, function()
		afk.on = not afk.on
		sw.set(afk.on)
		notifyToggle("Anti-AFK", afk.on)
	end)
	sw.set(afk.on, true)
	table.insert(themeSteps, function()
		if sw.on then
			sw.track.BackgroundColor3 = live.accent
		end
	end)
end

-- ColorPicker темы: квадрат Saturation/Value, ползунок Hue, превью, HEX и Reset.
-- Редактирует 1 из 4 ролей (accent/bg/panel/activeText) - переключается кликом по свотчам сверху.
-- swatchBoxes: role -> { box = превью-кнопка, stroke = её UIStroke для подсветки выбора }
local function makeColorPicker(parent, key, swatchBoxes, order)
	local defaults = {}
	for _, r in ipairs(EDITABLE_ROLES) do
		defaults[r] = THEMES[key][r]
	end

	local currentRole = "accent"
	local h, s, v = defaults[currentRole]:ToHSV()

	local box = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, parent)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10) }, box)

	local titleLabel = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 12),
		BackgroundTransparency = 1,
		Text = ROLE_TITLES[currentRole],
		FontFace = F_BOLD,
		TextSize = 10.5,
		TextColor3 = C.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 0,
	}, box)

	local area = new("Frame", { Size = UDim2.new(1, 0, 0, 110), BackgroundTransparency = 1, LayoutOrder = 1 }, box)

	-- квадрат Saturation (слева направо) / Value (сверху вниз)
	local sv = new("Frame", {
		Size = UDim2.new(1, -28, 1, 0),
		BackgroundColor3 = Color3.fromHSV(h, 1, 1),
		BorderSizePixel = 0,
	}, area)
	corner(sv, 6)
	stroke(sv, C.white, 1, 0.88)
	local satLayer = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.white,
		BorderSizePixel = 0,
		ZIndex = 1,
	}, sv)
	corner(satLayer, 6)
	new("UIGradient", { Transparency = seq({ 0, 0 }, { 1, 1 }) }, satLayer)
	local valLayer = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		ZIndex = 2,
	}, sv)
	corner(valLayer, 6)
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 1 }, { 1, 0 }) }, valLayer)
	local svCursor = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = Color3.fromHSV(h, s, v),
		BorderSizePixel = 0,
		ZIndex = 3,
	}, sv)
	corner(svCursor, 6)
	stroke(svCursor, C.white, 2, 0)
	local svHit = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 4 }, sv)

	-- полоска Hue (радуга сверху вниз)
	local hue = new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0, 18, 1, 0),
		BackgroundColor3 = C.white,
		BorderSizePixel = 0,
	}, area)
	corner(hue, 6)
	local keys = {}
	for i = 0, 6 do
		table.insert(keys, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV((i / 6) % 1, 1, 1)))
	end
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(keys) }, hue)
	local hueCursor = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.new(1, 6, 0, 8),
		BackgroundColor3 = Color3.fromHSV(h, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 3,
	}, hue)
	corner(hueCursor, 4)
	stroke(hueCursor, C.white, 2, 0)
	local hueHit = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 4 }, hue)

	-- превью, HEX и Reset
	local info = new("Frame", { Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1, LayoutOrder = 2 }, box)
	local preview = new("Frame", {
		Size = UDim2.fromOffset(30, 30),
		BackgroundColor3 = Color3.fromHSV(h, s, v),
		BorderSizePixel = 0,
	}, info)
	corner(preview, 6)
	stroke(preview, C.white, 1, 0.85)
	local hexLabel = new("TextLabel", {
		Position = UDim2.new(0, 42, 0, 0),
		Size = UDim2.new(1, -120, 1, 0),
		BackgroundTransparency = 1,
		Text = "",
		FontFace = F_MONO,
		TextSize = 13,
		TextColor3 = C.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, info)
	local resetBtn = fx.glowButton(info, {
		text = "Reset",
		anchor = Vector2.new(1, 0.5),
		position = UDim2.new(1, 0, 0.5, 0),
		size = UDim2.fromOffset(64, 28),
		radius = 6,
		font = F_MED,
		neutral = true, -- серебристый блик, на hover подсвечивается цветом темы
		glowT = 0.84,
		lineT = 0.3,
		lineB = 0.85,
		sound = false, -- звук уже есть в MouseButton1Click ниже
	})

	-- обновляет весь интерфейс пикера из h, s, v, красит превью выбранного свотча и возвращает цвет
	local function refresh()
		local color = Color3.fromHSV(h, s, v)
		sv.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
		svCursor.Position = UDim2.new(s, 0, 1 - v, 0)
		svCursor.BackgroundColor3 = color
		hueCursor.Position = UDim2.new(0.5, 0, h, 0)
		hueCursor.BackgroundColor3 = Color3.fromHSV(h, 1, 1)
		preview.BackgroundColor3 = color
		swatchBoxes[currentRole].box.BackgroundColor3 = color
		hexLabel.Text = string.format(
			"#%02X%02X%02X",
			math.floor(color.R * 255 + 0.5),
			math.floor(color.G * 255 + 0.5),
			math.floor(color.B * 255 + 0.5)
		)
		return color
	end
	refresh()

	-- яркая акцентная обводка только у свотча текущей редактируемой роли
	local function highlightSelection()
		local ring = THEMES[key].accent
		for r, entry in pairs(swatchBoxes) do
			local on = r == currentRole
			tween(entry.stroke, {
				Color = on and ring or C.white,
				Transparency = on and 0 or 0.85,
				Thickness = on and 2 or 1,
			}, 0.15)
		end
	end
	highlightSelection()

	-- переключение редактируемой роли: своя подпись, свои h/s/v из текущего цвета роли, своя подсветка свотча
	local function selectRole(role)
		if role == currentRole or not swatchBoxes[role] then
			return
		end
		currentRole = role
		titleLabel.Text = ROLE_TITLES[role] .. ((fx.chroma.on and role == "accent") and "  -  LOCKED (CHROMA MODE)" or "")
		h, s, v = THEMES[key][role]:ToHSV()
		refresh()
		highlightSelection()
	end

	-- пока включён Chroma Mode, Accent крутится сам: ручная правка цвета Accent временно отключена
	local function chromaLocked()
		return fx.chroma.on and currentRole == "accent"
	end
	local function paintTitle()
		titleLabel.Text = ROLE_TITLES[currentRole] .. (chromaLocked() and "  -  LOCKED (CHROMA MODE)" or "")
	end
	paintTitle()
	table.insert(fx.chroma.listeners, paintTitle)

	makeDragArea(svHit, function(x, y)
		if chromaLocked() then
			return
		end
		s, v = x, 1 - y
		setThemeColor(key, currentRole, refresh())
	end)
	makeDragArea(hueHit, function(_, y)
		if chromaLocked() then
			return
		end
		h = y
		setThemeColor(key, currentRole, refresh())
	end)

	connect(resetBtn.MouseButton1Click, function()
		sfx.play("button")
		-- Reset откатывает ВСЕ 4 цвета темы к дефолту, не только текущую редактируемую роль
		for _, r in ipairs(EDITABLE_ROLES) do
			THEMES[key][r] = defaults[r]
			swatchBoxes[r].box.BackgroundColor3 = defaults[r]
		end
		h, s, v = defaults[currentRole]:ToHSV()
		refresh()
		if key == currentThemeKey then
			transitionTo(key) -- плавный откат всей темы к дефолту
		end
	end)

	return { selectRole = selectRole }
end

-- Строки Chroma Mode в карточке темы: тумблер и компактный слайдер Chroma Speed (0.1 - 2.0, по умолчанию 0.5).
-- Состояние общее для всех карточек (fx.chroma), поэтому виджеты всех карточек синхронизируются.
fx.chroma.build = function(body, order)
	local ch = fx.chroma
	local SP_MIN, SP_MAX, SP_STEP = 0.1, 2.0, 0.1

	local trow = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, LayoutOrder = order }, body)
	new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0.7, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "Chroma Mode",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, trow)
	local sw = makeSwitch(trow, function()
		ch.set(not ch.on)
	end)
	sw.set(ch.on, true)
	-- включённый тумблер следует за Accent (в том числе в Chroma Mode)
	table.insert(themeSteps, function()
		if sw.on then
			sw.track.BackgroundColor3 = live.accent
		end
	end)

	local row = new("Frame", { Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, LayoutOrder = order + 1 }, body)
	new("TextLabel", {
		Size = UDim2.new(0.6, 0, 0, 18),
		BackgroundTransparency = 1,
		Text = "Chroma Speed",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	local valueLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0.4, 0, 0, 18),
		BackgroundTransparency = 1,
		Text = "",
		FontFace = NUM.font,
		RichText = true,
		TextSize = 13,
		TextColor3 = live.accent,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, row)
	bind(valueLabel, "TextColor3", "accent")
	local hit = new("Frame", { Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1 }, row)
	local track = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = C.white,
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
	}, hit)
	corner(track, 3)
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = live.accent, BorderSizePixel = 0 }, track)
	corner(fill, 3)
	bind(fill, "BackgroundColor3", "accent")
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = C.white,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, track)
	corner(knob, 7)
	bind(stroke(knob, live.accent, 2, 0), "Color", "accent")

	local function paint()
		local f = math.clamp((ch.speed - SP_MIN) / (SP_MAX - SP_MIN), 0, 1)
		fill.Size = UDim2.fromScale(f, 1)
		knob.Position = UDim2.new(f, 0, 0.5, 0)
		NUM.set(valueLabel, string.format("%.1f", ch.speed))
	end
	paint()
	makeDragArea(hit, function(x)
		local v = math.floor((SP_MIN + x * (SP_MAX - SP_MIN)) / SP_STEP + 0.5) * SP_STEP
		v = math.clamp(math.floor(v * 10 + 0.5) / 10, SP_MIN, SP_MAX)
		if v ~= ch.speed then
			ch.speed = v
			for _, u in ipairs(ch.ui) do
				u.paint()
			end
		end
	end)
	table.insert(ch.ui, { sw = sw, paint = paint })
end

local function createThemeCard(key, tabIndex, description)
	local t = THEMES[key]
	local body = createCard(colLeft, t.name, {}, function(_, page, ti)
		return page == "Themes" and ti == tabIndex
	end)

	new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Text = description,
		FontFace = F_MED,
		TextSize = 12,
		TextColor3 = C.dim,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 1,
	}, body)

	-- палитра темы: 4 кликабельные кнопки выбора редактируемого цвета (Accent/Window/Cards/Text)
	local row = new("Frame", { Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, LayoutOrder = 2 }, body)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 10),
	}, row)
	local swatchDefs = { { "Accent", "accent" }, { "Window", "bg" }, { "Cards", "panel" }, { "Text", "activeText" } }
	local swatchBoxes = {} -- role -> { box = кнопка-превью, stroke = её UIStroke для подсветки выбора }
	for i, def in ipairs(swatchDefs) do
		local label, role = def[1], def[2]
		local item = new("Frame", { Size = UDim2.fromOffset(58, 44), BackgroundTransparency = 1, LayoutOrder = i }, row)
		local box = new("TextButton", {
			Size = UDim2.new(1, 0, 0, 24),
			BackgroundColor3 = t[role],
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
		}, item)
		corner(box, 6)
		local bStroke = stroke(box, C.white, 1, 0.85)
		swatchBoxes[role] = { box = box, stroke = bStroke }
		new("TextLabel", {
			Position = UDim2.new(0, 0, 0, 29),
			Size = UDim2.new(1, 0, 0, 12),
			BackgroundTransparency = 1,
			Text = label,
			FontFace = F_MED,
			TextSize = 10,
			TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, item)
	end

	divider(body, { Size = UDim2.new(1, 0, 0, 1), LayoutOrder = 3 })

	-- строка с переключателем
	local trow = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, LayoutOrder = 4 }, body)
	local status = new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0.6, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "Enable theme",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, trow)
	local sw = makeSwitch(trow, function()
		applyTheme(key) -- повторный клик по уже активной теме ничего не делает: одна тема всегда включена
	end)
	themeSwitches[key] = { sw = sw, label = status }

	-- Chroma Mode и Chroma Speed вынесены в отдельную карточку справа (одна на все темы), здесь остаются описание, плашки, Active и ColorPicker
	divider(body, { Size = UDim2.new(1, 0, 0, 1), LayoutOrder = 5 })
	local picker = makeColorPicker(body, key, swatchBoxes, 9)
	for role, entry in pairs(swatchBoxes) do
		connect(entry.box.MouseButton1Click, function()
			picker.selectRole(role)
		end)
	end
end

createThemeCard("sakura", 1, "Soft pastel sakura-pink glow on a deep velvet-obsidian base.")
createThemeCard("carbon", 2, "Pure carbon-black minimalism with crisp monochrome contrast.")
createThemeCard("emerald", 3, "Clean emerald-mint luminescence on a deep forest-charcoal base.")
createThemeCard("arctic", 4, "Crisp ice-cyan luminescence on a deep slate-midnight base.")
createThemeCard("amethyst", 5, "Rich neon amethyst glow on a deep obsidian-violet base.")

-- Взаимоисключение: включённым выглядит только переключатель активной темы
local function syncThemeSwitches(key, instant)
	for k, s in pairs(themeSwitches) do
		local on = (k == key)
		s.sw.set(on, instant)
		s.label.Text = on and "Active" or "Enable theme"
		local col = on and live.accent or C.muted
		if instant then
			s.label.TextColor3 = col
		else
			tween(s.label, { TextColor3 = col }, 0.2)
		end
	end
end
table.insert(themeListeners, function(key)
	syncThemeSwitches(key, false)
end)
-- пока идёт переход, включённый переключатель и подпись следуют за цветом акцента
table.insert(themeSteps, function()
	for _, s in pairs(themeSwitches) do
		if s.sw.on then
			s.sw.track.BackgroundColor3 = live.accent
			s.label.TextColor3 = live.accent
		end
	end
end)
syncThemeSwitches(currentThemeKey, true)

-- Правая колонка Settings > Themes: две карточки, общие для всех подвкладок тем (page == "Themes", любая подвкладка).
-- Chroma и прозрачность не зависят от выбранной темы: они работают поверх активной темы, поэтому карточки не дублируются.
do
	local function themesPage(_, page)
		return page == "Themes"
	end

	-- ВЕРХНЯЯ КАРТОЧКА: Chroma / Rainbow (тумблер Chroma Mode + слайдер Chroma Speed 0.1..2.0, по умолчанию 0.5).
	-- Режим крутит Accent по спектру, а через него - рамки, частицы, бегущие градиенты и индикаторы (см. раздел CHROMA).
	local bodyChroma = createCard(colRight, "Chroma / Rainbow", {}, themesPage)
	fx.chroma.build(bodyChroma, 1)

	-- НИЖНЯЯ КАРТОЧКА: Appearance (только Window Transparency)
	local bodyLook = createCard(colRight, "Appearance", {}, themesPage)

	-- Window Transparency: 0..35%, шаг 1%, по умолчанию 4%. Красит фон окна и сайдбара (карточки остаются плотными)
	local WT_MIN, WT_MAX, WT_DEFAULT = 0, 35, 4
	local alphaPct = WT_DEFAULT

	local function applyAlpha(pct)
		alphaPct = pct
		local a = pct / 100
		window.BackgroundTransparency = a
		sidebar.BackgroundTransparency = a
	end

	local row = new("Frame", { Size = UDim2.new(1, 0, 0, 52), BackgroundTransparency = 1, LayoutOrder = 1 }, bodyLook)
	new("TextLabel", {
		Size = UDim2.new(0.6, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = "Window Transparency",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	local valueLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0.4, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = "",
		FontFace = NUM.font,
		RichText = true,
		TextSize = 13,
		TextColor3 = live.accent,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, row)
	bind(valueLabel, "TextColor3", "accent")
	local hit = new("Frame", { Position = UDim2.fromOffset(0, 30), Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1 }, row)
	local track = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = C.white,
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
	}, hit)
	corner(track, 3)
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = live.accent, BorderSizePixel = 0 }, track)
	corner(fill, 3)
	bind(fill, "BackgroundColor3", "accent")
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = C.white,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, track)
	corner(knob, 7)
	bind(stroke(knob, live.accent, 2, 0), "Color", "accent")
	local function paint(v)
		local f = (v - WT_MIN) / (WT_MAX - WT_MIN)
		fill.Size = UDim2.fromScale(f, 1)
		knob.Position = UDim2.new(f, 0, 0.5, 0)
		NUM.set(valueLabel, v .. "%")
	end
	paint(alphaPct)
	-- прозрачность меняет только цвет фона (не размеры), поэтому применяется сразу во время перетаскивания
	makeDragArea(hit, function(x)
		local v = math.clamp(math.floor(WT_MIN + x * (WT_MAX - WT_MIN) + 0.5), WT_MIN, WT_MAX)
		if v ~= alphaPct then
			paint(v)
			applyAlpha(v)
		end
	end)

	applyAlpha(WT_DEFAULT) -- стартовые 4%: окно чуть прозрачнее сплошного
end
-- =============================================================

local function makeButton(parent, text, layoutOrder, width, onClick, privateOnly)
	local BG, BG_HOVER = Color3.fromRGB(30, 32, 40), Color3.fromRGB(40, 43, 54)
	local btn = new("TextButton", {
		Size = typeof(width) == "UDim2" and width or UDim2.fromOffset(width, 32),
		BackgroundColor3 = BG,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = text,
		FontFace = F_MED,
		TextSize = 13,
		TextColor3 = C.muted,
		LayoutOrder = layoutOrder,
	}, parent)
	corner(btn, 6)
	local st = stroke(btn, C.white, 1, 0.9)
	if privateOnly and CurrentPlan == "Free" then
		fx.privateBadge(btn, -8)
	end
	-- при наведении: рамка и текст подсвечиваются цветом Accent текущей темы
	connect(btn.MouseEnter, function()
		tween(btn, { BackgroundColor3 = BG_HOVER, TextColor3 = live.accent }, 0.15)
		tween(st, { Transparency = 0.3, Color = live.accent }, 0.15)
	end)
	connect(btn.MouseLeave, function()
		tween(btn, { BackgroundColor3 = BG, TextColor3 = C.muted }, 0.15)
		tween(st, { Transparency = 0.9, Color = C.white }, 0.15)
	end)
	connect(btn.MouseButton1Click, function()
		if privateOnly and CurrentPlan == "Free" then
			fx.gate(true)
			return
		end
		sfx.play("button") -- обычная кнопка
		onClick()
	end)
	return btn
end

-- ======== WORLD (Category 2 > World) ========
-- Редактор визуалов мира. Карточки видны ТОЛЬКО на странице World, подвкладка Main (на остальных Visible = false).
-- Каждый эффект создаётся при включении своего переключателя и полностью откатывается при выключении и при Unload.
-- Все события идут через connect(), поэтому Unload их отключает; сброс мира делает worldReset() (вызывается из unload()).
-- Весь блок обёрнут в функцию: у главного чанка лимит ~200 локальных переменных (регистров), а у этого скрипта их и так почти 200.
;(function()
local Workspace = game:GetService("Workspace")

local DEFAULT_FACES = {
	Bk = "rbxasset://textures/sky/sky512_bk.tex",
	Dn = "rbxasset://textures/sky/sky512_dn.tex",
	Ft = "rbxasset://textures/sky/sky512_ft.tex",
	Lf = "rbxasset://textures/sky/sky512_lf.tex",
	Rt = "rbxasset://textures/sky/sky512_rt.tex",
	Up = "rbxasset://textures/sky/sky512_up.tex",
}
-- Пресеты неба:
--   faces  - готовые текстуры граней;  model - ID модели неба (грузится через game:GetObjects, грани копируются из Sky);
--   atmo   - необязательная мягкая атмосфера пресета (применяется, пока карточка ATMOSPHERE выключена);
--   fog    - туман пресета в Lighting;  noCelestial - без солнца, луны и звёзд.
local SKY_PRESETS = {
	["Default"] = { faces = DEFAULT_FACES },
	["Sakura"] = {
		model = 107689530722174,
		atmo = { Color = Color3.fromRGB(255, 196, 220), Decay = Color3.fromRGB(255, 170, 205), Glare = 0.4, Haze = 1.2, Density = 0.25, Offset = 0 },
	},
}
local SKY_ORDER = { "Default", "Sakura" }
local SKY_FACE_PROPS = { Bk = "SkyboxBk", Dn = "SkyboxDn", Ft = "SkyboxFt", Lf = "SkyboxLf", Rt = "SkyboxRt", Up = "SkyboxUp" }
local DEFAULT_SUN = "rbxasset://sky/sun.jpg"
local DEFAULT_MOON = "rbxasset://sky/moon.jpg"
local PARTICLE_CLASSES = { ParticleEmitter = true, Trail = true, Smoke = true, Fire = true, Sparkles = true }

local function wGet(obj, prop)
	local ok, v = pcall(function()
		return obj[prop]
	end)
	if ok then
		return v
	end
	return nil
end

local function wSetIf(obj, prop, value)
	pcall(function()
		if obj[prop] ~= value then
			obj[prop] = value
		end
	end)
end

local hasShadowColor = wGet(Lighting, "ShadowColor") ~= nil
local wModelCache = {} -- ID модели неба -> таблица граней
local wCustomFaces = nil -- грани, применённые через Custom Sky ID

-- Состояние (значения по умолчанию из ТЗ). Custom Lighting стартует с текущих значений игры.
local WS = {
	Particles = false, -- включено = все частицы отключены
	RemoveFog = false,
	Fullbright = false,
	CustomTime = false,
	Time = 12,
	CC = { On = false, Brightness = 0.30, Contrast = 0.60, Saturation = -0.30, Tint = Color3.fromRGB(255, 255, 255) },
	Bloom = { On = false, Intensity = 0.20, Size = 24, Threshold = 1.50 },
	Atmo = {
		On = false,
		Color = Color3.fromRGB(255, 255, 255),
		Decay = Color3.fromRGB(128, 128, 128),
		Glare = 0.14, Haze = 10, Density = 0.40, Offset = 0,
	},
	Light = {
		On = false,
		Ambient = Lighting.Ambient,
		ColorShift_Bottom = Lighting.ColorShift_Bottom,
		ColorShift_Top = Lighting.ColorShift_Top,
		EnvironmentDiffuseScale = Lighting.EnvironmentDiffuseScale,
		EnvironmentSpecularScale = Lighting.EnvironmentSpecularScale,
		OutdoorAmbient = Lighting.OutdoorAmbient,
		ShadowColor = wGet(Lighting, "ShadowColor") or Color3.fromRGB(178, 178, 178),
		ShadowSoftness = Lighting.ShadowSoftness,
	},
	Sky = { On = false, Preset = "Default", MoonSize = 11, SunSize = 21, StarCount = 3000, DisableClouds = false, DisableSun = false },
}

----------------------------------------------------------------------
-- Логика мира
----------------------------------------------------------------------
-- Lighting: wManaged = свойства, которые мы сейчас перезаписываем; wSaved = их исходные значения
local wManaged, wSaved = {}, {}

local function applyWorldLighting()
	local t = {}
	local pr = WS.Sky.On and SKY_PRESETS[WS.Sky.Preset]
	if pr and pr.fog then -- туман пресета (Silent Hill)
		t.FogColor = pr.fog.Color
		t.FogStart = pr.fog.Start
		t.FogEnd = pr.fog.End
	end
	if WS.RemoveFog then
		t.FogEnd = 9e9
	end
	if WS.Fullbright then
		t.Ambient = Color3.fromRGB(255, 255, 255)
		t.Brightness = 2
		t.GlobalShadows = false
	end
	if WS.CustomTime then
		t.ClockTime = WS.Time
	end
	if WS.Light.On then -- Custom Lighting перекрывает Fullbright по Ambient
		for k, v in pairs(WS.Light) do
			if k ~= "On" and (k ~= "ShadowColor" or hasShadowColor) then
				t[k] = v
			end
		end
	end
	for k in pairs(wManaged) do -- вернуть то, что больше не управляется
		if t[k] == nil then
			wSetIf(Lighting, k, wSaved[k])
			wSaved[k] = nil
		end
	end
	for k, v in pairs(t) do
		if wSaved[k] == nil then
			wSaved[k] = wGet(Lighting, k)
		end
		wSetIf(Lighting, k, v)
	end
	wManaged = t
end

local function wEnsure(class, name)
	local o = Lighting:FindFirstChild(name)
	if o and o.ClassName ~= class then
		o:Destroy()
		o = nil
	end
	if not o then
		o = new(class, { Name = name }, Lighting)
	end
	return o
end

local function wDestroy(name)
	local o = Lighting:FindFirstChild(name)
	if o then
		o:Destroy()
	end
end

local function applyWorldCC()
	if WS.CC.On then
		local e = wEnsure("ColorCorrectionEffect", "WV_ColorCorrection")
		e.Enabled = not lowGfx.on -- в режиме Low Graphics постэффекты остаются выключенными
		e.Brightness = WS.CC.Brightness
		e.Contrast = WS.CC.Contrast
		e.Saturation = WS.CC.Saturation
		e.TintColor = WS.CC.Tint
	else
		wDestroy("WV_ColorCorrection")
	end
end

local function applyWorldBloom()
	if WS.Bloom.On then
		local e = wEnsure("BloomEffect", "WV_Bloom")
		e.Enabled = not lowGfx.on
		e.Intensity = WS.Bloom.Intensity
		e.Size = WS.Bloom.Size
		e.Threshold = WS.Bloom.Threshold
	else
		wDestroy("WV_Bloom")
	end
end

-- Игровые Atmosphere / Sky на время работы прячем (Parent = nil) и возвращаем при выключении
local wStashAtmo, wStashSky = {}, {}
local function wStash(class, ourName, store)
	for _, c in ipairs(Lighting:GetChildren()) do
		if c:IsA(class) and c.Name ~= ourName then
			table.insert(store, c)
			c.Parent = nil
		end
	end
end
local function wUnstash(store)
	for _, c in ipairs(store) do
		c.Parent = Lighting
	end
	table.clear(store)
end

-- Что сейчас показывать в Atmosphere: свои настройки карточки, иначе мягкая атмосфера пресета неба, иначе ничего
local function wAtmoTarget()
	if WS.Atmo.On then
		return WS.Atmo
	end
	if WS.Sky.On then
		local p = SKY_PRESETS[WS.Sky.Preset]
		if p and p.atmo then
			return p.atmo
		end
	end
	return nil
end

local function applyWorldAtmo()
	local src = wAtmoTarget()
	if src then
		wStash("Atmosphere", "WV_Atmosphere", wStashAtmo)
		local a = wEnsure("Atmosphere", "WV_Atmosphere")
		a.Color = src.Color
		a.Decay = src.Decay
		a.Glare = src.Glare
		a.Haze = src.Haze
		a.Density = src.Density
		a.Offset = src.Offset
	else
		wDestroy("WV_Atmosphere")
		wUnstash(wStashAtmo)
	end
end

local wCloudsOrig = nil
local function wSkyFaces()
	if WS.Sky.Preset == "Custom" and wCustomFaces then
		return wCustomFaces
	end
	local p = SKY_PRESETS[WS.Sky.Preset]
	if p then
		if p.model then
			return wModelCache[p.model] or DEFAULT_FACES -- пока модель грузится, показываем Default
		end
		if p.faces then
			return p.faces
		end
	end
	return DEFAULT_FACES
end

local function applyWorldSky()
	if WS.Sky.On then
		wStash("Sky", "WV_Sky", wStashSky)
		local sky = wEnsure("Sky", "WV_Sky")
		local faces = wSkyFaces()
		for face, prop in pairs(SKY_FACE_PROPS) do
			local id = faces[face]
			if id == nil then
				id = DEFAULT_FACES[face]
			end
			sky[prop] = id
		end
		local calm = SKY_PRESETS[WS.Sky.Preset] and SKY_PRESETS[WS.Sky.Preset].noCelestial
		sky.MoonAngularSize = WS.Sky.MoonSize
		sky.SunAngularSize = WS.Sky.SunSize
		sky.StarCount = calm and 0 or WS.Sky.StarCount
		sky.SunTextureId = (WS.Sky.DisableSun or calm) and "" or DEFAULT_SUN
		sky.MoonTextureId = calm and "" or DEFAULT_MOON
	else
		wDestroy("WV_Sky")
		wUnstash(wStashSky)
	end

	local clouds = Workspace.Terrain:FindFirstChildOfClass("Clouds")
	if WS.Sky.On and WS.Sky.DisableClouds and clouds then
		if wCloudsOrig == nil then
			wCloudsOrig = clouds.Enabled
		end
		clouds.Enabled = false
	elseif clouds and wCloudsOrig ~= nil then
		clouds.Enabled = wCloudsOrig
		wCloudsOrig = nil
	end

	applyWorldAtmo() -- атмосфера и туман зависят от выбранного пресета
	applyWorldLighting()
end

-- Particles / Trail / Smoke / Fire / Sparkles
local wPartOrig = setmetatable({}, { __mode = "k" })
local wPartConn
local function wPartDisable(i)
	if PARTICLE_CLASSES[i.ClassName] then
		if wPartOrig[i] == nil then
			wPartOrig[i] = i.Enabled
		end
		i.Enabled = false
	end
end
local function applyWorldParticles()
	if WS.Particles then
		if not wPartConn then
			for _, d in ipairs(Workspace:GetDescendants()) do
				wPartDisable(d)
			end
			wPartConn = connect(Workspace.DescendantAdded, wPartDisable)
		end
	elseif wPartConn then
		wPartConn:Disconnect()
		wPartConn = nil
		for i, en in pairs(wPartOrig) do
			if i.Parent then
				i.Enabled = en
			end
		end
		table.clear(wPartOrig)
	end
end

local function applyWorldAll()
	applyWorldParticles()
	applyWorldLighting()
	applyWorldCC()
	applyWorldBloom()
	applyWorldAtmo()
	applyWorldSky()
end

-- Если игра сама меняет свойства Lighting, возвращаем наши значения
connect(RunService.Heartbeat, function()
	for k, v in pairs(wManaged) do
		wSetIf(Lighting, k, v)
	end
end)

-- Полный сброс мира к исходным значениям (кнопка Unload)
worldReset = function()
	WS.Particles, WS.RemoveFog, WS.Fullbright, WS.CustomTime = false, false, false, false
	WS.CC.On, WS.Bloom.On, WS.Atmo.On, WS.Light.On, WS.Sky.On = false, false, false, false, false
	applyWorldAll()
end

----------------------------------------------------------------------
-- Элементы интерфейса (в стиле меню)
----------------------------------------------------------------------
local wpClose -- закрыть ColorPicker (объявлен заранее: используется правилом видимости)

local function worldOnly(_, page, tabIndex)
	local show = page == "World" and tabIndex == 1
	if not show and wpClose then
		wpClose()
	end
	return show
end

local function wRow(body, h)
	return new("Frame", { Size = UDim2.new(1, 0, 0, h or 32), BackgroundTransparency = 1, LayoutOrder = nx() }, body)
end

local function wLabel(row, text, widthScale)
	return new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(widthScale or 0.6, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = text,
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
end

-- включённый переключатель следует за акцентом темы
local function wFollowAccent(sw)
	table.insert(themeSteps, function()
		if sw.on then
			sw.track.BackgroundColor3 = live.accent
		end
	end)
end

local function wToggle(body, text, tbl, key, onChange, privateOnly)
	local row = wRow(body)
	wLabel(row, text)
	local sw
	sw = makeSwitch(row, function()
		tbl[key] = not tbl[key]
		sw.set(tbl[key])
		onChange()
		notifyToggle(text, tbl[key])
	end, privateOnly)
	sw.set(tbl[key], true)
	wFollowAccent(sw)
	return sw
end

-- Главный переключатель карточки: стоит справа в строке заголовка
local function wMaster(body, name, tbl, onChange, privateOnly)
	local title = body.Parent:FindFirstChildOfClass("TextLabel")
	title.Size = UDim2.new(1, 0, 0, 22)
	local sw
	sw = makeSwitch(title, function()
		tbl.On = not tbl.On
		sw.set(tbl.On)
		onChange()
		notifyToggle(name, tbl.On)
	end, privateOnly)
	sw.set(tbl.On, true)
	wFollowAccent(sw)
	return sw
end

local function wSlider(body, text, tbl, key, min, max, step, onChange)
	local dec, s = 0, step
	while s < 0.999 and dec < 4 do
		s *= 10
		dec += 1
	end
	local fmt = "%." .. dec .. "f"

	local row = wRow(body, 52)
	new("TextLabel", {
		Size = UDim2.new(0.6, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = text,
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	local valueLabel = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0.4, 0, 0, 20),
		BackgroundTransparency = 1,
		Text = "",
		FontFace = NUM.font,
		RichText = true,
		TextSize = 13,
		TextColor3 = live.accent,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, row)
	bind(valueLabel, "TextColor3", "accent")

	local hit = new("Frame", { Position = UDim2.fromOffset(0, 30), Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1 }, row)
	local track = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = C.white,
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
	}, hit)
	corner(track, 3)
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = live.accent, BorderSizePixel = 0 }, track)
	corner(fill, 3)
	bind(fill, "BackgroundColor3", "accent")
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		BackgroundColor3 = C.white,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, track)
	corner(knob, 7)
	bind(stroke(knob, live.accent, 2, 0), "Color", "accent")

	local function paint()
		local f = math.clamp((tbl[key] - min) / (max - min), 0, 1)
		fill.Size = UDim2.fromScale(f, 1)
		knob.Position = UDim2.new(f, 0, 0.5, 0)
		NUM.set(valueLabel, string.format(fmt, tbl[key]))
	end
	paint()

	makeDragArea(hit, function(x)
		local v = math.clamp(math.round((min + x * (max - min)) / step) * step, min, max)
		if v ~= tbl[key] then
			tbl[key] = v
			paint()
			onChange()
		end
	end)
	return { paint = paint } -- внешний репейнт (например, скорость Freecam с колёсика мыши)
end

-- Мини-ColorPicker: один на весь World. Живёт в cols (не обрезается карточками), открывается кликом по квадратику цвета,
-- повторный клик по тому же квадратику закрывает.
local PK_W, PK_H = 176, 172
local pk = {}
local pkH, pkS, pkV = 0, 0, 1
local wPickCur

local function pkRefresh(silent, fromHex)
	local c = Color3.fromHSV(pkH, pkS, pkV)
	pk.sv.BackgroundColor3 = Color3.fromHSV(pkH, 1, 1)
	pk.svKnob.Position = UDim2.fromScale(pkS, 1 - pkV)
	pk.hueKnob.Position = UDim2.fromScale(pkH, 0.5)
	if not fromHex then
		pk.hex.Text = "#" .. string.upper(c:ToHex())
	end
	if not silent and wPickCur then
		wPickCur.tbl[wPickCur.key] = c
		wPickCur.btn.BackgroundColor3 = c
		wPickCur.onChange()
	end
end

local function wBuildPicker()
	if pk.frame then
		return
	end
	local f = new("Frame", {
		Name = "WorldColorPicker",
		Size = UDim2.fromOffset(PK_W, PK_H),
		BackgroundColor3 = C.panel,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 50,
	}, cols)
	corner(f, 10)
	bind(f, "BackgroundColor3", "panel")
	bind(stroke(f, live.accent, 1.5, 0), "Color", "accent")
	pk.frame = f

	pk.sv = new("Frame", { Position = UDim2.fromOffset(10, 10), Size = UDim2.fromOffset(PK_W - 20, 100), BackgroundColor3 = C.white, BorderSizePixel = 0, ZIndex = 51 }, f)
	corner(pk.sv, 6)
	stroke(pk.sv, C.white, 1, 0.88)
	local satLayer = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = C.white, BorderSizePixel = 0, ZIndex = 52 }, pk.sv)
	corner(satLayer, 6)
	new("UIGradient", { Transparency = seq({ 0, 0 }, { 1, 1 }) }, satLayer)
	local valLayer = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BorderSizePixel = 0, ZIndex = 53 }, pk.sv)
	corner(valLayer, 6)
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 1 }, { 1, 0 }) }, valLayer)
	pk.svKnob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(10, 10),
		BackgroundTransparency = 1,
		ZIndex = 54,
	}, pk.sv)
	corner(pk.svKnob, 5)
	stroke(pk.svKnob, C.white, 2, 0)

	local hue = new("Frame", { Position = UDim2.fromOffset(10, 118), Size = UDim2.fromOffset(PK_W - 20, 12), BackgroundColor3 = C.white, BorderSizePixel = 0, ZIndex = 51 }, f)
	corner(hue, 6)
	new("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromHSV(0, 1, 1)),
			ColorSequenceKeypoint.new(1 / 6, Color3.fromHSV(1 / 6, 1, 1)),
			ColorSequenceKeypoint.new(2 / 6, Color3.fromHSV(2 / 6, 1, 1)),
			ColorSequenceKeypoint.new(3 / 6, Color3.fromHSV(3 / 6, 1, 1)),
			ColorSequenceKeypoint.new(4 / 6, Color3.fromHSV(4 / 6, 1, 1)),
			ColorSequenceKeypoint.new(5 / 6, Color3.fromHSV(5 / 6, 1, 1)),
			ColorSequenceKeypoint.new(1, Color3.fromHSV(0, 1, 1)),
		}),
	}, hue)
	pk.hueKnob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(4, 18),
		BackgroundColor3 = C.white,
		BorderSizePixel = 0,
		ZIndex = 52,
	}, hue)
	corner(pk.hueKnob, 2)

	pk.hex = new("TextBox", {
		Position = UDim2.fromOffset(10, 138),
		Size = UDim2.fromOffset(PK_W - 20, 24),
		BackgroundColor3 = Color3.fromRGB(30, 32, 40),
		BorderSizePixel = 0,
		Text = "",
		FontFace = F_MONO,
		TextSize = 12,
		TextColor3 = C.text,
		ClearTextOnFocus = false,
		ZIndex = 51,
	}, f)
	corner(pk.hex, 6)
	stroke(pk.hex, C.white, 1, 0.9)

	makeDragArea(pk.sv, function(x, y)
		pkS, pkV = x, 1 - y
		pkRefresh()
	end)
	makeDragArea(hue, function(x)
		pkH = math.min(x, 0.999)
		pkRefresh()
	end)
	connect(pk.hex.FocusLost, function()
		local txt = string.gsub(pk.hex.Text, "#", "")
		if #txt == 6 then
			local ok, c = pcall(Color3.fromHex, txt)
			if ok then
				pkH, pkS, pkV = c:ToHSV()
				pkRefresh(false, true)
				return
			end
		end
		pkRefresh(true)
	end)
end

wpClose = function()
	if pk.frame then
		pk.frame.Visible = false
	end
	wPickCur = nil
end

local function wOpenPicker(btn, tbl, key, onChange)
	if wPickCur and wPickCur.btn == btn then
		wpClose()
		return
	end
	wBuildPicker()
	wPickCur = nil
	pkH, pkS, pkV = tbl[key]:ToHSV()
	local sc = math.max(fit.Scale, 0.01) -- UIScale окна: AbsolutePosition в экранных пикселях, Position - в масштабируемых
	local rel = (btn.AbsolutePosition - cols.AbsolutePosition) / sc
	local x = math.max(rel.X + btn.AbsoluteSize.X / sc - PK_W, 0)
	local y = rel.Y + btn.AbsoluteSize.Y / sc + 6
	if y + PK_H > cols.AbsoluteSize.Y / sc and rel.Y - PK_H - 6 >= 0 then
		y = rel.Y - PK_H - 6 -- внизу не помещается - открываем над квадратиком
	end
	pk.frame.Position = UDim2.fromOffset(x, y)
	pk.frame.Visible = true
	pkRefresh(true)
	wPickCur = { btn = btn, tbl = tbl, key = key, onChange = onChange }
end

local function wColor(body, text, tbl, key, onChange)
	local row = wRow(body)
	wLabel(row, text)
	local btn = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(34, 20),
		BackgroundColor3 = tbl[key],
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
	}, row)
	corner(btn, 6)
	stroke(btn, C.white, 1, 0.75)
	connect(btn.MouseButton1Click, function()
		wOpenPicker(btn, tbl, key, onChange)
	end)
end

-- ВЫПАДАЮЩИЕ СПИСКИ (Dropdown) для всего меню.
-- Кнопка выбора лежит в строке карточки, а сам список - компактное всплывающее окно (popup) шириной ровно с кнопку.
-- Popup живёт в cols (карточки обрезают содержимое, поэтому внутри карточки он бы не поместился) с высоким ZIndex:
-- накладывается поверх нижних настроек и не раздвигает карточку. Если снизу не хватает места, открывается вверх.
-- Закрывается плавно: выбором пункта, кликом мимо, прокруткой, уходом со страницы и закрытием меню.
local ddActive -- открытый сейчас список: { close = функция, btn = кнопка, popup = окно }
local DD_BG = Color3.fromRGB(20, 21, 26) -- #14151a
local DD_ITEM_H, DD_GAP, DD_PAD = 27, 2, 4
local DD_MAX_H = 170 -- максимальная высота открытого списка (5-6 пунктов), дальше включается прокрутка
local DD_ADD_INSET = true -- прибавлять отступ Topbar к позиции списка (если список окажется на ~58px ниже кнопки - поставьте false)

-- Клик мимо списка обрабатывает невидимая полноэкранная кнопка-закрывалка (ZIndex 499) прямо в корневом ScreenGui,
-- а сам popup (ZIndex 500) и его пункты (ZIndex 501) лежат выше неё: клик по пункту всегда попадает в пункт.
connect(work:GetPropertyChangedSignal("CanvasPosition"), function()
	if ddActive then
		ddActive.close(true) -- при прокрутке popup остался бы на месте, поэтому просто убираем
	end
end)
connect(window:GetPropertyChangedSignal("Visible"), function()
	if ddActive then
		ddActive.close(true)
	end
end)
-- окно перетащили или изменился масштаб - список закрывается, чтобы не остаться висеть на старом месте
connect(window:GetPropertyChangedSignal("Position"), function()
	if ddActive then
		ddActive.close(true)
	end
end)
connect(fit:GetPropertyChangedSignal("Scale"), function()
	if ddActive then
		ddActive.close(true)
	end
end)

-- opts.rich = true: пункты 28px с мини-аватаркой игрока, подсветка Accent (0.82) + рамка 1px у выбранного / под курсором
local function wDropdown(body, text, tbl, key, options, onChange, opts)
	opts = opts or {}
	local rich = opts.rich == true
	local ITEM_H = rich and 30 or DD_ITEM_H
	local row = wRow(body)
	wLabel(row, text, 0.4)
	local btn = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.new(0, opts.width or 125, 0, 28), -- фиксированная компактная ширина (opts.width - своя ширина), кнопка стоит у правого края строки
		BackgroundColor3 = Color3.fromRGB(30, 32, 40),
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
	}, row)
	corner(btn, 6)
	local btnStroke = stroke(btn, C.white, 1, 0.9)
	-- внутри кнопки нет ни UIListLayout, ни UIPadding: текст и стрелка стоят по явным координатам
	local valueLabel = new("TextLabel", {
		Position = UDim2.new(0, 10, 0, 0),
		Size = UDim2.new(1, -28, 1, 0),
		BackgroundTransparency = 1,
		Active = false,
		Text = "",
		FontFace = F_MED,
		TextSize = 13,
		TextColor3 = C.text,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, btn)

	-- стрелка chevron-down (Lucide) строго у правого края; при открытии списка плавно поворачивается на 180°
	local arrow = new("ImageLabel", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -8, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Image = "rbxassetid://10709790948", -- Lucide chevron-down
		ImageColor3 = C.muted,
		ScaleType = Enum.ScaleType.Fit,
		Active = false,
	}, btn)

	-- всплывающее окно: тёмный фон, скругление, тонкая обводка Accent, отступы 4px, пункты по 27px с зазором 2px
	local function calcPopH()
		local n = math.max(#options, 1)
		local extra = rich and 10 or 0 -- UIPadding внутри ScrollingFrame: 5 сверху + 5 снизу
		return math.min(n * ITEM_H + (n - 1) * DD_GAP + DD_PAD * 2 + extra, rich and 190 or DD_MAX_H)
	end
	local popH = calcPopH()
	local popup = new("CanvasGroup", {
		Name = "DropdownPopup",
		Size = UDim2.fromOffset(100, 0),
		BackgroundColor3 = DD_BG,
		BorderSizePixel = 0,
		Visible = false,
		GroupTransparency = 1,
		ClipsDescendants = true, -- пункты строго обрезаются по высоте окна, пока оно разворачивается/сворачивается
		Active = true, -- клики по самому окну не должны проходить к настройкам под ним
		ZIndex = 500,
	}, gui) -- корневой ScreenGui: popup не зависит ни от окна, ни от его UIScale и обрезки карточек
	local popCorner = corner(popup, 8)
	-- UIStroke не следует за GroupTransparency CanvasGroup, поэтому его прозрачность анимируется отдельно
	local POP_STROKE_T = 0.35 -- прозрачность обводки у открытого списка
	local popStroke = new("UIStroke", {
		Color = live.accent,
		Thickness = 1,
		Transparency = 1, -- в закрытом состоянии обводки нет
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	}, popup)
	bind(popStroke, "Color", "accent")
	local popPad = new("UIPadding", {
		PaddingLeft = UDim.new(0, DD_PAD),
		PaddingRight = UDim.new(0, DD_PAD),
		PaddingTop = UDim.new(0, DD_PAD),
		PaddingBottom = UDim.new(0, DD_PAD),
	}, popup)
	-- пункты лежат в ScrollingFrame: при большом числе игроков список не растягивается, а прокручивается (тонкий скроллбар в цвет Accent)
	local scroller = new("ScrollingFrame", {
		Size = UDim2.new(1, rich and 0 or 3, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 2,
		ScrollBarImageColor3 = live.accent,
		ScrollBarImageTransparency = 0.15,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		VerticalScrollBarInset = Enum.ScrollBarInset.None,
		ElasticBehavior = Enum.ElasticBehavior.Never,
		ZIndex = 500,
	}, popup)
	bind(scroller, "ScrollBarImageColor3", "accent")
	local scrollPad = new("UIPadding", {
		PaddingLeft = UDim.new(0, rich and 5 or 1),
		PaddingRight = UDim.new(0, rich and 8 or 4),
		PaddingTop = UDim.new(0, rich and 5 or 1),
		PaddingBottom = UDim.new(0, rich and 5 or 1),
	}, scroller)
	local popList = new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, DD_GAP) }, scroller)

	-- невидимая полноэкранная кнопка: показывается, пока список открыт. ZIndex 499 - ровно на 1 ниже popup (500),
	-- поэтому клик по пункту (501) идёт в пункт, а клик в любое другое место закрывает список
	local closer = new("TextButton", {
		Name = "DropdownCloser",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Active = true,
		Text = "",
		Visible = false,
		ZIndex = 499,
	}, gui)

	-- пункты: выбранный подсвечен цветом Accent с белым текстом, под курсором - мягкая подсветка (всё через TweenService)
	local items = {}
	local curSc = 1 -- текущий масштаб окна (обновляется в applyScale)

	-- уровень доступа игрока: "OWNER" / "PRIVATE" / nil (Free)
	local function accessOf(pl)
		local low = string.lower(pl.Name)
		if OWNER_USERS[low] then
			return "OWNER"
		end
		local v = cloud.users[low] or cloud.users[tostring(pl.UserId)]
		if v == "Owner" then
			return "OWNER"
		elseif v == "Private" then
			return "PRIVATE"
		end
		return nil
	end

	local function paintItem(o)
		local sel = tbl[key] == o.opt
		if rich then
			local lit = sel or o.hover
			-- градиент на кнопке (0.85 -> 1) + BackgroundTransparency 0: мягкая горизонтальная подсветка
			tween(o.btn, { BackgroundTransparency = lit and 0 or 1 }, 0.18)
			tween(o.stroke, { Transparency = lit and 0.45 or 1 }, 0.18)
			tween(o.content, { Position = UDim2.fromOffset(lit and 2 * curSc or 0, 0) }, 0.18)
			tween(o.name, { TextColor3 = lit and C.white or C.muted }, 0.18)
			return
		end
		tween(o.btn, {
			BackgroundTransparency = sel and 0.78 or (o.hover and 0.9 or 1),
			TextColor3 = sel and C.white or (o.hover and C.text or C.muted),
		}, 0.12)
	end
	-- мгновенное итоговое состояние пункта (попап скрыт, твины не нужны)
	local function snapItem(o)
		local sel = tbl[key] == o.opt
		if rich then
			local lit = sel or o.hover
			o.btn.BackgroundTransparency = lit and 0 or 1
			o.stroke.Transparency = lit and 0.45 or 1
			o.content.Position = UDim2.fromOffset(lit and 2 * curSc or 0, 0)
			o.name.TextColor3 = lit and C.white or C.muted
			return
		end
		o.btn.BackgroundTransparency = sel and 0.78 or 1
		o.btn.TextColor3 = sel and C.white or C.muted
	end
	-- мини-аватарка: HeadShot через GetUserThumbnailAsync в отдельном потоке, список открывается без задержки; кэш общий
	fx.ddAvatars = fx.ddAvatars or {}
	local function loadAvatar(o)
		local function put(img)
			if o.av and o.av.Parent then
				o.av.Image = img
				tween(o.av, { ImageTransparency = 0 }, 0.2)
			end
		end
		local cached = fx.ddAvatars[o.opt]
		if cached then
			put(cached)
			return
		end
		spawnT(function()
			local pl = Players:FindFirstChild(o.opt)
			if not (pl and pl:IsA("Player")) then
				return
			end
			local ok, img = pcall(Players.GetUserThumbnailAsync, Players, pl.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
			if ok and type(img) == "string" and img ~= "" then
				fx.ddAvatars[o.opt] = img
				if not unloaded then
					put(img)
				end
			end
		end)
	end
	local function paint()
		valueLabel.Text = tbl[key]
		for _, o in ipairs(items) do
			paintItem(o)
		end
	end

	local isOpen, gen = false, 0

	-- твины открытия/закрытия списка: при быстром повторном клике старые отменяются, чтобы не дрались за свойства
	local popTweens = {}
	local function stopPop()
		for _, tw in ipairs(popTweens) do
			tw:Cancel()
		end
		table.clear(popTweens)
	end
	local POP_EASE = Enum.EasingStyle.Quart -- Quart + Out: быстрый старт и мягкая остановка
	local POP_OPEN_T, POP_CLOSE_T = 0.22, 0.15

	-- popup вне окна, поэтому масштаб окна (UIScale) переносим вручную: размеры, отступы и шрифт умножаются на sc
	local function applyScale(sc)
		curSc = sc
		popCorner.CornerRadius = UDim.new(0, 8 * sc)
		local pad = UDim.new(0, DD_PAD * sc)
		popPad.PaddingLeft, popPad.PaddingRight, popPad.PaddingTop, popPad.PaddingBottom = pad, pad, pad, pad
		popList.Padding = UDim.new(0, DD_GAP * sc)
		scroller.Size = UDim2.new(1, (rich and 0 or 3) * sc, 1, 0)
		scroller.ScrollBarThickness = math.max(1, math.floor(2 * sc + 0.5))
		local pl, pr, pt = rich and 5 or 1, rich and 8 or 4, rich and 5 or 1
		scrollPad.PaddingLeft = UDim.new(0, pl * sc)
		scrollPad.PaddingRight = UDim.new(0, pr * sc)
		scrollPad.PaddingTop = UDim.new(0, pt * sc)
		scrollPad.PaddingBottom = UDim.new(0, pt * sc)
		for _, o in ipairs(items) do
			o.btn.Size = UDim2.new(1, 0, 0, ITEM_H * sc)
			o.corner.CornerRadius = UDim.new(0, 6 * sc)
			if o.layout then
				o.layout(sc)
				o.content.Position = UDim2.fromOffset((tbl[key] == o.opt or o.hover) and 2 * sc or 0, 0)
			else
				o.btn.TextSize = 13 * sc
				o.pad.PaddingLeft = UDim.new(0, o.padL * sc)
				o.pad.PaddingRight = UDim.new(0, (opts.padRight or 10) * sc) -- opts.padRight: правый отступ текста пунктов
			end
		end
	end

	local function close(instant)
		if not isOpen then
			return
		end
		isOpen = false
		gen += 1
		local g = gen
		closer.Visible = false
		if ddActive and ddActive.popup == popup then
			ddActive = nil
		end
		tween(arrow, { Rotation = 0 }, 0.2)
		tween(arrow, { ImageColor3 = C.muted }, 0.2)
		tween(btnStroke, { Color = C.white, Transparency = 0.9 }, 0.15)
		stopPop()
		local w = popup.Size.X.Offset
		if instant then
			-- обводка гасится в первую очередь, затем окно скрывается без анимации
			popStroke.Transparency = 1
			popup.GroupTransparency = 1
			popup.BackgroundTransparency = 1
			popup.Size = UDim2.fromOffset(w, 0)
			popup.Visible = false
			return
		end
		-- плавное закрытие: высота -> 0 и одновременно исчезают фон, обводка и текст пунктов
		-- (обводка гаснет чуть быстрее, чтобы тонкая линия не оставалась на месте свернувшегося списка)
		table.insert(popTweens, tween(popup, {
			GroupTransparency = 1,
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(w, 0),
		}, POP_CLOSE_T, POP_EASE))
		table.insert(popTweens, tween(popStroke, { Transparency = 1 }, POP_CLOSE_T * 0.7, POP_EASE))
		for _, o in ipairs(items) do
			table.insert(popTweens, tween(o.btn, { TextTransparency = 1 }, POP_CLOSE_T, POP_EASE))
		end
		later(POP_CLOSE_T + 0.02, function()
			if g == gen and not isOpen then
				popStroke.Transparency = 1 -- гарантированно скрыта к моменту Visible = false
				popup.Visible = false
			end
		end)
	end

	local function open()
		if ddActive then
			ddActive.close() -- одновременно открыт только один список
		end
		isOpen = true
		gen += 1
		ddActive = { close = close, btn = btn, popup = popup }
		sfx.play("dropdown") -- клик при открытии списка

		-- popup лежит в корневом ScreenGui: позиция берётся прямо из AbsolutePosition кнопки плюс отступ Topbar
		-- (GuiService:GetGuiInset), если у ScreenGui включён IgnoreGuiInset. UIScale окна переносится размерами (applyScale)
		local sc = math.max(fit.Scale, 0.01)
		applyScale(sc)
		local popHs = popH * sc
		local inset = GuiService:GetGuiInset()
		local insetY = (DD_ADD_INSET and gui.IgnoreGuiInset) and inset.Y or 0
		local btnPos, btnSize = btn.AbsolutePosition, btn.AbsoluteSize
		local w = rich and math.max(btnSize.X, 250 * sc) or btnSize.X
		local x = math.clamp(rich and (btnPos.X + btnSize.X - w) or btnPos.X, 0, math.max(gui.AbsoluteSize.X - w, 0))
		local below = btnPos.Y + btnSize.Y + 4 + insetY
		local viewTop = work.AbsolutePosition.Y + insetY
		local viewBottom = math.min(work.AbsolutePosition.Y + work.AbsoluteSize.Y + insetY, gui.AbsoluteSize.Y)
		-- снизу не помещается, а сверху помещается - открываем вверх
		local up = below + popHs > viewBottom and btnPos.Y + insetY - 4 - popHs >= viewTop

		popup.AnchorPoint = Vector2.new(0, up and 1 or 0)
		popup.Position = UDim2.fromOffset(x, up and (btnPos.Y + insetY - 4) or below)
		-- стартовое состояние: высота 0 (ClipsDescendants скрывает пункты), фон, обводка и текст полностью прозрачны.
		-- Обводка обязана быть невидимой ДО Visible = true, иначе на первом кадре мелькнёт линия
		stopPop()
		popup.Size = UDim2.fromOffset(w, 0)
		popup.GroupTransparency = 1
		popup.BackgroundTransparency = 1
		popStroke.Transparency = 1
		for _, o in ipairs(items) do
			o.btn.TextTransparency = 1
			o.hover = false
			paintItem(o)
		end
		popup.Visible = true
		closer.Visible = true
		-- плавное раскрытие: высота растёт, одновременно проявляются фон, обводка и текст пунктов
		table.insert(popTweens, tween(popup, {
			GroupTransparency = 0,
			BackgroundTransparency = 0,
			Size = UDim2.fromOffset(w, popHs),
		}, POP_OPEN_T, POP_EASE))
		table.insert(popTweens, tween(popStroke, { Transparency = POP_STROKE_T }, POP_OPEN_T, POP_EASE))
		for _, o in ipairs(items) do
			table.insert(popTweens, tween(o.btn, { TextTransparency = 0 }, POP_OPEN_T, POP_EASE))
		end
		tween(arrow, { Rotation = 180 }, 0.2)
		tween(arrow, { ImageColor3 = C.text }, 0.2)
		tween(btnStroke, { Color = live.accent, Transparency = 0.4 }, 0.15)
	end

	local function buildItems()
	for i, opt in ipairs(options) do
		local b, o
		if rich then
			b = new("TextButton", {
				Size = UDim2.new(1, 0, 0, ITEM_H),
				BackgroundColor3 = live.accent,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Text = "",
				LayoutOrder = i,
				Active = true,
				ZIndex = 501,
			}, scroller)
			local bCorner = corner(b, 6)
			bind(b, "BackgroundColor3", "accent")
			-- мягкий горизонтальный градиент: слева Transparency 0.85, к правому краю растворяется
			new("UIGradient", { Rotation = 0, Transparency = seq({ 0, 0.85 }, { 1, 1 }) }, b)
			local st = stroke(b, live.accent, 1, 1)
			bind(st, "Color", "accent")
			-- контейнер содержимого: именно он сдвигается на 2px вправо при наведении/выборе
			local content = new("Frame", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Active = false,
				ZIndex = 502,
			}, b)
			o = { opt = opt, btn = b, hover = false, corner = bCorner, stroke = st, content = content }

			local pl = opt ~= "No players" and Players:FindFirstChild(opt) or nil
			if pl and not pl:IsA("Player") then
				pl = nil
			end
			o.nameX = pl and 36 or 10

			o.name = new("TextLabel", {
				Position = UDim2.new(0, o.nameX, 0, 0),
				Size = UDim2.new(1, -(o.nameX + 90), 1, 0),
				BackgroundTransparency = 1,
				Active = false,
				Text = opt,
				FontFace = F_MED,
				TextSize = 13,
				TextColor3 = C.muted,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 503,
			}, content)

			if pl then
				-- круглая мини-аватарка 20x20 с тонкой обводкой 1px
				o.av = new("ImageLabel", {
					AnchorPoint = Vector2.new(0, 0.5),
					Position = UDim2.new(0, 8, 0.5, 0),
					Size = UDim2.fromOffset(20, 20),
					BackgroundColor3 = Color3.fromRGB(42, 45, 58),
					BorderSizePixel = 0,
					Image = "",
					ImageTransparency = 1,
					ScaleType = Enum.ScaleType.Crop,
					Active = false,
					ZIndex = 503,
				}, content)
				new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, o.av)
				stroke(o.av, C.white, 1, 0.85)
				loadAvatar(o)

				-- справа: бейдж OWNER / PRIVATE, если доступ уже есть, иначе мелкий полупрозрачный "ID: ..."
				local role = accessOf(pl)
				local r = new("TextLabel", {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -8, 0.5, 0),
					Size = UDim2.fromOffset(0, 15),
					AutomaticSize = Enum.AutomaticSize.X,
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					Active = false,
					Text = role or ("ID: " .. pl.UserId),
					FontFace = role and F_BOLD or F_MED,
					TextSize = role and 9.5 or 10.5,
					TextColor3 = C.white,
					TextTransparency = role and 0 or 0.55,
					ZIndex = 503,
				}, content)
				o.right = r
				if role then
					local col = role == "OWNER" and fx.GOLD or live.accent
					r.TextColor3, r.BackgroundColor3, r.BackgroundTransparency = col, col, 0.85
					o.rightPad = new("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }, r)
					o.rightCorner = corner(r, 4)
					local rs = stroke(r, col, 1, 0.6)
					if role == "PRIVATE" then -- Private следует за темой, Owner всегда золотой
						bind(r, "TextColor3", "accent")
						bind(r, "BackgroundColor3", "accent")
						bind(rs, "Color", "accent")
					end
				end
			end

			-- ник занимает всё место слева от правой метки
			o.fit = function()
				local rw = 10 * curSc
				if o.right then
					local w = o.right.AbsoluteSize.X
					if w <= 0 then
						w = #o.right.Text * 6 * curSc
					end
					rw = w + 16 * curSc
				end
				o.name.Size = UDim2.new(1, -(o.nameX * curSc + rw), 1, 0)
			end
			if o.right then
				connect(o.right:GetPropertyChangedSignal("AbsoluteSize"), o.fit)
			end
			o.layout = function(sc)
				o.name.TextSize = 13 * sc
				o.name.Position = UDim2.new(0, o.nameX * sc, 0, 0)
				if o.av then
					o.av.Size = UDim2.fromOffset(20 * sc, 20 * sc)
					o.av.Position = UDim2.new(0, 8 * sc, 0.5, 0)
				end
				if o.right then
					o.right.TextSize = (o.rightPad and 9.5 or 10.5) * sc
					o.right.Size = UDim2.fromOffset(0, 15 * sc)
					o.right.Position = UDim2.new(1, -8 * sc, 0.5, 0)
					if o.rightPad then
						o.rightPad.PaddingLeft, o.rightPad.PaddingRight = UDim.new(0, 6 * sc), UDim.new(0, 6 * sc)
						o.rightCorner.CornerRadius = UDim.new(0, 4 * sc)
					end
				end
				o.fit()
			end
			o.layout(curSc)
		else
			b = new("TextButton", {
				Size = UDim2.new(1, 0, 0, ITEM_H),
				BackgroundColor3 = live.accent,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Text = opt,
				FontFace = F_MED,
				TextSize = 13,
				TextColor3 = C.muted,
				TextXAlignment = Enum.TextXAlignment.Left,
				LayoutOrder = i,
				Active = true,
				ZIndex = 501,
			}, scroller)
			local bCorner = corner(b, 6)
			bind(b, "BackgroundColor3", "accent")
			local padL = 10
			local bPad = new("UIPadding", { PaddingLeft = UDim.new(0, padL), PaddingRight = UDim.new(0, 10) }, b)
			o = { opt = opt, btn = b, hover = false, corner = bCorner, pad = bPad, padL = padL }
		end
		table.insert(items, o)
		connect(b.MouseEnter, function()
			o.hover = true
			paintItem(o)
		end)
		connect(b.MouseLeave, function()
			o.hover = false
			paintItem(o)
		end)
		connect(b.MouseButton1Click, function()
			sfx.play("dropdown") -- клик при выборе пункта
			tbl[key] = opt
			paint()
			close()
			onChange()
		end)
	end
	end
	buildItems()
	paint()
	-- в paint() твины стартуют сразу, но попап скрыт: сразу ставим итоговые значения выбранного пункта
	for _, o in ipairs(items) do
		snapItem(o)
	end

	connect(closer.MouseButton1Click, function()
		close()
	end)
	connect(btn.MouseButton1Click, function()
		if isOpen then
			close()
		else
			open()
		end
	end)
	connect(btn.MouseEnter, function()
		if not isOpen then
			tween(btnStroke, { Transparency = 0.75 }, 0.15)
		end
	end)
	connect(btn.MouseLeave, function()
		if not isOpen then
			tween(btnStroke, { Transparency = 0.9 }, 0.15)
		end
	end)
	-- карточка скрылась (уход со страницы) - список закрывается сразу, иначе он остался бы висеть в cols
	local card = btn:FindFirstAncestorWhichIsA("CanvasGroup")
	if card then
		connect(card:GetPropertyChangedSignal("Visible"), function()
			if not card.Visible then
				close(true)
			end
		end)
	end
	-- setOptions: подменить список пунктов на лету (например, игроки сервера в Owner Panel)
	return {
		paint = paint,
		setOptions = function(list)
			close(true)
			for _, o in ipairs(items) do
				o.btn:Destroy()
			end
			table.clear(items)
			options = list
			popH = calcPopH()
			buildItems()
			paint()
			for _, o in ipairs(items) do
				snapItem(o)
			end
		end,
	}
end

-- те же переключатель и выпадающий список использует раздел EFFECTS (Settings > Effects)
fx.toggle = wToggle
fx.dropdown = wDropdown
fx.closeDropdown = function() -- закрыть открытый список мгновенно (вызывается при показе/скрытии меню)
	if ddActive then
		ddActive.close(true)
	end
end

-- ======== ЗАГОТОВКА ДЛЯ НОВЫХ ВКЛАДОК (Targets / Players / More / любая другая страница) ========
-- Те же виджеты, что в World, доступны через fx.*, а fx.pageCard создаёт карточку, видимую только на своей странице (подвкладка 1).
-- Пример (Targets):
--   local state = { On = false, Fov = 90 }
--   local body = fx.pageCard("Targets", "Aimbot")            -- третий аргумент true = правая колонка
--   fx.master(body, "Aimbot", state, onChange)               -- главный тумблер в заголовке (поле state.On)
--   fx.slider(body, "FOV", state, "Fov", 10, 360, 1, onChange)
--   fx.color(body, "Color", state, "Color", onChange)        -- квадратик цвета с мини-пикером
fx.slider, fx.color, fx.master = wSlider, wColor, wMaster
fx.pageCard = function(page, title, right)
	return createCard(right and colRight or colLeft, title, {}, function(_, pg, tab)
		local show = pg == page and tab == 1
		if not show and wpClose then
			wpClose() -- закрыть пикер цвета, если ушли со страницы
		end
		return show
	end)
end

----------------------------------------------------------------------
-- ЛЕВАЯ КОЛОНКА
----------------------------------------------------------------------
do
	local body = createCard(colLeft, "World General", {}, worldOnly)
	wToggle(body, "Particles", WS, "Particles", applyWorldParticles)
	wToggle(body, "Remove Fog", WS, "RemoveFog", applyWorldLighting)
	wToggle(body, "Fullbright", WS, "Fullbright", applyWorldLighting)
	wToggle(body, "Custom Time", WS, "CustomTime", applyWorldLighting)
	wSlider(body, "Time", WS, "Time", 0, 24, 0.1, applyWorldLighting)
end

do
	local body = createCard(colLeft, "Color Correction", {}, worldOnly)
	wMaster(body, "Color Correction", WS.CC, applyWorldCC)
	wSlider(body, "Brightness", WS.CC, "Brightness", -1, 1, 0.01, applyWorldCC)
	wSlider(body, "Contrast", WS.CC, "Contrast", -1, 1, 0.01, applyWorldCC)
	wSlider(body, "Saturation", WS.CC, "Saturation", -1, 1, 0.01, applyWorldCC)
	wColor(body, "Tint Color", WS.CC, "Tint", applyWorldCC)
end

do
	local body = createCard(colLeft, "Bloom", {}, worldOnly)
	wMaster(body, "Bloom", WS.Bloom, applyWorldBloom)
	wSlider(body, "Intensity", WS.Bloom, "Intensity", 0, 5, 0.01, applyWorldBloom)
	wSlider(body, "Size", WS.Bloom, "Size", 0, 56, 0.1, applyWorldBloom)
	wSlider(body, "Threshold", WS.Bloom, "Threshold", 0, 4, 0.01, applyWorldBloom)
end

----------------------------------------------------------------------
-- ПРАВАЯ КОЛОНКА
----------------------------------------------------------------------
do
	local body = createCard(colRight, "Atmosphere", {}, worldOnly)
	wMaster(body, "Atmosphere", WS.Atmo, applyWorldAtmo)
	wColor(body, "Color", WS.Atmo, "Color", applyWorldAtmo)
	wColor(body, "Decay", WS.Atmo, "Decay", applyWorldAtmo)
	wSlider(body, "Glare", WS.Atmo, "Glare", 0, 10, 0.01, applyWorldAtmo)
	wSlider(body, "Haze", WS.Atmo, "Haze", 0, 10, 0.01, applyWorldAtmo)
	wSlider(body, "Density", WS.Atmo, "Density", 0, 1, 0.01, applyWorldAtmo)
	wSlider(body, "Offset", WS.Atmo, "Offset", 0, 1, 0.01, applyWorldAtmo)
end

do
	local body = createCard(colRight, "Custom Lighting", {}, worldOnly)
	wMaster(body, "Custom Lighting", WS.Light, applyWorldLighting)
	wColor(body, "Ambient", WS.Light, "Ambient", applyWorldLighting)
	wColor(body, "ColorShift_Bottom", WS.Light, "ColorShift_Bottom", applyWorldLighting)
	wColor(body, "ColorShift_Top", WS.Light, "ColorShift_Top", applyWorldLighting)
	wSlider(body, "EnvironmentDiffuseScale", WS.Light, "EnvironmentDiffuseScale", 0, 1, 0.01, applyWorldLighting)
	wSlider(body, "EnvironmentSpecularScale", WS.Light, "EnvironmentSpecularScale", 0, 1, 0.01, applyWorldLighting)
	wColor(body, "OutdoorAmbient", WS.Light, "OutdoorAmbient", applyWorldLighting)
	if hasShadowColor then -- свойство есть не во всех версиях движка
		wColor(body, "ShadowColor", WS.Light, "ShadowColor", applyWorldLighting)
	end
	wSlider(body, "ShadowSoftness", WS.Light, "ShadowSoftness", 0, 1, 0.01, applyWorldLighting)
end

-- Загрузка неба по ID: сначала как модель (game:GetObjects), иначе как картинка на все 6 граней.
-- Возвращает таблицу граней и тип ("sky" / "image") либо nil, текст ошибки.
local ContentProvider = game:GetService("ContentProvider")

local function wParseId(input)
	input = tostring(input or "")
	local first
	for run in string.gmatch(input, "%d+") do -- ссылка может содержать несколько чисел: берём первое длиной от 5 цифр
		first = first or run
		if #run >= 5 then
			return run
		end
	end
	return first
end

local function wFetchSkyFaces(id)
	local ok, objs = pcall(function()
		return game:GetObjects("rbxassetid://" .. id)
	end)
	local img
	if ok and type(objs) == "table" and objs[1] then
		local root = objs[1]
		local sky = root:IsA("Sky") and root or root:FindFirstChildWhichIsA("Sky", true)
		if sky then
			local faces = {}
			for face, prop in pairs(SKY_FACE_PROPS) do
				faces[face] = sky[prop]
			end
			pcall(function()
				for _, o in ipairs(objs) do
					o:Destroy()
				end
			end)
			return faces, "sky"
		end
		-- не Sky: если это Decal/Texture, берём его настоящую текстуру
		local d = (root:IsA("Decal") or root:IsA("Texture")) and root or root:FindFirstChildWhichIsA("Decal", true) or root:FindFirstChildWhichIsA("Texture", true)
		if d and d.Texture ~= "" then
			img = d.Texture
		end
		pcall(function()
			for _, o in ipairs(objs) do
				o:Destroy()
			end
		end)
	end

	-- обычная картинка: одна текстура на все 6 граней
	img = img or ("rbxassetid://" .. id)
	local probe = Instance.new("Decal")
	probe.Texture = img
	pcall(function()
		ContentProvider:PreloadAsync({ probe })
	end)
	local okStatus, status = pcall(function()
		return ContentProvider:GetAssetFetchStatus(img)
	end)
	probe:Destroy()
	if okStatus and status == Enum.AssetFetchStatus.Failure then
		return nil, "ID " .. id .. " is not a sky model or an image"
	end
	return { Bk = img, Dn = img, Ft = img, Lf = img, Rt = img, Up = img }, "image"
end

do
	local body = createCard(colRight, "Skybox", {}, worldOnly)
	local skySw, presetDd

	-- Выбор пресета: модельные пресеты подгружаются один раз и кэшируются
	local function wPresetChanged()
		local name = WS.Sky.Preset
		local p = SKY_PRESETS[name]
		if WS.Sky.On and p and p.model and not wModelCache[p.model] then
			spawnT(function()
				local faces, err = wFetchSkyFaces(tostring(p.model))
				if unloaded then
					return
				end
				if faces then
					wModelCache[p.model] = faces
					Notify("Skybox", name .. " applied", 2.5)
				else
					Notify("Skybox", "Could not load " .. name .. ": " .. tostring(err), 4)
					if WS.Sky.Preset == name then
						WS.Sky.Preset = "Default"
						presetDd.paint()
					end
				end
				applyWorldSky()
			end)
		end
		applyWorldSky()
	end

	skySw = wMaster(body, "Skybox", WS.Sky, wPresetChanged)
	presetDd = wDropdown(body, "Preset", WS.Sky, "Preset", SKY_ORDER, wPresetChanged)
	wSlider(body, "Moon Size", WS.Sky, "MoonSize", 0, 60, 1, applyWorldSky)
	wSlider(body, "Sun Size", WS.Sky, "SunSize", 0, 60, 1, applyWorldSky)
	wSlider(body, "Star Count", WS.Sky, "StarCount", 0, 5000, 10, applyWorldSky)
	wToggle(body, "Disable Clouds", WS.Sky, "DisableClouds", applyWorldSky)
	wToggle(body, "Disable Sun", WS.Sky, "DisableSun", applyWorldSky)

	-- Custom Sky ID: число или ссылка из браузера
	local capRow = wRow(body, 20)
	wLabel(capRow, "Custom Sky ID", 1)

	local boxRow = wRow(body, 32)
	local idBox = new("TextBox", {
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundColor3 = Color3.fromRGB(30, 32, 40),
		BorderSizePixel = 0,
		Text = "",
		PlaceholderText = "Paste Asset ID or URL...",
		PlaceholderColor3 = C.dim,
		ClearTextOnFocus = false,
		FontFace = F_MED, -- основной шрифт интерфейса вместо моноширинного
		TextSize = 12,
		TextColor3 = C.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, boxRow)
	corner(idBox, 6)
	fx.focusStroke(idBox) -- 1px, подсветка акцентом на Focused / затухание на FocusLost
	new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, idBox)

	local busy = false
	fx.glowButton(body, {
		text = "Apply Custom Sky",
		order = nx(),
		size = UDim2.new(1, 0, 0, 32),
		onClick = function()
			local id = wParseId(idBox.Text)
			if not id then
				Notify("Skybox", "Invalid ID: paste a number or an asset link", 3)
				return
			end
			if busy then
				return
			end
			busy = true
			spawnT(function()
				local faces, kind = wFetchSkyFaces(id)
				busy = false
				if unloaded then
					return
				end
				if not faces then
					Notify("Skybox", tostring(kind), 4)
					return
				end
				wCustomFaces = faces
				WS.Sky.Preset = "Custom"
				WS.Sky.On = true
				skySw.set(true)
				presetDd.paint()
				applyWorldSky()
				Notify("Skybox", (kind == "sky" and "Sky model applied: " or "Image applied to all faces: ") .. id, 3)
			end)
		end,
	})
end
end)()
-- =============================================================


-- ======== OWNER PANEL (Owner > Owner Panel) ========
-- Карточки существуют ТОЛЬКО у владельца (CurrentPlan == "Owner") и видны только на странице Owner Panel.
-- Подписки лежат в GitHub Gist (cloud.file): { ["nick"] = "Private" }. Free = ника в файле нет.
;(function()
	if CurrentPlan ~= "Owner" then
		return
	end

	local OP = { Picked = "Select..." }
	local renderActive -- перерисовка списка Private (задаётся ниже)
	local box -- поле ввода ника (задаётся ниже)

	local function trim(s)
		s = string.gsub(tostring(s or ""), "^%s+", "")
		s = string.gsub(s, "%s+$", "")
		return s
	end

	-- Ключи, добавленные как HWID в этой сессии, + эвристика для остальных записей Gist:
	-- HWID = не числовой UserId, длиннее 12 символов, без пробелов, и (длиннее 20 символов ИЛИ содержит символы вне [A-Za-z0-9_])
	local hwidKeys = {}
	local function isHwidKey(k)
		if string.match(k, "^%d+$") then
			return false -- числовой UserId
		end
		if hwidKeys[k] then
			return true
		end
		return #k > 12 and not string.find(k, "%s") and (#k > 20 or string.find(k, "[^%w_]") ~= nil)
	end

	-- SetUserPlan(ник | HWID, "Private" | "Free"): PATCH в Gist, Notify и лог в Discord. Возвращает true / false, причина.
	-- Если строка не найдена как игрок Roblox (GetUserIdFromNameAsync), но длиннее 12 символов без пробелов - это HWID-ключ.
	local function SetUserPlan(targetUsername, newPlan)
		if CurrentPlan ~= "Owner" then
			Notify("Access Denied", "Only the Owner can change subscriptions", 3, "error")
			return false, "not owner"
		end
		if newPlan ~= "Private" and newPlan ~= "Free" then
			Notify("Owner Panel", "Unknown plan: " .. tostring(newPlan), 3, "error")
			return false, "bad plan"
		end
		local raw = (string.gsub(trim(targetUsername), "^@", ""))
		local nick = string.lower(raw) -- ключ в Gist всегда в нижнем регистре

		local found = false
		if #raw >= 3 and #raw <= 20 and not string.find(raw, "[^%w_]") then
			local okId, id = pcall(Players.GetUserIdFromNameAsync, Players, raw)
			found = okId and type(id) == "number"
		end
		local isHwid = false
		if not found then
			if #raw > 12 and #raw <= 128 and not string.find(raw, "%s") and nick ~= "unavailable" then
				isHwid = true
			elseif not (newPlan == "Free" and cloud.users[nick]) then
				Notify("Owner Panel", "Enter a valid Roblox username or HWID", 3, "error")
				return false, "bad target"
			end
		end
		if not isHwid and OWNER_USERS[nick] then
			Notify("Owner Panel", "The Owner plan cannot be changed", 3, "error")
			return false, "owner"
		end
		if cloud.busy then
			Notify("Owner Panel", "Another request is in progress", 3, "error")
			return false, "busy"
		end
		cloud.busy = true

		-- свежий список перед записью, чтобы не затереть чужие правки
		local okF, errF = cloud.fetch()
		if not okF then
			cloud.busy = false
			Notify("Cloud Sync Failed", tostring(errF), 4, "error")
			return false, errF
		end
		local users = cloud.users
		if newPlan == "Private" then
			users[nick] = "Private"
		else
			users[nick] = nil
		end
		local content = next(users) ~= nil and HttpService:JSONEncode(users) or "{}"
		local payload = HttpService:JSONEncode({ files = { [cloud.file] = { content = content } } })
		local okP, errP = cloud.call("PATCH", "https://api.github.com/gists/" .. GIST_ID, payload)
		cloud.busy = false
		if not okP then
			pcall(cloud.fetch) -- откатить локальный список к состоянию Gist
			Notify("Cloud Sync Failed", tostring(errP), 4, "error")
			if renderActive then
				renderActive()
			end
			return false, errP
		end

		if isHwid then
			hwidKeys[nick] = true
		end
		local shown = isHwid and cloud.mask(nick) or nick -- полный HWID нигде не показываем
		Notify("Subscription Updated", (isHwid and ("HWID " .. shown) or shown) .. " is now " .. newPlan, 3)
		spawnT(function()
			fx.postWebhook({
				title = "Variable X \u{2022} Subscription Changed",
				color = newPlan == "Private" and 5763719 or 15548997,
				fields = {
					{ name = "Admin", value = fx.playerField(), inline = false },
					{ name = "Target", value = "`" .. shown .. "`", inline = true },
					{ name = "Type", value = isHwid and "HWID" or "Username", inline = true },
					{ name = "New Plan", value = newPlan, inline = true },
					{ name = "Time", value = os.date("%Y-%m-%d %H:%M:%S"), inline = false },
				},
			})
		end)
		if renderActive then
			renderActive()
		end
		return true
	end
	fx.SetUserPlan = SetUserPlan
	cloud.SetUserPlan = SetUserPlan

	local function ownerOnly(_, page, tabIndex)
		return page == "Owner Panel" and tabIndex == 1
	end

	----------------------------------------------------------------
	-- Статусный баннер владельца: на всю ширину над двумя колонками
	-- Лежит в cols и участвует в общей логике карточек (правило видимости, каскад появления, контур).
	-- На странице Owner Panel колонки сдвигаются вниз на высоту баннера, на остальных страницах стоят как обычно.
	----------------------------------------------------------------
	local BANNER_H, BANNER_GAP = 68, 16
	local GOLD = Color3.fromRGB(255, 205, 85)
	local GREEN, RED = Color3.fromRGB(70, 215, 120), Color3.fromRGB(255, 75, 90)

	-- цвета полей и плашек (те же значения, что и раньше)
	local FIELD_BG = Color3.fromRGB(30, 32, 40)
	local FIELD_BG_HOVER = Color3.fromRGB(40, 43, 54)
	local ROW_BG = Color3.fromRGB(18, 19, 24)

	local banner = new("CanvasGroup", {
		Name = "OwnerBanner",
		Size = UDim2.new(1, 0, 0, BANNER_H),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
	}, cols)
	corner(banner, 10)
	local bannerStroke = new("UIStroke", {
		Color = GOLD,
		Thickness = 1.5,
		Transparency = 0.35,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	}, banner)
	registerStroke("window", bannerStroke, 0.35)

	-- фон: тёмно-пурпурный -> тёмно-золотой градиент + мягкий золотой отлив справа
	local bannerBg = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 0,
	}, banner)
	new("UIGradient", {
		Rotation = 20,
		Color = ColorSequence.new(Color3.fromRGB(45, 20, 65), Color3.fromRGB(60, 42, 15)),
	}, bannerBg)
	local sheen = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = GOLD,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, banner)
	new("UIGradient", { Transparency = seq({ 0, 1 }, { 0.55, 0.96 }, { 1, 0.86 }) }, sheen)

	-- глянцевый блик по верхней кромке (белый, почти прозрачный: объём без смены палитры)
	local gloss = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 0,
	}, banner)
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0.93 }, { 0.5, 1 }, { 1, 1 }) }, gloss)

	-- внутренняя кромка 1px: золотая обводка, у краёв плавно уходящая в прозрачность
	local edge = new("Frame", {
		Name = "Edge",
		Position = UDim2.fromOffset(1, 1),
		Size = UDim2.new(1, -2, 1, -2),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ZIndex = 5,
	}, banner)
	corner(edge, 9)
	local edgeStroke = new("UIStroke", {
		Color = GOLD,
		Thickness = 1,
		Transparency = 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, edge)
	new("UIGradient", { Rotation = 0, Transparency = seq({ 0, 0.92 }, { 0.5, 0.4 }, { 1, 0.92 }) }, edgeStroke)

	-- слева: корона в золотом кружке + заголовок и подпись
	local crownBg = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 16, 0.5, 0),
		Size = UDim2.fromOffset(40, 40),
		BackgroundColor3 = GOLD,
		BackgroundTransparency = 0.86,
		BorderSizePixel = 0,
	}, banner)
	corner(crownBg, 20)
	stroke(crownBg, GOLD, 1, 0.5)
	new("ImageLabel", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(22, 22),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScaleType = Enum.ScaleType.Fit,
		Image = "rbxassetid://10709818626",
		ImageColor3 = GOLD,
	}, crownBg)

	local titleLbl = new("TextLabel", {
		Position = UDim2.fromOffset(68, 14),
		Size = UDim2.new(1, -290, 0, 22),
		BackgroundTransparency = 1,
		Text = "Owner Control Center",
		FontFace = Font.fromEnum(Enum.Font.MontserratBlack),
		TextSize = 16,
		TextColor3 = Color3.new(1, 1, 1),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, banner)
	new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.fromRGB(255, 240, 170), Color3.fromRGB(255, 190, 60)),
	}, titleLbl)
	new("TextLabel", {
		Position = UDim2.fromOffset(68, 38),
		Size = UDim2.new(1, -290, 0, 16),
		BackgroundTransparency = 1,
		Text = "Cloud subscription & access management",
		FontFace = F_MED,
		TextSize = 12,
		TextColor3 = Color3.fromRGB(190, 172, 212),
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, banner)

	-- справа: живой индикатор состояния GitHub Gist (бейдж с пульсирующей точкой и расходящимся кольцом)
	local statusPill = new("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -16, 0.5, 0),
		Size = UDim2.new(0, 0, 0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = GREEN,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
	}, banner)
	corner(statusPill, 14)
	local statusStroke = stroke(statusPill, GREEN, 1, 0.55)
	new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 14) }, statusPill)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 6),
	}, statusPill)
	local dotHolder = new("Frame", {
		Size = UDim2.fromOffset(14, 14),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, statusPill)
	local statusRing = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = GREEN,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, dotHolder)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, statusRing)
	local statusDot = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = GREEN,
		BorderSizePixel = 0,
	}, dotHolder)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, statusDot)
	local cloudIcon = makeIcon(statusPill, 14)
	cloudIcon.holder.LayoutOrder = 2
	cloudIcon.setKind("op-cloud", GREEN)
	local statusLbl = new("TextLabel", {
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "GitHub Gist Connected",
		FontFace = F_BOLD,
		TextSize = 11,
		TextColor3 = GREEN,
		LayoutOrder = 3,
	}, statusPill)

	local function syncStatus()
		local ok = cloud.ok
		local col = ok and GREEN or RED
		statusLbl.Text = ok and "GitHub Gist Connected" or "GitHub Gist Offline"
		statusLbl.TextColor3 = col
		cloudIcon.set(col)
		statusDot.BackgroundColor3 = col
		statusRing.BackgroundColor3 = col
		statusPill.BackgroundColor3 = col
		statusStroke.Color = col
	end
	syncStatus()
	-- каждое обращение к Gist обновляет индикатор (стартовый запрос выполнен раньше, его результат уже в cloud.ok)
	do
		local rawFetch = cloud.fetch
		cloud.fetch = function()
			local ok, err = rawFetch()
			cloud.ok, cloud.err = ok and true or false, err
			syncStatus()
			return ok, err
		end
	end
	-- пульсация: точка плавно «дышит», вокруг неё расходится и гаснет кольцо
	spawnT(function()
		local ringInfo = TweenInfo.new(1.5, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		local dotInfo = TweenInfo.new(0.75, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
		while not unloaded and statusDot.Parent do
			statusRing.Size = UDim2.fromOffset(8, 8)
			statusRing.BackgroundTransparency = 0.45
			TweenService:Create(statusRing, ringInfo, { Size = UDim2.fromOffset(18, 18), BackgroundTransparency = 1 }):Play()
			TweenService:Create(statusDot, dotInfo, { BackgroundTransparency = 0.45 }):Play()
			task.wait(0.75)
			TweenService:Create(statusDot, dotInfo, { BackgroundTransparency = 0 }):Play()
			task.wait(0.75)
		end
	end)

	-- регистрация в общей системе карточек: видимость + сдвиг колонок вниз под баннер
	table.insert(cards, banner)
	cardFx.strokes[banner] = bannerStroke
	cardFx.visT[banner] = 0.35
	cardRules[banner] = function(_, page, tabIndex)
		local show = page == "Owner Panel" and tabIndex == 1
		if page ~= "Private Panel" then -- на странице Lounge колонки ведёт её собственный баннер (порядок обхода правил не определён)
			local y = show and (BANNER_H + BANNER_GAP) or 0
			colLeft.Position = UDim2.new(0, 0, 0, y)
			colRight.Position = UDim2.new(0.5, 8, 0, y)
		end
		return show
	end

	-- подгон размера PNG-иконки внутри makeIcon (размеры в ICON_IMAGES общие, здесь они уточняются под место)
	local function iconSize(ic, px)
		local img = ic.holder:FindFirstChildWhichIsA("ImageLabel")
		if img then
			img.Size = UDim2.fromOffset(px, px)
		end
		return ic
	end

	local function playerList(exclude)
		local t = {}
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= exclude then
				table.insert(t, p.Name)
			end
		end
		table.sort(t, function(a, b)
			return string.lower(a) < string.lower(b)
		end)
		if #t == 0 then
			t = { "No players" }
		end
		return t
	end

	----------------------------------------------------------------
	-- Аватарки: UserId (из сервера или по нику) + HeadShot через Players:GetUserThumbnailAsync, с кэшем
	----------------------------------------------------------------
	local avatarCache = {} -- [ник в нижнем регистре] = { id, img }

	local function resolveUserId(nick)
		local lower = string.lower(nick)
		for _, p in ipairs(Players:GetPlayers()) do
			if string.lower(p.Name) == lower then
				return p.UserId
			end
		end
		local ok, id = pcall(Players.GetUserIdFromNameAsync, Players, nick)
		if ok and type(id) == "number" then
			return id
		end
		return nil
	end

	-- cb(userId | nil, image | nil): вызывается сразу (если есть в кэше) или из отдельного потока
	local function fetchAvatar(nick, cb)
		local key = string.lower(nick)
		local hit = avatarCache[key]
		if hit then
			cb(hit.id, hit.img)
			return
		end
		spawnT(function()
			local id = resolveUserId(nick)
			local img
			if id then
				local ok, content = pcall(Players.GetUserThumbnailAsync, Players, id, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
				if ok and type(content) == "string" and content ~= "" then
					img = content
				end
				avatarCache[key] = { id = id, img = img }
			end
			if unloaded then
				return
			end
			cb(id, img)
		end)
	end

	----------------------------------------------------------------
	-- Карточка MANAGE SUBSCRIPTIONS
	----------------------------------------------------------------
	local bodyManage = createCard(colLeft, "Manage Subscriptions", {}, ownerOnly)

	local setPickedAvatar -- задаётся ниже, после того как выпадающий список построен

	-- выпадающий список (плавное раскрытие, подсветка и закрытие уже заложены в fx.dropdown)
	local dd = fx.dropdown(bodyManage, "Select Server Player", OP, "Picked", playerList(), function()
		if OP.Picked ~= "No players" and box then
			box.Text = OP.Picked
		end
		if setPickedAvatar then
			setPickedAvatar(OP.Picked)
		end
	end, { rich = true }) -- пункты с мини-аватарками, подсветка Accent, прокрутка от 170px

	-- мини-аватарка выбранного игрока внутри кнопки списка
	do
		local ddRow
		for _, ch in ipairs(bodyManage:GetChildren()) do
			if ch:IsA("Frame") and (not ddRow or ch.LayoutOrder > ddRow.LayoutOrder) then
				ddRow = ch
			end
		end
		local ddBtn = ddRow and ddRow:FindFirstChildWhichIsA("TextButton")
		local ddValue = ddBtn and ddBtn:FindFirstChildWhichIsA("TextLabel")
		if ddBtn and ddValue then
			ddBtn.Size = UDim2.new(0, 150, 0, 28)
			ddValue.Position = UDim2.new(0, 34, 0, 0)
			ddValue.Size = UDim2.new(1, -54, 1, 0)

			local avWrap = new("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 6, 0.5, 0),
				Size = UDim2.fromOffset(20, 20),
				BackgroundColor3 = ROW_BG,
				BorderSizePixel = 0,
				Active = false,
			}, ddBtn)
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, avWrap)
			stroke(avWrap, C.white, 1, 0.88)
			local avIcon = makeIcon(avWrap, 12)
			avIcon.holder.AnchorPoint = Vector2.new(0.5, 0.5)
			avIcon.holder.Position = UDim2.fromScale(0.5, 0.5)
			avIcon.setKind("op-users", C.dim)
			iconSize(avIcon, 12)
			local avImg = new("ImageLabel", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Image = "",
				ImageTransparency = 1,
				ScaleType = Enum.ScaleType.Crop,
				Active = false,
				ZIndex = 3,
			}, avWrap)
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, avImg)

			local pickGen = 0
			setPickedAvatar = function(name)
				pickGen += 1
				local g = pickGen
				avImg.Image = ""
				avImg.ImageTransparency = 1
				avIcon.holder.Visible = true
				if not name or name == "Select..." or name == "No players" then
					return
				end
				fetchAvatar(name, function(_, img)
					if g ~= pickGen or not avImg.Parent or not img then
						return
					end
					avImg.Image = img
					avIcon.holder.Visible = false
					tween(avImg, { ImageTransparency = 0 }, 0.25)
				end)
			end
			setPickedAvatar(OP.Picked)
		end
	end

	----------------------------------------------------------------
	-- Поле ввода ника: иконка поиска слева, подсветка обводки в цвет Accent при фокусе
	----------------------------------------------------------------
	local boxRow = new("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, LayoutOrder = nx() }, bodyManage)
	-- рамка поля: фон, скругление и обводка (подсвечивается при фокусе); внутри иконка лупы и изолированная область текста
	local boxField = new("Frame", {
		Size = UDim2.new(1, 0, 1, 0),
		BackgroundColor3 = FIELD_BG,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, boxRow)
	corner(boxField, 6)
	local boxStroke = stroke(boxField, C.white, 1, 0.9)
	local boxIcon = makeIcon(boxField, 16)
	boxIcon.holder.AnchorPoint = Vector2.new(0, 0.5)
	boxIcon.holder.Position = UDim2.new(0, 12, 0.5, 0)
	boxIcon.holder.Size = UDim2.fromOffset(16, 16)
	boxIcon.holder.ZIndex = 3
	boxIcon.setKind("op-search", C.dim)
	iconSize(boxIcon, 15)

	-- область текста: от X = 36 с отступом справа 12; всё, что длиннее, обрезается по её границам
	local boxClip = new("Frame", {
		Position = UDim2.new(0, 36, 0, 0),
		Size = UDim2.new(1, -48, 1, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, boxField)
	box = new("TextBox", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Text = "",
		PlaceholderText = "Username or HWID...",
		PlaceholderColor3 = C.dim,
		ClearTextOnFocus = false,
		TextWrapped = false,
		ClipsDescendants = true,
		FontFace = F_MED,
		TextSize = 13,
		TextColor3 = C.text,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, boxClip)

	local boxFocused = false
	connect(box.Focused, function()
		boxFocused = true
		tween(boxStroke, { Color = live.accent, Transparency = 0.2 }, 0.15)
		boxIcon.fade(live.accent)
	end)
	connect(box.FocusLost, function()
		boxFocused = false
		tween(boxStroke, { Color = C.white, Transparency = 0.9 }, 0.15)
		boxIcon.fade(C.dim)
	end)
	connect(box.MouseEnter, function()
		if not boxFocused then
			tween(boxStroke, { Transparency = 0.75 }, 0.15)
		end
	end)
	connect(box.MouseLeave, function()
		if not boxFocused then
			tween(boxStroke, { Transparency = 0.9 }, 0.15)
		end
	end)

	----------------------------------------------------------------
	-- Кнопки Grant Private / Revoke Access
	----------------------------------------------------------------
	local btnRow = new("Frame", { Size = UDim2.new(1, 0, 0, 38), BackgroundTransparency = 1, LayoutOrder = nx() }, bodyManage)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
	}, btnRow)

	local PAL_GRANT = {
		bg = Color3.fromRGB(16, 38, 29), bgHover = Color3.fromRGB(22, 56, 41), bgPress = Color3.fromRGB(19, 46, 34),
		line = Color3.fromRGB(52, 211, 153), lineT = 0.55, lineHover = Color3.fromRGB(90, 240, 185),
		fg = Color3.fromRGB(52, 211, 153), fgHover = Color3.fromRGB(150, 245, 210),
	}
	local PAL_REVOKE = {
		bg = Color3.fromRGB(38, 19, 24), bgHover = Color3.fromRGB(58, 26, 34), bgPress = Color3.fromRGB(46, 22, 29),
		line = Color3.fromRGB(200, 60, 75), lineT = 0.45, lineHover = Color3.fromRGB(255, 92, 112),
		fg = Color3.fromRGB(255, 107, 122), fgHover = Color3.fromRGB(255, 160, 170),
	}

	local opBusy = false
	local opBusyFns = {} -- визуальное состояние «занято» у кнопок
	local function setOpBusy(b)
		for _, fn in ipairs(opBusyFns) do
			fn(b)
		end
	end

	local function run(plan)
		if opBusy then
			return
		end
		local target = trim(box.Text)
		if target == "" then
			Notify("Owner Panel", "Select a player or enter a username", 3, "error")
			return
		end
		opBusy = true
		setOpBusy(true)
		spawnT(function()
			local ok, err = pcall(SetUserPlan, target, plan)
			cloud.busy = false
			opBusy = false
			setOpBusy(false)
			if not ok then
				Notify("Owner Panel", tostring(err), 4, "error")
			end
		end)
	end

	local function opButton(order, text, iconKind, pal, plan)
		local btn = new("TextButton", {
			Size = UDim2.new(0.5, -4, 1, 0),
			BackgroundColor3 = pal.bg,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			LayoutOrder = order,
		}, btnRow)
		corner(btn, 8)
		local st = stroke(btn, pal.line, 1, pal.lineT)
		local scale = new("UIScale", { Scale = 1 }, btn)
		-- вертикальный градиент яркости: светлее сверху, темнее снизу (оттенок кнопки не меняется)
		new("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 176, 176)),
		}, btn)
		-- мягкий глянец на верхней половине (градиент прозрачности)
		local sheenTop = new("Frame", {
			Size = UDim2.new(1, 0, 0.55, 0),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			Active = false,
		}, btn)
		corner(sheenTop, 8)
		new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0.9 }, { 1, 1 }) }, sheenTop)

		local content = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Active = false }, btn)
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			SortOrder = Enum.SortOrder.LayoutOrder,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0, 6),
		}, content)
		local icon = makeIcon(content, 16)
		icon.holder.LayoutOrder = 1
		icon.setKind(iconKind, pal.fg)
		iconSize(icon, 16)
		local iconImg = icon.holder:FindFirstChildWhichIsA("ImageLabel")
		if iconImg then
			iconImg.BackgroundTransparency = 1
			iconImg.ImageTransparency = 0
		end
		local label = new("TextLabel", {
			Size = UDim2.new(0, 0, 1, 0),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			Text = text,
			FontFace = F_BOLD,
			TextSize = 13,
			TextColor3 = pal.fg,
			LayoutOrder = 2,
		}, content)

		local hovered, pressed = false, false
		local function paint(dur)
			local bg = pressed and pal.bgPress or (hovered and pal.bgHover or pal.bg)
			local fg = hovered and pal.fgHover or pal.fg
			tween(btn, { BackgroundColor3 = bg }, dur)
			tween(label, { TextColor3 = fg }, dur)
			icon.fade(fg)
			tween(st, { Color = hovered and pal.lineHover or pal.line, Transparency = hovered and 0.1 or pal.lineT }, dur)
			if pressed then
				tween(scale, { Scale = 0.96 }, 0.08, Enum.EasingStyle.Quad)
			else
				tween(scale, { Scale = hovered and 1.02 or 1 }, 0.2, Enum.EasingStyle.Back)
			end
		end
		connect(btn.MouseEnter, function()
			hovered = true
			paint(0.18)
		end)
		connect(btn.MouseLeave, function()
			hovered, pressed = false, false
			paint(0.18)
		end)
		connect(btn.MouseButton1Down, function()
			pressed = true
			paint(0.08)
		end)
		connect(btn.MouseButton1Up, function()
			pressed = false
			paint(0.12)
		end)
		connect(btn.MouseButton1Click, function()
			sfx.play("button")
			run(plan)
		end)
		table.insert(opBusyFns, function(b)
			tween(label, { TextTransparency = b and 0.5 or 0 }, 0.15)
			tween(st, { Transparency = b and 0.75 or (hovered and 0.1 or pal.lineT) }, 0.15)
		end)
	end
	opButton(1, "Grant Private", "op-user-plus", PAL_GRANT, "Private")
	opButton(2, "Revoke Access", "op-user-x", PAL_REVOKE, "Free")

	-- список игроков сервера обновляется сам
	connect(Players.PlayerAdded, function()
		dd.setOptions(playerList())
	end)
	connect(Players.PlayerRemoving, function(p)
		dd.setOptions(playerList(p))
	end)

	----------------------------------------------------------------
	-- Карточка ACTIVE PRIVATE USERS
	----------------------------------------------------------------
	local bodyActive, cardActive = createCard(colRight, "Active Private Users", {}, ownerOnly)

	-- заголовок карточки: иконка users слева от надписи
	do
		local content = cardActive:FindFirstChildWhichIsA("Frame")
		local title = content and content:FindFirstChildWhichIsA("TextLabel")
		if title then
			new("UIPadding", { PaddingLeft = UDim.new(0, 22) }, title)
			local headIcon = makeIcon(cardActive, 14)
			headIcon.holder.Position = UDim2.fromOffset(16, 16)
			headIcon.holder.ZIndex = 5
			headIcon.setKind("op-users", C.muted)
			iconSize(headIcon, 14)
		end
	end

	-- шапка: справа сверху бейдж «X users» и компактная кнопка обновления
	local headRight = new("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 12),
		Size = UDim2.new(0, 0, 0, 22),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		ZIndex = 5,
	}, cardActive)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		Padding = UDim.new(0, 6),
	}, headRight)

	local countBadge = new("Frame", {
		Size = UDim2.new(0, 0, 0, 22),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = live.accent,
		BackgroundTransparency = 0.82,
		BorderSizePixel = 0,
		LayoutOrder = 1,
	}, headRight)
	corner(countBadge, 11)
	bind(countBadge, "BackgroundColor3", "accent")
	bind(stroke(countBadge, live.accent, 1, 0.45), "Color", "accent")
	new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, countBadge)
	local countLabel = new("TextLabel", {
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "",
		RichText = true,
		FontFace = NUM.font,
		TextSize = 11,
		TextColor3 = C.muted,
	}, countBadge)

	local refreshBtn = new("TextButton", {
		Size = UDim2.fromOffset(22, 22),
		BackgroundColor3 = FIELD_BG,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = 2,
	}, headRight)
	corner(refreshBtn, 11)
	local refreshStroke = stroke(refreshBtn, C.white, 1, 0.9)
	local refreshScale = new("UIScale", { Scale = 1 }, refreshBtn)
	local refreshIcon = makeIcon(refreshBtn, 14)
	refreshIcon.holder.ClipsDescendants = false
	refreshIcon.holder.AnchorPoint = Vector2.new(0.5, 0.5)
	refreshIcon.holder.Position = UDim2.fromScale(0.5, 0.5)
	refreshIcon.setKind("op-refresh", C.muted)
	iconSize(refreshIcon, 14)
	local spinImg = refreshIcon.holder:FindFirstChildWhichIsA("ImageLabel")

	local refreshHover = false
	connect(refreshBtn.MouseEnter, function()
		refreshHover = true
		tween(refreshBtn, { BackgroundColor3 = FIELD_BG_HOVER }, 0.15)
		tween(refreshStroke, { Color = live.accent, Transparency = 0.3 }, 0.15)
		refreshIcon.fade(live.accent)
		tween(refreshScale, { Scale = 1.08 }, 0.18, Enum.EasingStyle.Back)
	end)
	connect(refreshBtn.MouseLeave, function()
		refreshHover = false
		tween(refreshBtn, { BackgroundColor3 = FIELD_BG }, 0.15)
		tween(refreshStroke, { Color = C.white, Transparency = 0.9 }, 0.15)
		refreshIcon.fade(C.muted)
		tween(refreshScale, { Scale = 1 }, 0.18)
	end)
	connect(refreshBtn.MouseButton1Down, function()
		tween(refreshScale, { Scale = 0.9 }, 0.08, Enum.EasingStyle.Quad)
	end)
	connect(refreshBtn.MouseButton1Up, function()
		tween(refreshScale, { Scale = refreshHover and 1.08 or 1 }, 0.15, Enum.EasingStyle.Back)
	end)

	local spinTween
	local function spin(on)
		if not spinImg then
			return
		end
		if spinTween then
			spinTween:Cancel()
			spinTween = nil
		end
		spinImg.Rotation = 0
		if on then
			spinTween = TweenService:Create(spinImg, TweenInfo.new(0.8, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1), { Rotation = 360 })
			spinTween:Play()
		end
	end

	local LIST_ROW_H, LIST_GAP, LIST_MAX_H, EMPTY_H = 44, 5, 205, 132
	local listFrame = new("ScrollingFrame", {
		Size = UDim2.new(1, 0, 0, EMPTY_H),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3,
		ScrollBarImageColor3 = Color3.fromRGB(58, 62, 76),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		VerticalScrollBarInset = Enum.ScrollBarInset.None,
		LayoutOrder = nx(),
	}, bodyActive)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 1),
		PaddingRight = UDim.new(0, 7),
		PaddingTop = UDim.new(0, 1),
		PaddingBottom = UDim.new(0, 1),
	}, listFrame)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, LIST_GAP) }, listFrame)

	-- забрать подписку одним кликом прямо из списка
	local function revokeNick(nick)
		if opBusy then
			return
		end
		opBusy = true
		spawnT(function()
			local ok, res = pcall(SetUserPlan, nick, "Free")
			cloud.busy = false
			opBusy = false
			if not ok then
				Notify("Owner Panel", tostring(res), 4, "error")
			end
			if not ok or res == false then
				renderActive() -- вернуть кнопке исходный вид
			end
		end)
	end

	-- цвета компактной кнопки отзыва в строке (те же, что были у кнопки Revoke)
	local ROW_REV = {
		bg = Color3.fromRGB(38, 19, 24), bgHover = Color3.fromRGB(70, 28, 38),
		line = Color3.fromRGB(200, 60, 75), lineHover = Color3.fromRGB(255, 92, 112),
		fg = Color3.fromRGB(255, 107, 122), fgHover = Color3.fromRGB(255, 170, 180),
	}

	local function buildEmptyState()
		listFrame.Size = UDim2.new(1, 0, 0, EMPTY_H)
		local empty = new("Frame", { Size = UDim2.new(1, 0, 0, EMPTY_H - 2), BackgroundTransparency = 1 }, listFrame)
		-- полупрозрачная эмблема (щит в круге) строго по центру
		local emblem = new("CanvasGroup", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 14),
			Size = UDim2.fromOffset(68, 68),
			BackgroundTransparency = 1,
			GroupTransparency = 1,
		}, empty)
		local ring = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(60, 60),
			BackgroundColor3 = C.white,
			BackgroundTransparency = 0.95,
			BorderSizePixel = 0,
		}, emblem)
		corner(ring, 30)
		stroke(ring, C.white, 1, 0.9)
		local eIcon = makeIcon(ring, 28)
		eIcon.holder.AnchorPoint = Vector2.new(0.5, 0.5)
		eIcon.holder.Position = UDim2.fromScale(0.5, 0.5)
		eIcon.setKind("op-users-empty", Color3.fromRGB(180, 180, 190))
		iconSize(eIcon, 28)
		local eImg = eIcon.holder:FindFirstChildWhichIsA("ImageLabel")
		if eImg then
			eImg.BackgroundTransparency = 1
			eImg.ImageTransparency = 0.25
		end
		local lbl = new("TextLabel", {
			Position = UDim2.new(0, 0, 0, 92),
			Size = UDim2.new(1, 0, 0, 18),
			BackgroundTransparency = 1,
			Text = "No Private users yet",
			FontFace = F_MED,
			TextSize = 12,
			TextColor3 = C.dim,
			TextTransparency = 1,
		}, empty)
		tween(emblem, { GroupTransparency = 0 }, 0.4)
		tween(lbl, { TextTransparency = 0 }, 0.4)
	end

	renderActive = function()
		for _, c in ipairs(listFrame:GetChildren()) do
			if c:IsA("GuiObject") then
				c:Destroy()
			end
		end
		local names = {}
		for nick, plan in pairs(cloud.users) do
			if plan == "Private" then
				table.insert(names, nick)
			end
		end
		table.sort(names)
		NUM.set(countLabel, #names .. (#names == 1 and " user" or " users"))
		if #names == 0 then
			buildEmptyState()
			return
		end
		local n = #names
		tween(listFrame, { Size = UDim2.new(1, 0, 0, math.min(n * LIST_ROW_H + (n - 1) * LIST_GAP + 2, LIST_MAX_H)) }, 0.22)

		for i, nick in ipairs(names) do
			-- строка-карточка: аватар, ник, UserID и компактная кнопка «×» справа
			local slot = new("Frame", {
				Size = UDim2.new(1, 0, 0, LIST_ROW_H),
				BackgroundTransparency = 1,
				LayoutOrder = i,
			}, listFrame)
			local row = new("CanvasGroup", {
				Size = UDim2.fromScale(1, 1),
				Position = UDim2.fromOffset(10, 0),
				BackgroundColor3 = ROW_BG,
				BorderSizePixel = 0,
				GroupTransparency = 1,
			}, slot)
			corner(row, 8)
			local rowStroke = stroke(row, C.white, 1, 1)
			local hw = isHwidKey(nick) -- HWID-лицензия, а не ник / UserId

			-- кнопка на всю строку: клик подставляет ник в поле ввода
			local hit = new("TextButton", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				AutoButtonColor = false,
				Text = "",
				ZIndex = 1,
			}, row)

			local avWrap = new("Frame", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 8, 0.5, 0),
				Size = UDim2.fromOffset(30, 30),
				BackgroundColor3 = FIELD_BG,
				BorderSizePixel = 0,
				ZIndex = 2,
			}, row)
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, avWrap)
			stroke(avWrap, C.white, 1, 0.88)
			local avIcon = makeIcon(avWrap, 16)
			avIcon.holder.AnchorPoint = Vector2.new(0.5, 0.5)
			avIcon.holder.Position = UDim2.fromScale(0.5, 0.5)
			avIcon.setKind("op-users", C.dim)
			iconSize(avIcon, 16)
			local avImg = new("ImageLabel", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ImageTransparency = 1,
				ScaleType = Enum.ScaleType.Crop,
				ZIndex = 3,
			}, avWrap)
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, avImg)

			-- маленькая точка статуса на уголке аватара
			local dot = new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0, 33, 0.5, 11),
				Size = UDim2.fromOffset(9, 9),
				BackgroundColor3 = live.accent,
				BorderSizePixel = 0,
				ZIndex = 4,
			}, row)
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dot)
			bind(dot, "BackgroundColor3", "accent")
			stroke(dot, ROW_BG, 1.5, 0)

			new("TextLabel", {
				Position = UDim2.fromOffset(46, 7),
				Size = UDim2.new(1, -88, 0, 17),
				BackgroundTransparency = 1,
				Text = hw and cloud.mask(nick) or nick,
				FontFace = F_MED,
				TextSize = 13,
				TextColor3 = C.text,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 2,
			}, row)
			local idLbl = new("TextLabel", {
				Position = UDim2.fromOffset(46, 25),
				Size = UDim2.new(1, -88, 0, 12),
				BackgroundTransparency = 1,
				Text = hw and "HWID License" or "UserID: ...",
				FontFace = F_MONO,
				TextSize = 10,
				TextColor3 = C.dim,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = 2,
			}, row)

			if hw then
				-- HWID: вместо аватарки иконка щита в цвет Accent
				avIcon.setKind("op-shield", live.accent)
				iconSize(avIcon, 16)
				local shieldImg = avIcon.holder:FindFirstChildWhichIsA("ImageLabel")
				if shieldImg then
					bind(shieldImg, "ImageColor3", "accent")
				end
			else
			fetchAvatar(nick, function(id, img)
				if not row.Parent then
					return
				end
				idLbl.Text = id and ("UserID: " .. tostring(id)) or "UserID: unknown"
				if img then
					avImg.Image = img
					avIcon.holder.Visible = false
					tween(avImg, { ImageTransparency = 0 }, 0.25)
				end
			end)
			end

			-- компактная кнопка быстрого отзыва «×»
			local rb = new("TextButton", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -9, 0.5, 0),
				Size = UDim2.fromOffset(24, 24),
				BackgroundColor3 = ROW_REV.bg,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Text = "",
				FontFace = F_BOLD,
				TextSize = 12,
				TextColor3 = ROW_REV.fg,
				ZIndex = 5,
			}, row)
			corner(rb, 7)
			local rbStroke = stroke(rb, ROW_REV.line, 1, 0.45)
			local rbScale = new("UIScale", { Scale = 1 }, rb)
			local xIcon = makeIcon(rb, 12)
			xIcon.holder.AnchorPoint = Vector2.new(0.5, 0.5)
			xIcon.holder.Position = UDim2.fromScale(0.5, 0.5)
			xIcon.setKind("op-x", ROW_REV.fg)
			iconSize(xIcon, 12)

			local rbHover = false
			rb.MouseEnter:Connect(function()
				rbHover = true
				tween(rb, { BackgroundColor3 = ROW_REV.bgHover, TextColor3 = ROW_REV.fgHover }, 0.15)
				tween(rbStroke, { Color = ROW_REV.lineHover, Transparency = 0.05 }, 0.15)
				xIcon.fade(ROW_REV.fgHover)
				tween(rbScale, { Scale = 1.1 }, 0.18, Enum.EasingStyle.Back)
			end)
			rb.MouseLeave:Connect(function()
				rbHover = false
				tween(rb, { BackgroundColor3 = ROW_REV.bg, TextColor3 = ROW_REV.fg }, 0.15)
				tween(rbStroke, { Color = ROW_REV.line, Transparency = 0.45 }, 0.15)
				xIcon.fade(ROW_REV.fg)
				tween(rbScale, { Scale = 1 }, 0.18)
			end)
			rb.MouseButton1Down:Connect(function()
				tween(rbScale, { Scale = 0.9 }, 0.08, Enum.EasingStyle.Quad)
			end)
			rb.MouseButton1Up:Connect(function()
				tween(rbScale, { Scale = rbHover and 1.1 or 1 }, 0.15, Enum.EasingStyle.Back)
			end)
			rb.MouseButton1Click:Connect(function()
				if opBusy then
					return
				end
				sfx.play("button")
				xIcon.holder.Visible = false
				rb.Text = "..."
				revokeNick(nick)
			end)

			hit.MouseEnter:Connect(function()
				tween(rowStroke, { Transparency = 0.8 }, 0.15)
			end)
			hit.MouseLeave:Connect(function()
				tween(rowStroke, { Transparency = 0.93 }, 0.15)
			end)
			hit.MouseButton1Click:Connect(function()
				sfx.play("button")
				box.Text = nick
			end)

			-- плавное появление строки: лёгкий сдвиг слева и проявление, с небольшой задержкой на каждую
			later(math.min((i - 1) * 0.04, 0.3), function()
				if not row.Parent then
					return
				end
				tween(row, { GroupTransparency = 0, Position = UDim2.fromOffset(0, 0) }, 0.28)
				tween(rowStroke, { Transparency = 0.93 }, 0.28)
			end)
		end
	end

	local refreshBusy = false
	connect(refreshBtn.MouseButton1Click, function()
		sfx.play("button")
		if refreshBusy or cloud.busy then
			return
		end
		refreshBusy = true
		spin(true)
		spawnT(function()
			local ok, err = cloud.fetch()
			refreshBusy = false
			spin(false)
			if ok then
				renderActive()
				Notify("Owner Panel", "Private list refreshed", 2.5)
			else
				Notify("Cloud Sync Failed", tostring(err), 4, "error")
			end
		end)
	end)
	renderActive()

	if not cloud.ok then
		later(2.5, function()
			Notify("Cloud Sync", "GitHub unreachable: " .. tostring(cloud.err), 4, "error")
		end)
	end
end)()
-- =============================================================

-- =============================================================

-- ======== DASHBOARD (Category 1 > Dashboard) ========
-- Карточки видны ТОЛЬКО на странице Dashboard, подвкладка Tab 1: на любой другой странице или подвкладке Visible = false.
-- Циклы и события запускаются через spawnT()/connect(), поэтому Unload их останавливает.
local BADGE_STATUS = CurrentPlan -- Owner / Private / Free (синхронно с плашкой в сайдбаре)
local sessionStart = os.clock()
local TeleportService = game:GetService("TeleportService")

local function dashboardOnly(_, page, tabIndex)
	return page == "Dashboard" and tabIndex == 1
end

-- Строка "название слева / значение справа (моноширинный шрифт)". Возвращает метку значения.
local function statRow(parent, name, layoutOrder)
	local row = new("Frame", { Size = UDim2.new(1, 0, 0, 22), BackgroundTransparency = 1, LayoutOrder = layoutOrder }, parent)
	new("TextLabel", {
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = name,
		FontFace = F_MED,
		TextSize = 13,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, row)
	local value = new("TextLabel", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = NUM.fmt("--"),
		RichText = true,
		FontFace = NUM.font,
		TextSize = 13,
		TextColor3 = live.activeText,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, row)
	bind(value, "TextColor3", "activeText")
	return value
end

-- Карточка профиля: аватарка с акцентной обводкой, приветствие, User ID, бейдж статуса
local bodyProfile, cardProfile = createCard(colLeft, "Profile", {}, dashboardOnly)
do
	-- едва заметный оттенок Accent сверху вниз (за содержимым карточки, красится темой). Одинаков для Owner / Private / Free;
	-- фон самой карточки - стандартный тёмный (panel темы). Цветным по плану остаётся только бейдж статуса под User ID.
	local tint = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = live.accent,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, cardProfile)
	bind(tint, "BackgroundColor3", "accent")
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0.86 }, { 0.65, 0.96 }, { 1, 1 }) }, tint)

	local row = new("Frame", { Size = UDim2.new(1, 0, 0, 72), BackgroundTransparency = 1, LayoutOrder = 1 }, bodyProfile)

	local avatarFrame = new("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 2, 0.5, 0),
		Size = UDim2.fromOffset(64, 64),
		BackgroundColor3 = Color3.fromRGB(42, 45, 58),
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, row)
	corner(avatarFrame, 32)
	bind(stroke(avatarFrame, live.accent, 2), "Color", "accent") -- стандартная обводка в цвет Accent темы
	local avatarImg = new("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = "" }, avatarFrame)
	corner(avatarImg, 32)
	spawnT(function()
		local ok, url = pcall(function()
			return Players:GetUserThumbnailAsync(lp.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size150x150)
		end)
		if ok then
			avatarImg.Image = url
		end
	end)

	local info = new("Frame", {
		Position = UDim2.new(0, 82, 0, 0),
		Size = UDim2.new(1, -82, 1, 0),
		BackgroundTransparency = 1,
	}, row)
	new("UIListLayout", {
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 4),
	}, info)

	local welcome = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
		Text = "Welcome back, " .. lp.DisplayName .. "!",
		FontFace = F_BOLD,
		TextSize = 16,
		TextColor3 = live.activeText,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		LayoutOrder = 1,
	}, info)
	bind(welcome, "TextColor3", "activeText")
	fx.anonReg(welcome, function(on)
		return "Welcome back, " .. (on and fx.anon.label or fx.anon.display) .. "!"
	end)

	local uidLabel = NUM.track(new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 16),
		BackgroundTransparency = 1,
		Text = NUM.fmt("User ID: " .. tostring(lp.UserId)),
		RichText = true,
		FontFace = NUM.font,
		TextSize = 12,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 2,
	}, info), "User ID: " .. tostring(lp.UserId))
	fx.anonReg(uidLabel, function(on)
		local raw = on and "User ID: Hidden" or ("User ID: " .. tostring(fx.anon.userId))
		NUM.labels[uidLabel] = { raw = raw } -- чтобы перекраска темы не вернула реальный ID
		return NUM.fmt(raw)
	end)

	-- бейдж статуса: тот же стиль, что у плашки плана в шапке сайдбара (Owner / Private / Free)
	local badge = new("Frame", {
		Size = UDim2.new(0, 0, 0, 22),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		LayoutOrder = 3,
	}, info)
	corner(badge, 5)
	new("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, badge)
	local badgeText = new("TextLabel", {
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Text = "Status: " .. BADGE_STATUS,
		TextSize = 11,
	}, badge)

	if CurrentPlan == "Owner" then
		-- тёмно-пурпурный/золотой градиент, переливающийся золотисто-розовый контур, золотой текст Montserrat Black
		new("UIGradient", {
			Rotation = 20,
			Color = ColorSequence.new(Color3.fromRGB(45, 20, 65), Color3.fromRGB(60, 42, 15)),
		}, badge)
		local ownerStroke = stroke(badge, Color3.new(1, 1, 1), 1.2, 0)
		local strokeGrad = new("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 205, 85)),
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 140, 190)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 205, 85)),
			}),
		}, ownerStroke)
		spawnT(function()
			while not unloaded and badge.Parent do
				strokeGrad.Rotation = 0
				TweenService:Create(strokeGrad, TweenInfo.new(3, Enum.EasingStyle.Linear), { Rotation = 360 }):Play()
				task.wait(3)
			end
		end)
		badgeText.FontFace = Font.fromEnum(Enum.Font.MontserratBlack)
		badgeText.TextColor3 = Color3.new(1, 1, 1)
		new("UIGradient", {
			Rotation = 90,
			Color = ColorSequence.new(Color3.fromRGB(255, 240, 170), Color3.fromRGB(255, 190, 60)),
		}, badgeText)
	elseif CurrentPlan == "Private" then
		-- акцентный градиент в цвет темы (следует за темой через bind)
		badge.BackgroundColor3 = live.accent
		bind(badge, "BackgroundColor3", "accent")
		new("UIGradient", { Rotation = 20, Transparency = seq({ 0, 0.55 }, { 1, 0.85 }) }, badge)
		bind(stroke(badge, live.accent, 1, 0.2), "Color", "accent")
		badgeText.FontFace = F_BOLD
		badgeText.TextColor3 = Color3.new(1, 1, 1)
	else
		-- Free: строгая тёмная плашка #161820 с тонкой серой обводкой
		badge.BackgroundColor3 = Color3.fromRGB(22, 24, 32)
		stroke(badge, Color3.fromRGB(75, 79, 94), 1, 0.2)
		badgeText.FontFace = F_BOLD
		badgeText.TextColor3 = Color3.fromRGB(145, 150, 165)
	end

	-- Executor / HWID: тонкий разделитель и две строки в стиле Session Stats
	divider(bodyProfile, { Size = UDim2.new(1, 0, 0, 1), LayoutOrder = 2 })

	local exValue = statRow(bodyProfile, "Executor", 3)
	exValue.RichText = false
	exValue.TextTruncate = Enum.TextTruncate.AtEnd
	exValue.Text = cloud.CurrentExecutor

	-- HWID: замаскированное значение XXXX\u{2022}\u{2022}\u{2022}\u{2022}XXXX - кнопка; hover красит в Accent, клик копирует полный ключ
	local hwidStub = statRow(bodyProfile, "HWID", 4)
	local hwidRow = hwidStub.Parent
	hwidStub:Destroy()
	local hwidBtn = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0.5, 0, 1, 0),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = cloud.mask(cloud.CurrentHWID),
		FontFace = NUM.font,
		TextSize = 13,
		TextColor3 = live.activeText,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, hwidRow)
	local hwidHover = new("NumberValue", { Value = 0 }, hwidBtn) -- 0 = покой, 1 = hover
	local function paintHwid()
		hwidBtn.TextColor3 = live.activeText:Lerp(live.accent, hwidHover.Value)
	end
	connect(hwidHover.Changed, paintHwid)
	table.insert(themeSteps, paintHwid) -- следует за темой и Chroma
	connect(hwidBtn.MouseEnter, function()
		tween(hwidHover, { Value = 1 }, 0.15)
	end)
	connect(hwidBtn.MouseLeave, function()
		tween(hwidHover, { Value = 0 }, 0.15)
	end)
	connect(hwidBtn.MouseButton1Click, function()
		sfx.play("button")
		if cloud.CurrentHWID == "Unavailable" then
			Notify("HWID", "HWID is unavailable on this executor", 3.5)
		elseif typeof(setclipboard) == "function" and pcall(setclipboard, cloud.CurrentHWID) then
			Notify("HWID", "HWID copied to clipboard!", 3)
		else
			Notify("HWID", "Clipboard is not supported by this executor", 3.5)
		end
	end)
end

-- Статистика сессии: таймер, FPS, Ping (FPS и Ping берутся из тех же замеров, что и Watermark)
local bodyStats, cardStats = createCard(colLeft, "Session Stats", {}, dashboardOnly)
local timeValue = statRow(bodyStats, "Session Time", 1)
local fpsValue = statRow(bodyStats, "Client FPS", 2)
local pingValue = statRow(bodyStats, "Network Ping", 3)

local function formatSession(sec)
	sec = math.floor(sec)
	local h, m, s = sec // 3600, (sec % 3600) // 60, sec % 60
	if h > 0 then
		return string.format("%dh %02dm %02ds", h, m, s)
	end
	return string.format("%02dm %02ds", m, s)
end

spawnT(function()
	while true do
		if cardStats.Visible then -- пока страница скрыта, ничего не обновляем
			NUM.set(timeValue, formatSession(os.clock() - sessionStart))
			NUM.set(fpsValue, lastFps and (lastFps .. " FPS") or "-- FPS")
			NUM.set(pingValue, lastPing and (lastPing .. " ms") or "-- ms")
		end
		task.wait(0.5)
	end
end)

-- Соцсети и поддержка: плашка Discord (клик копирует ник variableup). Карточка с анимированной рамкой Accent - как остальные.
do
	local DISCORD_USER = "variableup"
	local DISCORD_BLUE = Color3.fromRGB(88, 101, 242) -- #5865F2
	local EMERALD = Color3.fromRGB(16, 185, 129)
	local SUB_TEXT = "Support & feedback \u{2022} Click to copy username"
	local PLATE_BG = Color3.fromRGB(18, 19, 24) -- #121318

	local bodySocial = createCard(colLeft, "Socials & Support", {}, dashboardOnly)

	local plate = new("TextButton", {
		Name = "DiscordPlate",
		Size = UDim2.new(1, 0, 0, 56),
		BackgroundColor3 = PLATE_BG,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = 1,
	}, bodySocial)
	corner(plate, 8)
	local plateStroke = stroke(plate, C.white, 1, 0.9)
	local plateScale = new("UIScale", { Scale = 1 }, plate)

	local icon = new("ImageLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.5, 0),
		Size = UDim2.fromOffset(32, 32),
		BackgroundTransparency = 1,
		ScaleType = Enum.ScaleType.Fit,
		Image = "rbxassetid://8248378219",
	}, plate)
	-- если иконка не загрузилась за 4 секунды - запасной вариант через rbxthumb
	spawnT(function()
		local waited = 0
		while waited < 4 and not icon.IsLoaded do
			task.wait(0.25)
			waited += 0.25
		end
		if not icon.IsLoaded and icon.Parent then
			icon.Image = "rbxthumb://type=Asset&id=119731774091515&w=150&h=150"
		end
	end)

	new("TextLabel", {
		Position = UDim2.new(0, 56, 0, 10),
		Size = UDim2.new(1, -66, 0, 18),
		BackgroundTransparency = 1,
		Text = "Discord \u{2022} " .. DISCORD_USER,
		FontFace = F_BOLD,
		TextSize = 14,
		TextColor3 = C.white,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, plate)
	local subLabel = new("TextLabel", {
		Position = UDim2.new(0, 56, 0, 30),
		Size = UDim2.new(1, -66, 0, 16),
		BackgroundTransparency = 1,
		Text = SUB_TEXT,
		FontFace = F_MED,
		TextSize = 12,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, plate)

	-- наведение: обводка плавно становится цветом Discord
	connect(plate.MouseEnter, function()
		tween(plateStroke, { Color = DISCORD_BLUE, Transparency = 0 }, 0.18)
	end)
	connect(plate.MouseLeave, function()
		tween(plateStroke, { Color = C.white, Transparency = 0.9 }, 0.18)
	end)

	local gen = 0
	connect(plate.MouseButton1Click, function()
		sfx.play("button")
		-- пружина: 1 -> 0.96 -> 1
		tween(plateScale, { Scale = 0.96 }, 0.09, Enum.EasingStyle.Quad)
		later(0.09, function()
			tween(plateScale, { Scale = 1 }, 0.09, Enum.EasingStyle.Back)
		end)

		if not (typeof(setclipboard) == "function" and pcall(setclipboard, DISCORD_USER)) then
			Notify("Discord", "Clipboard is not supported by this executor", 3.5)
			return
		end
		gen += 1
		local g = gen
		subLabel.Text = "Copied '" .. DISCORD_USER .. "' to clipboard!"
		subLabel.TextColor3 = EMERALD
		Notify("Discord", "Username '" .. DISCORD_USER .. "' copied to clipboard!", 3)
		later(1.5, function()
			if g == gen and subLabel.Parent then -- повторный клик продлевает показ подписи
				subLabel.Text = SUB_TEXT
				subLabel.TextColor3 = C.muted
			end
		end)
	end)

	-- ======== Send Feedback: поле ввода + кнопка (Embed уходит на WEBHOOK_URL, кулдаун 30 сек) ========
	local FEEDBACK_COOLDOWN = 30
	local MAX_LEN = 1000

	local fbWrap = new("Frame", {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, bodySocial)
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, fbWrap)

	new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundTransparency = 1,
		Text = "Send Feedback",
		FontFace = F_BOLD,
		TextSize = 12,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = 1,
	}, fbWrap)

	local box = new("TextBox", {
		Size = UDim2.new(1, 0, 0, 72),
		BackgroundColor3 = PLATE_BG,
		BorderSizePixel = 0,
		Text = "",
		PlaceholderText = "Report a bug or suggest a feature...",
		PlaceholderColor3 = C.dim,
		FontFace = F_MED,
		TextSize = 13,
		TextColor3 = C.white,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		MultiLine = true,
		ClearTextOnFocus = false,
		LayoutOrder = 2,
	}, fbWrap)
	corner(box, 8)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
	}, box)
	local boxStroke = stroke(box, C.white, 1, 0.9)
	connect(box.Focused, function()
		tween(boxStroke, { Color = live.accent, Transparency = 0.2 }, 0.15)
	end)
	connect(box.FocusLost, function()
		tween(boxStroke, { Color = C.white, Transparency = 0.9 }, 0.15)
	end)
	connect(box:GetPropertyChangedSignal("Text"), function()
		if #box.Text > MAX_LEN then
			box.Text = string.sub(box.Text, 1, MAX_LEN)
		end
	end)

	-- Send to Discord: глубокая тёмная база, верхнее свечение #5865F2 (~20%), обводка с градиентом прозрачности, иконка send + текст
	local SEND_COL, SEND_HOVER, SEND_WAIT = Color3.fromRGB(18, 19, 34), Color3.fromRGB(25, 27, 50), Color3.fromRGB(26, 28, 38)
	local SEND_FG, SEND_FG_HOVER = Color3.fromHex("#C9D1FF"), Color3.fromHex("#EEF1FF")
	local GLOW_T, GLOW_T_HOVER = 0.8, 0.62 -- прозрачность свечения: ~20% яркости, на hover сильнее
	local sendBtn = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 34),
		BackgroundColor3 = SEND_COL,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = 3,
	}, fbWrap)
	corner(sendBtn, 8)
	local sendScale = new("UIScale", { Scale = 1 }, sendBtn)
	-- объём: светлее сверху, темнее снизу
	new("UIGradient", { Rotation = 90, Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 176, 176)) }, sendBtn)
	-- верхнее свечение Discord: сверху ярко, к середине и низу растворяется в тёмный фон
	local sendGlow = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = DISCORD_BLUE,
		BackgroundTransparency = GLOW_T,
		BorderSizePixel = 0,
		Active = false,
	}, sendBtn)
	corner(sendGlow, 8)
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0 }, { 0.5, 0.5 }, { 1, 1 }) }, sendGlow)
	-- обводка 1px: сверху 0.25, книзу ~0.75 (градиент поверх базовой прозрачности)
	local sendStroke = stroke(sendBtn, DISCORD_BLUE, 1, 0.25)
	new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0 }, { 1, 0.667 }) }, sendStroke)

	-- текст строго по центру кнопки
	local sendLabel = new("TextLabel", {
		Position = UDim2.fromScale(0, 0),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "Send to Discord",
		FontFace = F_BOLD,
		TextSize = 13,
		TextColor3 = SEND_FG,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
	}, sendBtn)

	local lastSent = -math.huge
	local sending = false
	local function cooldownLeft()
		return math.max(0, FEEDBACK_COOLDOWN - (os.clock() - lastSent))
	end
	local function refreshBtn(hover)
		local bg, fg, lineCol, lineT, glowT
		if sending then
			sendLabel.Text = "Sending..."
		elseif cooldownLeft() > 0 then
			sendLabel.Text = "Wait " .. math.ceil(cooldownLeft()) .. "s"
		else
			sendLabel.Text = "Send to Discord"
		end
		if sending or cooldownLeft() > 0 then
			bg, fg, lineCol, lineT, glowT = SEND_WAIT, C.muted, C.white, 0.8, 1
		else
			bg = hover and SEND_HOVER or SEND_COL
			fg = hover and SEND_FG_HOVER or SEND_FG
			lineCol, lineT = DISCORD_BLUE, hover and 0.05 or 0.25
			glowT = hover and GLOW_T_HOVER or GLOW_T
		end
		tween(sendBtn, { BackgroundColor3 = bg }, 0.2)
		tween(sendLabel, { TextColor3 = fg }, 0.2)
		tween(sendStroke, { Color = lineCol, Transparency = lineT }, 0.2)
		tween(sendGlow, { BackgroundTransparency = glowT }, 0.2)
	end
	local btnHover = false
	connect(sendBtn.MouseEnter, function() btnHover = true refreshBtn(true) end)
	connect(sendBtn.MouseLeave, function() btnHover = false refreshBtn(false) end)
	-- обратный отсчёт кулдауна на кнопке (только пока карточка видна)
	spawnT(function()
		while true do
			task.wait(0.5)
			if cooldownLeft() > 0 and fbWrap.Parent and not sending then
				refreshBtn(btnHover)
			elseif sendLabel.Text:sub(1, 4) == "Wait" then
				refreshBtn(btnHover)
			end
		end
	end)

	connect(sendBtn.MouseButton1Click, function()
		if WEBHOOK_URL == "" then
			Notify("Feedback", "Feedback is not available in this build", 3)
			return
		end
		if sending then
			return
		end
		if cooldownLeft() > 0 then
			Notify("Feedback", "Please wait " .. math.ceil(cooldownLeft()) .. "s before sending another message", 3)
			return
		end
		local msg = string.gsub(box.Text, "^%s+", "")
		msg = string.gsub(msg, "%s+$", "")
		if msg == "" then
			Notify("Feedback", "Write a message first", 3)
			return
		end
		sfx.play("button")
		sendGlow.BackgroundTransparency = 0.4 -- вспышка свечения (дальше гаснет в refreshBtn)
		tween(sendScale, { Scale = 0.96 }, 0.09, Enum.EasingStyle.Quad)
		later(0.09, function()
			tween(sendScale, { Scale = 1 }, 0.09, Enum.EasingStyle.Back)
		end)

		sending = true
		lastSent = os.clock() -- кулдаун стартует сразу: повторный клик во время отправки ничего не делает
		refreshBtn(false)
		spawnT(function()
			local ok, err = fx.postWebhook({
				title = "User Feedback",
				description = msg,
				color = 1052688,
				author = { name = lp.DisplayName .. " (@" .. lp.Name .. ")" },
				fields = {
					{ name = "From", value = fx.playerField(), inline = false },
					{ name = "Plan", value = CurrentPlan, inline = true },
					{ name = "Game", value = fx.gameField(), inline = false },
					{ name = "Time", value = os.date("%Y-%m-%d %H:%M:%S"), inline = false },
				},
			})
			sending = false
			if ok then
				box.Text = ""
				Notify("Feedback Sent", "Your message was delivered to Discord!", 3)
			else
				lastSent = -math.huge -- не доставлено: кулдаун снимаем, текст остаётся в поле
				Notify("Feedback Failed", tostring(err), 4)
			end
			refreshBtn(btnHover)
		end)
	end)
end

-- Информация о сервере + Rejoin / Server Hop
local bodyServer = createCard(colRight, "Server Info", {}, dashboardOnly)

-- Шапка: иконка плейса 48x48, название (GothamBold), под ним Place ID моноширинным шрифтом
do
	local head = new("Frame", { Size = UDim2.new(1, 0, 0, 48), BackgroundTransparency = 1, LayoutOrder = 1 }, bodyServer)

	local placeIcon = new("ImageLabel", {
		Size = UDim2.fromOffset(48, 48),
		BackgroundColor3 = Color3.fromRGB(42, 45, 58),
		BorderSizePixel = 0,
		Image = "rbxthumb://type=GameIcon&id=" .. tostring(game.PlaceId) .. "&w=150&h=150",
	}, head)
	corner(placeIcon, 8)
	bind(stroke(placeIcon, live.accent, 1, 0.45), "Color", "accent")

	-- если иконка по PlaceId не загрузилась за 4 секунды, пробуем по GameId (ID вселенной)
	spawnT(function()
		local waited = 0
		while waited < 4 and not placeIcon.IsLoaded do
			task.wait(0.25)
			waited += 0.25
		end
		if not placeIcon.IsLoaded and game.GameId ~= 0 then
			placeIcon.Image = "rbxthumb://type=GameIcon&id=" .. tostring(game.GameId) .. "&w=150&h=150"
		end
	end)

	local nameLabel = new("TextLabel", {
		Position = UDim2.new(0, 60, 0, 4),
		Size = UDim2.new(1, -60, 0, 20),
		BackgroundTransparency = 1,
		Text = "Loading...",
		FontFace = F_BOLD,
		TextSize = 14,
		TextColor3 = live.activeText,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, head)
	bind(nameLabel, "TextColor3", "activeText")

	NUM.track(new("TextLabel", {
		Position = UDim2.new(0, 60, 0, 28),
		Size = UDim2.new(1, -60, 0, 16),
		BackgroundTransparency = 1,
		Text = NUM.fmt("Place ID: " .. tostring(game.PlaceId)),
		RichText = true,
		FontFace = NUM.font,
		TextSize = 12,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, head), "Place ID: " .. tostring(game.PlaceId))

	spawnT(function()
		local ok, name = pcall(function()
			return MarketplaceService:GetProductInfo(game.PlaceId).Name
		end)
		nameLabel.Text = (ok and type(name) == "string" and name ~= "") and name or "Unknown place"
	end)
end

local playersValue = statRow(bodyServer, "Players", 2)
-- тонкий прогресс-бар заполненности сервера (цвет Accent)
local barTrack = new("Frame", {
	Size = UDim2.new(1, 0, 0, 4),
	BackgroundColor3 = C.white,
	BackgroundTransparency = 0.94,
	BorderSizePixel = 0,
	LayoutOrder = 3,
}, bodyServer)
corner(barTrack, 2)
local barFill = new("Frame", {
	Size = UDim2.fromScale(0, 1),
	BackgroundColor3 = live.accent,
	BorderSizePixel = 0,
}, barTrack)
corner(barFill, 2)
bind(barFill, "BackgroundColor3", "accent")

local function refreshPlayers(leaving)
	local n = #Players:GetPlayers()
	if leaving and leaving.Parent == Players then
		n -= 1 -- PlayerRemoving срабатывает, пока игрок ещё числится в Players
	end
	NUM.set(playersValue, string.format("%d / %d players", n, Players.MaxPlayers))
	tween(barFill, { Size = UDim2.fromScale(math.clamp(n / math.max(Players.MaxPlayers, 1), 0, 1), 1) }, 0.3)
end
refreshPlayers()
connect(Players.PlayerAdded, function()
	refreshPlayers()
end)
connect(Players.PlayerRemoving, function(p)
	refreshPlayers(p)
end)

local serverBtnRow = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, LayoutOrder = 4 }, bodyServer)
new("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	SortOrder = Enum.SortOrder.LayoutOrder,
	Padding = UDim.new(0, 10),
}, serverBtnRow)

local serverBusy = false

fx.actionButton(serverBtnRow, { text = "Rejoin Server", order = 1, size = UDim2.new(0.5, -5, 0, 32), pal = fx.ACTION_PAL.green, sound = true, onClick = function()
	if serverBusy then
		return
	end
	serverBusy = true
	Notify("Rejoin Server", "Rejoining the current server...", 3)
	local ok, err = pcall(function()
		TeleportService:TeleportToPlaceInstance(game.PlaceId, game.JobId, lp)
	end)
	if not ok then
		Notify("Rejoin Failed", tostring(err), 4)
	end
	later(3, function()
		serverBusy = false
	end)
end })

-- Server Hop: берёт список публичных серверов и заходит на тот, где меньше всего игроков (и есть место).
-- Список запрашивается через game:HttpGet, который есть не в каждой среде - поэтому всё в pcall.
fx.actionButton(serverBtnRow, { text = "Server Hop", order = 2, size = UDim2.new(0.5, -5, 0, 32), pal = fx.ACTION_PAL.cyan, sound = true, onClick = function()
	if serverBusy then
		return
	end
	serverBusy = true
	Notify("Server Hop", "Searching for a less crowded server...", 3)
	spawnT(function()
		local ok, result = pcall(function()
			local url = "https://games.roblox.com/v1/games/" .. game.PlaceId .. "/servers/Public?sortOrder=Asc&limit=100"
			return HttpService:JSONDecode(game:HttpGet(url))
		end)
		if not ok or type(result) ~= "table" or type(result.data) ~= "table" then
			Notify("Server Hop Failed", "Could not load the server list", 4)
			serverBusy = false
			return
		end

		local best
		for _, sv in ipairs(result.data) do
			local playing, maxP = tonumber(sv.playing), tonumber(sv.maxPlayers)
			if type(sv.id) == "string" and sv.id ~= game.JobId and playing and maxP and playing < maxP then
				if not best or playing < tonumber(best.playing) then
					best = sv
				end
			end
		end
		if not best then
			Notify("Server Hop", "No free servers found", 4)
			serverBusy = false
			return
		end

		Notify("Server Hop", "Joining a server with " .. tostring(best.playing) .. " players...", 3)
		local okTp, err = pcall(function()
			TeleportService:TeleportToPlaceInstance(game.PlaceId, best.id, lp)
		end)
		if not okTp then
			Notify("Server Hop Failed", tostring(err), 4)
		end
		later(3, function()
			serverBusy = false
		end)
	end)
end })
-- Changelog: список обновлений текущей сборки. Теги [NEW] / [UPD] красятся в Accent и следуют за темой
-- (статус "Free" остаётся только в профиле и лоадере).
local bodyChangelog = createCard(colRight, "Changelog", {}, dashboardOnly)
local CHANGELOG = {
	{ "NEW", "Custom Launcher, Key System & Telegram link" },
	{ "NEW", "Background Particles, Blur & Anti-AFK protection" },
	{ "UPD", "Dynamic Theme Engine, Chroma & ColorPicker" },
	{ "UPD", "World Visuals, Sakura Skybox & Custom Sky ID" },
	{ "UPD", "Real-time Watermark, Analytics & Notifications" },
}
local changelogLabels = {}
local function hexOf(c)
	return string.format("#%02X%02X%02X", math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
end
local function renderChangelog()
	for i, lbl in ipairs(changelogLabels) do
		local entry = CHANGELOG[i]
		local safe = string.gsub(entry[2], "&", "&amp;") -- RichText: амперсанд экранируем
		lbl.Text = string.format('\u{2022}  <font color="%s">[%s]</font>  %s', hexOf(live.accent), entry[1], safe)
	end
end
-- свой контейнер: компактный отступ между строками (6px) вместо общего 12px у Body
local changelogList = new("Frame", {
	Size = UDim2.new(1, 0, 0, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	BackgroundTransparency = 1,
	LayoutOrder = 1,
}, bodyChangelog)
new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, changelogList)
for i = 1, #CHANGELOG do
	changelogLabels[i] = new("TextLabel", {
		Size = UDim2.new(1, 0, 0, 16), -- фиксированная высота строки: все пункты на одной ровной сетке
		BackgroundTransparency = 1,
		RichText = true,
		Text = "",
		FontFace = F_MED,
		TextSize = 12,
		TextColor3 = C.muted,
		TextWrapped = false, -- без переноса: один пункт = одна строка
		TextTruncate = Enum.TextTruncate.AtEnd, -- запасной вариант на узком окне: многоточие вместо второй строки
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
		LayoutOrder = i,
	}, changelogList)
end
renderChangelog()
table.insert(themeSteps, renderChangelog)
-- =============================================================

-- Появление контента. fast = переключение подвкладки: без задержек, fade-in 0.16 сек + микро-сдвиг вверх на 7px.
-- Смена страницы: короткий каскад только по ВИДИМЫМ карточкам (скрытые не занимают очередь).
local replayGen = 0
local cardTweens = {}
local colsTween
local function replayCards(fast)
	replayGen += 1
	local gen = replayGen
	if colsTween then
		colsTween:Cancel()
	end
	if fast then
		cols.Position = UDim2.fromOffset(0, 7)
		colsTween = tween(cols, { Position = UDim2.fromOffset(0, 0) }, 0.2)
	else
		cols.Position = UDim2.fromOffset(0, 8)
		colsTween = tween(cols, { Position = UDim2.fromOffset(0, 0) }, 0.22)
	end
	local n = 0
	for _, card in ipairs(cards) do
		if cardTweens[card] then
			cardTweens[card]:Cancel()
		end
		if card.Visible then
			card.GroupTransparency = 1
			setCardStroke(card, 1) -- контур скрыт, пока карточка не начала проявляться
			if fast then
				cardTweens[card] = tween(card, { GroupTransparency = 0 }, 0.16)
				setCardStroke(card, 0, 0.16)
			else
				later(n * 0.03, function()
					if gen ~= replayGen then
						return
					end
					cardTweens[card] = tween(card, { GroupTransparency = 0 }, 0.22)
					setCardStroke(card, 0, 0.22)
				end)
				n += 1
			end
		else
			card.GroupTransparency = 0
			setCardStroke(card, 1) -- скрытая карточка не должна светить контуром
		end
	end
end
fx.replayCards = replayCards

----------------------------------------------------------------------
-- ПОДВКЛАДКИ (логика)
----------------------------------------------------------------------
local tabSets = {} -- "default" и по набору на страницы со своими подвкладками
-- У каждой страницы свой набор подвкладок. Несколько - только у Themes, у остальных одна осмысленная вкладка
-- (Tab 2 и Tab 3 нигде больше не показываются). Набор TABS остаётся запасным для страниц, которых нет в списке.
local PAGE_TABS = {
	Dashboard = { "Overview" },
	Analytics = { "Statistics" },
	Targets = { "Main" },
	Players = { "Main" },
	World = { "Main" },
	More = { "Extras" },
	General = { "Main" },
	Themes = { "Sakura Neon", "Carbon Noir", "Emerald Jade", "Arctic Cyan", "Royal Amethyst" },
	Effects = { "Main" },
	["Owner Panel"] = (CurrentPlan == "Owner") and { "Manage" } or nil, -- вкладка только для владельца
	["Private Panel"] = { "Identity", "Visuals", "Camera & Utility" }, -- VIP-страница: Private/Owner видят контент, Free - экран блокировки
}

local function selectTab(entry, instant, skipReplay)
	local set = entry.set
	currentTab = entry
	set.selected = entry.index
	for _, e in ipairs(set.entries) do
		local on = (e == entry)
		e.active = on
		e.btn.FontFace = on and F_SEMI or F_MED
		local col = on and live.activeText or C.dim
		if instant then
			e.btn.TextColor3 = col
			e.btn.BackgroundTransparency = 1
		else
			tween(e.btn, { TextColor3 = col, BackgroundTransparency = 1 }, 0.22)
		end
	end
	-- подложка-«таблетка» плавно переезжает к активной вкладке и подстраивает ширину
	local pos = UDim2.new(0, entry.x, 0.5, 0)
	local size = UDim2.new(0, entry.w, 1, 0)
	if instant then
		set.pill.Position = pos
		set.pill.Size = size
	else
		tween(set.pill, { Position = pos, Size = size }, 0.25, Enum.EasingStyle.Quint)
	end
	updateCards()
	if not skipReplay then
		replayCards(true) -- клик по подвкладке: контент мягко проявляется со сдвигом вверх на 7px
	end
end

local function showTabSet(set, instant)
	for _, st in pairs(tabSets) do
		st.holder.Visible = (st == set)
	end
	selectTab(set.entries[set.selected], instant, true)
end

local TAB_BAR_PAD, TAB_BAR_H = 3, 32
local function makeTabSet(key, names, holder)
	local set = { holder = holder, entries = {}, selected = 1 }

	-- размеры «Glass Pill»
	local BAR_H = 34 -- высота панели
	local PAD = 3 -- одинаковый отступ со всех сторон -> пилюля 28px по высоте
	local ICON_PX, ICON_GAP, SIDE_PAD = 14, 6, 10
	local GAP = 4 -- расстояние между подвкладками

	-- мини-иконки: из уже имеющихся в скрипте (ICON_IMAGES), Overview - Lucide layout-grid
	local function iconFor(name)
		if name == "Overview" then
			return "rbxassetid://10723407389" -- layout-grid
		elseif name == "Statistics" then
			return ICON_IMAGES["bar-chart"].id
		elseif name == "Extras" then
			return ICON_IMAGES["sparkles"].id
		elseif name == "Manage" then
			return ICON_IMAGES["owner-crown"].id
		elseif name == "Lounge" or name == "Identity" then
			return ICON_IMAGES["users"].id
		elseif name == "Visuals" then
			return ICON_IMAGES["sparkles"].id
		elseif name == "Camera & Utility" then
			return ICON_IMAGES["crosshair"].id
		elseif name == "Sakura Neon" or name == "Carbon Noir" or name == "Emerald Jade" or name == "Arctic Cyan" or name == "Royal Amethyst" then
			return ICON_IMAGES["palette"].id
		elseif name == "Main" then
			return ICON_IMAGES["sliders"].id
		end
		return "rbxassetid://10723407389"
	end

	-- кнопки стоят по явным координатам (ширины считаются заранее), поэтому layout холдера не нужен
	local lay = holder:FindFirstChildOfClass("UIListLayout")
	if lay then
		lay:Destroy()
	end
	local sizes, total = {}, 0
	for i, name in ipairs(names) do
		local textW = math.ceil(measure(name, 13, F_SEMI, 400).X)
		sizes[i] = { textW = textW, w = SIDE_PAD + ICON_PX + ICON_GAP + textW + SIDE_PAD }
		total += sizes[i].w + (i > 1 and GAP or 0)
	end

	-- контейнер: одна подвкладка - без подложки и обводки (прозрачный); две и больше - лёгкая подложка и еле заметная рамка
	local multi = #names > 1
	holder.Position = UDim2.new(0, 24, 0, 6)
	holder.Size = UDim2.new(0, total + PAD * 2, 0, BAR_H)
	holder.BackgroundColor3 = C.panel
	holder.BackgroundTransparency = multi and 0.5 or 1
	holder.BorderSizePixel = 0
	bind(holder, "BackgroundColor3", "panel")
	new("UICorner", { CornerRadius = UDim.new(0, 8) }, holder)
	local holderStroke = stroke(holder, C.white, 1, 0.88)
	holderStroke.Enabled = multi
	new("UIPadding", {
		PaddingLeft = UDim.new(0, PAD),
		PaddingRight = UDim.new(0, PAD),
		PaddingTop = UDim.new(0, PAD),
		PaddingBottom = UDim.new(0, PAD),
	}, holder)

	-- скользящая стеклянная пилюля (Position/Size анимирует selectTab: Quint, 0.25 с)
	-- BackgroundTransparency = 0, а нужная прозрачность целиком задаётся градиентом (0.88 -> 0.96)
	local pill = new("Frame", {
		Name = "Pill",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0, sizes[1].w, 1, 0),
		BackgroundColor3 = C.accent,
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, holder)
	corner(pill, 7)
	bind(pill, "BackgroundColor3", "accent")
	new("UIGradient", {
		Rotation = 90,
		Transparency = seq({ 0, 0.88 }, { 1, 0.96 }),
	}, pill)

	-- рамка 1px со стеклянным бликом: сверху 0.35, к низу растворяется до 0.95
	local pillStroke = new("UIStroke", {
		Color = C.white,
		Thickness = 1,
		Transparency = 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, pill)
	new("UIGradient", {
		Rotation = 90,
		Transparency = seq({ 0, 0.35 }, { 1, 0.95 }),
	}, pillStroke)

	set.pill = pill

	local x = 0 -- положение внутри холдера (после UIPadding)
	for i, name in ipairs(names) do
		local textW, w = sizes[i].textW, sizes[i].w
		local btn = new("TextButton", {
			Position = UDim2.fromOffset(x, 0),
			Size = UDim2.new(0, w, 1, 0),
			BackgroundColor3 = C.white,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "", -- текст рисует label внутри контента (рядом с иконкой)
			FontFace = F_MED,
			TextSize = 13,
			TextColor3 = C.dim,
			LayoutOrder = i,
		}, holder)
		corner(btn, 7)

		-- контент: иконка 14x14 + текст, отступ 6px через UIListLayout
		local content = new("Frame", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
		}, btn)
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			SortOrder = Enum.SortOrder.LayoutOrder,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, ICON_GAP),
		}, content)

		local icon = new("ImageLabel", {
			LayoutOrder = 1,
			Size = UDim2.fromOffset(ICON_PX, ICON_PX),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScaleType = Enum.ScaleType.Fit,
			Image = iconFor(name),
			ImageColor3 = C.dim,
		}, content)

		local label = new("TextLabel", {
			LayoutOrder = 2,
			Size = UDim2.new(0, textW, 1, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = name,
			FontFace = F_MED,
			TextSize = 13,
			TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, content)

		-- selectTab/hover по-прежнему красят и меняют шрифт самой кнопки -
		-- иконка и текст просто следуют за ней (в т.ч. во время твинов)
		connect(btn:GetPropertyChangedSignal("TextColor3"), function()
			label.TextColor3 = btn.TextColor3
			icon.ImageColor3 = btn.TextColor3
		end)
		connect(btn:GetPropertyChangedSignal("FontFace"), function()
			label.FontFace = btn.FontFace
		end)

		local entry = {
			btn = btn,
			x = x,
			w = w,
			iw = textW,
			active = false,
			set = set,
			index = i,
		}
		x += w + GAP
		table.insert(set.entries, entry)

		connect(btn.MouseButton1Click, function()
			if currentTab == entry then
				return -- вкладка уже активна: ничего не перезапускаем
			end
			sfx.play("tab")
			selectTab(entry)
		end)
		connect(btn.MouseEnter, function()
			if not entry.active then
				tween(btn, { TextColor3 = C.muted, BackgroundTransparency = 0.95 }, 0.15)
			end
		end)
		connect(btn.MouseLeave, function()
			if not entry.active then
				tween(btn, { TextColor3 = C.dim, BackgroundTransparency = 1 }, 0.15)
			end
		end)
	end
	tabSets[key] = set
	return set
end

-- ======== VARIABLEX BRIDGE (модульная архитектура): мост для внешних модулей ========
-- Только выражения, без новых local: у главного чанка почти исчерпан лимит локальных.
getgenv().VariableX = {
	Version = "1.0.0", Ready = true, Modules = {}, Plan = CurrentPlan,
	IsOwner = CurrentPlan == "Owner", IsPrivate = CurrentPlan == "Owner" or CurrentPlan == "Private", -- IsPrivate обновляет PrivatePanel при смене плана
	-- Страницы вкладок: Tabs.Targets / Players / World / More / General / Themes / Effects / OwnerPanel / PrivatePanel / любое новое имя.
	-- Page.Card(title, right, rule) - карточка страницы (rule по умолчанию: эта страница, подвкладка 1)
	Tabs = setmetatable({}, { __index = function(t, key)
		local name = ({ OwnerPanel = "Owner Panel", PrivatePanel = "Private Panel" })[key] or key
		local page = { Name = name, Left = colLeft, Right = colRight, Cols = cols }
		page.Card = function(title, right, rule)
			return createCard(right and colRight or colLeft, title, {}, rule or function(_, pg, tab) return pg == name and tab == 1 end)
		end
		rawset(t, key, page)
		return page
	end }),
	-- Новая вкладка на 1-е место (игровые режимы). Работает ДО построения сайдбара (модуль грузить синхронно, до этого места Core)
	RegisterTab = function(name, icon, subtabs)
		if fx.goPage then
			return warn("[VariableX] RegisterTab('" .. tostring(name) .. "'): сайдбар уже построен (горячая регистрация - этап 2)")
		end
		table.insert(NAV, 1, { title = name, noTitle = true, items = { { name, icon or "layout-dashboard" } } })
		PAGE_TABS[name] = subtabs or { "Main" }
		return getgenv().VariableX.Tabs[name]
	end,
	-- UI-конструкторы в стиле Variable X
	UI = {
		Card = function(page, title, right) return getgenv().VariableX.Tabs[page].Card(title, right) end, -- Card("World", "Title", true)
		Toggle = fx.toggle, Master = fx.master, Slider = fx.slider, Dropdown = fx.dropdown, Color = fx.color, -- (body, text, tbl, key, ...)
		Button = fx.glowButton, ActionButton = fx.actionButton, -- объёмные кнопки с градиентом и свечением (parent, opts)
		createCard = createCard, makeButton = makeButton, makeSwitch = makeSwitch, notifyToggle = notifyToggle,
		new = new, corner = corner, stroke = stroke, bind = bind, tween = tween, seq = seq, nx = nx, divider = divider,
		registerStroke = registerStroke, setCardStroke = setCardStroke,
		cols = cols, cards = cards, cardRules = cardRules, cardFx = cardFx, C = C, live = live, F = { Med = F_MED, Semi = F_SEMI, Bold = F_BOLD },
	},
	Notify = Notify, GetAccentColor = function() return live.accent end,
	fx = fx, cloud = cloud, lp = lp, sfx = sfx, connect = connect, spawnT = spawnT, later = later, connections = connections, TELEGRAM_LINK = TELEGRAM_LINK,
	State = function() return { nav = currentNav, unloaded = unloaded } end, -- живые значения локалов Core
	UpdateCards = function() updateCards() end,
	Refresh = function(page) -- пересчитать видимость/тему карточек; если открыта эта страница - проиграть каскад появления
		updateCards()
		if page and currentNav and currentNav.text == page and fx.replayCards then fx.replayCards() end
	end,
}

makeTabSet("default", TABS, tabsHolder)
for page, names in pairs(PAGE_TABS) do
	local holder = new("Frame", {
		Position = UDim2.new(0, 24, 0, 7),
		Size = UDim2.new(0, 0, 0, TAB_BAR_H),
		BackgroundTransparency = 1,
		Visible = false,
	}, subbar)
	makeTabSet(page, names, holder)
end

----------------------------------------------------------------------
-- МЕНЮ СЛЕВА (логика)
----------------------------------------------------------------------
local navEntries = {}

local function setCrumbs(entry)
	crumbText.Text = entry.text -- только название выбранного раздела, без категории и разделителя
	crumbIcon.setKind(entry.iconId, entry.gold and fx.GOLD or live.accent)
end

local function selectNav(entry, silent)
	for _, e in ipairs(navEntries) do
		local on = (e == entry)
		e.active = on
		if on and e.shift then e.shift(false) end
		if e.ghost then e.ghost(on and "active" or "idle") end
		local col = on and C.white or C.muted
		local icol = on and live.accent or C.muted
		if e.gold then -- Owner Panel: золотой пункт
			col = fx.GOLD -- золото всегда яркое, и у активного, и у неактивного пункта
			icol = fx.GOLD
			if e.goldStroke then
				tween(e.goldStroke, { Transparency = on and 0.05 or 0.35, Thickness = on and 1.6 or 1 }, 0.2)
			end
		end
		if e.vip then -- Private Panel: акцентная плашка с подсветкой в цвет темы
			col = live.activeText
			icol = live.accent
			if e.vipStroke then
				tween(e.vipStroke, { Transparency = on and 0.1 or 0.5, Thickness = on and 1.6 or 1 }, 0.2)
			end
		end
		e.labelObj.FontFace = e.gold and Font.fromEnum(Enum.Font.MontserratBlack) or ((on or e.vip) and F_BOLD or F_MED)
		if silent then
			e.labelObj.TextColor3 = col
			e.icon.set(icol)
		else
			tween(e.labelObj, { TextColor3 = col }, 0.22)
			e.icon.fade(icol)
		end
	end
	currentNav = entry
	fx.navPill.move(entry, silent) -- плашка плавно переезжает к новому пункту (Quint, 0.25 сек)
	setCrumbs(entry)
	-- у каждой страницы свой набор подвкладок (у Themes - темы, у остальных Tab 1..3)
	-- при переходе на страницу всегда открываем первую подвкладку (набор Tab 1..3 общий и иначе «помнит» выбор с другой страницы)
	local set = tabSets[entry.text] or tabSets.default
	set.selected = 1
	showTabSet(set, silent)
	if not silent then
		crumbText.TextTransparency = 1
		tween(crumbText, { TextTransparency = 0 }, 0.22)
		replayCards()
	end
end

for _, group in ipairs(NAV) do
	if group.noTitle then
		new("Frame", { Size = UDim2.new(1, 0, 0, 4), BackgroundTransparency = 1, LayoutOrder = nx() }, nav)
	else
		local head = new("Frame", {
			Name = "CategoryHeader",
			Size = UDim2.new(1, 0, 0, 34),
			BackgroundTransparency = 1,
			LayoutOrder = nx(),
		}, nav)
		local headRow = new("Frame", {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 0, 1, -1),
			Size = UDim2.new(1, 0, 0, 14),
			BackgroundTransparency = 1,
		}, head)
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 10),
		}, headRow)
		new("TextLabel", {
			LayoutOrder = 1,
			Size = UDim2.new(0, 0, 1, 0),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			Text = string.upper(group.title),
			FontFace = F_BOLD,
			TextSize = 10.5,
			TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, headRow)
		-- тонкая линия до правого края, затухающая слева направо
		local catLine = new("Frame", {
			LayoutOrder = 2,
			Size = UDim2.new(1, 0, 0, 1),
			BackgroundColor3 = C.white,
			BackgroundTransparency = 0.85,
			BorderSizePixel = 0,
		}, headRow)
		new("UIFlexItem", { FlexMode = Enum.UIFlexMode.Fill }, catLine)
		new("UIGradient", { Rotation = 0, Transparency = seq({ 0, 0 }, { 1, 1 }) }, catLine)
	end

	for _, item in ipairs(group.items) do
		local label, iconId = item[1], item[2]

		local btn = new("TextButton", {
			Size = UDim2.new(1, 0, 0, 34),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			Text = "",
			LayoutOrder = nx(),
		}, nav)

		-- Ghost Pill: еле заметная капсула у каждой неактивной вкладки (у активной скрывается, под ней едет акцентная плашка)
		local bg = new("Frame", {
			Name = "GhostPill",
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = C.white,
			BackgroundTransparency = 0.94,
			BorderSizePixel = 0,
		}, btn)
		new("UICorner", { CornerRadius = UDim.new(1, 0) }, bg)
		new("UIGradient", { Rotation = 0, Transparency = seq({ 0, 0 }, { 1, 1 }) }, bg) -- заливка затухает слева направо
		local pillStroke = new("UIStroke", {
			Color = C.white,
			Thickness = 1,
			Transparency = 0.9,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}, bg)
		new("UIGradient", { Rotation = 0, Transparency = seq({ 0, 0.25 }, { 0.5, 0.7 }, { 1, 1 }) }, pillStroke) -- тот же затухающий контур, но приглушённый

		local icon = makeIcon(btn, 18)
		icon.holder.AnchorPoint = Vector2.new(0, 0.5)
		icon.holder.Position = UDim2.new(0, 12, 0.5, 0)

		local lbl = new("TextLabel", {
			Position = UDim2.new(0, 42, 0, 0),
			Size = UDim2.new(1, -42, 1, 0),
			BackgroundTransparency = 1,
			Text = label,
			FontFace = F_MED,
			TextSize = 14,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, btn)

		icon.setKind(iconId, C.muted)

		local entry = {
			section = group.title,
			text = label,
			iconId = iconId,
			btn = btn,
			bg = bg,
			pillStroke = pillStroke,
			icon = icon,
			labelObj = lbl,
			active = false,
		}
		table.insert(navEntries, entry)
		if label == "Owner Panel" then
			entry.gold = true
			lbl.TextColor3 = fx.GOLD
			lbl.FontFace = Font.fromEnum(Enum.Font.MontserratBlack)
			lbl.TextSize = 13
			icon.set(fx.GOLD)
			-- фирменный фон Owner: тёмно-пурпурный -> тёмно-золотой градиент + золотая обводка (лежит под иконкой и текстом)
			local deco = new("Frame", {
				Name = "OwnerDeco",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = Color3.new(1, 1, 1),
				BorderSizePixel = 0,
				Active = false,
				ZIndex = 0,
			}, btn)
			new("UICorner", { CornerRadius = UDim.new(1, 0) }, deco)
			new("UIGradient", {
				Rotation = 20,
				Color = ColorSequence.new(Color3.fromRGB(45, 20, 65), Color3.fromRGB(60, 42, 15)),
			}, deco)
			entry.goldStroke = stroke(deco, Color3.fromRGB(255, 205, 85), 1, 0.35)
		end
		if label == "Private Panel" then
			-- акцентная плашка: полупрозрачный фон и обводка в цвет Accent темы (следуют за темой и Chroma через bind)
			entry.vip = true
			lbl.TextColor3 = live.activeText
			lbl.FontFace = F_BOLD
			icon.set(live.accent)
			local deco = new("Frame", {
				Name = "PrivateDeco",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = live.accent,
				BorderSizePixel = 0,
				Active = false,
				ZIndex = 0,
			}, btn)
			new("UICorner", { CornerRadius = UDim.new(1, 0) }, deco)
			bind(deco, "BackgroundColor3", "accent")
			new("UIGradient", { Rotation = 20, Transparency = seq({ 0, 0.78 }, { 1, 0.93 }) }, deco)
			entry.vipStroke = stroke(deco, live.accent, 1, 0.5)
			bind(entry.vipStroke, "Color", "accent")
		end
		-- layout или прокрутка списка сдвинули кнопку: плашка (если она сейчас не едет) встаёт на место сразу
		connect(btn:GetPropertyChangedSignal("AbsolutePosition"), function()
			if fx.navPill.current == entry then
				fx.navPill.snap()
			end
		end)

		connect(btn.MouseButton1Click, function()
			if currentNav == entry then
				return -- страница уже активна: ничего не перезапускаем
			end
			sfx.play("tab")
			selectNav(entry)
		end)
		-- состояния Ghost Pill: { прозрачность фона, прозрачность рамки }
		if entry.gold or entry.vip then
			bg.Visible = false -- у Owner Panel / Private Panel своя капсула-декор
		else
			registerStroke("window", pillStroke, 0.9) -- рамка гаснет вместе с окном
			local rec = strokeGroups.window[#strokeGroups.window]
			local GHOST = { idle = { 0.94, 0.9 }, hover = { 0.88, 0.72 }, active = { 1, 1 } }
			entry.ghost = function(mode)
				local g = GHOST[mode]
				rec.base = g[2] -- при повторном открытии меню рамка вернётся к актуальному состоянию
				tween(bg, { BackgroundTransparency = g[1] }, 0.18)
				tween(pillStroke, { Transparency = g[2] }, 0.18)
			end
		end
		-- hover неактивной вкладки: текст и иконка светлеют и уезжают вправо на 3px (0.18 с)
		local HOVER_COL = Color3.fromRGB(184, 188, 203)
		entry.shift = function(on)
			local d = on and 3 or 0
			tween(icon.holder, { Position = UDim2.new(0, 12 + d, 0.5, 0) }, 0.18)
			tween(lbl, { Position = UDim2.new(0, 42 + d, 0, 0) }, 0.18)
		end
		connect(btn.MouseEnter, function()
			if entry.active then
				return
			end
			entry.shift(true)
			if entry.ghost then
				entry.ghost("hover")
			end
			if not (entry.gold or entry.vip) then -- у Owner/Private цвета фиксированные, у них только сдвиг
				tween(lbl, { TextColor3 = HOVER_COL }, 0.18)
				icon.fade(HOVER_COL)
			end
		end)
		connect(btn.MouseLeave, function()
			if entry.active then
				return
			end
			entry.shift(false)
			if entry.ghost then
				entry.ghost("idle")
			end
			if not (entry.gold or entry.vip) then
				tween(lbl, { TextColor3 = C.muted }, 0.18)
				icon.fade(C.muted)
			end
		end)
	end
end

fx.goPage = function(name) -- перейти на страницу по названию (если она есть в меню)
	for _, e in ipairs(navEntries) do
		if e.text == name then
			if currentNav ~= e then
				selectNav(e)
			end
			return
		end
	end
end

fx.goDashboard = function()
	for _, e in ipairs(navEntries) do
		if e.text == "Dashboard" then
			if currentNav ~= e then
				selectNav(e)
			end
			return
		end
	end
end

-- Активные элементы с текстом (вкладка, пункт сайдбара, "X" в логотипе) плавно меняют цвет вместе с темой
table.insert(themeSteps, function()
	local c = live.activeText
	for _, e in ipairs(navEntries) do -- Private Panel: плашка всегда в цвет Accent, даже когда вкладка неактивна
		if e.vip then
			e.icon.set(live.accent)
			e.labelObj.TextColor3 = c
		end
	end
	local gold = currentNav and currentNav.gold
	crumbIcon.set(gold and fx.GOLD or live.accent)
	if currentNav then
		currentNav.icon.set(gold and fx.GOLD or live.accent)
	end
	if currentTab then
		currentTab.btn.TextColor3 = c
	end
	if currentNav then
		currentNav.labelObj.TextColor3 = gold and fx.GOLD or C.white
	end
end)

----------------------------------------------------------------------
-- ПЕРЕТАСКИВАНИЕ, ПОКАЗ/СКРЫТИЕ
----------------------------------------------------------------------
do
	local dragging, dragStart, startPos = false, nil, nil
	connect(header.InputBegan, function(input)
		if isPointer(input) and not pickerBusy then
			dragging = true
			dragStart = input.Position
			startPos = window.Position
		end
	end)
	connect(UIS.InputChanged, function(input)
		if dragging and not pickerBusy and isMove(input) then
			local d = input.Position - dragStart
			window.Position = UDim2.new(
				startPos.X.Scale, startPos.X.Offset + d.X,
				startPos.Y.Scale, startPos.Y.Offset + d.Y
			)
		end
	end)
	connect(UIS.InputEnded, function(input)
		if isPointer(input) then
			dragging = false
		end
	end)
end

local opened = false
local OPEN_TIME, CLOSE_TIME = 0.32, 0.2
local function setOpen(v)
	opened = v
	if fx.closeDropdown then
		fx.closeDropdown()
	end
	if fx.onOpen then
		fx.onOpen(v) -- Effects: частицы и Background Blur следуют за состоянием меню
	end
	if fx.twA then
		fx.twA:Cancel()
		fx.twA = nil
	end
	if fx.twB then
		fx.twB:Cancel()
		fx.twB = nil
	end
	if not fx.openAnim then
		-- Open Animation выключена: окно открывается и закрывается мгновенно
		fadeStrokes("window", not v)
		window.GroupTransparency = v and 0 or 1
		popValue.Value = v and 1 or 0.92
		window.Visible = v
		return
	end
	if v then
		window.Visible = true
		fadeStrokes("window", false, OPEN_TIME) -- при открытии обводка возвращается к исходной прозрачности
		fx.twA = tween(window, { GroupTransparency = 0 }, OPEN_TIME, Enum.EasingStyle.Quint)
		fx.twB = tween(popValue, { Value = 1 }, OPEN_TIME, Enum.EasingStyle.Back)
	else
		fadeStrokes("window", true, 0.1) -- обводки (окно и карточки) гаснут первыми, чтобы не зависать белым контуром
		fx.twA = tween(window, { GroupTransparency = 1 }, CLOSE_TIME, Enum.EasingStyle.Quint)
		fx.twB = tween(popValue, { Value = 0.92 }, CLOSE_TIME, Enum.EasingStyle.Quint)
		later(CLOSE_TIME, function()
			if not opened then
				fadeStrokes("window", true) -- гарантированно скрыты к моменту Visible = false
				window.Visible = false
			end
		end)
	end
end

-- мини-кнопка в шапке скрывает меню так же, как клавиша показа/скрытия
fx.hideMenu = function()
	if opened and not fx.locked then
		setOpen(false)
	end
end

-- Один обработчик на всё: пока биндер ждёт клавишу, меню не переключается;
-- выбранная клавиша становится новым биндом и срабатывает только со следующего нажатия.
connect(UIS.InputBegan, function(input, processed)
	if listeningForKey then
		if input.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end
		local kc = input.KeyCode
		if kc == Enum.KeyCode.Unknown then
			return
		end
		if kc == Enum.KeyCode.Escape then
			setListening(false) -- Escape отменяет выбор, старая клавиша остаётся
			return
		end
		toggleKey = kc
		setListening(false)
		Notify("Keybind Updated", "Menu toggle key set to " .. kc.Name, 3)
		return
	end
	if not processed and not fx.locked and input.KeyCode == toggleKey then
		setOpen(not opened)
	end
end)

----------------------------------------------------------------------
-- EFFECTS (Settings > Effects)
-- Визуальные эффекты меню. Карточки видны ТОЛЬКО на странице Effects.
-- Частицы лежат в слое FxParticles внутри окна: ClipsDescendants = true, ZIndex = 0 (выше фона окна, ниже интерфейса),
-- Active = false, поэтому клики проходят сквозь слой. Слой очищается через 0.25 сек после закрытия меню и в Unload (fx.reset).
-- Волна Click Ripple лежит в отдельном верхнем прозрачном слое, который тоже не перехватывает ввод.
-- Весь блок обёрнут в функцию: у главного чанка лимит локальных переменных почти исчерпан.
----------------------------------------------------------------------
;(function()
local WIN_W, WIN_H = window.Size.X.Offset, window.Size.Y.Offset
local DENSITY = { Low = 18, Medium = 32, High = 50 } -- число частиц
local LINK_DIST, MOUSE_DIST, MAX_LINES = 110, 150, 140 -- Network: дальность связи точек, связи с курсором, лимит линий
local CLOSE_DELAY = 0.25 -- через сколько после закрытия меню частицы удаляются (окно успевает растаять)
local RIPPLE_TIME, RIPPLE_SIZE = 0.4, 110
local BLUR_SIZE = 12
local TAU = math.pi * 2

local E = {
	Background = "None",
	Density = "Medium",
	Blur = true, -- Background Blur включён по умолчанию
	Ripple = true,
}

local fxLayer = new("Frame", {
	Name = "FxParticles",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	Active = false,
	ZIndex = 0,
}, window)

local rippleLayer = new("Frame", {
	Name = "FxRipples",
	Size = UDim2.fromScale(1, 1),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ClipsDescendants = true,
	Active = false,
	ZIndex = 200,
}, window)

local rng = Random.new()
local parts, lines = {}, {}
local mode = "None"
local usedLines, shownLines = 0, 0
local fxGen = 0

----------------------------------------------------------------------
-- Цвет частиц: всегда Accent активной темы (следует за темой и за правкой палитры в реальном времени)
----------------------------------------------------------------------
local function particleColor()
	return live.accent
end

local function applyColor()
	local col = particleColor()
	for _, p in ipairs(parts) do
		p.f.BackgroundColor3 = col
		if p.halo then
			p.halo.BackgroundColor3 = col
		end
	end
	for _, l in ipairs(lines) do
		l.BackgroundColor3 = col
	end
end

----------------------------------------------------------------------
-- Создание и удаление частиц
----------------------------------------------------------------------
local function clearParticles()
	fxLayer:ClearAllChildren()
	table.clear(parts)
	table.clear(lines)
	usedLines, shownLines = 0, 0
end

local function buildParticles()
	clearParticles()
	mode = E.Background
	if mode == "None" then
		return
	end
	local col = particleColor()
	for _ = 1, DENSITY[E.Density] or DENSITY.Medium do
		local p = {
			x = rng:NextNumber(0, WIN_W),
			y = rng:NextNumber(0, WIN_H),
			phase = rng:NextNumber(0, TAU),
			freq = rng:NextNumber(0.6, 1.4),
			amp = rng:NextNumber(6, 18),
		}
		p.x0 = p.x
		local size, transp
		if mode == "Network" then
			size, transp = 3, 0.3
			local ang, spd = rng:NextNumber(0, TAU), rng:NextNumber(15, 35)
			p.vx, p.vy = math.cos(ang) * spd, math.sin(ang) * spd
		elseif mode == "Snow" then
			size = rng:NextInteger(2, 5)
			transp = math.clamp(0.3 + (5 - size) * 0.12 + rng:NextNumber(0, 0.15), 0.3, 0.88)
			p.speed = 14 + size * 8 + rng:NextNumber(0, 10)
		else -- Floating Dots
			size, transp = rng:NextInteger(3, 6), 0.3
			p.speed = rng:NextNumber(12, 30)
			p.twf = rng:NextNumber(0.8, 2)
		end
		local f = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(p.x, p.y),
			Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = col,
			BackgroundTransparency = transp,
			BorderSizePixel = 0,
			Active = false,
			ZIndex = 1,
		}, fxLayer)
		new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, f)
		p.f = f
		if mode == "Floating Dots" then
			local halo = new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(size * 3.4, size * 3.4),
				BackgroundColor3 = col,
				BackgroundTransparency = 0.86,
				BorderSizePixel = 0,
				Active = false,
			}, f)
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, halo)
			p.halo = halo
		end
		table.insert(parts, p)
	end
end

-- пересоздать частицы по текущим настройкам (только пока меню открыто)
local function rebuild()
	if opened then
		buildParticles()
	end
end

----------------------------------------------------------------------
-- Анимация частиц (один общий цикл, подключён через connect(), поэтому Unload его отключает)
----------------------------------------------------------------------
-- линия Network между двумя точками; берётся из пула (до MAX_LINES штук)
local function drawLine(x1, y1, x2, y2, len, alpha)
	if usedLines >= MAX_LINES then
		return
	end
	usedLines += 1
	local l = lines[usedLines]
	if not l then
		l = new("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = particleColor(),
			BorderSizePixel = 0,
			Active = false,
			ZIndex = 0, -- линии под точками
		}, fxLayer)
		lines[usedLines] = l
	end
	l.Visible = true
	l.Position = UDim2.fromOffset((x1 + x2) / 2, (y1 + y2) / 2)
	l.Size = UDim2.fromOffset(len, 1)
	l.Rotation = math.deg(math.atan2(y2 - y1, x2 - x1))
	l.BackgroundTransparency = 1 - alpha
end

connect(RunService.RenderStepped, function(dt)
	local n = #parts
	if n == 0 or not window.Visible then
		return
	end
	dt = math.min(dt, 0.1)
	local t = os.clock()

	if mode == "Network" then
		for _, p in ipairs(parts) do
			p.x += p.vx * dt
			p.y += p.vy * dt
			if p.x < 0 then
				p.x, p.vx = 0, -p.vx
			elseif p.x > WIN_W then
				p.x, p.vx = WIN_W, -p.vx
			end
			if p.y < 0 then
				p.y, p.vy = 0, -p.vy
			elseif p.y > WIN_H then
				p.y, p.vy = WIN_H, -p.vy
			end
			p.f.Position = UDim2.fromOffset(p.x, p.y)
		end

		usedLines = 0
		-- связи с курсором (рисуются первыми, чтобы не упереться в лимит линий)
		-- GetMouseLocation() включает высоту Topbar (GuiInset), а AbsolutePosition - нет: вычитаем guiInset.Y
		local guiInset = GuiService:GetGuiInset()
		local mousePos = UIS:GetMouseLocation()
		local ap = fxLayer.AbsolutePosition
		local currentScale = math.max(fit.Scale, 0.01)
		local mx = (mousePos.X - ap.X) / currentScale
		local my = (mousePos.Y - guiInset.Y - ap.Y) / currentScale
		if mx >= 0 and my >= 0 and mx <= WIN_W and my <= WIN_H then
			for _, a in ipairs(parts) do
				local dx, dy = a.x - mx, a.y - my
				local d2 = dx * dx + dy * dy
				if d2 < MOUSE_DIST * MOUSE_DIST then
					local d = math.sqrt(d2)
					drawLine(a.x, a.y, mx, my, d, (1 - d / MOUSE_DIST) * 0.75)
				end
			end
		end
		-- связи между точками
		for i = 1, n - 1 do
			local a = parts[i]
			for j = i + 1, n do
				local b = parts[j]
				local dx, dy = a.x - b.x, a.y - b.y
				local d2 = dx * dx + dy * dy
				if d2 < LINK_DIST * LINK_DIST then
					local d = math.sqrt(d2)
					drawLine(a.x, a.y, b.x, b.y, d, (1 - d / LINK_DIST) * 0.5)
				end
			end
		end
		for i = usedLines + 1, shownLines do
			lines[i].Visible = false
		end
		shownLines = usedLines
	elseif mode == "Snow" then
		for _, p in ipairs(parts) do
			p.y += p.speed * dt
			if p.y > WIN_H + 10 then
				p.y = -10
				p.x0 = rng:NextNumber(0, WIN_W)
			end
			p.f.Position = UDim2.fromOffset(p.x0 + math.sin(t * p.freq + p.phase) * p.amp, p.y)
		end
	elseif mode == "Floating Dots" then
		for _, p in ipairs(parts) do
			p.y -= p.speed * dt
			if p.y < -10 then
				p.y = WIN_H + 10
				p.x0 = rng:NextNumber(0, WIN_W)
			end
			p.f.Position = UDim2.fromOffset(p.x0 + math.sin(t * p.freq + p.phase) * p.amp, p.y)
			local pulse = 0.5 + 0.5 * math.sin(t * p.twf + p.phase) -- мягкое мерцание
			p.f.BackgroundTransparency = 0.15 + pulse * 0.4
			p.halo.BackgroundTransparency = 0.8 + pulse * 0.12
		end
	end
end)

----------------------------------------------------------------------
-- Background Blur: BlurEffect в Lighting, только пока меню открыто
----------------------------------------------------------------------
local blur, blurGen = nil, 0

-- Найти (или заново создать, если игра удалила) наш BlurEffect. Лишние копии с таким именем удаляются.
local function ensureMenuBlur()
	if blur and blur.Parent ~= Lighting then
		blur = nil
	end
	for _, c in ipairs(Lighting:GetChildren()) do
		if c.Name == MENU_BLUR_NAME and c:IsA("BlurEffect") then
			if not blur then
				blur = c
			elseif c ~= blur then
				c:Destroy()
			end
		end
	end
	if not blur then
		blur = new("BlurEffect", { Name = MENU_BLUR_NAME, Size = 0, Enabled = true }, Lighting)
	end
	blur.Enabled = true -- на случай, если игра или другой скрипт его выключили
	return blur
end

local function updateBlur(menuOpen)
	blurGen += 1
	local gen = blurGen
	if E.Blur and menuOpen then
		local b = ensureMenuBlur()
		if fx.openAnim then
			tween(b, { Size = BLUR_SIZE }, 0.25)
		else
			b.Size = BLUR_SIZE
		end
	elseif blur then
		local b = blur
		if fx.openAnim and b.Parent then
			tween(b, { Size = 0 }, 0.2)
			later(0.22, function()
				if gen == blurGen then -- за это время блюр не включили снова
					b:Destroy()
					if blur == b then
						blur = nil
					end
				end
			end)
		else
			b:Destroy()
			blur = nil
		end
	end
end

----------------------------------------------------------------------
-- Хуки для главного кода: вызываются из setOpen() и unload()
----------------------------------------------------------------------
fx.onOpen = function(v)
	fxGen += 1
	local gen = fxGen
	if v then
		if E.Background ~= "None" and #parts == 0 then
			buildParticles()
		end
	else
		later(CLOSE_DELAY, function()
			if gen == fxGen then
				clearParticles() -- меню закрыто: частицы полностью удаляются
			end
		end)
	end
	updateBlur(v)
end

fx.reset = function()
	fxGen += 1
	blurGen += 1
	clearParticles()
	if blur then
		blur:Destroy()
		blur = nil
	end
	local left = Lighting:FindFirstChild(MENU_BLUR_NAME)
	if left then
		left:Destroy()
	end
end

-- Animated Border: пересобрать цвет всех градиентов рамок (выкл = сплошной Accent, вкл = бегущий акцент)
fx.applyBorder = function()
	local colors = strokeSeq()
	for _, g in ipairs(animGradients) do
		g.Color = (fx.animOverride[g] and fx.animOverride[g]()) or colors
		if not fx.animBorder then
			g.Rotation = 0
		end
	end
end

-- Частицы всегда следуют за Accent темы
table.insert(themeSteps, applyColor)

----------------------------------------------------------------------
-- Click Ripple: полупрозрачный круг цвета Accent расширяется и тает за 0.4 сек
----------------------------------------------------------------------
connect(UIS.InputBegan, function(input)
	if not E.Ripple or not opened or not window.Visible or not isPointer(input) then
		return
	end
	-- GetMouseLocation() включает высоту Topbar (GuiInset), а AbsolutePosition - нет: вычитаем guiInset.Y.
	-- Для касания pointerPos() уже добавляет инсет, поэтому формула одинакова для мыши и тача.
	local guiInset = GuiService:GetGuiInset()
	local mousePos = input.UserInputType == Enum.UserInputType.Touch and pointerPos(input) or UIS:GetMouseLocation()
	local ap, as = rippleLayer.AbsolutePosition, rippleLayer.AbsoluteSize
	local currentScale = math.max(fit.Scale, 0.01)
	local localX = (mousePos.X - ap.X) / currentScale
	local localY = (mousePos.Y - guiInset.Y - ap.Y) / currentScale
	if localX < 0 or localY < 0 or localX > as.X / currentScale or localY > as.Y / currentScale then
		return -- клик вне окна
	end
	local dot = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(localX, localY),
		Size = UDim2.fromOffset(0, 0),
		BackgroundColor3 = live.accent,
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		Active = false,
	}, rippleLayer)
	new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, dot)
	tween(dot, { Size = UDim2.fromOffset(RIPPLE_SIZE, RIPPLE_SIZE), BackgroundTransparency = 1 }, RIPPLE_TIME)
	later(RIPPLE_TIME + 0.02, function()
		dot:Destroy()
	end)
end)

----------------------------------------------------------------------
-- Карточки (видны только на странице Effects)
----------------------------------------------------------------------
local function effectsOnly(_, page)
	return page == "Effects"
end

-- ЛЕВАЯ КОЛОНКА: BACKGROUND PARTICLES
do
	local body = createCard(colLeft, "Background Particles", {}, effectsOnly)
	fx.dropdown(body, "Background", E, "Background", { "None", "Network", "Snow", "Floating Dots" }, rebuild)
	fx.dropdown(body, "Density", E, "Density", { "Low", "Medium", "High" }, rebuild)

	-- Color: статичный бейдж "Auto" (без списка и переключения): частицы всегда берут Accent активной темы
	local colorRow = new("Frame", { Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1, LayoutOrder = nx() }, body)
	new("TextLabel", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(0.4, 0, 1, 0),
		BackgroundTransparency = 1,
		Text = "Color",
		FontFace = F_MED,
		TextSize = 14,
		TextColor3 = C.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, colorRow)
	fx.glowButton(colorRow, {
		text = "Auto",
		anchor = Vector2.new(1, 0.5),
		position = UDim2.new(1, 0, 0.5, 0),
		size = UDim2.fromOffset(56, 24),
		radius = 6,
		font = F_MED,
		sound = false, -- статичный индикатор: цвет частиц всегда берётся из Accent темы
	})
end

-- ПРАВАЯ КОЛОНКА: INTERFACE EFFECTS
do
	local body = createCard(colRight, "Interface Effects", {}, effectsOnly)
	fx.toggle(body, "Background Blur", E, "Blur", function()
		updateBlur(opened)
	end)
	fx.toggle(body, "Animated Border", fx, "animBorder", fx.applyBorder)
	fx.toggle(body, "Open Animation", fx, "openAnim", function() end)
	fx.toggle(body, "Click Ripple", E, "Ripple", function() end)
end
end)()
-- =============================================================

----------------------------------------------------------------------
-- СТАРТ
----------------------------------------------------------------------
for _, e in ipairs(navEntries) do
	if e.text == DEFAULT_PAGE then
		selectNav(e, true)
		break
	end
end
replayCards()
fadeStrokes("window", true) -- обводка окна скрыта, пока меню закрыто

-- ======== PRIVATE PANEL: модуль PrivatePanel.lua (VariableUp/VariableX-Hub) ========
-- Грузится В САМОМ КОНЦЕ, когда мост, подвкладки (PAGE_TABS / makeTabSet) и сайдбар (selectNav) уже построены.
task.spawn(function()
	local PRIVATE_URL = "https://raw." .. "githubusercontent.com/VariableUp/VariableX-Hub/main/PrivatePanel.lua?t=" .. tostring(os.time()) -- ?t=: обход 5-минутного кэша GitHub
	local okGet, src = pcall(game.HttpGet, game, PRIVATE_URL)
	if not okGet or type(src) ~= "string" then
		return warn("[VariableX] PrivatePanel HttpGet failed:", src)
	end
	local fn, compileErr = loadstring(src)
	if not fn then
		return warn("[VariableX] PrivatePanel syntax error:", compileErr)
	end
	local okRun, runErr = pcall(fn)
	if not okRun then
		return warn("[VariableX] PrivatePanel runtime error:", runErr)
	end
	if getgenv().VariableX and getgenv().VariableX.Refresh then
		getgenv().VariableX.Refresh("Private Panel")
	end
end)


----------------------------------------------------------------------
-- ЗАПУСК: единый лаунчер Variable X. Одно окно (420x350, перетаскивается за баннер):
--   баннер (персонаж + логотип + FREE + кнопка X) -> Loader (4 сек, лог с галочками, прогресс) -> Key System -> главное меню.
-- На время Loader и Key System фон игры размыт (BlurEffect 14). Всё внутри функции (лимит локальных переменных главного чанка).
-- Окно лежит в gui и удаляется вместе с ним при Unload; размытие убирает fx.launcherReset (вызывается из unload()).
-- Закрытие без белой вспышки: обводка (группа strokeGroups.launcher) гаснет первой, потом тает само окно.
----------------------------------------------------------------------
;(function()
	local PANEL = Color3.fromRGB(10, 10, 13) -- #0a0a0d Jet Black
	local FIELD = Color3.fromRGB(18, 19, 24) -- #121318
	local TERM = Color3.fromRGB(17, 18, 23) -- #111217
	local TG_BLUE = Color3.fromRGB(42, 171, 238) -- #2AABEE
	local RED = Color3.fromRGB(255, 75, 90)
	local GREEN = Color3.fromRGB(70, 215, 120)
	local WIN_W, WIN_H, HEAD_H = 420, 350, 95
	local LOADER_TIME = 4
	local LINE_START, LINE_STEP = 0.15, 0.9 -- первая строка лога и интервал между строками
	local LOG = {
		"Initializing core environment...",
		"Loading UI assets & custom fonts...",
		"Syncing theme engine & shaders...",
		"Ready for authorization!",
	}
	local BLUR_NAME, BLUR_SIZE = "VariableX_LauncherBlur", 14
	local SHOW_T, HIDE_T, STROKE_T = 0.32, 0.2, 0.08
	local GROUP = "launcher"

	-- убрать из реестров темы и анимации записи уничтоженного окна
	local function purge()
		for i = #themeBinds, 1, -1 do
			if not themeBinds[i][1]:IsDescendantOf(gui) then
				table.remove(themeBinds, i)
			end
		end
		for i = #animGradients, 1, -1 do
			if not animGradients[i]:IsDescendantOf(gui) then
				table.remove(animGradients, i)
			end
		end
	end

	local function fitBase(w, h)
		local cam = workspace.CurrentCamera
		if not cam then
			return 1
		end
		local vp = cam.ViewportSize
		return math.clamp(math.min(vp.X / (w + 80), vp.Y / (h + 80)), 0.5, 1)
	end

	-- что происходит после верного ключа: главное меню и Watermark
	local function onGranted()
		fx.locked = false
		replayCards()
		setWatermark(true)
		setOpen(true)
		Notify("Menu Loaded", "Press [" .. toggleKey.Name .. "] to toggle interface", 4)
		fx.logLaunch() -- фоновый лог запуска в Discord (не задерживает открытие меню)
	end

	------------------------------------------------------------------
	-- РАЗМЫТИЕ ФОНА (включается сразу при запуске)
	------------------------------------------------------------------
	local blur = new("BlurEffect", { Name = BLUR_NAME, Size = 0 }, Lighting)
	local blurFading
	tween(blur, { Size = BLUR_SIZE }, 0.5)
	fx.launcherReset = function()
		if blur then
			blur:Destroy()
			blur = nil
		end
		if blurFading then
			blurFading:Destroy()
			blurFading = nil
		end
	end
	local function dropBlur()
		local b = blur
		if not b then
			return
		end
		blur = nil
		blurFading = b
		tween(b, { Size = 0 }, 0.35)
		later(0.4, function()
			if blurFading == b then
				blurFading = nil
			end
			b:Destroy()
		end)
	end

	------------------------------------------------------------------
	-- ОКНО
	------------------------------------------------------------------
	strokeGroups[GROUP] = {}
	local win = new("CanvasGroup", {
		Name = "VX_Launcher",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(WIN_W, WIN_H),
		BackgroundColor3 = PANEL,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		Visible = false,
		ZIndex = 10,
	}, gui)
	corner(win, 14)
	local winScale = new("UIScale", { Scale = 0.92 }, win)
	animatedStroke(win, 1.5, GROUP) -- фирменная бегущая неоновая рамка
	glowTop(win, 0.8)
	local base = fitBase(WIN_W, WIN_H)
	local conns = {} -- события окна, которые надо отключить при закрытии

	local function showWin()
		win.Visible = true
		fadeStrokes(GROUP, true) -- старт с невидимой обводкой
		win.GroupTransparency = 1
		winScale.Scale = base * 0.92
		tween(win, { GroupTransparency = 0 }, SHOW_T, Enum.EasingStyle.Quint)
		tween(winScale, { Scale = base }, SHOW_T, Enum.EasingStyle.Back)
		fadeStrokes(GROUP, false, SHOW_T)
	end

	local function hideWin(done)
		fadeStrokes(GROUP, true, STROKE_T) -- обводка исчезает первой
		tween(win, { GroupTransparency = 1 }, HIDE_T, Enum.EasingStyle.Quint)
		tween(winScale, { Scale = base * 0.94 }, HIDE_T, Enum.EasingStyle.Quint)
		later(HIDE_T, function()
			fadeStrokes(GROUP, true)
			win.Visible = false
			if done then
				done()
			end
		end)
	end

	------------------------------------------------------------------
	-- ФОНОВЫЕ ЧАСТИЦЫ Network (внутри окна, обрезаны по границам)
	------------------------------------------------------------------
	do
		local layer = new("Frame", {
			Name = "Particles",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ClipsDescendants = true,
			Active = false,
			ZIndex = 0,
		}, win)
		local rng = Random.new()
		local pts, lines, shown = {}, {}, 0
		local LINK, MAXL = 100, 50
		for i = 1, 18 do
			local ang, spd = rng:NextNumber(0, math.pi * 2), rng:NextNumber(10, 26)
			local f = new("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(3, 3),
				BackgroundColor3 = live.accent,
				BackgroundTransparency = 0.55,
				BorderSizePixel = 0,
				Active = false,
				ZIndex = 1,
			}, layer)
			new("UICorner", { CornerRadius = UDim.new(0.5, 0) }, f)
			pts[i] = {
				x = rng:NextNumber(0, WIN_W), y = rng:NextNumber(0, WIN_H),
				vx = math.cos(ang) * spd, vy = math.sin(ang) * spd, f = f,
			}
		end
		table.insert(conns, connect(RunService.RenderStepped, function(dt)
			if not win.Visible or not layer.Parent then
				return
			end
			dt = math.min(dt, 0.1)
			local col = live.accent
			for _, p in ipairs(pts) do
				p.x += p.vx * dt
				p.y += p.vy * dt
				if p.x < 0 then
					p.x, p.vx = 0, -p.vx
				elseif p.x > WIN_W then
					p.x, p.vx = WIN_W, -p.vx
				end
				if p.y < 0 then
					p.y, p.vy = 0, -p.vy
				elseif p.y > WIN_H then
					p.y, p.vy = WIN_H, -p.vy
				end
				p.f.Position = UDim2.fromOffset(p.x, p.y)
				p.f.BackgroundColor3 = col
			end
			local used = 0
			for i = 1, #pts - 1 do
				local a = pts[i]
				for j = i + 1, #pts do
					local b = pts[j]
					local dx, dy = a.x - b.x, a.y - b.y
					local d2 = dx * dx + dy * dy
					if d2 < LINK * LINK and used < MAXL then
						local d = math.sqrt(d2)
						used += 1
						local l = lines[used]
						if not l then
							l = new("Frame", {
								AnchorPoint = Vector2.new(0.5, 0.5),
								BorderSizePixel = 0,
								Active = false,
								ZIndex = 0,
							}, layer)
							lines[used] = l
						end
						l.Visible = true
						l.BackgroundColor3 = col
						l.Position = UDim2.fromOffset((a.x + b.x) / 2, (a.y + b.y) / 2)
						l.Size = UDim2.fromOffset(d, 1)
						l.Rotation = math.deg(math.atan2(dy, dx)) + 180
						l.BackgroundTransparency = 1 - (1 - d / LINK) * 0.4
					end
				end
			end
			for i = used + 1, shown do
				lines[i].Visible = false
			end
			shown = used
		end))
	end

	------------------------------------------------------------------
	-- БАННЕР (~95px): персонаж слева, логотип + FREE, кнопка X
	------------------------------------------------------------------
	local banner = new("Frame", {
		Name = "Banner",
		Size = UDim2.new(1, 0, 0, HEAD_H),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, win)
	do
		local tint = new("Frame", {
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = live.accent,
			BorderSizePixel = 0,
			ZIndex = 0,
		}, banner)
		bind(tint, "BackgroundColor3", "accent")
		new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0.9 }, { 1, 1 }) }, tint)
		divider(banner, { Position = UDim2.new(0, 0, 1, -1), Size = UDim2.new(1, 0, 0, 1) })

		-- персонаж: чуть левее края (-2px, чтобы не было белых пикселей), мягкое затухание снизу
		local char = new("ImageLabel", {
			Name = "Character",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, -2, 0.5, 0),
			Size = UDim2.new(0, 90, 1, -6),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Image = "rbxassetid://82465617740333",
			ScaleType = Enum.ScaleType.Fit,
		}, banner)
		new("UIGradient", { Rotation = 90, Transparency = seq({ 0, 0 }, { 0.62, 0 }, { 1, 1 }) }, char)

		local head = new("Frame", {
			Position = UDim2.fromOffset(98, 0),
			Size = UDim2.new(1, -150, 1, 0),
			BackgroundTransparency = 1,
		}, banner)
		new("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			SortOrder = Enum.SortOrder.LayoutOrder,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			Padding = UDim.new(0, 10),
		}, head)

		-- "Variable" ярко-белое, "X" красится в Accent темы (шрифт Montserrat Black, как в сайдбаре)
		local LOGO_FONT = Font.fromEnum(Enum.Font.MontserratBlack)
		local function logoRich()
			local a = live.accent
			return string.format(
				'<font color="rgb(255,255,255)">Variable </font><font color="rgb(%d,%d,%d)">X</font>',
				math.floor(a.R * 255 + 0.5), math.floor(a.G * 255 + 0.5), math.floor(a.B * 255 + 0.5)
			)
		end
		local logo = new("TextLabel", {
			Size = UDim2.new(0, 0, 0, 34),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			RichText = true,
			Text = logoRich(),
			FontFace = LOGO_FONT,
			TextSize = 28,
			TextStrokeTransparency = 1, -- без обводки текста (никакого 3D-сдвига)
			LayoutOrder = 1,
		}, head)
		table.insert(themeSteps, function()
			if logo.Parent then
				logo.Text = logoRich()
			end
		end)

		-- блик: белая копия надписи, видимая только внутри узкой полосы UIGradient, которая раз в 4 сек пробегает за 1.2 сек
		local shine = new("TextLabel", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Text = "Variable X",
			FontFace = LOGO_FONT,
			TextSize = 28,
			TextColor3 = Color3.new(1, 1, 1),
			ZIndex = 3,
		}, logo)
		local shineGrad = new("UIGradient", {
			Rotation = 15,
			Offset = Vector2.new(-1, 0),
			Transparency = seq({ 0, 1 }, { 0.38, 1 }, { 0.5, 0.05 }, { 0.62, 1 }, { 1, 1 }),
		}, shine)
		spawnT(function()
			while not unloaded and shine.Parent do
				shineGrad.Offset = Vector2.new(-1, 0)
				TweenService:Create(shineGrad, TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Offset = Vector2.new(1, 0) }):Play()
				task.wait(4)
			end
		end)

		-- плашка плана: тот же дизайн, что в сайдбаре и в Dashboard (Owner / Private / Free)
		local badge = new("Frame", {
			Name = "PlanBadge",
			Size = UDim2.new(0, 0, 0, 20),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			LayoutOrder = 2,
		}, head)
		corner(badge, 5)
		new("UIPadding", { PaddingLeft = UDim.new(0, 9), PaddingRight = UDim.new(0, 9) }, badge)
		local badgeText = new("TextLabel", {
			Size = UDim2.new(0, 0, 1, 0),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			Text = string.upper(CurrentPlan),
			TextSize = 10.5,
		}, badge)
		if CurrentPlan == "Owner" then
			-- тёмно-пурпурный/золотой градиент, золотой переливающийся контур, золотой текст Montserrat Black
			new("UIGradient", {
				Rotation = 20,
				Color = ColorSequence.new(Color3.fromRGB(45, 20, 65), Color3.fromRGB(60, 42, 15)),
			}, badge)
			local ownerStroke = stroke(badge, Color3.new(1, 1, 1), 1.2, 0)
			local strokeGrad = new("UIGradient", {
				Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 205, 85)),
					ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 140, 190)),
					ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 205, 85)),
				}),
			}, ownerStroke)
			spawnT(function()
				while not unloaded and badge.Parent do
					strokeGrad.Rotation = 0
					TweenService:Create(strokeGrad, TweenInfo.new(3, Enum.EasingStyle.Linear), { Rotation = 360 }):Play()
					task.wait(3)
				end
			end)
			badgeText.FontFace = LOGO_FONT
			badgeText.TextColor3 = Color3.new(1, 1, 1)
			new("UIGradient", {
				Rotation = 90,
				Color = ColorSequence.new(Color3.fromRGB(255, 240, 170), Color3.fromRGB(255, 190, 60)),
			}, badgeText)
		elseif CurrentPlan == "Private" then
			-- акцентный градиент в цвет темы (следует за темой через bind), яркая обводка, белый жирный текст
			badge.BackgroundColor3 = live.accent
			bind(badge, "BackgroundColor3", "accent")
			new("UIGradient", { Rotation = 20, Transparency = seq({ 0, 0.55 }, { 1, 0.85 }) }, badge)
			bind(stroke(badge, live.accent, 1, 0.2), "Color", "accent")
			badgeText.FontFace = F_BOLD
			badgeText.TextColor3 = Color3.new(1, 1, 1)
		else
			-- Free: строгая тёмная плашка #161820 с тонкой серой обводкой
			badge.BackgroundColor3 = Color3.fromRGB(22, 24, 32)
			stroke(badge, Color3.fromRGB(75, 79, 94), 1, 0.2)
			badgeText.FontFace = F_BOLD
			badgeText.TextColor3 = Color3.fromRGB(145, 150, 165)
		end

		-- кнопка закрытия X (выгружает скрипт)
		local closeBtn = new("TextButton", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -14, 0, 14),
			Size = UDim2.fromOffset(28, 28),
			BackgroundColor3 = FIELD,
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			ZIndex = 5,
		}, banner)
		corner(closeBtn, 8)
		local closeIcon = makeIcon(closeBtn, 16)
		closeIcon.holder.AnchorPoint = Vector2.new(0.5, 0.5)
		closeIcon.holder.Position = UDim2.fromScale(0.5, 0.5)
		closeIcon.setKind("x", C.muted)
		connect(closeBtn.MouseEnter, function()
			tween(closeBtn, { BackgroundTransparency = 0 }, 0.15)
			closeIcon.fade(RED)
		end)
		connect(closeBtn.MouseLeave, function()
			tween(closeBtn, { BackgroundTransparency = 1 }, 0.15)
			closeIcon.fade(C.muted)
		end)
		connect(closeBtn.MouseButton1Click, function()
			unload()
		end)
	end

	-- перетаскивание окна за баннер
	do
		local dragging, dragStart, startPos = false, nil, nil
		table.insert(conns, connect(banner.InputBegan, function(input)
			if isPointer(input) then
				dragging = true
				dragStart = input.Position
				startPos = win.Position
			end
		end))
		table.insert(conns, connect(UIS.InputChanged, function(input)
			if dragging and isMove(input) then
				local d = input.Position - dragStart
				win.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
			end
		end))
		table.insert(conns, connect(UIS.InputEnded, function(input)
			if isPointer(input) then
				dragging = false
			end
		end))
	end

	------------------------------------------------------------------
	-- КОНТЕЙНЕРЫ ЭТАПОВ (CanvasGroup: плавное затухание целиком, без вспышек обводок)
	------------------------------------------------------------------
	local loaderBody = new("CanvasGroup", {
		Name = "LoaderBody",
		Position = UDim2.fromOffset(0, HEAD_H),
		Size = UDim2.new(1, 0, 1, -HEAD_H),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, win)
	local authBody = new("CanvasGroup", {
		Name = "AuthBody",
		Position = UDim2.fromOffset(0, HEAD_H),
		Size = UDim2.new(1, 0, 1, -HEAD_H),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		Visible = false,
	}, win)

	------------------------------------------------------------------
	-- ЭТАП 1: LOADER (мини-терминал + прогресс)
	------------------------------------------------------------------
	local logLines = {}
	local fill, percent
	do
		local term = new("Frame", {
			Position = UDim2.fromOffset(20, 18),
			Size = UDim2.new(1, -40, 0, 120),
			BackgroundColor3 = TERM,
			BorderSizePixel = 0,
		}, loaderBody)
		corner(term, 10)
		stroke(term, C.white, 1, 0.92)
		new("UIPadding", {
			PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14),
			PaddingTop = UDim.new(0, 11), PaddingBottom = UDim.new(0, 11),
		}, term)
		new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }, term)
		for i, text in ipairs(LOG) do
			local row = new("Frame", { Size = UDim2.new(1, 0, 0, 20), BackgroundTransparency = 1, LayoutOrder = i }, term)
			new("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal,
				SortOrder = Enum.SortOrder.LayoutOrder,
				VerticalAlignment = Enum.VerticalAlignment.Center,
				Padding = UDim.new(0, 8),
			}, row)
			local icon = new("ImageLabel", {
				Size = UDim2.fromOffset(14, 14),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ScaleType = Enum.ScaleType.Fit,
				Image = "rbxassetid://10709790387", -- Lucide check-circle
				ImageColor3 = Color3.fromRGB(52, 211, 153),
				ImageTransparency = 1,
				LayoutOrder = 1,
			}, row)
			local label = new("TextLabel", {
				Size = UDim2.new(1, -22, 1, 0),
				BackgroundTransparency = 1,
				Text = text,
				FontFace = F_MONO, -- JetBrains Mono: впишите ID семейства в FONT_MONO_ID
				TextSize = 12,
				TextColor3 = i == #LOG and C.text or C.muted,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTransparency = 1,
				LayoutOrder = 2,
			}, row)
			logLines[i] = { icon = icon, label = label }
		end

		new("TextLabel", {
			Position = UDim2.fromOffset(20, 160),
			Size = UDim2.new(0.6, 0, 0, 16),
			BackgroundTransparency = 1,
			Text = "Loading...",
			FontFace = F_MED,
			TextSize = 12,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, loaderBody)
		percent = new("TextLabel", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -20, 0, 160),
			Size = UDim2.fromOffset(60, 16),
			BackgroundTransparency = 1,
			Text = NUM.fmt("0%"),
			RichText = true,
			FontFace = NUM.font,
			TextSize = 12,
			TextColor3 = live.accent,
			TextXAlignment = Enum.TextXAlignment.Right,
		}, loaderBody)
		bind(percent, "TextColor3", "accent")

		local track = new("Frame", {
			Position = UDim2.fromOffset(20, 184),
			Size = UDim2.new(1, -40, 0, 5),
			BackgroundColor3 = C.white,
			BackgroundTransparency = 0.94,
			BorderSizePixel = 0,
		}, loaderBody)
		corner(track, 3)
		fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = live.accent, BorderSizePixel = 0 }, track)
		corner(fill, 3)
		bind(fill, "BackgroundColor3", "accent")

		new("TextLabel", {
			Position = UDim2.fromOffset(20, 222),
			Size = UDim2.new(1, -40, 0, 14),
			BackgroundTransparency = 1,
			Text = CurrentPlan .. " Version",
			FontFace = F_MED,
			TextSize = 11,
			TextColor3 = C.dim,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, loaderBody)
	end

	------------------------------------------------------------------
	-- ЭТАП 2: KEY SYSTEM
	------------------------------------------------------------------
	local box, checkBtn, fieldFrame, fieldStroke
	local fieldPos = UDim2.fromOffset(20, 72)
	do
		-- блок приветствия: аватарка + "Welcome back, Name!"
		local avatarFrame = new("Frame", {
			Position = UDim2.fromOffset(20, 16),
			Size = UDim2.fromOffset(40, 40),
			BackgroundColor3 = Color3.fromRGB(42, 45, 58),
			BorderSizePixel = 0,
			ClipsDescendants = true,
		}, authBody)
		corner(avatarFrame, 20)
		bind(stroke(avatarFrame, live.accent, 1.5), "Color", "accent")
		local avatarImg = new("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = "" }, avatarFrame)
		corner(avatarImg, 20)
		spawnT(function()
			local ok, url = pcall(function()
				return Players:GetUserThumbnailAsync(lp.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
			end)
			if ok and avatarImg.Parent then
				avatarImg.Image = url
			end
		end)
		new("TextLabel", {
			Position = UDim2.fromOffset(70, 16),
			Size = UDim2.new(1, -90, 0, 22),
			BackgroundTransparency = 1,
			Text = "Welcome back, " .. lp.DisplayName .. "!",
			FontFace = F_BOLD,
			TextSize = 15,
			TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, authBody)
		new("TextLabel", {
			Position = UDim2.fromOffset(70, 38),
			Size = UDim2.new(1, -90, 0, 16),
			BackgroundTransparency = 1,
			Text = "Please enter your key to continue",
			FontFace = F_MED,
			TextSize = 12,
			TextColor3 = C.muted,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, authBody)

		-- поле ключа: контейнер с рамкой, внутри прозрачный TextBox во всю ширину
		fieldFrame = new("Frame", {
			Position = fieldPos,
			Size = UDim2.new(1, -40, 0, 40),
			BackgroundColor3 = FIELD,
			BorderSizePixel = 0,
		}, authBody)
		corner(fieldFrame, 8)
		fieldStroke = stroke(fieldFrame, C.white, 1, 0.9)
		box = new("TextBox", {
			Position = UDim2.fromOffset(12, 0),
			Size = UDim2.new(1, -24, 1, 0),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Text = "",
			PlaceholderText = "Enter license key...",
			PlaceholderColor3 = C.dim,
			ClearTextOnFocus = false,
			ClipsDescendants = true,
			FontFace = F_MONO,
			TextSize = 14,
			TextColor3 = C.text,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, fieldFrame)

		-- кнопка Authorize
		checkBtn = new("TextButton", {
			Position = UDim2.fromOffset(20, 124),
			Size = UDim2.new(1, -40, 0, 40),
			BackgroundColor3 = live.accent,
			BackgroundTransparency = 0,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "Authorize",
			FontFace = F_BOLD,
			TextSize = 14,
		}, authBody)
		corner(checkBtn, 8)
		bind(checkBtn, "BackgroundColor3", "accent")
		local a = live.accent
		checkBtn.TextColor3 = (0.299 * a.R + 0.587 * a.G + 0.114 * a.B) > 0.55 and Color3.fromRGB(12, 12, 16) or C.white
		local checkHover = false
		connect(checkBtn.MouseEnter, function()
			checkHover = true
			tween(checkBtn, { BackgroundTransparency = 0.15 }, 0.15)
		end)
		connect(checkBtn.MouseLeave, function()
			checkHover = false
			tween(checkBtn, { BackgroundTransparency = 0 }, 0.15)
		end)
		connect(checkBtn.MouseButton1Down, function()
			tween(checkBtn, { BackgroundTransparency = 0.3 }, 0.08)
		end)
		connect(checkBtn.MouseButton1Up, function()
			tween(checkBtn, { BackgroundTransparency = checkHover and 0.15 or 0 }, 0.12)
		end)

		-- карточка Telegram (иконка без фонового кружка: круг уже в самой картинке)
		local TG_SUB = "Get key in our channel \u{2022} Click to copy"
		local EMERALD = Color3.fromRGB(52, 211, 153)
		local tg = new("TextButton", {
			AnchorPoint = Vector2.new(0.5, 0.5), -- пружина UIScale идёт от центра карточки
			Position = UDim2.new(0.5, 0, 0, 209),
			Size = UDim2.new(1, -40, 0, 62),
			BackgroundColor3 = C.white, -- цвет задаёт UIGradient: слева лёгкий голубой оттенок
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
		}, authBody)
		corner(tg, 10)
		local tgScale = new("UIScale", { Scale = 1 }, tg)
		new("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(18, 27, 36)),
				ColorSequenceKeypoint.new(0.6, FIELD),
				ColorSequenceKeypoint.new(1, FIELD),
			}),
		}, tg)
		local tgStroke = stroke(tg, C.white, 1, 0.92)
		new("ImageLabel", {
			Position = UDim2.fromOffset(16, 13),
			Size = UDim2.fromOffset(36, 36),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			Image = "rbxassetid://110284232193397",
			ScaleType = Enum.ScaleType.Fit,
		}, tg)
		local function tgLabel(y, h, text, font, size, color)
			return new("TextLabel", {
				Position = UDim2.fromOffset(68, y),
				Size = UDim2.new(1, -80, 0, h),
				BackgroundTransparency = 1,
				Text = text,
				FontFace = font,
				TextSize = size,
				TextColor3 = color,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextTruncate = Enum.TextTruncate.AtEnd,
			}, tg)
		end
		tgLabel(12, 20, "Telegram", F_BOLD, 15, C.text)
		local tgSub = tgLabel(34, 16, TG_SUB, F_MED, 11.5, C.muted)

		local tgHover, tgFlash, tgGen = false, false, 0
		local function tgRest(dur) -- рамка в обычное состояние (с учётом наведения)
			tween(tgStroke, { Color = tgHover and TG_BLUE or C.white, Transparency = tgHover and 0.45 or 0.92 }, dur)
		end
		connect(tg.MouseEnter, function()
			tgHover = true
			if not tgFlash then
				tgRest(0.15)
			end
		end)
		connect(tg.MouseLeave, function()
			tgHover = false
			if not tgFlash then
				tgRest(0.15)
			end
		end)
		connect(tg.MouseButton1Click, function()
			sfx.play("button")
			tgGen += 1
			local g = tgGen
			-- пружина: 1 -> 0.96 -> 1 за 0.18 сек
			tween(tgScale, { Scale = 0.96 }, 0.09, Enum.EasingStyle.Quad)
			later(0.09, function()
				tween(tgScale, { Scale = 1 }, 0.09, Enum.EasingStyle.Back)
			end)
			if not (typeof(setclipboard) == "function" and pcall(setclipboard, TELEGRAM_LINK)) then
				Notify("Telegram", "Clipboard is not supported by this executor", 3.5)
				return
			end
			-- голубая обводка на 1.5 сек + подпись "Copied to clipboard!", затем плавный возврат
			tgFlash = true
			tgStroke.Color = TG_BLUE
			tgStroke.Transparency = 0
			tgSub.Text = "Copied to clipboard!"
			tgSub.TextColor3 = EMERALD
			tgSub.TextTransparency = 0
			Notify("Telegram Copied", "Invite link copied to clipboard!", 3)
			later(1.5, function()
				if g ~= tgGen then
					return -- новый клик перезапустил анимацию
				end
				tgFlash = false
				tgRest(0.4)
				tween(tgSub, { TextTransparency = 1 }, 0.2)
				later(0.2, function()
					if g ~= tgGen then
						return
					end
					tgSub.Text = TG_SUB
					tgSub.TextColor3 = C.muted
					tween(tgSub, { TextTransparency = 0 }, 0.2)
				end)
			end)
		end)
	end

	-- проверка ключа
	do
		local focused, flashGen = false, 0
		local checking, shaking = false, false
		-- выдача доступа: уведомление -> окно закрывается -> главное меню. Используется и ключом, и автопропуском для Owner / Private
		fx.grantAccess = function(title, text)
			if checking then
				return
			end
			checking = true
			Notify(title, text, 3)
			dropBlur()
			hideWin(function()
				for _, c in ipairs(conns) do
					c:Disconnect()
				end
				table.clear(conns)
				win:Destroy()
				strokeGroups[GROUP] = nil
				purge()
				onGranted()
			end)
		end
		local function restStroke()
			if focused then
				tween(fieldStroke, { Color = live.accent, Transparency = 0.2 }, 0.15)
			else
				tween(fieldStroke, { Color = C.white, Transparency = 0.9 }, 0.15)
			end
		end

		local function wrongKey()
			flashGen += 1
			local g = flashGen
			fieldStroke.Color = RED
			fieldStroke.Transparency = 0.05
			later(0.5, function()
				if g == flashGen and fieldFrame.Parent then
					restStroke()
				end
			end)
			if not shaking then
				shaking = true
				spawnT(function()
					for _, dx in ipairs({ -8, 8, -6, 6, -3, 3, 0 }) do
						if unloaded or not fieldFrame.Parent then
							return
						end
						tween(fieldFrame, { Position = UDim2.new(fieldPos.X.Scale, fieldPos.X.Offset + dx, fieldPos.Y.Scale, fieldPos.Y.Offset) }, 0.04, Enum.EasingStyle.Linear)
						task.wait(0.04)
					end
					shaking = false
				end)
			end
			Notify("Invalid Key", "Wrong key! Get a key in our Telegram.", 3, "error")
		end

		local function check()
			if checking or not authBody.Visible then
				return
			end
			local entered = (string.gsub(box.Text, "^%s*(.-)%s*$", "%1"))
			if entered == LICENSE_KEY then
				fx.grantAccess("Access Granted", "Welcome to Variable X!")
			else
				wrongKey()
			end
		end

		connect(checkBtn.MouseButton1Click, check) -- звук даёт результат: поп (Access Granted) или глухой отклик (Invalid Key)
		connect(box.Focused, function()
			focused = true
			flashGen += 1 -- фокус отменяет красную подсветку
			restStroke()
		end)
		connect(box.FocusLost, function(enterPressed)
			focused = false
			restStroke()
			if enterPressed then
				check()
			end
		end)
	end

	------------------------------------------------------------------
	-- ЗАПУСК: окно -> Loader (4 сек) -> плавный переход в Key System
	------------------------------------------------------------------
	local function toAuth()
		tween(loaderBody, { GroupTransparency = 1 }, 0.28) -- терминал и прогресс плавно затухают
		later(0.3, function()
			loaderBody.Visible = false
			authBody.Position = UDim2.fromOffset(0, HEAD_H + 10)
			authBody.GroupTransparency = 1
			authBody.Visible = true
			tween(authBody, { GroupTransparency = 0, Position = UDim2.fromOffset(0, HEAD_H) }, 0.35)
		end)
	end

	showWin()
	spawnT(function()
		local t0 = os.clock()
		local revealed = 0
		while true do
			if unloaded or not win.Parent then
				return
			end
			local t = math.min(os.clock() - t0, LOADER_TIME)
			-- строки лога по очереди с интервалом ~0.9 сек
			while revealed < #logLines and t >= LINE_START + revealed * LINE_STEP do
				revealed += 1
				tween(logLines[revealed].icon, { ImageTransparency = 0 }, 0.25)
				tween(logLines[revealed].label, { TextTransparency = 0 }, 0.25)
			end
			local pct = t / LOADER_TIME * 100
			fill.Size = UDim2.fromScale(pct / 100, 1)
			NUM.set(percent, string.format("%d%%", math.floor(pct + 0.5)))
			if t >= LOADER_TIME then
				break
			end
			RunService.RenderStepped:Wait()
		end
		task.wait(0.2) -- короткая пауза на 100%
		if unloaded or not win.Parent then
			return
		end
		if (CurrentPlan == "Owner" or CurrentPlan == "Private") and fx.grantAccess then
			-- Owner / Private (статус уже проверен по Gist: ник, UserId, HWID): окно ввода ключа пропускается сразу после лоадера
			if CurrentPlan == "Owner" then
				fx.grantAccess("Welcome back, Owner!", "Key System skipped automatically")
			else
				fx.grantAccess("Welcome back!", "Private access verified (Keyless).")
			end
		else
			toAuth()
		end
	end)
end)()