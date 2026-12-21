-- Attendance history, worked out from the point records everyone already holds.
--
-- Raid tracking writes "Raid start" and "Boss kill: <name>" awards (with "(standby)" for the
-- standby list). Those records name everyone who was paid, so who attended what can be read
-- straight back out of them: nothing extra is stored or synced, and every guild member sees
-- the same history. Reversed awards are left out.
local _, SL = ...
local Att = SL:NewModule("Attendance")

local GAP = 6 * 3600   -- awards by the same officer further apart than this are separate raids
local PAIR = 10        -- a standby award belongs to the raid award made within this many seconds

local cache, cachedFrom

-- Every raid, newest first:
--   { start, ended, by, events = { { t, label, boss, present = {names}, standby = {names}, ep, standbyEp } },
--     kills, people = { [name] = { present, standby, onTime, ep } }, raiders, standbyCount }
function Att:Raids()
    local history = SL.epgp:History()
    if cache and cachedFrom == history then return cache end

    local reversed = {}
    for _, tx in ipairs(history) do
        if tx.k == "REV" and tx.ref then reversed[tx.ref] = true end
    end
    local awards = {}
    for _, tx in ipairs(history) do
        if tx.k == "EP" and not reversed[SL.EPGP.Id(tx)] then
            local reason = tx.r or ""
            local base, n = reason:gsub(" %(standby%)$", "")
            local boss = base:match("^Boss kill: (.+)$")
            if boss or base == "Raid start" then
                awards[#awards + 1] = { tx = tx, base = base, boss = boss, standby = n > 0 }
            end
        end
    end
    table.sort(awards, function(a, b)
        if a.tx.t ~= b.tx.t then return a.tx.t < b.tx.t end
        if a.standby ~= b.standby then return b.standby end
        return a.tx.s < b.tx.s
    end)

    local raids, open = {}, {}
    for _, award in ipairs(awards) do
        local tx = award.tx
        local by = tx.by ~= "" and tx.by or tx.a
        local raid = open[by]
        local last = raid and raid.events[#raid.events]
        local pairs_ = last and last.label == award.base and tx.t - last.t <= PAIR
        if not raid or tx.t - raid.ended > GAP or (award.base == "Raid start" and not pairs_) then
            raid = { start = tx.t, ended = tx.t, by = by, events = {} }
            raids[#raids + 1] = raid
            open[by] = raid
            pairs_ = false
        end
        local event = pairs_ and last
        if not event then
            event = { t = tx.t, label = award.base, boss = award.boss, present = {}, standby = {}, ep = 0, standbyEp = 0 }
            raid.events[#raid.events + 1] = event
        end
        raid.ended = tx.t
        for _, d in ipairs(tx.d) do
            if award.standby then
                event.standby[#event.standby + 1] = d.n
                event.standbyEp = d.ep or 0
            else
                event.present[#event.present + 1] = d.n
                event.ep = d.ep or 0
            end
        end
    end

    for _, raid in ipairs(raids) do
        raid.kills, raid.people, raid.raiders, raid.standbyCount = 0, {}, 0, 0
        local function person(name)
            local p = raid.people[name]
            if not p then
                p = { name = name, present = 0, standby = 0, onTime = false, ep = 0 }
                raid.people[name] = p
            end
            return p
        end
        for _, event in ipairs(raid.events) do
            if event.boss then raid.kills = raid.kills + 1 end
            for _, name in ipairs(event.present) do
                local p = person(name)
                if event.boss then p.present = p.present + 1 else p.onTime = true end
                p.inRaid = true
                p.ep = p.ep + event.ep
            end
            for _, name in ipairs(event.standby) do
                local p = person(name)
                if event.boss then p.standby = p.standby + 1 end
                p.ep = p.ep + event.standbyEp
            end
        end
        for _, p in pairs(raid.people) do
            if p.inRaid then raid.raiders = raid.raiders + 1 else raid.standbyCount = raid.standbyCount + 1 end
        end
    end
    table.sort(raids, function(a, b) return a.start > b.start end)
    cache, cachedFrom = raids, history
    return raids
end

-- One raid's people, most kills first.
function Att:People(raid)
    local rows = {}
    for _, p in pairs(raid.people) do rows[#rows + 1] = p end
    table.sort(rows, function(a, b)
        local x, y = a.present + a.standby, b.present + b.standby
        if x ~= y then return x > y end
        if a.present ~= b.present then return a.present > b.present end
        return a.name < b.name
    end)
    return rows
end

-- Attendance across the most recent `limit` raids:
--   rows { name, raids (in the group), standby (standby only), total, percent, ep }, and the raid count.
function Att:Summary(limit)
    local raids = self:Raids()
    local count = math.min(limit or 20, #raids)
    local people = {}
    for i = 1, count do
        for name, p in pairs(raids[i].people) do
            local row = people[name]
            if not row then
                row = { name = name, raids = 0, standby = 0, ep = 0 }
                people[name] = row
            end
            if p.inRaid then row.raids = row.raids + 1 else row.standby = row.standby + 1 end
            row.ep = row.ep + p.ep
        end
    end
    local rows = {}
    for _, row in pairs(people) do
        row.total = row.raids + row.standby
        row.percent = count > 0 and math.floor(row.total * 100 / count + 0.5) or 0
        rows[#rows + 1] = row
    end
    table.sort(rows, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        if a.raids ~= b.raids then return a.raids > b.raids end
        return a.name < b.name
    end)
    return rows, count
end
