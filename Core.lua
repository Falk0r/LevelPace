-- LevelPace: data (XP, rested, XP/hour, completed quest XP)
local ADDON, ns = ...
local L = ns.L


ns.defaults = {
	point = "TOP", relPoint = "TOP", x = 0, y = -6,
	width = 900, height = 16,
	locked = true,
	hideBlizzard = true,
	showInfoLine = true,     -- level / xp/h / rested line under the bar
	showDungeonLine = true,  -- "Dungeon: xp/h" line inside dungeons
	dungeonSummary = true,   -- summary when leaving a dungeon
	levelUpMessage = true,   -- message with the time spent on each level
	messageMode = "chat",    -- where to show these messages: "chat", "screen" or "both"
	language = "auto",       -- "auto" = client language, otherwise a code (frFR, enUS...)
	colors = {
		xp     = { 0.50, 0.47, 0.87, 1.00 },
		quest  = { 0.94, 0.62, 0.15, 0.80 },
		rested = { 0.22, 0.54, 0.87, 0.30 },
	},
}

local function copyDefaults(target, defaults)
	for k, v in pairs(defaults) do
		if type(v) == "table" then
			if type(target[k]) ~= "table" then target[k] = {} end
			copyDefaults(target[k], v)
		elseif target[k] == nil then
			target[k] = v
		end
	end
end
ns.CopyDefaults = copyDefaults

function ns.Print(msg)
	print("|cfff2d68aLevelPace|r : " .. msg)
end

-- Announcement in the center of the screen (own frame, Blizzard frames untouched)
local announce = CreateFrame("Frame", nil, UIParent)
announce:SetSize(1000, 80) -- two lines if the message is long
announce:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
announce:SetFrameStrata("HIGH")
announce:Hide()
local announceText = announce:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
announceText:SetAllPoints()
announceText:SetWordWrap(true)
announceText:SetTextColor(0.95, 0.84, 0.54)
announceText:SetShadowOffset(2, -2)

ns.ANNOUNCE_HOLD = 5   -- seconds on screen
ns.ANNOUNCE_FADE = 1.5 -- fade-out seconds
local fade = announce:CreateAnimationGroup()
local alpha = fade:CreateAnimation("Alpha")
alpha:SetFromAlpha(1)
alpha:SetToAlpha(0)
alpha:SetStartDelay(ns.ANNOUNCE_HOLD)
alpha:SetDuration(ns.ANNOUNCE_FADE)
fade:SetScript("OnFinished", function() announce:Hide() end)

function ns.Announce(msg)
	fade:Stop()
	announceText:SetText((msg:gsub("^%l", string.upper)))
	announce:SetAlpha(1)
	announce:Show()
	fade:Play()
end

-- Message according to the setting: chat, screen or both
function ns.Notify(msg)
	local mode = ns.db and ns.db.messageMode or "chat"
	if mode == "chat" or mode == "both" then ns.Print(msg) end
	if mode == "screen" or mode == "both" then ns.Announce(msg) end
end

------------------------------------------------------------------------
-- Formatting
------------------------------------------------------------------------
function ns.FormatNumber(n)
	n = math.floor((n or 0) + 0.5)
	local negative = n < 0
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1\001"):reverse()
	s = s:gsub("^\001", ""):gsub("\001", L.THOUSANDS_SEP)
	return negative and ("-" .. s) or s
end

-- Number with one decimal using the language's separator (12.5 -> "12,5" in French)
function ns.FormatDecimal(n)
	return (string.format("%.1f", n or 0):gsub("%.", L.DECIMAL_SEP))
end

-- Applies the language chosen in the options ("auto" = client language)
function ns.ApplyLanguage()
	local code = ns.db and ns.db.language
	if not code or code == "auto" or not ns.SetLocale(code) then
		ns.SetLocale(nil)
	end
end

