-- SavedVariables layout. Everything a guild owns lives under its own key so that
-- characters in different guilds on one account never share standings.
local _, SL = ...
local DB = {}
SL.DB = DB

local NO_GUILD = "(no guild)"

DB.DEFAULTS = {
    baseGP = 1000,          -- minimum GP every member is treated as having
    msMult = 1.0,           -- Main Spec pays 100% of the item cost
    osMult = 0.5,           -- Off Spec pays 50%
    bidDuration = 30,       -- seconds
    closeEarly = true,      -- close bidding once everyone has responded
    minQuality = 4,         -- lowest item quality queued from the loot window (4 = epic)
    officerRank = 1,        -- guild rank index at or above which a member is an officer (0 = GM)
    decayPercent = 10,
    decayGP = true,
    announce = true,
    strictEligibility = true,
    bossPrompt = true,
    sessionPrompt = true,   -- ask the master looter whether to use Synister Loot each raid
    testMode = false,       -- track loot and allow sessions without a master-looter raid
    bisPhase = false,       -- false = show every imported phase
    epAttendance = 100,
    epBoss = 50,
    epWipe = 25,
    epStandby = 75,
    epgpWhisper = true,     -- officers answer a whispered "epgp" with the sender's figures
    standbyWhisper = true,  -- guild members may whisper "standby" to the tracking officer
    standbyPercent = 100,   -- share of raid-start and boss-kill EP paid to the standby list
    cpBoss = 1,             -- Cosmetic Points to the group for each boss kill while a raid is tracked
    cpMinBid = 10,
    cpIncrement = 5,
    prices = {},            -- per-slot overrides, keyed by INVTYPE_*
    itemPrices = {},        -- per-item overrides, keyed by item ID
}

local function fill(target, defaults)
    for key, value in pairs(defaults) do
        if target[key] == nil then
            if type(value) == "table" then
                target[key] = {}
            else
                target[key] = value
            end
        end
    end
end

local function randomId()
    local chars = "abcdefghijklmnopqrstuvwxyz0123456789"
    local out = {}
    for i = 1, 5 do
        local n = math.random(1, #chars)
        out[i] = chars:sub(n, n)
    end
    return table.concat(out)
end

function DB.Init()
    if type(SynisterLootDB) ~= "table" then SynisterLootDB = {} end
    local root = SynisterLootDB
    root.schema = root.schema or 1
    root.installId = root.installId or randomId()
    root.guilds = root.guilds or {}
    root.chars = root.chars or {}
    DB.root = root
end

-- The name this client signs its records with. It changes after a history wipe, so
-- new records never collide with wiped ones other clients may still hold.
function DB.Author()
    local author = (SL.CleanName(SL.me or "") or "Unknown") .. "#" .. DB.root.installId
    local epoch = SL.db and SL.db.epoch
    if epoch and epoch > 0 then author = author .. "." .. epoch end
    return author
end

function DB.Select(guildKey)
    guildKey = guildKey or NO_GUILD
    local root = DB.root
    if SL.guildKey == guildKey and SL.db then return end
    local g = root.guilds[guildKey]
    if type(g) ~= "table" then
        g = {}
        root.guilds[guildKey] = g
    end
    g.settings = g.settings or {}
    fill(g.settings, DB.DEFAULTS)
    g.members = g.members or {}
    g.txs = g.txs or {}
    g.vector = g.vector or {}
    g.bis = g.bis or {}

    SL.guildKey = guildKey
    SL.db = g
    SL.settings = g.settings
    g.links = g.links or {}
    SL.epgp = SL.EPGP.New(g, g.settings, DB.Author())
    SL.epgp.mainOf = function(name) return SL.Alts and SL.Alts:Main(name) or name end
    local bis, err = SL.BiS.New(g.bis)
    if not bis then
        SL.Print("BiS database unavailable: " .. tostring(err))
    end
    SL.bis = bis
    if SL.me then root.chars[SL.me] = guildKey end
    SL:Fire("DB_CHANGED")
end

local function currentGuild()
    if IsInGuild and not IsInGuild() then return NO_GUILD end
    local name = GetGuildInfo and GetGuildInfo("player")
    if SL.IsSecret(name) or type(name) ~= "string" or name == "" then return nil end
    return name
end

-- The guild name is often not available yet at login; use the guild this character
-- was last seen in until the game tells us otherwise.
function DB.SelectForPlayer()
    local known = currentGuild()
    if not known then
        known = SL.me and DB.root.chars[SL.me] or NO_GUILD
    end
    DB.Select(known)
end

function DB.CheckGuild()
    local known = currentGuild()
    if known and known ~= SL.guildKey then DB.Select(known) end
end

SL:On("PLAYER_GUILD_UPDATE", function() if SL.ready then DB.CheckGuild() end end)
SL:On("GUILD_ROSTER_UPDATE", function() if SL.ready then DB.CheckGuild() end end)
