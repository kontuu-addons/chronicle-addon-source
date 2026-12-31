-- Chronicle / Reminder: "Previously in <zone>" when you return to a zone after a while away.
-- Offers the narrator's recaps of the last quests you finished there. Nothing plays unless you click Listen.
local _, ns = ...
local L = ns.L
local R = {}
ns.Reminder = R

-- seconds away before a zone counts as "returning": a day (it was half an hour, and the note came after every trip to
-- town or a dungeon; the user: "Noone forgets that quick")
local AWAY = 24 * 60 * 60
local SHOW_FOR = 25    -- seconds the toast stays up (longer while the mouse is over it)
local toast

-- Each kind of note by its box in the options (Options.lua), the one its "Don't show these" unticks
local OPTION = {
    zoneRecap = "\"Previously in...\" reminders", zoneIntro = "Welcome to new zones",
    flightStory = "The story on flights", bestiary = "Bestiary", campfire = "By the fire",
    levelMilestones = "Level milestones", shareNudge = "Remind me to share new quests",
    -- a dungeon's notes have their own box: under "Previously in...", turning that off hid them too, so nothing was
    -- said after a dungeon's last boss (the user, 2026-11-07: "it doesnt talk about the boss after i kille them")
    dungeonStory = "Dungeon stories",
}