function ns.FormatDuration(seconds)
	if not seconds or seconds <= 0 or seconds ~= seconds or seconds == math.huge then
		return "--"
	end
	seconds = math.floor(seconds)
	local h = math.floor(seconds / 3600)
	local m = math.floor((seconds % 3600) / 60)
	if h >= 100 then
		return L.DURATION_MAX
	elseif h > 0 then
		return string.format(L.DURATION_HM, h, m)
	elseif m > 0 then
		return string.format(L.DURATION_M, m)
	end
	return L.DURATION_LESS_MIN
end

------------------------------------------------------------------------
-- XP state
------------------------------------------------------------------------
local function maxLevel()
	if GetMaxPlayerLevel then
		return GetMaxPlayerLevel()
	end
	return 60
end

function ns.IsCapped()
	if IsXPUserDisabled and IsXPUserDisabled() then
		return true
	end
	return UnitLevel("player") >= maxLevel()
end

function ns.GetXPState()
	local cur, max = UnitXP("player"), UnitXPMax("player")
	if not max or max <= 0 then max = 1 end
	return {
		level = UnitLevel("player"),
		cur = cur,
		max = max,
		rested = GetXPExhaustion() or 0,
		capped = ns.IsCapped(),
	}
end

------------------------------------------------------------------------
-- XP per hour
--
-- Session average: XP gained / active play time (AFK excluded).
-- The session is saved and resumed if the player comes back within
-- SESSION_RESUME seconds (reload, short disconnect).
-- Recent rate: XP over the last RECENT_WINDOW seconds of active play.
-- Time and XP are tracked separately inside / outside dungeons.
------------------------------------------------------------------------
ns.SESSION_RESUME = 1800
ns.RECENT_WINDOW = 1800
ns.SESSION_WARMUP = 600 -- below this, the average is not reliable yet

local session          -- saved in LevelPaceCharDB.session
local samples = {}      -- { clock, xp } for the recent rate
local activeClock = 0   -- active time elapsed since loading
local lastXP, lastMax, lastLevel
local lastGain          -- last gain, to reassign it to a quest
local pendingQuest      -- quest turned in before the XP gain arrives
local run               -- current dungeon run, saved in LevelPaceCharDB.run

local function newSession()
	return {
		active = 0, xp = 0, lastSeen = time(),
		mobs = 0, kills = 0, quests = 0, dungeonQuests = 0,
		dungeon = { time = 0, xp = 0 },
		outside = { time = 0, xp = 0 },
	}
end

-- Some APIs return "secret" values (notably in combat):
-- they cannot be tested, so the last known value is kept instead.
local function isSecret(v)
	return issecretvalue and issecretvalue(v)
end

local afk = false
local function isAFK()
	local v = UnitIsAFK("player")
	if not isSecret(v) then afk = v and true or false end
	return afk
end

local dungeonState = false
local function inDungeon()
	local inInstance, kind = IsInInstance()
	if isSecret(inInstance) or isSecret(kind) then return dungeonState end
	local result = false
	if inInstance and (kind == "party" or kind == "raid") then
		-- instanced cities (e.g. Dalaran) have no difficulty
		local _, _, difficultyID = GetInstanceInfo()
		result = isSecret(difficultyID) and dungeonState or (difficultyID ~= nil and difficultyID ~= 0)
	end
	dungeonState = result
	return result
end

-- Current dungeon run. A run ends (summary, then a new run on the next
-- entry) when:
--   - the player leaves the dungeon alive (hearthstone, walking out, teleport);
--   - the player leaves or joins a group;
--   - the instance is reset;
--   - the player enters another dungeon.
-- Leaving as a ghost (death) does not end the run: the player comes back to finish it.
-- RUN_RESUME: beyond this delay, even coming back after a death or a
-- disconnect starts a new run.
ns.RUN_RESUME = 1200
function ns.UpdateDungeonRun()
	if not run or not inDungeon() then return end
	local _, _, _, _, _, _, _, instanceID = GetInstanceInfo()
	local zone = GetRealZoneText()
	if isSecret(instanceID) or isSecret(zone) then return end
	-- the ID alone is not reliable on this client: the zone is added to it
	local key = tostring(instanceID) .. ":" .. tostring(zone or "")
	local awayTooLong = run.lastInside and (time() - run.lastInside) > ns.RUN_RESUME
	if run.ended or run.id ~= key or awayTooLong then
		run.id, run.xp, run.time = key, 0, 0
		run.name, run.ended = nil, false
	end
	run.lastInside = time()
