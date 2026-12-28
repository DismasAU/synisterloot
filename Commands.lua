-- Slash commands: /sl and /synisterloot
local _, SL = ...

local SETTINGS = {
    baseGP = "number", msMult = "number", osMult = "number", bidDuration = "number",
    closeEarly = "boolean", minQuality = "number", officerRank = "number", decayPercent = "number",
    decayGP = "boolean", announce = "boolean", strictEligibility = "boolean", bossPrompt = "boolean",
    testMode = "boolean", bisPhase = "phase", epAttendance = "number", epBoss = "number",
    epWipe = "number", epStandby = "number", standbyPercent = "number", standbyWhisper = "boolean", epgpWhisper = "boolean", sessionPrompt = "boolean", cpRaid = "number", cpMinBid = "number", cpIncrement = "number",
}

local HELP = {
    "/sl - open standings",
    "/sl ml - open the Master Looter window",
    "/sl version - check which Synister Loot version everyone in your group runs",
    "/sl session on|off - use Synister Loot for this raid (Master Looter)",
    "/sl add [item link or ID] - add an item to the loot queue",
    "/sl raid start | end - track a raid: boss kills award EP automatically",
    "/sl link <alt> > <main> - an alt shares its main's points   /sl unlink <alt>   /sl alts",
    "/sl wipe keep||all - guild master: delete all History records for the guild, keeping or zeroing standings",
    "/sl export - standings, loot history or a full backup as text to copy; officers can restore one",
    "/sl standby [name | clear] - list the standby list, or add or remove someone",
    "/sl bis - open the BiS Manager   /sl bis find [item] - list BiS matches",
    "/sl ep <amount> <reason> - award EP to your group (officers)",
    "/sl cp <amount> <reason> - award Cosmetic Points to your group (officers)",
    "/sl adjust <name> <ep> <gp> <cp> <reason> - adjust one character (officers)",
    "/sl decay - apply decay (officers)",
    "/sl set [name value] - show or change a setting",
    "/sl price [SLOT value] - show or change slot GP prices   /sl itemgp <item> <value>",
    "/sl test - toggle test mode   /sl sync - sync now   /sl diag - client diagnostics",
    "/sl minimap - show or hide the minimap button",
    "/sl resetwindows - move the windows back to their default positions",
    "/sl fonts - switch between the Synister Loot fonts and the game's own font",
}

local function officer()
    if SL.Guild:CanWrite() then return true end
    SL.Print("Only officers can do that (guild rank index " .. tostring(SL.settings.officerRank)
        .. " or lower, where 0 is the guild master). /sl diag shows your rank.")
    return false
end

local function parseBool(v)
    v = tostring(v):lower()
    if v == "on" or v == "true" or v == "1" or v == "yes" then return true end
    if v == "off" or v == "false" or v == "0" or v == "no" then return false end
    return nil
end

local function showSettings()
    local keys = {}
    for key in pairs(SETTINGS) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do SL.Print(key .. " = " .. tostring(SL.settings[key])) end
    SL.Print("Change one with: /sl set <name> <value>")
end

local function set(key, value)
    local kind
    for name, k in pairs(SETTINGS) do
        if name:lower() == tostring(key):lower() then key, kind = name, k end
    end
    if not kind then return SL.Print("Unknown setting. Type /sl set to list them.") end
    local parsed
    if kind == "number" then
        parsed = tonumber(value)
        if not parsed or parsed < 0 then return SL.Print(key .. " needs a number.") end
    elseif kind == "boolean" then
        parsed = parseBool(value)
        if parsed == nil then return SL.Print(key .. " needs on or off.") end
    else
        parsed = tonumber(value) or false -- bisPhase: a number, or anything else for "all phases"
    end
    if SL.Config.RULES[key] then
        local ok, err = SL.Config:Set(key, parsed)
        if not ok then return SL.Print(err) end
    else
        SL.settings[key] = parsed -- testMode and bisPhase belong to this computer only
        SL:Fire("STANDINGS")
    end
    SL.Print(key .. " = " .. tostring(parsed))
end

