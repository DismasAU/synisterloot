-- Addon messaging: framing, chunking, a throttled send queue and dispatch.
--
-- A message is "COMMAND~field~field...". Frames on the wire are either
--   S<message>                      a whole message, or
--   M<id:3><seq:2><total:2><part>   one piece of a longer message.
local _, SL = ...
local C = SL:NewModule("Comms")

local FRAME_BODY = 240
local MAX_CHUNKS = 99
local BUCKET_MAX = 8        -- burst allowance
local BUCKET_RATE = 0.9     -- frames regained per second
local PARTIAL_TTL = 90

local handlers = {}
local high, low = {}, {}
local tokens, lastFill = BUCKET_MAX, 0
local pausedUntil = 0
local counter = 0
local partials = {}

C.stats = { sent = 0, received = 0, dropped = 0, retried = 0 }

-- Commands that carry guild data. Only the guild channel can deliver them, so nobody
-- outside the guild can reach them by whisper or through a shared raid.
local GUILD_ONLY = {}

function C:Register(command, fn, guildOnly)
    handlers[command] = fn
    GUILD_ONLY[command] = guildOnly and true or nil
end

local function dispatch(body, rawSender, channel)
    local fields = SL.Split(body, "~")
    local command = table.remove(fields, 1)
    local handler = handlers[command]
    if not handler then return end
    if GUILD_ONLY[command] and channel ~= "GUILD" then
        C.stats.dropped = C.stats.dropped + 1
        SL.Debug("ignored", command, "from", rawSender, "on", channel)
        return
    end
    C.stats.received = C.stats.received + 1
    local ok, err = pcall(handler, fields, SL.Resolve(rawSender), rawSender, channel)
    if not ok then SL.ReportError(err) end
end

local function frames(body)
    if #body <= FRAME_BODY + 6 then return { "S" .. body } end
    local total = math.ceil(#body / FRAME_BODY)
    if total > MAX_CHUNKS then return nil end
    counter = (counter + 1) % 1000
    local out = {}
    for i = 1, total do
        out[i] = string.format("M%03d%02d%02d", counter, i, total)
            .. body:sub((i - 1) * FRAME_BODY + 1, i * FRAME_BODY)
    end
    return out
end

-- channel: "GROUP" (raid or party, looped back locally when solo), "GUILD" or "WHISPER".
function C:Send(channel, target, command, ...)
    local parts = { command }
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        parts[#parts + 1] = v == nil and "" or tostring(v)
    end
    local body = table.concat(parts, "~")

    local loopback = false
    if channel == "GROUP" then
        channel = SL.Group:Channel()
        loopback = channel == nil
    elseif channel == "WHISPER" then
        loopback = target == nil or SL.Resolve(target) == SL.me
    elseif channel == "GUILD" then
        if not (IsInGuild and IsInGuild()) then return false end
    end
    if loopback then
        SL.After(0, function() dispatch(body, SL.me, "LOOPBACK") end)
        return true
    end

    local list = frames(body)
    if not list then
        SL.Debug("message too large to send:", command)
        return false
    end
    local queue = channel == "GUILD" and low or high
    for _, text in ipairs(list) do
        queue[#queue + 1] = {
            text = text, channel = channel, attempts = 0,
            target = channel == "WHISPER" and SL.StripRealm(target) or nil,
        }
    end
    return true
end

local function succeeded(result)
    if result == nil or result == true or result == 0 then return true end
    local R = Enum and Enum.SendAddonMessageResult
    return R ~= nil and result == R.Success
end

local function pump()
    local now = GetTime()
    tokens = math.min(BUCKET_MAX, tokens + (now - lastFill) * BUCKET_RATE)
    lastFill = now
    if now < pausedUntil then return end
    while tokens >= 1 do
        local queue = high[1] and high or low
        local frame = queue[1]
        if not frame then return end
        local ok, result = pcall(C_ChatInfo.SendAddonMessage, SL.PREFIX, frame.text, frame.channel, frame.target)
        if ok and succeeded(result) then
            table.remove(queue, 1)
            tokens = tokens - 1
            C.stats.sent = C.stats.sent + 1
        else
            -- Throttled, or addon messages are locked (for example during an encounter).
            frame.attempts = frame.attempts + 1
            C.stats.retried = C.stats.retried + 1
            if not ok or frame.attempts > 120 then
                table.remove(queue, 1)
                C.stats.dropped = C.stats.dropped + 1
                SL.Debug("dropped a message on", frame.channel, tostring(result))
            end
            pausedUntil = now + 1.5
            return
        end
    end
end

function C:Pending() return #high + #low end

local function onMessage(prefix, text, channel, sender)
    if SL.IsSecret(prefix, text, channel, sender) then return end
    if prefix ~= SL.PREFIX or type(text) ~= "string" or type(sender) ~= "string" then return end
    local kind = text:sub(1, 1)
    if kind == "S" then
        dispatch(text:sub(2), sender, channel)
        return
    end
    if kind ~= "M" or #text < 8 then return end
    local id, seq, total = text:sub(2, 4), tonumber(text:sub(5, 6)), tonumber(text:sub(7, 8))
    if not seq or not total or seq < 1 or total < 2 or seq > total or total > MAX_CHUNKS then return end
    local key = sender .. "\31" .. channel .. "\31" .. id
    local now = GetTime()
    local buffer = partials[key]
    if seq == 1 or not buffer or buffer.total ~= total then
        if seq ~= 1 then return end
        buffer = { total = total, parts = {}, have = 0, at = now }
        partials[key] = buffer
    end
    if buffer.parts[seq] then return end
    buffer.parts[seq] = text:sub(9)
    buffer.have = buffer.have + 1
    buffer.at = now
    if buffer.have == total then
        partials[key] = nil
        dispatch(table.concat(buffer.parts), sender, channel)
    end
end

local function sweep()
    local now = GetTime()
    for key, buffer in pairs(partials) do
        if now - buffer.at > PARTIAL_TTL then partials[key] = nil end
    end
end

function C:OnInit()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, SL.PREFIX)
    end
    SL:On("CHAT_MSG_ADDON", onMessage)
    lastFill = GetTime()
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(0.1, pump)
        C_Timer.NewTicker(30, sweep)
    end
end

-- Exposed for the test harness.
C._pump = pump
C._onMessage = onMessage
