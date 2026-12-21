-- BiS Manager: import OXM.gg export strings, keep guild and personal lists, share guild lists.
local _, SL = ...
local W = SL.W
local C = W.C
local Panel = SL:NewModule("BiSPanel")
local DOT = " \194\183 "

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

local SLOT_NAMES = { MAIN_HAND = "Main hand", OFF_HAND = "Off hand", TWO_HAND = "Two-hand" }
local function slotName(slot)
    if SLOT_NAMES[slot] then return SLOT_NAMES[slot] end
    local text = safe(slot):gsub("_", " "):lower()
    return text:sub(1, 1):upper() .. text:sub(2)
end

local function pretty(word)
    return (safe(word):lower():gsub("_", " "):gsub("(%a)(%a*)", function(a, b) return a:upper() .. b end))
end

-- Layout follows BisManager.dc.html: import on the left, preview and approval on the right,
-- with the lists already saved underneath.
function Panel:Build(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints(parent)
    local scope = "guild"
    local preview, replaceArmed = nil, false
    local rows = {}
    local selected
    local scopeCards = {}
    local approve, discard, status, removeBtn, removeKey

    local function owner() return scope == "personal" and SL.me or nil end

    ------------------------------------------------------------------ import
    W.Label(f, "Import from OXM.gg", 0, -2, 440, "h1")
    W.Label(f, "Paste an exported BiS list from the OXM BiS Manager.", 0, -28, 440, "muted")
    local input = W.TextArea(f, 446, 84, 0, -50)
    input:SetMaxLetters(131072)
    status = W.Label(f, "", 150, -151, 296, "muted")

    ------------------------------------------------------------------ preview
    local card = W.Box(f, 446, 252, 462, 0, C.card, C.line)
    W.Caps(card, "Preview before approval", 14, -12, 300)
    card.title = W.Label(card, "", 14, -28, 418, "h1")
    card.tiles = W.Tiles(card, { "Phase ID", "Items", "Expansion" }, 418, 14, -58, C.bg)
    card.slots = {}
    for i = 1, 4 do
        local y = -116 - (i - 1) * 22
        local left = W.Label(card, "", 14, y, 150, "muted")
        local right = W.Label(card, "", 164, y, 268, "body")
        right:SetJustifyH("RIGHT")
        if i < 4 then W.Divider(card, 14, y - 18, 418) end
        card.slots[i] = { left, right }
    end
    card.note = W.Para(card, "", 14, -206, 190, "small")
    discard = W.Button(card, "Discard", 76, 214, -204, nil, "ghost", 36)
    approve = W.Button(card, "Approve and sync", 136, 296, -204, nil, "primary", 36)

    local function showPreview()
        local p = preview
        if not p then
            card.title:SetText("Nothing to preview yet")
            W.Colour(card.title, C.muted)
            for _, key in ipairs({ "Phase ID", "Items", "Expansion" }) do card.tiles.values[key]:SetText("-") end
            for _, line in ipairs(card.slots) do
                line[1]:SetText("")
                line[2]:SetText("")
            end
            card.note:SetText("Paste an export on the left and validate it.")
            approve:SetText(scope == "guild" and "Approve and sync" or "Save my list")
            approve:Disable()
            discard:Disable()
            return
        end
        card.title:SetText(SL.ClassColor(p.wowClass, pretty(p.wowClass)) .. DOT .. safe(p.spec))
        W.Colour(card.title, C.text)
        card.tiles.values["Phase ID"]:SetText(tostring(p.phase))
        card.tiles.values["Items"]:SetText(tostring(#p.entries))
        card.tiles.values["Expansion"]:SetText(pretty(p.expansion))
        for i = 1, 3 do
            local e = p.entries[i]
            local line = card.slots[i]
            if e then
                local info = SL.Items.Info(e.itemId)
                line[1]:SetText(slotName(e.slot))
                line[2]:SetText((info.name or ("Item " .. e.itemId))
                    .. (e.enchantEffectId and (DOT .. "enchant " .. e.enchantEffectId) or ""))
            else
                line[1]:SetText("")
                line[2]:SetText("")
            end
        end
        local more = #p.entries - 3
        card.slots[4][1]:SetText(more > 0 and (more .. " more slots") or "")
        card.slots[4][2]:SetText(more > 0 and "Item names resolve in game" or "")
        W.Colour(card.slots[4][2], C.muted)
        if scope == "guild" then
            card.note:SetText("Approving syncs this list to online guild members. BiS never changes PR.")
        else
            card.note:SetText("Saved for " .. tostring(SL.me) .. " only. BiS never changes PR.")
        end
        discard:Enable()
        if p.status == "unchanged" then
            approve:SetText("Already saved")
            approve:Disable()
        elseif scope == "guild" and not SL.Guild:CanWrite() then
            approve:SetText("Officers only")
            approve:Disable()
        else
            if replaceArmed then
                approve:SetText("Confirm replace")
            elseif p.status == "replace" then
                approve:SetText("Replace and sync")
            else
                approve:SetText(scope == "guild" and "Approve and sync" or "Save my list")
            end
            approve:Enable()
        end
    end

    local function say(text, colour)
        status:SetText(text or "")
        W.Colour(status, colour or C.muted)
    end
    local function invalidate(text, colour)
        preview, replaceArmed = nil, false
        say(text or "", colour)
        showPreview()
    end
    local function pasted()
        return ((input:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    end

    local checked -- the text the current preview or error message belongs to
    local function check()
        preview, replaceArmed = nil, false
        checked = pasted()
        if checked == "" then return invalidate("Paste an export above first.", C.gold) end
        if not SL.bis then return invalidate("BiS database unavailable.", C.red) end
        local p, err = SL.bis:Preview(checked, scope, owner())
        if not p then return invalidate("Invalid export: " .. safe(err), C.red) end
        preview = p
        say("Decoded successfully" .. DOT .. "export format version " .. tostring(p.version), C.green)
        showPreview()
    end
    -- Any failure is shown in the panel, so a problem is never silent.
    local function validate()
        local ok, err = pcall(check)
        if not ok then
            preview = nil
            pcall(showPreview)
            say("Could not read the export: " .. safe(err), C.red)
            SL.ReportError(err)
        end
    end

    -- A paste is validated on its own a moment after the text stops changing; the button
    -- does the same thing on demand.
    local ticket = 0
    input:SetScript("OnTextChanged", function(self)
        if self.fit then self.fit() end
        local text = pasted()
        if text == checked then return end
        ticket = ticket + 1
        local mine = ticket
        SL.After(0.3, function()
            if mine ~= ticket or pasted() == checked then return end
            if pasted() == "" then
                checked = ""
                invalidate()
            else
                validate()
            end
        end)
    end)
    local validateBtn = W.Button(f, "Validate export", 140, 0, -144, validate, nil, 32)

    W.Caps(f, "Import as", 0, -190, 200)
    local function pick(value)
        return function()
            scope = value
            for key, b in pairs(scopeCards) do b:SetSelected(key == scope) end
            if preview then validate() else showPreview() end
        end
    end
    scopeCards.guild = W.ChoiceCard(f, "Guild BiS list", "For a whole class and spec", 219, 0, -206, pick("guild"))
    scopeCards.personal = W.ChoiceCard(f, "Personal BiS list", "For your own character", 219, 227, -206,
        pick("personal"))
    scopeCards.guild:SetSelected(true)

    ------------------------------------------------------------------ saved lists
    local COLS = { { 170 }, { 200 }, { 110 }, { 110 }, { 316 } }
    local function refresh()
        rows = SL.bis and SL.bis:List() or {}
        f.list:SetData(rows)
        f.count:SetText("Saved lists" .. DOT .. #rows)
    end
    f.count = W.Caps(f, "Saved lists", 0, -268, 300)
    f.list = W.Table(f, COLS, { "Class", "Spec", "Phase", "Items", "Type" }, 908, 157, 25, 0, -286,
        function(row)
            row:SetScript("OnClick", function(self)
                selected = self.item.listKey
                removeKey = nil
                removeBtn:SetText("Remove")
                refresh()
            end)
        end,
        function(row, d)
            local c = row.cells
            c[1]:SetText(SL.ClassColor(d.wowClass, pretty(d.wowClass)))
            c[2]:SetText(safe(d.spec))
            c[3]:SetText("Phase " .. d.phase)
            c[4]:SetText(#d.entries .. " items")
            c[5]:SetText(d.scope == "guild" and "Guild list" or ("Personal: " .. safe(d.owner)))
            W.Colour(c[5], d.scope == "guild" and C.green or C.muted)
            if d.listKey == selected then row.selected:Show() else row.selected:Hide() end
        end)

    -- The paste box grows with its text. Keep every other control above it, so its hidden
    -- part can never take their clicks.
    local level = (f:GetFrameLevel() or 1) + 12
    f.raise = function()
        for _, control in ipairs({ f:GetChildren() }) do
            if control ~= input.box and control.SetFrameLevel then control:SetFrameLevel(level) end
        end
    end

    approve:SetScript("OnClick", function()
        if not preview or not SL.bis then return end
        local latest = SL.bis:Preview(pasted(), scope, owner())
        if not latest or latest.listKey ~= preview.listKey or latest.source ~= preview.source then
            return invalidate("Validate again before saving.", C.gold)
        end
        if latest.status == "replace" and not replaceArmed then
            replaceArmed = true
            say("This replaces the list already saved for that class, spec and phase. Click again to confirm.", C.gold)
            return showPreview()
        end
        local result, state = SL.bis:Import(pasted(), scope, owner(), replaceArmed, SL.me, time())
        if not result then return say(safe(state), C.red) end
        local shared = ""
        if scope == "guild" and SL.Guild:CanWrite() then
            SL.Comms:Send("GUILD", nil, "BIS", result.source)
            shared = " and sent to online guild members"
        end
        invalidate("Saved " .. pretty(result.wowClass) .. DOT .. safe(result.spec) .. shared .. ".", C.green)
        SL:Fire("BIS")
        refresh()
    end)
    discard:SetScript("OnClick", function()
        input:SetText("")
        invalidate()
    end)

    local function selectedList()
        for _, d in ipairs(rows) do
            if d.listKey == selected then return d end
        end
    end
    W.Button(f, "Show export", 120, 0, -456, function()
        local d = selectedList()
        if not d then return say("Select a saved list first.", C.gold) end
        input:SetText(d.source)
        input:SetFocus()
        input:HighlightText()
        validate()
        say("Export loaded above. Copy it with Ctrl+C.", C.green)
    end, "ghost")
    removeBtn = W.Button(f, "Remove", 130, 126, -456, function()
        local d = selectedList()
        if not d then return say("Select a saved list first.", C.gold) end
        if d.scope == "guild" and not SL.Guild:CanWrite() then
            return say("Only officers can remove guild lists.", C.red)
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
        say("List removed from this computer.")
    end, "ghost")
    W.Button(f, "Share all guild lists", 170, 738, -456, function()
        local sent, why = Panel:Share()
        if sent then
            say("Sending " .. sent .. " guild list(s) to online guild members.", C.green)
        else
            say(why, C.gold)
        end
    end, "ghost")

    f.raise()
    showPreview()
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
        tooltip:AddLine("Synister Loot - BiS lists", 0.89, 0.69, 0.29)
        for i = 1, math.min(10, #list) do tooltip:AddLine(list[i], 0.86, 0.86, 0.86, true) end
        if #list > 10 then tooltip:AddLine("+" .. (#list - 10) .. " more", 0.7, 0.7, 0.7) end
    end)
end

function Panel:OnInit()
    SL.Comms:Register("BIS", onBis)
    Panel.tooltipHooked = hookTooltip()
end
