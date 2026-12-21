-- Shared UI building blocks, following the "UX Pass" design files:
-- navy panels, the guild crest and a gold serif title, thin borders, underline tabs.
local _, SL = ...
local W = {}
SL.W = W

local function hex(s)
    return { tonumber(s:sub(1, 2), 16) / 255, tonumber(s:sub(3, 4), 16) / 255, tonumber(s:sub(5, 6), 16) / 255 }
end

local C = {
    bg = hex("0D1420"),      -- window
    card = hex("131C2B"),    -- header, cards, inputs
    raised = hex("1B2638"),  -- selected cards, chips, tracks
    line = hex("2C3A52"),    -- borders
    gold = hex("E3B04B"),
    goldHi = hex("F3CF7A"),
    ink = hex("14100A"),     -- text on gold
    text = hex("EEE7D6"),
    muted = hex("9FAABD"),
    dim = hex("6B788E"),
    green = hex("7FE0A8"),
    greenLine = hex("2F6B4A"),
    blue = hex("6FB1FF"),
    teal = hex("5FD3C0"),
    epic = hex("B98CFF"),
    orange = hex("FF9B6B"),
    red = hex("FF7A6B"),
}
W.C = C
-- Older names still used around the addon.
W.GOLD, W.GREY, W.RED, W.GREEN, W.TEXT = C.gold, C.muted, C.red, C.green, C.text

-- Colour per bid type.
W.TONE = { MS = C.gold, OS = C.blue, COS = C.teal, PASS = C.muted }

local WHITE = "Interface\\Buttons\\WHITE8X8"
local RADIO = "Interface\\Buttons\\UI-RadioButton"
local MEDIA = "Interface\\AddOns\\SynisterLoot\\Media\\"
W.CREST = MEDIA .. "Crest.tga"

function W.Hex(c)
    return string.format("|cff%02x%02x%02x", c[1] * 255 + 0.5, c[2] * 255 + 0.5, c[3] * 255 + 0.5)
end

----------------------------------------------------------------------
-- Fonts. The design fonts ship with the addon; /sl fonts switches to the game font.
----------------------------------------------------------------------
local FONTS = {
    regular = MEDIA .. "Fonts\\BarlowSemiCondensed-Regular.ttf",
    medium = MEDIA .. "Fonts\\BarlowSemiCondensed-Medium.ttf",
    semi = MEDIA .. "Fonts\\BarlowSemiCondensed-SemiBold.ttf",
    title = MEDIA .. "Fonts\\Cinzel-Bold.ttf",
}

function W.PlainFonts()
    return type(SynisterLootDB) == "table" and SynisterLootDB.plainFonts and true or false
end

function W.SetFont(obj, weight, size)
    if not W.PlainFonts() then
        obj:SetFont(FONTS[weight] or FONTS.regular, size, "")
        if obj:GetFont() then return end
    end
    -- Game font: slightly smaller, since it is wider than the design font.
    obj:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", math.max(9, size - 2), "")
end

-- style = { weight, size, colour }
local STYLES = {
    body = { "regular", 14, C.text },
    strong = { "semi", 14, C.text },
    muted = { "regular", 13, C.muted },
    small = { "regular", 12, C.muted },
    caps = { "medium", 11, C.muted },
    h1 = { "semi", 19, C.text },
    h2 = { "semi", 16, C.text },
    num = { "semi", 17, C.text },
    title = { "title", 15, C.gold },
    button = { "regular", 14, C.text },
}
STYLES.GameFontNormalLarge = STYLES.h1
STYLES.GameFontHighlight = STYLES.strong
STYLES.GameFontNormal = STYLES.strong
STYLES.GameFontHighlightSmall = STYLES.body
STYLES.GameFontDisableSmall = STYLES.muted

function W.Style(fs, style)
    local s = STYLES[style or "body"] or STYLES.body
    W.SetFont(fs, s[1], s[2])
    fs:SetTextColor(s[3][1], s[3][2], s[3][3])
    return fs
end

function W.Colour(fs, c) fs:SetTextColor(c[1], c[2], c[3]) end

-- A font string with no position yet.
function W.Text(parent, style, layer)
    local fs = parent:CreateFontString(nil, layer or "OVERLAY")
    W.Style(fs, style)
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

