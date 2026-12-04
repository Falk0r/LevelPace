-- LevelPace: options panel (Options > AddOns > LevelPace)
local _, ns = ...
local L = ns.L

local panel = CreateFrame("Frame", "LevelPaceOptionsPanel")
panel.name = "LevelPace"

local controls = {} -- each control has a refresh() function that rereads ns.db
local texts = {}    -- resets the labels in the active language

-- Shows the text of key L[key] and updates it when the language changes
local function localize(fs, key, fn)
	local function update() fs:SetText(fn and fn() or (key and L[key]) or "") end
	table.insert(texts, update)
	update()
end

local function apply()
	if ns.ApplyColors then ns.ApplyColors() end
	if ns.ApplyLayout then ns.ApplyLayout() end
	if ns.Refresh then ns.Refresh() end
end

------------------------------------------------------------------------
-- Building blocks
------------------------------------------------------------------------
local function header(key, anchor, y)
	local fs = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
	fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, y or -18)
	localize(fs, key)
	return fs
end

local function checkbox(label, key, anchor, note, onChange)
	local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
	cb:SetSize(26, 26)
	cb:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
	local text = cb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
	localize(text, label)
	if note then
		local n = cb:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
		n:SetPoint("LEFT", text, "RIGHT", 8, 0)
		localize(n, note)
	end
	cb:SetScript("OnClick", function(self)
		ns.db[key] = self:GetChecked() and true or false
		if onChange then onChange(ns.db[key]) end
		apply()
	end)
	table.insert(controls, function() cb:SetChecked(ns.db[key]) end)
	return cb
end

local function slider(label, key, minV, maxV, step, anchor)
	local wrap = CreateFrame("Frame", nil, panel)
	wrap:SetSize(320, 50)
	wrap:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)

	local title = wrap:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	title:SetPoint("TOPLEFT", wrap, "TOPLEFT", 4, 0)

	local s = CreateFrame("Slider", nil, wrap, "UISliderTemplate")
	s:SetHeight(20)
	s:SetPoint("TOPLEFT", wrap, "TOPLEFT", 4, -18)
	s:SetPoint("TOPRIGHT", wrap, "TOPRIGHT", -4, -18)
	s:SetMinMaxValues(minV, maxV)
	s:SetValueStep(step)
	s:SetObeyStepOnDrag(true)

	local low = wrap:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	low:SetPoint("TOPLEFT", s, "BOTTOMLEFT", 0, -2)
	low:SetText(minV)
	local high = wrap:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
	high:SetPoint("TOPRIGHT", s, "BOTTOMRIGHT", 0, -2)
	high:SetText(maxV)

	local updating = false
	local function setTitle(value)
		title:SetText(string.format("%s : %d", L[label], value or 0))
	end
	table.insert(texts, function() setTitle(ns.db and ns.db[key]) end)
	s:SetScript("OnValueChanged", function(self, value)
		value = math.floor(value / step + 0.5) * step
		setTitle(value)
		if updating or not ns.db then return end
		ns.db[key] = value
		apply()
	end)
	table.insert(controls, function()
		updating = true
		s:SetValue(ns.db[key])
		setTitle(ns.db[key])
		updating = false
	end)
	return wrap
end

