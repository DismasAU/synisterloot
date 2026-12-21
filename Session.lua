-- Bidding sessions: one item at a time, blind bids whispered to the Master Looter.
--
-- Group channel (from the Master Looter):
--   START~sid~itemID~cost~seconds~bis~cosmeticOnly~msCost~osCost
--   CLOSE~sid   REOPEN~sid~seconds   CANCEL~sid   RESULT~sid~winner~bidType~amount
-- Whisper: SEEN~sid and BID~sid~type~amount~personalBiS to the Master Looter,
--          ACK~sid~type~error back to the bidder.
local _, SL = ...
local S = SL:NewModule("Session")

S.ml = nil    -- the session this client is running as Master Looter
S.cur = nil   -- the session this client is being asked to bid in

local TYPE_ORDER = { MS = 1, OS = 2, COS = 3, PASS = 4 }
S.TYPE_LABEL = { MS = "Main Spec", OS = "Off Spec", COS = "Cosmetic", PASS = "Pass" }

local function isInt(n) return type(n) == "number" and n == math.floor(n) end

----------------------------------------------------------------------
-- Ranking (pure)
----------------------------------------------------------------------
-- rows: { name, type, pr, amount, roll }. Main Spec beats Off Spec beats Cosmetic.
-- Within Main/Off Spec the highest PR wins; Cosmetic goes to the highest CP bid.
-- Equal values are separated by the random roll each bid was given on arrival.
function S.Rank(rows)
    table.sort(rows, function(a, b)
        local ta, tb = TYPE_ORDER[a.type] or 9, TYPE_ORDER[b.type] or 9
        if ta ~= tb then return ta < tb end
        if a.type == "COS" then
            if a.amount ~= b.amount then return a.amount > b.amount end
        elseif a.type ~= "PASS" then
            if a.pr ~= b.pr then return a.pr > b.pr end
        end
        if (a.roll or 0) ~= (b.roll or 0) then return (a.roll or 0) > (b.roll or 0) end
        return a.name < b.name
    end)
    return rows
end

-- Checks a Cosmetic bid amount against the bidder's balance and the bidding rules.
function S.CheckCosmetic(amount, balance, settings)
    local minBid, step = settings.cpMinBid or 10, settings.cpIncrement or 5
    if not isInt(amount) or amount < minBid then
        return false, "The minimum Cosmetic bid is " .. minBid .. " CP."
    end
    if step > 0 and amount % step ~= 0 then
        return false, "Cosmetic bids go up in steps of " .. step .. " CP."
    end
    if amount > balance then return false, "That is more CP than the bidder has." end
    return true
end

function S.Cost(base, bidType, settings)
    if bidType == "MS" then return SL.Round(base * (settings.msMult or 1)) end
    if bidType == "OS" then return SL.Round(base * (settings.osMult or 0.5)) end
    return 0
end

----------------------------------------------------------------------
-- Master Looter side
----------------------------------------------------------------------
local function newId()
    return string.format("%x%03x", time() % 0xFFFFFF, math.random(0, 0xFFF))
end

