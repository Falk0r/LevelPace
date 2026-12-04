-- LevelPace: dedicated bar display
local _, ns = ...
local L = ns.L

local TEX = "Interface\\TargetingFrame\\UI-StatusBar"
local WHITE = "Interface\\Buttons\\WHITE8X8"

-- default colors, replaced by the ones from the options panel (ns.db.colors)
local COLOR_XP     = { 0.50, 0.47, 0.87, 1.00 } -- purple
local COLOR_QUEST  = { 0.94, 0.62, 0.15, 0.80 } -- gold
local COLOR_RESTED = { 0.22, 0.54, 0.87, 0.30 } -- light blue
local COLOR_MARK   = { 0.52, 0.72, 0.92, 1.00 } -- end-of-rested marker
local GOLD = "|cfff2d68a"

------------------------------------------------------------------------
-- Construction
------------------------------------------------------------------------
local bar = CreateFrame("Frame", "LevelPaceFrame", UIParent, "BackdropTemplate")
bar:SetFrameStrata("MEDIUM")
bar:SetClampedToScreen(true)
bar:SetMovable(true)
bar:EnableMouse(true)
bar:RegisterForDrag("LeftButton")
bar:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
bar:SetBackdropColor(0.04, 0.05, 0.06, 0.85)
bar:SetBackdropBorderColor(0.37, 0.37, 0.35, 1)

local function newTexture(layer, sub, color, file)
	local t = bar:CreateTexture(nil, layer, nil, sub)
	t:SetTexture(file or TEX)
	t:SetVertexColor(unpack(color))
	t:Hide()
	return t
end

local restedTex = newTexture("ARTWORK", 1, COLOR_RESTED, WHITE)
local xpTex     = newTexture("ARTWORK", 2, COLOR_XP)
local questTex  = newTexture("ARTWORK", 3, COLOR_QUEST)
local restMark  = newTexture("ARTWORK", 4, COLOR_MARK, WHITE)

-- places a vertical texture x pixels from the inner left edge
local function place(tex, x, width)
	tex:ClearAllPoints()
	tex:SetPoint("TOPLEFT", bar, "TOPLEFT", 1 + x, -1)
	tex:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 1 + x, 1)
	tex:SetWidth(width)
end

local ticks = {}
for i = 1, 9 do
	local t = bar:CreateTexture(nil, "OVERLAY")
	t:SetTexture(WHITE)
	t:SetVertexColor(1, 1, 1, 0.12)
	ticks[i] = t
end

local label = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
label:SetPoint("CENTER")
label:SetShadowOffset(1, -1)

local levelUpText = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
levelUpText:SetPoint("RIGHT", bar, "RIGHT", -4, 0)

function ns.ApplyColors()
	local c = ns.db.colors
	COLOR_XP, COLOR_QUEST, COLOR_RESTED = c.xp, c.quest, c.rested
	xpTex:SetVertexColor(unpack(COLOR_XP))
	questTex:SetVertexColor(unpack(COLOR_QUEST))
	restedTex:SetVertexColor(unpack(COLOR_RESTED))
	levelUpText:SetTextColor(COLOR_QUEST[1], COLOR_QUEST[2], COLOR_QUEST[3])
end

-- info line under the bar (the bar is at the top of the screen)
local infoLeft = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
infoLeft:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 2, -3)
local infoRight = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
infoRight:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", -2, -3)
-- current dungeon XP/h, centered, only inside a dungeon
local infoCenter = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
infoCenter:SetPoint("TOP", bar, "BOTTOM", 0, -3)

------------------------------------------------------------------------
-- Layout
------------------------------------------------------------------------
local innerWidth = 1

function ns.ApplyLayout()
	local db = ns.db
	bar:ClearAllPoints()
	bar:SetPoint(db.point, UIParent, db.relPoint, db.x, db.y)
	bar:SetSize(db.width, db.height)
	innerWidth = db.width - 2
	for i, t in ipairs(ticks) do
		place(t, innerWidth * i / 10, 1)
	end
end

-- places a texture on the [from, to] portion of the bar (fractions 0..1)
local function setRange(tex, from, to)
	from = math.max(0, math.min(1, from))
	to = math.max(0, math.min(1, to))
	if to - from <= 0 then
		tex:Hide()
		return
	end
	place(tex, innerWidth * from, math.max(1, innerWidth * (to - from)))
	tex:Show()
end

------------------------------------------------------------------------
-- Update
------------------------------------------------------------------------
local state, questXP, questList, xpPerHour = nil, 0, {}, 0

