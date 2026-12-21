-- The Master Looter's window (design: UX Pass/MasterLooter.dc.html):
-- loot queue on the left, the current item's bids and the award on the right.
local _, SL = ...
local W = SL.W
local C = W.C
local Master = SL:NewModule("MasterWindow")

local DOT = " \194\183 "
local frame
local selectedEntry   -- queue entry shown on the right
local selectedBidder  -- bidder picked instead of the recommended one
local overriding = false

local STATUS = { queued = "Queued", bidding = "Bidding", awarded = "Awarded", skipped = "No award" }
local BID_COLS = { { 176 }, { 112 }, { 112 }, { 96, "RIGHT" }, { 86, "RIGHT" }, { 62 } }
local RIGHT_X, RIGHT_W = 278, 646

local function entryName(entry)
    local info = SL.Items.Info(entry.itemID)
    return info.name or ("Item " .. entry.itemID), info
end

local function className(file)
    if not file then return "" end
    local names = LOCALIZED_CLASS_NAMES_MALE
    return names and names[file] or (file:sub(1, 1) .. file:sub(2):lower())
end

local function build()
    local f = W.Window("SynisterLootMasterWindow", "Master Looter", 940, 610, true, { "CENTER", "CENTER", 120, 0 })
    f.slGroup = "panel"
    frame = f

    ------------------------------------------------------------------ queue
    f.queueHead = W.Caps(f, "Loot queue", 14, -60, 234)
    f.queue = W.List(f, 234, 392, 60, 14, -80,
        function(row)
            local card = W.Box(row, 234, 54, 0, 0, C.card, C.line)
            card:EnableMouse(false)
            row.card = card
            row.name = W.Label(card, "", 12, -9, 210, "h2")
            row.sub = W.Label(card, "", 12, -31, 150, "small")
            row.status = W.Label(card, "", 150, -31, 72, "small")
            row.status:SetJustifyH("RIGHT")
            row:SetScript("OnClick", function(self)
                selectedEntry = self.item
                selectedBidder, overriding = nil, false
                Master:Refresh()
            end)
            row:SetScript("OnEnter", function(self) W.ItemTooltip(self, self.item.itemID) end)
            row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        end,
        function(row, entry)
            local name, info = entryName(entry)
            row.name:SetText(name)
            row.name:SetTextColor(SL.Items.QualityColour(info))
            local kind = info.subType or ""
            local cost = SL.Items.DefaultCost(entry.itemID)
            row.sub:SetText((kind ~= "" and (kind .. DOT) or "") .. cost .. " GP")
            local status = entry.note or STATUS[entry.status] or entry.status
            if entry.winner then status = entry.winner end
            row.status:SetText(status)
            W.Colour(row.status, entry.status == "bidding" and C.gold or C.muted)
            local on = entry == selectedEntry
            row.card:SetColours(on and C.raised or C.card, on and C.gold or C.line)
        end, true)

    W.Caps(f, "This item instead", 14, -486, 234)
    local function dispose(label)
        return function()
            if not selectedEntry then return end
            SL.Session:Dispose(selectedEntry, label)
            selectedBidder, overriding = nil, false
            Master:Refresh()
        end
    end
    f.skip = W.Button(f, "Skip", 62, 14, -504, dispose("Skipped"))
    f.disenchant = W.Button(f, "Disenchant", 88, 81, -504, dispose("Disenchant"))
    f.bank = W.Button(f, "Guild bank", 80, 174, -504, dispose("Guild bank"))
    W.Button(f, "Clear finished", 114, 14, -540, function()
        for i = #SL.Loot.queue, 1, -1 do
            local status = SL.Loot.queue[i].status
            if status == "awarded" or status == "skipped" then table.remove(SL.Loot.queue, i) end
        end
        selectedEntry = nil
        Master:Refresh()
    end, "ghost")
    f.remove = W.Button(f, "Remove", 114, 134, -540, function()
        if selectedEntry and selectedEntry.status ~= "bidding" then
            SL.Loot:Remove(selectedEntry)
            selectedEntry = nil
            Master:Refresh()
        end
    end, "ghost")
    W.Label(f, "Add by hand:  /sl add [item link]", 14, -580, 240, "small")
    W.Divider(f, 262, -W.HEADER, 610 - W.HEADER - 1, true)

    ------------------------------------------------------------------ item
    local x = RIGHT_X
    f.item = W.Label(f, "", x, -58, 330, "h1")
    f.summary = W.Label(f, "", x, -84, 340, "muted")
    f.timer = W.Progress(f, 100, x + 364, -74)
    f.left = W.Label(f, "", x + 470, -67, 56, "muted")
    f.left:SetJustifyH("RIGHT")
    f.closeBid = W.Button(f, "Close bidding", 110, x + 536, -60, function() SL.Session:Close() end, nil, 30)

    ------------------------------------------------------------------ decision card
    local card = W.Box(f, RIGHT_W, 72, x, -110, C.raised, C.gold)
    f.card = card
    card.head = W.Caps(card, "", 14, -10, 300)
    card.title = W.Label(card, "", 14, -25, 320, "h1")
    card.detail = W.Label(card, "", 14, -49, 330, "muted")
    card.award = W.Button(card, "Award", 160, RIGHT_W - 174, -16, function()
        local best = SL.Session:Recommended()
        local target = selectedBidder or (best and best.name)
        if not target then return end
        local ok, why = SL.Session:Award(target, overriding and f.reason:GetText() or "")
        f.message:SetText(ok and "" or (why or ""))
    end, "primary", 40)
    -- A long name is cut with "..." instead of running past the button's edges.
    card.award.text:SetWidth(148)
    card.award.text:SetWordWrap(false)
    card.override = W.Button(card, "Override with reason", 140, RIGHT_W - 322, -16, function()
        overriding = not overriding
        if not overriding then selectedBidder = nil end
        Master:Refresh()
    end, "ghost", 40)
    -- Before bidding starts the same card holds the start controls.
    card.costLabel = W.Label(card, "GP cost", 14, -40, 50, "muted")
    f.cost = W.Edit(card, 64, 66, -33, true)
    f.cosmetic = W.Check(card, "Cosmetic bids only", 150, -39)
    card.start = W.Button(card, "Start bidding", 160, RIGHT_W - 174, -16, function()
        if not selectedEntry then return end
        local ok, why = SL.Session:Start(selectedEntry, tonumber(f.cost:GetText()) or 0, f.cosmetic:GetChecked())
        f.message:SetText(ok and "" or (why or ""))
    end, "primary", 40)

    ------------------------------------------------------------------ bids
    f.bids = W.Table(f, BID_COLS, { "Player", "Class", "Bid", "PR / CP", "Cost", "BiS" }, RIGHT_W, 212, 30,
        x, -194,
        function(row)
            W.Style(row.cells[1], "strong")
            row:SetScript("OnClick", function(self)
                if self.item.type == "PASS" then return end
                local best = SL.Session:Recommended()
                if best and best.name == self.item.name then
                    selectedBidder, overriding = nil, false
                else
                    selectedBidder, overriding = self.item.name, true
                end
                Master:Refresh()
            end)
        end,
        function(row, bid)
            local c = row.cells
            local ml = SL.Session.ml
            local pass = bid.type == "PASS"
            c[1]:SetText(bid.name)
            c[2]:SetText(className(bid.class))
            c[3]:SetText(SL.Session.TYPE_LABEL[bid.type] or bid.type)
            W.Colour(c[3], W.TONE[bid.type] or C.text)
            if bid.type == "COS" then
                c[4]:SetText(bid.amount .. " CP")
                c[5]:SetText(bid.amount .. " CP")
            elseif pass then
                c[4]:SetText("")
                c[5]:SetText("")
            else
                c[4]:SetText(SL.FormatPR(bid.pr) .. (bid.tied and ("  (roll " .. tostring(bid.roll) .. ")") or ""))
                c[5]:SetText(ml and (SL.Session.Cost(ml.cost, bid.type, SL.settings) .. " GP") or "")
            end
            c[6]:SetText(pass and "" or (bid.bis and "Yes" or "No"))
            W.Colour(c[6], bid.bis and C.text or C.muted)
            W.Colour(c[1], pass and C.muted or C.text)
            W.Colour(c[2], pass and C.muted or C.text)
            local best = SL.Session:Recommended()
            local target = selectedBidder or (best and best.name)
            if not pass and bid.name == target then row.selected:Show() else row.selected:Hide() end
        end)

    f.waitLabel = W.Label(f, "Awaiting response", x, -420, 110, "muted")
    f.waiting = W.Chips(f, RIGHT_W - 116, x + 116, -416, 1)

    f.reasonLabel = W.Label(f, "Override reason", x, -456, 100, "muted")
    f.reason = W.Edit(f, 300, x + 104, -449, false, "Why this player instead?")
    f.message = W.Label(f, "", x + 414, -456, 232, "muted")
    W.Colour(f.message, C.red)

    local chat = W.Box(f, RIGHT_W, 50, x, -490, C.card, C.card)
    W.Caps(chat, "Raid chat on award", 12, -8, 300)
    f.preview = W.Label(chat, "", 12, -25, RIGHT_W - 24, "muted")
    W.Colour(f.preview, C.orange)

    f.reopen = W.Button(f, "Reopen bidding", 120, x, -556, function() SL.Session:Reopen() end, "ghost")
    f.cancel = W.Button(f, "Cancel session", 120, x + 126, -556, function() SL.Session:Cancel() end, "ghost")
    W.Label(f, "Cancel puts the item back in the queue and changes no points.", x + 258, -563, 388, "small")

    local elapsed = 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.1 then return end
        elapsed = 0
        Master:Tick()
    end)
