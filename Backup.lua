-- Export and backup. The game does not let addons write files, so everything here is text
-- the player copies out of (or pastes into) a box.
--
--   Standings and loot history as CSV, for a spreadsheet.
--   A full backup: every point record, the guild rules and prices, alt links and BiS lists.
--
-- Restoring merges: records already held are skipped, and for rules and lists the newest
-- change still wins. Nothing is ever deleted by a restore, so it is safe to run twice.
local _, SL = ...
local Backup = SL:NewModule("Backup")

local HEADER = "SLBACKUP 1"

local function csv(value)
    local text = tostring(value == nil and "" or value)
    if text:find('[",\n]') then text = '"' .. text:gsub('"', '""') .. '"' end
    return text
end

local function row(...)
    local cells = {}
    for i = 1, select("#", ...) do cells[i] = csv((select(i, ...))) end
    return table.concat(cells, ",")
end

local function stamp(t)
    return date and date("%Y-%m-%d %H:%M", t) or tostring(t)
end

function Backup:Standings()
    local lines = { row("Character", "Class", "Rank", "EP", "GP", "PR", "CP", "Alts") }
    for _, m in ipairs(SL.epgp:Standings("pr")) do
        lines[#lines + 1] = row(m.name, m.class or "", SL.Guild:RankName(m.name), m.ep, m.gp,
            string.format("%.3f", m.pr), m.cp, table.concat(SL.Alts:Of(m.name), "; "))
    end
    return table.concat(lines, "\n"), #lines - 1
end

function Backup:Loot()
    local lines = { row("Date", "Item ID", "Item", "Winner", "Bid", "GP", "CP", "Note") }
    for _, tx in ipairs(SL.epgp:History()) do
        if tx.k == "AWARD" then
            local d = tx.d[1]
            local info = tx.i and SL.Items.Info(tx.i)
            lines[#lines + 1] = row(stamp(tx.t), tx.i or "", info and info.name or "", d.n,
                tx.b and (SL.Session.TYPE_LABEL[tx.b] or tx.b) or "", d.gp or 0, -(d.cp or 0), tx.r or "")
        end
    end
    return table.concat(lines, "\n"), #lines - 1
end

