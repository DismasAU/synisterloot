-- Guild-wide replication of the transaction ledger over the GUILD addon channel.
--
-- HELLO carries a version vector (author -> highest sequence held). An officer who
-- holds transactions the sender lacks re-broadcasts them; anyone who sees that a
-- peer is ahead answers with its own HELLO so an officer can fill the gap. Only
-- transactions sent by an officer are accepted.
local _, SL = ...
local Sync = SL:NewModule("Sync")

local HELLO_INTERVAL = 20
local lastHello = -1000
local helloQueued = false
local recentlySeen = {}   -- [tx id] = GetTime() it last crossed the wire
local pushPlanned = {}    -- [author] = lowest sequence somebody is missing

Sync.conflicts = 0

function Sync:Hello(force)
    local now = GetTime()
    if not force and now - lastHello < HELLO_INTERVAL then
        if not helloQueued then
            helloQueued = true
            SL.After(HELLO_INTERVAL - (now - lastHello) + 0.5, function()
                helloQueued = false
                Sync:Hello(true)
            end)
        end
        return
    end
    lastHello = now
    SL.Comms:Send("GUILD", nil, "HELLO", SL.PROTOCOL, SL.version, SL.EPGP.EncodeVector(SL.db.vector),
        SL.Config:Digest(), SL.BiSSync:Digest(), SL.db.epoch or 0)
end

----------------------------------------------------------------------
-- History wipe. An officer picks a moment (the epoch); every client drops all
-- records older than it and refuses them from then on. HELLO carries the epoch,
-- so anyone who was offline learns of it from the next officer they meet.
----------------------------------------------------------------------
local function serverTime()
    return (GetServerTime and GetServerTime()) or time()
end

local function adopt(epoch, by)
    local dropped = SL.epgp:Wipe(epoch)
    SL.db.epochBy = by
    SL.epgp.author = SL.DB.Author()
    recentlySeen = {}
    pushPlanned = {}
    SL:Fire("STANDINGS")
    return dropped
end

local lastWipeSent = -1000
local function sendWipe(force)
    local now = GetTime()
    if not force and now - lastWipeSent < 30 then return end
    lastWipeSent = now
    SL.Comms:Send("GUILD", nil, "WIPE", SL.db.epoch or 0)
end

local function peerEpoch(sender, raw)
    local epoch = tonumber(raw) or 0
    local mine = SL.db.epoch or 0
    if epoch > mine then
        if epoch > serverTime() + 3600 or not SL.Guild:IsOfficer(sender) then return end
        local dropped = adopt(epoch, sender)
        SL.Print(sender .. " wiped the points history. " .. dropped .. " record(s) removed here.")
    elseif epoch < mine and SL.Guild:CanWrite() then
        sendWipe()
    end
end