end

function ns.GetDungeonRun()
	if run and run.id and not run.ended and inDungeon() then
		return run
	end
end

function ns.SyncBaseline()
	lastXP, lastMax, lastLevel = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
end

function ns.ResetRate()
	session = newSession()
	LevelPaceCharDB.session = session
	wipe(samples)
	activeClock = 0
	lastGain, pendingQuest = nil, nil
	run = {}
	LevelPaceCharDB.run = run
	ns.UpdateDungeonRun()
	ns.SyncBaseline()
end

-- On load: resume the previous session if it is recent
function ns.LoadSession()
	LevelPaceCharDB = LevelPaceCharDB or {}
	local saved = LevelPaceCharDB.session
	if saved and saved.lastSeen and (time() - saved.lastSeen) <= ns.SESSION_RESUME and saved.dungeon then
		session = saved
		session.lastSeen = time()
		session.kills = session.kills or 0
	else
		session = newSession()
		LevelPaceCharDB.session = session
	end
	LevelPaceCharDB.run = LevelPaceCharDB.run or {}
	run = LevelPaceCharDB.run
	-- older version: a run whose summary was shown is ended
	if run.summarized then run.ended = true end
	run.summarized = nil
	ns.SyncBaseline()
end

-- Advances the clock (called every frame)
function ns.TickTime(dt)
	if not session then return end
	session.lastSeen = time()
	if isAFK() or ns.IsCapped() then return end
	activeClock = activeClock + dt
	session.active = session.active + dt
	local current = LevelPaceCharDB.currentLevel
	if current and current.level == UnitLevel("player") then
		current.time = current.time + dt
	end
	local dungeon = inDungeon()
	local bucket = dungeon and session.dungeon or session.outside
	bucket.time = bucket.time + dt
	if dungeon and run and run.id and not run.ended then
		run.time = run.time + dt
		run.lastInside = time()
	end
end

-- Moves part of a gain into the quest category
local function assignToQuest(gain, amount, isDungeonQuest)
	amount = math.min(amount, gain.unassigned)
	if amount <= 0 then return 0 end
	gain.unassigned = gain.unassigned - amount
	session.mobs = session.mobs - amount
	-- a gain that came entirely from a quest was not a mob
	if gain.kill and gain.unassigned <= 0 then
		session.kills = math.max(0, session.kills - 1)
		gain.kill = false
	end
	if isDungeonQuest then
		-- dungeon quests are counted separately, outside both buckets
		session.dungeonQuests = session.dungeonQuests + amount
		gain.bucket.xp = gain.bucket.xp - amount
	else
		session.quests = session.quests + amount
	end
	return amount
end

function ns.RecordXP()
	local cur, max, level = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
	if lastXP and session then
		local gain
		if level > lastLevel then
			-- level up: end of the previous level + XP of the new one
			gain = (lastMax - lastXP) + cur
		else
			gain = cur - lastXP
		end
		if gain and gain > 0 then
			local bucket = inDungeon() and session.dungeon or session.outside
			session.xp = session.xp + gain
			session.mobs = session.mobs + gain -- by default: mobs and exploration
			session.kills = session.kills + 1
			bucket.xp = bucket.xp + gain
			if run and run.id and not run.ended and inDungeon() then
				run.xp = run.xp + gain
			end
			table.insert(samples, { clock = activeClock, xp = gain })
			lastGain = { t = GetTime(), unassigned = gain, bucket = bucket, kill = true }

			if pendingQuest and GetTime() - pendingQuest.t <= 2 then
				local used = assignToQuest(lastGain, pendingQuest.xp, pendingQuest.dungeon)
				pendingQuest.xp = pendingQuest.xp - used
				if pendingQuest.xp <= 0 then pendingQuest = nil end
			end
		end
	end
	lastXP, lastMax, lastLevel = cur, max, level