function W.Label(parent, text, x, y, width, style)
    local fs = W.Text(parent, style)
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    if width then fs:SetWidth(width) end
    fs:SetText(text or "")
    return fs
end

-- Wrapping paragraph text.
function W.Para(parent, text, x, y, width, style)
    local fs = W.Label(parent, text, x, y, width, style or "muted")
    if fs.SetWordWrap then fs:SetWordWrap(true) end
    return fs
end

function W.Caption(parent, text, x, y, width) return W.Label(parent, text, x, y, width, "muted") end
function W.Heading(parent, text, x, y, width) return W.Label(parent, text, x, y, width, "h2") end

-- Small upper-case section label.
function W.Caps(parent, text, x, y, width)
    local fs = W.Label(parent, "", x, y, width, "caps")
    local set = fs.SetText
    function fs:SetText(value) set(self, tostring(value or ""):upper()) end
    fs:SetText(text)
    return fs
end

function W.Divider(parent, x, y, length, vertical, colour)
    local c = colour or C.line
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(c[1], c[2], c[3], 1)
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    if vertical then t:SetSize(1, length) else t:SetSize(length, 1) end
    return t
end

----------------------------------------------------------------------
-- Boxes
----------------------------------------------------------------------
local function skin(f, bg, border)
    if not f.SetBackdrop then return end
    if not f.slSkinned then
        f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
        f.slSkinned = true
    end
    bg, border = bg or C.card, border or C.line
    f:SetBackdropColor(bg[1], bg[2], bg[3], 1)
    f:SetBackdropBorderColor(border[1], border[2], border[3], 1)
end
W.Skin = skin

function W.Backdrop(f, r, g, b)
    skin(f, r and { r, g, b } or C.card, C.line)
end

-- A bordered rectangle: cards, tiles, table frames. kind is the frame type.
function W.Box(parent, width, height, x, y, bg, border, kind)
    local p = CreateFrame(kind or "Frame", nil, parent, "BackdropTemplate")
    p:SetSize(width, height)
    if x then p:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y) end
    skin(p, bg, border)
    function p:SetColours(newBg, newBorder) skin(self, newBg, newBorder) end
    return p
end
W.Panel = W.Box

-- A row of equal tiles with a caption and a number (EP / GP / PR / CP).
function W.Tiles(parent, names, width, x, y, tileBg)
    local frame = W.Box(parent, width, 50, x, y, C.line, C.line)
    local values = {}
    local n = #names
    local inner = width - (n + 1)
    local left = 1
    for i, name in ipairs(names) do
        local w = (i == n) and (width - 1 - left) or math.floor(inner / n)
        local tile = CreateFrame("Frame", nil, frame)
        tile:SetSize(w, 48)
        tile:SetPoint("TOPLEFT", frame, "TOPLEFT", left, -1)
        local bg = tile:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(tile)
        local c = tileBg or C.card
        bg:SetColorTexture(c[1], c[2], c[3], 1)
        W.Caps(tile, name, 10, -7, w - 14)
        values[name] = W.Label(tile, "", 10, -22, w - 14, "num")
        left = left + w + 1
    end
    frame.values = values
    return frame
end

----------------------------------------------------------------------
-- Buttons
----------------------------------------------------------------------
local function paintButton(b)
    if b.slOff then
        skin(b, b.slStyle == "ghost" and C.bg or C.card, C.raised)
        W.Colour(b.text, C.dim)
    elseif b.slStyle == "primary" then
        skin(b, b.slHover and C.goldHi or C.gold, C.goldHi)
        W.Colour(b.text, C.ink)
    elseif b.slSelected then
        skin(b, C.raised, C.gold)
        W.Colour(b.text, C.text)
    else
        local bg = b.slStyle == "ghost" and C.bg or C.card
        skin(b, b.slHover and C.raised or bg, C.line)
        W.Colour(b.text, C.text)
    end
end