local function diag()
    local master, looter = SL.Group:MasterLooter()
    local guildName, _, rankIndex = nil, nil, nil
    if GetGuildInfo then guildName, _, rankIndex = GetGuildInfo("player") end
    local roster = 0
    for _ in pairs(SL.Guild.ranks) do roster = roster + 1 end
    local n1, n2 = UnitName("player")
    SL.Print("version " .. SL.version .. ", interface " .. tostring(select(4, GetBuildInfo())) .. ", Forever: " .. tostring(SL.isForever))
    SL.Print("me: " .. tostring(SL.me) .. "  (UnitName: " .. tostring(n1) .. " / " .. tostring(n2) .. "), class " .. tostring(SL.myClass))
    SL.Print("guild: " .. tostring(guildName) .. ", my rank index: " .. tostring(rankIndex) .. ", database: " .. tostring(SL.guildKey))
    SL.Print("guild roster: " .. roster .. " members read via " .. SL.Guild.source .. ", officer: " .. tostring(SL.Guild:CanWrite()))
    SL.Print("group: " .. #SL.Group:Names() .. " members, channel " .. tostring(SL.Group:Channel())
        .. ", master loot: " .. tostring(master) .. ", looter: " .. tostring(looter)
        .. ", loot authority: " .. tostring(SL.Group:IsLootAuthority(SL.me)))
    SL.Print("API: SendAddonMessage " .. tostring(C_ChatInfo and C_ChatInfo.SendAddonMessage ~= nil)
        .. ", GiveMasterLoot " .. tostring(GiveMasterLoot ~= nil)
        .. ", GetMasterLootCandidate " .. tostring(GetMasterLootCandidate ~= nil)
        .. ", C_TooltipInfo " .. tostring(C_TooltipInfo ~= nil)
        .. ", tooltip hook " .. tostring(SL.BiSPanel.tooltipHooked))
    local s = SL.Comms.stats
    SL.Print(string.format("comms: sent %d, received %d, retried %d, dropped %d, queued %d; ledger %d entries, %d conflicts",
        s.sent, s.received, s.retried, s.dropped, SL.Comms:Pending(), SL.epgp:Count(), SL.Sync.conflicts))
end