end

-- Called when a quest is turned in, before or after the matching XP gain
function ns.RecordQuestXP(xp, isDungeonQuest)
	if not session or not xp or xp <= 0 then return end
	if lastGain and lastGain.unassigned > 0 and GetTime() - lastGain.t <= 2 then
		xp = xp - assignToQuest(lastGain, xp, isDungeonQuest)
	end
	if xp > 0 then
		pendingQuest = { t = GetTime(), xp = xp, dungeon = isDungeonQuest }
	end
end

local function perHour(xp, seconds)
	if not seconds or seconds < 60 or not xp or xp <= 0 then return 0 end
	return xp / seconds * 3600
end

-- Session average (used for the main line and the remaining time)
function ns.GetXPPerHour()
	if not session then return 0 end
	return perHour(session.xp, session.active)
end

-- Rate over the last RECENT_WINDOW seconds of active play
function ns.GetRecentXPPerHour()
	local cutoff = activeClock - ns.RECENT_WINDOW
	while samples[1] and samples[1].clock < cutoff do
		table.remove(samples, 1)
	end
	local total = 0
	for _, s in ipairs(samples) do total = total + s.xp end
	return perHour(total, math.min(ns.RECENT_WINDOW, activeClock))
end

function ns.GetSession()
	return session
end

------------------------------------------------------------------------
-- Mobs left before the next level (session average XP per mob)
------------------------------------------------------------------------
ns.MIN_KILLS = 5 -- below this, the average is meaningless

function ns.GetMobsToLevel(remaining)
	if not session or session.kills < ns.MIN_KILLS or session.mobs <= 0 then return nil end
	local avg = session.mobs / session.kills
	return math.ceil(remaining / avg), avg
end

------------------------------------------------------------------------
-- Time spent per level (active play time, AFK excluded)
------------------------------------------------------------------------
-- LevelPaceCharDB.currentLevel = { level, time, partial }
-- LevelPaceCharDB.levels[level] = { time, partial, date }
-- partial = the level started before the addon was installed
function ns.EnsureLevelTracker()
	local level = UnitLevel("player")
	if not level or level <= 0 then return end
	LevelPaceCharDB.levels = LevelPaceCharDB.levels or {}
	local current = LevelPaceCharDB.currentLevel
	if not current or current.level ~= level then
		LevelPaceCharDB.currentLevel = { level = level, time = 0, partial = UnitXP("player") > 0 }
	end
end

function ns.OnLevelUp(newLevel)
	local current = LevelPaceCharDB.currentLevel
	if current and current.level and newLevel and newLevel > current.level then
		LevelPaceCharDB.levels = LevelPaceCharDB.levels or {}
		LevelPaceCharDB.levels[current.level] = { time = current.time, partial = current.partial, date = time() }
		if ns.db.levelUpMessage then
			local msg = string.format(L.MSG_LEVEL_UP,
				newLevel, current.level, ns.FormatDuration(current.time))
			if current.partial then
				msg = msg .. L.MSG_LEVEL_PARTIAL
			end
			ns.Notify(msg)
		end
	end
	if newLevel then
		LevelPaceCharDB.currentLevel = { level = newLevel, time = 0, partial = false }
	end
end

function ns.GetLevelHistory()
	return LevelPaceCharDB.levels or {}, LevelPaceCharDB.currentLevel
end

------------------------------------------------------------------------
-- End-of-dungeon summary
------------------------------------------------------------------------
local wasInDungeon

local function isGhost()
	local v = UnitIsDeadOrGhost("player")
	if isSecret(v) then return false end
	return v and true or false
end

