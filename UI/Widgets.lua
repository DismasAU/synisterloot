-- Shared UI building blocks. One flat, dark look for every window:
-- charcoal panels, a gold title, flat buttons, thin dividers and small status badges.
local _, SL = ...
local W = {}
SL.W = W

W.GOLD = { 0.84, 0.69, 0.42 }
W.GREY = { 0.60, 0.60, 0.62 }
W.RED = { 1.0, 0.42, 0.36 }
W.GREEN = { 0.35, 0.85, 0.48 }
W.TEXT = { 0.92, 0.92, 0.93 }

local BG = { 0.105, 0.105, 0.112 }      -- window
local INSET = { 0.145, 0.146, 0.155 }   -- tiles, list panels
local FIELD = { 0.066, 0.066, 0.072 }   -- text inputs
local LINE = { 0.235, 0.236, 0.25 }     -- borders and dividers
local BTN = { 0.175, 0.176, 0.19 }
local BTN_HOVER = { 0.24, 0.24, 0.26 }

local WHITE = "Interface\\Buttons\\WHITE8X8"
local RADIO = "Interface\\Buttons\\UI-RadioButton"

function W.Backdrop(f, r, g, b, a, br, bg, bb)
    if not f.SetBackdrop then return end
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
    f:SetBackdropColor(r or BG[1], g or BG[2], b or BG[3], a or 1)
    f:SetBackdropBorderColor(br or LINE[1], bg or LINE[2], bb or LINE[3], 1)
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

-- Small grey caption.
function W.Caption(parent, text, x, y, width)
    local fs = W.Label(parent, text, x, y, width)
    fs:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3])
    return fs
end

-- Section heading.
function W.Heading(parent, text, x, y, width)
    local fs = W.Label(parent, text, x, y, width, "GameFontHighlight")
    fs:SetTextColor(W.TEXT[1], W.TEXT[2], W.TEXT[3])
    return fs
end

function W.Divider(parent, x, y, width, vertical)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(LINE[1], LINE[2], LINE[3], 1)
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    if vertical then t:SetSize(1, width) else t:SetSize(width, 1) end
    return t
end

-- A slightly lighter rectangle used to group things (stat tiles, list backgrounds).
function W.Panel(parent, width, height, x, y)
    local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    p:SetSize(width, height)
    p:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    W.Backdrop(p, INSET[1], INSET[2], INSET[3], 1, INSET[1], INSET[2], INSET[3])
    return p
end

----------------------------------------------------------------------
-- Buttons
----------------------------------------------------------------------
local function paintButton(b)
    if not b.SetBackdropColor then return end
    if b.slOff then
        b:SetBackdropColor(0.13, 0.13, 0.14, 1)
        b:SetBackdropBorderColor(0.18, 0.18, 0.19, 1)
        b.text:SetTextColor(0.40, 0.40, 0.42)
    elseif b.slPrimary then
        local k = b.slHover and 1.12 or 1
        b:SetBackdropColor(math.min(1, W.GOLD[1] * k), math.min(1, W.GOLD[2] * k), math.min(1, W.GOLD[3] * k), 1)
        b:SetBackdropBorderColor(W.GOLD[1], W.GOLD[2], W.GOLD[3], 1)
        b.text:SetTextColor(0.08, 0.07, 0.05)
    elseif b.slSelected then
        b:SetBackdropColor(0.21, 0.19, 0.15, 1)
        b:SetBackdropBorderColor(W.GOLD[1], W.GOLD[2], W.GOLD[3], 1)
        b.text:SetTextColor(W.GOLD[1], W.GOLD[2], W.GOLD[3])
    else
        local c = b.slHover and BTN_HOVER or BTN
        b:SetBackdropColor(c[1], c[2], c[3], 1)
        b:SetBackdropBorderColor(0.28, 0.28, 0.30, 1)
        b.text:SetTextColor(W.TEXT[1], W.TEXT[2], W.TEXT[3])
    end
end

