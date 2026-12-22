-- Guild roster ranks. Only officers may change points, and every client checks the
-- sender of a change against its own copy of the roster.
local _, SL = ...
local Guild = SL:NewModule("Guild")

Guild.ranks = {}   -- [name] = rank index (0 = guild master)
Guild.source = "none"

local function plain(v)
    if SL.IsSecret(v) then return nil end
    return v
end

local function readClub(ranks)
    if not (C_Club and C_Club.GetGuildClubId and C_Club.GetClubMembers and C_Club.GetMemberInfo) then return 0 end
    local okId, clubId = pcall(C_Club.GetGuildClubId)
    if not okId or not plain(clubId) then return 0 end
    local okList, ids = pcall(C_Club.GetClubMembers, clubId)
    -- The game can hand back a hidden ("secret") list, which still reports itself as a
    -- table but cannot be looped over.
    if not okList or SL.IsSecret(ids) or type(ids) ~= "table" then return 0 end
    local count = 0
    for _, memberId in ipairs(ids) do
        local ok, info = pcall(C_Club.GetMemberInfo, clubId, memberId)
        if ok and not SL.IsSecret(memberId, info) and type(info) == "table" then
            local name, order = plain(info.name), plain(info.guildRankOrder)
            if type(name) == "string" and name ~= "" and type(order) == "number" then
                ranks[SL.StripRealm(name)] = order - 1
                count = count + 1
            end
        end
    end
    return count
end

local function readRoster(ranks)
    if not (GetNumGuildMembers and GetGuildRosterInfo) then return 0 end
    local total = plain(GetNumGuildMembers())
    if type(total) ~= "number" then return 0 end
    local count = 0
    for i = 1, total do
        local name, _, rankIndex = GetGuildRosterInfo(i)
        name, rankIndex = plain(name), plain(rankIndex)
        if type(name) == "string" and name ~= "" and type(rankIndex) == "number" then
            ranks[SL.StripRealm(name)] = rankIndex
            count = count + 1
        end
    end
    return count
end

function Guild:Refresh()
    local ranks = {}
    local source = "none"
    local inGuild = IsInGuild and IsInGuild()
    if inGuild then
        local okClub, club = pcall(readClub, ranks)
        if okClub and club > 0 then
            source = "club"
        else
            ranks = {}
            local okRoster, roster = pcall(readRoster, ranks)
            if okRoster and roster > 0 then source = "roster" end
        end
    end
    -- While the game hides the roster (it does during some fights), keep the ranks we
    -- last read instead of forgetting who the officers are.
    if inGuild and source == "none" and next(self.ranks) then return end
    self.ranks, self.source = ranks, source
    SL:Fire("GUILD")
end

function Guild:Request()
    if not (IsInGuild and IsInGuild()) then return end
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        pcall(C_GuildInfo.GuildRoster)
    elseif GuildRoster then
        pcall(GuildRoster)
    end
end

-- The guild's own name for a member's rank ("Officer"), or "" when unknown.
function Guild:RankName(name)
    local rank = self:RankOf(name)
    if not rank then return "" end
    local label
    if GuildControlGetRankName then
        local ok, value = pcall(GuildControlGetRankName, rank + 1)
        if ok and not SL.IsSecret(value) and type(value) == "string" and value ~= "" then label = value end
    end
    return label or ("Rank " .. rank)
end

function Guild:RankOf(name)
    if not name then return nil end
    local rank = self.ranks[name]
    if rank then return rank end
    local match = SL.MatchName(name, self.ranks)
    return match and self.ranks[match] or nil
end

local function myRank()
    if IsGuildLeader and IsGuildLeader() then return 0 end
    if not GetGuildInfo then return nil end
    local _, _, rankIndex = GetGuildInfo("player")
    rankIndex = plain(rankIndex)
    return type(rankIndex) == "number" and rankIndex or nil
end

-- May this character change EP, GP and CP?
function Guild:IsOfficer(name)
    local limit = SL.settings and SL.settings.officerRank or 1
    if name == SL.me then
        -- Outside a guild the database is purely local, so its owner runs it.
        if not (IsInGuild and IsInGuild()) then return true end
        local rank = myRank() or self:RankOf(name)
        return rank ~= nil and rank <= limit
    end
    local rank = self:RankOf(name)
    if rank then return rank <= limit end
    -- The roster could not be read at all: fall back to whoever is running this raid.
    if self.source == "none" and SL.Group then
        local member = SL.Group.members[name]
        if member and member.rank == 2 then return true end
        local master, looter = SL.Group:MasterLooter()
        if master and looter == name then return true end
    end
    return false
end

function Guild:CanWrite() return self:IsOfficer(SL.me) end

-- Is this character the guild master (rank index 0)?
function Guild:IsMaster(name)
    if name == SL.me then
        if not (IsInGuild and IsInGuild()) then return true end
        return (myRank() or self:RankOf(name)) == 0
    end
    return self:RankOf(name) == 0
end

function Guild:OnLogin()
    SL:On("GUILD_ROSTER_UPDATE", function() Guild:Refresh() end)
    SL:On("CLUB_MEMBER_UPDATED", function() Guild:Refresh() end)
    self:Request()
    self:Refresh()
    SL.After(8, function()
        Guild:Request()
        Guild:Refresh()
    end)
end
