-- Synister Loot test suite. Requires Lua 5.1. Run from the addon folder:  lua Tests/run.lua
local H = dofile("Tests/harness.lua")
math.randomseed(7)

local passed = 0
local function test(name, fn)
    local ok, err = pcall(fn)
    if ok and #H.errors > 0 then ok, err = false, table.concat(H.errors, " | ") end
    if not ok then error("FAIL: " .. name .. ": " .. tostring(err), 0) end
    passed = passed + 1
    print("PASS " .. name)
end
local function eq(a, b, what)
    if a ~= b then error((what or "value") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

local function read(path)
    local f = assert(io.open(path, "rb"))
    local s = f:read("*a")
    f:close()
    return s
end
local fixture = read("Tests/arms-oxm-v2.txt")

----------------------------------------------------------------------
-- World: a guild of four, three of them in a master-loot raid.
----------------------------------------------------------------------
H.guild = { ["Dray Ven"] = 0, ["Thorn Wick"] = 3, ["Ala Tar"] = 3, ["Late Comer"] = 3 }
H.raid = { "Dray Ven", "Thorn Wick", "Ala Tar" }
H.masterLooter = "Dray Ven"

local dray = H.newClient("Dray Ven", "PALADIN")
local thorn = H.newClient("Thorn Wick", "WARRIOR")
local ala = H.newClient("Ala Tar", "MAGE")
H.rosterChanged()
H.advance(10)

local D, T, A = dray.SL, thorn.SL, ala.SL

test("clients load and identify themselves", function()
    eq(D.me, "Dray Ven")
    eq(D.guildKey, "Synister")
    eq(D.Guild:CanWrite(), true, "guild master is an officer")
    eq(T.Guild:CanWrite(), false, "rank 3 is not an officer")
    eq(T.Guild:IsOfficer("Dray Ven"), true)
    eq(T.Group:IsLootAuthority("Dray Ven"), true)
    eq(T.Group:IsLootAuthority("Thorn Wick"), false)
    eq(D.Resolve("Thorn Wick-TestRealm"), "Thorn Wick")
    eq(D.Resolve("Thorn-TestRealm"), "Thorn Wick", "bare first name resolves when unique")
end)

test("EPGP: priority, base GP and wire round trip", function()
    local E = D.EPGP
    local store = {}
    local e = E.New(store, { baseGP = 1000, decayPercent = 10, decayGP = true }, "Tester#aaaaa")
    e:AwardEP({ "A", "B" }, 2400, "raid", "Tester")
    e:Adjust("A", 0, 200, 0, "seed", "Tester")
    local ep, gp, pr = e:Get("A")
    eq(ep, 2400); eq(gp, 1200); eq(pr, 2)
    eq(e:PR("B"), 2.4)
    eq(e:PR("Nobody"), 0)
    eq(string.format("%.3f", e:PRAfter("A", 150)), "1.778")

    local tx = e:AwardItem("A", "MS", 150, 1001, "Tester", "")
    local decoded = assert(E.DecodeTx(E.EncodeTx(tx)))
    eq(E.EncodeTx(decoded), E.EncodeTx(tx))
    eq(decoded.i, 1001); eq(decoded.b, "MS"); eq(decoded.d[1].gp, 150)

    local other = E.New({}, { baseGP = 1000 }, "Other#bbbbb")
    local list = {}
    for _, t in pairs(store.txs["Tester#aaaaa"]) do list[#list + 1] = t end
    for i = #list, 1, -1 do eq(other:Receive(assert(E.DecodeTx(E.EncodeTx(list[i])))), "new") end
    eq(other:PR("A"), e:PR("A"), "order of arrival does not matter")
    eq(other:Receive(list[1]), "dup")
    eq(other.store.vector["Tester#aaaaa"], 3)

    local forged = assert(E.DecodeTx(E.EncodeTx(list[1])))
    forged.d[1].ep = 999999
    eq(other:Receive(forged), "conflict")
    eq(E.DecodeTx("x~1~1~EP~~~~~~5,0,0:"), nil)
    eq(E.DecodeTx("x~1~1~BAD~~~~~~5,0,0:A"), nil)
    eq(E.DecodeTx("x~1~1~EP~~~~~~5,0:A"), nil)
end)

test("EPGP: decay keeps base GP, reversal restores", function()
    local E = D.EPGP
    local e = E.New({}, { baseGP = 1000, decayPercent = 10, decayGP = true }, "Tester#aaaaa")
    e:AwardEP({ "A" }, 1000, "raid", "T")
    local award = e:AwardItem("A", "MS", 200, 1001, "T", "")
    e:Decay("T")
    local ep, gp, _, _, gear = e:Get("A")
    eq(ep, 900); eq(gear, 180); eq(gp, 1180)
    assert(e:Reverse(award.a, award.s, "T", "mistake"))
    eq(select(5, e:Get("A")), 0, "gear GP reads as zero, never negative")
    eq(e:Reverse(award.a, award.s, "T", "again"), nil, "cannot reverse twice")
    e:Rebuild()
    eq((e:Get("A")), 900)
end)

test("bid ranking and cosmetic rules", function()
    local S = D.Session
    local rows = S.Rank({
        { name = "os", type = "OS", pr = 9, amount = 0, roll = 5 },
        { name = "cos", type = "COS", pr = 0, amount = 80, roll = 5 },
        { name = "pass", type = "PASS", pr = 99, amount = 0, roll = 5 },
        { name = "ms-low", type = "MS", pr = 1.5, amount = 0, roll = 900 },
        { name = "ms-high", type = "MS", pr = 2.4, amount = 0, roll = 1 },
        { name = "ms-tie", type = "MS", pr = 2.4, amount = 0, roll = 2 },
    })
    eq(rows[1].name, "ms-tie", "equal PR is settled by the roll")
    eq(rows[2].name, "ms-high"); eq(rows[3].name, "ms-low")
    eq(rows[4].name, "os"); eq(rows[5].name, "cos"); eq(rows[6].name, "pass")
    local settings = { cpMinBid = 10, cpIncrement = 5 }
    eq(S.CheckCosmetic(80, 120, settings), true)
    eq(S.CheckCosmetic(5, 120, settings), false)
    eq(S.CheckCosmetic(12, 120, settings), false)
    eq(S.CheckCosmetic(130, 120, settings), false)
    eq(S.Cost(125, "OS", { osMult = 0.5 }), 63)
end)

test("item eligibility and prices", function()
    local I = D.Items
    eq(I.ClassCanUse("MAGE", 4, 4, "INVTYPE_SHOULDER"), false, "mage cannot wear plate")
    eq(I.ClassCanUse("WARRIOR", 4, 1, "INVTYPE_CHEST"), true, "warrior can wear cloth")
    eq(I.ClassCanUse("MAGE", 4, 1, "INVTYPE_CLOAK"), true)
    eq(I.ClassCanUse("WARRIOR", 2, 19, "INVTYPE_RANGEDRIGHT"), false, "warrior cannot use wands")
    eq(I.ClassCanUse("MAGE", 4, 0, "INVTYPE_TRINKET"), true)
    eq(I.ClassCanUse("MAGE", 15, 5, ""), true, "non-equipment is open to all")
    eq(I.Price("INVTYPE_2HWEAPON", 1, D.settings), 200)
    eq(I.Price("INVTYPE_TRINKET", 1, D.settings), 150)
    eq(I.DefaultCost(1001), 100)
    eq((A.Items.Eligible(1001, "MAGE")), false)
    H.items[1001].classes = "Warrior, Paladin"
    eq((T.Items.Eligible(1001, "WARRIOR")), true)
    eq(D.Items.AllowedClasses(1001).PALADIN, true)
    H.items[1001].classes = nil
end)

test("BiS: OXM import, lookup and personal lists with surnames", function()
    local parsed = assert(D.BiS.Parse(fixture))
    eq(parsed.wowClass, "WARRIOR"); eq(parsed.spec, "Arms"); eq(#parsed.entries, 16)
    assert(D.bis:Import(fixture, "guild", nil, false, D.me, 1))
    eq(#D.bis:Find(12640), 1)
    assert(T.bis:Import(fixture, "personal", "Thorn Wick", false, T.me, 1))
    eq(T.Session:PersonalBis(12640), true)
    eq(A.Session:PersonalBis(12640), false)
    eq(#D.BiSPanel.Lines(12640), 1)
end)

test("BiS: officers share guild lists, members cannot", function()
    eq((T.BiSPanel:Share()), nil)
    eq((D.BiSPanel:Share()), 1)
    H.advance(30)
    eq(#A.bis:Find(12640), 1, "member received the guild list")
    eq(A.bis:List()[1].scope, "guild")
end)

test("BiS sync: late joiners catch up, removals reach the guild, members cannot remove", function()
    local key = D.bis:List()[1].listKey
    local function guildLists(client)
        local n = 0
        for _, list in ipairs(client.bis:List()) do
            if list.scope == "guild" then n = n + 1 end
        end
        return n
    end
    -- Someone who was offline gets the guild list at login, without anyone pressing Share.
    ala.online = false
    local fresh = H.newClient("Ala Tar", "MAGE")
    H.advance(60)
    local F = fresh.SL
    eq(guildLists(F), 1, "a fresh install receives the guild list")
    eq(F.BiSSync:Digest(), D.BiSSync:Digest(), "digests agree once settled")

    -- A member cannot remove it, locally through sync or over the wire.
    eq((T.BiSSync:Remove(key)), false)
    T.Comms:Send("GUILD", nil, "BISDEL", "WARRIOR:1:" .. ("arms"):gsub(".", function(c)
        return string.format("%02x", c:byte()) end), thorn.env.time() + 10)
    H.advance(10)
    eq(guildLists(D), 1, "a member's removal is ignored")
    eq(guildLists(F), 1)

    -- An officer's removal reaches everyone online, and later whoever was offline.
    fresh.online = false
    assert(D.BiSSync:Remove(key))
    H.advance(10)
    eq(guildLists(D), 0)
    eq(guildLists(T), 0, "the removal reached an online member")
    fresh.online = true
    F.Sync:Hello(true)
    H.advance(60)
    eq(guildLists(F), 0, "the removal reached someone who was offline")

    -- An old copy cannot bring it back; publishing it again does.
    T.Comms:Send("GUILD", nil, "BIS", fixture, 5)
    D.Comms:Send("GUILD", nil, "BIS", fixture, 5)
    H.advance(10)
    eq(guildLists(T), 0, "an older copy does not undo a removal")
    assert(D.bis:Import(fixture, "guild", nil, false, D.me, 1))
    assert(D.BiSSync:Publish(D.bis:List()[1].listKey))
    H.advance(10)
    eq(guildLists(T), 1, "publishing again restores the list")
    eq(guildLists(F), 1)
    fresh.online = false
    ala.online = true
    -- The two "Ala Tar" clients share a name, so wait out the officer's do-not-repeat window.
    H.advance(700)
    A.Sync:Hello(true)
    H.advance(60)
    eq(guildLists(A), 1, "a member holding an old copy is brought up to date")
    eq(A.BiSSync:Digest(), D.BiSSync:Digest())
end)

test("officer awards replicate to the guild (chunked message)", function()
    local names = {}
    for i = 1, 40 do names[i] = "Raider Number" .. i end
    names[#names + 1] = "Thorn Wick"; names[#names + 1] = "Ala Tar"; names[#names + 1] = "Dray Ven"
    assert(D.epgp:AwardEP(names, 2400, "Raid attendance", D.me))
    assert(D.epgp:Adjust("Ala Tar", 0, 0, 80, "Cosmetic seed", D.me))
    H.advance(20)
    eq((T.epgp:Get("Thorn Wick")), 2400)
    eq((A.epgp:Get("Raider Number40")), 2400)
    eq(select(4, A.epgp:Get("Ala Tar")), 80)
    eq(T.epgp:Count(), 2)
end)

test("changes from a non-officer are ignored", function()
    assert(T.epgp:Adjust("Thorn Wick", 99999, 0, 0, "cheating", T.me))
    H.advance(20)
    eq((D.epgp:Get("Thorn Wick")), 2400)
    eq((A.epgp:Get("Thorn Wick")), 2400)
    -- put the cheater's own copy back in line for the rest of the suite
    T.db.txs[T.epgp.author] = nil
    T.db.vector[T.epgp.author] = nil
    T.epgp:Rebuild()
end)

test("loot window fills the Master Looter's queue only", function()
    thorn.openLoot({ 1001 })
    eq(#T.Loot.queue, 0)
    dray.openLoot({ 1001, 1002, 1003 })
    eq(#D.Loot.queue, 3)
    eq(D.Loot.queue[1].itemID, 1001)
end)

test("a non-authority cannot open bidding", function()
    local entry = T.Loot:Add(1002)
    eq((T.Session:Start(entry, 150, false)), nil)
    T.Loot:Remove(entry)
end)

test("bidding: blind bids, class lockout, award through master loot", function()
    local entry = D.Loot.queue[1]
    assert(D.Session:Start(entry, 100, false))
    H.advance(1)
    eq(T.Session.cur.itemID, 1001); eq(A.Session.cur.msCost, 100); eq(A.Session.cur.osCost, 50)
    eq(T.Session.cur.bis, "", "plate shoulders are on no list")

    eq((A.Session:Submit("MS")), nil, "mage is locked out of plate locally")
    -- a tampered client that sends the bid anyway is refused by the Master Looter
    A.Comms:Send("WHISPER", A.Session.cur.mlRaw, "BID", A.Session.cur.id, "MS", 0, 0)
    H.advance(1)
    eq(D.Session.ml.bids["Ala Tar"], nil)
    assert(A.Session.cur.error, "bidder is told why")

    assert(T.Session:Submit("MS"))
    assert(D.Session:Submit("OS"))
    H.advance(1)
    eq(T.Session.cur.confirmed, "MS")
    eq(A.Session.ml, nil, "other players hold no bid data")
    eq(D.Session.ml.state, "open")
    local bids, passes, waiting, silent = D.Session:Counts()
    eq(bids, 2); eq(passes, 0); eq(waiting, 1); eq(silent, 0)

    assert(T.Session:Submit("OS"))   -- change of mind before closing
    assert(T.Session:Submit("MS"))
    assert(A.Session:Submit("PASS"))
    H.advance(1)
    eq(D.Session.ml.state, "closed", "closes early once everyone answered")
    eq(T.Session.cur.state, "closed")
    eq(D.Session:Recommended().name, "Thorn Wick", "Main Spec beats Off Spec")

    eq((D.Session:Award("Dray Ven", "")), nil, "override needs a reason")
    assert(D.Session:Award("Thorn Wick", ""))
    eq(D.Session.ml.state, "awarding")
    eq((D.epgp:Get("Thorn Wick")), 2400)
    eq(select(5, D.epgp:Get("Thorn Wick")), 0, "nothing charged before the transfer is confirmed")
    H.advance(1)
    eq(dray.given.to, "Thorn Wick"); eq(dray.given.item, 1001)
    eq(D.Session.ml, nil)
    eq(entry.status, "awarded")
    eq(select(5, D.epgp:Get("Thorn Wick")), 100)
    H.advance(15)
    eq(select(5, A.epgp:Get("Thorn Wick")), 100, "award replicated")
    eq(T.Session.cur.winner, "Thorn Wick")
    local last = H.chat[#H.chat]
    eq(last.channel, "RAID")
    assert(last.text:find("Thorn Wick wins", 1, true) and last.text:find("+100 GP", 1, true)
        and last.text:find("New PR: 2.182", 1, true), last.text)
end)

test("updated PR decides the next item; unconfirmed transfer charges nothing", function()
    local entry = D.Loot.queue[2] -- sword: both can use it
    eq(entry.itemID, 1002)
    assert(D.Session:Start(entry, 150, false))
    H.advance(1)
    assert(T.Session:Submit("MS")); assert(D.Session:Submit("MS")); assert(A.Session:Submit("PASS"))
    H.advance(1)
    eq(D.Session:Recommended().name, "Dray Ven", "Thorn's PR dropped after the first award")

    dray.transferFails, dray.autoConfirm = true, false
    assert(D.Session:Award("Dray Ven", ""))
    H.advance(8)
    eq(D.Session.ml.state, "closed", "declining the prompt returns to the closed session")
    eq(select(5, D.epgp:Get("Dray Ven")), 0)

    dray.transferFails, dray.autoConfirm = false, true
    assert(D.Session:Award("Dray Ven", ""))
    H.advance(2)
    eq(select(5, D.epgp:Get("Dray Ven")), 150)
    eq(D.epgp:Count(), 4)
end)

test("cosmetic item: CP bids only, highest bid wins, GP untouched", function()
    local entry = D.Loot.queue[3]
    assert(D.Session:Start(entry, 0, true))
    H.advance(1)
    eq((T.Session:Submit("MS")), nil, "gear bids are closed on a cosmetic item")
    eq((T.Session:Submit("COS", 10)), nil, "cannot bid CP you do not have")
    eq((A.Session:Submit("COS", 85)), nil, "more than the balance")
    assert(A.Session:Submit("COS", 65))
    assert(T.Session:Submit("PASS")); assert(D.Session:Submit("PASS"))
    H.advance(1)
    eq(D.Session:Recommended().name, "Ala Tar")
    dray.loot = {} ; dray.lootOpen = false ; dray.fire("LOOT_CLOSED")  -- no loot window: manual hand-over prompt
    assert(D.Session:Award("Ala Tar", ""))
    H.advance(2)
    assert(dray.popups[#dray.popups]:find("hand the item over yourself", 1, true))
    eq(select(4, D.epgp:Get("Ala Tar")), 15)
    eq(select(5, D.epgp:Get("Ala Tar")), 0)
    local free = D.EPGP.New({}, { baseGP = 1000 }, "Tester#aaaaa")
    local record = assert(free:AwardItem("A", "MS", 0, 1001, "T", ""), "a 0 GP award is still recorded")
    assert(D.EPGP.DecodeTx(D.EPGP.EncodeTx(record)))
    assert(H.chat[#H.chat].text:find("65 CP spent", 1, true))
end)

test("cancel and no-bid sessions change nothing", function()
    local before = D.epgp:Count()
    local entry = D.Loot:Add(1002)
    assert(D.Session:Start(entry, 150, false))
    H.advance(1)
    assert(T.Session:Submit("MS"))
    H.advance(1)
    D.Session:Cancel()
    H.advance(1)
    eq(entry.status, "queued"); eq(T.Session.cur.state, "cancelled")
    assert(D.Session:Start(entry, 150, false))
    H.advance(40) -- nobody answers; the timer closes it
    eq(D.Session.ml.state, "closed")
    D.Session:NoAward()
    assert(H.chat[#H.chat].text:find("No bids received", 1, true))
    eq(D.epgp:Count(), before)
end)

test("a client that was offline catches up from an officer", function()
    local late = H.newClient("Late Comer", "WARRIOR")
    H.rosterChanged()
    H.advance(60)
    local L = late.SL
    eq(L.epgp:Count(), D.epgp:Count())
    eq(L.epgp:PR("Thorn Wick"), D.epgp:PR("Thorn Wick"))
    eq(select(4, L.epgp:Get("Ala Tar")), 15)
end)

test("messages queue through an addon-message lockdown", function()
    H.lockdown = true
    assert(D.epgp:Adjust("Thorn Wick", 50, 0, 0, "during the fight", D.me))
    H.advance(10)
    eq((T.epgp:Get("Thorn Wick")), 2400)
    H.lockdown = false
    H.advance(10)
    eq((T.epgp:Get("Thorn Wick")), 2450)
end)

test("saved data survives a reload", function()
    local saved = dray.env.SynisterLootDB
    dray.online = false
    local again = H.newClient("Dray Ven", "PALADIN", saved)
    H.advance(5)
    eq(again.SL.epgp:Count(), D.epgp:Count())
    eq(again.SL.epgp:PR("Thorn Wick"), D.epgp:PR("Thorn Wick"))
    eq(#again.SL.bis:List(), 1)
    eq(again.SL.epgp.author, D.epgp.author)
    again.online = false
    dray.online = true
end)

test("every window builds and refreshes; slash commands run", function()
    for _, client in ipairs({ dray, thorn }) do
        local SL = client.SL
        for _, tab in ipairs({ "Standings", "Loot", "History", "Officer", "Attendance", "Alts", "BiS", "Settings" }) do SL.MainWindow:Show(tab) end
        -- Settings tab: value boxes save when they lose focus. The first twelve are the guild rules.
        local boxes = {}
        for _, frame in ipairs(client.frames) do
            if frame.onCommit then boxes[#boxes + 1] = frame end
        end
        if client ~= dray then eq(#boxes, 0, "members never get the Settings tab") end
        if client == dray then
        eq(#boxes, 13 + #SL.Items.SLOT_ORDER, "one box per rule and per slot")
        local function typeInto(box, text)
            box:SetText(text)
            box.__scripts.OnEditFocusLost(box)
        end
        local officer = client == dray
        local timer = SL.settings.bidDuration
        typeInto(boxes[4], "60")
        eq(SL.settings.bidDuration, officer and 60 or timer, "only officers change the bid timer")
        typeInto(boxes[4], "abc")
        typeInto(boxes[4], "2")
        eq(SL.settings.bidDuration, officer and 60 or timer, "bad values are refused")
        eq(boxes[4]:GetText(), tostring(officer and 60 or timer), "the box goes back to the saved value")
        typeInto(boxes[2], "0.75")
        eq(SL.settings.msMult, officer and 0.75 or 1, "multipliers take decimals")
        typeInto(boxes[2], "1")
        typeInto(boxes[14], "140")
        eq(SL.Items.Price("INVTYPE_HEAD", nil, SL.settings), officer and 140 or 100, "slot prices are editable")
        typeInto(boxes[14], "100")
        eq(SL.settings.prices.INVTYPE_HEAD, nil, "a default price is not stored")
        end
        SL.MasterWindow:Show()
        local entry = D.Loot:Add(12640)
        assert(D.Session:Start(entry, 100, false))
        H.advance(1)
        SL.BidWindow:Show()
        SL.MasterWindow:Refresh()
        for _, frame in ipairs(client.frames) do
            local update = frame.__scripts.OnUpdate
            if update then update(frame, 1.5) end
        end
        eq(T.Session.cur.bis, "WARRIOR:Arms", "BiS classes travel with the item")
        D.Session:Cancel()
        H.advance(1)
        D.Loot:Remove(entry)
        for _, cmd in ipairs({ "", "help", "ml", "add 1002", "bis", "bis find 12640", "set", "set bidDuration 45",
            "raid", "export", "alts", "link", "unlink Nobody", "price", "price TRINKET 175", "itemgp 1002 300", "ep 10 test", "cp 5 test", "adjust Thorn Wick 1 2 3 note",
            "decay", "sync", "rebuild", "diag", "test", "test", "debug", "debug", "nonsense" }) do
            client.env.SlashCmdList.SYNISTERLOOT(cmd)
        end
        if client.tooltipHook then
            local tip = client.env.GameTooltip
            client.tooltipHook(tip, { id = 12640 })
            assert(#tip.__lines > 0, "tooltip shows BiS lines")
        end
    end
    H.advance(30)
    eq(D.settings.bidDuration, 45)
    eq(T.settings.bidDuration, 45, "the officer's timer reaches a member")
    eq(D.Items.DefaultCost(1002), 300)
    eq(T.Items.DefaultCost(1002), 300, "item prices reach a member")
    eq(T.Items.Price("INVTYPE_TRINKET", nil, T.settings), 175, "slot prices reach a member")
end)

test("settings sync: officers only, newest wins, late joiners catch up", function()
    -- A member cannot change rules, locally or over the wire.
    local ok = T.Config:Set("baseGP", 5)
    eq(ok, false)
    T.Comms:Send("GUILD", nil, "CFG", "baseGP=5=" .. (thorn.env.time() + 100))
    H.advance(5)
    eq(D.settings.baseGP, 1000, "a member's settings message is ignored")
    eq(A.settings.baseGP, 1000)

    -- An officer's change reaches everyone online, and clearing a price does too.
    assert(D.Config:Set("osMult", 0.25))
    assert(D.Config:Set("announce", false))
    assert(D.Config:Set("p:INVTYPE_TRINKET", nil))
    H.advance(5)
    eq(T.settings.osMult, 0.25)
    eq(A.settings.announce, false)
    eq(T.Items.Price("INVTYPE_TRINKET", nil, T.settings), 150, "a cleared price goes back to the default")
    eq(T.Config:Digest(), D.Config:Digest(), "digests agree once settled")

    -- Bad or far-future entries are refused; an older one loses and is corrected.
    local stamp = D.db.settingsMeta.osMult
    eq(T.db.settingsMeta.osMult, stamp)
    D.Comms:Send("GUILD", nil, "CFG", "bidDuration=1=" .. (dray.env.time() + 50) .. ";baseGP=7=" .. (dray.env.time() + 99999)
        .. ";nonsense=1=5;osMult=0.9=" .. (stamp - 10))
    H.advance(5)
    eq(T.settings.bidDuration, 45, "out-of-range values are refused")
    eq(T.settings.baseGP, 1000, "far-future changes are refused")
    eq(T.settings.osMult, 0.25, "an older change loses")

    -- Somebody who was offline gets the rules from an officer at login.
    ala.online = false
    local fresh = H.newClient("Ala Tar", "MAGE")
    H.advance(60)
    eq(fresh.SL.settings.osMult, 0.25, "a fresh install catches up")
    eq(fresh.SL.settings.bidDuration, 45)
    eq(fresh.SL.Items.DefaultCost(1002), 300)
    fresh.online = false
    ala.online = true

    assert(D.Config:Set("osMult", 0.5))
    assert(D.Config:Set("announce", true))
    H.advance(5)
    eq(T.settings.osMult, 0.5)
end)

test("raid tracking: start awards attendance, boss kills award EP once, end stops it", function()
    local before = (D.epgp:Get("Thorn Wick"))
    local cpBefore = select(4, D.epgp:Get("Thorn Wick"))
    local lateCp = select(4, D.epgp:Get("Late Comer"))
    eq(D.settings.cpBoss, 1, "one Cosmetic Point per boss kill by default")
    eq((T.Raid:Start()), false, "a member cannot start a raid")
    -- "Late Comer" is in the guild but not in the raid group: standby at half rate.
    local late = (D.epgp:Get("Late Comer"))
    assert(D.Config:Set("standbyPercent", 50))
    eq((T.Raid:ToggleStandby("Late Comer")), false, "a member cannot change standby")
    eq((D.Raid:ToggleStandby("Nobody Here")), false, "unknown names are refused")
    assert(D.Raid:ToggleStandby("Thorn Wick"))
    dray.fire("CHAT_MSG_WHISPER", "standby", "Late Comer-TestRealm")
    eq(#D.Raid:Standby(), 1, "whispers are ignored until a raid is tracked")
    assert(D.Raid:Start())
    dray.fire("CHAT_MSG_WHISPER", "is there a standby list?", "Late Comer-TestRealm")
    dray.fire("CHAT_MSG_WHISPER", "standby", "Stranger-TestRealm")
    dray.fire("CHAT_MSG_WHISPER", "standby", "Ala Tar-TestRealm")
    eq(#D.Raid:Standby(), 1, "only the keyword, only guild members, not people already in the raid")
    thorn.fire("CHAT_MSG_WHISPER", "standby", "Late Comer-TestRealm")
    eq(#T.Raid:Standby(), 0, "someone who is not tracking ignores it")
    dray.fire("CHAT_MSG_WHISPER", " !Standby ", "Late Comer-TestRealm")
    eq(#D.Raid:Standby(), 2, "a guild member joins by whisper")
    dray.fire("CHAT_MSG_WHISPER", "standby off", "Late Comer-TestRealm")
    eq(#D.Raid:Standby(), 1, "and leaves by whisper")
    dray.fire("CHAT_MSG_WHISPER", "standby", "Late Comer-TestRealm")
    eq(#D.Raid:Standby(), 2)
    eq((D.Raid:Start()), false, "a raid cannot be started twice")
    H.advance(5)
    eq((D.epgp:Get("Late Comer")), late, "someone who joins after the start missed the start award")
    late = late - D.settings.epAttendance / 2
    eq((D.epgp:Get("Thorn Wick")), before + D.settings.epAttendance, "attendance EP at the start")
    dray.fire("ENCOUNTER_END", 1, "Test Boss", 1, 40, 0)
    eq((D.epgp:Get("Thorn Wick")), before + D.settings.epAttendance, "a wipe awards nothing")
    dray.fire("ENCOUNTER_END", 1, "Test Boss", 1, 40, 1)
    dray.fire("ENCOUNTER_END", 1, "Test Boss", 1, 40, 1)
    thorn.fire("ENCOUNTER_END", 1, "Test Boss", 1, 40, 1)
    H.advance(10)
    local expected = before + D.settings.epAttendance + D.settings.epBoss
    eq((D.epgp:Get("Thorn Wick")), expected, "one award per kill, from the tracker only")
    eq((T.epgp:Get("Thorn Wick")), expected, "the award reaches the raid")
    eq(D.Raid:Active().kills, 1)
    eq(select(4, D.epgp:Get("Thorn Wick")), cpBefore + 1, "the kill awards 1 CP")
    eq(select(4, T.epgp:Get("Thorn Wick")), cpBefore + 1, "the CP reaches the raid")
    eq(select(4, D.epgp:Get("Late Comer")), lateCp, "standby gets no CP")
    eq((D.epgp:Get("Late Comer")), late + (D.settings.epAttendance + D.settings.epBoss) / 2,
        "standby gets its share of the kill; someone in the group is not paid twice")
    assert(D.Raid:End())
    eq(#D.Raid:Standby(), 0, "ending the raid clears standby")
    -- With no raid tracked the Master Looter is asked instead; here they decline.
    dray.autoConfirm = false
    local asked = #dray.popups
    dray.fire("ENCOUNTER_END", 2, "Second Boss", 1, 40, 1)
    H.advance(5)
    dray.autoConfirm = true
    eq(#dray.popups, asked + 1, "the boss-kill question comes back once tracking stops")
    eq((D.epgp:Get("Thorn Wick")), expected, "nothing is awarded automatically after the raid ends")
    eq(select(4, D.epgp:Get("Thorn Wick")), cpBefore + 1, "and no CP after the raid ends")
end)

test("alts: an alt shares its main's points, links sync, awards go to the main once", function()
    -- "Late Comer" becomes Thorn's alt. Whatever Late held moves to Thorn.
    local thornEp, lateEp = (D.epgp:Get("Thorn Wick")), (D.epgp:Get("Late Comer"))
    assert(lateEp > 0, "the alt holds something before linking")
    eq((T.Alts:Link("Late Comer", "Thorn Wick")), false, "a member cannot link")
    eq((D.Alts:Link("Late Comer", "Late Comer")), false)
    eq((D.Alts:Link("Nobody Here", "Thorn Wick")), false)
    assert(D.Alts:Link("late", "thorn"))
    eq((D.Alts:Link("Ala Tar", "Late Comer")), false, "an alt cannot be a main")
    eq((D.Alts:Link("Thorn Wick", "Ala Tar")), false, "a main with alts cannot become an alt")
    H.advance(10)
    eq(T.Alts:Main("Late Comer"), "Thorn Wick", "the link reaches members")
    eq((D.epgp:Get("Thorn Wick")), thornEp + lateEp, "the alt's points moved to the main")
    eq((T.epgp:Get("Late Comer")), thornEp + lateEp, "the alt reads its main's points")
    eq(D.epgp:PR("Late Comer"), D.epgp:PR("Thorn Wick"))
    local listed = 0
    for _, row in ipairs(D.epgp:Standings()) do
        if row.name == "Late Comer" then listed = listed + 1 end
    end
    eq(listed, 0, "a linked alt is not a separate row in standings")

    -- Awards: main and alt together are paid once; an item won on the alt charges the main.
    local ep, gp = D.epgp:Get("Thorn Wick")
    D.epgp:AwardEP({ "Thorn Wick", "Late Comer", "Ala Tar" }, 10, "both characters present", D.me)
    eq((D.epgp:Get("Thorn Wick")), ep + 10, "one award for main and alt together")
    local tx = D.epgp:AwardItem("Late Comer", "MS", 100, 12640, D.me, "")
    eq(tx.d[1].n, "Thorn Wick")
    eq(select(2, D.epgp:Get("Thorn Wick")), gp + 100, "GP for an item won on the alt goes to the main")
    assert(D.epgp:Adjust("Late Comer", 5, 0, 0, "on the alt", D.me))
    eq((D.epgp:Get("Thorn Wick")), ep + 15)
    H.advance(10)
    eq((T.epgp:Get("Thorn Wick")), ep + 15, "everything replicates against the main")

    -- Unlinking leaves the points with the main.
    assert(D.Alts:Unlink("Late Comer"))
    H.advance(10)
    eq(T.Alts:Main("Late Comer"), "Late Comer")
    eq((D.epgp:Get("Late Comer")), 0)
    eq((D.epgp:Get("Thorn Wick")), ep + 15)
    eq(T.Config:Digest(), D.Config:Digest())
end)

test("export and backup: CSV exports, and a wiped officer restores everything from a backup", function()
    local standings, count = D.Backup:Standings()
    assert(count >= 3 and standings:find("Character,Class,Rank,EP,GP,PR,CP,Alts", 1, true))
    assert(standings:find("Thorn Wick", 1, true))
    local loot, awards = D.Backup:Loot()
    assert(awards >= 1 and loot:find("Date,Item ID", 1, true))
    assert(select(2, D.Backup:History()) >= D.epgp:Count())
    eq(row, nil) -- the CSV helper stays private

    assert(D.Alts:Link("Late Comer", "Thorn Wick"))
    H.advance(10)
    local backup, records = D.Backup:Full()
    eq(records, D.epgp:Count())
    eq((T.Backup:Restore(backup)), false, "a member cannot restore")
    eq((D.Backup:Restore("hello")), false)
    eq((D.Backup:Restore(backup:sub(1, #backup - 40))), false, "a cut-off backup is refused")
    local ok, summary = D.Backup:Restore(backup)
    assert(ok and summary:find("Restored 0 point record", 1, true), "restoring onto the same data changes nothing")

    -- The officer loses everything and restores from the text.
    dray.online = false
    local again = H.newClient("Dray Ven", "PALADIN")
    H.rosterChanged()
    local R = again.SL
    eq(R.epgp:Count(), 0)
    assert(R.Backup:Restore("\n  " .. backup:gsub("\n", "\r\n") .. "\n"))
    eq(R.epgp:Count(), D.epgp:Count())
    eq(R.epgp:PR("Thorn Wick"), D.epgp:PR("Thorn Wick"))
    eq(R.settings.bidDuration, D.settings.bidDuration, "rules come back")
    eq(R.Items.DefaultCost(1002), 300, "prices come back")
    eq(R.Alts:Main("Late Comer"), "Thorn Wick", "alt links come back")
    eq(#R.bis:List(), #D.bis:List(), "BiS lists come back")
    eq(R.Config:Digest(), D.Config:Digest())
    again.online = false
    dray.online = true
    assert(D.Alts:Unlink("Late Comer"))
    H.advance(10)
end)

test("attendance: raids, kills and standby are read back from the point records", function()
    local earlier = #D.Attendance:Raids()
    assert(earlier >= 1, "the raid tracked earlier is listed")
    H.advance(7 * 3600) -- a new raid night
    assert(D.Config:Set("standbyPercent", 50))
    assert(D.Raid:Start())
    dray.fire("CHAT_MSG_WHISPER", "standby", "Late Comer-TestRealm")
    H.advance(200)
    dray.fire("ENCOUNTER_END", 1, "First Boss", 1, 40, 1)
    H.advance(200)
    dray.fire("ENCOUNTER_END", 2, "Second Boss", 1, 40, 1)
    H.advance(10)
    local mistake -- the standby half of the kill (the kill also wrote a CP record after it)
    for _, tx in ipairs(D.epgp:History()) do
        if tx.k == "EP" and tx.r:find("(standby)", 1, true) then mistake = tx break end
    end
    H.advance(200)
    dray.fire("ENCOUNTER_END", 3, "Third Boss", 1, 40, 1)
    assert(D.Raid:End())
    H.advance(10)

    local raids = D.Attendance:Raids()
    eq(#raids, earlier + 1, "one new raid")
    local raid = raids[1]
    eq(raid.kills, 3)
    eq(raid.raiders, 3)
    eq(raid.standbyCount, 1)
    eq(raid.people["Thorn Wick"].present, 3)
    eq(raid.people["Thorn Wick"].onTime, true)
    eq(raid.people["Late Comer"].standby, 3)
    eq(raid.people["Late Comer"].inRaid, nil)
    eq(raid.people["Late Comer"].ep, 3 * D.settings.epBoss / 2)
    eq(#T.Attendance:Raids(), #raids, "members see the same history")
    eq(T.Attendance:Raids()[1].people["Late Comer"].standby, 3)

    -- A reversed award drops out of attendance.
    assert(mistake.r:find("Second Boss", 1, true))
    assert(D.epgp:Reverse(mistake.a, mistake.s, D.me, "mistake"))
    local after = D.Attendance:Raids()[1]
    eq(after.people["Late Comer"].standby + after.people["Thorn Wick"].present, 5,
        "the reversed half of the kill is gone")

    local summary, count = D.Attendance:Summary(20)
    eq(count, earlier + 1)
    local thorn
    for _, person in ipairs(summary) do
        if person.name == "Thorn Wick" then thorn = person end
    end
    eq(thorn.total, count, "Thorn was at every raid")
    eq(thorn.percent, 100)
    D.MainWindow:Show("Attendance") -- builds the tables with real rows
    T.MainWindow:Show("Attendance")
    local text, lines = D.Backup:Attendance()
    assert(lines >= 4 and text:find("Raid date,Started by", 1, true))
end)

test("wiping history clears the records for the whole guild", function()
    local backup = D.Backup:Full()
    local before = { D.epgp:Get("Thorn Wick") }
    assert(D.epgp:Count() > 3 and T.epgp:Count() > 3)
    local _, why = T.Sync:Wipe(true)
    eq(why, "Only the guild master can wipe history.")

    local dropped, carried = D.Sync:Wipe(true)
    assert(dropped > 3 and carried > 0)
    eq(D.epgp:Count(), 1, "only the carried-over record is left")
    local after = { D.epgp:Get("Thorn Wick") }
    for i = 1, 5 do eq(after[i], before[i], "standings kept") end
    eq(#D.Attendance:Raids(), 0)
    H.advance(10)
    eq(T.epgp:Count(), 1, "the member dropped its records too")
    eq((T.epgp:Get("Thorn Wick")), before[1])

    -- New awards still replicate, and the old records cannot come back.
    assert(D.epgp:AwardEP({ "Thorn Wick" }, 10, "after wipe", D.me))
    H.advance(10)
    eq(T.epgp:Count(), 2)
    assert(D.Backup:Restore(backup))
    eq(D.epgp:Count(), 2, "a backup from before the wipe adds nothing")
    T.Sync:Hello(true)
    H.advance(40)
    eq(D.epgp:Count(), 2)

    H.advance(5)
    D.Sync:Wipe(false)
    eq(D.epgp:Count(), 0)
    eq((D.epgp:Get("Thorn Wick")), 0)
    H.advance(10)
    eq(T.epgp:Count(), 0)
    D.MainWindow:Show("History")
    D.MainWindow:Show("Standings")
end)

test("whispering epgp to an officer returns your figures", function()
    assert(D.epgp:AwardEP({ "Thorn Wick" }, 300, "whisper test", D.me))
    H.advance(5)
    local ep, gp, pr = D.epgp:Get("Thorn Wick")
    local sent = #H.chat
    dray.fire("CHAT_MSG_WHISPER", "what is epgp?", "Thorn Wick-TestRealm")
    eq(#H.chat, sent, "only the bare keyword is answered")
    thorn.fire("CHAT_MSG_WHISPER", "epgp", "Ala Tar-TestRealm")
    eq(#H.chat, sent, "a member does not answer")
    dray.fire("CHAT_MSG_WHISPER", " EPGP ", "Thorn Wick-TestRealm")
    eq(#H.chat, sent + 1)
    eq(H.chat[#H.chat].channel, "WHISPER")
    assert(H.chat[#H.chat].text:find(("EP %d, GP %d, PR %.3f"):format(ep, gp, pr), 1, true), H.chat[#H.chat].text)
    dray.fire("CHAT_MSG_WHISPER", "epgp", "Thorn Wick-TestRealm")
    eq(#H.chat, sent + 1, "repeats within a few seconds are ignored")
    assert(D.Config:Set("epgpWhisper", false))
    dray.fire("CHAT_MSG_WHISPER", "epgp", "Ala Tar-TestRealm")
    eq(#H.chat, sent + 1, "nothing is answered while the option is off")
    assert(D.Config:Set("epgpWhisper", true))
    dray.fire("CHAT_MSG_WHISPER", "epgp", "Stranger-TestRealm")
    assert(H.chat[#H.chat].text:find("Only guild members", 1, true))
end)

test("members do not get the Raid and Settings tabs", function()
    T.MainWindow:Show("Settings")
    eq(T.MainWindow:Current(), "Standings")
    T.MainWindow:Show("Raid")
    eq(T.MainWindow:Current(), "Standings")
    for _, tab in ipairs({ "Loot", "Attendance", "History", "Alts", "BiS" }) do
        T.MainWindow:Show(tab)
        eq(T.MainWindow:Current(), tab)
    end
    T.ExportWindow:Show()
    D.MainWindow:Show("Settings")
    eq(D.MainWindow:Current(), "Settings")
    D.MainWindow:Show("Raid")
    eq(D.MainWindow:Current(), "Raid")
    D.MainWindow:Show("Alts")
    D.MainWindow:Show("BiS")
end)

test("the minimap button opens the windows and can be hidden", function()
    eq(D.MinimapButton:Build(), nil, "no minimap, no button")
    dray.env.Minimap = dray.env.CreateFrame("Frame")
    local button = D.MinimapButton:Build()
    assert(button)
    D.MinimapButton:Refresh()
    button.__scripts.OnEnter(button)
    button.__scripts.OnClick(button, "LeftButton")
    button.__scripts.OnClick(button, "RightButton")
    eq(D.MinimapButton:Toggle(), false)
    eq(dray.env.SynisterLootDB.minimap.hide, true)
    eq(D.MinimapButton:Toggle(), true)
    D.MinimapButton:Reset()
end)

test("guild data is only accepted from the guild channel", function()
    thorn.online = false
    assert(D.epgp:Adjust("Ala Tar", 7, 0, 0, "channel test", D.me))
    thorn.online = true
    local list = D.epgp.store.txs[D.epgp.author]
    local wire = "STX~" .. D.EPGP.EncodeTx(list[#list])
    local before = T.epgp:Count()
    thorn.fire("CHAT_MSG_ADDON", "SynLoot", wire, "WHISPER", "Dray Ven-TestRealm")
    thorn.fire("CHAT_MSG_ADDON", "SynLoot", wire, "RAID", "Dray Ven-TestRealm")
    eq(T.epgp:Count(), before, "a record by whisper or raid is ignored")
    thorn.fire("CHAT_MSG_ADDON", "SynLoot", wire, "GUILD", "Dray Ven-TestRealm")
    eq(T.epgp:Count(), before + 1, "the same record on the guild channel is accepted")
end)

test("the addon does not replace game globals it only adds to", function()
    for _, path in ipairs({ "Commands.lua", "Core.lua", "UI/Widgets.lua" }) do
        local src = read(path)
        assert(not src:find("\nSlashCmdList%s*="), path .. " assigns SlashCmdList")
        assert(not src:find("\nStaticPopupDialogs%s*="), path .. " assigns StaticPopupDialogs")
        assert(not src:find("\nUISpecialFrames%s*="), path .. " assigns UISpecialFrames")
    end
    assert(dray.env.SlashCmdList.SYNISTERLOOT, "the /sl command is still registered")
end)

test("a hidden guild roster does not error or forget the officers", function()
    local env = dray.env
    local SECRET = setmetatable({}, { __index = function() error("indexed a secret") end })
    local saved = { env.issecretvalue, env.C_Club, env.GetNumGuildMembers, env.GetGuildInfo, env.ipairs }
    local errors = #H.errors
    env.issecretvalue = function(v) return v == SECRET end
    -- The real client refuses to loop over a hidden table, and hides your own rank too.
    env.ipairs = function(t)
        if t == SECRET then error("bad argument #1 to 'ipairs' (table expected, got secret)") end
        return ipairs(t)
    end
    env.GetGuildInfo = function() return "Synister", "Rank", SECRET end
    env.C_Club = {
        GetGuildClubId = function() return 1 end,
        GetClubMembers = function() return SECRET end,
        GetMemberInfo = function() return SECRET end,
    }
    env.GetNumGuildMembers = function() return SECRET end
    assert(D.Guild:CanWrite(), "officer before")
    D.Guild:Refresh()
    dray.fire("GUILD_ROSTER_UPDATE")
    eq(#H.errors, errors, "no errors reported")
    assert(D.Guild:CanWrite(), "still an officer while the roster is hidden")
    assert(D.Guild:IsOfficer("Dray Ven"))
    eq(D.Guild:IsOfficer("Thorn Wick"), false, "members stay members")
    env.issecretvalue, env.C_Club, env.GetNumGuildMembers, env.GetGuildInfo, env.ipairs =
        saved[1], saved[2], saved[3], saved[4], saved[5]
    D.Guild:Refresh()
end)

test("the master looter is asked whether to use Synister Loot this raid", function()
    local test, confirm = D.settings.testMode, dray.autoConfirm
    D.settings.testMode = false
    D.Loot:Clear()
    D.Loot:SetSession(nil)
    dray.autoConfirm = false
    local asked = #dray.popups
    D:Fire("GROUP")
    eq(#dray.popups, asked + 1, "asked once")
    assert(dray.popups[#dray.popups]:find("Use Synister Loot EPGP for this raid", 1, true))
    eq(D.Loot:SessionAnswer(), false)
    D:Fire("GROUP")
    eq(#dray.popups, asked + 1, "not asked again in the same raid")
    dray.openLoot({ 1001, 1002, 1003 })
    eq(#D.Loot.queue, 0, "nothing queued after answering no")
    dray.fire("LOOT_CLOSED")
    dray.env.SlashCmdList.SYNISTERLOOT("session on")
    eq(D.Loot:SessionAnswer(), true)
    dray.openLoot({ 1001, 1002, 1003 })
    assert(#D.Loot.queue > 0, "boss loot is queued once on")
    dray.fire("LOOT_CLOSED")
    eq(T.Loot:SessionAnswer(), nil, "members are never asked")
    local raid = H.raid
    H.raid = {}
    H.rosterChanged()
    eq(D.Loot:SessionAnswer(), nil, "leaving the group forgets the answer")
    H.raid = raid
    dray.autoConfirm = true
    H.rosterChanged()
    eq(D.Loot:SessionAnswer(), true, "the next raid asks again")
    D.Loot:Clear()
    D.settings.testMode, dray.autoConfirm = test, confirm
end)

test("a version check finds old copies and reminds them to update", function()
    eq(D.Version.Compare("1.2.0", "1.10.0"), -1)
    eq(D.Version.Compare("1.3.0", "1.3"), 0)
    eq(D.Version.Compare("2.0.0", "1.9.9"), 1)
    local tv, av = T.version, A.version
    -- Ala runs a copy that answers but is older; Thorn runs one too old to answer at all,
    -- whose version is only known from the guild hello.
    A.version = "1.2.0"
    T.version = "1.1.0"
    T.Comms:Register("VERQ", function() end)
    T.Sync:Hello(true)
    H.advance(2)
    eq(D.Version.seen["Thorn Wick"], "1.1.0", "version learned from the guild hello")
    local chat, alaOut = #H.chat, #ala.output
    local ok = D.Version:Check()
    assert(ok)
    eq(select(1, D.Version:Check()), false, "only one check at a time")
    H.advance(D.Version.WAIT + 2)
    local last = D.Version.last
    eq(last.latest, D.version)
    eq(#last.current, 1, "only Dray is current")
    eq(#last.outdated, 2)
    local found = false
    for i = chat + 1, #H.chat do
        local c = H.chat[i]
        if c.channel == "WHISPER" and c.from == "Dray Ven" and c.text:find("1.1.0", 1, true) then found = true end
    end
    assert(found, "the copy too old to answer is whispered a reminder")
    local reminded = false
    for i = alaOut + 1, #ala.output do
        if ala.output[i]:find("out of date", 1, true) then reminded = true end
    end
    assert(reminded, "an older copy that answers prints its own reminder")
    -- Thorn keeps the silenced VERQ handler; later tests must not rely on Thorn answering.
    T.version, A.version = tv, av
end)

test("a raid's loot exports in the RCLootCouncil CSV layout OXM imports", function()
    local function fields(line)
        local out, i = {}, 1
        while i <= #line + 1 do
            if line:sub(i, i) == '"' then
                local j, value = i + 1, ""
                while true do
                    local q = line:find('"', j, true)
                    if line:sub(q + 1, q + 1) == '"' then
                        value, j = value .. line:sub(j, q), q + 2
                    else
                        value, i = value .. line:sub(j, q - 1), q + 2
                        break
                    end
                end
                out[#out + 1] = value
            else
                local c = line:find(",", i, true) or #line + 1
                out[#out + 1] = line:sub(i, c - 1)
                i = c + 1
            end
        end
        return out
    end
    H.advance(8 * 3600)
    local early = D.epgp:AwardItem("Ala Tar", "MS", 100, 1003, D.me, "before the raid")
    H.advance(2 * 3600)
    assert(D.Raid:Start())
    H.advance(600)
    dray.fire("ENCOUNTER_END", 1, "Loot Lord", 1, 40, 1)
    H.advance(60)
    assert(D.epgp:AwardItem("Thorn Wick", "MS", 100, 1001, D.me, "Main Spec, with a comma"))
    assert(D.epgp:AwardItem("Ala Tar", "COS", 10, 1002, D.me))
    H.advance(60)
    assert(D.Raid:End())
    local raid = D.Attendance:Raids()[1]
    local text, count = D.Backup:RaidLoot(raid)
    eq(count, 2, "only this raid's items")
    local lines = {}
    for line in text:gmatch("[^\n]+") do lines[#lines + 1] = line end
    eq(lines[1], "player,date,time,id,item,itemID,itemString,response,votes,class,instance,boss,difficultyID,"
        .. "mapID,groupSize,gear1,gear2,responseID,isAwardReason,subType,equipLoc,note,owner", "header")
    for n = 2, #lines do
        local f = fields(lines[n])
        eq(#f, 23, "23 fields on line " .. n)
        assert(#f[1] > 1, "player")
        assert(f[2]:match("^%d%d?/%d%d?/%d%d?$"), "date dd/mm/yy: " .. f[2])
        assert(f[3]:match("^%d%d?:%d%d?:%d%d?$"), "time hh:mm:ss")
        assert(f[4]:match("^%d+%-%d+$"), "id")
        assert(f[6]:match("^%d+$"), "itemID")
        assert(f[7]:match("^item:[%d:]+$"), "itemString")
        assert(f[10] == "" or f[10]:match("^%u+$"), "class")
        assert(f[18]:match("[%w]+"), "responseID")
        eq(f[19], "false")
        eq(f[12], "Loot Lord", "boss")
    end
    local first = fields(lines[2])
    eq(first[1], "Thorn Wick")
    eq(first[6], "1001")
    eq(first[8], "Main Spec")
    eq(first[18], "1")
    eq(first[22], "Main Spec, with a comma", "a note with a comma survives quoting")
    eq(first[10], "WARRIOR", "the winner's class is filled in")
    eq(fields(lines[3])[8], "Cosmetic")
    assert(early)
    D.ExportWindow:ShowText(text, "test")
    D.MainWindow:Show("Attendance")
end)

print(string.format("\n%d tests passed.", passed))
