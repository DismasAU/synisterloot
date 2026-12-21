-- EPGP engine. No game API calls in here so it can be tested outside the client.
--
-- Every change is a transaction holding per-member deltas. Balances are the sum of
-- all transactions, so applying them in any order gives the same result and two
-- clients agree as soon as they hold the same set. Transactions are identified by
-- author + sequence number; `vector[author]` is the highest sequence held without a gap.
local _, SL = ...
local E = {}
E.__index = E
SL.EPGP = E

local KINDS = { EP = true, GP = true, CP = true, ADJ = true, AWARD = true, DECAY = true, REV = true }
E.KINDS = KINDS

local MAX_AMOUNT = 10000000
local MAX_NAMES = 600

local function round(n) return math.floor(n + 0.5) end

local function now()
    if time then return time() end
    return os.time()
end

function E.New(store, settings, author)
    store.members = store.members or {}
    store.txs = store.txs or {}
    store.vector = store.vector or {}
    return setmetatable({ store = store, settings = settings, author = author }, E)
end

function E:Member(name, create)
    local m = self.store.members[name]
    if not m and create then
        m = { ep = 0, gp = 0, cp = 0 }
        self.store.members[name] = m
    end
    return m
end

-- The character whose points `name` uses: its main when it is a linked alt.
function E:Main(name)
    return (self.mainOf and self.mainOf(name)) or name
end

