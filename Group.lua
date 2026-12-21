-- Current party/raid roster and who is allowed to run loot for it.
local _, SL = ...
local G = SL:NewModule("Group")

G.members = {} -- [name] = { name, unit, class, rank (2 leader, 1 assistant), online }

local function add(unit, rank, online)
    local name = SL.UnitFullName(unit)
    if not name then return end
    local _, classFile = UnitClass(unit)
    if SL.IsSecret(classFile) then classFile = nil end
    G.members[name] = { name = name, unit = unit, class = classFile, rank = rank or 0, online = online ~= false }
    -- Remember classes for the standings view.
    local member = SL.epgp and SL.epgp:Member(name)
    if member and classFile then member.class = classFile end
end

function G:Refresh()
    for name in pairs(self.members) do self.members[name] = nil end
    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local _, rank, _, _, _, _, _, online = GetRaidRosterInfo(i)
            if SL.IsSecret(rank, online) then rank, online = 0, true end
            add("raid" .. i, rank, online)
        end
    elseif IsInGroup() then
        add("player", UnitIsGroupLeader("player") and 2 or 0, true)
        for i = 1, GetNumGroupMembers() - 1 do
            local unit = "party" .. i
            if UnitExists(unit) then
                add(unit, UnitIsGroupLeader(unit) and 2 or 0, UnitIsConnected(unit))
            end
        end
    else
        add("player", 2, true)
    end
    SL:Fire("GROUP")
end

function G:InGroup() return IsInGroup() and true or false end

function G:Channel()
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
    return nil
end

-- Returns isMasterLoot, masterLooterName.
function G:MasterLooter()
    local method, partyID, raidID
    if C_PartyInfo and C_PartyInfo.GetLootMethod then
        method, partyID, raidID = C_PartyInfo.GetLootMethod()
    elseif GetLootMethod then
        method, partyID, raidID = GetLootMethod()
    end
    if SL.IsSecret(method, partyID, raidID) then return false end
    local master = method == "master"
        or (Enum and Enum.LootMethod and method ~= nil and method == Enum.LootMethod.Masterlooter)
    if not master then return false end
    local unit
    if IsInRaid() then
        unit = raidID and ("raid" .. raidID)
    elseif partyID == 0 then
        unit = "player"
    elseif partyID then
        unit = "party" .. partyID
    end
    if unit and UnitExists(unit) then return true, SL.UnitFullName(unit) end
    return true
end

-- Who may open bidding and award loot: the master looter (or raid leader) on master
-- loot, otherwise the leader and assistants. Outside a group it is only yourself.
function G:IsLootAuthority(name)
    if not name then return false end
    if not IsInGroup() then return name == SL.me end
    local member = self.members[name]
    if not member then return false end
    local master, looter = self:MasterLooter()
    if master then return name == looter or member.rank == 2 end
    return member.rank >= 1
end

function G:Names(onlineOnly)
    local names = {}
    for name, member in pairs(self.members) do
        if not onlineOnly or member.online then names[#names + 1] = name end
    end
    table.sort(names)
    return names
end

function G:OnLogin()
    self:Refresh()
    SL:On("GROUP_ROSTER_UPDATE", function() G:Refresh() end)
    SL:On("PARTY_LOOT_METHOD_CHANGED", function() SL:Fire("GROUP") end)
    SL:On("PLAYER_ENTERING_WORLD", function() G:Refresh() end)
end
