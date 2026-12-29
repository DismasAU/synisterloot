-- Main window (design: UX Pass/Standings.dc.html): Standings, Loot, Raid, History, BiS, Settings.
local _, SL = ...
local W = SL.W
local C = W.C
local Main = SL:NewModule("MainWindow")

local DOT = " \194\183 "
local WIDTH, HEIGHT = 940, 600
local PW, PH = 908, 490 -- content area

local frame
local panels, tabs = {}, {}
local current = "Standings"
local sortKey = "pr"
local search = ""
local selectedTx
local historyFilter

local ORDER = { "Standings", "Loot", "Raid", "Attendance", "History", "Alts", "BiS", "Settings" }
local SUBTITLE = {
    Standings = "Fair loot. Rewarded effort. Guild progression.",
    Loot = "Loot awards",
    Raid = "Raid points",
    History = "Every change, newest first",
    Attendance = "Who was at which raid",
    Alts = "Mains and alts",
    BiS = "BiS Manager",
    Settings = "Settings",
}
local ALIAS = { Officer = "Raid" }
-- Tabs only officers get. Members never see them.
local OFFICER_TABS = { Raid = true, Settings = true }
local function allowed(name) return not OFFICER_TABS[name] or SL.Guild:CanWrite() end
local function shown(widget, on)
    if not widget then return end
    if on then widget:Show() else widget:Hide() end
end

local STAND_COLS = { { 50, "RIGHT" }, { 230 }, { 140 }, { 138 }, { 90, "RIGHT" }, { 90, "RIGHT" }, { 90, "RIGHT" },
    { 80, "RIGHT" } }
local STAND_KEYS = { nil, "name", nil, nil, "ep", "gp", "pr", "cp" }
local HIST_COLS = { { 110 }, { 84 }, { 170 }, { 150 }, { 394 } }
local LOOT_COLS = { { 110 }, { 330 }, { 190 }, { 130 }, { 148, "RIGHT" } }
local KIND_LABEL = { EP = "EP", GP = "GP", CP = "CP", ADJ = "Adjust", AWARD = "Loot", DECAY = "Decay", REV = "Reversal" }

local function className(file)
    if not file then return "" end
    local names = LOCALIZED_CLASS_NAMES_MALE
    return names and names[file] or (file:sub(1, 1) .. file:sub(2):lower())
end

local function when(t)
    return date and date("%d %b %H:%M", t) or tostring(t)
end

