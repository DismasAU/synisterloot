-- A round button on the edge of the minimap. Left-click opens the main window,
-- right-click the Master Looter window, and dragging slides it around the rim.
-- Its position and whether it is hidden are saved per account.
local _, SL = ...
local Button = SL:NewModule("MinimapButton")
local W = SL.W

local button

local function saved()
    SynisterLootDB.minimap = SynisterLootDB.minimap or {}
    return SynisterLootDB.minimap
end

local function place()
    local angle = math.rad(saved().angle or 215)
    local radius = ((Minimap:GetWidth() or 140) / 2) + 6
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function follow()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale() or 1
    if not mx or not px or scale == 0 then return end
    saved().angle = math.deg(math.atan2(py / scale - my, px / scale - mx))
    place()
end

local function tooltip(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Synister Loot")
    if SL.epgp and SL.me then
        local ep, gp, pr, cp = SL.epgp:Get(SL.me)
        GameTooltip:AddLine(("EP %d   GP %d   PR %.3f   CP %d"):format(ep, gp, pr, cp), 1, 1, 1)
    end
    GameTooltip:AddLine("Left-click: open Synister Loot", 0.7, 0.7, 0.7)
    if SL.Loot:CanMaster() then
        GameTooltip:AddLine("Right-click: Master Looter window", 0.7, 0.7, 0.7)
    end
    GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

function Button:Build()
    if button or not Minimap then return button end
    button = CreateFrame("Button", "SynisterLootMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local back = button:CreateTexture(nil, "BACKGROUND")
    back:SetSize(20, 20)
    back:SetPoint("TOPLEFT", button, "TOPLEFT", 7, -5)
    back:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(19, 19)
    icon:SetPoint("TOPLEFT", button, "TOPLEFT", 6, -5)
    icon:SetTexture(W.CREST)
    local ring = button:CreateTexture(nil, "OVERLAY")
    ring:SetSize(53, 53)
    ring:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:SetScript("OnClick", function(_, mouse)
        if mouse ~= "RightButton" then
            SL.MainWindow:Toggle()
        elseif SL.Loot:CanMaster() then
            SL.MasterWindow:Toggle()
        end
    end)
    button:SetScript("OnDragStart", function(self)
        if GameTooltip then GameTooltip:Hide() end
        self:SetScript("OnUpdate", follow)
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", tooltip)
    button:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    place()
    return button
end

function Button:Refresh()
    if not self:Build() then return end
    if saved().hide then button:Hide() else button:Show() end
end

-- Returns true when the button is now shown.
function Button:Toggle()
    local s = saved()
    s.hide = not s.hide or nil
    self:Refresh()
    return not s.hide
end

function Button:Reset()
    saved().angle = nil
    if button then place() end
end

function Button:OnLogin()
    self:Refresh()
end
