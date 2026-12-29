-- Guild rules and prices, shared between officers over the GUILD addon channel.
--
-- Every synced setting carries the server time it was last changed. An officer who
-- changes one broadcasts "CFG~key=value=time;...". A client takes an entry when it
-- comes from an officer and is newer than its own, so the newest change wins, one
-- setting at a time. HELLO carries a digest of the settings; an officer who sees a
-- different digest sends everything it holds, and an officer who is shown an older
-- value answers with its newer one.
--
-- officerRank decides whom a client trusts, so only the guild master's value is shared.
-- testMode and bisPhase stay on the computer they were set on.
local _, SL = ...
local Config = SL:NewModule("Config")

-- kind ("n" number, "b" on/off), minimum, maximum, whole numbers only
local RULES = {
    baseGP = { "n", 1, 1000000, true }, msMult = { "n", 0, 10 }, osMult = { "n", 0, 10 },
    bidDuration = { "n", 5, 600, true }, officerRank = { "n", 0, 9, true }, decayPercent = { "n", 0, 100 },
    standbyPercent = { "n", 0, 100 }, cpMinBid = { "n", 0, 1000000, true }, cpIncrement = { "n", 1, 1000000, true },
    epAttendance = { "n", 0, 1000000, true }, epBoss = { "n", 0, 1000000, true },
    epWipe = { "n", 0, 1000000, true }, epStandby = { "n", 0, 1000000, true }, cpBoss = { "n", 0, 1000000, true },
    minQuality = { "n", 0, 5, true },
    closeEarly = { "b" }, announce = { "b" }, strictEligibility = { "b" }, bossPrompt = { "b" }, decayGP = { "b" }, standbyWhisper = { "b" }, epgpWhisper = { "b" },
    sessionPrompt = { "b" },
}
local PRICE = { "n", 0, 1000000, true }
local LINK = { "s" } -- "l:<alt>" = the main whose points the alt shares
Config.RULES = RULES

local MAX_SKEW = 3600      -- refuse changes stamped further ahead than this
local FULL_INTERVAL = 30   -- seconds between two complete pushes from this client

local pending = {}         -- [key] = true: waiting to be broadcast
local flushQueued = false
local fullQueued, fullCancelled, lastFull = false, false, -1000
local answered = {}        -- [sender] = digest we last answered

local function now()
    return (GetServerTime and GetServerTime()) or time()
end

local function meta()
    local db = SL.db
    db.settingsMeta = db.settingsMeta or {}
    return db.settingsMeta
end

-- "p:INVTYPE_HEAD" is a slot price, "i:1234" one item's price, anything else a rule.
local function split(key)
    local kind, rest = tostring(key):match("^([pil]):(.+)$")
    if kind == "i" then rest = tonumber(rest) end
    return kind, rest
end

local function ruleFor(key)
    local kind, rest = split(key)
    if kind == "p" then return SL.Items.SLOT_PRICES[rest] and PRICE or nil end
    if kind == "i" then return rest and rest > 0 and rest == math.floor(rest) and PRICE or nil end
    if kind == "l" then return SL.CleanName(rest) == rest and LINK or nil end
    return RULES[key]
end

function Config:Get(key)
    local kind, rest = split(key)
    if kind == "p" then return SL.settings.prices[rest] end
    if kind == "i" then return SL.settings.itemPrices[rest] end
    if kind == "l" then return SL.db.links and SL.db.links[rest] end
    return SL.settings[key]
end

local function write(key, value)
    local kind, rest = split(key)
    if kind == "p" then
        SL.settings.prices[rest] = value
    elseif kind == "i" then
        SL.settings.itemPrices[rest] = value
    elseif kind == "l" then
        SL.db.links = SL.db.links or {}
        SL.db.links[rest] = value
    else
        SL.settings[key] = value
    end
end

-- Is this value allowed for this setting? A price may be nil, which clears the override.
function Config:Valid(key, value)
    local rule = ruleFor(key)
    if not rule then return false, "Unknown setting." end
    if rule[1] == "b" then
        if type(value) == "boolean" then return true end
        return false, key .. " needs on or off."
    end
    if rule == LINK then
        local _, alt = split(key)
        if value == nil or (type(value) == "string" and SL.CleanName(value) == value and value ~= alt) then return true end
        return false, "That is not a character name."
    end
    if value == nil then
        if rule == PRICE then return true end
        return false, key .. " needs a number."
    end
    if type(value) ~= "number" or value ~= value or value < rule[2] or value > rule[3]
        or (rule[4] and value ~= math.floor(value)) then
        return false, string.format("%s needs a %s from %s to %s.", key, rule[4] and "whole number" or "number",
            tostring(rule[2]), tostring(rule[3]))
    end
    return true
end

local function encode(value)
    if value == nil then return "" end
    if value == true then return "T" end
    if value == false then return "F" end
    return tostring(value)
end

local function decode(key, text)
    local rule = ruleFor(key)
    if not rule then return nil, false end
    if rule[1] == "b" then
        if text == "T" then return true, true end
        if text == "F" then return false, true end
        return nil, false
    end
    if rule == LINK then
        if text == "" then return nil, true end
        return text, true
    end
    if text == "" then return nil, rule == PRICE end
    local n = tonumber(text)
    return n, n ~= nil
end