local function updateInfoLine()
	if not state then return end
	if state.capped then
		infoLeft:SetText(string.format(L.LEVEL_SHORT, state.level))
		infoRight:SetText("")
		infoCenter:SetText("")
		return
	end

	infoLeft:SetShown(ns.db.showInfoLine)
	infoRight:SetShown(ns.db.showInfoLine)
	local run = ns.db.showDungeonLine and ns.GetDungeonRun()
	if run then
		local runRate = (run.time >= 60 and run.xp > 0) and ns.FormatNumber(run.xp / run.time * 3600) or "--"
		infoCenter:SetText(string.format(L.DUNGEON_RATE, string.format(L.XP_PER_HOUR, runRate)))
	else
		infoCenter:SetText("")
	end

	xpPerHour = ns.GetXPPerHour()
	local remaining = state.max - state.cur
	local eta = xpPerHour > 0 and (remaining / xpPerHour * 3600) or nil
	local restPct = state.rested / state.max * 100
	infoLeft:SetText(string.format(L.LEVEL_SHORT, state.level))
	local session = ns.GetSession()
	-- during the first minutes the value is an estimate: shown in gray
	local warmup = session and session.active < ns.SESSION_WARMUP
	local rateText = xpPerHour > 0 and ns.FormatNumber(xpPerHour) or "--"
	if warmup and xpPerHour > 0 then
		rateText = "|cff9d9d9d" .. rateText .. "|r"
	end
	infoRight:SetText(string.format(L.INFO_LINE,
		rateText,
		ns.FormatDuration(eta),
		math.floor(restPct + 0.5)))
end

function ns.Refresh()
	if not ns.db then return end
	state = ns.GetXPState()

	if state.capped then
		setRange(xpTex, 0, 1)
		restedTex:Hide(); questTex:Hide(); restMark:Hide(); levelUpText:Hide()
		label:SetText(L.MAX_LEVEL)
		questXP, questList = 0, {}
		updateInfoLine()
		return
	end

	questXP, questList = ns.GetCompletedQuestXP()

	local cur, max = state.cur / state.max, 1
	local restEnd = (state.cur + state.rested) / state.max
	local questEnd = (state.cur + questXP) / state.max

	setRange(xpTex, 0, cur)
	setRange(restedTex, cur, restEnd)
	setRange(questTex, cur, questEnd)

	if state.rested > 0 and restEnd < 1 then
		place(restMark, math.max(0, innerWidth * restEnd - 1), 2)
		restMark:Show()
	else
		restMark:Hide()
	end

	levelUpText:SetText(L.LEVEL_UP_BADGE)
	levelUpText:SetShown(questEnd >= max)

	label:SetText(string.format("%s / %s (%s%%)",
		ns.FormatNumber(state.cur), ns.FormatNumber(state.max), ns.FormatDecimal(state.cur / state.max * 100)))

	updateInfoLine()
end

-- refreshes XP/hour and the remaining time every second
local elapsed = 0
bar:SetScript("OnUpdate", function(_, dt)
	elapsed = elapsed + dt
	if elapsed >= 1 then
		elapsed = 0
		updateInfoLine()
		-- keep the tooltip up to date while it is hovered
		if GameTooltip:IsOwned(bar) then
			bar:GetScript("OnEnter")(bar)
		end
	end
end)

------------------------------------------------------------------------
-- Tooltip
------------------------------------------------------------------------
local function hourly(xp, seconds)
	if not seconds or seconds < 60 or xp <= 0 then return 0 end
	return xp / seconds * 3600
end

local function rate(value)
	return value > 0 and string.format(L.XP_PER_HOUR, ns.FormatNumber(value)) or "--"
end

local function line(left, right, r, g, b)
	GameTooltip:AddDoubleLine(left, right, 0.71, 0.70, 0.66, r or 1, g or 1, b or 1)
end

