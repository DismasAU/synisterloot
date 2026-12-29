-- Raid tracking: an officer starts a raid, and from then on every boss kill awards EP to
-- the group without anyone handing it out by hand.
--
-- Only the client that started the raid awards, so two officers cannot both pay out the
-- same kill. Starting and ending are announced to the group ("RAID~START" / "RAID~END") so
-- another officer's Start button knows somebody is already tracking.
local _, SL = ...
local Raid = SL:NewModule("Raid")

local STALE = 12 * 3600   -- a raid left running this long is closed at the next login
local REPEAT = 120        -- ignore the same boss reported twice within this many seconds

Raid.other = nil          -- another officer currently tracking this group

local function say(text)
    local channel = SL.Group:Channel()
    if not channel or not SL.settings.announce then
        SL.Print(text)
        return
    end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    local ok = pcall(send, "[Synister Loot] " .. text, channel)
    if not ok then SL.Print(text) end
end

-- The raid this client is tracking, or nil.
function Raid:Active()
    local r = SL.db and SL.db.raid
    if type(r) == "table" and r.active then return r end
    return nil
end

----------------------------------------------------------------------
-- Standby: guild members outside the raid group who still earn a share of raid EP.
----------------------------------------------------------------------
local function standbyStore()
    SL.db.standby = SL.db.standby or {}
    return SL.db.standby
end