-- Ends the current run and shows its summary (only once)
function ns.EndDungeonRun()
	if not run or not run.id or run.ended then return end
	run.ended = true
	if run.time < 60 or not ns.db.dungeonSummary then return end
	local rate = run.xp > 0 and ns.FormatNumber(run.xp / run.time * 3600) or "--"
	ns.Notify(string.format(L.MSG_DUNGEON_SUMMARY,
		ns.FormatDuration(run.time), ns.FormatNumber(run.xp), rate))
end

-- Called on zone changes and every 2 s: catches an exit that the
-- loading events did not report.
-- As a ghost outside the dungeon, the "inside" state is kept: the run only
-- ends if the player is resurrected outside (not when coming back to finish it).
-- The exit is only confirmed after EXIT_GRACE seconds outside and alive: a
-- ghost entering the instance portal is resurrected a moment before the
-- zone actually changes, which must not end the run.
local EXIT_GRACE = 8
local outsideSince
function ns.CheckDungeonExit()
	if inDungeon() then
		wasInDungeon, outsideSince = true, nil
		return
	end
	if not wasInDungeon then return end
	if isGhost() then
		outsideSince = nil
		return
	end
	outsideSince = outsideSince or GetTime()
	if GetTime() - outsideSince >= EXIT_GRACE then
		wasInDungeon, outsideSince = false, nil
		ns.EndDungeonRun()
	end
end

function ns.DebugDungeon()
	local inInstance, kind = IsInInstance()
	local _, _, difficultyID, _, _, _, _, instanceID = GetInstanceInfo()
	local function show(v) if isSecret(v) then return "secret" end return tostring(v) end
	ns.Print(string.format(L.DEBUG_STATE,
		show(inInstance), show(kind), show(difficultyID), show(instanceID),
		tostring(inDungeon()), tostring(wasInDungeon), tostring(isGhost())))
	if run and run.id then
		ns.Print(string.format(L.DEBUG_RUN, run.id, ns.FormatDuration(run.time or 0),
			ns.FormatNumber(run.xp or 0), run.ended and L.DEBUG_RUN_ENDED or L.DEBUG_RUN_ONGOING))
	else
		ns.Print(L.DEBUG_NO_RUN)
	end
end

-- System message "X has been reset": game text, in the client's language
local resetPattern
local function isInstanceResetMessage(msg)
	if not msg or isSecret(msg) or not INSTANCE_RESET_SUCCESS then return false end
	if not resetPattern then
		resetPattern = "^" .. INSTANCE_RESET_SUCCESS:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", ".+") .. "$"
	end
	return msg:match(resetPattern) ~= nil
end

------------------------------------------------------------------------
-- XP of completed quests not yet turned in
------------------------------------------------------------------------
local turnedIn = {} -- quests turned in, still briefly present in the quest log
local dungeonQuestCache = {}

local questieDB
function ns.IsDungeonQuest(questID)
	if not questID then return false end
	local cached = dungeonQuestCache[questID]
	if cached ~= nil then return cached end
	local result = false
	if questieDB == nil then
		questieDB = false
		if QuestieLoader and QuestieLoader.ImportModule then
			local ok, mod = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieDB")
			if ok and mod and mod.IsDungeonQuest then questieDB = mod end
		end
	end
	if questieDB then
		local ok1, d = pcall(questieDB.IsDungeonQuest, questID)
		local ok2, r = pcall(questieDB.IsRaidQuest, questID)
		result = (ok1 and d) or (ok2 and r) or false
	end
	if not result and C_QuestLog.GetQuestTagInfo then
		local tag = C_QuestLog.GetQuestTagInfo(questID)
		if tag and (tag.tagID == 81 or tag.tagID == 62) then result = true end
	end
	-- only a positive result is cached: the data may not be loaded yet
	if result then dungeonQuestCache[questID] = true end
	return result
end

