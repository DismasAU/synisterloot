-- The raid member's bidding window.
local _, SL = ...
local W = SL.W
local Bid = SL:NewModule("BidWindow")

local frame
local choice
local CLASS_LABEL

local function className(file)
    if not CLASS_LABEL then CLASS_LABEL = LOCALIZED_CLASS_NAMES_MALE or {} end
    return CLASS_LABEL[file] or (file:sub(1, 1) .. file:sub(2):lower())
end

local function bisDisplay(text)
    if not text or text == "" then return nil end
    local parts = {}
    for _, group in ipairs(SL.Split(text, ";")) do
        local class, specs = group:match("^([^:]+):(.*)$")
        if class then
            parts[#parts + 1] = SL.ClassColor(class, className(class)) .. " " .. specs:gsub(",", ", ")
        end
    end
    if #parts == 0 then return nil end
    return table.concat(parts, "  |cff888888/|r  ")
end

local function build()
    local f = W.Window("SynisterLootBidWindow", "Synister Loot", 380, 366, false)
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", 320, 60)
    frame = f

    f.status = W.Label(f, "", 230, -14, 120)
    f.status:SetJustifyH("RIGHT")

    local icon = CreateFrame("Button", nil, f)
    icon:SetSize(40, 40)
    icon:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -38)
    icon.tex = icon:CreateTexture(nil, "ARTWORK")
    icon.tex:SetAllPoints(icon)
    icon:SetScript("OnEnter", function(self) if SL.Session.cur then W.ItemTooltip(self, SL.Session.cur.itemID) end end)
    icon:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.icon = icon

    f.item = W.Label(f, "", 62, -40, 300, "GameFontNormal")
    f.cost = W.Label(f, "", 62, -60, 300)
    f.bis = W.Label(f, "", 14, -86, 352)
    f.bis:SetHeight(38)

    local heads = { "EP", "GP", "PR", "CP" }
    f.stats = {}
    for i, head in ipairs(heads) do
        local x = 14 + (i - 1) * 90
        local h = W.Label(f, head, x, -130, 80)
        h:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3])
        f.stats[head] = W.Label(f, "0", x, -144, 86, "GameFontHighlight")
    end

    f.note = W.Label(f, "", 14, -170, 352)
    f.note:SetTextColor(W.RED[1], W.RED[2], W.RED[3])

    f.options = {}
    local function option(key, y)
        local c = W.Check(f, "", 12, y, function()
            choice = key
            Bid:Refresh()
        end)
        f.options[key] = c
        return c
    end
    option("MS", -188)
    option("OS", -212)
    option("COS", -236)
    option("PASS", -260)
    f.amount = W.Edit(f, 60, 250, -237, true)
    f.amountLabel = W.Label(f, "CP", 320, -241, 40)

    f.submit = W.Button(f, "Submit response", 180, 100, -292, function()
        if not choice then return end
        local ok, why = SL.Session:Submit(choice, tonumber(f.amount:GetText()) or 0)
        if not ok then
            f.result:SetText(why or "")
            f.result:SetTextColor(W.RED[1], W.RED[2], W.RED[3])
        end
    end)
    f.result = W.Label(f, "", 14, -322, 352)
    f.result:SetJustifyH("CENTER")
    f.foot = W.Label(f, "Your bid is private and visible only to the Master Looter.", 14, -344, 352)
    f.foot:SetJustifyH("CENTER")
    f.foot:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3])

    local elapsed, slow = 0, 0
    f:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.2 then return end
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
    if cur.state == "open" then
        local left = math.max(0, math.ceil(cur.endsAt - GetTime()))
        frame.status:SetText("Bidding open  " .. left .. "s")
        frame.status:SetTextColor(W.GREEN[1], W.GREEN[2], W.GREEN[3])
    elseif cur.state == "closed" then
        frame.status:SetText("Bidding closed")
        frame.status:SetTextColor(W.GOLD[1], W.GOLD[2], W.GOLD[3])
    else
        frame.status:SetText("")
    end