----------------------------------------------------------------------
-- Standings
----------------------------------------------------------------------
local function buildStandings(p)
    W.Label(p, "Guild standings", 0, -2, 400, "h1")
    W.Label(p, "Find", 668, -8, 30, "muted")
    local find = W.Edit(p, 200, 708, -1, false, "Character or class")
    find.onChange = function(self)
        search = (self:GetText() or ""):lower()
        if p.refresh then p.refresh() end
    end

    local head
    p.list, head = W.Table(p, STAND_COLS, { "#", "Character", "Class", "Rank", "EP", "GP", "PR", "CP" }, PW, 423, 28,
        0, -40,
        function(row)
            W.Style(row.cells[2], "strong")
            row:SetScript("OnClick", function(self)
                historyFilter = self.item.name
                Main:Show("History")
            end)
        end,
        function(row, m)
            local c = row.cells
            c[1]:SetText(tostring(m.place))
            W.Colour(c[1], C.muted)
            local extra = ""
            if m.stray then
                extra = "  " .. W.Hex(C.orange) .. "alt holding points: link it again|r"
            elseif m.alts and #m.alts > 0 then
                extra = "  " .. W.Hex(C.dim) .. "+" .. #m.alts .. (#m.alts == 1 and " alt" or " alts") .. "|r"
            end
            c[2]:SetText(SL.ClassColor(m.class, m.name) .. extra)
            c[3]:SetText(className(m.class))
            c[4]:SetText(m.rank)
            W.Colour(c[4], C.muted)
            c[5]:SetText(SL.FormatInt(m.ep))
            c[6]:SetText(SL.FormatInt(m.gp))
            c[7]:SetText(SL.FormatPR(m.pr))
            W.Colour(c[7], C.gold)
            c[8]:SetText(SL.FormatInt(m.cp))
            W.Colour(c[8], C.teal)
            if m.name == SL.epgp:Main(SL.me) then row.selected:Show() else row.selected:Hide() end
        end,
        function(index)
            if STAND_KEYS[index] then
                sortKey = STAND_KEYS[index]
                Main:Refresh()
            end
        end)
    p.footLeft = W.Label(p, "", 0, -472, 500, "muted")
    local right = W.Label(p, "Click a column to sort" .. DOT .. "click a character for their history", 408, -472, 500,
        "muted")
    right:SetJustifyH("RIGHT")

    p.refresh = function()
        local all = SL.epgp:Standings(sortKey)
        local rows = {}
        for i, m in ipairs(all) do
            m.place = i
            m.rank = SL.Guild:RankName(m.name)
            m.alts = SL.Alts:Of(m.name)
            if search == "" or m.name:lower():find(search, 1, true)
                or table.concat(m.alts, "\n"):lower():find(search, 1, true)
                or className(m.class):lower():find(search, 1, true) then
                rows[#rows + 1] = m
            end
        end
        p.list:SetData(rows)
        for i, key in ipairs(STAND_KEYS) do
            if key == sortKey then head:Mark(i) end
        end
        p.footLeft:SetText(string.format("PR = EP \195\183 GP%sGP includes %s Base GP%s%d members", DOT,
            SL.FormatInt(SL.settings.baseGP or 0), DOT, #all))
    end
end

----------------------------------------------------------------------
-- Loot: every item awarded
----------------------------------------------------------------------
local function buildLoot(p)
    W.Label(p, "Loot awards", 0, -2, 400, "h1")
    p.openMaster = W.Button(p, "Open Master Looter window", 210, PW - 210, -1, function() SL.MasterWindow:Show() end)
    p.list = W.Table(p, LOOT_COLS, { "When", "Item", "Winner", "Bid", "Cost" }, PW, 423, 28, 0, -40,
        function(row)
            row:SetScript("OnEnter", function(self) if self.item.i then W.ItemTooltip(self, self.item.i) end end)
            row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        end,
        function(row, tx)
            local c = row.cells
            local who, amounts = SL.EPGP.Describe(tx)
            c[1]:SetText(when(tx.t))
            W.Colour(c[1], C.muted)
            c[2]:SetText(tx.i and SL.Items.Info(tx.i).display or "")
            c[3]:SetText(who)
            c[4]:SetText(tx.b and (SL.Session.TYPE_LABEL[tx.b] or tx.b) or "")
            W.Colour(c[4], W.TONE[tx.b] or C.text)
            c[5]:SetText(amounts)
        end)
    p.foot = W.Label(p, "", 0, -472, PW, "muted")
    p.refresh = function()
        shown(p.openMaster, SL.Loot:CanMaster())
        local officer = SL.Guild:CanWrite()
        shown(p.reasonLabel, officer)
        shown(p.reason, officer)
        shown(p.reverse, officer)
        local rows = {}
        for _, tx in ipairs(SL.epgp:History()) do
            if tx.k == "AWARD" and #rows < 400 then rows[#rows + 1] = tx end
        end
        p.list:SetData(rows)
        p.foot:SetText(#rows == 0 and "No loot has been awarded yet."
            or (#rows .. " awards" .. DOT .. "reverse a mistaken award from the History tab"))
    end
end

----------------------------------------------------------------------
-- History
----------------------------------------------------------------------
local function txText(tx)
    local who, amounts = SL.EPGP.Describe(tx)
    local detail = tx.r or ""
    if tx.i then
        local info = SL.Items.Info(tx.i)
        local label = tx.b and (SL.Session.TYPE_LABEL[tx.b] or tx.b) or ""
        detail = info.display .. (label ~= "" and (" (" .. label .. ")") or "")
            .. (detail ~= "" and (" - " .. detail) or "")
    end
    if tx.by and tx.by ~= "" then detail = detail .. "  " .. W.Hex(C.dim) .. "by " .. tx.by .. "|r" end
    return who, amounts, detail
end

local function buildHistory(p)
    p.title = W.Label(p, "History", 0, -2, 500, "h1")
    p.clear = W.Button(p, "Show everyone", 130, PW - 130, -1, function()
        historyFilter = nil
        Main:Refresh()
    end, "ghost")
    p.list = W.Table(p, HIST_COLS, { "When", "Type", "Who", "Change", "Detail" }, PW, 395, 28, 0, -40,
        function(row)
            row:SetScript("OnClick", function(self)
                selectedTx = self.item
                Main:Refresh()
            end)
        end,
        function(row, tx)
            local c = row.cells
            local who, amounts, detail = txText(tx)
            c[1]:SetText(when(tx.t))
            W.Colour(c[1], C.muted)
            c[2]:SetText(KIND_LABEL[tx.k] or tx.k)
            c[3]:SetText(who)
            c[4]:SetText(amounts)
            c[5]:SetText(detail)
            if tx == selectedTx then row.selected:Show() else row.selected:Hide() end
        end)
    p.reasonLabel = W.Label(p, "Reason", 0, -452, 50, "muted")
    p.reason = W.Edit(p, 380, 54, -445, false, "Why is this entry being reversed?")
    p.message = W.Label(p, "", 444, -452, 270, "muted")
    p.reverse = W.Button(p, "Reverse selected entry", 180, PW - 180, -445, function()
        if not selectedTx then return p.message:SetText("Select an entry first.") end
        if not SL.Guild:CanWrite() then return p.message:SetText("Only officers can reverse entries.") end
        local reason = SL.Clean(p.reason:GetText(), 100)
        if reason == "" then return p.message:SetText("Enter a reason for the reversal.") end
        local ok, why = SL.epgp:Reverse(selectedTx.a, selectedTx.s, SL.me, reason)
        p.message:SetText(ok and "Entry reversed." or why)
        if ok then p.reason:SetText("") end
    end)
    p.refresh = function()
        local rows = {}
        for _, tx in ipairs(SL.epgp:History()) do
            if #rows >= 400 then break end
            local match = not historyFilter
            if historyFilter then
                for _, d in ipairs(tx.d or {}) do
                    if d.n == historyFilter then match = true end
                end
            end
            if match then rows[#rows + 1] = tx end
        end
        p.list:SetData(rows)
        p.title:SetText(historyFilter and ("History" .. DOT .. historyFilter) or "History")
        if historyFilter then p.clear:Show() else p.clear:Hide() end
    end
end

----------------------------------------------------------------------
-- Raid: officer point changes
----------------------------------------------------------------------
local function buildRaid(p)
    p.message = W.Label(p, "", 0, -468, PW, "muted")
    W.Colour(p.message, C.gold)
    local function say(text) p.message:SetText(text or "") end
    local function guard()
        if SL.Guild:CanWrite() then return true end
        say("Only officers (guild rank " .. (SL.settings.officerRank or 1) .. " or higher) can change points.")
        return false
    end
    local function section(title, detail, y)
        local box = W.Box(p, PW, 108, 0, y, C.card, C.line)
        W.Label(box, title, 14, -12, 500, "h2")
        box.detail = W.Label(box, detail, 14, -34, PW - 28, "muted")
        return box
    end

    -- Raid tracking
    local t = section("Raid tracking", "", 0)
    t:SetHeight(118)
    W.Label(t, "Standby", 14, -84, 60, "muted")
    local standby = W.Edit(t, 170, 74, -77, false, "Guild member's name")
    local function toggleStandby()
        local ok, message = SL.Raid:ToggleStandby(standby:GetText())
        if ok then standby:SetText("") end
        say(message)
    end
    standby:SetScript("OnEnterPressed", function(self)
        toggleStandby()
        self:ClearFocus()
    end)
    W.Button(t, "Add or remove", 120, 252, -77, toggleStandby)
    W.Button(t, "Clear", 60, 378, -77, function()
        local _, message = SL.Raid:ClearStandby()
        say(message)
    end, "ghost")
    p.standbyText = W.Label(t, "", 452, -84, PW - 466 - 194, "muted")
    p.versionButton = W.Button(t, "Version check", 180, PW - 194, -77, function()
        local _, message = SL.Version:Check()
        say(message)
    end)
    SL:Listen("VERSION", function(summary) say(summary) end)
    p.raidText = t.detail
    p.raidText:SetWidth(690)
    p.raidButton = W.Button(t, "Start raid", 180, PW - 194, -24, function()
        if not guard() then return end
        if SL.Raid:Active() then
            SL.Confirm("End the raid? Boss kills will stop awarding EP.", function()
                local ok, err = SL.Raid:End()
                say(ok and "Raid ended." or err)
            end)
            return
        end
        local bonus, size = SL.Raid:StartPlan()
        SL.Confirm(string.format("Start the raid?%s Every boss kill then awards %d EP automatically.",
            bonus > 0 and string.format(" %d attendance EP goes to the %d group member(s) now.", bonus, size) or "",
            SL.settings.epBoss or 0), function()
            local ok, err = SL.Raid:Start()
            say(ok and "Raid started. Boss kills now award EP on their own." or err)
        end)
    end, "primary")
    SL:Listen("RAID", function() if p.refresh and p:IsShown() then p.refresh() end end)

    local a = section("Award to everyone in your group", "For anything the tracker does not cover: a wipe or a bonus. Standby is not included.", -130)
    W.Label(a, "EP", 14, -72, 24, "muted")
    local ep = W.Edit(a, 70, 38, -65, true)
    W.Label(a, "CP", 124, -72, 24, "muted")
    local cp = W.Edit(a, 70, 148, -65, true)
    W.Label(a, "Reason", 236, -72, 50, "muted")
    local reason = W.Edit(a, 400, 290, -65, false, "Boss kill, attendance, standby...")
    W.Button(a, "Award to group", 180, PW - 194, -65, function()
        if not guard() then return end
        local names = SL.Group:Names()
        local e, c = tonumber(ep:GetText()) or 0, tonumber(cp:GetText()) or 0
        local why = SL.Clean(reason:GetText(), 100)
        if e <= 0 and c <= 0 then return say("Enter an EP or CP amount.") end
        if why == "" then return say("Enter a reason.") end
        if e > 0 then SL.epgp:AwardEP(names, e, why, SL.me) end
        if c > 0 then SL.epgp:AwardCP(names, c, why, SL.me) end
        say(string.format("Awarded %d EP and %d CP to %d group member(s).", e, c, #names))
    end, "primary")

    local b = section("Adjust one character", "Use negative numbers to subtract. Every adjustment is recorded with its reason.",
        -250)
    W.Label(b, "Name", 14, -72, 40, "muted")
    local name = W.Edit(b, 150, 52, -65)
    W.Label(b, "EP", 214, -72, 24, "muted")
    local aep = W.Edit(b, 60, 236, -65)
    W.Label(b, "GP", 306, -72, 24, "muted")
    local agp = W.Edit(b, 60, 328, -65)
    W.Label(b, "CP", 398, -72, 24, "muted")
    local acp = W.Edit(b, 60, 420, -65)
    local areason = W.Edit(b, 216, 490, -65, false, "Reason")
    W.Button(b, "Apply adjustment", 180, PW - 194, -65, function()
        if not guard() then return end
        local who = SL.CleanName(name:GetText())
        if not who then return say("Enter a character name.") end
        local known = SL.MatchName(who, SL.db.members) or SL.MatchName(who, SL.Group.members)
            or SL.MatchName(who, SL.Guild.ranks)
        who = known or who
        local why = SL.Clean(areason:GetText(), 100)
        if why == "" then return say("Enter a reason.") end
        local ok, err = SL.epgp:Adjust(who, tonumber(aep:GetText()) or 0, tonumber(agp:GetText()) or 0,
            tonumber(acp:GetText()) or 0, why, SL.me)
        say(ok and ("Adjusted " .. who .. (known and "." or " (new member record created).")) or err)
    end)

    local d = section("Decay", "", -370)
    d:SetHeight(76)
    p.decayText = d.detail
    p.decayText:SetWidth(600)
    W.Button(d, "Apply decay now", 180, PW - 194, -24, function()
        if not guard() then return end
        local pct = SL.settings.decayPercent or 0
        SL.Confirm(string.format("Apply %d%% decay to every member's EP%s?", pct,
            SL.settings.decayGP and " and gear GP" or ""), function()
            local ok, err = SL.epgp:Decay(SL.me)
            say(ok and "Decay applied." or err)
        end)
    end)


    p.refresh = function()
        local waiting = SL.Raid:Standby()
        if #waiting == 0 then
            p.standbyText:SetText(string.format("Nobody on standby. They earn %d%% of raid-start and boss-kill EP.",
                SL.settings.standbyPercent or 0))
            W.Colour(p.standbyText, C.muted)
        else
            p.standbyText:SetText(#waiting .. " on standby: " .. table.concat(waiting, ", "))
            W.Colour(p.standbyText, C.text)
        end
        local raid = SL.Raid:Active()
        if raid then
            p.raidText:SetText(string.format("Tracking since %s%s%d boss kill(s)%s%d EP awarded. Each kill awards %d EP.",
                date and date("%H:%M", raid.start) or "?", DOT, raid.kills, DOT, raid.ep, SL.settings.epBoss or 0))
            W.Colour(p.raidText, C.green)
            p.raidButton:SetText("End raid")
        elseif SL.Raid.other then
            p.raidText:SetText(SL.Raid.other .. " is tracking this raid. Boss kills award EP from their client.")
            W.Colour(p.raidText, C.gold)
            p.raidButton:SetText("Start raid")
        else
            p.raidText:SetText(string.format(
                "Start when the raid begins: %d attendance EP to the group, then %d EP for every boss kill, automatically.",
                SL.settings.epAttendance or 0, SL.settings.epBoss or 0))
            W.Colour(p.raidText, C.muted)
            p.raidButton:SetText("Start raid")
        end
        p.decayText:SetText(string.format("%d%% of EP%s. Base GP is never decayed.", SL.settings.decayPercent or 0,
            SL.settings.decayGP and " and gear GP" or ""))
        if ep:GetText() == "" then ep:SetText(tostring(SL.settings.epAttendance or 100)) end
    end
end

----------------------------------------------------------------------
-- Settings
----------------------------------------------------------------------
-- label, setting, hint, minimum, maximum, whole numbers only
local RULES = {
    { "Base GP", "baseGP", "added to everyone's GP", 1, 1000000, true },
    { "Main Spec cost", "msMult", "x the item's GP cost", 0, 10 },
    { "Off Spec cost", "osMult", "x the item's GP cost", 0, 10 },
    { "Bid timer", "bidDuration", "seconds", 5, 600, true },
    { "Officer rank", "officerRank", "0 = guild master", 0, 9, true },
    { "Decay", "decayPercent", "percent", 0, 100 },
    { "Cosmetic minimum bid", "cpMinBid", "CP", 0, 1000000, true },
    { "Cosmetic bid step", "cpIncrement", "CP", 1, 1000000, true },
    { "Raid start EP", "epAttendance", "to the group at raid start", 0, 1000000, true },
    { "Boss kill EP", "epBoss", "to the group per boss", 0, 1000000, true },
    { "Boss kill CP", "cpBoss", "to the group per boss", 0, 1000000, true },
    { "Loot quality queued", "minQuality", "3 = rare, 4 = epic", 0, 5, true },
    { "Standby share", "standbyPercent", "percent of raid EP", 0, 100 },
}

local OPTIONS = {
    { "closeEarly", "Close bidding once everyone has answered" },
    { "announce", "Announce awards in raid chat" },
    { "strictEligibility", "Block Main and Off Spec bids on unusable items" },
    { "bossPrompt", "Offer to award EP after a boss kill" },
    { "sessionPrompt", "Ask the Master Looter to use Synister Loot each raid" },
    { "decayGP", "Decay reduces gear GP as well as EP" },
    { "standbyWhisper", "Guild members can whisper \"standby\" to join standby" },
    { "epgpWhisper", "Answer a whispered \"epgp\" with that member's EP, GP and PR" },
    { "testMode", "Test mode: bidding without a master-loot raid" },
}

local SLOT_NAMES = {
    INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder", INVTYPE_CLOAK = "Back",
    INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest (robe)", INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands",
    INVTYPE_WAIST = "Waist", INVTYPE_LEGS = "Legs", INVTYPE_FEET = "Feet", INVTYPE_FINGER = "Finger",
    INVTYPE_TRINKET = "Trinket", INVTYPE_WEAPON = "One-hand", INVTYPE_WEAPONMAINHAND = "Main hand",
    INVTYPE_WEAPONOFFHAND = "Off hand", INVTYPE_2HWEAPON = "Two-hand", INVTYPE_SHIELD = "Shield",
    INVTYPE_HOLDABLE = "Held in off hand", INVTYPE_RANGED = "Bow", INVTYPE_RANGEDRIGHT = "Gun, crossbow, wand",
    INVTYPE_THROWN = "Thrown", INVTYPE_RELIC = "Relic",
}

local function shown(n)
    if n == nil then return "" end
    return tostring(n)
end

local function buildSettings(p)
    p.message = W.Label(p, "", 0, -456, PW, "muted")
    local function say(text, bad)
        p.message:SetText(text or "")
        W.Colour(p.message, bad and (C.orange or C.gold) or C.gold)
    end
    local fields = {}

    -- A value box that saves on Enter or when you click away, and reverts on Escape or bad input.
    -- officersOnly = false lets anyone edit (officerRank only decides whom this client trusts).
    local function field(parent, x, y, width, name, get, put, low, high, whole, officersOnly)
        local e = W.Edit(parent, width, x, y)
        e:SetHeight(24)
        if e.SetJustifyH then e:SetJustifyH("RIGHT") end
        e.get, e.officersOnly = get, officersOnly
        e.onCancel = function(self) self:SetText(shown(get())) end
        e.onCommit = function(self)
            local text = (self:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
            local n = tonumber(text)
            if text == "" or n == get() then self:SetText(shown(get())) return end
            if officersOnly and not SL.Guild:CanWrite() then
                self:SetText(shown(get()))
                return say("Only officers can change guild rules.", true)
            end
            if not n or n < low or n > high or (whole and n ~= math.floor(n)) then
                self:SetText(shown(get()))
                return say(string.format("%s needs a %s from %s to %s.", name, whole and "whole number" or "number",
                    shown(low), shown(high)), true)
            end
            local ok, err = put(n)
            self:SetText(shown(get()))
            if not ok then return say(err or "That value was not saved.", true) end
            say(name .. " set to " .. shown(n) .. ".")
        end
        fields[#fields + 1] = e
        return e
    end

    local box = W.Box(p, 446, 424, 0, 0, C.card, C.line)
    local title = W.Label(box, "Guild rules", 14, -12, 300, "h2")
    local hint = W.Label(box, "", 14, -34, 418, "muted")
    local rulesPane = CreateFrame("Frame", nil, box)
    rulesPane:SetAllPoints(box)
    local pricePane = CreateFrame("Frame", nil, box)
    pricePane:SetAllPoints(box)
    pricePane:Hide()

    for i, rule in ipairs(RULES) do
        local y = -62 - (i - 1) * 28
        local key = rule[2]
        W.Label(rulesPane, rule[1], 14, y - 4, 180, "body")
        local note = W.Label(rulesPane, rule[3], 196, y - 5, 146, "small")
        W.Colour(note, C.dim)
        field(rulesPane, 352, y, 80, rule[1], function() return SL.settings[key] end,
            function(n) return SL.Config:Set(key, n) end, rule[4], rule[5], rule[6], key ~= "officerRank")
    end

    for i, slot in ipairs(SL.Items.SLOT_ORDER) do
        local column, row = (i - 1) % 2, math.floor((i - 1) / 2)
        local x, y = 14 + column * 216, -62 - row * 28
        local name = SLOT_NAMES[slot] or slot:gsub("INVTYPE_", "")
        W.Label(pricePane, name, x, y - 4, 132, "body")
        field(pricePane, x + 138, y, 64, name .. " GP cost",
            function() return SL.Items.Price(slot, nil, SL.settings) end,
            function(n)
                return SL.Config:Set("p:" .. slot, (n ~= SL.Items.SLOT_PRICES[slot]) and n or nil)
            end, 0, 1000000, true, true)
    end

    local showPrices = false
    local swap
    local function layout()
        if showPrices then rulesPane:Hide() pricePane:Show() else pricePane:Hide() rulesPane:Show() end
        title:SetText(showPrices and "GP cost by slot" or "Guild rules")
        swap:SetText(showPrices and "Guild rules" or "GP cost by slot")
        local can = SL.Guild:CanWrite()
        hint:SetText(not can and "Only officers can change these."
            or "Click a value, type the new one, press Enter.")
    end
    swap = W.Button(box, "GP cost by slot", 130, 302, -10, function()
        showPrices = not showPrices
        layout()
    end, nil, 24)

    local sync = W.Box(p, 446, 122, 462, 0, C.card, C.line)
    W.Label(sync, "Sync", 14, -12, 300, "h2")
    p.syncText = W.Para(sync, "", 14, -34, 418)
    p.wipe = W.Button(sync, "Wipe history", 110, 322, -82, function()
        if not SL.Guild:IsMaster(SL.me) then return say("Only the guild master can wipe history.") end
        SL.Confirm("Delete every record in History for the whole guild? Loot history and attendance go with it. "
            .. "Current standings are kept. This cannot be undone.", function()
            local dropped, carried = SL.Sync:Wipe(true)
            if dropped then
                say(("History wiped: %d record(s) removed, %d standing(s) carried over."):format(dropped, carried))
            else
                say(carried)
            end
        end)
    end)
    W.Button(sync, "Sync now", 110, 14, -82, function()
        SL.Guild:Request()
        SL.Sync:Hello(true)
        say("Asked online guild members for anything this client is missing.")
    end)
    W.Button(sync, "Export and backup", 180, 133, -82, function() SL.ExportWindow:Show() end)

    local opts = W.Box(p, 446, 202, 462, -134, C.card, C.line)
    W.Label(opts, "Options", 14, -12, 300, "h2")
    p.options = {}
    for i, option in ipairs(OPTIONS) do
        local key, text = option[1], option[2]
        local check
        check = W.Check(opts, text, 14, -36 - (i - 1) * 18, function(_, on)
            if key ~= "testMode" and not SL.Guild:CanWrite() then
                check:SetChecked(SL.settings[key] and true or false)
                return say("Only officers can change guild rules.", true)
            end
            if key == "testMode" then
                SL.settings[key] = on
            else
                local ok, err = SL.Config:Set(key, on)
                if not ok then
                    check:SetChecked(SL.settings[key] and true or false)
                    return say(err, true)
                end
            end
            say(text .. ": " .. (on and "on" or "off") .. "."
                .. ((key == "testMode" and on) and " Awards still change real points; reverse them in History." or ""))
            SL:Fire("STANDINGS")
        end)
        p.options[key] = check
    end

    local look = W.Box(p, 446, 76, 462, -348, C.card, C.line)
    W.Label(look, "Windows", 14, -12, 300, "h2")
    W.Button(look, "Reset window positions", 180, 14, -38, function()
        W.ResetWindows()
        say("Windows moved back to their default positions.")
    end)
    p.fonts = W.Check(look, "Use the game's own font", 212, -44, function(_, on)
        if type(SynisterLootDB) == "table" then SynisterLootDB.plainFonts = on or nil end
        say("Type /reload to apply the font change.")
    end)

    W.Label(p, "Rules and prices are shared with every officer and member online; the newest change wins."
        .. DOT .. "One item's price: /sl itemgp", 0, -434, PW, "muted")

    SL:Listen("SETTINGS", function(sender, count)
        say(string.format("%d setting(s) updated by %s.", count or 0, tostring(sender)))
    end)

    p.refresh = function()
        local can = SL.Guild:CanWrite()
        for _, e in ipairs(fields) do
            if not e.slFocus then e:SetText(shown(e.get())) end
            local open = can or not e.officersOnly
            e:EnableMouse(open)
            e:SetAlpha(open and 1 or 0.55)
        end
        for key, check in pairs(p.options) do
            check:SetChecked(SL.settings[key] and true or false)
            if can or key == "testMode" then check:Enable() else check:Disable() end
        end
        shown(p.wipe, SL.Guild:IsMaster(SL.me))
        p.fonts:SetChecked(W.PlainFonts())
        p.syncText:SetText(string.format("%d ledger entries%sguild: %s\nYou are %s.", SL.epgp:Count(), DOT,
            tostring(SL.guildKey), SL.Guild:CanWrite() and "an officer" or "a member (read only)"))
        layout()
    end
end

----------------------------------------------------------------------
-- Attendance: raids on the left, the people in the selected one on the right
----------------------------------------------------------------------
local RAID_COLS = { { 150 }, { 90, "RIGHT" }, { 80, "RIGHT" }, { 80, "RIGHT" } }
local WHO_COLS = { { 200 }, { 130 }, { 90 }, { 76, "RIGHT" } }
local SUMMARY_RAIDS = 20

local function buildAttendance(p)
    local picked -- nil = the summary row
    W.Label(p, "Raids", 0, -2, 300, "h1")
    p.title = W.Label(p, "", 412, -6, 496, "h2")
    p.raids = W.Table(p, RAID_COLS, { "Raid", "Boss kills", "Raiders", "Standby" }, 400, 420, 26, 0, -34,
        function(row)
            row:SetScript("OnClick", function(self)
                picked = self.item.raid and self.item.raid.start or nil
                p.refresh()
            end)
        end,
        function(row, item)
            local c = row.cells
            local raid = item.raid
            if raid then
                c[1]:SetText(when(raid.start))
                c[2]:SetText(tostring(raid.kills))
                c[3]:SetText(tostring(raid.raiders))
                c[4]:SetText(tostring(raid.standbyCount))
                W.Colour(c[1], C.text)
            else
                c[1]:SetText("Last " .. item.count .. " raids")
                c[2]:SetText("")
                c[3]:SetText("")
                c[4]:SetText("")
                W.Colour(c[1], C.gold)
            end
            if row.selected then
                if (raid and raid.start or nil) == picked then row.selected:Show() else row.selected:Hide() end
            end
        end)
    p.people = W.Table(p, WHO_COLS, { "Character", "Present", "Standby", "EP" }, 496, 420, 26, 412, -34, nil,
        function(row, d)
            local c = row.cells
            c[1]:SetText(d.name)
            c[2]:SetText(d.presentText)
            c[3]:SetText(d.standbyText)
            c[4]:SetText(SL.FormatInt(d.ep))
            W.Colour(c[2], d.good and C.green or C.text)
            W.Colour(c[3], C.muted)
        end)
    p.foot = W.Label(p, "", 0, -472, PW - 200, "muted")
    -- The selected raid's loot (or the latest raid's), in the CSV layout OXM.gg imports.
    p.lootButton = W.Button(p, "Export loot for OXM", 180, PW - 180, -462, function()
        local raids = SL.Attendance:Raids()
        local raid
        for _, r in ipairs(raids) do
            if r.start == picked then raid = r end
        end
        raid = raid or raids[1]
        if not raid then return end
        local text, count = SL.Backup:RaidLoot(raid)
        SL.ExportWindow:ShowText(text, string.format("%d item(s) from the raid on %s, in RCLootCouncil CSV. "
            .. "Ctrl+C to copy, then paste it into OXM.gg's Import Loot Data box.", count, when(raid.start)))
    end, "primary")

    p.refresh = function()
        local raids = SL.Attendance:Raids()
        local summary, count = SL.Attendance:Summary(SUMMARY_RAIDS)
        local items = {}
        if #raids > 0 then items[1] = { count = count } end
        local chosen
        for _, raid in ipairs(raids) do
            items[#items + 1] = { raid = raid }
            if raid.start == picked then chosen = raid end
        end
        if not chosen then picked = nil end
        p.raids:SetData(items)

        local rows = {}
        if chosen then
            p.title:SetText(string.format("%s%s%d boss kill(s)%sstarted by %s", when(chosen.start), DOT, chosen.kills,
                DOT, chosen.by))
            for _, person in ipairs(SL.Attendance:People(chosen)) do
                rows[#rows + 1] = {
                    name = person.name, ep = person.ep,
                    presentText = person.inRaid and string.format("%d / %d kills%s", person.present, chosen.kills,
                        person.onTime and "" or " (late)") or "-",
                    standbyText = person.standby > 0 and (person.standby .. (person.standby == 1 and " kill" or " kills"))
                        or (person.inRaid and "" or "at start only"),
                    good = person.inRaid and person.present == chosen.kills,
                }
            end
        else
            p.title:SetText(#raids > 0 and ("Attendance over the last " .. count .. " raid(s)") or "")
            for _, person in ipairs(summary) do
                rows[#rows + 1] = {
                    name = person.name, ep = person.ep,
                    presentText = string.format("%d / %d raids (%d%%)", person.total, count, person.percent),
                    standbyText = person.standby > 0 and (person.standby .. " on standby") or "",
                    good = person.percent >= 75,
                }
            end
        end
        p.people:SetData(rows)
        if #raids > 0 then p.lootButton:Show() else p.lootButton:Hide() end
        p.foot:SetText(#raids == 0
            and "No raids yet. Press Start raid on the Raid tab; boss kills are then recorded here automatically."
            or (#raids .. " raid(s)" .. DOT .. "click a raid for who was there" .. DOT
                .. "alts count as their main" .. DOT .. "reversed awards are left out"))
    end
end

----------------------------------------------------------------------
-- Alts: which characters share a main's points
----------------------------------------------------------------------
local ALT_COLS = { { 280 }, { 280 }, { 110, "RIGHT" }, { 110, "RIGHT" }, { 96, "RIGHT" } }

local function buildAlts(p)
    local picked
    local function say(text, bad)
        p.message:SetText(text or "")
        W.Colour(p.message, bad and C.orange or C.gold)
    end
    local box = W.Box(p, PW, 108, 0, 0, C.card, C.line)
    W.Label(box, "Link an alt to a main", 14, -12, 500, "h2")
    W.Label(box, "An alt shares its main's EP, GP and CP: it bids with the main's priority, and what it earns or is "
        .. "charged goes to the main.", 14, -34, PW - 28, "muted")
    W.Label(box, "Alt", 14, -72, 30, "muted")
    local alt = W.Edit(box, 220, 44, -65, false, "Alt's name")
    W.Label(box, "Main", 284, -72, 36, "muted")
    local main = W.Edit(box, 220, 322, -65, false, "Main's name")
    local function link()
        local ok, message = SL.Alts:Link(alt:GetText(), main:GetText())
        if ok then
            alt:SetText("")
            main:SetText("")
        end
        say(message, not ok)
    end
    main:SetScript("OnEnterPressed", function(self)
        link()
        self:ClearFocus()
    end)
    W.Button(box, "Link alt", 180, PW - 194, -65, link, "primary")

    p.list = W.Table(p, ALT_COLS, { "Alt", "Main", "EP", "GP", "PR" }, PW, 312, 26, 0, -120,
        function(row)
            row:SetScript("OnClick", function(self)
                picked = self.item.alt
                p.refresh()
            end)
        end,
        function(row, link)
            local c = row.cells
            local ep, gp, pr = SL.epgp:Get(link.main)
            c[1]:SetText(link.alt)
            c[2]:SetText(link.main)
            c[3]:SetText(SL.FormatInt(ep))
            c[4]:SetText(SL.FormatInt(gp))
            c[5]:SetText(SL.FormatPR(pr))
            W.Colour(c[5], C.gold)
            if row.selected then
                if link.alt == picked then row.selected:Show() else row.selected:Hide() end
            end
        end)
    p.linkBox = box
    p.unlink = W.Button(p, "Unlink selected", 150, 0, -442, function()
        if not picked then return say("Select a link in the list first.", true) end
        local ok, message = SL.Alts:Unlink(picked)
        if ok then picked = nil end
        say(message, not ok)
    end, "ghost")
    p.message = W.Label(p, "", 164, -449, PW - 164, "muted")
    p.foot = W.Label(p, "", 0, -474, PW, "muted")

    p.refresh = function()
        local officer = SL.Guild:CanWrite()
        shown(p.linkBox, officer)
        shown(p.unlink, officer)
        -- Without the link box the list moves up to the top of the tab.
        p.list:ClearAllPoints()
        p.list:SetPoint("TOPLEFT", p, "TOPLEFT", 0, officer and -120 or 0)
        local rows = SL.Alts:List()
        p.list:SetData(rows)
        p.foot:SetText(string.format("%d alt(s) linked%s%s", #rows, DOT, SL.Guild:CanWrite()
            and "links are shared with the guild; unlinking leaves the points with the main"
            or "alts share their main's points"))
    end
end

----------------------------------------------------------------------
local BUILDERS = {
    Standings = buildStandings,
    Loot = buildLoot,
    Raid = buildRaid,
    History = buildHistory,
    Attendance = buildAttendance,
    Alts = buildAlts,
    Settings = buildSettings,
    BiS = function(p)
        local inner = SL.BiSPanel:Build(p)
        p.refresh = inner.refresh
    end,
}

local function build()
    local f = W.Window("SynisterLootMainWindow", SUBTITLE.Standings, WIDTH, HEIGHT, true, { "CENTER", "CENTER", 120, 0 })
    f.slGroup = "panel"
    frame = f
    -- Tab bar
    local bar = f:CreateTexture(nil, "BORDER")
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -W.HEADER - 1)
    bar:SetSize(WIDTH - 2, 36)
    bar:SetColorTexture(C.card[1], C.card[2], C.card[3], 1)
    W.Divider(f, 1, -W.HEADER - 37, WIDTH - 2)
    local x = 14
    for _, name in ipairs(ORDER) do
        local tab = W.Tab(f, name, x, -W.HEADER - 1, function()
            current = name
            Main:Refresh()
        end)
        tabs[name] = tab
        x = x + (tab:GetWidth() or 90) + 4
    end
end

function Main:Refresh()
    if not frame or not frame:IsShown() then return end
    if not allowed(current) then current = "Standings" end
    local x = 14
    for _, name in ipairs(ORDER) do
        local tab = tabs[name]
        if allowed(name) then
            tab:ClearAllPoints()
            tab:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -W.HEADER - 1)
            tab:Show()
            x = x + (tab:GetWidth() or 90) + 4
        else
            tab:Hide()
        end
    end
    for name, tab in pairs(tabs) do tab:SetSelected(name == current) end
    frame:SetSubtitle(SUBTITLE[current])
    if SL.Comms.Pending and SL.Comms:Pending() > 0 then
        frame.pill:Set("Syncing", "gold")
    else
        frame.pill:Set("Synced", "green")
    end
    local panel = panels[current]
    if not panel then
        panel = CreateFrame("Frame", nil, frame)
        panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -W.HEADER - 52)
        panel:SetSize(PW, PH)
        panels[current] = panel
        BUILDERS[current](panel)
    end
    for name, other in pairs(panels) do
        if name == current then other:Show() else other:Hide() end
    end
    if panel.refresh then panel.refresh() end
end

function Main:Show(tab)
    if not frame then build() end
    tab = ALIAS[tab] or tab
    if tab and BUILDERS[tab] then current = tab end
    frame:Show()
    self:Refresh()
end

function Main:Current() return current end

function Main:Toggle()
    if frame and frame:IsShown() then frame:Hide() else self:Show() end
end

function Main:OnInit()
    local function refresh() Main:Refresh() end
    SL:Listen("STANDINGS", refresh)
    SL:Listen("DB_CHANGED", refresh)
    SL:Listen("GUILD", refresh)
    SL:Listen("GROUP", refresh)
end
