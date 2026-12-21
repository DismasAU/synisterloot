-- The raid member's bidding window (design: UX Pass/Main.dc.html).
local _, SL = ...
local W = SL.W
local C = W.C
local Bid = SL:NewModule("BidWindow")

local DOT = " \194\183 "
local frame
local choice
local cpBid = 10
local CLASS_LABEL

local ORDER = { "MS", "OS", "COS", "PASS" }

local function className(file)
    if not CLASS_LABEL then CLASS_LABEL = LOCALIZED_CLASS_NAMES_MALE or {} end
    return CLASS_LABEL[file] or (file:sub(1, 1) .. file:sub(2):lower())
end

-- "WARRIOR:Arms,Fury;ROGUE:Combat" -> one chip per class and spec.
local function bisChips(text)
    local chips = {}
    for _, group in ipairs(SL.Split(text or "", ";")) do
        local class, specs = group:match("^([^:]+):(.*)$")
        if class then
            for _, spec in ipairs(SL.Split(specs, ",")) do
                chips[#chips + 1] = { SL.ClassColor(class, className(class)) .. DOT .. spec }
            end
        end
    end
    return chips
end

local function cpLimits()
    local _, _, _, cp = SL.epgp:Get(SL.me)
    local min = SL.settings.cpMinBid or 10
    local step = math.max(1, SL.settings.cpIncrement or 5)
    return min, step, cp
end

local function setCp(value)
    local min, step, cp = cpLimits()
    value = math.floor((value - min) / step + 0.5) * step + min
    local max = min + math.floor(math.max(0, cp - min) / step) * step
    cpBid = math.max(min, math.min(max, value))
end

local function build()
    local f = W.Window("SynisterLootBidWindow", nil, 420, 616, false, { "LEFT", "LEFT", 40, 40 }, "DIALOG")
    frame = f

    -- Countdown
    f.timer = W.Progress(f, 322, 14, -57)
    f.left = W.Label(f, "", 344, -51, 62, "muted")
    f.left:SetJustifyH("RIGHT")
    W.Divider(f, 1, -70, 418, false, C.raised)

    -- Item
    local icon = W.Box(f, 48, 48, 14, -82, C.raised, C.epic, "Button")
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetPoint("TOPLEFT", icon, "TOPLEFT", 2, -2)
    icon.tex:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -2, 2)
    icon.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    icon:SetScript("OnEnter", function(self) if SL.Session.cur then W.ItemTooltip(self, SL.Session.cur.itemID) end end)
    icon:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.icon = icon
    f.item = W.Label(f, "", 74, -84, 262, "h1")
    f.kind = W.Label(f, "", 74, -109, 262, "muted")
    f.cost = W.Label(f, "", 340, -84, 66, "h1")
    f.cost:SetJustifyH("RIGHT")
    f.costUnit = W.Caps(f, "GP", 340, -110, 66)
    f.costUnit:SetJustifyH("RIGHT")

    -- Best in Slot
    f.bisHead = W.Caps(f, "Best in Slot", 14, -144, 392)
    f.bis = W.Chips(f, 392, 14, -160, 2)

    -- Your own standing
    -- Everything below the BiS chips sits in one frame, so it can move up when they need one row.
    local lower = CreateFrame("Frame", nil, f)
    lower:SetSize(420, 616)
    lower:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    f.lower = lower
    f.tiles = W.Tiles(lower, { "EP", "GP", "PR", "CP" }, 392, 14, -218)
    f.stats = f.tiles.values

    f.note = W.Label(lower, "", 14, -276, 392, "muted")

    -- Response options
    f.options = {}
    for i, key in ipairs(ORDER) do
        local card = W.Box(lower, 392, 46, 14, -298 - (i - 1) * 52, C.card, C.line, "Button")
        card.key = key
        card.ring = W.Ring(card)
        card.ring:SetPoint("LEFT", card, "LEFT", 11, 0)
        card.label = W.Label(card, SL.Session.TYPE_LABEL[key], 40, -7, 240, "h2")
        card.sub = W.Label(card, "", 40, -26, 270, "small")
        card.cost = W.Text(card, "strong")
        card.cost:SetPoint("RIGHT", card, "RIGHT", -12, 0)
        card.cost:SetJustifyH("RIGHT")
        card:SetScript("OnClick", function(self)
            if self.locked then return end
            choice = self.key
            Bid:Refresh()
        end)
        f.options[key] = card
    end

    -- Cosmetic bid stepper: sits on the right of the Cosmetic card while Cosmetic is selected
    local cp = CreateFrame("Frame", nil, f.options.COS)
    cp:SetSize(144, 28)
    cp:SetPoint("RIGHT", f.options.COS, "RIGHT", -9, 0)
    cp.up = W.Button(cp, "+", 30, 114, 0, function()
        local _, step = cpLimits()
        setCp(cpBid + step)
        Bid:Refresh()
    end)
    cp.value = W.Label(cp, "", 32, -5, 80, "num")
    cp.value:SetJustifyH("CENTER")
    cp.down = W.Button(cp, "-", 30, 0, 0, function()
        local _, step = cpLimits()
        setCp(cpBid - step)
        Bid:Refresh()
    end)
    f.cp = cp

    f.result = W.Label(lower, "", 14, -510, 392, "muted")
    f.submit = W.Button(lower, "Submit response", 392, 14, -534, function()
        if not choice then return end
        local ok, why = SL.Session:Submit(choice, choice == "COS" and cpBid or 0)
        if not ok then
            f.result:SetText(why or "")
            W.Colour(f.result, C.red)
        end
    end, "primary", 40)
    f.foot = W.Label(lower, "Your bid is private and visible only to the Master Looter.", 14, -586, 392, "small")
    f.foot:SetJustifyH("CENTER")

    local elapsed, slow = 0, 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.1 then return end
        slow = slow + elapsed
        elapsed = 0
        Bid:Tick()
        -- Keep retrying until the item's name has loaded.
        local cur = SL.Session.cur
        if slow >= 1 then
            slow = 0
            if cur and not cur.named then Bid:Refresh() end
        end
    end)