local function colorSwatch(label, key, anchor)
	local btn = CreateFrame("Button", nil, panel)
	btn:SetSize(22, 22)
	btn:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -8)
	local border = btn:CreateTexture(nil, "BACKGROUND")
	border:SetAllPoints()
	border:SetColorTexture(0.8, 0.8, 0.8, 1)
	local swatch = btn:CreateTexture(nil, "ARTWORK")
	swatch:SetPoint("TOPLEFT", 2, -2)
	swatch:SetPoint("BOTTOMRIGHT", -2, 2)
	local text = btn:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	text:SetPoint("LEFT", btn, "RIGHT", 8, 0)
	localize(text, label)

	local function refresh()
		local c = ns.db.colors[key]
		swatch:SetColorTexture(c[1], c[2], c[3], 1)
	end

	local function setColor(r, g, b, a)
		local c = ns.db.colors[key]
		c[1], c[2], c[3], c[4] = r, g, b, a
		refresh()
		apply()
	end

	btn:SetScript("OnClick", function()
		local c = ns.db.colors[key]
		local old = { c[1], c[2], c[3], c[4] }
		local function onChange()
			local r, g, b = ColorPickerFrame:GetColorRGB()
			local a = ColorPickerFrame.GetColorAlpha and ColorPickerFrame:GetColorAlpha() or old[4]
			setColor(r, g, b, a)
		end
		ColorPickerFrame:SetupColorPickerAndShow({
			r = c[1], g = c[2], b = c[3],
			opacity = c[4], hasOpacity = true,
			swatchFunc = onChange,
			opacityFunc = onChange,
			cancelFunc = function() setColor(old[1], old[2], old[3], old[4]) end,
		})
	end)
	table.insert(controls, refresh)
	return btn
end

-- Group of exclusive choices (only one box checked) for ns.db[key].
-- Each choice has a value and either a translation key (key) or a fixed text (text).
-- columns = n: choices in a grid of n columns (narrow column), otherwise on one line
local function radioGroup(label, key, choices, anchor, onChange, columns)
	local title = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	title:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 4, -10)
	localize(title, label)
	local buttons, previous = {}, nil
	for index, choice in ipairs(choices) do
		local rb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
		rb:SetSize(24, 24)
		if columns then
			local col, row = (index - 1) % columns, math.floor((index - 1) / columns)
			rb:SetPoint("TOPLEFT", title, "BOTTOMLEFT", -4 + col * 150, -4 - row * 24)
		elseif previous then
			rb:SetPoint("LEFT", previous.label, "RIGHT", 16, 0)
		else
			rb:SetPoint("TOPLEFT", title, "BOTTOMLEFT", -4, -4)
		end
		rb.label = rb:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
		rb.label:SetPoint("LEFT", rb, "RIGHT", 2, 0)
		if choice.key then
			localize(rb.label, choice.key)
		else
			rb.label:SetText(choice.text)
		end
		rb.value = choice.value
		rb:SetScript("OnClick", function(self)
			ns.db[key] = self.value
			for _, other in ipairs(buttons) do other:SetChecked(other.value == self.value) end
			if onChange then onChange(self.value) end
		end)
		table.insert(buttons, rb)
		previous = rb
	end
	table.insert(controls, function()
		for _, rb in ipairs(buttons) do rb:SetChecked(rb.value == ns.db[key]) end
	end)
	return buttons[1]
end

local function button(label, anchor, onClick, x)
	local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	b:SetSize(220, 24)
	if x then
		b:SetPoint("LEFT", anchor, "RIGHT", x, 0)
	else
		b:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
	end
	localize(b, label)
	b:SetScript("OnClick", onClick)
	return b
end

------------------------------------------------------------------------
-- Content
------------------------------------------------------------------------
local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
title:SetPoint("TOPLEFT", 16, -16)
title:SetText("LevelPace")

local subtitle = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
subtitle:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
localize(subtitle, "OPT_SUBTITLE")

-- Bar
local hBar = header("OPT_BAR", subtitle)
local cbLock = checkbox("OPT_LOCK", "locked", hBar, "OPT_LOCK_NOTE")
local cbBlizz = checkbox("OPT_HIDE_BLIZZARD", "hideBlizzard", cbLock, "OPT_RELOAD_NOTE")
local sWidth = slider("OPT_WIDTH", "width", 200, 2000, 10, cbBlizz)
local sHeight = slider("OPT_HEIGHT", "height", 8, 40, 1, sWidth)

-- Display
local hShow = header("OPT_DISPLAY", sHeight, -24)
local cbInfo = checkbox("OPT_INFO_LINE", "showInfoLine", hShow)
local cbDungeon = checkbox("OPT_DUNGEON_LINE", "showDungeonLine", cbInfo)