-- keep = true carries everyone's current EP, GP and CP over as one new record.
function Sync:Wipe(keep)
    if not SL.Guild:IsMaster(SL.me) then return nil, "Only the guild master can wipe history." end
    local carried = {}
    if keep then
        for name, m in pairs(SL.db.members) do
            if m.ep ~= 0 or m.gp ~= 0 or m.cp ~= 0 then
                carried[#carried + 1] = { n = name, ep = m.ep, gp = m.gp, cp = m.cp }
            end
        end
        table.sort(carried, function(a, b) return a.n < b.n end)
    end
    local epoch = math.max(serverTime(), (SL.db.epoch or 0) + 1)
    local dropped = adopt(epoch, SL.me)
    sendWipe(true)
    for from = 1, #carried, 500 do
        local part = {}
        for i = from, math.min(from + 499, #carried) do part[#part + 1] = carried[i] end
        SL.epgp:Commit("ADJ", part, { r = "Standings carried over after history wipe", by = SL.me, t = epoch })
    end
    SL:Fire("STANDINGS")
    return dropped, #carried
end

local function onWipe(fields, sender)
    if sender == SL.me then return end
    peerEpoch(sender, fields[1])
end

local function broadcast(tx)
    recentlySeen[SL.EPGP.Id(tx)] = GetTime()
    SL.Comms:Send("GUILD", nil, "TX", SL.EPGP.EncodeTx(tx))
end

local function push()
    local planned = pushPlanned
    pushPlanned = {}
    if not SL.Guild:CanWrite() then return end
    local now = GetTime()
    local sent = 0
    for author, from in pairs(planned) do
        local list = SL.db.txs[author]
        local top = SL.db.vector[author] or 0
        for seq = from, top do
            local tx = list and list[seq]
            if tx then
                local seen = recentlySeen[SL.EPGP.Id(tx)]
                if not seen or now - seen > 45 then
                    broadcast(tx)
                    sent = sent + 1
                end
            end
        end
    end
    if sent > 0 then SL.Debug("sync: sent", sent, "transactions") end
end

local function onHello(fields, sender)
    if sender == SL.me then return end
    if SL.Version then SL.Version.Note(sender, fields[2]) end
    local protocol = tonumber(fields[1])
    if protocol ~= SL.PROTOCOL then
        if protocol and protocol > SL.PROTOCOL and not Sync.warnedVersion then
            Sync.warnedVersion = true
            SL.Print("A guild member is running a newer Synister Loot. Please update.")
        end
        return
    end
    peerEpoch(sender, fields[6])
    SL.Config:PeerDigest(sender, fields[4])
    SL.BiSSync:PeerDigest(sender, fields[5])
    local theirs = SL.EPGP.DecodeVector(fields[3])
    local mine = SL.db.vector
    local behind, planned = false, false
    local dead = SL.db.dead
    for author, seq in pairs(theirs) do
        if seq > (mine[author] or 0) and not (dead and dead[author]) then behind = true end
    end
    for author, seq in pairs(mine) do
        local has = theirs[author] or 0
        if seq > has then
            local from = has + 1
            if not pushPlanned[author] or from < pushPlanned[author] then pushPlanned[author] = from end
            planned = true
        end
    end
    if planned and SL.Guild:CanWrite() and not Sync.pushQueued then
        Sync.pushQueued = true
        -- A random wait lets one officer answer and the others see it go past.
        SL.After(1 + math.random() * 3, function()
            Sync.pushQueued = false
            push()
        end)
    end
    if behind then Sync:Hello() end
end

local function onTx(fields, sender)
    local tx, err = SL.EPGP.DecodeFields(fields)
    if not tx then
        SL.Debug("sync: rejected malformed transaction from", sender, err)
        return
    end
    recentlySeen[SL.EPGP.Id(tx)] = GetTime()
    if sender == SL.me then return end
    if not SL.Guild:IsOfficer(sender) then
        SL.Debug("sync: ignored transaction from non-officer", sender)
        return
    end
    local result = SL.epgp:Receive(tx)
    if result == "new" then
        SL:Fire("STANDINGS")
    elseif result == "conflict" then
        Sync.conflicts = Sync.conflicts + 1
        if not Sync.warnedConflict then
            Sync.warnedConflict = true
            SL.Print("Sync conflict: two different records share the id " .. SL.EPGP.Id(tx)
                .. ". An officer may have lost their saved data. Tell your officers.")
        end
    end
end

function Sync:Attach()
    SL.epgp.onCommit = function(tx)
        broadcast(tx)
        SL:Fire("STANDINGS")
    end
end

function Sync:OnInit()
    SL.Comms:Register("HELLO", onHello, true)
    SL.Comms:Register("TX", onTx, true)
    SL.Comms:Register("WIPE", onWipe, true)
    SL:Listen("DB_CHANGED", function() Sync:Attach() end)
end

function Sync:OnLogin()
    self:Attach()
    SL.After(6, function() Sync:Hello(true) end)
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(300, function()
            local now = GetTime()
            for id, at in pairs(recentlySeen) do
                if now - at > 120 then recentlySeen[id] = nil end
            end
            Sync:Hello()
        end)
    end
end
