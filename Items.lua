-- Item pricing and class eligibility.
local _, SL = ...
local Items = {}
SL.Items = Items

-- Default GP cost per equipment slot (Main Spec price).
Items.SLOT_PRICES = {
    INVTYPE_HEAD = 100, INVTYPE_SHOULDER = 100, INVTYPE_CHEST = 100, INVTYPE_ROBE = 100,
    INVTYPE_WAIST = 100, INVTYPE_LEGS = 100, INVTYPE_FEET = 100, INVTYPE_WRIST = 100,
    INVTYPE_HAND = 100, INVTYPE_FINGER = 100, INVTYPE_NECK = 100, INVTYPE_CLOAK = 100,
    INVTYPE_SHIELD = 125, INVTYPE_HOLDABLE = 125,
    INVTYPE_WEAPON = 150, INVTYPE_WEAPONMAINHAND = 150, INVTYPE_WEAPONOFFHAND = 150,
    INVTYPE_TRINKET = 150,
    INVTYPE_2HWEAPON = 200,
    INVTYPE_RANGED = 100, INVTYPE_RANGEDRIGHT = 100, INVTYPE_THROWN = 100, INVTYPE_RELIC = 100,
}

Items.SLOT_ORDER = {
    "INVTYPE_HEAD", "INVTYPE_NECK", "INVTYPE_SHOULDER", "INVTYPE_CLOAK", "INVTYPE_CHEST",
    "INVTYPE_ROBE", "INVTYPE_WRIST", "INVTYPE_HAND", "INVTYPE_WAIST", "INVTYPE_LEGS",
    "INVTYPE_FEET", "INVTYPE_FINGER", "INVTYPE_TRINKET", "INVTYPE_WEAPON",
    "INVTYPE_WEAPONMAINHAND", "INVTYPE_WEAPONOFFHAND", "INVTYPE_2HWEAPON", "INVTYPE_SHIELD",
    "INVTYPE_HOLDABLE", "INVTYPE_RANGED", "INVTYPE_RANGEDRIGHT", "INVTYPE_THROWN", "INVTYPE_RELIC",
}

local ITEM_CLASS_WEAPON, ITEM_CLASS_ARMOR = 2, 4

local function set(list)
    local out = {}
    for _, v in ipairs(list) do out[v] = true end
    return out
end

-- Armour subclasses: 1 cloth, 2 leather, 3 mail, 4 plate, 6 shield, 7 libram, 8 idol, 9 totem.
-- Weapon subclasses: 0 axe, 1 2H axe, 2 bow, 3 gun, 4 mace, 5 2H mace, 6 polearm, 7 sword,
-- 8 2H sword, 10 staff, 13 fist, 15 dagger, 16 thrown, 18 crossbow, 19 wand.
-- A class is listed with everything it can ever learn to use, whatever its level.
Items.PROFICIENCY = {
    WARRIOR = { armor = set { 1, 2, 3, 4, 6 }, weapon = set { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 } },
    PALADIN = { armor = set { 1, 2, 3, 4, 6, 7 }, weapon = set { 0, 1, 4, 5, 6, 7, 8 } },
    HUNTER = { armor = set { 1, 2, 3 }, weapon = set { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 } },
    ROGUE = { armor = set { 1, 2 }, weapon = set { 2, 3, 4, 7, 13, 15, 16, 18 } },
    PRIEST = { armor = set { 1 }, weapon = set { 4, 10, 15, 19 } },
    SHAMAN = { armor = set { 1, 2, 3, 6, 9 }, weapon = set { 0, 1, 4, 5, 10, 13, 15 } },
    MAGE = { armor = set { 1 }, weapon = set { 7, 10, 15, 19 } },
    WARLOCK = { armor = set { 1 }, weapon = set { 7, 10, 15, 19 } },
    DRUID = { armor = set { 1, 2, 8 }, weapon = set { 4, 5, 10, 13, 15 } },
}

-- Can this class ever equip an item of this type? Unknown classes and item types
-- are allowed, so a gap in these tables never blocks a legitimate bid.
function Items.ClassCanUse(classFile, classID, subclassID, equipLoc)
    local prof = Items.PROFICIENCY[classFile]
    if not prof or not classID or not subclassID then return true end
    if classID == ITEM_CLASS_ARMOR then
        if subclassID == 0 or equipLoc == "INVTYPE_CLOAK" then return true end
        if subclassID >= 1 and subclassID <= 9 and subclassID ~= 5 then
            return prof.armor[subclassID] == true
        end
        return true
    elseif classID == ITEM_CLASS_WEAPON then
        if subclassID == 20 or subclassID == 14 then return true end -- fishing poles, misc
        if Items.PROFICIENCY.WARRIOR.weapon[subclassID] or subclassID == 19 then
            return prof.weapon[subclassID] == true
        end
        return true
    end
    return true
end