-- style: nil = normal, "primary" = the main action of a window (gold).
function W.Button(parent, text, width, x, y, onClick, style)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(width, 24)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    if b.SetBackdrop then b:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 }) end
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.text:SetText(text)
    b.slPrimary = style == "primary"
    function b:SetText(value) self.text:SetText(value) end
    function b:GetText() return self.text:GetText() end
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self) self.slHover = true paintButton(self) end)
    b:SetScript("OnLeave", function(self) self.slHover = false paintButton(self) end)
    b:SetScript("OnEnable", function(self) self.slOff = false paintButton(self) end)
    b:SetScript("OnDisable", function(self) self.slOff = true paintButton(self) end)
    paintButton(b)
    return b
end

-- A tab is a button that stays clickable and shows which one is selected.
function W.Tab(parent, text, width, x, y, onClick)
    local b = W.Button(parent, text, width, x, y, onClick)
    b:SetHeight(28)
    function b:SetSelected(on)
        self.slSelected = on and true or false
        paintButton(self)
    end
    return b
end

----------------------------------------------------------------------
-- Inputs
----------------------------------------------------------------------
function W.Edit(parent, width, x, y, numeric)
    local e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    e:SetSize(width + 4, 22)
    e:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    W.Backdrop(e, FIELD[1], FIELD[2], FIELD[3], 1)
    e:SetFontObject(GameFontHighlightSmall)
    e:SetTextInsets(6, 6, 0, 0)
    e:SetAutoFocus(false)
    if numeric then e:SetNumeric(true) end
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEditFocusGained", function(self)
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(W.GOLD[1], W.GOLD[2], W.GOLD[3], 1) end
    end)
    e:SetScript("OnEditFocusLost", function(self)
        if self.SetBackdropBorderColor then self:SetBackdropBorderColor(LINE[1], LINE[2], LINE[3], 1) end
    end)
    return e
end

-- Multi-line paste box that scrolls with the mouse wheel. Returns the edit box.
function W.TextArea(parent, width, height, x, y)
    local box = W.Panel(parent, width, height, x, y)
    W.Backdrop(box, FIELD[1], FIELD[2], FIELD[3], 1)
    local scroll = CreateFrame("ScrollFrame", nil, box)
    scroll:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -6, 6)
    local input = CreateFrame("EditBox", nil, scroll)
    input:SetMultiLine(true)
    input:SetAutoFocus(false)
    input:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    input:SetWidth(width - 14)
    input:SetHeight(height - 12)
    input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    scroll:SetScrollChild(input)
    local pos = 0
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = math.max(0, (input:GetHeight() or 0) - (height - 12))
        pos = math.max(0, math.min(range, pos - delta * 28))
        self:SetVerticalScroll(pos)
    end)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() input:SetFocus() end)
    input.box = box
    return input
end

-- Tick box, or a round option button when radio is true.
function W.Check(parent, text, x, y, onClick, radio)
    local c = CreateFrame("CheckButton", nil, parent, (not radio) and "BackdropTemplate" or nil)
    c:SetSize(16, 16)
    c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    if radio then
        c:SetNormalTexture(RADIO)
        c:SetCheckedTexture(RADIO)
        c:SetHighlightTexture(RADIO)
        local n, k, h = c:GetNormalTexture(), c:GetCheckedTexture(), c:GetHighlightTexture()
        if n then n:SetTexCoord(0, 0.25, 0, 1) end
        if k then k:SetTexCoord(0.25, 0.5, 0, 1) end
        if h then h:SetTexCoord(0.5, 0.75, 0, 1) end
    else
        W.Backdrop(c, FIELD[1], FIELD[2], FIELD[3], 1, 0.34, 0.34, 0.36)
        c:SetCheckedTexture(WHITE)
        local k = c:GetCheckedTexture()
        if k then
            k:ClearAllPoints()
            k:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -4)
            k:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -4, 4)
            k:SetVertexColor(W.GOLD[1], W.GOLD[2], W.GOLD[3], 1)
        end
    end
    c.label = W.Label(parent, text, x + 24, y - 2)
    -- Clicking the words works too.
    local hit = CreateFrame("Button", nil, parent)
    hit:SetPoint("TOPLEFT", c, "TOPRIGHT", 0, 2)
    hit:SetPoint("BOTTOMRIGHT", c.label, "BOTTOMRIGHT", 0, -3)
    hit:SetScript("OnClick", function() if c:IsEnabled() then c:Click() end end)
    c:SetScript("OnClick", function(self) if onClick then onClick(self, self:GetChecked() and true or false) end end)
    c:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    c:SetScript("OnDisable", function(self) self:SetAlpha(0.4) end)
    return c