-- Messages
local hMsg = header("OPT_MESSAGES", cbDungeon)
local cbSummary = checkbox("OPT_SUMMARY", "dungeonSummary", hMsg)
local cbLevel = checkbox("OPT_LEVEL_UP", "levelUpMessage", cbSummary)
local rbMode = radioGroup("OPT_MSG_MODE", "messageMode", {
	{ value = "chat", key = "OPT_MODE_CHAT" },
	{ value = "screen", key = "OPT_MODE_SCREEN" },
	{ value = "both", key = "OPT_MODE_BOTH" },
}, cbLevel)
local bTest = button("OPT_TEST", rbMode, function()
	ns.Notify(L.MSG_TEST)
end)

-- Colors (right column)
local hColors = header("OPT_COLORS", subtitle)
hColors:ClearAllPoints()
hColors:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 420, -18)
local cXP = colorSwatch("OPT_COLOR_XP", "xp", hColors)
local cQuest = colorSwatch("OPT_COLOR_QUEST", "quest", cXP)
local cRested = colorSwatch("OPT_COLOR_RESTED", "rested", cQuest)

-- Actions
local hActions = header("OPT_ACTIONS", cRested)
local bReset = button("OPT_RESET_POSITION", hActions, function()
	local d = ns.defaults
	ns.db.point, ns.db.relPoint, ns.db.x, ns.db.y = d.point, d.relPoint, d.x, d.y
	ns.db.width, ns.db.height = d.width, d.height
	for _, refresh in ipairs(controls) do refresh() end
	apply()
end)
local bColors = button("OPT_RESET_COLORS", bReset, function()
	ns.db.colors = nil
	ns.CopyDefaults(ns.db, ns.defaults)
	for _, refresh in ipairs(controls) do refresh() end
	apply()
end)
local bSession = button("OPT_NEW_SESSION", bColors, function()
	ns.ResetRate()
	ns.Print(L.CMD_RESETXP)
	apply()
end)

-- Language: dropdown ("Game language", then each language under its own name)
local hLang = header("OPT_LANGUAGE", bSession, -24)
local langChoices = { { value = "auto" } }
for _, code in ipairs(ns.GetAvailableLocales()) do
	table.insert(langChoices, { value = code, text = ns.GetLocaleName(code) })
end
local function langLabel(choice)
	return choice.text or L.OPT_LANG_AUTO
end

local refreshTexts
local function setLanguage(value)
	ns.db.language = value
	ns.ApplyLanguage()
	refreshTexts()
	apply()
end

local ok, dropdown = pcall(CreateFrame, "DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
if ok and dropdown and dropdown.SetupMenu then
	dropdown:SetPoint("TOPLEFT", hLang, "BOTTOMLEFT", 0, -8)
	dropdown:SetWidth(220)
	dropdown:SetupMenu(function(_, root)
		for _, choice in ipairs(langChoices) do
			root:CreateRadio(langLabel(choice),
				function() return ns.db and ns.db.language == choice.value end,
				function() setLanguage(choice.value) end)
		end
	end)
	-- the "Game language" label changes with the language: regenerate the menu
	table.insert(texts, function() dropdown:GenerateMenu() end)
	table.insert(controls, function() dropdown:GenerateMenu() end)
else
	-- client without modern dropdowns: grid of choices
	for _, choice in ipairs(langChoices) do
		if not choice.text then choice.key = "OPT_LANG_AUTO" end
	end
	radioGroup(nil, "language", langChoices, hLang, function(value) setLanguage(value) end, 2)
end

------------------------------------------------------------------------
-- Refresh and registration
------------------------------------------------------------------------
refreshTexts = function()
	for _, update in ipairs(texts) do update() end
end

local function refreshAll()
	refreshTexts()
	if not ns.db then return end
	for _, refresh in ipairs(controls) do refresh() end
end
panel:SetScript("OnShow", refreshAll)
ns.RefreshOptions = refreshAll

if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
	local category = Settings.RegisterCanvasLayoutCategory(panel, "LevelPace")
	Settings.RegisterAddOnCategory(category)
	ns.OptionsCategory = category
end

function ns.OpenOptions()
	if ns.OptionsCategory and Settings.OpenToCategory then
		Settings.OpenToCategory(ns.OptionsCategory:GetID())
	end
end