-- style: nil = normal, "primary" = the window's main action (gold), "ghost" = outline only.
function W.Button(parent, text, width, x, y, onClick, style, height)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(width, height or 28)
    if x then b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y) end
    b.slStyle = style
    b.text = b:CreateFontString(nil, "OVERLAY")
    W.SetFont(b.text, style == "primary" and "semi" or "regular", style == "primary" and 15 or 14)
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.text:SetText(text)
    function b:SetText(value) self.text:SetText(value) end
    function b:GetText() return self.text:GetText() end
    function b:SetSelected(on)
        self.slSelected = on and true or false
        paintButton(self)
    end
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self) self.slHover = true paintButton(self) end)
    b:SetScript("OnLeave", function(self) self.slHover = false paintButton(self) end)
    b:SetScript("OnEnable", function(self) self.slOff = false paintButton(self) end)
    b:SetScript("OnDisable", function(self) self.slOff = true paintButton(self) end)
    paintButton(b)
    return b
end

-- A selectable card with a title and a line of detail (import scope, etc).
function W.ChoiceCard(parent, title, detail, width, x, y, onClick)
    local b = W.Box(parent, width, 48, x, y, C.card, C.line, "Button")
    b.title = W.Label(b, title, 12, -8, width - 24, "strong")
    b.detail = W.Label(b, detail, 12, -26, width - 24, "small")
    function b:SetSelected(on)
        if on then skin(self, C.raised, C.gold) else skin(self, C.card, C.line) end
    end
    b:SetScript("OnClick", onClick)
    return b
end

-- Underline tab for the bar under the header. Width follows the text.
function W.Tab(parent, text, x, y, onClick)
    local b = CreateFrame("Button", nil, parent)
    b.text = b:CreateFontString(nil, "OVERLAY")
    W.SetFont(b.text, "regular", 15)
    b.text:SetText(text)
    b:SetSize((b.text:GetStringWidth() or 60) + 26, 36)
    b:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
    b.line = b:CreateTexture(nil, "OVERLAY")
    b.line:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
    b.line:SetHeight(2)
    b.line:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    b.line:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
    local function paint()
        if b.slSelected then
            W.SetFont(b.text, "semi", 15)
            W.Colour(b.text, C.gold)
            b.line:Show()
        else
            W.SetFont(b.text, "regular", 15)
            W.Colour(b.text, b.slHover and C.text or C.muted)
            b.line:Hide()
        end
    end
    function b:SetSelected(on)
        self.slSelected = on and true or false
        paint()
    end
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self) self.slHover = true paint() end)
    b:SetScript("OnLeave", function(self) self.slHover = false paint() end)
    paint()
    return b
end

----------------------------------------------------------------------
-- Inputs
----------------------------------------------------------------------
function W.Edit(parent, width, x, y, numeric, placeholder)
    local e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    e:SetSize(width, 28)
    e:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    skin(e, C.card, C.line)
    W.SetFont(e, "regular", 14)
    e:SetTextColor(C.text[1], C.text[2], C.text[3])
    e:SetTextInsets(8, 8, 0, 0)
    e:SetAutoFocus(false)
    if numeric then e:SetNumeric(true) end
    if placeholder then
        e.hint = W.Label(e, placeholder, 8, -7, width - 16, "muted")
        W.Colour(e.hint, C.dim)
    end
    local function hint(self)
        if self.hint then
            if (self:GetText() or "") == "" and not self.slFocus then self.hint:Show() else self.hint:Hide() end
        end
    end
    e:SetScript("OnEscapePressed", function(self)
        if self.onCancel then self.onCancel(self) end
        self:ClearFocus()
    end)
    e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEditFocusGained", function(self)
        self.slFocus = true
        skin(self, C.card, C.gold)
        hint(self)
    end)
    e:SetScript("OnEditFocusLost", function(self)
        self.slFocus = false
        skin(self, C.card, C.line)
        hint(self)
        if self.onCommit then self.onCommit(self) end
    end)
    e:SetScript("OnTextChanged", function(self)
        hint(self)
        if self.onChange then self.onChange(self) end
    end)
    return e
end

