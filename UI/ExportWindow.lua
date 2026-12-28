-- Export and backup window: a text box to copy from or paste into, and the buttons that fill it.
local _, SL = ...
local W = SL.W
local C = W.C
local Export = SL:NewModule("ExportWindow")

local frame

local function build()
    local f = W.Window("SynisterLootExportWindow", "Export and backup", 640, 520, true, { "CENTER", "CENTER", 0, 20 },
        "HIGH")
    frame = f
    local top = -W.HEADER - 14
    W.Para(f, "Addons cannot save files, so exports are text. Press a button, then click in the box, Ctrl+A to "
        .. "select all and Ctrl+C to copy. Paste it into a spreadsheet or a text file.", 16, top, 608, "muted")

    local input = W.TextArea(f, 608, 300, 16, top - 86)
    if input.SetMaxLetters then input:SetMaxLetters(0) end
    input:SetScript("OnTextChanged", function(self) if self.fit then self.fit() end end)
    f.input = input

    f.status = W.Para(f, "", 16, top - 430, 608, "muted")
    local function say(text, bad)
        f.status:SetText(text or "")
        W.Colour(f.status, bad and C.orange or C.gold)
    end

    local function show(text, note)
        input:SetText(text)
        if input.SetCursorPosition then input:SetCursorPosition(0) end
        input:SetFocus()
        if input.HighlightText then input:HighlightText() end
        say(note)
    end

    W.Button(f, "Standings", 92, 16, top - 46, function()
        local text, count = SL.Backup:Standings()
        show(text, count .. " character(s), as CSV. Ctrl+C to copy.")
    end)
    W.Button(f, "Loot history", 96, 114, top - 46, function()
        local text, count = SL.Backup:Loot()
        show(text, count .. " award(s), as CSV. Ctrl+C to copy.")
    end)
    W.Button(f, "Attendance", 96, 216, top - 46, function()
        local text, count = SL.Backup:Attendance()
        show(text, count .. " line(s), one per person per raid, as CSV. Ctrl+C to copy.")
    end)
    W.Button(f, "All changes", 96, 318, top - 46, function()
        local text, count = SL.Backup:History()
        show(text, count .. " line(s), as CSV, oldest first. Ctrl+C to copy.")
    end)
    W.Button(f, "Full backup", 110, 420, top - 46, function()
        local text, count = SL.Backup:Full()
        show(text, count .. " point record(s) plus rules, prices, alt links and BiS lists. Ctrl+C to copy, "
            .. "and keep it in a text file.")
    end, "primary")
    W.Button(f, "Clear", 60, 564, top - 46, function()
        input:SetText("")
        say("")
    end, "ghost")

    f.restore = W.Button(f, "Restore from pasted backup", 220, 16, top - 396, function()
        local text = input:GetText() or ""
        if not text:find("^%s*SLBACKUP") then return say("Paste a full backup into the box first.", true) end
        SL.Confirm("Merge this backup into your data and share it with the guild? Nothing is deleted.", function()
            local ok, message = SL.Backup:Restore(text)
            say(message, not ok)
        end)
    end)
    f.restoreNote = W.Label(f, "", 248, top - 403, 376, "muted")
    f.say = say
end

-- Opens the window with ready-made text, such as one raid's loot.
function Export:ShowText(text, note)
    self:Show()
    frame.input:SetText(text)
    if frame.input.SetCursorPosition then frame.input:SetCursorPosition(0) end
    frame.input:SetFocus()
    if frame.input.HighlightText then frame.input:HighlightText() end
    frame.say(note)
end

function Export:Show()
    if not frame then build() end
    frame.restoreNote:SetText("Officers: paste a backup above, then restore.")
    if SL.Guild:CanWrite() then
        frame.restore:Show()
        frame.restoreNote:Show()
    else
        frame.restore:Hide()
        frame.restoreNote:Hide()
    end
    frame:Show()
    frame:Raise()
end
