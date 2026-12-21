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
        r.ep = r.ep + bonus
    end
    SL.Comms:Send("GROUP", nil, "RAID", "START")
    say(string.format("Raid started. Each boss kill awards %d EP%s", SL.settings.epBoss or 0,
        bonus > 0 and string.format("; %d EP awarded for being here at the start.", bonus) or "."))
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
    local names = SL.Group:Names()
    if amount <= 0 or #names == 0 then return false end
    SL.epgp:AwardEP(names, amount, "Boss kill: " .. name, SL.me)
    r.bosses[name] = time()
    r.kills = r.kills + 1
    r.ep = r.ep + amount
    r.lastBoss = name
    say(string.format("%s defeated: %d EP to %d raid members.", name, amount, #names))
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
        SL.Print("The raid you started earlier was closed automatically.")
    end
    SL:On("GROUP_ROSTER_UPDATE", function()
        if Raid.other and not SL.Group:InGroup() then
            Raid.other = nil
            SL:Fire("RAID")
        end
    end)
end