local function send(keys)
    local stamps = meta()
    local list = {}
    for key in pairs(keys) do
        local t = stamps[key]
        if t then list[#list + 1] = key .. "=" .. encode(Config:Get(key)) .. "=" .. t end
    end
    if #list == 0 then return end
    table.sort(list)
    SL.Comms:Send("GUILD", nil, "CFG", table.concat(list, ";"))
end

local function flush()
    flushQueued = false
    local keys = pending
    pending = {}
    if SL.Guild:CanWrite() then send(keys) end
end

local function queue(key)
    pending[key] = true
    if not flushQueued then
        flushQueued = true
        SL.After(1, flush)
    end
end

-- Values an officer changed before settings were shared have no time yet. Give them the
-- oldest possible one, so they are offered to the guild but lose to any deliberate change.
local function adopt()
    if not SL.Guild:CanWrite() then return end
    local stamps = meta()
    local master = SL.Guild:IsMaster(SL.me)
    for key in pairs(RULES) do
        if not stamps[key] and SL.settings[key] ~= SL.DB.DEFAULTS[key] and (key ~= "officerRank" or master) then
            stamps[key] = 1
        end
    end
    for slot in pairs(SL.settings.prices) do
        if not stamps["p:" .. slot] and SL.Items.SLOT_PRICES[slot] then stamps["p:" .. slot] = 1 end
    end
    for itemID in pairs(SL.settings.itemPrices) do
        if not stamps["i:" .. itemID] then stamps["i:" .. itemID] = 1 end
    end
end

-- Change a setting. Returns true, or false and the reason.
function Config:Set(key, value)
    local ok, err = self:Valid(key, value)
    if not ok then return false, err end
    local share = true
    if key == "officerRank" then
        -- Anyone may set whom their own client trusts; only the guild master's choice is shared.
        share = SL.Guild:IsMaster(SL.me)
    elseif not SL.Guild:CanWrite() then
        return false, "Only officers can change guild rules."
    end
    if self:Get(key) == value then return true end
    write(key, value)
    if share then
        local stamps = meta()
        stamps[key] = math.max(now(), (stamps[key] or 0) + 1)
        queue(key)
    end
    SL:Fire("STANDINGS")
    return true
end

-- A short fingerprint of every shared setting this client holds.
function Config:Digest()
    adopt()
    local sum, count = 0, 0
    for key, t in pairs(meta()) do
        local text = key .. "=" .. encode(self:Get(key)) .. "=" .. t
        local h = 7
        for i = 1, #text do h = (h * 31 + text:byte(i)) % 1000003 end
        sum = (sum + h) % 2147483647
        count = count + 1
    end
    return count .. "." .. sum
end

local function pushAll()
    fullQueued = false
    if fullCancelled or not SL.Guild:CanWrite() then return end
    if GetTime() - lastFull < FULL_INTERVAL then return end
    lastFull = GetTime()
    adopt()
    send(meta())
end

-- Called for every HELLO. An officer whose settings differ from the sender's offers its own.
function Config:PeerDigest(sender, digest)
    if not digest or digest == "" or sender == SL.me then return end
    if not SL.Guild:CanWrite() then return end
    if digest == self:Digest() then
        answered[sender] = nil
        return
    end
    -- Same difference as a moment ago: this peer holds something we cannot replace. Stay quiet
    -- for a while instead of answering every HELLO.
    local last = answered[sender]
    if last and last.digest == digest and GetTime() - last.at < 600 then return end
    answered[sender] = { digest = digest, at = GetTime() }
    if not fullQueued then
        fullQueued, fullCancelled = true, false
        SL.After(1 + math.random() * 3, pushAll)
    end
end

local function onCfg(fields, sender)
    if sender == SL.me then return end
    if not SL.Guild:IsOfficer(sender) then
        SL.Debug("config: ignored settings from non-officer", sender)
        return
    end
    local stamps = meta()
    local limit = now() + MAX_SKEW
    local fromMaster = SL.Guild:IsMaster(sender)
    local changed, stale, count = 0, false, 0
    for _, entry in ipairs(SL.Split(fields[1] or "", ";")) do
        local key, text, stamp = entry:match("^([^=]+)=([^=]*)=(%d+)$")
        local t = tonumber(stamp)
        if key and t and t <= limit and (key ~= "officerRank" or fromMaster) then
            local value, ok = decode(key, text)
            if ok and Config:Valid(key, value) then
                count = count + 1
                local mine = stamps[key] or 0
                if t > mine or (t == mine and text > encode(Config:Get(key))) then
                    write(key, value)
                    stamps[key] = t
                    changed = changed + 1
                elseif t < mine then
                    stale = true
                    if SL.Guild:CanWrite() then queue(key) end
                end
            end
        end
    end
    -- Somebody else just sent at least what we hold: our own complete push is not needed.
    local held = 0
    for _ in pairs(stamps) do held = held + 1 end
    if not stale and count >= held then fullCancelled = true end
    if changed > 0 then
        SL.Debug("config:", changed, "settings updated by", sender)
        SL:Fire("STANDINGS")
        SL:Fire("SETTINGS", sender, changed)
    end
end

-- Every shared setting this client holds, as "key=value=time" (for a backup).
function Config:Export()
    adopt()
    local list = {}
    for key, t in pairs(meta()) do list[#list + 1] = key .. "=" .. encode(self:Get(key)) .. "=" .. t end
    table.sort(list)
    return list
end

-- Take one exported entry from a backup the officer chose to restore. The newest change
-- still wins. Returns true when it changed something.
function Config:Import(entry)
    local key, text, stamp = tostring(entry):match("^([^=]+)=([^=]*)=(%d+)$")
    local t = tonumber(stamp)
    if not key or not t or t > now() + MAX_SKEW then return false end
    local value, ok = decode(key, text)
    if not ok or not self:Valid(key, value) then return false end
    local stamps = meta()
    local mine = stamps[key] or 0
    if not (t > mine or (t == mine and text > encode(self:Get(key)))) then return false end
    write(key, value)
    stamps[key] = t
    queue(key)
    return true
end

function Config:OnInit()
    SL.Comms:Register("CFG", onCfg, true)
end