local function bisText(itemID)
    if not SL.bis then return "" end
    local phase = SL.settings.bisPhase or nil
    local byClass, order = {}, {}
    for _, m in ipairs(SL.bis:Find(itemID, phase, nil)) do
        if m.scope == "guild" then
            local specs = byClass[m.wowClass]
            if not specs then
                specs = {}
                byClass[m.wowClass] = specs
                order[#order + 1] = m.wowClass
            end
            local spec = SL.Clean(m.spec, 32):gsub("[;:,]", " ")
            local seen = false
            for _, s in ipairs(specs) do if s == spec then seen = true end end
            if not seen then specs[#specs + 1] = spec end
        end
    end
    local parts = {}
    for _, class in ipairs(order) do
        parts[#parts + 1] = class .. ":" .. table.concat(byClass[class], ",")
    end
    return table.concat(parts, ";")
end

function S:IsBusy()
    local ml = self.ml
    return ml ~= nil and (ml.state == "open" or ml.state == "closed" or ml.state == "awarding")
end

function S:Start(entry, cost, cosmeticOnly)
    if self:IsBusy() then return nil, "Finish the current item first." end
    if not SL.Group:IsLootAuthority(SL.me) then
        return nil, "Only the Master Looter (or raid leader) can open bidding."
    end
    if not SL.Guild:CanWrite() then
        return nil, "You are not a Synister Loot officer, so your awards would not be accepted by the guild."
    end
    cost = SL.Round(tonumber(cost) or 0)
    if cost < 0 or cost > 100000 then return nil, "Enter a GP cost between 0 and 100000." end
    local duration = SL.settings.bidDuration or 30
    local expected = {}
    for _, name in ipairs(SL.Group:Names(true)) do expected[name] = true end
    self.ml = {
        id = newId(), entry = entry, itemID = entry.itemID, cost = cost,
        cosmeticOnly = cosmeticOnly and true or false, state = "open",
        endsAt = GetTime() + duration, bids = {}, seen = {}, expected = expected,
        bis = bisText(entry.itemID),
    }
    entry.status = "bidding"
    local ml = self.ml
    SL.Comms:Send("GROUP", nil, "START", ml.id, ml.itemID, cost, duration, ml.bis,
        ml.cosmeticOnly and 1 or 0, S.Cost(cost, "MS", SL.settings), S.Cost(cost, "OS", SL.settings))
    SL:Fire("SESSION_ML")
    SL:Fire("QUEUE")
    return ml
end

local function classOf(name)
    local member = SL.Group.members[name]
    if member and member.class then return member.class end
    local known = SL.epgp:Member(name)
    return known and known.class or nil
end

local function ack(ml, rawSender, bidType, err)
    SL.Comms:Send("WHISPER", rawSender, "ACK", ml.id, bidType, err or "")
end

local function allResponded(ml)
    for name in pairs(ml.expected) do
        if not ml.bids[name] then return false end
    end
    return true
end

local function onBid(fields, sender, rawSender)
    local ml = S.ml
    if not ml or fields[1] ~= ml.id then return end
    local bidType, amount = fields[2], tonumber(fields[3]) or 0
    if ml.state ~= "open" then return ack(ml, rawSender, bidType, "Bidding has closed.") end
    if not TYPE_ORDER[bidType] then return end
    if SL.Group:InGroup() and not SL.Group.members[sender] then return end
    if bidType == "MS" or bidType == "OS" then
        if ml.cosmeticOnly then return ack(ml, rawSender, bidType, "This item is Cosmetic bids only.") end
        if SL.settings.strictEligibility then
            local ok, why = SL.Items.Eligible(ml.itemID, classOf(sender))
            if not ok then return ack(ml, rawSender, bidType, why) end
        end
        amount = 0
    elseif bidType == "COS" then
        local _, _, _, cp = SL.epgp:Get(sender)
        local ok, why = S.CheckCosmetic(amount, cp, SL.settings)
        if not ok then return ack(ml, rawSender, bidType, why) end
    else
        amount = 0
    end
    local previous = ml.bids[sender]
    ml.bids[sender] = {
        name = sender, type = bidType, amount = amount, raw = rawSender,
        roll = previous and previous.roll or math.random(1, 1000),
        personal = fields[4] == "1", class = classOf(sender),
    }
    ack(ml, rawSender, bidType)
    SL:Fire("SESSION_ML")
    if SL.settings.closeEarly and allResponded(ml) then S:Close() end
end

local function onSeen(fields, sender)
    local ml = S.ml
    if ml and fields[1] == ml.id then
        ml.seen[sender] = true
        SL:Fire("SESSION_ML")
    end
end

-- Ranked rows for the Master Looter's table, using balances as they are right now.
function S:Rows()
    local ml = self.ml
    if not ml then return {} end
    local guildBis = {}
    for _, group in ipairs(SL.Split(ml.bis or "", ";")) do
        local class = group:match("^([^:]+):")
        if class then guildBis[class] = true end
    end
    local rows = {}
    for name, bid in pairs(ml.bids) do
        local _, _, pr, cp = SL.epgp:Get(name)
        rows[#rows + 1] = {
            name = name, type = bid.type, amount = bid.amount, roll = bid.roll, pr = pr, cp = cp,
            class = bid.class, bis = bid.personal or (bid.class and guildBis[bid.class]) or false,
        }
    end
    return S.Rank(rows)
end

function S:Recommended()
    local first = self:Rows()[1]
    if first and first.type ~= "PASS" then return first end
    return nil
end

-- bids, passes, waiting (have the addon, no answer yet), silent (no sign of the addon)
function S:Counts()
    local ml = self.ml
    local bids, passes, waiting, silent = 0, 0, 0, 0
    if not ml then return 0, 0, 0, 0 end
    for _, bid in pairs(ml.bids) do
        if bid.type == "PASS" then passes = passes + 1 else bids = bids + 1 end
    end
    for name in pairs(ml.expected) do
        if not ml.bids[name] then
            if ml.seen[name] then waiting = waiting + 1 else silent = silent + 1 end
        end
    end
    return bids, passes, waiting, silent
end

function S:Close()
    local ml = self.ml
    if not ml or ml.state ~= "open" then return end
    ml.state = "closed"
    SL.Comms:Send("GROUP", nil, "CLOSE", ml.id)
    SL:Fire("SESSION_ML")
end

function S:Reopen()
    local ml = self.ml
    if not ml or ml.state ~= "closed" then return end
    local duration = SL.settings.bidDuration or 30
    ml.state = "open"
    ml.endsAt = GetTime() + duration
    SL.Comms:Send("GROUP", nil, "REOPEN", ml.id, duration)
    SL:Fire("SESSION_ML")
end

-- Abandons the session without touching any balance; the item returns to the queue.
function S:Cancel()
    local ml = self.ml
    if not ml or not (ml.state == "open" or ml.state == "closed") then return end
    ml.state = "cancelled"
    ml.entry.status = "queued"
    SL.Comms:Send("GROUP", nil, "CANCEL", ml.id)
    self.ml = nil
    SL:Fire("SESSION_ML")
    SL:Fire("QUEUE")
end

local function chat(text)
    local channel = SL.Group:Channel()
    if not channel or not SL.settings.announce then
        SL.Print(text)
        return
    end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    local ok = pcall(send, "[Synister Loot] " .. text, channel)
    if not ok then SL.Print(text) end
end

local function itemLink(ml)
    return ml.entry.link or SL.Items.Info(ml.itemID).display
end

-- Ends the session with nobody receiving the item (no bids, banked, disenchanted).
function S:NoAward(note)
    local ml = self.ml
    if not ml or not (ml.state == "open" or ml.state == "closed") then return end
    ml.state = "skipped"
    ml.entry.status = "skipped"
    ml.entry.note = note ~= "" and note or nil
    if self:Recommended() then
        chat(itemLink(ml) .. " was not awarded" .. (note and note ~= "" and (" - " .. note) or "") .. ".")
    else
        chat("No bids received for " .. itemLink(ml) .. ".")
    end
    SL.Comms:Send("GROUP", nil, "CANCEL", ml.id)
    self.ml = nil
    SL:Fire("SESSION_ML")
    SL:Fire("QUEUE")
end

-- Sets an item aside without bidding on it (skip, disenchant, guild bank).
function S:Dispose(entry, label)
    if not entry then return end
    if self.ml and self.ml.entry == entry then return self:NoAward(label) end
    if entry.status ~= "queued" then return end
    entry.status = "skipped"
    entry.note = label
    chat((entry.link or SL.Items.Info(entry.itemID).display) .. ": " .. label .. ".")
    SL:Fire("QUEUE")
end

-- Names still expected to answer: waiting (addon seen, no answer yet), silent (no sign of the addon).
function S:Outstanding()
    local waiting, silent = {}, {}
    local ml = self.ml
    if ml then
        for name in pairs(ml.expected) do
            if not ml.bids[name] then
                local list = ml.seen[name] and waiting or silent
                list[#list + 1] = name
            end
        end
        table.sort(waiting)
        table.sort(silent)
    end
    return waiting, silent
end

-- The line announced when an item is awarded. pr is the winner's PR after the award.
function S.AwardText(name, bidType, amount, link, pr)
    if bidType == "COS" then
        return string.format("%s wins %s - Cosmetic | %d CP spent", name, link, amount)
    end
    return string.format("%s wins %s - %s | +%d GP | New PR: %s", name, link, S.TYPE_LABEL[bidType], amount,
        SL.FormatPR(pr))
end

local function finalize(ml, bid, amount, reason)
    if ml.state ~= "awarding" then return end
    ml.state = "awarded" -- set first: an award can never be charged twice
    local tx, err = SL.epgp:AwardItem(bid.name, bid.type, amount, ml.itemID, SL.me, reason)
    if not tx then SL.Print("The award was not recorded: " .. tostring(err)) end
    ml.entry.status = "awarded"
    ml.entry.winner = bid.name
    local link = itemLink(ml)
    chat(S.AwardText(bid.name, bid.type, amount, link, SL.epgp:PR(bid.name)))
    SL.Comms:Send("GROUP", nil, "RESULT", ml.id, bid.name, bid.type, amount)
    S.ml = nil
    SL:Fire("SESSION_ML")
    SL:Fire("QUEUE")
end

-- Awards the item to a bidder. Choosing anyone but the recommended winner needs a reason.
function S:Award(name, reason)
    local ml = self.ml
    if not ml then return nil, "No active session." end
    if ml.state == "open" then self:Close() end
    if ml.state ~= "closed" then return nil, "This item is already being awarded." end
    local bid = ml.bids[name]
    if not bid or bid.type == "PASS" then return nil, "That player did not bid." end
    local recommended = self:Recommended()
    reason = SL.Clean(reason or "", 100)
    if recommended and recommended.name ~= name and reason == "" then
        return nil, "Enter a reason to override the recommended winner."
    end
    local amount
    if bid.type == "COS" then
        local _, _, _, cp = SL.epgp:Get(name)
        if bid.amount > cp then return nil, name .. " no longer has enough Cosmetic Points." end
        amount = bid.amount
    else
        amount = S.Cost(ml.cost, bid.type, SL.settings)
    end
    ml.state = "awarding"
    SL:Fire("SESSION_ML")
    local function abort()
        if ml.state == "awarding" then
            ml.state = "closed"
            SL:Fire("SESSION_ML")
        end
    end
    SL.Loot:Give(ml.entry, name, function(result, why)
        if result == true then
            finalize(ml, bid, amount, reason)
        elseif result == "manual" then
            SL.Confirm(string.format("%s\n\nRecord the award to %s anyway and hand the item over yourself?", why, name),
                function() finalize(ml, bid, amount, reason) end, abort)
        else
            SL.Confirm(string.format("%s\n\nRecord the award to %s anyway?", why, name),
                function() finalize(ml, bid, amount, reason) end, abort)
        end
    end)
    return true
end

----------------------------------------------------------------------
-- Player side
----------------------------------------------------------------------
local function fromAuthority(sender)
    return SL.Group:IsLootAuthority(sender)
end

local function onStart(fields, sender, rawSender)
    if not fromAuthority(sender) then
        SL.Debug("ignored START from", sender)
        return
    end
    local itemID = tonumber(fields[2])
    local cost, duration = tonumber(fields[3]), tonumber(fields[4])
    if not itemID or not cost or not duration then return end
    duration = math.max(5, math.min(600, duration))
    S.cur = {
        id = fields[1], itemID = itemID, cost = cost, bis = fields[5] or "",
        cosmeticOnly = fields[6] == "1",
        msCost = tonumber(fields[7]) or cost, osCost = tonumber(fields[8]) or SL.Round(cost / 2),
        ml = sender, mlRaw = rawSender, state = "open", endsAt = GetTime() + duration,
    }
    SL.Items.Info(itemID) -- start loading the item
    SL.Comms:Send("WHISPER", rawSender, "SEEN", fields[1])
    SL:Fire("SESSION_PLAYER", "start")
end

local function current(fields, sender)
    local cur = S.cur
    if cur and cur.id == fields[1] and cur.ml == sender then return cur end
    return nil
end

local function onClose(fields, sender)
    local cur = current(fields, sender)
    if not cur then return end
    cur.state = "closed"
    SL:Fire("SESSION_PLAYER", "close")
end

local function onReopen(fields, sender)
    local cur = current(fields, sender)
    if not cur then return end
    cur.state = "open"
    cur.endsAt = GetTime() + math.max(5, math.min(600, tonumber(fields[2]) or 30))
    SL:Fire("SESSION_PLAYER", "start")
end

local function onCancel(fields, sender)
    local cur = current(fields, sender)
    if not cur then return end
    cur.state = "cancelled"
    SL:Fire("SESSION_PLAYER", "end")
end

local function onResult(fields, sender)
    local cur = current(fields, sender)
    if not cur then return end
    cur.state = "awarded"
    cur.winner, cur.winType, cur.winAmount = fields[2], fields[3], tonumber(fields[4]) or 0
    SL:Fire("SESSION_PLAYER", "end")
end

local function onAck(fields, sender)
    local cur = S.cur
    if not cur or cur.id ~= fields[1] or cur.ml ~= sender then return end
    cur.pending = nil
    if fields[3] and fields[3] ~= "" then
        cur.error = fields[3]
    else
        cur.error = nil
        cur.confirmed = fields[2]
    end
    SL:Fire("SESSION_PLAYER", "ack")
end

-- What this character may do with the current item: canGear, reason.
function S:MyEligibility()
    local cur = self.cur
    if not cur then return false end
    if cur.cosmeticOnly then return false, "This item is open to Cosmetic bids only." end
    if not SL.settings.strictEligibility then return true end
    return SL.Items.Eligible(cur.itemID, SL.myClass)
end

function S:PersonalBis(itemID)
    if not SL.bis or not SL.me then return false end
    for _, m in ipairs(SL.bis:Find(itemID, SL.settings.bisPhase or nil, SL.me)) do
        if m.scope == "personal" then return true end
    end
    return false
end

function S:Submit(bidType, amount)
    local cur = self.cur
    if not cur or cur.state ~= "open" then return nil, "Bidding is not open." end
    if not TYPE_ORDER[bidType] then return nil, "Choose a response." end
    amount = tonumber(amount) or 0
    if bidType == "MS" or bidType == "OS" then
        local ok, why = self:MyEligibility()
        if not ok then return nil, why end
        amount = 0
    elseif bidType == "COS" then
        local _, _, _, cp = SL.epgp:Get(SL.me)
        local ok, why = S.CheckCosmetic(amount, cp, SL.settings)
        if not ok then return nil, (why:gsub("the bidder has", "you have")) end
    end
    cur.pending = bidType
    cur.error = nil
    SL.Comms:Send("WHISPER", cur.mlRaw, "BID", cur.id, bidType, amount, self:PersonalBis(cur.itemID) and 1 or 0)
    local id = cur.id
    SL.After(5, function()
        local now = S.cur
        if now and now.id == id and now.pending == bidType then
            now.pending = nil
            now.error = "No confirmation from the Master Looter. Submit again."
            SL:Fire("SESSION_PLAYER", "ack")
        end
    end)
    SL:Fire("SESSION_PLAYER", "ack")
    return true
end

function S:OnInit()
    local C = SL.Comms
    C:Register("START", onStart)
    C:Register("CLOSE", onClose)
    C:Register("REOPEN", onReopen)
    C:Register("CANCEL", onCancel)
    C:Register("RESULT", onResult)
    C:Register("ACK", onAck)
    C:Register("BID", onBid)
    C:Register("SEEN", onSeen)
end

function S:OnLogin()
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(0.5, function()
            local ml = S.ml
            if ml and ml.state == "open" and GetTime() >= ml.endsAt then S:Close() end
        end)
    end
end