-- Multi-line paste box that scrolls with the mouse wheel. Returns the edit box.
function W.TextArea(parent, width, height, x, y)
    local box = W.Box(parent, width, height, x, y, C.card, C.line)
    local scroll = CreateFrame("ScrollFrame", nil, box)
    scroll:SetPoint("TOPLEFT", box, "TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -8, 8)
    local input = CreateFrame("EditBox", nil, scroll)
    input:SetMultiLine(true)
    input:SetAutoFocus(false)
    W.SetFont(input, "regular", 13)
    input:SetTextColor(C.text[1], C.text[2], C.text[3])
    input:SetWidth(width - 18)
    input:SetHeight(height - 16)
    input:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    input:SetScript("OnEditFocusGained", function() skin(box, C.card, C.gold) end)
    input:SetScript("OnEditFocusLost", function() skin(box, C.card, C.line) end)
    scroll:SetScrollChild(input)
    if scroll.SetClipsChildren then scroll:SetClipsChildren(true) end
    local pos = 0
    -- A long paste makes the edit box far taller than the visible area. Without this it would
    -- sit invisibly over everything below it and swallow their clicks.
    local function fit()
        local visible = height - 16
        local tall = input:GetHeight() or visible
        pos = math.max(0, math.min(math.max(0, tall - visible), pos))
        scroll:SetVerticalScroll(pos)
        if input.SetHitRectInsets then
            input:SetHitRectInsets(0, 0, pos, math.max(0, tall - visible - pos))
        end
    end
    input:SetScript("OnSizeChanged", fit)
    input.fit = fit
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        pos = pos - delta * 28
        fit()
    end)
    box:EnableMouse(true)
    box:SetScript("OnMouseDown", function() input:SetFocus() end)
    input.box = box
    return input
end

function W.Check(parent, text, x, y, onClick)
    local c = CreateFrame("CheckButton", nil, parent, "BackdropTemplate")
    c:SetSize(16, 16)
    c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    skin(c, C.card, C.muted)
    c:SetCheckedTexture(WHITE)
    local k = c:GetCheckedTexture()
    if k then
        k:ClearAllPoints()
        k:SetPoint("TOPLEFT", c, "TOPLEFT", 4, -4)
        k:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -4, 4)
        k:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
    end
    c.label = W.Label(parent, text, x + 24, y - 1)
    local hit = CreateFrame("Button", nil, parent)
    hit:SetPoint("TOPLEFT", c, "TOPRIGHT", 0, 2)
    hit:SetPoint("BOTTOMRIGHT", c.label, "BOTTOMRIGHT", 0, -3)
    hit:SetScript("OnClick", function() if c:IsEnabled() then c:Click() end end)
    c:SetScript("OnClick", function(self) if onClick then onClick(self, self:GetChecked() and true or false) end end)
    c:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    c:SetScript("OnDisable", function(self) self:SetAlpha(0.4) end)
    return c
end

-- The round marker on a bid option. ring:Set(colour, filled)
function W.Ring(parent)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetTexture(RADIO)
    t:SetSize(18, 18)
    if t.SetDesaturated then t:SetDesaturated(true) end
    function t:Set(colour, filled)
        if filled then self:SetTexCoord(0.25, 0.5, 0, 1) else self:SetTexCoord(0, 0.25, 0, 1) end
        self:SetVertexColor(colour[1], colour[2], colour[3], 1)
    end
    t:Set(C.muted, false)
    return t
end

----------------------------------------------------------------------
-- Badges, chips, progress
----------------------------------------------------------------------
local PILL = {
    green = { C.green, C.greenLine },
    gold = { C.gold, hex("7A5E26") },
    red = { C.red, hex("7A3A33") },
    grey = { C.muted, C.line },
}

-- Outlined status badge: pill:Set("Bidding open", "green"); pill:Set(nil) hides it.
function W.Pill(parent, point, relPoint, x, y)
    local p = W.Box(parent, 60, 20, nil, nil, C.card, C.line)
    p:SetPoint(point, parent, relPoint or point, x, y)
    p.text = p:CreateFontString(nil, "OVERLAY")
    W.SetFont(p.text, "semi", 12)
    p.text:SetPoint("CENTER", p, "CENTER", 0, 0)
    function p:Set(text, kind)
        if not text or text == "" then
            self:Hide()
            return
        end
        local c = PILL[kind or "grey"] or PILL.grey
        self.text:SetText(text)
        W.Colour(self.text, c[1])
        skin(self, C.card, c[2])
        self:SetWidth((self.text:GetStringWidth() or 44) + 18)
        self:Show()
    end
    p:Hide()
    return p
end

