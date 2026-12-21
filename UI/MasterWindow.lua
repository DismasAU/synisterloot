-- The Master Looter's window: loot queue on the left, the current item's bids on the right.
local _, SL = ...
local W = SL.W
local Master = SL:NewModule("MasterWindow")

local frame
local selectedEntry   -- queue entry shown on the right
local selectedBidder  -- row the Master Looter clicked (override)

local STATUS = { queued = "Queued", bidding = "Bidding", awarded = "Awarded", skipped = "No award" }
local BID_COLS = { { 140 }, { 70 }, { 80 }, { 70, "RIGHT" }, { 46, "RIGHT" }, { 40, "CENTER" } }

local function entryText(entry)
    return entry.link or SL.Items.Info(entry.itemID).display
end

local function build()
    local f = W.Window("SynisterLootMasterWindow", "Synister Loot - Master Looter", 760, 470, true,
        { "CENTER", "CENTER", 200, 0 })
    f.slGroup = "panel"
    frame = f

    ------------------------------------------------------------------ queue
    W.Label(f, "Loot queue", 14, -38, 200, "GameFontNormal")
    f.queue = W.List(f, 226, 330, 32, 12, -58,
        function(row)
            W.Columns(row, { { 222 } })
            row.cells[1]:ClearAllPoints()
            row.cells[1]:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -3)
            row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            row.sub:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -17)
            row:SetScript("OnClick", function(self)
                selectedEntry = self.item
                selectedBidder = nil
                Master:Refresh()
            end)
            row:SetScript("OnEnter", function(self) W.ItemTooltip(self, self.item.itemID) end)
            row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        end,
        function(row, entry)
            row.cells[1]:SetText(entryText(entry))
            local sub = STATUS[entry.status] or entry.status
            if entry.winner then sub = sub .. ": " .. entry.winner end
            row.sub:SetText(sub)
            if entry == selectedEntry then row.selected:Show() else row.selected:Hide() end
        end)
    W.Button(f, "Clear finished", 110, 12, -396, function()
        for i = #SL.Loot.queue, 1, -1 do
            local status = SL.Loot.queue[i].status
            if status == "awarded" or status == "skipped" then table.remove(SL.Loot.queue, i) end
        end
        selectedEntry = nil
        Master:Refresh()
    end)
    W.Button(f, "Remove", 80, 128, -396, function()
        if selectedEntry and selectedEntry.status ~= "bidding" then
            SL.Loot:Remove(selectedEntry)
            selectedEntry = nil
            Master:Refresh()
        end
    end)
    local hint = W.Label(f, "Add an item by hand:  /sl add [item link]", 14, -428, 250)
    hint:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3])

    ------------------------------------------------------------------ item
    local x = 280
    f.item = W.Label(f, "Select an item from the queue.", x, -38, 460, "GameFontNormal")
    W.Label(f, "GP cost", x, -64, 60)
    f.cost = W.Edit(f, 60, x + 54, -60, true)
    f.cosmetic = W.Check(f, "Cosmetic bids only", x + 140, -58)
    f.start = W.Button(f, "Start bidding", 130, x + 330, -59, function()
        if not selectedEntry then return end
        local ok, why = SL.Session:Start(selectedEntry, tonumber(f.cost:GetText()) or 0, f.cosmetic:GetChecked())
        if not ok then f.message:SetText(why or "") else f.message:SetText("") end
    end)
    f.summary = W.Label(f, "", x, -92, 460)
    f.bisLine = W.Label(f, "", x, -108, 460)

    ------------------------------------------------------------------ bids
    local head = CreateFrame("Frame", nil, f)
    head:SetSize(446, 16)
    head:SetPoint("TOPLEFT", f, "TOPLEFT", x, -128)
    W.Columns(head, BID_COLS, "GameFontDisableSmall")
    for i, text in ipairs({ "Player", "Class", "Bid", "PR / CP", "Roll", "BiS" }) do head.cells[i]:SetText(text) end

    f.bids = W.List(f, 446, 190, 18, x, -146,
        function(row)
            W.Columns(row, BID_COLS)
            row:SetScript("OnClick", function(self)
                if self.item.type ~= "PASS" then
                    selectedBidder = self.item.name
                    Master:Refresh()
                end
            end)
        end,
        function(row, bid)
            local c = row.cells
            c[1]:SetText(SL.ClassColor(bid.class, bid.name))
            c[2]:SetText(bid.class and (bid.class:sub(1, 1) .. bid.class:sub(2):lower()) or "")
            c[3]:SetText(SL.Session.TYPE_LABEL[bid.type] or bid.type)
            if bid.type == "COS" then
                c[4]:SetText(bid.amount .. " CP")
            elseif bid.type == "PASS" then
                c[4]:SetText("-")
            else
                c[4]:SetText(SL.FormatPR(bid.pr))
            end
            c[5]:SetText(bid.type == "PASS" and "" or tostring(bid.roll))
            c[6]:SetText(bid.type == "PASS" and "" or (bid.bis and "|cff66e673Yes|r" or "No"))
            local dim = bid.type == "PASS" and 0.5 or 1
            for i = 2, 6 do c[i]:SetTextColor(dim, dim, dim) end
            if bid.name == selectedBidder then row.selected:Show() else row.selected:Hide() end
        end)

    f.recommend = W.Label(f, "", x, -344, 460, "GameFontHighlight")
    W.Label(f, "Override reason", x, -368, 100)
    f.reason = W.Edit(f, 340, x + 100, -364)

    f.close = W.Button(f, "Close bidding", 105, x, -396, function() SL.Session:Close() end)
    f.reopen = W.Button(f, "Reopen", 70, x + 109, -396, function() SL.Session:Reopen() end)
    f.cancel = W.Button(f, "Cancel", 70, x + 183, -396, function() SL.Session:Cancel() end)
    f.noAward = W.Button(f, "No award", 80, x + 257, -396, function()
        SL.Session:NoAward(f.reason:GetText())
        f.reason:SetText("")
    end)
    f.award = W.Button(f, "Award", 300, x, -424, function()
        local target = selectedBidder
        if not target then
            local best = SL.Session:Recommended()
            target = best and best.name
        end
        if not target then return end
        local ok, why = SL.Session:Award(target, f.reason:GetText())
        if not ok then f.message:SetText(why or "") else f.message:SetText("") end
    end)
    f.message = W.Label(f, "", x + 306, -422, 150)
    f.message:SetTextColor(W.RED[1], W.RED[2], W.RED[3])

    local elapsed = 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.25 then return end
        elapsed = 0
        Master:Tick()
    end)
