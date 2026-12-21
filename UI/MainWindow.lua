-- Main window: Standings, History, Officer tools and the BiS Manager.
local _, SL = ...
local W = SL.W
local Main = SL:NewModule("MainWindow")

local frame
local panels, tabs = {}, {}
local current = "Standings"
local sortKey = "pr"
local selectedTx

local STAND_COLS = { { 200 }, { 110 }, { 90, "RIGHT" }, { 90, "RIGHT" }, { 90, "RIGHT" }, { 90, "RIGHT" } }
local HIST_COLS = { { 92 }, { 60 }, { 150 }, { 120 }, { 258 } }
local KIND_LABEL = { EP = "EP", GP = "GP", CP = "CP", ADJ = "Adjust", AWARD = "Loot", DECAY = "Decay", REV = "Reversal" }

local function className(file)
    if not file then return "" end
    local names = LOCALIZED_CLASS_NAMES_MALE
    return names and names[file] or (file:sub(1, 1) .. file:sub(2):lower())
end

----------------------------------------------------------------------
local function buildStandings(p)
    local head = CreateFrame("Frame", nil, p)
    head:SetSize(680, 18)
    head:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
    local x = 0
    for _, col in ipairs({ { "Character", "name", 200 }, { "Class", nil, 110 }, { "EP", "ep", 90 },
        { "GP", "gp", 90 }, { "PR", "pr", 90 }, { "CP", "cp", 90 } }) do
        local b = CreateFrame("Button", nil, head)
        b:SetSize(col[3], 18)
        b:SetPoint("LEFT", head, "LEFT", x, 0)
        local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetAllPoints(b)
        fs:SetJustifyH(x == 0 and "LEFT" or (col[2] and col[2] ~= "name" and "RIGHT" or "LEFT"))
        fs:SetText(col[1])
        if col[2] then
            b:SetScript("OnClick", function()
                sortKey = col[2]
                Main:Refresh()
            end)
        end
        x = x + col[3]
    end
    p.list = W.List(p, 680, 372, 18, 0, -22,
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
    p.foot = W.Label(p, "", 0, -402, 700)
    p.foot:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3])
    p.refresh = function()
        local rows = SL.epgp:Standings(sortKey)
        p.list:SetData(rows)
        p.foot:SetText(string.format("%d members  /  Base GP %d  /  PR = EP / GP  /  click a column heading to sort",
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
    local head = CreateFrame("Frame", nil, p)
    head:SetSize(680, 18)
    head:SetPoint("TOPLEFT", p, "TOPLEFT", 0, 0)
    W.Columns(head, HIST_COLS, "GameFontNormalSmall")
    for i, text in ipairs({ "When", "Type", "Who", "Change", "Detail" }) do head.cells[i]:SetText(text) end
    p.list = W.List(p, 680, 340, 18, 0, -22,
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
    W.Label(p, "Reason", 0, -376, 50)
    p.reason = W.Edit(p, 330, 50, -372)
    p.message = W.Label(p, "", 0, -400, 700)
    p.reverse = W.Button(p, "Reverse selected entry", 170, 396, -371, function()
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
    p.message = W.Label(p, "", 0, -396, 700)
    local function say(text) p.message:SetText(text or "") end
    local function guard()
        if SL.Guild:CanWrite() then return true end
        say("Only officers (guild rank " .. (SL.settings.officerRank or 1) .. " or higher) can change points.")
        return false
    end

    W.Label(p, "Award to everyone in your group", 0, 0, 400, "GameFontNormal")
    W.Label(p, "EP", 0, -28, 30)
    local ep = W.Edit(p, 60, 24, -24, true)
    W.Label(p, "CP", 104, -28, 30)
    local cp = W.Edit(p, 60, 128, -24, true)
    W.Label(p, "Reason", 208, -28, 50)
    local reason = W.Edit(p, 250, 256, -24)
    W.Button(p, "Award to group", 140, 530, -23, function()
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

    W.Label(p, "Adjust one character (use negative numbers to subtract)", 0, -70, 500, "GameFontNormal")
    W.Label(p, "Name", 0, -98, 40)
    local name = W.Edit(p, 150, 40, -94)
    W.Label(p, "EP", 204, -98, 30)
    local aep = W.Edit(p, 56, 226, -94)
    W.Label(p, "GP", 296, -98, 30)
    local agp = W.Edit(p, 56, 318, -94)
    W.Label(p, "CP", 388, -98, 30)
    local acp = W.Edit(p, 56, 410, -94)
    W.Label(p, "Reason", 0, -126, 50)
    local areason = W.Edit(p, 420, 50, -122)
    W.Button(p, "Apply adjustment", 140, 530, -121, function()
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

    W.Label(p, "Decay", 0, -168, 300, "GameFontNormal")
    p.decayText = W.Label(p, "", 0, -190, 500)
    W.Button(p, "Apply decay now", 140, 530, -186, function()
        if not guard() then return end
        local pct = SL.settings.decayPercent or 0
        SL.Confirm(string.format("Apply %d%% decay to every member's EP%s?", pct,
            SL.settings.decayGP and " and gear GP" or ""), function()
            local ok, err = SL.epgp:Decay(SL.me)
            say(ok and "Decay applied." or err)
        end)
    end)

    W.Label(p, "Loot", 0, -232, 300, "GameFontNormal")
    W.Button(p, "Open Master Looter window", 200, 0, -254, function() SL.MasterWindow:Show() end)
    p.test = W.Check(p, "Test mode: queue loot and run bidding without a master-loot raid", 210, -253,
        function(_, on)
            SL.settings.testMode = on
            say(on and "Test mode on. Awards still change real points - reverse them in History afterwards." or "Test mode off.")
        end)

    W.Label(p, "Sync", 0, -296, 300, "GameFontNormal")
    p.syncText = W.Label(p, "", 0, -318, 500)
    W.Button(p, "Sync now", 140, 530, -314, function()
        SL.Guild:Request()
        SL.Sync:Hello(true)
        say("Asked online guild members for anything this client is missing.")
    end)
    local help = W.Label(p, "More settings: /sl set   (prices: /sl price,  full list: /sl help)", 0, -360, 700)
    help:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3])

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
    local f = W.Window("SynisterLootMainWindow", "Synister Loot  |cff888888v" .. SL.version .. "|r", 740, 500, true,
        { "CENTER", "CENTER", 200, 0 })
    f.slGroup = "panel"
    frame = f
    for i, name in ipairs(ORDER) do
        local tab = W.Button(f, name == "BiS" and "BiS Manager" or name, 110, 14 + (i - 1) * 114, -36, function()
            current = name
            Main:Refresh()
        end)
        tabs[name] = tab
    end
end

function Main:Refresh()
    if not frame or not frame:IsShown() then return end
    for name, tab in pairs(tabs) do
        if name == current then tab:Disable() else tab:Enable() end
    end
    local panel = panels[current]
    if not panel then
        panel = CreateFrame("Frame", nil, frame)
        panel:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -70)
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
