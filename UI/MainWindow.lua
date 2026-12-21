-- Main window: Standings, History, Officer tools and the BiS Manager.
local _, SL = ...
local W = SL.W
local Main = SL:NewModule("MainWindow")

local frame
local panels, tabs = {}, {}
local current = "Standings"
local sortKey = "pr"
local selectedTx

local STAND_COLS = { { 228 }, { 120 }, { 90, "RIGHT" }, { 90, "RIGHT" }, { 90, "RIGHT" }, { 84, "RIGHT" } }
local HIST_COLS = { { 96 }, { 64 }, { 150 }, { 120 }, { 272 } }
local KIND_LABEL = { EP = "EP", GP = "GP", CP = "CP", ADJ = "Adjust", AWARD = "Loot", DECAY = "Decay", REV = "Reversal" }

local function className(file)
    if not file then return "" end
    local names = LOCALIZED_CLASS_NAMES_MALE
    return names and names[file] or (file:sub(1, 1) .. file:sub(2):lower())
end

----------------------------------------------------------------------
local function buildStandings(p)
    local head = CreateFrame("Frame", nil, p)
    head:SetSize(708, 18)
    head:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
    local x = 0
    p.heads = {}
    for i, col in ipairs({ { "Character", "name", 228 }, { "Class", nil, 120 }, { "EP", "ep", 90 },
        { "GP", "gp", 90 }, { "PR", "pr", 90 }, { "CP", "cp", 84 } }) do
        local b = CreateFrame("Button", nil, head)
        b:SetSize(col[3], 18)
        b:SetPoint("LEFT", head, "LEFT", x, 0)
        local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", b, "LEFT", 6, 0)
        fs:SetPoint("RIGHT", b, "RIGHT", -2, 0)
        fs:SetJustifyH(i <= 2 and "LEFT" or "RIGHT")
        fs:SetText(col[1])
        b.label, b.key = fs, col[2]
        p.heads[i] = b
        if col[2] then
            b:SetScript("OnClick", function()
                sortKey = col[2]
                Main:Refresh()
            end)
        end
        x = x + col[3]
    end
    W.Divider(p, 0, -19, 708)
    p.list = W.List(p, 708, 374, 22, 0, -22,
        function(row) W.Columns(row, STAND_COLS) end,
        function(row, m)
            local c = row.cells
            c[1]:SetText(SL.ClassColor(m.class, m.name))
            c[2]:SetText(className(m.class))
            c[3]:SetText(SL.FormatInt(m.ep))
            c[4]:SetText(SL.FormatInt(m.gp))
            c[5]:SetText(SL.FormatPR(m.pr))
            c[6]:SetText(SL.FormatInt(m.cp))
            if m.name == SL.me then row.selected:Show() else row.selected:Hide() end
        end)
    p.foot = W.Caption(p, "", 0, -404, 708)
    p.refresh = function()
        for _, b in ipairs(p.heads) do
            local c = (b.key == sortKey) and W.GOLD or W.GREY
            b.label:SetTextColor(c[1], c[2], c[3])
        end
        local rows = SL.epgp:Standings(sortKey)
        p.list:SetData(rows)
        p.foot:SetText(string.format("%d members   /   Base GP %d   /   PR = EP / GP   /   click a column heading to sort",
            #rows, SL.settings.baseGP or 0))
    end
end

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
    if tx.by and tx.by ~= "" then detail = detail .. "  |cff888888by " .. tx.by .. "|r" end
    return who, amounts, detail
end

local function buildHistory(p)
    W.ColumnHead(p, HIST_COLS, { "When", "Type", "Who", "Change", "Detail" }, 0, 0, 708)
    p.list = W.List(p, 708, 330, 22, 0, -22,
        function(row)
            W.Columns(row, HIST_COLS)
            row:SetScript("OnClick", function(self)
                selectedTx = self.item
                Main:Refresh()
            end)
        end,
        function(row, tx)
            local c = row.cells
            local who, amounts, detail = txText(tx)
            c[1]:SetText(date and date("%d %b %H:%M", tx.t) or tostring(tx.t))
            c[2]:SetText(KIND_LABEL[tx.k] or tx.k)
            c[3]:SetText(who)
            c[4]:SetText(amounts)
            c[5]:SetText(detail)
            if tx == selectedTx then row.selected:Show() else row.selected:Hide() end
        end)
    W.Divider(p, 0, -358, 708)
    W.Caption(p, "Reason", 0, -375, 50)
    p.reason = W.Edit(p, 456, 54, -370)
    p.message = W.Caption(p, "", 0, -402, 708)
    p.reverse = W.Button(p, "Reverse selected entry", 180, 528, -369, function()
        if not selectedTx then return p.message:SetText("Select an entry first.") end
        if not SL.Guild:CanWrite() then return p.message:SetText("Only officers can reverse entries.") end
        local reason = SL.Clean(p.reason:GetText(), 100)
        if reason == "" then return p.message:SetText("Enter a reason for the reversal.") end
        local ok, why = SL.epgp:Reverse(selectedTx.a, selectedTx.s, SL.me, reason)
        p.message:SetText(ok and "Entry reversed." or why)
        if ok then p.reason:SetText("") end
    end)
    p.refresh = function()
        local all = SL.epgp:History()
        local rows = {}
        for i = 1, math.min(#all, 400) do rows[i] = all[i] end
        p.list:SetData(rows)
    end
end

----------------------------------------------------------------------
local function buildOfficer(p)
    p.message = W.Label(p, "", 0, -404, 708)
    p.message:SetTextColor(W.GOLD[1], W.GOLD[2], W.GOLD[3])
    local function say(text) p.message:SetText(text or "") end
    local function guard()
        if SL.Guild:CanWrite() then return true end
        say("Only officers (guild rank " .. (SL.settings.officerRank or 1) .. " or higher) can change points.")
        return false
    end

    W.Heading(p, "Award to everyone in your group", 0, 0, 400)
    W.Caption(p, "EP", 0, -28, 30)
    local ep = W.Edit(p, 60, 24, -24, true)
    W.Caption(p, "CP", 104, -28, 30)
    local cp = W.Edit(p, 60, 128, -24, true)
    W.Caption(p, "Reason", 208, -28, 50)
    local reason = W.Edit(p, 250, 256, -24)
    W.Button(p, "Award to group", 160, 548, -23, function()
        if not guard() then return end
        local names = SL.Group:Names()
        local e, c = tonumber(ep:GetText()) or 0, tonumber(cp:GetText()) or 0
        local why = SL.Clean(reason:GetText(), 100)
        if e <= 0 and c <= 0 then return say("Enter an EP or CP amount.") end
        if why == "" then return say("Enter a reason.") end
        if e > 0 then SL.epgp:AwardEP(names, e, why, SL.me) end
        if c > 0 then SL.epgp:AwardCP(names, c, why, SL.me) end
        say(string.format("Awarded %d EP and %d CP to %d group member(s).", e, c, #names))
    end)

    W.Heading(p, "Adjust one character (use negative numbers to subtract)", 0, -70, 500)
    W.Caption(p, "Name", 0, -98, 40)
    local name = W.Edit(p, 150, 40, -94)
    W.Caption(p, "EP", 204, -98, 30)
    local aep = W.Edit(p, 56, 226, -94)
    W.Caption(p, "GP", 296, -98, 30)
    local agp = W.Edit(p, 56, 318, -94)
    W.Caption(p, "CP", 388, -98, 30)
    local acp = W.Edit(p, 56, 410, -94)
    W.Caption(p, "Reason", 0, -126, 50)
    local areason = W.Edit(p, 420, 50, -122)
    W.Button(p, "Apply adjustment", 160, 548, -121, function()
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

    W.Heading(p, "Decay", 0, -168, 300)
    p.decayText = W.Caption(p, "", 0, -191, 520)
    W.Button(p, "Apply decay now", 160, 548, -186, function()
        if not guard() then return end
        local pct = SL.settings.decayPercent or 0
        SL.Confirm(string.format("Apply %d%% decay to every member's EP%s?", pct,
            SL.settings.decayGP and " and gear GP" or ""), function()
            local ok, err = SL.epgp:Decay(SL.me)
            say(ok and "Decay applied." or err)
        end)
    end)

    W.Heading(p, "Loot", 0, -232, 300)
    W.Button(p, "Open Master Looter window", 200, 0, -253, function() SL.MasterWindow:Show() end)
    p.test = W.Check(p, "Test mode: queue loot and run bidding without a master-loot raid", 216, -257,
        function(_, on)
            SL.settings.testMode = on
            say(on and "Test mode on. Awards still change real points - reverse them in History afterwards." or "Test mode off.")
        end)

    W.Heading(p, "Sync", 0, -296, 300)
    p.syncText = W.Caption(p, "", 0, -319, 520)
    W.Button(p, "Sync now", 160, 548, -314, function()
        SL.Guild:Request()
        SL.Sync:Hello(true)
        say("Asked online guild members for anything this client is missing.")
    end)
    W.Caption(p, "More settings: /sl set   (prices: /sl price,  full list: /sl help)", 0, -362, 708)
    for _, y in ipairs({ -58, -156, -220, -284, -348 }) do W.Divider(p, 0, y, 708) end

    p.refresh = function()
        p.decayText:SetText(string.format("%d%% of EP%s. Base GP is never decayed.", SL.settings.decayPercent or 0,
            SL.settings.decayGP and " and gear GP" or ""))
        p.test:SetChecked(SL.settings.testMode and true or false)
        p.syncText:SetText(string.format("%d ledger entries  /  guild: %s  /  you are %s",
            SL.epgp:Count(), tostring(SL.guildKey), SL.Guild:CanWrite() and "an officer" or "a member (read only)"))
        if ep:GetText() == "" then ep:SetText(tostring(SL.settings.epAttendance or 100)) end
    end
end

----------------------------------------------------------------------
local BUILDERS = {
    Standings = buildStandings,
    History = buildHistory,
    Officer = buildOfficer,
    BiS = function(p)
        local inner = SL.BiSPanel:Build(p)
        p.refresh = inner.refresh
    end,
}
local ORDER = { "Standings", "History", "Officer", "BiS" }

local function build()
    local f = W.Window("SynisterLootMainWindow", "Synister Loot  |cff888888v" .. SL.version .. "|r", 740, 536, true,
        { "CENTER", "CENTER", 200, 0 })
    f.slGroup = "panel"
    frame = f
    f.role = W.Pill(f, "TOPRIGHT", "TOPRIGHT", -42, -12)
    for i, name in ipairs(ORDER) do
        local tab = W.Tab(f, name == "BiS" and "BiS Manager" or name, 173, 16 + (i - 1) * 178, -54, function()
            current = name
            Main:Refresh()
        end)
        tabs[name] = tab
    end
end

function Main:Refresh()
    if not frame or not frame:IsShown() then return end
    if SL.Guild:CanWrite() then frame.role:Set("Officer", "green") else frame.role:Set("Member - read only", "grey") end
    for name, tab in pairs(tabs) do
        tab:SetSelected(name == current)
    end
    local panel = panels[current]
    if not panel then
        panel = CreateFrame("Frame", nil, frame)
        panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -100)
        panel:SetSize(708, 420)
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
    if tab and BUILDERS[tab] then current = tab end
    frame:Show()
    self:Refresh()
end

function Main:Toggle()
    if frame and frame:IsShown() then frame:Hide() else self:Show() end
end

function Main:OnInit()
    local function refresh() Main:Refresh() end
    SL:Listen("STANDINGS", refresh)
    SL:Listen("DB_CHANGED", refresh)
    SL:Listen("GUILD", refresh)
end
