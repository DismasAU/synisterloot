-- Main/alt linking. An alt shares its main's EP, GP and CP: anything an alt earns or is
-- charged is recorded against the main, and an alt bids with the main's priority.
--
-- Links are stored as shared settings ("l:<alt>" = main), so they reach every officer and
-- member the same way guild rules do. Linking moves whatever the alt already held onto the
-- main in one recorded adjustment.
local _, SL = ...
local Alts = SL:NewModule("Alts")

local function links()
    SL.db.links = SL.db.links or {}
    return SL.db.links
end

-- The character whose points this one uses: its main, or itself.
function Alts:Main(name)
    if not name or not SL.db then return name end
    local map = SL.db.links
    if not map then return name end
    for _ = 1, 5 do
        local main = map[name]
        if not main or main == name then break end
        name = main
    end
    return name
end

function Alts:IsAlt(name)
    return SL.db and SL.db.links and SL.db.links[name] ~= nil or false
end

-- Every link, sorted by main then alt: { alt = , main = }.
function Alts:List()
    local list = {}
    for alt, main in pairs(links()) do list[#list + 1] = { alt = alt, main = main } end
    table.sort(list, function(a, b)
        if a.main ~= b.main then return a.main < b.main end
        return a.alt < b.alt
    end)
    return list
end

-- The alts linked to this main, sorted.
function Alts:Of(main)
    local list = {}
    for alt, to in pairs(links()) do
        if to == main then list[#list + 1] = alt end
    end
    table.sort(list)
    return list
end

local function known(raw)
    local typed = SL.CleanName(raw)
    if not typed then return nil end
    return SL.MatchName(typed, SL.Guild.ranks) or SL.MatchName(typed, SL.db.members)
        or SL.MatchName(typed, SL.Group.members), typed
end

-- Move whatever the alt holds itself onto the main. Returns true if anything moved.
local function merge(alt, main)
    local m = SL.epgp:Member(alt)
    if not m or (m.ep == 0 and m.gp == 0 and m.cp == 0) then return false end
    SL.epgp:Commit("ADJ", {
        { n = alt, ep = -m.ep, gp = -m.gp, cp = -m.cp },
        { n = main, ep = m.ep, gp = m.gp, cp = m.cp },
    }, { r = "Linked alt " .. alt .. " to " .. main, by = SL.me })
    return true
end

-- Officer: make `alt` share `main`'s points. Returns ok, message.
function Alts:Link(rawAlt, rawMain)
    if not SL.Guild:CanWrite() then return false, "Only officers can link alts." end
    local alt, typedAlt = known(rawAlt)
    local main, typedMain = known(rawMain)
    if not alt then return false, typedAlt and ("No guild member is called " .. typedAlt .. ".") or "Enter the alt's name." end
    if not main then return false, typedMain and ("No guild member is called " .. typedMain .. ".") or "Enter the main's name." end
    if alt == main then return false, "An alt cannot be its own main." end
    local map = links()
    if map[main] then
        return false, string.format("%s is an alt of %s. Link to %s instead.", main, map[main], map[main])
    end
    if #self:Of(alt) > 0 then
        return false, alt .. " has alts of its own. Unlink them first."
    end
    local moved = merge(alt, main)
    local ok, err = SL.Config:Set("l:" .. alt, main)
    if not ok then return false, err end
    SL:Fire("STANDINGS")
    return true, string.format("%s now shares %s's points%s.", alt, main,
        moved and "; what it held was moved across" or "")
end

-- Officer: stop sharing. Points stay with the main.
function Alts:Unlink(rawAlt)
    if not SL.Guild:CanWrite() then return false, "Only officers can unlink alts." end
    local typed = SL.CleanName(rawAlt)
    local alt = typed and SL.MatchName(typed, links())
    if not alt then return false, "That character is not linked as an alt." end
    local main = links()[alt]
    local ok, err = SL.Config:Set("l:" .. alt, nil)
    if not ok then return false, err end
    SL:Fire("STANDINGS")
    return true, string.format("%s no longer shares %s's points. Everything earned stays with %s.", alt, main, main)
end