function Items.Price(equipLoc, itemID, settings)
    local own = settings and settings.itemPrices and settings.itemPrices[itemID]
    if own then return own end
    local slot = settings and settings.prices and settings.prices[equipLoc]
    if slot then return slot end
    return Items.SLOT_PRICES[equipLoc] or 0
end

----------------------------------------------------------------------
-- Game lookups
----------------------------------------------------------------------
function Items.ParseID(text)
    if type(text) == "number" then return text end
    if type(text) ~= "string" then return nil end
    local id = text:match("item:(%d+)") or text:match("^%s*(%d+)%s*$")
    return id and tonumber(id) or nil
end

-- Returns what is known about an item right now. `name`, `link` and `quality` are
-- nil until the client has cached the item; a load is requested in that case.
function Items.Info(itemID)
    local info = { id = itemID }
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if instant then
        local _, _, _, equipLoc, icon, classID, subclassID = instant(itemID)
        info.equipLoc, info.icon, info.classID, info.subclassID = equipLoc, icon, classID, subclassID
    end
    local full = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if full then
        local name, link, quality, _, _, _, subType = full(itemID)
        info.name, info.link, info.quality, info.subType = name, link, quality, subType
    end
    if not info.name and C_Item and C_Item.RequestLoadItemDataByID then
        pcall(C_Item.RequestLoadItemDataByID, itemID)
    end
    info.display = info.link or info.name or ("item:" .. itemID)
    return info
end

-- "Epic · Plate · Shoulder" for the line under an item's name.
function Items.Describe(info)
    local parts = {}
    local quality = info.quality and _G["ITEM_QUALITY" .. info.quality .. "_DESC"]
    if type(quality) == "string" then parts[#parts + 1] = quality end
    if type(info.subType) == "string" and info.subType ~= "" then parts[#parts + 1] = info.subType end
    local slot = info.equipLoc and info.equipLoc ~= "" and _G[info.equipLoc]
    if type(slot) == "string" and slot ~= info.subType then parts[#parts + 1] = slot end
    return table.concat(parts, " \194\183 ")
end

-- r, g, b of an item's quality colour (epic purple until the item has loaded).
function Items.QualityColour(info)
    local c = info.quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[info.quality]
    if c and c.r then return c.r, c.g, c.b end
    return 0.725, 0.549, 1
end

function Items.DefaultCost(itemID)
    local info = Items.Info(itemID)
    return Items.Price(info.equipLoc, itemID, SL.settings)
end

local classNames
local function localizedClasses()
    if classNames then return classNames end
    classNames = {}
    for _, source in ipairs({ LOCALIZED_CLASS_NAMES_MALE or {}, LOCALIZED_CLASS_NAMES_FEMALE or {} }) do
        for file, name in pairs(source) do classNames[name:lower()] = file end
    end
    return classNames
end

local allowedCache = {}

-- Reads a "Classes: Warrior, Paladin" line from the item tooltip. Returns a set of
-- class tokens, or nil when the item has no class restriction (or it cannot be read).
function Items.AllowedClasses(itemID)
    if allowedCache[itemID] ~= nil then return allowedCache[itemID] or nil end
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) or not ITEM_CLASSES_ALLOWED then return nil end
    local ok, data = pcall(C_TooltipInfo.GetItemByID, itemID)
    if not ok or SL.IsSecret(data) or type(data) ~= "table" then return nil end
    if SL.IsSecret(data.lines) or type(data.lines) ~= "table" then return nil end
    if #data.lines < 2 then return nil end -- tooltip not loaded yet; try again next time
    local pattern = "^" .. ITEM_CLASSES_ALLOWED:gsub("[%^%$%(%)%.%[%]%*%+%-%?]", "%%%0"):gsub("%%s", "(.+)") .. "$"
    local result = false
    for _, line in ipairs(data.lines) do
        local text = not SL.IsSecret(line) and type(line) == "table" and line.leftText or nil
        if type(text) == "string" and not SL.IsSecret(text) then
            local list = text:match(pattern)
            if list then
                result = {}
                for name in list:gmatch("[^,]+") do
                    name = name:gsub("^%s+", ""):gsub("%s+$", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
                    local file = localizedClasses()[name:lower()]
                    if file then result[file] = true end
                end
                if not next(result) then result = false end
                break
            end
        end
    end
    allowedCache[itemID] = result
    return result or nil
end

-- May this class bid Main Spec / Off Spec on the item? Returns ok, reason.
function Items.Eligible(itemID, classFile)
    if not classFile then return true end
    local allowed = Items.AllowedClasses(itemID)
    if allowed and not allowed[classFile] then
        return false, "This item is restricted to other classes."
    end
    local info = Items.Info(itemID)
    if not Items.ClassCanUse(classFile, info.classID, info.subclassID, info.equipLoc) then
        return false, "Your class cannot equip this item."
    end
    return true
end
