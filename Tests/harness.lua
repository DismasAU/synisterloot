-- Headless simulation of several WoW clients sharing one addon-message network.
-- This is NOT the game client: it checks logic and catches Lua errors, nothing more.
-- Requires Lua 5.1 (setfenv). Run from the addon folder:  lua Tests/run.lua
local H = {}

H.clock = 1000
H.timers = {}
H.clients = {}
H.chat = {}
H.errors = {}
H.guild = {}        -- [fullName] = rankIndex
H.raid = {}         -- ordered list of full names; [1] is the leader
H.masterLooter = nil
H.lockdown = false
H.items = {
    [1001] = { name = "Dreadguard Pauldrons", quality = 4, equipLoc = "INVTYPE_SHOULDER", classID = 4, subclassID = 4 },
    [1002] = { name = "Sword of the Fallen King", quality = 4, equipLoc = "INVTYPE_WEAPON", classID = 2, subclassID = 7 },
    [1003] = { name = "Reins of the Test Drake", quality = 4, equipLoc = "", classID = 15, subclassID = 5 },
    [12640] = { name = "Lionheart Helm", quality = 4, equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 4 },
}

local function link(id) return "|cffa335ee|Hitem:" .. id .. "::::::::60:::::|h[" .. H.items[id].name .. "]|h|r" end
H.link = link

----------------------------------------------------------------------
-- Frames
----------------------------------------------------------------------
local noop = function() end
local Methods = {}
function Methods:SetScript(name, fn) self.__scripts[name] = fn end
function Methods:GetScript(name) return self.__scripts[name] end
function Methods:RegisterEvent(event) self.__client.events[event] = self.__client.events[event] or {}; self.__client.events[event][self] = true end
function Methods:SetText(text)
    self.__text = tostring(text or "")
    if self.__scripts.OnTextChanged then self.__scripts.OnTextChanged(self) end