end

----------------------------------------------------------------------
-- Status badge: pill:Set("Bidding open", "green"), pill:Set(nil) hides it.
----------------------------------------------------------------------
local PILL = {
    green = { 0.06, 0.20, 0.11, 0.35, 0.85, 0.48 },
    gold = { 0.22, 0.17, 0.07, 0.84, 0.69, 0.42 },
    red = { 0.26, 0.09, 0.07, 1.0, 0.50, 0.44 },
    grey = { 0.18, 0.18, 0.20, 0.70, 0.70, 0.72 },
}

function W.Pill(parent, point, relPoint, x, y)
    local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    p:SetSize(60, 18)
    p:SetPoint(point, parent, relPoint or point, x, y)
    if p.SetBackdrop then p:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 }) end
    p.text = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.text:SetPoint("CENTER", p, "CENTER", 0, 0)
    function p:Set(text, kind)
        if not text or text == "" then
            self:Hide()
            return
        end
        local c = PILL[kind or "grey"] or PILL.grey
        self.text:SetText(text)
        self.text:SetTextColor(c[4], c[5], c[6])
        if self.SetBackdropColor then
            self:SetBackdropColor(c[1], c[2], c[3], 1)
            self:SetBackdropBorderColor(c[4] * 0.45, c[5] * 0.45, c[6] * 0.45, 1)
        end
        self:SetWidth((self.text:GetStringWidth() or 44) + 16)
        self:Show()
    end
    p:Hide()
    return p
end

----------------------------------------------------------------------
-- Windows
----------------------------------------------------------------------
W.windows = {}
W.HEADER = 42 -- height of the title area; content starts below it

local function savedPositions()
    if type(SynisterLootDB) ~= "table" then return nil end
    if type(SynisterLootDB.windows) ~= "table" then SynisterLootDB.windows = {} end
    return SynisterLootDB.windows
end

local function placeWindow(f)
    local store = savedPositions()
    local pos = (store and store[f.slName]) or f.slDefault
    f:ClearAllPoints()
    f:SetPoint(pos[1], UIParent, pos[2] or pos[1], pos[3] or 0, pos[4] or 0)
end

local function rememberWindow(f)
    local store = savedPositions()
    local point, _, relPoint, x, y = f:GetPoint(1)
    if store and point then store[f.slName] = { point, relPoint or point, x or 0, y or 0 } end
end

-- Puts every window back where it started.
function W.ResetWindows()
    local store = savedPositions()
    for _, f in ipairs(W.windows) do
        if store then store[f.slName] = nil end
        placeWindow(f)
    end
end

-- default = { point, relativePoint, x, y } on UIParent; the player's own placement is remembered.
-- Windows are opaque and each one comes fully to the front when shown or clicked, so two open
-- windows never show through one another. strata lets the bid window sit above the others.
function W.Window(name, title, width, height, escapeCloses, default, strata)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f.slName = name
    f.slDefault = default or { "CENTER", "CENTER", 0, 0 }
    f:SetSize(width, height)
    placeWindow(f)
    f:SetFrameStrata(strata or "MEDIUM")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    W.Backdrop(f, BG[1], BG[2], BG[3], 1, 0.30, 0.29, 0.27)
    local fill = f:CreateTexture(nil, "BACKGROUND")
    fill:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    fill:SetColorTexture(BG[1], BG[2], BG[3], 1)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:Raise() self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        rememberWindow(self)
    end)
    f:SetScript("OnMouseDown", function(self) self:Raise() end)
    f:SetScript("OnShow", function(self)
        -- Windows that share a group (the big panels) take turns instead of stacking.
        if self.slGroup then
            for _, other in ipairs(W.windows) do
                if other ~= self and other.slGroup == self.slGroup then other:Hide() end
            end
        end
        self:Raise()
    end)
    W.windows[#W.windows + 1] = f

    f.title = W.Label(f, title, 16, -14, width - 60, "GameFontNormalLarge")
    f.title:SetTextColor(W.GOLD[1], W.GOLD[2], W.GOLD[3])
    W.Divider(f, 1, -W.HEADER, width - 2)

    local close = CreateFrame("Button", nil, f)
    close:SetSize(26, 26)
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -8, -8)
    local x = close:CreateTexture(nil, "ARTWORK")
    x:SetTexture("Interface\\Buttons\\UI-StopButton")
    x:SetSize(14, 14)
    x:SetPoint("CENTER", close, "CENTER", 0, 0)
    x:SetVertexColor(0.65, 0.65, 0.67)
    close:SetScript("OnEnter", function() x:SetVertexColor(1, 1, 1) end)
    close:SetScript("OnLeave", function() x:SetVertexColor(0.65, 0.65, 0.67) end)
    close:SetScript("OnClick", function() f:Hide() end)
    f.close = close

    if escapeCloses and UISpecialFrames then tinsert(UISpecialFrames, name) end
    f:Hide()
    return f
