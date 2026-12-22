-- Guild BiS lists, shared between officers and members over the GUILD addon channel.
--
-- Every guild list carries the server time an officer last published it, and a removed
-- list leaves a marker carrying the time it was removed. The newest change to a list wins.
--
--   BIS~source~time      a list (an officer publishing, or answering a request)
--   BISDEL~id~time       a removal
--   BISM~id=time=L<hash>;id=time=D;...   everything an officer holds, without the lists themselves
--   BISWANT~id;id        "please send me these lists"
--
-- HELLO carries a digest of the guild lists. An officer who sees a different digest sends
-- its manifest (BISM); anyone missing a list asks for it (BISWANT) and an officer sends it.
-- Personal lists never leave the computer they were imported on.
local _, SL = ...
local Sync = SL:NewModule("BiSSync")

local SEP = "\31"
local MAX_SKEW = 3600
local RESEND_GAP = 8       -- seconds before the same list is sent again

local pending = {}         -- [list key] = true: our state for this list is waiting to be sent
local flushQueued = false
local wants = {}           -- [wire id] = true: lists we are about to ask for
local wantQueued = false
local seen = {}            -- [wire id .. "@" .. time] = GetTime() it last crossed the wire
local answered = {}        -- [sender] = digest we last answered
local manifestQueued, manifestCancelled, lastManifest = false, false, -1000

local function now()
    return (GetServerTime and GetServerTime()) or time()
end

local function store()
    local db = SL.db.bis
    db.lists = db.lists or {}
    db.removed = db.removed or {}
    return db
end

local function hash(text)
    local h = 7
    for i = 1, #text do h = (h * 31 + text:byte(i)) % 1000003 end
    return h
end

local function hex(text)
    return (text:gsub(".", function(c) return string.format("%02x", c:byte()) end))
end

local function unhex(text)
    if #text % 2 ~= 0 or text:find("[^0-9a-f]") then return nil end
    return (text:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end))
end

-- A guild list's key on this computer <-> the id used on the wire ("CLASS:phase:spec in hex").
local function toWire(key)
    local parts = SL.Split(key, SEP)
    if #parts < 5 or parts[5] ~= "guild" then return nil end
    return parts[2] .. ":" .. parts[4] .. ":" .. hex(parts[3]), parts[1]
end

local function fromWire(id)
    local class, phase, spec = tostring(id):match("^([A-Z_]+):(%d+):(%x+)$")
    spec = spec and unhex(spec)
    if not spec or spec == "" or spec:find("[%c|]") then return nil end
    return table.concat({ "CLASSIC_PLUS", class, spec, phase, "guild", "" }, SEP)
end

-- What this client holds for a guild list: time, "L" (a list) or "D" (removed), and the list's hash.
local function state(key)
    local db = store()
    local record = db.lists[key]
    if type(record) == "table" and record.scope == "guild" and type(record.source) == "string" then
        return record.t or 1, "L", hash(record.source)
    end
    local gone = db.removed[key]
    if gone then return gone, "D", 0 end
    return 0, nil, 0
end

-- Does an incoming change beat what we hold? Equal times: a removal beats a list, then the higher hash.
local function beats(t, kind, h, key)
    local mine, myKind, myHash = state(key)
    if t ~= mine then return t > mine, t < mine end
    if kind == myKind then return kind == "L" and h > myHash, kind == "L" and h < myHash end
    return kind == "D", kind == "L"
end

local function each(fn)
    local db = store()
    for key, record in pairs(db.lists) do
        if type(record) == "table" and record.scope == "guild" and toWire(key) then fn(key) end
    end
    for key in pairs(db.removed) do
        if not db.lists[key] and toWire(key) then fn(key) end
    end
end

function Sync:Digest()
    if not SL.bis then return "" end
    local sum, count = 0, 0
    each(function(key)
        local t, kind, h = state(key)
        sum = (sum + hash(toWire(key) .. "=" .. t .. "=" .. kind .. h)) % 2147483647
        count = count + 1
    end)
    return count .. "." .. sum
end

local function sendState(key)
    local id = toWire(key)
    local t, kind = state(key)
    if not id or not kind then return end
    local mark = id .. "@" .. t
    if seen[mark] and GetTime() - seen[mark] < RESEND_GAP then return end
    seen[mark] = GetTime()
    if kind == "L" then
        SL.Comms:Send("GUILD", nil, "BIS", store().lists[key].source, t)
    else
        SL.Comms:Send("GUILD", nil, "BISDEL", id, t)
    end
end

