-- Small shared UI building blocks.
local _, SL = ...
local W = {}
SL.W = W

W.GOLD = { 0.88, 0.75, 0.43 }
W.GREY = { 0.62, 0.62, 0.62 }
W.RED = { 1.0, 0.35, 0.3 }
W.GREEN = { 0.4, 0.9, 0.45 }

local WHITE = "Interface\\Buttons\\WHITE8X8"

function W.Backdrop(f, r, g, b, a)
    if not f.SetBackdrop then return end
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(r or 0.055, g or 0.061, b or 0.075, a or 0.96)
    f:SetBackdropBorderColor(0.59, 0.46, 0.25, 1)
end

function W.Label(parent, text, x, y, width, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    if width then fs:SetWidth(width) end
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    fs:SetText(text or "")
    return fs
end

function W.Button(parent, text, width, x, y, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
end

function W.Edit(parent, width, x, y, numeric)
    local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetSize(width, 20)
    e:SetPoint("TOPLEFT", parent, "TOPLEFT", x + 4, y)
    e:SetAutoFocus(false)
    if numeric then e:SetNumeric(true) end
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    return e
end

function W.Check(parent, text, x, y, onClick)
    local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    c:SetSize(22, 22)
    c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    c.label = W.Label(parent, text, x + 24, y - 5)
    c:SetScript("OnClick", function(self) if onClick then onClick(self, self:GetChecked() and true or false) end end)
    return c
end

function W.Window(name, title, width, height, escapeCloses)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f:SetSize(width, height)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    W.Backdrop(f)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.title = W.Label(f, title, 14, -12, width - 60, "GameFontNormal")
    f.title:SetTextColor(W.GOLD[1], W.GOLD[2], W.GOLD[3])
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    if escapeCloses and UISpecialFrames then tinsert(UISpecialFrames, name) end
    f:Hide()
    return f
end

-- Adds evenly described text columns to a row: cols = { { width, "LEFT"|"RIGHT"|"CENTER" }, ... }
function W.Columns(row, cols, font)
    row.cells = {}
    local x = 4
    for i, col in ipairs(cols) do
        local fs = row:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        fs:SetPoint("LEFT", row, "LEFT", x, 0)
        fs:SetWidth(col[1] - 6)
        fs:SetJustifyH(col[2] or "LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        row.cells[i] = fs
        x = x + col[1]
    end
end

-- A scrolling list of pooled rows. build(row) runs once per row, fill(row, item, index) on refresh.
function W.List(parent, width, height, rowHeight, x, y, build, fill)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scroll:SetSize(width, height)
    scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(width, height)
    scroll:SetScrollChild(child)
    local rows = {}
    function scroll:SetData(data)
        self.data = data
        for i, item in ipairs(data) do
            local row = rows[i]
            if not row then
                row = CreateFrame("Button", nil, child)
                row:SetSize(width, rowHeight)
                row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -(i - 1) * rowHeight)
                local hl = row:CreateTexture(nil, "BACKGROUND")
                hl:SetAllPoints(row)
                hl:SetColorTexture(1, 1, 1, 0.08)
                hl:Hide()
                row.selected = hl
                build(row)
                rows[i] = row
            end
            row.item = item
            fill(row, item, i)
            row:Show()
        end
        for i = #data + 1, #rows do rows[i]:Hide() end
        child:SetHeight(math.max(height, #data * rowHeight))
    end
    return scroll
end

function W.ItemTooltip(owner, itemID)
    if not GameTooltip or not itemID then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. itemID)
    if ok then GameTooltip:Show() end
end

-- Yes/No confirmation.
if StaticPopupDialogs then
    StaticPopupDialogs["SYNISTERLOOT_CONFIRM"] = {
        text = "%s",
        button1 = YES or "Yes",
        button2 = NO or "No",
        OnAccept = function(_, data) if data and data.accept then data.accept() end end,
        OnCancel = function(_, data) if data and data.cancel then data.cancel() end end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
end

function SL.Confirm(text, onAccept, onCancel)
    if not StaticPopup_Show then
        onAccept()
        return
    end
    StaticPopup_Show("SYNISTERLOOT_CONFIRM", text, nil, { accept = onAccept, cancel = onCancel })
end
