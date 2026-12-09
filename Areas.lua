-- Chronicle / Areas: the first time a character walks into a named place inside a zone (Bloodhoof Village, Red Rocks),
-- the narrator says a line or two about it (thanks Lukey_Q). Only when nobody else is talking; a place passed while
-- someone talks (or in a fight, or with the game's sound off) is found all the same, and its line gets its turn the
-- next time you're there. Places without a line yet are kept for /lore share.
local _, ns = ...
local L = ns.L

-- The game's name for where you are -> the place whose line tells it. WoW: Forever renamed a few places since their
-- line was written under the old name (thanks AstroCat: Crusader's Outpost in Tirisfal never told its line, so the
-- land's Places could never be complete). And inside Northshire Abbey the game names only the room you're in, never the
-- abbey: its line never played (Elwynn's Places stayed at 20 of 22; thanks to a player on CurseForge, and the shares:
-- 18 players' lists of places without a line had the abbey's rooms).
local PLACE_OF = {
    ["Tirisfal Glades:Crusader's Outpost"] = "Crusader Outpost",
    ["Elwynn Forest:Main Hall"] = "Northshire Abbey",
    ["Elwynn Forest:Hall of Arms"] = "Northshire Abbey",
    ["Elwynn Forest:Library Wing"] = "Northshire Abbey",
    -- Booty Bay's inn: the game calls it both (34 and 68 players in the shares)
    ["Stranglethorn Vale:The Salty Sailor"] = "The Salty Sailor Tavern",
}

-- the game names a few places with a space at the end ("Bloodvenom Post ", "Talonbranch Glade " in Felwood, "Shaper's
-- Terrace " in Un'Goro): their lines are keyed without it
local function trim(s) return type(s) == "string" and s:match("^%s*(.-)%s*$") or s end

-- The land you're in as the map has it, walked up to the zone.
local function mapZone()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo) then return nil end
    local id = C_Map.GetBestMapForUnit("player")
    local ZONE = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    for _ = 1, 8 do
        local info = id and C_Map.GetMapInfo(id)
        if not info then return nil end
        if info.mapType == ZONE then return info.name end
        id = info.parentMapID
    end
end

-- Where you are: the zone and the named place in it. A few of WoW: Forever's buildings are named places the game calls
-- a zone of their own, with no subzone: inside Crusader's Outpost the zone is "Crusader's Outpost", only the minimap
-- says where you are, and only its name changes on the way in (thanks AstroCat, who found it in the game; the name is
-- the building's, WMOAreaTable, not a subzone's). Then the land comes from the map, the place from the minimap.
local function here()
    local zone = ns.zoneEN(trim(ns.clean(GetRealZoneText())))
    local place = trim(ns.clean(GetSubZoneText()))
    if place == "" then
        local land = mapZone()
        land = land and ns.zoneEN(trim(ns.clean(land)))
        if land and land ~= "" and land ~= zone then
            local mini = trim(ns.clean(GetMinimapZoneText and GetMinimapZoneText() or ""))
            place = mini ~= "" and mini or ns.clean(GetRealZoneText())
            zone = land
        end
    end
    return zone, place
end

-- a place's line: as the game names the place, or without the possessive it was renamed with
local function lineOf(zone, place)
    local key = "area:" .. zone .. ":" .. place
    if not ns.Voice.Get(key) and place:find("'s ", 1, true) then -- renamed with a possessive, as that one was
        local plain = "area:" .. zone .. ":" .. (place:gsub("'s ", " "))
        if ns.Voice.Get(plain) then return plain end
    end
    return key
end

-- places that have a line by now are let go from what /lore share sends (thanks WildflowerWonder)
ns.Areas = ns.Areas or {}
function ns.Areas.LetGoVoiced()
    for zone, places in pairs(ns.db.areas or {}) do
        for place in pairs(places) do
            if ns.Voice.Get(lineOf(zone, place)) then places[place] = nil end
        end
        if not next(places) then ns.db.areas[zone] = nil end
    end
end

-- "Place recorded": a small note the moment a new place goes into the journal's Places, in Chronicle's colours, with a
-- soft page turn (made by AstroCat). Off to start with: "A note for each new place" under Options. Left-click plays the
-- place's line, right-click opens the land's Places; drag it anywhere, Shift-right-click puts it back, /placenote shows
-- a sample to move. It stays placeNoteSecs (10 to start, 3 to 30 under Options; longer while the mouse is over it) and
-- fades over its last second. With "Tell me about new places" off the note still comes, so the line can wait for a
-- click, like the other notes' "...by themselves" boxes. A place with no line yet gets a quieter grey note, once per
-- character, so it doesn't look missed: on English clients only, as /lore share (elsewhere the game names the places in
-- the client's language, and nearly every one would look new and without a line).
local function noteSeconds()
    local n = tonumber(ns.settings and ns.settings.placeNoteSecs)
    if not n then return 10 end
    return math.max(3, math.min(30, math.floor(n + 0.5)))
end
ns.PlaceNoteSeconds = noteSeconds -- the slider under Options
local note
local function showNote(place, key, sample, zone, unvoiced)
    if not sample and not ns.settings.placeNotes then return end
    if not note then
        local t = CreateFrame("Button", nil, UIParent, "BackdropTemplate")
        t:SetSize(300, 46)
        -- where it was dragged to (saved with the settings), else below the zone name at the top
        local function placeAt()
            local pos = ns.settings.placeNotePos
            t:ClearAllPoints()
            if type(pos) == "table" and type(pos[1]) == "number" and type(pos[2]) == "number" then
                t:SetPoint("TOP", UIParent, "BOTTOMLEFT", pos[1], pos[2])
            else
                t:SetPoint("TOP", UIParent, "TOP", 0, -230)
            end
        end
        placeAt()
        t:SetMovable(true); t:RegisterForDrag("LeftButton")
        t:SetScript("OnDragStart", function(self) GameTooltip:Hide(); self.dragging = true; self:StartMoving() end)
        t:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            self.dragging = nil
            local x, top = self:GetCenter(), self:GetTop()
            ns.settings.placeNotePos = { x, top }
            placeAt()
        end)
        t:SetFrameStrata("MEDIUM")
        t:SetClampedToScreen(true)
        t:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        t:SetBackdropColor(0.06, 0.05, 0.04, 0.92)
        t:SetBackdropBorderColor(0.55, 0.45, 0.25, 1)
        ns.ForeverLook(t) -- the rock and metal of the other notes (Pylo's look came before this note)
        local icon = t:CreateTexture(nil, "ARTWORK")
        icon:SetSize(30, 30); icon:SetPoint("LEFT", 8, 0)
        icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
        t.title = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        t.title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 0); t.title:SetPoint("RIGHT", -8, 0); t.title:SetJustifyH("LEFT")
        t.title:SetWordWrap(false)
        t.sub = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        t.sub:SetPoint("TOPLEFT", t.title, "BOTTOMLEFT", 0, -3); t.sub:SetPoint("RIGHT", -8, 0)
        t.sub:SetJustifyH("LEFT"); t.sub:SetWordWrap(false)
        t:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        t:SetScript("OnClick", function(self, button)
            if button == "RightButton" and IsShiftKeyDown() then -- back to where it started
                ns.settings.placeNotePos = nil
                placeAt()
                return
            end
            self:Hide()
            GameTooltip:Hide()
            if self.sample or self.unvoiced then return end -- nothing to play or open
            if button == "RightButton" then
                ns.Journal.ShowPlaces(self.zone)
            elseif self.key and ns.Voice.Get(self.key) then
                ns.Voice.Play(self.key)
            end
        end)
        t:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(self.title:GetText())
            local line = self.key and ns.Voice.Subtitle(self.key)
            if line then GameTooltip:AddLine(line, 1, 1, 1, true) end
            if self.unvoiced then
                GameTooltip:AddLine(L["Chronicle has no line for this place yet, so it isn't in Places. It goes out with /lore share."], 1, 1, 1, true)
                GameTooltip:AddLine(L["Click: close."], 0.6, 0.6, 0.6, true)
            else
                GameTooltip:AddLine(L["Left-click: hear it. Right-click: open Places."], 0.6, 0.6, 0.6, true)
            end
            GameTooltip:AddLine(L["Drag to move. Shift-right-click: put it back."], 0.6, 0.6, 0.6, true)
            GameTooltip:Show()
        end)
        t:SetScript("OnLeave", function() GameTooltip:Hide() end)
        t:SetScript("OnUpdate", function(self)
            if self:IsMouseOver() or self.dragging then self.hideAt = GetTime() + 2 end
            local left = (self.hideAt or 0) - GetTime()
            if left <= 0 then self:Hide() else self:SetAlpha(math.min(1, left)) end
        end)
        t:Hide()
        note = t
    end
    note.key, note.sample, note.zone, note.unvoiced = key, sample, zone, unvoiced
    if unvoiced then -- quieter and grey: seen, but no line yet
        note.title:SetText((L["New place found: %s"]):format(place))
        note.sub:SetText(L["No line in Chronicle yet. It goes out with /lore share."])
        note:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
        note.title:SetTextColor(0.8, 0.8, 0.8)
    else
        note.title:SetText((L["Place recorded: %s"]):format(place))
        note.sub:SetText(sample and L["A sample: drag it where you like."] or L["Added to Places in your journal."])
        note:SetBackdropBorderColor(0.55, 0.45, 0.25, 1)
        note.title:SetTextColor(1, 0.82, 0)
    end
    note.hideAt = GetTime() + (sample and 20 or noteSeconds())
    note:SetAlpha(1)
    note:Show()
    if unvoiced then return end -- no page turn: nothing went into the book
    local kit = SOUNDKIT and SOUNDKIT.IG_ABILITY_PAGE_TURN
    if kit then pcall(PlaySound, kit, "SFX") end
