-- Synister Loot: namespace, utilities, event bus and module lifecycle.
local ADDON, SL = ...
SynisterLoot = SL

SL.addonName = ADDON
SL.title = "Synister Loot"
SL.version = "0.10.0"
SL.PROTOCOL = 1
SL.PREFIX = "SynLoot"

local interface = GetBuildInfo and select(4, GetBuildInfo())
-- WoW Forever (Camelot) reports interface 16001; character names carry a surname there.
SL.isForever = type(interface) == "number" and interface < 20000

----------------------------------------------------------------------
-- Output
----------------------------------------------------------------------
function SL.Print(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    print("|cffe0be78Synister Loot:|r " .. table.concat(parts, " "))
end

function SL.Debug(...)
    if SL.debug then SL.Print("|cff888888[debug]|r", ...) end
end

----------------------------------------------------------------------
-- Value helpers
----------------------------------------------------------------------
-- The Forever client can hand addons "secret" values that must not be inspected.
function SL.IsSecret(...)
    if not issecretvalue then return false end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end
    return false
end

function SL.Round(n) return math.floor(n + 0.5) end

function SL.FormatPR(pr) return string.format("%.3f", pr or 0) end

function SL.FormatInt(n)
    local s = string.format("%d", SL.Round(n or 0))
    local sign, digits = s:match("^(-?)(%d+)$")
    digits = digits:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
    return sign .. digits
end

-- Free text that travels in addon messages: no separators, control characters or escapes.
function SL.Clean(text, max)
    text = tostring(text or ""):gsub("[%c~|]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if max and #text > max then text = text:sub(1, max) end
    return text
end

-- Names are also used inside delta lists, so the list punctuation is excluded too.
function SL.CleanName(name)
    if type(name) ~= "string" then return nil end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" or #name > 64 or name:find("[%c~|;:/,=]") then return nil end
    return name
end

function SL.Split(s, sep)
    local out, start = {}, 1
    while true do
        local i = s:find(sep, start, true)
        if not i then
            out[#out + 1] = s:sub(start)
            break
        end
        out[#out + 1] = s:sub(start, i - 1)
        start = i + #sep
    end
    return out
end

----------------------------------------------------------------------
-- Character names
----------------------------------------------------------------------
function SL.JoinName(name, second)
    if type(name) ~= "string" or name == "" then return nil end
    if SL.isForever and type(second) == "string" and second ~= ""
        and not name:find(" ", 1, true) and not second:find(" ", 1, true) then
        return name .. " " .. second
    end
    return name
end

function SL.UnitFullName(unit)
    local name, second = UnitName(unit)
    if SL.IsSecret(name, second) then return nil end
    return SL.JoinName(name, second)
end

function SL.StripRealm(s)
    if type(s) ~= "string" then return s end
    return s:match("^%s*([^%-]-)%s*%-") or s
end

function SL.NameKey(s)
    if type(s) ~= "string" then return nil end
    return SL.StripRealm(s):lower()
end

local function firstToken(s) return s:match("^(%S+)") or s end

-- Finds the one name in `names` (a map keyed by name) that a chat sender refers to.
-- Exact match first; otherwise a first-name match, but only when it is unambiguous.
function SL.MatchName(raw, names)
    local key = SL.NameKey(raw)
    if not key or key == "" then return nil end
    local hit, count = nil, 0
    for name in pairs(names) do
        local other = name:lower()
        if other == key then return name end
        local bareA, bareB = not key:find(" ", 1, true), not other:find(" ", 1, true)
        if bareA ~= bareB and firstToken(key) == firstToken(other) then
            hit, count = name, count + 1
        end
    end
    if count == 1 then return hit end
    return nil
end

-- Turns the sender string of an addon message into the name we know that character by.
function SL.Resolve(raw)
    if type(raw) ~= "string" or raw == "" then return nil end
    local group = SL.Group and SL.Group.members
    local found = group and SL.MatchName(raw, group)
    if found then return found end
    local guild = SL.Guild and SL.Guild.ranks
    found = guild and SL.MatchName(raw, guild)
    if found then return found end
    return SL.StripRealm(raw)
end

function SL.ClassColor(classFile, text)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if not c then return text end
    return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, text)
end

----------------------------------------------------------------------
-- Internal message bus (UI refreshes and module notifications)
----------------------------------------------------------------------
local listeners = {}
function SL:Listen(topic, fn)
    listeners[topic] = listeners[topic] or {}
    table.insert(listeners[topic], fn)
end

function SL:Fire(topic, ...)
    local list = listeners[topic]
    if not list then return end
    for _, fn in ipairs(list) do
        local ok, err = pcall(fn, ...)
        if not ok then SL.ReportError(err) end
    end
end

function SL.ReportError(err)
    local handler = geterrorhandler and geterrorhandler()
    if handler then handler(err) else print("Synister Loot error: " .. tostring(err)) end
end

----------------------------------------------------------------------
-- Game events
----------------------------------------------------------------------
local frame = CreateFrame("Frame")
local handlers = {}
SL.eventFrame = frame

function SL:On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        -- Registering an event this client does not have raises an error; ignore those.
        local ok = pcall(frame.RegisterEvent, frame, event)
        if not ok then SL.Debug("event not available:", event) end
    end
    table.insert(handlers[event], fn)
end

frame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for _, fn in ipairs(list) do
        local ok, err = pcall(fn, ...)
        if not ok then SL.ReportError(err) end
    end
end)

function SL.After(delay, fn)
    if C_Timer and C_Timer.After then C_Timer.After(delay, fn) else fn() end
end

----------------------------------------------------------------------
-- Modules
----------------------------------------------------------------------
local modules = {}
function SL:NewModule(name)
    local module = {}
    SL[name] = module
    modules[#modules + 1] = module
    return module
end

local function each(method)
    for _, module in ipairs(modules) do
        if module[method] then
            local ok, err = pcall(module[method], module)
            if not ok then SL.ReportError(err) end
        end
    end
end

SL:On("ADDON_LOADED", function(name)
    if name ~= ADDON or SL.loaded then return end
    SL.loaded = true
    SL.DB.Init()
    each("OnInit")
end)

SL:On("PLAYER_LOGIN", function()
    SL.me = SL.UnitFullName("player") or UnitName("player")
    SL.myClass = select(2, UnitClass("player"))
    SL.DB.SelectForPlayer()
    each("OnLogin")
    SL.ready = true
end)