local function handle(msg)
    msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S+)%s*(.*)$")
    cmd = cmd and cmd:lower() or ""

    if cmd == "" or cmd == "standings" then
        SL.MainWindow:Show("Standings")
    elseif cmd == "history" then
        SL.MainWindow:Show("History")
    elseif cmd == "officer" then
        SL.MainWindow:Show("Raid")
    elseif cmd == "help" then
        for _, line in ipairs(HELP) do SL.Print(line) end
    elseif cmd == "version" or cmd == "versions" then
        local _, message = SL.Version:Check()
        SL.Print(message)
    elseif cmd == "session" then
        local arg = rest:lower():match("^%s*(%S*)")
        if arg == "on" or arg == "off" then
            if not SL.Loot:IsMasterLooter() and not SL.settings.testMode then
                return SL.Print("Only the Master Looter has a raid session to turn on or off.")
            end
            SL.Loot:SetSession(arg == "on")
            SL.Print(arg == "on" and "Synister Loot is on for this raid: boss loot opens the Master Looter window."
                or "Synister Loot is off for this raid.")
        else
            local answer = SL.Loot:SessionAnswer()
            SL.Print("Synister Loot this raid: " .. (answer == true and "on" or answer == false and "off" or "not asked yet")
                .. ". Usage: /sl session on|off")
        end
    elseif cmd == "ml" or cmd == "loot" then
        SL.MasterWindow:Show()
    elseif cmd == "add" then
        local itemID = SL.Items.ParseID(rest)
        if not itemID then return SL.Print("Usage: /sl add [item link or item ID]") end
        local link = rest:match("(|c.-|h|r)")
        SL.Loot:Add(itemID, link)
        SL.MasterWindow:Show()
    elseif cmd == "raid" then
        local ok, err
        if rest == "start" then
            ok, err = SL.Raid:Start()
        elseif rest == "end" or rest == "stop" then
            ok, err = SL.Raid:End()
        else
            local r = SL.Raid:Active()
            return SL.Print(r and string.format("Tracking a raid: %d boss kill(s), %d EP awarded. /sl raid end to finish.",
                r.kills, r.ep) or "No raid is being tracked. /sl raid start to begin.")
        end
        if not ok then SL.Print(err) end
    elseif cmd == "wipe" then
        local mode = rest:lower():match("^%s*(%a*)")
        if mode ~= "keep" and mode ~= "all" then
            SL.Print("/sl wipe keep - delete all History records for the guild, keep current standings")
            SL.Print("/sl wipe all - delete all History records and reset everyone to zero")
            return
        end
        if not SL.Guild:IsMaster(SL.me) then return SL.Print("Only the guild master can wipe history.") end
        SL.Confirm(mode == "all"
            and "Delete every History record for the whole guild and reset everyone's EP, GP and CP to zero? This cannot be undone."
            or "Delete every History record for the whole guild? Current standings are kept. This cannot be undone.", function()
            local dropped, carried = SL.Sync:Wipe(mode == "keep")
            if not dropped then return SL.Print(carried) end
            SL.Print(("History wiped: %d record(s) removed, %d standing(s) carried over."):format(dropped, carried))
        end)
    elseif cmd == "export" or cmd == "backup" then
        SL.ExportWindow:Show()
    elseif cmd == "link" then
        local alt, main = rest:match("^(.-)%s*>%s*(.+)$")
        if not alt or alt == "" then return SL.Print("Usage: /sl link <alt name> > <main name>") end
        local _, message = SL.Alts:Link(alt, main)
        SL.Print(message)
    elseif cmd == "unlink" then
        local _, message = SL.Alts:Unlink(rest)
        SL.Print(message)
    elseif cmd == "alts" then
        local list = SL.Alts:List()
        if #list == 0 then SL.Print("No alts are linked. /sl link <alt name> > <main name>") end
        for _, link in ipairs(list) do SL.Print(link.alt .. " > " .. link.main) end
    elseif cmd == "standby" then
        if rest == "" then
            local list = SL.Raid:Standby()
            return SL.Print(#list > 0 and ("Standby: " .. table.concat(list, ", "))
                or "Nobody is on standby. /sl standby <name> adds or removes someone.")
        end
        local _, message
        if rest == "clear" then _, message = SL.Raid:ClearStandby() else _, message = SL.Raid:ToggleStandby(rest) end
        SL.Print(message)
    elseif cmd == "bis" then
        local query = rest:match("^find%s+(.+)$")
        if query then
            local lines = SL.BiSPanel.Lines(SL.Items.ParseID(query) or query)
            if #lines == 0 then SL.Print("No imported BiS list contains that item.") end
            for _, line in ipairs(lines) do SL.Print(line) end
        else
            SL.MainWindow:Show("BiS")
        end
    elseif cmd == "ep" or cmd == "cp" then
        if not officer() then return end
        local amount, reason = rest:match("^(%-?%d+)%s*(.*)$")
        amount = tonumber(amount)
        if not amount or amount == 0 then return SL.Print("Usage: /sl " .. cmd .. " <amount> <reason>") end
        reason = reason ~= "" and reason or "Manual award"
        local names = SL.Group:Names()
        if cmd == "ep" then
            SL.epgp:AwardEP(names, amount, reason, SL.me)
        else
            SL.epgp:AwardCP(names, amount, reason, SL.me)
        end
        SL.Print(string.format("%+d %s to %d group member(s): %s", amount, cmd:upper(), #names, reason))
    elseif cmd == "adjust" then
        if not officer() then return end
        -- The name may contain a space, so the three numbers anchor the parse.
        local name, ep, gp, cp, reason = rest:match("^(.-)%s+(%-?%d+)%s+(%-?%d+)%s+(%-?%d+)%s*(.*)$")
        name = SL.CleanName(name)
        if not name then return SL.Print("Usage: /sl adjust <name> <ep> <gp> <cp> <reason>") end
        name = SL.MatchName(name, SL.db.members) or SL.MatchName(name, SL.Group.members)
            or SL.MatchName(name, SL.Guild.ranks) or name
        local ok, err = SL.epgp:Adjust(name, tonumber(ep), tonumber(gp), tonumber(cp),
            reason ~= "" and reason or "Manual adjustment", SL.me)
        SL.Print(ok and ("Adjusted " .. name .. ".") or err)
    elseif cmd == "decay" then
        if not officer() then return end
        SL.Confirm(string.format("Apply %d%% decay now?", SL.settings.decayPercent or 0), function()
            local ok, err = SL.epgp:Decay(SL.me)
            SL.Print(ok and "Decay applied." or err)
        end)
    elseif cmd == "set" then
        local key, value = rest:match("^(%S+)%s+(.+)$")
        if key then set(key, value) else showSettings() end
    elseif cmd == "price" then
        local slot, value = rest:match("^(%S+)%s+(%d+)$")
        if slot then
            if not officer() then return end
            slot = slot:upper()
            if not slot:find("^INVTYPE_") then slot = "INVTYPE_" .. slot end
            if not SL.Items.SLOT_PRICES[slot] then return SL.Print("Unknown slot. Type /sl price to list them.") end
            local ok, err = SL.Config:Set("p:" .. slot, tonumber(value))
            if not ok then return SL.Print(err) end
            SL.Print(slot .. " = " .. value .. " GP")
        else
            for _, key in ipairs(SL.Items.SLOT_ORDER) do
                SL.Print(key:gsub("INVTYPE_", "") .. " = " .. SL.Items.Price(key, nil, SL.settings) .. " GP")
            end
        end
    elseif cmd == "itemgp" then
        if not officer() then return end
        local itemID = SL.Items.ParseID(rest) or tonumber(rest:match("^(%d+)%s"))
        local value = tonumber(rest:match("(%d+)%s*$"))
        if not itemID or not value or not rest:find("%s") then return SL.Print("Usage: /sl itemgp [item link or ID] <value>") end
        local ok, err = SL.Config:Set("i:" .. itemID, value)
        if not ok then return SL.Print(err) end
        SL.Print(SL.Items.Info(itemID).display .. " = " .. value .. " GP")
    elseif cmd == "test" then
        SL.settings.testMode = not SL.settings.testMode
        SL.Print("Test mode " .. (SL.settings.testMode and "on: loot is queued and bidding works without a master-loot raid. Awards change real points." or "off."))
    elseif cmd == "sync" then
        SL.Guild:Request()
        SL.Sync:Hello(true)
        SL.Print("Sync requested.")
    elseif cmd == "rebuild" then
        SL.epgp:Rebuild()
        SL:Fire("STANDINGS")
        SL.Print("Balances recalculated from the ledger.")
    elseif cmd == "debug" then
        SL.debug = not SL.debug
        SL.Print("Debug output " .. (SL.debug and "on." or "off."))
    elseif cmd == "diag" then
        diag()
    elseif cmd == "fonts" then
        SynisterLootDB.plainFonts = (not SynisterLootDB.plainFonts) or nil
        SL.Print((SynisterLootDB.plainFonts and "Using the game's own font." or "Using the Synister Loot fonts.")
            .. " Type /reload to apply.")
    elseif cmd == "minimap" then
        SL.Print(SL.MinimapButton:Toggle() and "Minimap button shown." or "Minimap button hidden. /sl minimap brings it back.")
    elseif cmd == "resetwindows" then
        SL.MinimapButton:Reset()
        SL.W.ResetWindows()
        SL.Print("Windows moved back to their default positions.")
    else
        SL.Print("Unknown command. Type /sl help.")
    end
end

SLASH_SYNISTERLOOT1 = "/sl"
SLASH_SYNISTERLOOT2 = "/synisterloot"
-- Never assign SlashCmdList itself: replacing the game's table taints every slash
-- command typed in chat. Adding our own entry to it is safe.
SlashCmdList["SYNISTERLOOT"] = function(msg)
    if not SL.ready then return SL.Print("Still loading.") end
    handle(msg)
end
SL.HandleCommand = handle

SL:On("PLAYER_LOGIN", function()
    SL.After(4, function()
        SL.Print("v" .. SL.version .. " loaded. /sl for standings, /sl help for commands.")
    end)
end)