-- notes whose lines play by themselves when their box is ticked, waiting their turn like Listen (which then doesn't
-- play them twice): a Bestiary entry once the fight is over (navible on CurseForge: "instead of needing to click
-- listen"; Donkeyman), and the other notes with a Listen: each note's box -> its "...by themselves" box. The first
-- shows the note, the second plays its lines, each without the other (Donkeyman: the voice without the note)
local AUTO = { bestiary = "bestiaryAuto", zoneIntro = "zoneIntroAuto", flightStory = "flightStoryAuto",
    campfire = "campfireAuto", levelMilestones = "levelMilestonesAuto", zoneRecap = "zoneRecapAuto",
    dungeonStory = "dungeonStoryAuto" } -- (Core.lua's settingsOnce names them too)
-- those boxes by their name in the options, for the chat line of "Don't show these"
local AUTO_OPTION = {
    bestiary = "Play Bestiary entries by themselves", zoneIntro = "Play zone welcomes by themselves",
    flightStory = "Play the story on flights by itself", campfire = "Play tales by the fire by themselves",
    levelMilestones = "Play level milestones by themselves", zoneRecap = "Play \"Previously in...\" by itself",
    dungeonStory = "Play dungeon stories by themselves",
}
local quiet -- a note set up inside another one (a flight's welcome): the outer note's box decides

-- A note comes up when its box is ticked, and its lines play by themselves when its "...by themselves" box is: the two
-- apart (Donkeyman, 2026-12-02: the voice without "the listen/journal card", and "Don't show these" stopped the voice
-- too). With only the second ticked the lines play and no note comes up; with neither, the journal has them.
local function noteOn(kind)
    if kind == "dungeonStory" then return ns.settings.dungeonStory ~= false end -- its own box since 1.1.3: unset is on
    return ns.settings[kind] and true or false
end
local function linesOn(kind)
    return AUTO[kind] ~= nil and ns.settings[AUTO[kind]] and not ns.settings.journalOnly and true or false
end
-- anything to do for this kind of note, the note or its lines: what brings a note (a kill, a zone, a fire) asks first
function R.Wanted(kind) return noteOn(kind) or linesOn(kind) end

local function setting(key, value)
    if ns.Options and ns.Options.Set then ns.Options.Set(key, value) else ns.settings[key] = value end
end

-- "Don't show these" (the user, 2026-11-06: people click away the notes, "Previously in" and the bestiary's): that
-- kind of note is off, its lines too when they played by themselves (a note's two boxes are apart: "Voice only" is the
-- way to keep the lines), and the chat says where to tick it again. What the notes offered stays in the journal.
function R.TurnOff(kind)
    if not OPTION[kind] then return end
    local auto = AUTO[kind]
    local lines = auto ~= nil and ns.settings[auto]
    setting(kind, false)
    if lines then
        setting(auto, false)
        ns.pr((L["these notes are off now, and they don't play. To get them back, tick \"%s\" in /lore options, and \"%s\" to hear them by themselves."]):format(
            L[OPTION[kind]], L[AUTO_OPTION[kind]]))
    else
        ns.pr((L["these notes are off now. To get them back, tick \"%s\" in /lore options."]):format(L[OPTION[kind]]))
    end
end

-- "Voice only", on a note whose lines play by themselves (Donkeyman: "the listen/journal card still comes up"; the
-- user, 2026-12-02: "a hide button similar to dont show these ... with a tooltip that explains"): that kind of note no
-- longer comes up, and its lines go on playing by themselves
function R.VoiceOnly(kind)
    if not (OPTION[kind] and AUTO[kind]) then return end
    setting(kind, false)
    ns.pr((L["these notes won't come up now, but their lines still play by themselves. To get the notes back, tick \"%s\" in /lore options; to stop the lines as well, untick \"%s\"."]):format(
        L[OPTION[kind]], L[AUTO_OPTION[kind]]))
end

-- a link's tooltip: its name, and what clicking it does (text: worked out when the mouse comes, for the note's kind)
local function linkTip(b, title, text)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title)
        GameTooltip:AddLine(text(), 1, 0.82, 0, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- The links in a note's foot (the note is a strip taller while they show); t.kind says what they turn off.
local function footLink(t, text, least)
    local b = CreateFrame("Button", nil, t)
    b:SetNormalFontObject("GameFontDisableSmall")
    b:SetHighlightFontObject("GameFontHighlightSmall")
    b:SetText(text)
    local fs = b:GetFontString()
    b:SetSize(math.max(least, (fs and fs:GetStringWidth() or 0) + 6), 14)
    return b
end
function R.AddOffLink(t)
    local b = footLink(t, L["Don't show these"], 80)
    b:SetPoint("BOTTOMRIGHT", -10, 5)
    b:SetScript("OnClick", function() t:Hide(); R.TurnOff(t.kind) end)
    linkTip(b, L["Don't show these"], function()
        local box = L[OPTION[t.kind] or ""]
        if AUTO[t.kind] then
            return (L["No more of these notes, and they don't play. The journal still has them. To get them back, tick \"%s\" in /lore options."]):format(box)
        end
        return (L["No more of these notes. To get them back, tick \"%s\" in /lore options."]):format(box)
    end)
    t.off = b
    return b
end
-- "Voice only", left of "Don't show these": only on a note whose lines play by themselves (present)
local function addVoiceLink(t)
    local b = footLink(t, L["Voice only"], 50)
    b:SetPoint("RIGHT", t.off, "LEFT", -14, 0)
    b:SetScript("OnClick", function() t:Hide(); R.VoiceOnly(t.kind) end)
    linkTip(b, L["Voice only"], function()
        return (L["These notes stop coming up. Their lines still play by themselves, after anyone who is talking. To get the notes back, tick \"%s\" in /lore options."]):format(L[OPTION[t.kind] or ""])
    end)
    b:Hide()
    t.voice = b
end

-- A note's Listen and History wait their turn after whoever is talking and the lines already waiting; they used to cut
-- the line off and throw the waiting ones away (domino1919 on CurseForge: "it deletes the queue and plays"). With
-- nothing talking, or the voices paused, they play at once.
local function listen(keys)
    if not ns.Voice.IsPlaying() then return ns.Voice.PlayQueue(keys) end
    for _, k in ipairs(keys) do ns.Voice.Enqueue(k) end
end

-- A note whose box is unticked doesn't come up: its lines play by themselves if that box is ticked and they have a
-- voice (voiced: when the note would show its Listen), else nothing does. True then: the note is dealt with. A note set
-- up inside another one (quiet) goes by the outer note's box; one without a box always comes up.
local function alone(kind, keys, voiced)
    if quiet or not kind or not OPTION[kind] or noteOn(kind) then return false end
    if voiced and linesOn(kind) and keys and #keys > 0 then listen(keys) end
    return true
end

local function questZone(id, e)
    local q = ns.db.quests[id] or {}
    return q.zone or ns.LoreZone(id) or e.zone
end

-- Recap keys for the last few quests you finished in this zone, oldest first.
local function recentRecaps(zone, max)
    local keys, titles = {}, {}
    local j = ns.char.journal
    for i = #j, 1, -1 do
        local e = j[i]
        if questZone(e.id, e) == zone and ns.Voice.Get("sum:" .. e.id) then
            table.insert(keys, 1, "sum:" .. e.id)
            local q = ns.db.quests[e.id]
            table.insert(titles, 1, q and q.title or nil)
            if #keys >= max then break end
        end
    end
    return keys, titles
end

-- A note comes up where the last one was dragged: drag it anywhere, right-click puts it back at the top of the screen
-- (thanks alche). The share reminder (Share.lua) too: it always came up at the top, over Simpleton's dialogue, and
-- "couldnt seem to move it". Each note takes the spot as it shows, as another note may have been moved since.
local function place(t)
    local pos = ns.settings.reminderPos
    t:ClearAllPoints()
    if type(pos) == "table" and type(pos[1]) == "number" and type(pos[2]) == "number" then
        t:SetPoint("TOP", UIParent, "BOTTOMLEFT", pos[1], pos[2])
    else
        t:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end
end
function R.Movable(t)
    place(t)
    t:SetMovable(true); t:SetClampedToScreen(true); t:EnableMouse(true); t:RegisterForDrag("LeftButton")
    t:SetScript("OnDragStart", t.StartMoving)
    t:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local x, top = self:GetCenter(), self:GetTop()
        ns.settings.reminderPos = { x, top }
        place(self)
    end)
    t:SetScript("OnMouseUp", function(self, button)
        if button == "RightButton" then ns.settings.reminderPos = nil; place(self) end
    end)
    t:HookScript("OnShow", place)
end

local function getToast()
    if toast then toast.open = nil; toast.history:Hide(); return toast end
    local t = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    t:SetSize(340, 74)
    R.Movable(t)
    t:SetFrameStrata("MEDIUM")
    t:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    t:SetBackdropColor(0.06, 0.05, 0.04, 0.92)
    t:SetBackdropBorderColor(0.55, 0.45, 0.25, 1)
    ns.ForeverLook(t)
    t:EnableMouse(true)

    local icon = t:CreateTexture(nil, "ARTWORK")
    -- from the top, so a note with "Don't show these" grows only at its foot
    icon:SetSize(40, 40); icon:SetPoint("TOPLEFT", 10, -17)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
    t.title = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t.title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 0); t.title:SetPoint("RIGHT", -28, 0); t.title:SetJustifyH("LEFT")
    t.sub = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t.sub:SetPoint("TOPLEFT", t.title, "BOTTOMLEFT", 0, -3); t.sub:SetPoint("RIGHT", -12, 0)
    t.sub:SetJustifyH("LEFT"); t.sub:SetWordWrap(false)

    t.listen = CreateFrame("Button", nil, t, "UIPanelButtonTemplate")
    t.listen:SetSize(80, 20); ns.FitButton(t.listen); t.listen:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, -4)
    t.listen:SetText(L["Listen"])
    t.listen:SetScript("OnClick", function() listen(t.keys or {}); t:Hide() end)
    t.journal = CreateFrame("Button", nil, t, "UIPanelButtonTemplate")
    t.journal:SetSize(80, 20); ns.FitButton(t.journal); t.journal:SetPoint("LEFT", t.listen, "RIGHT", 6, 0)
    t.journal:SetText(L["Journal"])
    t.journal:SetScript("OnClick", function()
        t:Hide()
        if t.open then t.open() else ns.Journal.Toggle() end
    end)
    -- zone welcomes: the zone's longer history, for those who want all the lore (only shown when it is voiced)
    t.history = CreateFrame("Button", nil, t, "UIPanelButtonTemplate")
    t.history:SetSize(80, 20); ns.FitButton(t.history); t.history:SetPoint("LEFT", t.journal, "RIGHT", 6, 0)
    t.history:SetText(L["History"])
    t.history:SetScript("OnClick", function() listen({ t.historyKey }); t:Hide() end)
    t.history:Hide()
    local close = CreateFrame("Button", nil, t, "UIPanelCloseButton")
    close:SetSize(24, 24); close:SetPoint("TOPRIGHT", 0, 0)
    if t.metal then close:SetFrameLevel(t.metal:GetFrameLevel() + 1) end -- on top of Forever's metal, as the game's X
    -- hides the note itself: the game's own close refuses an addon's window in a fight (Journal.lua)
    close:SetScript("OnClick", function() t:Hide() end)
    R.AddOffLink(t)
    addVoiceLink(t)

    t:SetScript("OnUpdate", function(self)
        if self:IsMouseOver() then self.hideAt = GetTime() + 5 end
        if GetTime() > (self.hideAt or 0) then self:Hide() end
    end)
    -- zone welcomes: the whole intro on hover (the toast only has room for its start)
    t:SetScript("OnEnter", function(self)
        if not self.full then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(self.title:GetText())
        GameTooltip:AddLine(self.full, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function() GameTooltip:Hide() end)
    t:Hide()
    toast = t
    return t
end

-- a note is up (the bestiary waits for it to go: a new note would take its place)
function R.Busy() return toast ~= nil and toast:IsShown() end

-- the note that's up, heard as its Listen plays it: for the Play or stop key binding, so a controller (which can't
-- click the note) hears it too (Donkeyman: the notes with a controller). False when no note with a line is up.
function R.ListenNote()
    local t = toast
    if not (t and t:IsShown() and t.listen:IsShown() and t.keys and #t.keys > 0) then return false end
    listen(t.keys)
    t:Hide()
    return true
end

-- As wide as what it shows, up to the old 340: the title, the line under it, the buttons in their row, "Don't show
-- these" (Donkeyman: "lots of dead space in it", a Previously in note with two buttons). Measured at the full width
-- first: a zone's welcome, cut where the note ends, keeps all of it.
local WIDEST, NARROWEST = 340, 220
local function textWidth(fs)
    return (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0
end
local function fit(t)
    t:SetWidth(WIDEST)
    local row = 0
    for _, b in ipairs({ t.listen, t.journal, t.history }) do
        if b:IsShown() then row = row + (b:GetWidth() or 0) + 6 end
    end
    local off = t.off:IsShown() and (t.off:GetWidth() or 0) + 20 or 0
    if t.voice:IsShown() then off = off + (t.voice:GetWidth() or 0) + 14 end
    local need = math.max(60 + textWidth(t.title) + 28, 60 + textWidth(t.sub) + 12, 58 + row + 6, off)
    t:SetWidth(math.max(NARROWEST, math.min(WIDEST, math.ceil(need))))
end

-- Up it goes for secs, with "Don't show these" in its foot when its kind of note has a box in the options, and "Voice
-- only" beside it when the note's lines play by themselves.
local function present(t, kind, secs)
    kind = OPTION[kind] and kind or nil
    t.kind = kind
    t.off:SetShown(kind ~= nil)
    t.voice:SetShown(kind ~= nil and linesOn(kind) and t.listen:IsShown() and t.keys ~= nil and #t.keys > 0)
    t:SetHeight(kind and 88 or 74)
    fit(t)
    t.hideAt = GetTime() + secs
    t:Show()
    if not quiet and kind and AUTO[kind] and ns.settings[AUTO[kind]] and t.listen:IsShown() and t.keys and #t.keys > 0 then
        listen(t.keys)
    end
    return true
end

-- The story chapters begun in a zone: the ones still under way, in the order you began them (as the journal has
-- them), and how many are finished.
local function chaptersHere(zone)
    local going, finished = {}, 0
    local all = ns.Journal and ns.Journal.BuildChapters and ns.Journal.BuildChapters() or {}
    for _, ch in ipairs(all) do
        if ch.arc and ch.zone == zone and #ch.entries > 0 then
            if ch.done >= (ch.total or #ch.entries) then finished = finished + 1 else going[#going + 1] = ch end
        end
    end
    return going, finished
end

-- Where you are in each chapter under way: its introduction, then the recap of the last step you finished in it.
-- Back after days away, the last three quests' recaps said little about the zone's story (Heybarbaruiva: "more of
-- an overview of my progress in the zone's main story so far"). At most three chapters: the ones you did something
-- in last, told in the order you began them.
local MAX_TOLD = 3
local function storySoFar(going)
    local at, when = {}, {}
    for i, e in ipairs(ns.char.journal) do at[e.id], when[e.id] = i, e.t or 0 end
    local told = going
    if #going > MAX_TOLD then
        local busy = {}
        for i, ch in ipairs(going) do
            local last = 0 -- a step finished, or a quest of it taken
            for _, e in ipairs(ch.entries) do
                local t = (e.state == "done" and when[e.id]) or (ns.char.active and ns.char.active[e.id]) or 0
                if t > last then last = t end
            end
            busy[i] = { ch = ch, i = i, t = last }
        end
        table.sort(busy, function(a, b) if a.t ~= b.t then return a.t > b.t end return a.i > b.i end)
        local keep = {}
        for i = 1, MAX_TOLD do keep[busy[i].ch] = true end
        told = {}
        for _, ch in ipairs(going) do if keep[ch] then told[#told + 1] = ch end end
    end
    local keys = {}
    for _, ch in ipairs(told) do
        if ch.introKey and ns.Voice.Get(ch.introKey) then keys[#keys + 1] = ch.introKey end
        local last
        for _, e in ipairs(ch.entries) do
            if e.state == "done" and (at[e.id] or 0) >= (last and at[last] or 0) then last = e.id end
        end
        if last and ns.Voice.Get("sum:" .. last) then keys[#keys + 1] = "sum:" .. last end
    end
    return keys
end

function R.Show(zone)
    local going, finished = chaptersHere(zone)
    local keys, titles = {}, {}
    if #going > 0 then keys = storySoFar(going) end
    if #keys == 0 then keys, titles = recentRecaps(zone, 3) end
    if #going == 0 and #keys == 0 then return false end
    local voiced = #keys > 0 and not ns.settings.journalOnly
    if alone("zoneRecap", keys, voiced) then return true end
    local t = getToast()
    t.keys = keys
    -- Journal: the zone's page, every chapter there with how far you are and what's left
    t.open = function() ns.Journal.Open("area:" .. zone) end
    t.listen:SetShown(voiced)
    t.journal:ClearAllPoints()
    if voiced then t.journal:SetPoint("LEFT", t.listen, "RIGHT", 6, 0)
    else t.journal:SetPoint("TOPLEFT", t.sub, "BOTTOMLEFT", -2, -6) end
    t.title:SetText((L["Previously in %s"]):format(ns.zoneLocal(zone)))
    if #going > 0 then
        -- "Chapters: 2 in progress  ·  3 finished"; hover: each one under way and how far you are in it
        local bits = { #going .. L[" in progress"] }
        if finished > 0 then bits[2] = finished .. L[" finished"] end
        t.sub:SetText(L["Chapters"] .. ": " .. table.concat(bits, "  ·  "))
        local lines = {}
        for _, ch in ipairs(going) do
            lines[#lines + 1] = ("%s  |cffaaaaaa%d/%d|r"):format(ch.title, ch.done, ch.total or #ch.entries)
        end
        if finished > 0 then
            lines[#lines + 1] = "|cffaaaaaa" .. finished .. " " .. (finished == 1 and L["chapter finished"] or L["chapters finished"]) .. "|r"
        end
        t.full = table.concat(lines, "\n")
    else
        t.full = nil
        local last = titles[#titles]
        t.sub:SetText(last and (L["Last: %s"]):format(last) or (L["%d recaps"]):format(#keys))
    end
    return present(t, "zoneRecap", SHOW_FOR)
end

-- A story moment worth its own note: a zone's epilogue, a dungeon's ending. Listen plays keys; hover shows text.
-- open: what the Journal button opens (default: the journal as it was). line: shown in place of the text's start.
-- kind: the setting this note comes under (it gets "Don't show these"), when it has a box in the options.
function R.ShowStory(title, text, keys, open, line, kind)
    local voiced = keys[1] and ns.Voice.Get(keys[1]) ~= nil and not ns.settings.journalOnly
    if alone(kind, keys, voiced) then return true end
    local t = getToast()
    t.keys, t.full, t.open = keys, text, open
    t.listen:SetShown(voiced)
    t.journal:ClearAllPoints()
    if voiced then t.journal:SetPoint("LEFT", t.listen, "RIGHT", 6, 0)
    else t.journal:SetPoint("TOPLEFT", t.sub, "BOTTOMLEFT", -2, -6) end
    t.title:SetText(title)
    t.sub:SetText(line or text or "")
    return present(t, kind, SHOW_FOR * 2)
end

-- Entering a dungeon or raid: offer its welcome and the narrator's chapter intros for it (once per visit).
local announced = {}
function R.ShowDungeon(zone)
    local intro = ns.Lore and ns.Lore.dungeonIntro and ns.Lore.dungeonIntro[zone]
    if intro then
        local keys = { "dng:" .. zone }
        for _, a in ipairs((ns.Lore and ns.Lore.arcs) or {}) do
            if a.zone == zone and ns.Voice.Get("arc:" .. a.id) and #keys < 3 then keys[#keys + 1] = "arc:" .. a.id end
        end
        return R.ShowStory((L["Entering %s"]):format(ns.zoneLocal(zone)), intro, keys,
            function() ns.Journal.ShowDungeon(zone) end, nil, "dungeonStory")
    end
    local keys, first = {}, nil
    for _, a in ipairs((ns.Lore and ns.Lore.arcs) or {}) do
        if a.zone == zone and ns.Voice.Get("arc:" .. a.id) then
            keys[#keys + 1] = "arc:" .. a.id
            first = first or a.title
            if #keys >= 2 then break end
        end
    end
    if #keys == 0 then return false end
    if alone("dungeonStory", keys, true) then return true end
    local t = getToast()
    t.keys, t.full = keys, nil
    t.listen:Show()
    t.journal:ClearAllPoints(); t.journal:SetPoint("LEFT", t.listen, "RIGHT", 6, 0)
    t.title:SetText((L["Entering %s"]):format(ns.zoneLocal(zone)))
    t.sub:SetText(first or "")
    return present(t, "dungeonStory", SHOW_FOR)
end

-- First time in a zone: the narrator's short introduction to it (nothing plays unless you click Listen).
-- asked: /lore welcome, so no "Don't show these" on it.
function R.ShowWelcome(zone, asked)
    local text = ns.Lore and ns.Lore.zoneIntro and ns.Lore.zoneIntro[zone]
    if not text then return false end
    local key = "zone:" .. zone
    local voiced = ns.Voice.Get(key) ~= nil and not ns.settings.journalOnly
    if alone(not asked and "zoneIntro" or nil, { key }, voiced) then return true end
    local t = getToast()
    t.keys, t.full = { key }, text
    -- the zone's own page, where this welcome stays to read again (it was gone once closed; thanks emmaloui)
    t.open = function() ns.Journal.Open("area:" .. zone) end
    t.listen:SetShown(voiced)
    t.journal:ClearAllPoints()
    if voiced then
        t.journal:SetPoint("LEFT", t.listen, "RIGHT", 6, 0)
    else
        t.journal:SetPoint("TOPLEFT", t.sub, "BOTTOMLEFT", -2, -6)
    end
    t.historyKey = "hist:" .. zone
    t.history:SetShown(voiced and ns.Voice.Get(t.historyKey) ~= nil)
    t.title:SetText((L["Welcome to %s"]):format(ns.zoneLocal(zone)))
    t.sub:SetText(text)
    return present(t, not asked and "zoneIntro" or nil, SHOW_FOR)
end

-- Taking a flight: the story so far in the zone you're flying to, or its welcome if you haven't started there.
function R.ShowFlight(zone)
    if not zone then return false end
    local keys, titles = recentRecaps(zone, 3)
    -- the flight's note unticked: what it would offer plays by itself (the story so far, else the zone's welcome)
    if not noteOn("flightStory") then
        local offer = keys
        if #keys == 0 then
            if not (ns.Lore and ns.Lore.zoneIntro and ns.Lore.zoneIntro[zone]) then return false end
            offer = { "zone:" .. zone }
        end
        return alone("flightStory", offer, (#keys > 0 or ns.Voice.Get(offer[1]) ~= nil) and not ns.settings.journalOnly)
    end
    local t
    if #keys > 0 then
        t = getToast()
        t.keys, t.full = keys, nil
        t.listen:Show()
        t.journal:ClearAllPoints(); t.journal:SetPoint("LEFT", t.listen, "RIGHT", 6, 0)
        local last = titles[#titles]
        t.sub:SetText(last and (L["Last: %s"]):format(last) or (L["%d recaps"]):format(#keys))
    else
        quiet = true -- played by the flight's box below, not the welcome's
        local ok = R.ShowWelcome(zone)
        quiet = nil
        if not ok then return false end
        t = toast -- as the welcome set it up (getToast again cleared its Journal button's page and its History)
    end
    t.title:SetText((L["Flying to %s"]):format(ns.zoneLocal(zone)))
    return present(t, "flightStory", SHOW_FOR)
end

local ev -- created below; onZone waits for the end of a fight on it

local function onZone()
    local zone = ns.placeEN() -- a dungeon or raid by its own name, whichever part of it we are in
    if not zone or zone == "" or not ns.char then return end
    if UnitOnTaxi("player") then return end -- flying over a zone isn't visiting it; landing checks again
    -- not in a fight, nor in one a paladin's bubble only paused: once it is calm. The zone is marked as seen only
    -- when its welcome could really show, else it is lost for good (thanks Pylo)
    if not ns.Voice.Calm() then ns.Voice.WhenCalm(onZone) return end
    local inInstance, kind = IsInInstance()
    if inInstance and (kind == "party" or kind == "raid") then
        if R.Wanted("dungeonStory") and not announced[zone] then
            announced[zone] = true
            R.ShowDungeon(zone)
        end
        return
    end
    announced = {} -- leaving resets, so the next run gets the offer again
    ns.char.zoneSeen = ns.char.zoneSeen or {}
    local last = ns.char.zoneSeen[zone]
    ns.char.zoneSeen[zone] = time()
    if not last and R.Wanted("zoneIntro") then
        R.ShowWelcome(zone)
    elseif R.Wanted("zoneRecap") and last and time() - last > AWAY then
        R.Show(zone)
    end
end

ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function() C_Timer.After(2, onZone) end)
table.insert(ns.onLogin, function()
    ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    C_Timer.After(6, onZone) -- logging back in after a break counts as returning too
end)
-- landing after a flight (Travel.lua; not a stun or a fear ending: a paladin's bubble)
ns.onLanding = ns.onLanding or {}
table.insert(ns.onLanding, function() C_Timer.After(2, onZone) end)

-- keep "last seen" fresh while you stay in a zone, so a long session there is not "away"
C_Timer.NewTicker(300, function()
    local zone = GetRealZoneText and ns.zoneEN(ns.clean(GetRealZoneText()))
    -- only a zone already seen: a new one must still get its welcome (and a zone flown over isn't seen)
    if zone and zone ~= "" and ns.char and ns.char.zoneSeen and ns.char.zoneSeen[zone] and not UnitOnTaxi("player") then
        ns.char.zoneSeen[zone] = time()
    end
end)