local function flush()
    flushQueued = false
    local keys = pending
    pending = {}
    if not SL.Guild:CanWrite() then return end
    for key in pairs(keys) do sendState(key) end
end

local function queue(key, delay)
    pending[key] = true
    if not flushQueued then
        flushQueued = true
        SL.After(delay or 1, flush)
    end
end

-- Officer: mark a guild list as changed now and send it to the guild.
function Sync:Publish(key)
    if not SL.Guild:CanWrite() then return false, "Only officers can share guild reference lists." end
    local db = store()
    local record = db.lists[key]
    if type(record) ~= "table" or record.scope ~= "guild" then return false, "That is not a guild list." end
    record.t = math.max(now(), (record.t or 0) + 1, (db.removed[key] or 0) + 1)
    db.removed[key] = nil
    queue(key, 0.5)
    return true
end

-- Officer: remove a guild list for the whole guild.
function Sync:Remove(key)
    if not SL.Guild:CanWrite() then return false, "Only officers can remove guild lists." end
    local db = store()
    local record = db.lists[key]
    if type(record) ~= "table" or record.scope ~= "guild" then return false, "That is not a guild list." end
    local t = math.max(now(), (record.t or 0) + 1)
    SL.bis:Remove(key)
    db.removed[key] = t
    queue(key, 0.5)
    SL:Fire("BIS")
    return true
end

-- Officer: send every guild list again, unchanged (the "Share all guild lists" button).
function Sync:ShareAll()
    if not SL.bis then return nil, "BiS database unavailable." end
    if not SL.Guild:CanWrite() then return nil, "Only officers can share guild reference lists." end
    local sent = 0
    each(function(key)
        local _, kind = state(key)
        if kind == "L" then sent = sent + 1 end
        seen[(toWire(key) or "") .. "@" .. (state(key))] = nil
        queue(key, 0.5)
    end)
    if sent == 0 then return nil, "There are no guild reference lists to share." end
    return sent
end

local function stampOk(t)
    return t and t >= 1 and t <= now() + MAX_SKEW
end

local function onBis(fields, sender)
    if not SL.bis then return end
    local d = SL.BiS.Parse(fields[1])
    if not d then return end
    local t = tonumber(fields[2]) or 1 -- versions before 0.6 sent no time
    local key = fromWire(d.wowClass .. ":" .. d.phase .. ":" .. hex(d.spec:lower()))
    if not key then return end
    seen[toWire(key) .. "@" .. t] = GetTime()
    if sender == SL.me then return end
    if not SL.Guild:IsOfficer(sender) or not stampOk(t) then return end
    local wins, loses = beats(t, "L", hash(d.source), key)
    if wins then
        local db = store()
        local result, status = SL.bis:Import(d.source, "guild", nil, true, sender, time())
        if not result then return end
        db.lists[key].t = t
        db.removed[key] = nil
        if status ~= "unchanged" then
            SL.Print(string.format("BiS list received from %s: %s - %s (phase %d).", sender,
                d.wowClass, (d.spec:gsub("|", "")), d.phase))
        end
        SL:Fire("BIS")
    elseif loses and SL.Guild:CanWrite() then
        queue(key)
    end
end

local function applyRemoval(key, t, sender)
    local db = store()
    local had = db.lists[key] ~= nil
    if had then SL.bis:Remove(key) end
    db.removed[key] = t
    if had then
        local parts = SL.Split(key, SEP)
        SL.Print(string.format("BiS list removed by %s: %s - %s (phase %s).", sender, parts[2], parts[3], parts[4]))
    end
    SL:Fire("BIS")
end

local function onDel(fields, sender)
    if not SL.bis then return end
    local key, t = fromWire(fields[1]), tonumber(fields[2])
    if not key or not t then return end
    seen[fields[1] .. "@" .. t] = GetTime()
    if sender == SL.me then return end
    if not SL.Guild:IsOfficer(sender) or not stampOk(t) then return end
    local wins, loses = beats(t, "D", 0, key)
    if wins then
        applyRemoval(key, t, sender)
    elseif loses and SL.Guild:CanWrite() then
        queue(key)
    end
end

