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