-- A row of small tags that wraps. chips:Set({ { text, kind }, ... }); kind: nil | "gold" | "muted"
function W.Chips(parent, width, x, y, maxRows)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width, 22 * (maxRows or 1) + 4 * ((maxRows or 1) - 1))
    holder:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    local pool = {}
    function holder:Set(items)
        local cx, row = 0, 0
        local shown = 0
        for i, item in ipairs(items) do
            local chip = pool[i]
            if not chip then
                chip = W.Box(holder, 40, 22, nil, nil, C.raised, C.raised)
                chip.text = chip:CreateFontString(nil, "OVERLAY")
                W.SetFont(chip.text, "regular", 13)
                chip.text:SetPoint("CENTER", chip, "CENTER", 0, 0)
                pool[i] = chip
            end
            local kind = item[2]
            chip.text:SetText(item[1])
            if kind == "gold" then
                skin(chip, C.bg, C.gold)
                W.Colour(chip.text, C.gold)
            elseif kind == "muted" then
                skin(chip, C.bg, C.line)
                W.Colour(chip.text, C.muted)
            else
                skin(chip, C.raised, C.raised)
                W.Colour(chip.text, C.text)
            end
            local w = (chip.text:GetStringWidth() or 50) + 16
            if cx > 0 and cx + w > width then
                cx, row = 0, row + 1
            end
            if row >= (maxRows or 1) then
                chip:Hide()
            else
                chip:SetWidth(w)
                chip:ClearAllPoints()
                chip:SetPoint("TOPLEFT", holder, "TOPLEFT", cx, -row * 26)
                chip:Show()
                shown = shown + 1
                cx = cx + w + 6
            end
        end
        for i = #items + 1, #pool do pool[i]:Hide() end
        holder.rows = shown > 0 and math.min(row + 1, maxRows or 1) or 0
        return shown
    end
    return holder
end

-- Thin countdown bar: bar:Set(0..1)
function W.Progress(parent, width, x, y)
    local track = CreateFrame("Frame", nil, parent)
    track:SetSize(width, 4)
    track:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    local bg = track:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(track)
    bg:SetColorTexture(C.raised[1], C.raised[2], C.raised[3], 1)
    local fill = track:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", track, "TOPLEFT", 0, 0)
    fill:SetHeight(4)
    function track:Set(fraction, colour)
        fraction = math.max(0, math.min(1, fraction or 0))
        local c = colour or C.gold
        fill:SetColorTexture(c[1], c[2], c[3], 1)
        if fraction <= 0 then
            fill:Hide()
        else
            fill:SetWidth(math.max(1, width * fraction))
            fill:Show()
        end
    end
    track:Set(0)
    return track
end

----------------------------------------------------------------------
-- Windows
----------------------------------------------------------------------
W.windows = {}
W.HEADER = 46 -- height of the title bar; content starts below it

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
-- Windows are opaque and each one comes fully to the front when shown or clicked.
-- strata lets the bid window sit above the others.
function W.Window(name, subtitle, width, height, escapeCloses, default, strata)
    local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    f.slName = name
    f.slDefault = default or { "CENTER", "CENTER", 0, 0 }
    f:SetSize(width, height)
    placeWindow(f)
    f:SetFrameStrata(strata or "MEDIUM")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    skin(f, C.bg, C.line)
    local fill = f:CreateTexture(nil, "BACKGROUND")
    fill:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    fill:SetColorTexture(C.bg[1], C.bg[2], C.bg[3], 1)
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

    -- Title bar: crest, name, optional subtitle, close.
    local bar = f:CreateTexture(nil, "BORDER")
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    bar:SetHeight(W.HEADER - 1)
    bar:SetColorTexture(C.card[1], C.card[2], C.card[3], 1)
    W.Divider(f, 1, -W.HEADER, width - 2)
    local crest = f:CreateTexture(nil, "ARTWORK")
    crest:SetTexture(W.CREST)
    crest:SetSize(34, 34)
    crest:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -6)
    f.title = W.Label(f, "SYNISTER LOOT", 52, -15, nil, "title")
    f.subtitle = W.Text(f, "muted")
    f.subtitle:SetPoint("LEFT", f.title, "RIGHT", 12, 0)
    f.subtitle:SetText(subtitle or "")
    function f:SetSubtitle(text) self.subtitle:SetText(text or "") end

    local close = W.Box(f, 26, 26, nil, nil, C.card, C.line, "Button")
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -10)
    local x = close:CreateTexture(nil, "ARTWORK")
    x:SetTexture("Interface\\Buttons\\UI-StopButton")
    x:SetSize(12, 12)
    x:SetPoint("CENTER", close, "CENTER", 0, 0)
    x:SetVertexColor(C.muted[1], C.muted[2], C.muted[3])
    close:SetScript("OnEnter", function() x:SetVertexColor(1, 1, 1) end)
    close:SetScript("OnLeave", function() x:SetVertexColor(C.muted[1], C.muted[2], C.muted[3]) end)
    close:SetScript("OnClick", function() f:Hide() end)
    f.closeButton = close
    f.pill = W.Pill(f, "TOPRIGHT", "TOPRIGHT", -46, -13)

    if escapeCloses and UISpecialFrames then tinsert(UISpecialFrames, name) end
    f:Hide()
    return f