local questieXP
local function getQuestieXP(questID)
	if questieXP == nil then
		questieXP = false
		if QuestieLoader and QuestieLoader.ImportModule then
			local ok, mod = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestXP")
			if ok and mod and mod.GetQuestLogRewardXP then
				questieXP = mod
			end
		end
	end
	if not questieXP or not questieXP.db then
		return 0
	end
	local ok, xp = pcall(questieXP.GetQuestLogRewardXP, questieXP, questID)
	return ok and xp or 0
end

local function getRewardXP(questID)
	local xp = GetQuestLogRewardXP and GetQuestLogRewardXP(questID) or 0
	if not xp or xp <= 0 then
		xp = getQuestieXP(questID)
	end
	return xp or 0
end

local function isReady(info, money)
	local id = info.questID
	if C_QuestLog.IsFailed and C_QuestLog.IsFailed(id) then
		return false
	end
	if C_QuestLog.IsComplete(id) then
		return true
	end
	-- delivery quests: no objectives, can be turned in right away
	return C_QuestLog.GetNumQuestObjectives(id) == 0
		and money >= (C_QuestLog.GetRequiredMoney and C_QuestLog.GetRequiredMoney(id) or 0)
		and not info.startEvent
end

-- Returns the total and the list { title, xp } of quests ready to be turned in
function ns.GetCompletedQuestXP()
	local total, list = 0, {}
	if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then
		return total, list
	end
	local money = GetMoney()
	local seen = {}
	for index = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(index)
		if info and not info.isHeader and not info.isHidden and not info.isTask and info.questID then
			seen[info.questID] = true
			ns.IsDungeonQuest(info.questID) -- cached before the turn-in
			if not turnedIn[info.questID] and isReady(info, money) then
				local xp = getRewardXP(info.questID)
				if xp > 0 then
					total = total + xp
					table.insert(list, { title = info.title or string.format(L.QUEST_FALLBACK, info.questID), xp = xp })
				end
			end
		end
	end
	for id in pairs(turnedIn) do
		if not seen[id] then turnedIn[id] = nil end
	end
	table.sort(list, function(a, b) return a.xp > b.xp end)
	return total, list
end

function ns.MarkTurnedIn(questID)
	if questID then turnedIn[questID] = true end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local events = CreateFrame("Frame")
local exitCheck = 0
events:SetScript("OnUpdate", function(_, dt)
	ns.TickTime(dt)
	exitCheck = exitCheck + dt
	if exitCheck >= 2 and ns.db then
		exitCheck = 0
		local hadRun = ns.GetDungeonRun() ~= nil
		ns.CheckDungeonExit()
		-- also (re)starts the run when the instance info was not ready on
		-- loading, or after a group change ended the run while inside
		ns.UpdateDungeonRun()
		if (ns.GetDungeonRun() ~= nil) ~= hadRun and ns.Refresh then ns.Refresh() end
	end
end)
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_XP_UPDATE")
events:RegisterEvent("PLAYER_LEVEL_UP")
events:RegisterEvent("UPDATE_EXHAUSTION")
events:RegisterEvent("PLAYER_UPDATE_RESTING")
events:RegisterEvent("QUEST_LOG_UPDATE")
events:RegisterEvent("QUEST_TURNED_IN")
events:RegisterEvent("PLAYER_MONEY")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("GROUP_LEFT")
events:RegisterEvent("GROUP_JOINED")
events:RegisterEvent("CHAT_MSG_SYSTEM")