end

function Bid:Refresh()
    local cur = SL.Session.cur
    if not frame or not cur then return end
    local f = frame
    local info = SL.Items.Info(cur.itemID)
    cur.named = info.name ~= nil
    f.item:SetText(info.display)
    if info.icon then f.icon.tex:SetTexture(info.icon) end

    local ep, gp, pr, cp = SL.epgp:Get(SL.me)
    f.stats.EP:SetText(SL.FormatInt(ep))
    f.stats.GP:SetText(SL.FormatInt(gp))
    f.stats.PR:SetText(SL.FormatPR(pr))
    f.stats.CP:SetText(SL.FormatInt(cp))

    if cur.cosmeticOnly then
        f.cost:SetText("Cosmetic item - Cosmetic Points only")
    else
        f.cost:SetText(cur.msCost .. " GP Main Spec  /  " .. cur.osCost .. " GP Off Spec")
    end

    local bis = bisDisplay(cur.bis)
    local lines = {}
    if bis then lines[#lines + 1] = "|cffe0be78Best in Slot:|r " .. bis end
    if SL.Session:PersonalBis(cur.itemID) then lines[#lines + 1] = "|cff66e673On your personal BiS list|r" end
    f.bis:SetText(table.concat(lines, "\n"))

    local canGear, why = SL.Session:MyEligibility()
    f.note:SetText(canGear and "" or (why or ""))

    local open = cur.state == "open"
    local function setup(key, label, enabled)
        local c = f.options[key]
        c.label:SetText(label)
        if enabled and open then c:Enable() else c:Disable() end
        c.label:SetTextColor(enabled and 1 or 0.5, enabled and 1 or 0.5, enabled and 1 or 0.5)
        if not enabled and choice == key then choice = nil end
        c:SetChecked(choice == key)
    end
    setup("MS", string.format("Main Spec - %d GP  (PR after: %s)", cur.msCost,
        SL.FormatPR(SL.epgp:PRAfter(SL.me, cur.msCost))), canGear)
    setup("OS", string.format("Off Spec - %d GP  (PR after: %s)", cur.osCost,
        SL.FormatPR(SL.epgp:PRAfter(SL.me, cur.osCost))), canGear)
    setup("COS", "Cosmetic - bid Cosmetic Points:", cp >= (SL.settings.cpMinBid or 10))
    setup("PASS", "Pass", true)

    if open and choice then f.submit:Enable() else f.submit:Disable() end

    if cur.state == "awarded" then
        local label = SL.Session.TYPE_LABEL[cur.winType] or ""
        f.result:SetText(string.format("%s wins - %s", cur.winner or "?", label))
        f.result:SetTextColor(W.GOLD[1], W.GOLD[2], W.GOLD[3])
    elseif cur.state == "cancelled" then
        f.result:SetText("Bidding ended with no award.")
        f.result:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3])
    elseif cur.error then
        f.result:SetText(cur.error)
        f.result:SetTextColor(W.RED[1], W.RED[2], W.RED[3])
    elseif cur.pending then
        f.result:SetText("Sending...")
        f.result:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3])
    elseif cur.confirmed then
        f.result:SetText("Registered: " .. (SL.Session.TYPE_LABEL[cur.confirmed] or cur.confirmed)
            .. (open and "  (you can change it until bidding closes)" or ""))
        f.result:SetTextColor(W.GREEN[1], W.GREEN[2], W.GREEN[3])
    else
        f.result:SetText(open and "Choose a response and submit." or "")
        f.result:SetTextColor(W.GREY[1], W.GREY[2], W.GREY[3])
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
            end
            Bid:Show()
            frame.sid = cur and cur.id
            if frame.amount and choice == nil then frame.amount:SetText(tostring(SL.settings.cpMinBid or 10)) end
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
