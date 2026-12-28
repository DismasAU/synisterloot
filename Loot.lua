-- Loot window tracking, the Master Looter's item queue, and handing items out.
local _, SL = ...
local L = SL:NewModule("Loot")

L.queue = {}     -- { itemID, link, source = "loot"|"manual", status = "queued"|"bidding"|"awarded"|"skipped", winner }
L.open = false

local pending    -- { slot, callback } while waiting for the game to confirm a transfer
local asking = false
local SESSION_TTL = 12 * 3600

----------------------------------------------------------------------
-- Raid session: when an officer becomes master looter they are asked whether to use
-- Synister Loot for this raid. The answer is kept per character, so a /reload does not
-- ask again; leaving the group or handing loot to someone else clears it.
----------------------------------------------------------------------
local function sessions()
    local root = SL.DB and SL.DB.root
    if not root then return nil end
    root.lootSession = root.lootSession or {}
    return root.lootSession
end

-- true (use it), false (not this raid) or nil (not asked yet).
function L:SessionAnswer()
    local list = sessions()
    local entry = list and SL.me and list[SL.me]
    if not entry then return nil end
    if time() - (entry.at or 0) > SESSION_TTL then
        list[SL.me] = nil
        return nil
    end
    return entry.on
end

function L:SetSession(on)
    local list = sessions()
    if not list or not SL.me then return end
    if on == nil then
        list[SL.me] = nil
    else
        list[SL.me] = { on = on and true or false, at = time() }
    end
    SL:Fire("SESSION")
    if on and self.open then self:Scan() end
end

function L:IsMasterLooter()
    if not IsInGroup() then return false end
    local master, looter = SL.Group:MasterLooter()
    return (master and looter == SL.me) and true or false
end

-- Loot is tracked for the master looter once they have said yes for this raid (or
-- always, if the guild turned the question off), and for anyone in test mode.
function L:ShouldTrack()
    if SL.settings.testMode then return true end
    if not self:IsMasterLooter() then return false end
    if not SL.settings.sessionPrompt then return true end
    return self:SessionAnswer() == true
end