end

local function setEnabled(button, on)
    if on then button:Enable() else button:Disable() end
end

local function setShown(region, on)
    if on then region:Show() else region:Hide() end
end

function Master:Tick()
    if not frame then return end
    local f = frame
    local ml = SL.Session.ml
    if not ml then
        f.timer:Hide()
        f.left:SetText("")
        return
    end
    local bids, passes, waiting, silent = SL.Session:Counts()
    local text = string.format("%d bids%s%d passes%s%d awaiting response", bids, DOT, passes, DOT, waiting)
    if silent > 0 then text = text .. DOT .. silent .. " without the addon" end
    f.summary:SetText(text)
    f.timer:Show()
    if ml.state == "open" then
        local remaining = math.max(0, ml.endsAt - GetTime())
        ml.span = math.max(ml.span or 0, remaining, 1)
        f.timer:Set(remaining / ml.span, remaining <= 5 and C.red or C.gold)
        f.left:SetText(math.ceil(remaining) .. "s left")
    else
        f.timer:Set(0)
        f.left:SetText(ml.state == "awarding" and "Awarding" or "Closed")
    end
end

function Master:Refresh()
    if not frame or not frame:IsShown() then return end
    local f = frame
    local card = f.card
    local ml = SL.Session.ml
    local queue = SL.Loot.queue

    if ml then
        selectedEntry = ml.entry
    elseif selectedEntry then
        local found = false
        for _, entry in ipairs(queue) do if entry == selectedEntry then found = true end end
        if not found then selectedEntry = nil end
    end
    if not selectedEntry then
        for _, entry in ipairs(queue) do
            if entry.status == "queued" then
                selectedEntry = entry
                break
            end
        end
    end
    f.queueHead:SetText("Loot queue" .. DOT .. #queue .. (#queue == 1 and " item" or " items"))
    f.queue:SetData(queue)

    local entry = selectedEntry
    local busy = SL.Session:IsBusy()
    local live = ml ~= nil and (ml.state == "open" or ml.state == "closed")
    if entry then
        local name, info = entryName(entry)
        f.item:SetText(name)
        f.item:SetTextColor(SL.Items.QualityColour(info))
        if f.shownEntry ~= entry then
            f.shownEntry = entry
            f.cost:SetText(tostring(ml and ml.entry == entry and ml.cost or SL.Items.DefaultCost(entry.itemID)))
            f.cosmetic:SetChecked(false)
            f.reason:SetText("")
            f.message:SetText("")
        end
        if not ml then f.summary:SetText(SL.Items.Describe(info)) end
    else
        f.item:SetText("No item selected")
        W.Colour(f.item, C.muted)
        f.summary:SetText("Loot appears here when you open a corpse as Master Looter.")
        f.shownEntry = nil
    end
    local canDispose = entry ~= nil and ((ml and ml.entry == entry and live) or (not ml and entry.status == "queued"))
    setEnabled(f.skip, canDispose)
    setEnabled(f.disenchant, canDispose)
    setEnabled(f.bank, canDispose)
    setEnabled(f.remove, entry ~= nil and entry.status ~= "bidding")
    setShown(f.closeBid, ml ~= nil)
    setEnabled(f.closeBid, ml ~= nil and ml.state == "open")

    -- Bids, with ties marked so the roll that decided them is shown.
    local rows = SL.Session:Rows()
    for i, row in ipairs(rows) do
        local other = rows[i + 1]
        if other and other.type == row.type and row.type ~= "PASS" and row.type ~= "COS" and other.pr == row.pr then
            row.tied, other.tied = true, true
        end
    end
    local best = SL.Session:Recommended()
    if selectedBidder and not (ml and ml.bids[selectedBidder] and ml.bids[selectedBidder].type ~= "PASS") then
        selectedBidder = nil
    end
    if not ml then selectedBidder, overriding = nil, false end
    f.bids:SetData(rows)

    -- Decision card
    local starting = not ml
    setShown(card.costLabel, starting and entry ~= nil)
    setShown(f.cost, starting and entry ~= nil)
    setShown(f.cosmetic, starting and entry ~= nil)
    setShown(f.cosmetic.label, starting and entry ~= nil)
    setShown(card.start, starting)
    setShown(card.award, not starting)
    setShown(card.override, not starting)
    setShown(card.title, not starting or entry == nil)
    setShown(card.detail, not starting or entry == nil)
    local target, targetBid
    if starting then
        card:SetColours(C.card, C.line)
        W.Colour(card.head, C.muted)
        if entry and entry.status == "queued" then
            card.head:SetText("Ready to bid")
        elseif entry then
            card.head:SetText(entry.note or STATUS[entry.status] or "")
            card.title:SetText(entry.winner and ("Awarded to " .. entry.winner) or "This item is finished")
            card.detail:SetText("Select another item from the queue.")
            setShown(card.title, true)
            setShown(card.detail, true)
            setShown(card.costLabel, false)
            setShown(f.cost, false)
            setShown(f.cosmetic, false)
            setShown(f.cosmetic.label, false)
        else
            card.head:SetText("Waiting for loot")
            card.title:SetText("Nothing in the queue")
            card.detail:SetText("Add an item with /sl add to try it out.")
        end
        setEnabled(card.start, entry ~= nil and entry.status == "queued" and not busy)
    else
        card:SetColours(C.raised, C.gold)
        W.Colour(card.head, C.gold)
        target = selectedBidder or (best and best.name)
        for _, row in ipairs(rows) do if row.name == target then targetBid = row end end
        if targetBid then
            local label = SL.Session.TYPE_LABEL[targetBid.type]
            local isOverride = best and targetBid.name ~= best.name
            card.head:SetText(isOverride and "Override - reason required" or "Recommended winner")
            card.title:SetText(targetBid.name .. DOT .. label)
            if targetBid.type == "COS" then
                card.detail:SetText("Highest Cosmetic bid" .. DOT .. targetBid.amount .. " CP")
            else
                local cost = SL.Session.Cost(ml.cost, targetBid.type, SL.settings)
                local why = isOverride and "Chosen by the Master Looter"
                    or (targetBid.tied and ("Tied on PR, won the roll with " .. tostring(targetBid.roll))
                    or ("Highest " .. label .. " PR"))
                card.detail:SetText(string.format("%s%s+%d GP%sPR %s to %s", why, DOT, cost, DOT,
                    SL.FormatPR(targetBid.pr), SL.FormatPR(SL.epgp:PRAfter(targetBid.name, cost))))
            end
        else
            card.head:SetText(overriding and "Override - click a bidder below" or "Recommended winner")
            card.title:SetText("No bids yet")
            card.detail:SetText("Waiting for the raid to respond.")
        end
        -- First name only: the full name is already in the card beside the button.
        card.award:SetText(target and ("Award to " .. (target:match("^(%S+)") or target)) or "Award")
        setEnabled(card.award, live and target ~= nil)
        setEnabled(card.override, live and #rows > 0)
        card.override:SetText(overriding and "Use recommended" or "Override with reason")
    end

    -- Awaiting response
    local waiting, silent = SL.Session:Outstanding()
    local chips = {}
    for i = 1, math.min(#waiting, 5) do chips[#chips + 1] = { waiting[i] } end
    if #waiting > 5 then chips[#chips + 1] = { "+" .. (#waiting - 5) .. " more", "muted" } end
    if #silent > 0 then chips[#chips + 1] = { #silent .. " without the addon", "muted" } end
    setShown(f.waitLabel, ml ~= nil)
    if ml and #chips == 0 then chips[1] = { "Everyone has answered", "muted" } end
    f.waiting:Set(chips)

    setShown(f.reasonLabel, overriding)
    setShown(f.reason, overriding)

    -- What raid chat will say
    if targetBid and ml then
        local link = ml.entry.link or SL.Items.Info(ml.itemID).display
        local amount, pr
        if targetBid.type == "COS" then
            amount = targetBid.amount
        else
            amount = SL.Session.Cost(ml.cost, targetBid.type, SL.settings)
            pr = SL.epgp:PRAfter(targetBid.name, amount)
        end
        f.preview:SetText("[Synister Loot] " .. SL.Session.AwardText(targetBid.name, targetBid.type, amount, link, pr))
    else
        f.preview:SetText(SL.settings.announce and "The award is announced here once a winner is chosen."
            or "Announcements are off. Turn them on in Settings.")
    end

    setEnabled(f.reopen, ml ~= nil and ml.state == "closed")
    setEnabled(f.cancel, live)
    self:Tick()
end

function Master:Show()
    if not frame then build() end
    frame:Show()
    self:Refresh()
end

function Master:Toggle()
    if frame and frame:IsShown() then frame:Hide() else self:Show() end
end

function Master:OnInit()
    SL:Listen("QUEUE", function() Master:Refresh() end)
    SL:Listen("QUEUE_NEW", function() Master:Show() end)
    SL:Listen("SESSION_ML", function() Master:Refresh() end)
    SL:Listen("STANDINGS", function() Master:Refresh() end)
    SL:On("GET_ITEM_INFO_RECEIVED", function() Master:Refresh() end)
end