local loadedAt = GetTime()
events:SetScript("OnEvent", function(_, event, arg1, arg2)
	if event == "ADDON_LOADED" then
		if arg1 == ADDON then
			LevelPaceDB = LevelPaceDB or {}
			copyDefaults(LevelPaceDB, ns.defaults)
			ns.db = LevelPaceDB
			ns.ApplyLanguage()
			ns.LoadSession()
			if ns.OnLoad then ns.OnLoad() end
		end
		return
	elseif event == "GROUP_LEFT" or event == "GROUP_JOINED" then
		-- on load or after /reload, the game may report an existing group
		if GetTime() - loadedAt > 15 then ns.EndDungeonRun() end
	elseif event == "CHAT_MSG_SYSTEM" then
		if isInstanceResetMessage(arg1) then ns.EndDungeonRun() end
		return
	elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
		ns.CheckDungeonExit()
		ns.UpdateDungeonRun()
		ns.EnsureLevelTracker()
		if event == "PLAYER_ENTERING_WORLD" then
			ns.SyncBaseline()
			loadedAt = GetTime()
		end
	elseif event == "PLAYER_XP_UPDATE" then
		ns.RecordXP()
	elseif event == "PLAYER_LEVEL_UP" then
		ns.OnLevelUp(arg1)
	elseif event == "QUEST_TURNED_IN" then
		ns.MarkTurnedIn(arg1)
		ns.RecordQuestXP(arg2, ns.IsDungeonQuest(arg1))
	end
	if ns.Refresh then ns.Refresh() end
end)

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------
SLASH_LEVELPACE1 = "/lpace"
SLASH_LEVELPACE2 = "/levelpace"
-- language list for the help: "enUS (English), frFR (Français)"
local function languageList()
	local parts = {}
	for _, code in ipairs(ns.GetAvailableLocales()) do
		table.insert(parts, code .. " (" .. ns.GetLocaleName(code) .. ")")
	end
	return table.concat(parts, ", ")
end

SlashCmdList.LEVELPACE = function(msg)
	local cmd, arg = (msg or ""):lower():match("^(%S*)%s*(.-)$")
	local db = ns.db
	if cmd == "unlock" then
		db.locked = false
		ns.Print(L.CMD_UNLOCKED)
	elseif cmd == "lock" then
		db.locked = true
		ns.Print(L.CMD_LOCKED)
	elseif cmd == "reset" then
		db.point, db.relPoint, db.x, db.y = ns.defaults.point, ns.defaults.relPoint, ns.defaults.x, ns.defaults.y
		db.width, db.height = ns.defaults.width, ns.defaults.height
		ns.Print(L.CMD_RESET)
	elseif cmd == "width" and tonumber(arg) then
		db.width = math.max(200, tonumber(arg))
	elseif cmd == "height" and tonumber(arg) then
		db.height = math.max(8, tonumber(arg))
	elseif cmd == "options" or cmd == "config" then
		if ns.OpenOptions then ns.OpenOptions() end
		return
	elseif cmd == "donjon" or cmd == "dungeon" then
		ns.DebugDungeon()
		return
	elseif cmd == "resetxp" then
		ns.ResetRate()
		ns.Print(L.CMD_RESETXP)
	elseif cmd == "blizzard" then
		db.hideBlizzard = not db.hideBlizzard
		ns.Print(db.hideBlizzard and L.CMD_BLIZZARD_HIDDEN or L.CMD_BLIZZARD_SHOWN)
	elseif cmd == "lang" or cmd == "langue" or cmd == "language" then
		local found
		if arg == "auto" then
			found = "auto"
		else
			for _, code in ipairs(ns.GetAvailableLocales()) do
				if code:lower() == arg then found = code end
			end
		end
		if not found then
			ns.Print(string.format(L.CMD_LANG_UNKNOWN, languageList() .. ", auto"))
			return
		end
		db.language = found
		ns.ApplyLanguage()
		ns.Print(string.format(L.CMD_LANG_SET, ns.GetLocaleName(ns.activeLocale)))
	else
		ns.Print(L.CMD_HELP_TITLE)
		print(L.CMD_HELP_OPTIONS)
		print(L.CMD_HELP_MOVE)
		print(L.CMD_HELP_SIZE)
		print(L.CMD_HELP_RESET)
		print(L.CMD_HELP_RESETXP)
		print(L.CMD_HELP_BLIZZARD)
		print(L.CMD_HELP_DUNGEON)
		print(string.format(L.CMD_HELP_LANG, languageList()))
		return
	end
	if ns.ApplyLayout then ns.ApplyLayout() end
	if ns.Refresh then ns.Refresh() end
	if ns.RefreshOptions then ns.RefreshOptions() end
end
