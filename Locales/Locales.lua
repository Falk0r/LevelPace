-- LevelPace: language handling
--
-- Each language file declares its strings with ns.RegisterLocale(code, table).
-- enUS is the reference language: any key missing from another language
-- is looked up there, and the key itself is shown as a last resort.
--
-- The code uses ns.L.KEY, which always points to the active language.
-- The language follows the client's (GetLocale()), unless the user forces
-- one (options panel or /lpace lang <code>), saved in
-- LevelPaceDB.language ("auto" = client language).
--
-- Adding a language: create Locales/xxXX.lua based on enUS.lua,
-- then add it to the .toc after enUS.lua.
local _, ns = ...

local BASE = "enUS"
local locales = {}
local active = {}

ns.L = setmetatable({}, {
	__index = function(_, key)
		local value = active[key]
		if value == nil and locales[BASE] then value = locales[BASE][key] end
		if value == nil then value = key end
		return value
	end,
	__newindex = function() error("LevelPace: ns.L est en lecture seule") end,
})

function ns.RegisterLocale(code, strings)
	locales[code] = strings
	-- the client's language becomes active as soon as its file is loaded
	if code == GetLocale() or (code == BASE and next(active) == nil) then
		active = strings
		ns.activeLocale = code
	end
end

-- Activates a language. Returns false if it does not exist.
-- code = nil: client language (or enUS if it is not translated).
function ns.SetLocale(code)
	code = code or GetLocale()
	if not locales[code] then
		if code ~= GetLocale() then return false end
		code = BASE
	end
	active = locales[code]
	ns.activeLocale = code
	return true
end

-- Name of the language in its own language (LANG_NAME key), for menus
function ns.GetLocaleName(code)
	local strings = locales[code]
	return strings and strings.LANG_NAME or code
end

function ns.GetAvailableLocales()
	local list = {}
	for code in pairs(locales) do table.insert(list, code) end
	table.sort(list)
	return list
end