local function askForWanted()
    wantQueued = false
    local list = {}
    for id, t in pairs(wants) do
        -- Skip anything that arrived while we were waiting.
        local key = fromWire(id)
        if key and (state(key)) <= t and not seen[id .. "@" .. t] then list[#list + 1] = id end
    end
    wants = {}
    if #list == 0 then return end
    table.sort(list)
    SL.Comms:Send("GUILD", nil, "BISWANT", table.concat(list, ";"))
end

local function onManifest(fields, sender)
    if sender == SL.me or not SL.bis then return end
    if not SL.Guild:IsOfficer(sender) then return end
    local listed, stale, count = {}, false, 0
    for _, entry in ipairs(SL.Split(fields[1] or "", ";")) do
        local id, stamp, kind, h = entry:match("^([^=]+)=(%d+)=([LD])(%d*)$")
        local key, t = id and fromWire(id), tonumber(stamp)
        if key and stampOk(t) then
            listed[key] = true
            count = count + 1
            local wins, loses = beats(t, kind, tonumber(h) or 0, key)
            if wins then
                if kind == "D" then
                    applyRemoval(key, t, sender)
                else
                    wants[id] = t
                end
            elseif loses then
                stale = true
                if SL.Guild:CanWrite() then queue(key) end
            end
        end
    end
    local held = 0
    each(function(key)
        held = held + 1
        -- An officer who holds something the sender has never heard of offers it.
        if not listed[key] then
            stale = true
            if SL.Guild:CanWrite() then queue(key) end
        end
    end)
    if not stale and count >= held then manifestCancelled = true end
    if next(wants) and not wantQueued then
        wantQueued = true
        SL.After(0.5 + math.random() * 1.5, askForWanted)
    end
end

local function onWant(fields, sender)
    if sender == SL.me or not SL.bis or not SL.Guild:CanWrite() then return end
    local any = false
    for _, id in ipairs(SL.Split(fields[1] or "", ";")) do
        local key = fromWire(id)
        if key and select(2, state(key)) == "L" then
            pending[key] = true
            any = true
        end
    end
    -- A random wait lets one officer answer; the others see the list go past and stay quiet.
    if any and not flushQueued then
        flushQueued = true
        SL.After(0.5 + math.random() * 2, flush)
    end
end

local function sendManifest()
    manifestQueued = false
    if manifestCancelled or not SL.Guild:CanWrite() or not SL.bis then return end
    if GetTime() - lastManifest < 30 then return end
    lastManifest = GetTime()
    local list = {}
    each(function(key)
        local t, kind, h = state(key)
        list[#list + 1] = toWire(key) .. "=" .. t .. "=" .. kind .. (kind == "L" and h or "")
    end)
    if #list == 0 then return end
    table.sort(list)
    SL.Comms:Send("GUILD", nil, "BISM", table.concat(list, ";"))
end

-- Called for every HELLO. An officer whose guild lists differ from the sender's sends its manifest.
function Sync:PeerDigest(sender, digest)
    if not digest or digest == "" or sender == SL.me or not SL.bis then return end
    if not SL.Guild:CanWrite() then return end
    if digest == self:Digest() then
        answered[sender] = nil
        return
    end
    local last = answered[sender]
    if last and last.digest == digest and GetTime() - last.at < 600 then return end
    answered[sender] = { digest = digest, at = GetTime() }
    if not manifestQueued then
        manifestQueued, manifestCancelled = true, false
        SL.After(1 + math.random() * 3, sendManifest)
    end
end

-- Guild lists and removals as backup lines: "B <time> <source>" and "R <id> <time>".
function Sync:Export()
    local lines = {}
    each(function(key)
        local t, kind = state(key)
        if kind == "L" then
            lines[#lines + 1] = "B " .. t .. " " .. store().lists[key].source
        else
            lines[#lines + 1] = "R " .. toWire(key) .. " " .. t
        end
    end)
    table.sort(lines)
    return lines
end

-- Take one backup line the officer chose to restore. The newest change still wins.
function Sync:Import(kind, a, b)
    if kind == "B" then
        local t, d = tonumber(a), SL.BiS.Parse(b)
        if not d or not stampOk(t) then return false end
        local key = fromWire(d.wowClass .. ":" .. d.phase .. ":" .. hex(d.spec:lower()))
        if not key or not beats(t, "L", hash(d.source), key) then return false end
        if not SL.bis:Import(d.source, "guild", nil, true, SL.me, time()) then return false end
        store().lists[key].t = t
        store().removed[key] = nil
        queue(key)
        return true
    elseif kind == "R" then
        local key, t = fromWire(a), tonumber(b)
        if not key or not stampOk(t) or not beats(t, "D", 0, key) then return false end
        applyRemoval(key, t, "the backup")
        queue(key)
        return true
    end
    return false
end

function Sync:OnInit()
    SL.Comms:Register("BIS", onBis, true)
    SL.Comms:Register("BISDEL", onDel, true)
    SL.Comms:Register("BISM", onManifest, true)
    SL.Comms:Register("BISWANT", onWant, true)
end
