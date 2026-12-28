-- Version check: which Synister Loot each group member runs, and a reminder for anyone
-- on an older one.
--
-- The checker sends VERQ to the group. Clients from 1.3.0 on whisper back VERR with
-- their version. Older clients do not know VERQ, but every client announces its version
-- in the guild HELLO, so versions seen there fill the gaps. When the wait is over the
-- checker sends VERL (the newest version found) to the group, and any client behind it
-- prints a reminder. Older clients cannot read VERL, so an officer running the check
-- also whispers them a plain chat reminder.
local _, SL = ...
local V = SL:NewModule("Version")

V.seen = {}      -- [name] = version, from version replies and guild HELLOs
V.WAIT = 6       -- seconds to wait for replies

local running    -- { replies = { [name] = version } } while a check is out
local reminded   -- newest version this client has already been reminded about

function V.Parse(version)
    if type(version) ~= "string" or SL.IsSecret(version) then return nil end
    local a, b, c = version:match("^(%d+)%.(%d+)%.?(%d*)")
    if not a then return nil end
    return { tonumber(a), tonumber(b), tonumber(c) or 0 }
end

-- -1 when a is older than b, 1 when newer, 0 when the same (or either is unreadable).
function V.Compare(a, b)
    local x, y = V.Parse(a), V.Parse(b)
    if not x or not y then return 0 end
    for i = 1, 3 do
        if x[i] ~= y[i] then return x[i] < y[i] and -1 or 1 end
    end
    return 0
end

function V.Note(name, version)
    if type(name) == "string" and V.Parse(version) then V.seen[name] = version end
end

local function remind(latest)
    if V.Compare(SL.version, latest) >= 0 then return end
    if reminded and V.Compare(reminded, latest) >= 0 then return end
    reminded = latest
    SL.Print(string.format("Your Synister Loot (%s) is out of date. Others in your group are on %s: please update.",
        SL.version, latest))
end

local function whisper(target, text)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if send then pcall(send, "[Synister Loot] " .. text, "WHISPER", nil, target) end
end

function V:Running() return running ~= nil end

function V:Check()
    if not IsInGroup() then return false, "Join a raid or party to run a version check." end
    if running then return false, "A version check is already running." end
    running = { replies = { [SL.me] = SL.version } }
    SL.Comms:Send("GROUP", nil, "VERQ", SL.version)
    SL.After(V.WAIT, function() V:Finish() end)
    return true, "Checking versions..."
end

function V:Finish()
    local check = running
    if not check then return end
    running = nil
    local names = SL.Group:Names()
    local latest = SL.version
    local versions = {}
    for _, name in ipairs(names) do
        local version = check.replies[name] or V.seen[name]
        versions[name] = version
        if version and V.Compare(version, latest) > 0 then latest = version end
    end

    local current, outdated, missing, offline = {}, {}, {}, {}
    for _, name in ipairs(names) do
        local version = versions[name]
        local member = SL.Group.members[name]
        if not version then
            if member and member.online == false then offline[#offline + 1] = name else missing[#missing + 1] = name end
        elseif V.Compare(version, latest) < 0 then
            outdated[#outdated + 1] = name .. " (" .. version .. ")"
            -- A client that answered can read VERL; an older one only gets a whisper.
            if not check.replies[name] and SL.Guild:CanWrite() then
                whisper(name, string.format(
                    "Your Synister Loot (%s) is out of date. The raid is on %s: please update.", version, latest))
            end
        else
            current[#current + 1] = name
        end
    end
    SL.Comms:Send("GROUP", nil, "VERL", latest)
    remind(latest)

    local lines = { string.format("Version check: %d of %d on the latest (%s).", #current, #names, latest) }
    if #outdated > 0 then lines[#lines + 1] = "Out of date: " .. table.concat(outdated, ", ") .. "." end
    if #missing > 0 then lines[#lines + 1] = "No reply (no addon, or too old to answer): " .. table.concat(missing, ", ") .. "." end
    if #offline > 0 then lines[#lines + 1] = "Offline: " .. table.concat(offline, ", ") .. "." end
    for _, line in ipairs(lines) do SL.Print(line) end
    self.last = { latest = latest, current = current, outdated = outdated, missing = missing, offline = offline }
    SL:Fire("VERSION", lines[1] .. (#outdated > 0 and (" " .. #outdated .. " out of date.") or ""))
    return self.last
end

local function onQuery(fields, sender, rawSender)
    if sender == SL.me then return end
    V.Note(sender, fields[1])
    SL.Comms:Send("WHISPER", rawSender, "VERR", SL.version)
    remind(fields[1])
end

local function onReply(fields, sender)
    V.Note(sender, fields[1])
    if running and V.Parse(fields[1]) then running.replies[sender] = fields[1] end
end

local function onLatest(fields, sender)
    if sender == SL.me then return end
    if V.Parse(fields[1]) then remind(fields[1]) end
end

function V:OnInit()
    SL.Comms:Register("VERQ", onQuery)
    SL.Comms:Register("VERR", onReply)
    SL.Comms:Register("VERL", onLatest)
end