-- Everyone on the list, sorted.
function Raid:Standby()
    local list = {}
    for name in pairs(standbyStore()) do list[#list + 1] = name end
    table.sort(list)
    return list
end

-- Add someone, or take them off if they are already on. Returns ok, message.
function Raid:ToggleStandby(raw)
    if not SL.Guild:CanWrite() then return false, "Only officers can change the standby list." end
    local typed = SL.CleanName(raw)
    if not typed then return false, "Enter a character name." end
    local store = standbyStore()
    local name = SL.MatchName(typed, store) or SL.MatchName(typed, SL.Guild.ranks)
        or SL.MatchName(typed, SL.db.members)
    if not name then return false, "No guild member is called " .. typed .. "." end
    if store[name] then
        store[name] = nil
        SL:Fire("RAID")
        return true, name .. " is off standby."
    end
    store[name] = time()
    SL:Fire("RAID")
    return true, name .. " is on standby."
end

function Raid:ClearStandby()
    if not SL.Guild:CanWrite() then return false, "Only officers can change the standby list." end
    SL.db.standby = {}
    SL:Fire("RAID")
    return true, "Standby list cleared."
end

local function whisper(target, text)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send then pcall(send, "[Synister Loot] " .. text, "WHISPER", nil, target) end
end

-- A guild member whispers "epgp" to any officer running the addon and is whispered
-- their own figures back. An alt is answered with its main's figures.
local lastPoints = {}
function Raid:OnPointsWhisper(text, rawSender)
    if SL.IsSecret(text, rawSender) or type(text) ~= "string" or type(rawSender) ~= "string" then return end
    local word = text:lower():gsub("^[%s!]+", ""):gsub("%s+$", "")
    if word ~= "epgp" then return end
    if not SL.Guild:CanWrite() or not SL.settings.epgpWhisper then return end
    local now = GetTime()
    if lastPoints[rawSender] and now - lastPoints[rawSender] < 5 then return end
    lastPoints[rawSender] = now
    local name = SL.Resolve(rawSender) or SL.StripRealm(rawSender)
    name = name and (SL.MatchName(name, SL.Guild.ranks) or SL.MatchName(name, SL.db.members)
        or SL.MatchName(name, SL.db.links))
    if not name then return whisper(rawSender, "Only guild members have EPGP standings.") end
    local ep, total, pr = SL.epgp:Get(name)
    local main = SL.epgp:Main(name)
    whisper(rawSender, ("%sEP %d, GP %d, PR %.3f"):format(
        main ~= name and (main .. ": ") or "", ep, total, pr))
end

-- A guild member whispers "standby" (or "standby off") to the officer tracking the raid.
function Raid:OnWhisper(text, rawSender)
    if SL.IsSecret(text, rawSender) or type(text) ~= "string" or type(rawSender) ~= "string" then return end
    local word = text:lower():gsub("^[%s!]+", ""):gsub("%s+$", ""):gsub("%s+", " ")
    local leaving
    if word == "standby" then
        leaving = false
    elseif word == "standby off" then
        leaving = true
    else
        return
    end
    -- Only the officer who is tracking answers; everyone else stays silent.
    if not self:Active() or not SL.Guild:CanWrite() then return end
    if not SL.settings.standbyWhisper then
        return whisper(rawSender, "Standby by whisper is turned off. Ask an officer to add you.")
    end
    local name = SL.Resolve(rawSender) or SL.StripRealm(rawSender)
    name = name and SL.MatchName(name, SL.Guild.ranks)
    if not name then return whisper(rawSender, "Only guild members can join standby.") end
    local store = standbyStore()
    if leaving then
        if not store[name] then return whisper(rawSender, "You are not on standby.") end
        store[name] = nil
        whisper(rawSender, "You are off standby.")
        SL.Print(name .. " left standby (whisper).")
    elseif SL.Group.members[name] then
        return whisper(rawSender, "You are in the raid group, so you already earn raid EP.")
    elseif store[name] then
        return whisper(rawSender, "You are already on standby.")
    else
        store[name] = time()
        whisper(rawSender, string.format("You are on standby and earn %d%% of boss-kill EP. Whisper \"standby off\" to leave.",
            SL.settings.standbyPercent or 0))
        SL.Print(name .. " joined standby (whisper).")
    end
    SL:Fire("RAID")
end

-- Pay the standby share of an award to everyone on the list who is not in the group.
-- Returns how many were paid.
local function payStandby(amount, reason)
    local share = math.floor(amount * (SL.settings.standbyPercent or 0) / 100 + 0.5)
    if share <= 0 then return 0 end
    -- Someone whose main, or another of their characters, is in the group is already paid.
    local present = {}
    for _, name in ipairs(SL.epgp:Mains(SL.Group:Names())) do present[name] = true end
    local names = {}
    for _, name in ipairs(Raid:Standby()) do
        if not present[SL.epgp:Main(name)] then names[#names + 1] = name end
    end
    if #names == 0 then return 0 end
    SL.epgp:AwardEP(names, share, reason .. " (standby)", SL.me)
    return #names
end

-- What starting would do: attendance EP and how many people would get it.
function Raid:StartPlan()
    return SL.settings.epAttendance or 0, #SL.Group:Names()
end

function Raid:Start()
    if not SL.Guild:CanWrite() then return false, "Only officers can start a raid." end
    if self:Active() then return false, "You are already tracking a raid." end
    if self.other then return false, self.other .. " is already tracking this raid." end
    local names = SL.Group:Names()
    if #names == 0 then return false, "Join the raid group first." end
    local r = { active = true, start = time(), kills = 0, ep = 0, bosses = {}, size = #names }
    SL.db.raid = r
    local bonus = SL.settings.epAttendance or 0
    if bonus > 0 then
        SL.epgp:AwardEP(names, bonus, "Raid start", SL.me)
        payStandby(bonus, "Raid start")
        r.ep = r.ep + bonus
    end
    SL.Comms:Send("GROUP", nil, "RAID", "START")
    say(string.format("Raid started. Each boss kill awards %d EP%s", SL.settings.epBoss or 0,
        bonus > 0 and string.format("; %d EP awarded for being here at the start.", bonus) or "."))
    if SL.settings.standbyWhisper then
        say(string.format("Guild members not in the raid: whisper \"standby\" to %s to join the standby list.", SL.me))
    end
    SL:Fire("RAID")
    return true
end

function Raid:End(quiet)
    local r = self:Active()
    if not r then return false, "No raid is being tracked." end
    r.active, r.ended = false, time()
    SL.Comms:Send("GROUP", nil, "RAID", "END")
    local summary = string.format("Raid ended: %d boss kill(s), %d EP awarded to each member present throughout.",
        r.kills, r.ep)
    if quiet then SL.Print(summary) else say(summary) end
    SL.db.standby = {} -- standby is for one raid; nobody should keep earning by accident
    SL:Fire("RAID")
    return true
end

-- Called when the game reports a boss defeated. Returns true when EP was awarded.
function Raid:BossKilled(name)
    local r = self:Active()
    if not r or not SL.Guild:CanWrite() then return false end
    name = SL.Clean(type(name) == "string" and name or "Boss", 60)
    if name == "" then name = "Boss" end
    local last = r.bosses[name]
    if last and time() - last < REPEAT then return false end
    local amount = SL.settings.epBoss or 0
    local cp = SL.settings.cpBoss or 0
    local names = SL.Group:Names()
    if (amount <= 0 and cp <= 0) or #names == 0 then return false end
    local waiting = 0
    if amount > 0 then
        SL.epgp:AwardEP(names, amount, "Boss kill: " .. name, SL.me)
        waiting = payStandby(amount, "Boss kill: " .. name)
    end
    -- Cosmetic Points go to the people in the group only, not to standby.
    if cp > 0 then SL.epgp:AwardCP(names, cp, "Boss kill: " .. name, SL.me) end
    r.bosses[name] = time()
    r.kills = r.kills + 1
    r.ep = r.ep + math.max(0, amount)
    r.cp = (r.cp or 0) + math.max(0, cp)
    r.lastBoss = name
    local parts = {}
    if amount > 0 then parts[#parts + 1] = amount .. " EP" end
    if cp > 0 then parts[#parts + 1] = cp .. " CP" end
    say(string.format("%s defeated: %s to %d raid members%s.", name, table.concat(parts, " and "), #names,
        waiting > 0 and string.format(" (EP also to %d on standby)", waiting) or ""))
    SL:Fire("RAID")
    return true
end

local function onRaid(fields, sender)
    if sender == SL.me or not SL.Guild:IsOfficer(sender) then return end
    if fields[1] == "START" then
        Raid.other = sender
    elseif fields[1] == "END" and Raid.other == sender then
        Raid.other = nil
    end
    SL:Fire("RAID")
end

function Raid:OnInit()
    SL.Comms:Register("RAID", onRaid)
end

function Raid:OnLogin()
    local r = self:Active()
    if r and time() - (r.start or 0) > STALE then
        r.active, r.ended = false, time()
        SL.db.standby = {}
        SL.Print("The raid you started earlier was closed automatically.")
    end
    SL:On("CHAT_MSG_WHISPER", function(text, sender)
        Raid:OnWhisper(text, sender)
        Raid:OnPointsWhisper(text, sender)
    end)
    SL:On("GROUP_ROSTER_UPDATE", function()
        if Raid.other and not SL.Group:InGroup() then
            Raid.other = nil
            SL:Fire("RAID")
        end
    end)
end