-- Who gets a way into the Master Looter window: officers, and whoever is handing out
-- loot right now (the group's master looter, or anyone in test mode).
function L:CanMaster()
    return SL.Guild:CanWrite() or SL.settings.testMode and true or self:IsMasterLooter()
end

function L:CheckSession()
    if asking or not SL.settings.sessionPrompt or not self:IsMasterLooter() then return end
    if self:SessionAnswer() ~= nil then return end
    if not SL.Guild:CanWrite() then
        if not self.warned then
            self.warned = true
            SL.Print("You are the Master Looter, but only officers can run Synister Loot bidding.")
        end
        return
    end
    asking = true
    SL.Confirm("You are the Master Looter.\n\nUse Synister Loot EPGP for this raid?\n\n"
        .. "Yes opens the Master Looter window with the items each time you loot a boss.",
        function()
            asking = false
            L:SetSession(true)
            SL.Print("Synister Loot is on for this raid. Boss loot opens the Master Looter window. /sl session off to stop.")
        end,
        function()
            asking = false
            L:SetSession(false)
            SL.Print("Synister Loot is off for this raid. /sl session on to use it after all.")
        end)
end

local function groupChanged()
    if not IsInGroup() then
        if L:SessionAnswer() ~= nil then L:SetSession(nil) end
        L.warned = nil
        return
    end
    local master, looter = SL.Group:MasterLooter()
    if master and looter and looter ~= SL.me and L:SessionAnswer() ~= nil then L:SetSession(nil) end
    L:CheckSession()
end

local function slotItem(slot)
    local link = GetLootSlotLink(slot)
    if SL.IsSecret(link) or type(link) ~= "string" then return nil end
    local itemID = SL.Items.ParseID(link)
    if not itemID then return nil end
    local _, _, _, _, quality = GetLootSlotInfo(slot)
    if SL.IsSecret(quality) or type(quality) ~= "number" then quality = 0 end
    return itemID, link, quality
end

function L:Scan()
    if not self:ShouldTrack() then return end
    -- Items already in progress keep their entry; everything still waiting is re-read.
    local busy = {}
    for i = #self.queue, 1, -1 do
        local entry = self.queue[i]
        if entry.source == "loot" then
            if entry.status == "queued" then
                table.remove(self.queue, i)
            elseif entry.status == "bidding" then
                busy[entry.itemID] = (busy[entry.itemID] or 0) + 1
            end
        end
    end
    local added = 0
    for slot = 1, GetNumLootItems() or 0 do
        local itemID, link, quality = slotItem(slot)
        if itemID and quality >= (SL.settings.minQuality or 4) then
            if (busy[itemID] or 0) > 0 then
                busy[itemID] = busy[itemID] - 1
            else
                self.queue[#self.queue + 1] = { itemID = itemID, link = link, source = "loot", status = "queued" }
                added = added + 1
            end
        end
    end
    SL:Fire("QUEUE")
    if added > 0 then SL:Fire("QUEUE_NEW") end
end

function L:Add(itemID, link)
    local info = SL.Items.Info(itemID)
    local entry = { itemID = itemID, link = link or info.link, source = "manual", status = "queued" }
    self.queue[#self.queue + 1] = entry
    SL:Fire("QUEUE")
    return entry
end

function L:Remove(entry)
    for i, other in ipairs(self.queue) do
        if other == entry then
            table.remove(self.queue, i)
            break
        end
    end
    SL:Fire("QUEUE")
end

function L:Clear()
    for i = #self.queue, 1, -1 do
        if self.queue[i].status ~= "bidding" then table.remove(self.queue, i) end
    end
    SL:Fire("QUEUE")
end

local function findSlot(itemID)
    for slot = 1, GetNumLootItems() or 0 do
        if slotItem(slot) == itemID then return slot end
    end
    return nil
end

local function findCandidate(slot, winner)
    if not GetMasterLootCandidate then return nil end
    local names = {}
    for index = 1, 40 do
        local ok, name, second = pcall(GetMasterLootCandidate, slot, index)
        if ok and not SL.IsSecret(name, second) and type(name) == "string" and name ~= "" then
            local full = SL.JoinName(name, second)
            if full == winner then return index end
            names[full] = index
        end
    end
    local match = SL.MatchName(winner, names)
    return match and names[match] or nil
end

-- Tries to hand the item to `winner` through the master loot list.
--   callback(true)            the game confirmed the transfer
--   callback("manual", why)   it cannot be master looted from here (trade it by hand)
--   callback(false, why)      a transfer was attempted but not confirmed
function L:Give(entry, winner, callback)
    if pending then return callback(false, "Another loot transfer is still in progress.") end
    if not self.open then return callback("manual", "The loot window is not open.") end
    local slot = findSlot(entry.itemID)
    if not slot then return callback("manual", "That item is not in the open loot window.") end
    local master = SL.Group:MasterLooter()
    if not master or not GiveMasterLoot then
        return callback("manual", "Master loot is not active.")
    end
    local index = findCandidate(slot, winner)
    if not index then
        return callback(false, winner .. " is not on the master loot list for this item.")
    end
    local this = { slot = slot, callback = callback }
    pending = this
    local ok, err = pcall(GiveMasterLoot, slot, index)
    if not ok then
        pending = nil
        return callback(false, "The game refused the transfer: " .. tostring(err))
    end
    SL.After(5, function()
        if pending == this then
            pending = nil
            callback(false, "The game did not confirm the loot transfer.")
        end
    end)
end

function L:OnLogin()
    local function opened()
        L.open = true
        if L:IsMasterLooter() and L:SessionAnswer() == nil then L:CheckSession() end
        L:Scan()
    end
    SL:Listen("GROUP", groupChanged)
    -- Give the guild roster a moment at login, so officers are recognised before asking.
    SL.After(3, groupChanged)
    SL:On("LOOT_OPENED", opened)
    SL:On("LOOT_READY", opened)
    SL:On("LOOT_CLOSED", function()
        L.open = false
        SL:Fire("QUEUE")
    end)
    SL:On("LOOT_SLOT_CLEARED", function(slot)
        if pending and pending.slot == slot then
            local done = pending
            pending = nil
            done.callback(true)
        end
    end)
    SL:On("ENCOUNTER_END", function(_, name, _, _, success)
        if SL.IsSecret(name, success) then return end
        if not (success == 1 or success == true) then return end
        -- A raid being tracked pays out by itself; otherwise the Master Looter is asked.
        if SL.Raid:Active() then
            SL.Raid:BossKilled(name)
            return
        end
        if not IsInRaid() then return end
        if not SL.settings.bossPrompt or not SL.Guild:CanWrite() then return end
        -- The master looter said no to Synister Loot for this raid: stay quiet.
        if SL.settings.sessionPrompt and L:IsMasterLooter() and L:SessionAnswer() == false then return end
        if not SL.Group:IsLootAuthority(SL.me) then return end
        local amount = SL.settings.epBoss or 0
        if amount <= 0 then return end
        local label = type(name) == "string" and name or "Boss"
        SL.Confirm(string.format("%s defeated. Award %d EP to the %d raid members?", label, amount, #SL.Group:Names()),
            function()
                SL.epgp:AwardEP(SL.Group:Names(), amount, "Boss kill: " .. label, SL.me)
                SL.Print(string.format("Awarded %d EP to the raid for %s.", amount, label))
            end)
    end)
end