end

function Bid:Tick()
    local cur = SL.Session.cur
    if not frame or not cur then return end
    local f = frame
    if cur.state == "open" then
        local remaining = math.max(0, cur.endsAt - GetTime())
        cur.span = math.max(cur.span or 0, remaining, 1)
        f.timer:Set(remaining / cur.span, remaining <= 5 and C.red or C.gold)
        f.left:SetText(math.ceil(remaining) .. "s left")
        f.pill:Set("Bidding open", "green")
    else
        f.timer:Set(0)
        f.left:SetText("")
        if cur.state == "closed" then
            f.pill:Set("Bidding closed", "gold")
        elseif cur.state == "awarded" then
            f.pill:Set("Awarded", "gold")
        elseif cur.state == "cancelled" then
            f.pill:Set("No award", "grey")
        else
            f.pill:Set(nil)
        end
    end
end

function Bid:Refresh()
    local cur = SL.Session.cur
    if not frame or not cur then return end
    local f = frame
    local info = SL.Items.Info(cur.itemID)
    cur.named = info.name ~= nil
    local r, g, b = SL.Items.QualityColour(info)
    f.item:SetText(info.name or ("Item " .. cur.itemID))
    f.item:SetTextColor(r, g, b)
    f.kind:SetText(SL.Items.Describe(info))
    if f.icon.SetBackdropBorderColor then f.icon:SetBackdropBorderColor(r, g, b, 1) end
    if info.icon then f.icon.tex:SetTexture(info.icon) end

    local ep, gp, pr, cp = SL.epgp:Get(SL.me)
    f.stats.EP:SetText(SL.FormatInt(ep))
    f.stats.GP:SetText(SL.FormatInt(gp))
    f.stats.PR:SetText(SL.FormatPR(pr))
    f.stats.CP:SetText(SL.FormatInt(cp))

    if cur.cosmeticOnly then
        f.cost:SetText("")
        f.costUnit:SetText("Cosmetic")
    else
        f.cost:SetText(tostring(cur.msCost))
        f.costUnit:SetText("GP")
    end

    -- Best in Slot
    local chips = bisChips(cur.bis)
    local phase = SL.settings.bisPhase
    f.bisHead:SetText("Best in Slot" .. (phase and (DOT .. "Phase " .. tostring(phase)) or ""))
    if #chips == 0 then chips[1] = { "Not on any imported BiS list", "muted" } end
    if SL.Session:PersonalBis(cur.itemID) then chips[#chips + 1] = { "On your BiS list", "gold" } end
    f.bis:Set(chips)
    -- Close the gap a single row of chips would leave, keeping the window's top edge where it is.
    local lift = (2 - math.max(1, f.bis.rows or 2)) * 26
    if lift ~= f.lift then
        f.lift = lift
        local left, top = f:GetLeft(), f:GetTop()
        f.lower:ClearAllPoints()
        f.lower:SetPoint("TOPLEFT", f, "TOPLEFT", 0, lift)
        f:SetHeight(616 - lift)
        if left and top and UIParent then
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end
    end

    -- Eligibility
    local canGear, why = SL.Session:MyEligibility()
    if canGear then
        f.note:SetText("Your class can equip this item.")
        W.Colour(f.note, C.green)
    else
        f.note:SetText(why or "Main Spec and Off Spec are locked for your class.")
        W.Colour(f.note, C.gold)
    end

    -- Options
    local open = cur.state == "open"
    local minCp, step = cpLimits()
    setCp(cpBid)
    local canCos = cp >= minCp
    local gearLock = cur.cosmeticOnly and "Cosmetic bids only" or "Your class can't equip this"
    local spec = {
        MS = { not canGear, "Resulting PR " .. SL.FormatPR(SL.epgp:PRAfter(SL.me, cur.msCost)),
            cur.msCost .. " GP", gearLock },
        OS = { not canGear, "Resulting PR " .. SL.FormatPR(SL.epgp:PRAfter(SL.me, cur.osCost)),
            cur.osCost .. " GP", gearLock },
        COS = { not canCos, "Spend Cosmetic Points instead of GP", cpBid .. " CP",
            "You need at least " .. minCp .. " Cosmetic Points" },
        PASS = { false, "No bid on this item", "", "" },
    }
    for _, key in ipairs(ORDER) do
        local card, s = f.options[key], spec[key]
        local locked = s[1]
        if locked and choice == key then choice = nil end
        card.locked = locked or not open
        local on = choice == key
        local tone = W.TONE[key]
        card:SetColours(on and C.raised or C.card, on and tone or C.line)
        card.ring:Set(locked and C.dim or tone, on)
        W.Colour(card.label, locked and C.dim or C.text)
        card.sub:SetText(locked and s[4] or s[2])
        W.Colour(card.sub, locked and C.dim or C.muted)
        card.cost:SetText(locked and "Locked" or s[3])
        W.Colour(card.cost, locked and C.dim or C.text)
        card:SetAlpha((open or on) and 1 or 0.6)
    end

    if choice == "COS" and open then
        f.options.COS.sub:SetText("Your bid" .. DOT .. "min " .. minCp .. ", steps of " .. step)
        f.options.COS.cost:SetText("")
        f.cp.value:SetText(cpBid .. " CP")
        f.cp:Show()
    else
        f.cp:Hide()
    end

    f.submit:SetText(cur.confirmed and "Update response" or "Submit response")
    if open and choice then f.submit:Enable() else f.submit:Disable() end

    if cur.state == "awarded" then
        local label = SL.Session.TYPE_LABEL[cur.winType] or ""
        f.result:SetText((cur.winner or "?") .. " wins" .. DOT .. label)
        W.Colour(f.result, C.gold)
    elseif cur.state == "cancelled" then
        f.result:SetText("Bidding ended with no award.")
        W.Colour(f.result, C.muted)
    elseif cur.error then
        f.result:SetText(cur.error)
        W.Colour(f.result, C.red)
    elseif cur.pending then
        f.result:SetText("Sending...")
        W.Colour(f.result, C.muted)
    elseif cur.confirmed then
        local name = SL.Session.TYPE_LABEL[cur.confirmed] or cur.confirmed
        if cur.confirmed ~= "PASS" then name = name .. " bid" end
        f.result:SetText(name .. " registered." .. (open and " You can change it until bidding closes." or ""))
        W.Colour(f.result, C.green)
    else
        f.result:SetText(open and "Choose a response and submit." or "")
        W.Colour(f.result, C.muted)
    end
    self:Tick()
end

function Bid:Show()
    if not frame then build() end
    frame:Show()
    self:Refresh()
end

function Bid:OnInit()
    SL:Listen("SESSION_PLAYER", function(what)
        local cur = SL.Session.cur
        if what == "start" then
            if not (frame and frame:IsShown() and cur and frame.sid == cur.id) then
                choice = nil
                cpBid = SL.settings.cpMinBid or 10
            end
            Bid:Show()
            frame.sid = cur and cur.id
            if PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then pcall(PlaySound, SOUNDKIT.READY_CHECK) end
        elseif frame then
            Bid:Refresh()
            if what == "end" and cur then
                local id = cur.id
                SL.After(6, function()
                    local now = SL.Session.cur
                    if frame and (not now or (now.id == id and now.state ~= "open")) then frame:Hide() end
                end)
            end
        end
    end)
    SL:Listen("STANDINGS", function() if frame and frame:IsShown() then Bid:Refresh() end end)
    SL:On("GET_ITEM_INFO_RECEIVED", function() if frame and frame:IsShown() then Bid:Refresh() end end)
end