bar:SetScript("OnEnter", function(self)
	if not state then return end
	GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
	GameTooltip:ClearLines()
	if state.capped then
		GameTooltip:AddLine(GOLD .. string.format(L.TT_LEVEL_MAX, state.level) .. "|r")
		GameTooltip:Show()
		return
	end
	GameTooltip:AddLine(GOLD .. string.format(L.TT_LEVEL, state.level, state.level + 1) .. "|r")
	line(L.TT_XP, string.format("%s / %s (%s%%)", ns.FormatNumber(state.cur), ns.FormatNumber(state.max), ns.FormatDecimal(state.cur / state.max * 100)))
	line(L.TT_REMAINING, ns.FormatNumber(state.max - state.cur))
	local mobs, avgMob = ns.GetMobsToLevel(state.max - state.cur)
	if mobs then
		line(L.TT_MOBS_TO_LEVEL, string.format(L.TT_MOBS_VALUE, ns.FormatNumber(mobs), ns.FormatNumber(avgMob)))
	end
	line(L.TT_RESTED, string.format("%s (%d%%)", ns.FormatNumber(state.rested), math.floor(state.rested / state.max * 100 + 0.5)), 0.52, 0.72, 0.92)

	local session = ns.GetSession()
	if session then
		local warmup = session.active < ns.SESSION_WARMUP
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(GOLD .. string.format(L.TT_SESSION, ns.FormatDuration(session.active)) .. "|r")
		line(L.TT_AVG_RATE .. (warmup and L.TT_ESTIMATE or ""), rate(xpPerHour))
		line(L.TT_RECENT_RATE, rate(ns.GetRecentXPPerHour()))
		local eta = xpPerHour > 0 and ((state.max - state.cur) / xpPerHour * 3600) or nil
		line(L.TT_NEXT_LEVEL_IN, ns.FormatDuration(eta))
		line(L.TT_XP_GAINED, ns.FormatNumber(session.xp))
		line("  " .. L.TT_MOBS, ns.FormatNumber(session.mobs))
		line("  " .. L.TT_QUESTS, ns.FormatNumber(session.quests))
		if session.dungeonQuests > 0 then
			line("  " .. L.TT_DUNGEON_QUESTS, ns.FormatNumber(session.dungeonQuests))
		end

		local current = ns.GetDungeonRun()
		if current then
			GameTooltip:AddLine(" ")
			line(string.format(L.TT_CURRENT_RUN, ns.FormatDuration(current.time)),
				rate(hourly(current.xp, current.time)), 1, 0.82, 0)
			line("  " .. L.TT_RUN_XP, ns.FormatNumber(current.xp))
		end

		local d, o = session.dungeon, session.outside
		if d.time >= 60 then
			GameTooltip:AddLine(" ")
			line(string.format(L.TT_IN_DUNGEON, ns.FormatDuration(d.time)), rate(hourly(d.xp, d.time)))
			if session.dungeonQuests > 0 then
				line("  " .. L.TT_WITH_DUNGEON_QUESTS, rate(hourly(d.xp + session.dungeonQuests, d.time)))
			end
		end
		if o.time >= 60 then
			if d.time < 60 then GameTooltip:AddLine(" ") end
			line(string.format(L.TT_OUTSIDE, ns.FormatDuration(o.time)), rate(hourly(o.xp, o.time)))
		end
	end

	-- time spent per level: 5 lines in total (current level + 4 previous)
	local levels, currentLevel = ns.GetLevelHistory()
	if currentLevel then
		local anyPartial = currentLevel.partial
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(GOLD .. L.TT_LEVEL_TIMES .. "|r")
		line(string.format(L.TT_LEVEL_CURRENT, currentLevel.level),
			ns.FormatDuration(currentLevel.time) .. (currentLevel.partial and " *" or ""))
		local shown = 0
		for lvl = currentLevel.level - 1, 1, -1 do
			local entry = levels[lvl]
			if entry then
				line(string.format(L.TT_LEVEL_N, lvl), ns.FormatDuration(entry.time) .. (entry.partial and " *" or ""))
				anyPartial = anyPartial or entry.partial
				shown = shown + 1
				if shown >= 4 then break end
			end
		end
		if anyPartial then
			GameTooltip:AddLine(L.TT_PARTIAL_NOTE, 0.6, 0.6, 0.6)
		end
	end

	GameTooltip:AddLine(" ")
	if #questList > 0 then
		GameTooltip:AddLine(string.format(L.TT_COMPLETED_QUESTS, ns.FormatNumber(questXP), ns.FormatDecimal(questXP / state.max * 100)),
			COLOR_QUEST[1], COLOR_QUEST[2], COLOR_QUEST[3])
		for _, q in ipairs(questList) do
			line("  " .. q.title, ns.FormatNumber(q.xp))
		end
		GameTooltip:AddLine(" ")
		local after = state.cur + questXP
		if after >= state.max then
			line(L.TT_AFTER_TURNIN, string.format(L.TT_AFTER_LEVEL, state.level + 1, ns.FormatDecimal((after - state.max) / state.max * 100)), COLOR_QUEST[1], COLOR_QUEST[2], COLOR_QUEST[3])
		else
			line(L.TT_AFTER_TURNIN, ns.FormatDecimal(after / state.max * 100) .. "%")
		end
	else
		GameTooltip:AddLine(L.TT_NO_COMPLETED, 0.6, 0.6, 0.6)
	end
	if not ns.db.locked then
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine(L.TT_UNLOCKED_HINT, 0.5, 0.8, 0.5, true)
	end
	GameTooltip:Show()
end)
bar:SetScript("OnLeave", function() GameTooltip:Hide() end)

------------------------------------------------------------------------
-- Dragging
------------------------------------------------------------------------
bar:SetScript("OnDragStart", function(self)
	if not ns.db.locked then self:StartMoving() end
end)
bar:SetScript("OnDragStop", function(self)
	self:StopMovingOrSizing()
	local point, _, relPoint, x, y = self:GetPoint()
	ns.db.point, ns.db.relPoint, ns.db.x, ns.db.y = point, relPoint, x, y
end)

------------------------------------------------------------------------
-- Blizzard bar
------------------------------------------------------------------------
local function hideBlizzard()
	if not ns.db.hideBlizzard then return end
	for _, name in ipairs({ "MainStatusTrackingBarContainer", "MainMenuExpBar" }) do
		local f = _G[name]
		if f then
			f:Hide()
			hooksecurefunc(f, "Show", function(self)
				if ns.db.hideBlizzard then self:Hide() end
			end)
		end
	end
end

function ns.OnLoad()
	ns.ApplyColors()
	ns.ApplyLayout()
	hideBlizzard()
	ns.Refresh()
end