end

local function setEnabled(button, on)
    if on then button:Enable() else button:Disable() end
end

function Master:Tick()
    if not frame then return end
    local ml = SL.Session.ml
    if not ml then
        frame.summary:SetText("")
        return
    end
    local bids, passes, waiting, silent = SL.Session:Counts()
    local state
    if ml.state == "open" then
        state = "|cff66e673Open " .. math.max(0, math.ceil(ml.endsAt - GetTime())) .. "s|r"
    elseif ml.state == "awarding" then
        state = "|cffe0be78Awarding...|r"
    else
        state = "|cffe0be78Closed|r"
    end
    local text = string.format("%s   %d bids  /  %d passes  /  %d awaiting response", state, bids, passes, waiting)
    if silent > 0 then text = text .. string.format("  /  %d without the addon", silent) end
    frame.summary:SetText(text)
end

function Master:Refresh()
    if not frame or not frame:IsShown() then return end
    local f = frame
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
    f.queue:SetData(queue)

    local entry = selectedEntry
    local busy = SL.Session:IsBusy()
    if entry then
        f.item:SetText(entryText(entry))
        if f.shownEntry ~= entry then
            f.shownEntry = entry
            f.cost:SetText(tostring(ml and ml.entry == entry and ml.cost or SL.Items.DefaultCost(entry.itemID)))
            f.cosmetic:SetChecked(false)
            f.message:SetText("")
        end
    else
        f.item:SetText("Select an item from the queue.")
        f.shownEntry = nil
    end
    setEnabled(f.start, entry ~= nil and entry.status == "queued" and not busy)

    local rows = SL.Session:Rows()
    f.bids:SetData(rows)
    if ml and ml.bis ~= "" then
        f.bisLine:SetText("|cffe0be78BiS for:|r " .. ml.bis:gsub(";", "  /  "):gsub(":", " "):gsub(",", ", "))
    else
        f.bisLine:SetText("")
    end

    local best = SL.Session:Recommended()
    if selectedBidder and not (ml and ml.bids[selectedBidder] and ml.bids[selectedBidder].type ~= "PASS") then
        selectedBidder = nil
    end
    local target = selectedBidder or (best and best.name)
    if not ml then
        f.recommend:SetText("")
    elseif best then
        local detail
        if best.type == "COS" then
            detail = best.amount .. " CP"
        else
            detail = SL.Session.Cost(ml.cost, best.type, SL.settings) .. " GP, PR " .. SL.FormatPR(best.pr)
        end
        f.recommend:SetText(string.format("Recommended winner: %s - %s (%s)", best.name,
            SL.Session.TYPE_LABEL[best.type], detail))
    else
        f.recommend:SetText("No bids yet.")
    end
    f.award:SetText(target and ("Award to " .. target) or "Award")
    setEnabled(f.award, ml ~= nil and target ~= nil and (ml.state == "open" or ml.state == "closed"))
    setEnabled(f.close, ml ~= nil and ml.state == "open")
    setEnabled(f.reopen, ml ~= nil and ml.state == "closed")
    setEnabled(f.cancel, ml ~= nil and (ml.state == "open" or ml.state == "closed"))
    setEnabled(f.noAward, ml ~= nil and (ml.state == "open" or ml.state == "closed"))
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