-- Names with alts replaced by their mains, each main once.
function E:Mains(names)
    local out, seen = {}, {}
    for _, name in ipairs(names) do
        local main = self:Main(name)
        if main and not seen[main] then
            seen[main] = true
            out[#out + 1] = main
        end
    end
    return out
end

-- Returns ep, total gp (base + gear), pr, cp, gear gp. Negative sums read as zero.
-- An alt reads its main's points.
function E:Get(name)
    local m = self.store.members[self:Main(name)]
    local ep = m and math.max(0, m.ep) or 0
    local gear = m and math.max(0, m.gp) or 0
    local cp = m and math.max(0, m.cp) or 0
    local total = math.max(1, (self.settings.baseGP or 0) + gear)
    return ep, total, ep / total, cp, gear
end

function E:PR(name)
    local _, _, pr = self:Get(name)
    return pr
end

-- PR this member would have after receiving `cost` GP.
function E:PRAfter(name, cost)
    local ep, total = self:Get(name)
    return ep / math.max(1, total + (cost or 0))
end

local function apply(self, tx, sign)
    for _, d in ipairs(tx.d) do
        local m = self:Member(d.n, true)
        m.ep = m.ep + sign * (d.ep or 0)
        m.gp = m.gp + sign * (d.gp or 0)
        m.cp = m.cp + sign * (d.cp or 0)
    end
end

local function advance(self, author)
    local list = self.store.txs[author]
    local v = self.store.vector[author] or 0
    while list and list[v + 1] do v = v + 1 end
    self.store.vector[author] = v
end

local function sameTx(a, b)
    return E.EncodeTx(a) == E.EncodeTx(b)
end

-- Stores and applies a transaction. Returns "new", "dup" or "conflict".
function E:Receive(tx)
    -- Records from before a history wipe never come back.
    local store = self.store
    if store.dead and store.dead[tx.a] then return "old" end
    if tx.t < (store.epoch or 0) then
        store.dead = store.dead or {}
        store.dead[tx.a] = true
        return "old"
    end
    local list = self.store.txs[tx.a]
    if not list then
        list = {}
        self.store.txs[tx.a] = list
    end
    local existing = list[tx.s]
    if existing then
        return sameTx(existing, tx) and "dup" or "conflict"
    end
    list[tx.s] = tx
    apply(self, tx, 1)
    advance(self, tx.a)
    self.history = nil
    return "new"
end

function E:Commit(kind, deltas, meta)
    assert(KINDS[kind], "unknown transaction kind")
    meta = meta or {}
    local clean = {}
    for _, d in ipairs(deltas) do
        local name = SL.CleanName(d.n)
        local ep, gp, cp = round(d.ep or 0), round(d.gp or 0), round(d.cp or 0)
        -- A free item is still recorded, so loot history is complete.
        if name and (ep ~= 0 or gp ~= 0 or cp ~= 0 or kind == "AWARD") then
            clean[#clean + 1] = { n = name, ep = ep, gp = gp, cp = cp }
        end
    end
    if #clean == 0 then return nil, "Nothing to change." end
    if #clean > MAX_NAMES then return nil, "Too many members in one change." end
    local list = self.store.txs[self.author] or {}
    local seq = (self.store.vector[self.author] or 0) + 1
    while list[seq] do seq = seq + 1 end
    local tx = {
        a = self.author, s = seq, t = math.max(meta.t or now(), self.store.epoch or 0), k = kind,
        by = SL.Clean(meta.by or "", 64), r = SL.Clean(meta.r or "", 120),
        i = meta.i, b = meta.b, ref = meta.ref, d = clean,
    }
    self:Receive(tx)
    if self.onCommit then self.onCommit(tx) end
    return tx
end

----------------------------------------------------------------------
-- Operations
----------------------------------------------------------------------
function E:AwardEP(names, amount, reason, by)
    local deltas = {}
    for _, name in ipairs(self:Mains(names)) do deltas[#deltas + 1] = { n = name, ep = amount } end
    return self:Commit("EP", deltas, { r = reason, by = by })
end

function E:AwardCP(names, amount, reason, by)
    local deltas = {}
    for _, name in ipairs(self:Mains(names)) do deltas[#deltas + 1] = { n = name, cp = amount } end
    return self:Commit("CP", deltas, { r = reason, by = by })
end

function E:Adjust(name, ep, gp, cp, reason, by)
    return self:Commit("ADJ", { { n = self:Main(name), ep = ep, gp = gp, cp = cp } }, { r = reason, by = by })
end

-- bidType: "MS"/"OS" charge GP, "COS" spends Cosmetic Points.
function E:AwardItem(name, bidType, cost, itemID, by, reason)
    local main = self:Main(name)
    if main ~= name then
        reason = ((reason and reason ~= "") and (reason .. " ") or "") .. "(won on alt " .. name .. ")"
    end
    local delta = { n = main }
    if bidType == "COS" then delta.cp = -cost else delta.gp = cost end
    return self:Commit("AWARD", { delta }, { r = reason, by = by, i = itemID, b = bidType })
end

-- Decay reduces earned EP and gear GP. Base GP is never stored, so it is never decayed.
function E:Decay(by, percent)
    percent = percent or self.settings.decayPercent or 0
    if percent <= 0 or percent > 100 then return nil, "Decay percentage must be between 1 and 100." end
    local deltas = {}
    for name, m in pairs(self.store.members) do
        local ep = m.ep > 0 and -round(m.ep * percent / 100) or 0
        local gp = (self.settings.decayGP and m.gp > 0) and -round(m.gp * percent / 100) or 0
        if ep ~= 0 or gp ~= 0 then deltas[#deltas + 1] = { n = name, ep = ep, gp = gp } end
    end
    table.sort(deltas, function(a, b) return a.n < b.n end)
    return self:Commit("DECAY", deltas, { r = percent .. "% decay", by = by })
end

function E:Find(author, seq)
    local list = self.store.txs[author]
    return list and list[seq]
end

function E.Id(tx) return tx.a .. ":" .. tx.s end

function E:Reverse(author, seq, by, reason)
    local tx = self:Find(author, seq)
    if not tx then return nil, "Transaction not found." end
    if tx.k == "REV" then return nil, "A reversal cannot be reversed." end
    local id = E.Id(tx)
    for _, list in pairs(self.store.txs) do
        for _, other in pairs(list) do
            if other.ref == id then return nil, "That transaction has already been reversed." end
        end
    end
    local deltas = {}
    for _, d in ipairs(tx.d) do
        deltas[#deltas + 1] = { n = d.n, ep = -(d.ep or 0), gp = -(d.gp or 0), cp = -(d.cp or 0) }
    end
    return self:Commit("REV", deltas, { r = reason, by = by, ref = id, i = tx.i, b = tx.b })
end

-- Drops every record made before `epoch` and all balances built from them. A whole
-- author stream goes if any part of it is older, so no stream is left with a gap.
function E:Wipe(epoch)
    local store = self.store
    store.dead = store.dead or {}
    local dropped = 0
    for author, list in pairs(store.txs) do
        local keep, count = true, 0
        for _, tx in pairs(list) do
            count = count + 1
            if tx.t < epoch then keep = false end
        end
        if not keep or count == 0 then
            store.dead[author] = true
            store.txs[author] = nil
            store.vector[author] = nil
            dropped = dropped + count
        end
    end
    store.epoch = epoch
    for name in pairs(store.members) do store.members[name] = nil end
    self:Rebuild()
    return dropped
end

-- Recomputes every balance from the ledger.
function E:Rebuild()
    for _, m in pairs(self.store.members) do m.ep, m.gp, m.cp = 0, 0, 0 end
    for author, list in pairs(self.store.txs) do
        for _, tx in pairs(list) do apply(self, tx, 1) end
        self.store.vector[author] = 0
        advance(self, author)
    end
    self.history = nil
end

function E:Standings(sortKey)
    local rows = {}
    for name, m in pairs(self.store.members) do
        local alt = self:Main(name) ~= name
        -- A linked alt is listed under its main, unless points have landed on it since it
        -- was linked (linking it again moves them across).
        if not alt or m.ep ~= 0 or m.gp ~= 0 or m.cp ~= 0 then
            local ep, gp, pr, cp = self:Get(name)
            if alt then
                ep, gp, cp = math.max(0, m.ep), math.max(0, m.gp), math.max(0, m.cp)
                pr = 0
            end
            rows[#rows + 1] = { name = name, class = m.class, ep = ep, gp = gp, pr = pr, cp = cp, stray = alt }
        end
    end
    sortKey = sortKey or "pr"
    table.sort(rows, function(a, b)
        if sortKey == "name" then return a.name < b.name end
        if a[sortKey] ~= b[sortKey] then return a[sortKey] > b[sortKey] end
        if a.ep ~= b.ep then return a.ep > b.ep end
        return a.name < b.name
    end)
    return rows
end

-- Newest first.
function E:History()
    if self.history then return self.history end
    local rows = {}
    for _, list in pairs(self.store.txs) do
        for _, tx in pairs(list) do rows[#rows + 1] = tx end
    end
    table.sort(rows, function(a, b)
        if a.t ~= b.t then return a.t > b.t end
        if a.a ~= b.a then return a.a < b.a end
        return a.s > b.s
    end)
    self.history = rows
    return rows
end

function E:Count()
    local n = 0
    for _, list in pairs(self.store.txs) do
        for _ in pairs(list) do n = n + 1 end
    end
    return n
end

----------------------------------------------------------------------
-- Wire format:  author~seq~time~kind~by~reason~item~bid~ref~deltas
-- deltas:       ep,gp,cp:name;name/ep,gp,cp:name
----------------------------------------------------------------------
function E.EncodeTx(tx)
    local groups, order = {}, {}
    for _, d in ipairs(tx.d) do
        local key = round(d.ep or 0) .. "," .. round(d.gp or 0) .. "," .. round(d.cp or 0)
        if not groups[key] then
            groups[key] = {}
            order[#order + 1] = key
        end
        table.insert(groups[key], d.n)
    end
    local parts = {}
    for _, key in ipairs(order) do
        parts[#parts + 1] = key .. ":" .. table.concat(groups[key], ";")
    end
    return table.concat({
        tx.a, tostring(tx.s), tostring(tx.t), tx.k, tx.by or "", tx.r or "",
        tx.i and tostring(tx.i) or "", tx.b or "", tx.ref or "", table.concat(parts, "/"),
    }, "~")
end

local function integer(s, min, max)
    if type(s) ~= "string" or not s:match("^%-?%d+$") or #s > 12 then return nil end
    local n = tonumber(s)
    if not n or n < min or n > max then return nil end
    return n
end

function E.DecodeFields(f)
    if #f ~= 10 then return nil, "wrong field count" end
    local author = f[1]
    if author == "" or #author > 80 or author:find("[%c|;:/,=]") then return nil, "bad author" end
    local seq = integer(f[2], 1, MAX_AMOUNT)
    local stamp = integer(f[3], 0, 99999999999)
    if not seq or not stamp then return nil, "bad sequence or time" end
    if not KINDS[f[4]] then return nil, "bad kind" end
    if #f[5] > 64 or #f[6] > 120 then return nil, "text too long" end
    local item
    if f[7] ~= "" then
        item = integer(f[7], 1, 2147483647)
        if not item then return nil, "bad item" end
    end
    local bid = f[8] ~= "" and f[8] or nil
    if bid and bid ~= "MS" and bid ~= "OS" and bid ~= "COS" then return nil, "bad bid type" end
    local ref = f[9] ~= "" and f[9] or nil
    if ref and (#ref > 100 or not ref:match("^.+:%d+$")) then return nil, "bad reference" end

    local deltas, count = {}, 0
    for _, group in ipairs(SL.Split(f[10], "/")) do
        local amounts, names = group:match("^([^:]+):(.+)$")
        if not amounts then return nil, "bad delta group" end
        local a = SL.Split(amounts, ",")
        if #a ~= 3 then return nil, "bad delta amounts" end
        local ep = integer(a[1], -MAX_AMOUNT, MAX_AMOUNT)
        local gp = integer(a[2], -MAX_AMOUNT, MAX_AMOUNT)
        local cp = integer(a[3], -MAX_AMOUNT, MAX_AMOUNT)
        if not ep or not gp or not cp then return nil, "bad delta number" end
        for _, name in ipairs(SL.Split(names, ";")) do
            if not SL.CleanName(name) or SL.CleanName(name) ~= name then return nil, "bad member name" end
            count = count + 1
            if count > MAX_NAMES then return nil, "too many members" end
            deltas[count] = { n = name, ep = ep, gp = gp, cp = cp }
        end
    end
    if count == 0 then return nil, "no deltas" end
    return {
        a = author, s = seq, t = stamp, k = f[4], by = f[5], r = f[6],
        i = item, b = bid, ref = ref, d = deltas,
    }
end

function E.DecodeTx(text)
    if type(text) ~= "string" or #text > 40000 then return nil, "too large" end
    return E.DecodeFields(SL.Split(text, "~"))
end

function E.EncodeVector(vector)
    local parts = {}
    for author, seq in pairs(vector) do
        if seq > 0 then parts[#parts + 1] = author .. "=" .. seq end
    end
    table.sort(parts)
    return table.concat(parts, ";")
end

function E.DecodeVector(text)
    local vector = {}
    if type(text) ~= "string" or text == "" then return vector end
    for _, part in ipairs(SL.Split(text, ";")) do
        local author, seq = part:match("^(.+)=(%d+)$")
        if author and #seq <= 8 then vector[author] = tonumber(seq) end
    end
    return vector
end

-- A one-line description for the history view and chat output.
function E.Describe(tx)
    local who
    if #tx.d == 1 then who = tx.d[1].n else who = #tx.d .. " members" end
    local d = tx.d[1]
    local parts = {}
    local same = true
    for _, other in ipairs(tx.d) do
        if other.ep ~= d.ep or other.gp ~= d.gp or other.cp ~= d.cp then same = false end
    end
    if same then
        if d.ep ~= 0 then parts[#parts + 1] = string.format("%+d EP", d.ep) end
        if d.gp ~= 0 then parts[#parts + 1] = string.format("%+d GP", d.gp) end
        if d.cp ~= 0 then parts[#parts + 1] = string.format("%+d CP", d.cp) end
    else
        parts[#parts + 1] = "varied amounts"
    end
    return who, table.concat(parts, ", ")
end