end
function Methods:GetText() return self.__text or "" end
function Methods:SetChecked(v) self.__checked = v and true or false end
function Methods:GetChecked() return self.__checked or false end
function Methods:Show() self.__shown = true; if self.__scripts.OnShow then self.__scripts.OnShow(self) end end
function Methods:Hide() self.__shown = false end
function Methods:IsShown() return self.__shown ~= false end
function Methods:Enable() self.__enabled = true end
function Methods:Disable() self.__enabled = false end
function Methods:IsEnabled() return self.__enabled ~= false end
function Methods:Click() if self.__enabled ~= false and self.__scripts.OnClick then self.__scripts.OnClick(self) end end
function Methods:AddLine(text) self.__lines[#self.__lines + 1] = text end

local function newFrame(client, kind, name)
    local f = { __scripts = {}, __lines = {}, __client = client, __kind = kind }
    setmetatable(f, { __index = function(_, key)
        if Methods[key] then return Methods[key] end
        if type(key) == "string" and key:match("^%u") then return noop end -- any other widget method
        return nil
    end })
    f.CreateFontString = function() return newFrame(client, "FontString") end
    f.CreateTexture = function() return newFrame(client, "Texture") end
    if name then client.env[name] = f end
    client.frames[#client.frames + 1] = f
    return f
end

----------------------------------------------------------------------
-- Time
----------------------------------------------------------------------
function H.advance(seconds)
    local target = H.clock + seconds
    while H.clock < target do
        H.clock = math.min(target, H.clock + 0.1)
        local due = {}
        for i = #H.timers, 1, -1 do
            local t = H.timers[i]
            if t.at <= H.clock then
                due[#due + 1] = t
                if t.period then t.at = t.at + t.period else table.remove(H.timers, i) end
            end
        end
        table.sort(due, function(a, b) return a.seq < b.seq end)
        for _, t in ipairs(due) do t.fn() end
    end
end

local timerSeq = 0
local function schedule(delay, fn, period)
    timerSeq = timerSeq + 1
    H.timers[#H.timers + 1] = { at = H.clock + delay, fn = fn, period = period, seq = timerSeq }
end

----------------------------------------------------------------------
-- Network
----------------------------------------------------------------------
local function inRaid(name)
    for i, n in ipairs(H.raid) do if n == name then return i end end
    return nil
end

local function deliver(from, text, channel, target)
    if H.lockdown then return 3 end
    local sender = from.name .. "-TestRealm"
    for _, client in ipairs(H.clients) do
        local gets = false
        if channel == "RAID" or channel == "PARTY" then
            gets = inRaid(from.name) and inRaid(client.name) and true or false
        elseif channel == "GUILD" then
            gets = H.guild[from.name] ~= nil and H.guild[client.name] ~= nil
        elseif channel == "WHISPER" then
            gets = client.name == target
        end
        if gets and client.online then
            H.sent = (H.sent or 0) + 1
            client.fire("CHAT_MSG_ADDON", "SynLoot", text, channel, sender)
        end
    end
    return 0
end

----------------------------------------------------------------------
-- Clients
----------------------------------------------------------------------
local function tocFiles()
    local files = {}
    for line in io.lines("SynisterLoot.toc") do
        line = line:gsub("\r", "")
        if line ~= "" and not line:match("^#") then files[#files + 1] = (line:gsub("\\", "/")) end
    end
    return files
end

function H.newClient(name, class, saved)
    local first, last = name:match("^(%S+)%s*(.*)$")
    local client = { name = name, class = class, events = {}, frames = {}, output = {}, online = true,
        loot = {}, lootOpen = false, autoConfirm = true, popups = {} }
    local env = setmetatable({}, { __index = _G })
    client.env = env
    env._G = env
    env.SynisterLootDB = saved

    env.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        client.output[#client.output + 1] = table.concat(parts, " ")
    end
    env.geterrorhandler = function()
        return function(err) H.errors[#H.errors + 1] = name .. ": " .. tostring(err) end
    end
    env.time = function() return math.floor(1700000000 + H.clock) end
    env.date = os.date
    env.GetTime = function() return H.clock end
    env.GetBuildInfo = function() return "1.60.1", "60000", "Dec 1 2026", 16001 end
    env.CreateFrame = function(kind, frameName) return newFrame(client, kind, frameName) end
    env.UIParent = newFrame(client, "Frame")
    env.GameTooltip = newFrame(client, "GameTooltip")
    env.UISpecialFrames = {}
    env.tinsert = table.insert
    env.SlashCmdList = {}
    env.RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 }, MAGE = { r = 0.25, g = 0.78, b = 0.92 },
        PALADIN = { r = 0.96, g = 0.55, b = 0.73 } }
    env.LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior", MAGE = "Mage", PALADIN = "Paladin" }
    env.ITEM_CLASSES_ALLOWED = "Classes: %s"
    env.YES, env.NO = "Yes", "No"
    env.Enum = { LootMethod = { Masterlooter = 2 }, SendAddonMessageResult = { Success = 0, AddOnMessageLockdown = 3 },
        TooltipDataType = { Item = 0 } }
    env.C_Timer = {
        After = function(delay, fn) schedule(delay, fn) end,
        NewTicker = function(period, fn) schedule(period, fn, period) end,
    }
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return 0 end,
        SendAddonMessage = function(prefix, text, channel, target)
            assert(prefix == "SynLoot" and #text <= 255, "addon frame too long: " .. #text)
            return deliver(client, text, channel, target)
        end,
        SendChatMessage = function(text, channel) H.chat[#H.chat + 1] = { from = name, text = text, channel = channel } end,
    }
    env.StaticPopupDialogs = {}
    env.StaticPopup_Show = function(which, text, _, data)
        client.popups[#client.popups + 1] = text
        local dialog = env.StaticPopupDialogs[which]
        if client.autoConfirm then dialog.OnAccept(nil, data) else dialog.OnCancel(nil, data) end
    end
    env.TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) client.tooltipHook = fn end }
    env.C_TooltipInfo = { GetItemByID = function(id)
        local item = H.items[id]
        local lines = { { leftText = item and item.name or "?" }, { leftText = "Binds when picked up" } }
        if item and item.classes then lines[#lines + 1] = { leftText = "Classes: " .. item.classes } end
        return { lines = lines }
    end }

    -- units
    local function unitName(unit)
        if unit == "player" then return name end
        local i = tonumber(unit:match("^raid(%d+)$"))
        return i and H.raid[i] or nil
    end
    env.UnitName = function(unit)
        local full = unitName(unit)
        if not full then return nil end
        local a, b = full:match("^(%S+)%s*(.*)$")
        return a, b ~= "" and b or nil
    end
    env.UnitClass = function(unit)
        local full = unitName(unit)
        for _, c in ipairs(H.clients) do if c.name == full then return c.class, c.class end end
        return nil, H.classes and H.classes[full] or nil
    end
    env.UnitExists = function(unit) return unitName(unit) ~= nil end
    env.UnitIsGroupLeader = function(unit) return unitName(unit) == H.raid[1] end
    env.UnitIsConnected = function() return true end
    env.IsInRaid = function() return inRaid(name) ~= nil end
    env.IsInGroup = function() return inRaid(name) ~= nil end
    env.GetNumGroupMembers = function() return inRaid(name) and #H.raid or 0 end
    env.GetRaidRosterInfo = function(i)
        local full = H.raid[i]
        if not full then return nil end
        return full, i == 1 and 2 or 0, 1, 60, "", "", "", true, false, nil, full == H.masterLooter
    end
    env.C_PartyInfo = { GetLootMethod = function()
        if not H.masterLooter then return 0 end
        return 2, nil, inRaid(H.masterLooter)
    end }

    -- guild
    env.IsInGuild = function() return H.guild[name] ~= nil end
    env.IsGuildLeader = function() return H.guild[name] == 0 end
    env.GetGuildInfo = function() if H.guild[name] then return "Synister", "Rank", H.guild[name] end end
    env.GetNumGuildMembers = function() local n = 0; for _ in pairs(H.guild) do n = n + 1 end; return n end
    env.GetGuildRosterInfo = function(i)
        local names = {}
        for n in pairs(H.guild) do names[#names + 1] = n end
        table.sort(names)
        local n = names[i]
        if n then return n .. "-TestRealm", "Rank", H.guild[n] end
    end
    env.C_GuildInfo = { GuildRoster = noop }

    -- items and loot
    env.GetItemInfo = function(id)
        local item = H.items[tonumber(id)]
        if item then return item.name, link(tonumber(id)), item.quality end
    end
    env.GetItemInfoInstant = function(id)
        local item = H.items[tonumber(id)]
        if item then return tonumber(id), "", "", item.equipLoc, 134400, item.classID, item.subclassID end
    end
    env.GetNumLootItems = function() return #client.loot end
    env.GetLootSlotLink = function(slot) return client.loot[slot] and link(client.loot[slot]) end
    env.GetLootSlotInfo = function(slot)
        local id = client.loot[slot]
        if id then return 134400, H.items[id].name, 1, nil, H.items[id].quality end
    end
    env.GetMasterLootCandidate = function(_, index)
        local full = H.raid[index]
        if not full then return nil end
        local a, b = full:match("^(%S+)%s*(.*)$")
        return a, b ~= "" and b or nil
    end
    env.GiveMasterLoot = function(slot, index)
        client.given = { item = client.loot[slot], to = H.raid[index] }
        if client.transferFails then return end
        table.remove(client.loot, slot)
        schedule(0.2, function() client.fire("LOOT_SLOT_CLEARED", slot) end)
    end

    function client.fire(event, ...)
        local frames = client.events[event]
        if not frames then return end
        for frame in pairs(frames) do
            local handler = frame.__scripts.OnEvent
            if handler then handler(frame, event, ...) end
        end
    end

    function client.openLoot(ids)
        client.loot = ids
        client.lootOpen = true
        client.fire("LOOT_OPENED")
    end

    local ns = {}
    client.SL = ns
    for _, file in ipairs(tocFiles()) do
        local chunk = assert(loadfile(file))
        setfenv(chunk, env)
        chunk("SynisterLoot", ns)
    end
    H.clients[#H.clients + 1] = client
    client.fire("ADDON_LOADED", "SynisterLoot")
    client.fire("PLAYER_LOGIN")
    return client
end

function H.rosterChanged()
    for _, c in ipairs(H.clients) do
        c.fire("GROUP_ROSTER_UPDATE")
        c.fire("GUILD_ROSTER_UPDATE")
    end
end

return H