end

----------------------------------------------------------------------
-- Tables
----------------------------------------------------------------------
-- Adds text columns to a row: cols = { { width, "LEFT"|"RIGHT"|"CENTER" }, ... }
function W.Columns(row, cols, font)
    row.cells = {}
    local x = 6
    for i, col in ipairs(cols) do
        local fs = row:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        fs:SetPoint("LEFT", row, "LEFT", x, 0)
        fs:SetWidth(col[1] - 8)
        fs:SetJustifyH(col[2] or "LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        row.cells[i] = fs
        x = x + col[1]
    end
end

-- Column headings: small grey text with a line underneath.
function W.ColumnHead(parent, cols, titles, x, y, width)
    local head = CreateFrame("Frame", nil, parent)
    head:SetSize(width, 18)
    head:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    W.Columns(head, cols)
    for i, text in ipairs(titles) do
        head.cells[i]:SetText(text)
        head.cells[i]:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3])
    end
    W.Divider(parent, x, y - 19, width)
    return head
end

-- A scrolling list of pooled rows. build(row) runs once per row, fill(row, item, index) on refresh.
-- Scrolls with the mouse wheel; a thin bar on the right shows the position.
function W.List(parent, width, height, rowHeight, x, y, build, fill)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    scroll:SetSize(width, height)
    scroll:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(width, height)
    scroll:SetScrollChild(child)

    local bar = CreateFrame("Frame", nil, parent)
    bar:SetSize(3, height)
    bar:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 0, 0)
    bar:SetFrameLevel((scroll:GetFrameLevel() or 0) + 6)
    local thumb = bar:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(0.42, 0.42, 0.45, 1)
    thumb:SetWidth(3)

    local pos, contentHeight = 0, height
    local function update()
        local range = math.max(0, contentHeight - height)
        pos = math.max(0, math.min(range, pos))
        scroll:SetVerticalScroll(pos)
        if range <= 0 then
            thumb:Hide()
            return
        end
        local size = math.max(20, height * height / contentHeight)
        thumb:SetHeight(size)
        thumb:ClearAllPoints()
        thumb:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, -(height - size) * pos / range)
        thumb:Show()
    end
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        pos = pos - delta * rowHeight * 3
        update()
    end)

    local rows = {}
    function scroll:SetData(data)
        self.data = data
        for i, item in ipairs(data) do
            local row = rows[i]
            if not row then
                row = CreateFrame("Button", nil, child)
                row:SetSize(width - 6, rowHeight)
                row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -(i - 1) * rowHeight)
                local sel = row:CreateTexture(nil, "BACKGROUND")
                sel:SetAllPoints(row)
                sel:SetColorTexture(W.GOLD[1], W.GOLD[2], W.GOLD[3], 0.16)
                sel:Hide()
                row.selected = sel
                local line = row:CreateTexture(nil, "BORDER")
                line:SetColorTexture(1, 1, 1, 0.05)
                line:SetHeight(1)
                line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
                line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
                row:SetHighlightTexture(WHITE)
                local hl = row:GetHighlightTexture()
                if hl then hl:SetVertexColor(1, 1, 1, 0.05) end
                build(row)
                rows[i] = row
            end
            row.item = item
            fill(row, item, i)
            row:Show()
        end
        for i = #data + 1, #rows do rows[i]:Hide() end
        contentHeight = math.max(height, #data * rowHeight)
        child:SetHeight(contentHeight)
        update()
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
