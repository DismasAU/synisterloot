-- BiS Manager: import OXM.gg export strings, keep guild and personal lists, share guild lists.
local _, SL = ...
local W = SL.W
local Panel = SL:NewModule("BiSPanel")

local function safe(v) return (tostring(v or ""):gsub("|", ""):gsub("%c", " ")) end

-- Lines describing every imported list an item is on (used by tooltips and /sl bis find).
function Panel.Lines(item)
    local results, seen = {}, {}
    if not SL.bis then return results end
    for _, m in ipairs(SL.bis:Find(item, SL.settings.bisPhase or nil, SL.me)) do
        if not seen[m.listKey] then
            seen[m.listKey] = true
            results[#results + 1] = string.format("%s - %s / Phase %d%s", safe(m.wowClass), safe(m.spec), m.phase,
                m.scope == "personal" and " / Personal" or "")
        end
    end
    return results
end

function Panel:Build(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)
    local scope = "guild"
    local preview, replaceArmed = nil, false
    local rows = {}
    local selected

    W.Heading(f, "Import from OXM.gg", 0, 0, 400)
    W.Caption(f, "Paste an exported BiS list from the OXM BiS Manager (it starts with OXM:).", 0, -18, 700)
    local input = W.TextArea(f, 708, 62, 0, -36)
    input:SetMaxLetters(131072)

    local scopeLabel = W.Caption(f, "", 262, -111, 440)
    local summary = W.Label(f, "Paste a string, then Preview.", 248, -140, 460)
    summary:SetHeight(26)
    local scopeBtns = {}
    local saveBtn

    local function owner() return scope == "personal" and SL.me or nil end
    local function showScope()
        scopeLabel:SetText(scope == "guild" and "Saving as a guild reference list"
            or ("Saving as a personal list for " .. tostring(SL.me)))
        for key, b in pairs(scopeBtns) do b:SetSelected(key == scope) end
    end
    local function invalidate(text)
        preview, replaceArmed = nil, false
        if saveBtn then
            saveBtn:SetText("Save list")
            saveBtn:Disable()
        end
        summary:SetText(text or "Paste a string, then Preview.")
    end
    input:SetScript("OnTextChanged", function(self)
        self:SetHeight(math.max(50, math.ceil(#self:GetText() / 90) * 14))
        invalidate()
    end)

    scopeBtns.guild = W.Tab(f, "Guild reference", 124, 0, -104, function()
        scope = "guild"
        showScope()
        invalidate()
    end)
    scopeBtns.personal = W.Tab(f, "Personal list", 124, 128, -104, function()
        scope = "personal"
        showScope()
        invalidate()
    end)

    local function refresh()
        rows = SL.bis and SL.bis:List() or {}
        f.list:SetData(rows)
        f.count:SetText("Saved lists  |cff999999" .. #rows .. "|r")
    end

    W.Button(f, "Preview", 118, 0, -140, function()
        invalidate()
        if not SL.bis then return summary:SetText("BiS database unavailable.") end
        local p, err = SL.bis:Preview(input:GetText(), scope, owner())
        if not p then return summary:SetText("Invalid export: " .. safe(err)) end
        if scope == "guild" and not SL.Guild:CanWrite() then
            summary:SetText(string.format("%s - %s / phase %d / %d items. Only officers can save guild reference lists; save it as a Personal list instead.",
                safe(p.wowClass), safe(p.spec), p.phase, #p.entries))
            return
        end
        preview = p
        summary:SetText(string.format("%s - %s / phase %d / %d items / %s", safe(p.wowClass), safe(p.spec),
            p.phase, #p.entries, p.status))
        if p.status ~= "unchanged" then
            saveBtn:SetText(p.status == "replace" and "Replace existing" or "Save list")
            saveBtn:Enable()
        end
    end)
    saveBtn = W.Button(f, "Save list", 118, 124, -140, function()
        if not preview or not SL.bis then return end
        local latest = SL.bis:Preview(input:GetText(), scope, owner())
        if not latest or latest.listKey ~= preview.listKey or latest.source ~= preview.source then
            return invalidate("Preview again before saving.")
        end
        if latest.status == "replace" and not replaceArmed then
            replaceArmed = true
            saveBtn:SetText("Confirm replace")
            summary:SetText("This replaces the list already saved for that class, spec and phase. Click again to confirm.")
            return
        end
        local result, status = SL.bis:Import(input:GetText(), scope, owner(), replaceArmed, SL.me, time())
        if not result then return summary:SetText(safe(status)) end
        invalidate("Saved: " .. safe(result.wowClass) .. " - " .. safe(result.spec) .. " (" .. status .. ").")
        refresh()
    end, "primary")
    saveBtn:Disable()

    local COLS = { { 130 }, { 160 }, { 80 }, { 80 }, { 252 } }
    W.Divider(f, 0, -176, 708)
    f.count = W.Heading(f, "Saved lists", 0, -188, 300)
    W.ColumnHead(f, COLS, { "Class", "Spec", "Phase", "Items", "Type" }, 0, -208, 708)
    f.list = W.List(f, 708, 154, 22, 0, -230,
        function(row)
            W.Columns(row, COLS)
            row:SetScript("OnClick", function(self)
                selected = self.item.listKey
                refresh()
            end)
        end,
        function(row, d)
            local c = row.cells
            c[1]:SetText(SL.ClassColor(d.wowClass, safe(d.wowClass)))
            c[2]:SetText(safe(d.spec))
            c[3]:SetText("Phase " .. d.phase)
            c[4]:SetText(#d.entries .. " items")
            c[5]:SetText(d.scope == "guild" and "|cff59d97aGuild reference|r" or ("Personal: " .. safe(d.owner)))
            if d.listKey == selected then row.selected:Show() else row.selected:Hide() end
        end)

    local function selectedList()
        for _, d in ipairs(rows) do
            if d.listKey == selected then return d end
        end
    end
    W.Button(f, "Show export", 118, 0, -392, function()
        local d = selectedList()
        if not d then return summary:SetText("Select a saved list first.") end
        input:SetText(d.source)
        input:SetFocus()
        input:HighlightText()
        summary:SetText("Original export loaded above - copy it with Ctrl+C.")
    end)
    local removeBtn, removeKey
    removeBtn = W.Button(f, "Remove", 118, 124, -392, function()
        local d = selectedList()
        if not d then return summary:SetText("Select a saved list first.") end
        if d.scope == "guild" and not SL.Guild:CanWrite() then
            return summary:SetText("Only officers can remove guild reference lists.")
        end
        if removeKey ~= d.listKey then
            removeKey = d.listKey
            removeBtn:SetText("Confirm remove")
            return
        end
        SL.bis:Remove(d.listKey)
        removeKey, selected = nil, nil
        removeBtn:SetText("Remove")
        refresh()
        summary:SetText("List removed from this computer.")
    end)
    W.Button(f, "Share guild lists", 150, 558, -392, function()
        local sent, why = Panel:Share()
        summary:SetText(sent and ("Sending " .. sent .. " guild reference list(s) to online guild members.") or why)
    end)

    showScope()
    f.refresh = refresh
    SL:Listen("BIS", refresh)
    SL:Listen("DB_CHANGED", refresh)
    refresh()
    return f
end

-- Officers push their guild reference lists to everyone online in the guild.
function Panel:Share()
    if not SL.bis then return nil, "BiS database unavailable." end
    if not SL.Guild:CanWrite() then return nil, "Only officers can share guild reference lists." end
    local sent = 0
    for _, d in ipairs(SL.bis:List()) do
        if d.scope == "guild" then
            SL.Comms:Send("GUILD", nil, "BIS", d.source)
            sent = sent + 1
        end
    end
    if sent == 0 then return nil, "There are no guild reference lists to share." end
    return sent
end

local function onBis(fields, sender)
    if sender == SL.me or not SL.bis then return end
    if not SL.Guild:IsOfficer(sender) then return end
    local result, status = SL.bis:Import(fields[1], "guild", nil, true, sender, time())
    if result and status ~= "unchanged" then
        SL.Print(string.format("BiS list received from %s: %s - %s (phase %d).", sender,
            safe(result.wowClass), safe(result.spec), result.phase))
        SL:Fire("BIS")
    end
end

local function hookTooltip()
    if not TooltipDataProcessor or type(TooltipDataProcessor.AddTooltipPostCall) ~= "function"
        or not Enum or not Enum.TooltipDataType or not Enum.TooltipDataType.Item then
        return false
    end
    return pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tooltip, data)
        if not data or SL.IsSecret(data) then return end
        local id = data.id
        if SL.IsSecret(id) or type(id) ~= "number" then return end
        if not tooltip or not tooltip.AddLine or not SL.settings then return end
        local list = Panel.Lines(id)
        if #list == 0 then return end
        tooltip:AddLine("Synister Loot - BiS lists", 0.88, 0.75, 0.43)
        for i = 1, math.min(10, #list) do tooltip:AddLine(list[i], 0.86, 0.86, 0.86, true) end
        if #list > 10 then tooltip:AddLine("+" .. (#list - 10) .. " more", 0.7, 0.7, 0.7) end
    end)
end

function Panel:OnInit()
    SL.Comms:Register("BIS", onBis)
    Panel.tooltipHooked = hookTooltip()
end