end

----------------------------------------------------------------------
-- Tables
----------------------------------------------------------------------
-- Adds text columns to a row: cols = { { width, "LEFT"|"RIGHT"|"CENTER" }, ... }
function W.Columns(row, cols, style)
    row.cells = {}
    local x = 0
    for i, col in ipairs(cols) do
        local fs = W.Text(row, style or "body")
        fs:SetPoint("LEFT", row, "LEFT", x + 12, 0)
        fs:SetWidth(col[1] - 24)
        fs:SetJustifyH(col[2] or "LEFT")
        fs:SetJustifyV("MIDDLE")
        row.cells[i] = fs
        x = x + col[1]
    end
end

-- Column headings on a darker strip. onSort(index) makes them clickable.
function W.ColumnHead(parent, cols, titles, x, y, width, onSort)
    local head = CreateFrame("Frame", nil, parent)
    head:SetSize(width, 28)
    head:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    local bg = head:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(head)
    bg:SetColorTexture(C.card[1], C.card[2], C.card[3], 1)
    W.Columns(head, cols, "caps")
    local left = 0
    for i, text in ipairs(titles) do
        head.cells[i]:SetText(text:upper())
        if onSort then
            local b = CreateFrame("Button", nil, head)
            b:SetSize(cols[i][1], 28)
            b:SetPoint("TOPLEFT", head, "TOPLEFT", left, 0)
            b:SetScript("OnClick", function() onSort(i) end)
        end
        left = left + cols[i][1]
    end
    function head:Mark(index)
        for i, cell in ipairs(self.cells) do W.Colour(cell, i == index and C.gold or C.muted) end
    end
    W.Divider(parent, x, y - 28, width)
    return head
end

-- A bordered table: heading strip plus a scrolling list. Returns list, head.
function W.Table(parent, cols, titles, width, height, rowHeight, x, y, build, fill, onSort)
    local frame = W.Box(parent, width, height, x, y, C.bg, C.line)
    local head = W.ColumnHead(frame, cols, titles, 1, -1, width - 2, onSort)
    local list = W.List(frame, width - 2, height - 31, rowHeight, 1, -30, function(row)
        W.Columns(row, cols)
        if build then build(row) end
    end, fill)
    list.frame = frame
    return list, head
end

-- A scrolling list of pooled rows. build(row) runs once per row, fill(row, item, index) on refresh.
-- Scrolls with the mouse wheel; a thin bar on the right shows the position.
-- plain = true leaves out the row lines and highlight (for lists of cards).
function W.List(parent, width, height, rowHeight, x, y, build, fill, plain)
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
    thumb:SetColorTexture(C.muted[1], C.muted[2], C.muted[3], 0.6)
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
                row:SetSize(width, rowHeight)
                row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -(i - 1) * rowHeight)
                local sel = row:CreateTexture(nil, "BACKGROUND")
                sel:SetAllPoints(row)
                sel:SetColorTexture(C.raised[1], C.raised[2], C.raised[3], 1)
                sel:Hide()
                row.selected = sel
                if not plain then
                    local line = row:CreateTexture(nil, "BORDER")
                    line:SetColorTexture(C.line[1], C.line[2], C.line[3], 1)
                    line:SetHeight(1)
                    line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
                    line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
                    row:SetHighlightTexture(WHITE)
                    local hl = row:GetHighlightTexture()
                    if hl then hl:SetVertexColor(1, 1, 1, 0.04) end
                end
                if build then build(row) end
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