-- Every change to points, oldest first.
function Backup:History()
    local lines = { row("Date", "Type", "Who", "EP", "GP", "CP", "By", "Reason") }
    local all = SL.epgp:History()
    for i = #all, 1, -1 do
        local tx = all[i]
        for _, d in ipairs(tx.d) do
            lines[#lines + 1] = row(stamp(tx.t), tx.k, d.n, d.ep or 0, d.gp or 0, d.cp or 0, tx.by or "", tx.r or "")
        end
    end
    return table.concat(lines, "\n"), #lines - 1
end

-- One line per person per raid, newest raid first.
function Backup:Attendance()
    local lines = { row("Raid date", "Started by", "Boss kills", "Character", "In raid", "Kills present",
        "Kills on standby", "There at start", "EP earned") }
    for _, raid in ipairs(SL.Attendance:Raids()) do
        for _, p in ipairs(SL.Attendance:People(raid)) do
            lines[#lines + 1] = row(stamp(raid.start), raid.by, raid.kills, p.name, p.inRaid and "yes" or "standby",
                p.present, p.standby, p.onTime and "yes" or "no", p.ep)
        end
    end
    return table.concat(lines, "\n"), #lines - 1
end

----------------------------------------------------------------------
-- One raid's loot in RCLootCouncil's CSV layout, which OXM.gg (and RCLootCouncil itself)
-- can import. The header must match exactly: RCLootCouncil's importer checks it.
----------------------------------------------------------------------
Backup.RCLC_HEADER = "player,date,time,id,item,itemID,itemString,response,votes,class,instance,boss,"
    .. "difficultyID,mapID,groupSize,gear1,gear2,responseID,isAwardReason,subType,equipLoc,note,owner"

local RESPONSE_ID = { MS = 1, OS = 2, COS = 3 }
local BEFORE = 30 * 60     -- loot awarded this long before the raid's first award still counts
local AFTER = 3 * 3600     -- and this long after its last one, unless the next raid starts first

-- The time window a raid's loot falls in.
function Backup:RaidWindow(raid)
    local from, to = raid.start - BEFORE, raid.ended + AFTER
    local raids = SL.Attendance:Raids()
    for _, other in ipairs(raids) do
        if other.start > raid.start and other.start < to then to = other.start end
    end
    if raid == raids[1] and SL.Raid:Active() then to = math.huge end
    return from, to
end

-- The items awarded during a raid, oldest first, each with the boss killed just before it.
function Backup:RaidAwards(raid)
    local from, to = self:RaidWindow(raid)
    local history = SL.epgp:History()
    local reversed = {}
    for _, tx in ipairs(history) do
        if tx.k == "REV" and tx.ref then reversed[tx.ref] = true end
    end
    local awards = {}
    for _, tx in ipairs(history) do
        if tx.k == "AWARD" and tx.t >= from and tx.t < to and not reversed[SL.EPGP.Id(tx)] then
            awards[#awards + 1] = tx
        end
    end
    table.sort(awards, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.s < b.s
    end)
    local list = {}
    for _, tx in ipairs(awards) do
        local boss
        for _, event in ipairs(raid.events) do
            if event.boss and event.t <= tx.t then boss = event.boss end
        end
        list[#list + 1] = { tx = tx, boss = boss }
    end
    return list
end

function Backup:RaidLoot(raid)
    local lines = { self.RCLC_HEADER }
    for index, award in ipairs(self:RaidAwards(raid)) do
        local tx = award.tx
        local d = tx.d[1]
        local info = tx.i and SL.Items.Info(tx.i) or {}
        local member = SL.epgp:Member(d.n)
        local class = member and member.class
        -- A record made by the award itself has no class yet; the group roster usually does.
        if type(class) ~= "string" or class == "" then
            local inGroup = SL.Group.members[d.n]
            class = inGroup and inGroup.class
        end
        if type(class) ~= "string" or not class:match("^%u+$") then class = "" end
        local slot = info.equipLoc and info.equipLoc ~= "" and _G[info.equipLoc]
        local bid = tx.b and (SL.Session.TYPE_LABEL[tx.b] or tx.b) or "Awarded"
        lines[#lines + 1] = row(
            d.n,
            date and date("%d/%m/%y", tx.t) or "",
            date and date("%H:%M:%S", tx.t) or "",
            tx.t .. "-" .. index,
            info.link or (info.name and ("[" .. info.name .. "]")) or ("item:" .. (tx.i or 0)),
            tx.i or "",
            tx.i and ("item:" .. tx.i) or "",
            bid,
            "",
            class,
            "",
            award.boss or "",
            "", "", raid.raiders or "",
            "", "",
            RESPONSE_ID[tx.b] or "AWARDED",
            "false",
            type(info.subType) == "string" and info.subType or "",
            type(slot) == "string" and slot or "",
            tx.r or "",
            tx.by ~= "" and tx.by or tx.a or "")
    end
    return table.concat(lines, "\n"), #lines - 1
end

function Backup:Full()
    local lines = { HEADER .. " " .. time() .. " " .. tostring(SL.guildKey) }
    local authors = {}
    for author in pairs(SL.db.txs) do authors[#authors + 1] = author end
    table.sort(authors)
    local records = 0
    for _, author in ipairs(authors) do
        local seqs = {}
        for seq in pairs(SL.db.txs[author]) do seqs[#seqs + 1] = seq end
        table.sort(seqs)
        for _, seq in ipairs(seqs) do
            lines[#lines + 1] = "T " .. SL.EPGP.EncodeTx(SL.db.txs[author][seq])
            records = records + 1
        end
    end
    for _, entry in ipairs(SL.Config:Export()) do lines[#lines + 1] = "C " .. entry end
    if SL.bis then
        for _, line in ipairs(SL.BiSSync:Export()) do lines[#lines + 1] = line end
        for _, list in ipairs(SL.bis:List()) do
            if list.scope == "personal" then lines[#lines + 1] = "P " .. list.source .. " " .. list.owner end
        end
    end
    lines[#lines + 1] = "END " .. (#lines)
    return table.concat(lines, "\n"), records
end

-- Officer: merge a backup into this client. Returns ok, summary.
function Backup:Restore(text)
    if not SL.Guild:CanWrite() then return false, "Only officers can restore a backup." end
    if type(text) ~= "string" then return false, "Paste a backup first." end
    local lines = {}
    for line in text:gmatch("[^\r\n]+") do
        line = line:gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" then lines[#lines + 1] = line end
    end
    local guild = lines[1] and lines[1]:match("^" .. HEADER .. " %d+ (.+)$")
    if not guild then return false, "That is not a Synister Loot backup." end
    if guild ~= tostring(SL.guildKey) then
        return false, string.format("This backup belongs to %s, not %s.", guild, tostring(SL.guildKey))
    end
    local expected = tonumber((lines[#lines] or ""):match("^END (%d+)$"))
    if not expected or expected ~= #lines - 1 then
        return false, "The backup is incomplete. Copy all of it and paste again."
    end

    local new, held, bad, conflicts, rules, lists = 0, 0, 0, 0, 0, 0
    for i = 2, #lines - 1 do
        local kind, rest = lines[i]:match("^(%u) (.+)$")
        if kind == "T" then
            local tx = SL.EPGP.DecodeTx(rest)
            if not tx then
                bad = bad + 1
            else
                local result = SL.epgp:Receive(tx)
                if result == "new" then new = new + 1
                elseif result == "dup" or result == "old" then held = held + 1
                else conflicts = conflicts + 1 end
            end
        elseif kind == "C" then
            if SL.Config:Import(rest) then rules = rules + 1 end
        elseif kind == "B" or kind == "R" then
            local a, b = rest:match("^(%S+) (.+)$")
            if a and SL.bis and SL.BiSSync:Import(kind, a, b) then lists = lists + 1 end
        elseif kind == "P" then
            local source, owner = rest:match("^(%S+) (.+)$")
            if source and SL.bis then
                local _, status = SL.bis:Import(source, "personal", owner, true, SL.me, time())
                if status and status ~= "unchanged" then lists = lists + 1 end
            end
        else
            bad = bad + 1
        end
    end
    SL:Fire("STANDINGS")
    SL:Fire("BIS")
    SL.Sync:Hello(true) -- offer what was restored to the rest of the guild
    local summary = string.format("Restored %d point record(s) (%d already here), %d rule or price change(s), %d BiS list change(s).",
        new, held, rules, lists)
    if conflicts > 0 then summary = summary .. " " .. conflicts .. " record(s) clash with different ones already here and were skipped." end
    if bad > 0 then summary = summary .. " " .. bad .. " line(s) could not be read." end
    return true, summary
end