end

-- /placenote: a sample note to move without waiting for a new place (/placenote new: the grey one); /placenote 15: it
-- stays 15 seconds
SLASH_CHRONICLEPLACENOTE1 = "/placenote"
SlashCmdList.CHRONICLEPLACENOTE = function(msg)
    if not ns.settings then return end
    msg = (msg or ""):lower()
    local secs = tonumber(msg:match("^%s*(%d+)%s*$"))
    if secs then
        ns.settings.placeNoteSecs = math.max(3, math.min(30, secs))
        ns.pr((L["place notes stay %d seconds (Options, Journal: Place note time)."]):format(noteSeconds()))
        if ns.Options and ns.Options.Refresh then ns.Options.Refresh() end
    elseif msg:find("new") then
        showNote(L["Sample Place"], nil, true, nil, true)
    else
        showNote(L["Sample Place"], nil, true)
    end
end

local function onArea()
    if not (ns.char and ns.settings) or ns.settings.journalOnly then return end
    -- on a flight the places only pass below: they wait until you go there yourself (thanks tranced93)
    if IsInInstance() or UnitOnTaxi("player") then return end
    local zone, place = here()
    if not (zone and zone ~= "" and place and place ~= "" and place ~= zone) then return end
    place = PLACE_OF[zone .. ":" .. place] or place
    local key = lineOf(zone, place)
    local seen = ns.char.areaSeen or {}
    ns.char.areaSeen = seen
    local untold = ns.char.areaUntold or {} -- found while someone talked or in a fight: the line still to tell
    ns.char.areaUntold = untold
    if seen[key] and not untold[key] then return end
    if not ns.Voice.Get(key) then
        if ns.english then -- no line yet: the place's name and zone go out with /lore share
            ns.db.areas = ns.db.areas or {}
            ns.db.areas[zone] = ns.db.areas[zone] or {}
            ns.db.areas[zone][place] = true
            -- with the place notes on, the quiet grey note, once per character, so the place doesn't look missed
            if ns.settings.placeNotes then
                local found = ns.char.areaUnvoiced or {}
                ns.char.areaUnvoiced = found
                if not found[key] then
                    found[key] = time()
                    showNote(place, key, nil, zone, true)
                end
            end
        end
        return
    end
    -- found the moment you walk in, whatever else goes on: the journal's Places counts it. A place walked into while a
    -- quest talked, in a fight or with a line paused wasn't counted at all, so most of a land's places could go
    -- missing (Drazzan: Silverpine's Places said 1 of 23 after seven chapters there)
    local isNew = not seen[key]
    seen[key] = seen[key] or time()
    if isNew then showNote(place, key, nil, zone) end -- "Place recorded", with the place notes on
    -- with the place intros off (another addon tells the places, AstroCat), the place goes into Places quietly, to
    -- hear from there
    if not ns.settings.areaIntros then untold[key] = nil return end
    -- in a fight (or one a paladin's bubble only paused): told the next time you pass, once it is calm. With the game's
    -- sound off the line can't be heard and nothing shows: it waits for a visit with the sound on, instead of counting
    -- as told (seven places in the Swamp of Sorrows found with the sound off were never told)
    if not ns.Voice.Calm() or ns.Voice.IsPlaying() or ns.Voice.Paused() or ns.Voice.SoundOff() then
        untold[key] = true
        return
    end
    untold[key] = nil
    ns.Voice.Play(key)
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function() C_Timer.After(1.5, function() ns.AfterCutscene(onArea) end) end)
table.insert(ns.onLogin, function()
    ev:RegisterEvent("ZONE_CHANGED")
    ev:RegisterEvent("ZONE_CHANGED_INDOORS")
    ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    pcall(ev.RegisterEvent, ev, "MINIMAP_ZONE_CHANGED") -- walking into such a building changes only the minimap's name
end)
-- landing after a flight: the place you land in is yours now (Travel.lua; not a stun or a fear ending)
ns.onLanding = ns.onLanding or {}
table.insert(ns.onLanding, function() C_Timer.After(1.5, function() ns.AfterCutscene(onArea) end) end)
