-- Chronicle / Map: a book on the world map for each story chapter you have started, at its first quest giver.
-- Hover for the chapter and your progress; click to open it in the journal.
local _, ns = ...
local L = ns.L
local M = {}
ns.Map = M

local TEMPLATE = "ChronicleMapPinTemplate"

-- pin behaviour (the frame template is in MapPin.xml)
---@class ChronicleMapPinMixin: MapCanvasPinMixin
---@field Icon Texture  (parentKey in MapPin.xml)
---@field chapter table
ChronicleMapPinMixin = CreateFromMixins and MapCanvasPinMixin and CreateFromMixins(MapCanvasPinMixin) or {}

-- Story books sit on the game's own area-marker layer. (A layer of our own meant writing into the world map's
-- level manager, which is the game's data: map pins could then be blocked in combat and blamed on us.)
local storyLevel = "PIN_FRAME_LEVEL_AREA_POI"

function ChronicleMapPinMixin:OnLoad()
    if self.UseFrameLevelType then self:UseFrameLevelType(storyLevel) end
    self:SetScalingLimits(1, 1.0, 1.2)
end

-- addon pins must not call the protected passthrough setter (blocked-action errors when the map opens in combat)
function ChronicleMapPinMixin:SetPassThroughButtons() end
function ChronicleMapPinMixin:CheckMouseButtonPassthrough() end

function ChronicleMapPinMixin:OnAcquired(chapter, x, y)
    self.chapter = chapter
    self:SetPosition(x, y)
    local done = chapter.done >= (chapter.total or #chapter.entries)
    self.Icon:SetDesaturated(done)
    self.Icon:SetAlpha(done and 0.7 or 1)
end

function ChronicleMapPinMixin:OnMouseEnter()
    local c = self.chapter
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(c.title)
    GameTooltip:AddLine((L["%d of %d quests"]):format(c.done, c.total or #c.entries), 1, 1, 1)
    GameTooltip:AddLine(L["Click to open in the journal"], 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

function ChronicleMapPinMixin:OnMouseLeave() GameTooltip:Hide() end

function ChronicleMapPinMixin:OnClick(button)
    if button and button ~= "LeftButton" then return end -- right-click stays the map's zoom-out
    ns.Journal.Open(self.chapter.key)
end

-- ---------------------------------------------------------------- optional quest markers
-- "!" where a quest giver has quests for you now (the game shows the "?" for hand-ins itself). Off by default, and
-- off whenever Questie runs (it already does this, with objectives too).
local QTEMPLATE = "ChronicleQuestPinTemplate"
---@class ChronicleQuestPinMixin: MapCanvasPinMixin
---@field Icon Texture  (parentKey in MapPin.xml)
---@field spot table
ChronicleQuestPinMixin = CreateFromMixins and MapCanvasPinMixin and CreateFromMixins(MapCanvasPinMixin) or {}

function ChronicleQuestPinMixin:OnLoad()
    if self.UseFrameLevelType then self:UseFrameLevelType("PIN_FRAME_LEVEL_AREA_POI") end
    self:SetScalingLimits(1, 1.0, 1.2)
end
function ChronicleQuestPinMixin:SetPassThroughButtons() end
function ChronicleQuestPinMixin:CheckMouseButtonPassthrough() end

function ChronicleQuestPinMixin:OnAcquired(spot, x, y)
    self.spot = spot
    self:SetPosition(x, y)
    self.Icon:SetTexture(spot.turnin and "Interface\\GossipFrame\\ActiveQuestIcon" or "Interface\\GossipFrame\\AvailableQuestIcon")
end

function ChronicleQuestPinMixin:OnMouseEnter()
    local spot = self.spot
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(spot.who or (spot.turnin and L["Hand in here"] or L["Quests here"]))
    for _, q in ipairs(spot.quests) do
        local c = (q.lvl and q.lvl > 0 and GetQuestDifficultyColor) and GetQuestDifficultyColor(q.lvl) or { r = 1, g = 0.82, b = 0 }
        GameTooltip:AddLine((q.lvl and q.lvl > 0) and ("[%d] %s"):format(q.lvl, q.t) or q.t, c.r, c.g, c.b)
        -- a step of a chain: how far along it this one is (the lights, then "Step 2 of 3")
        local chain = q.id and ns.Journal and ns.Journal.ChainLine and ns.Journal.ChainLine(q.id)
        if chain then GameTooltip:AddLine("   " .. chain, 0.6, 0.6, 0.6) end
    end
    GameTooltip:AddLine(spot.turnin and L["Ready to hand in"] or L["Available to you"], 0.6, 0.6, 0.6)
    GameTooltip:Show()
end
function ChronicleQuestPinMixin:OnMouseLeave() GameTooltip:Hide() end

-- the quests before one: "a" or "a,b" when any one of them opens it (each side's In Search of Anthion before Dead
-- Man's Plea), negative for one to have in the log; prev is the first, prevs all of them
local function prevsOf(field)
    local prevs = {}
    for p in (field or ""):gmatch("-?%d+") do
        local n = tonumber(p)
        if n and n ~= 0 then prevs[#prevs + 1] = n end
    end
    return prevs[1], #prevs > 0 and prevs or nil
end

local decoded = {}
local function zoneData(zone)
    local d = decoded[zone]
    if d then return d end
    d = { givers = {}, ends = {} }
    local l = ns.Lore or {}
    for line in ((l.qmarks or {})[zone] or ""):gmatch("[^\n]+") do
        local id, lvl, min, races, classes, prev, x, y, t = strsplit("\t", line)
        local first, prevs = prevsOf(prev)
        d.givers[#d.givers + 1] = { id = tonumber(id), lvl = tonumber(lvl), min = tonumber(min), races = tonumber(races),
            classes = tonumber(classes), prev = first, prevs = prevs, x = tonumber(x), y = tonumber(y), t = t }
    end
    for line in ((l.qends or {})[zone] or ""):gmatch("[^\n]+") do
        local id, x, y = strsplit("\t", line)
        d.ends[tonumber(id)] = { x = tonumber(x), y = tonumber(y) }
    end
    decoded[zone] = d
    return d
end

local function flagged(id)
    if ns.char.done[id] then return true end
    local ok, d = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
    return ok and d
end
local function inLog(id)
    local ok, idx = pcall(C_QuestLog.GetLogIndexForQuestID, id)
    return ok and idx ~= nil
end
local function fits(mask, bitValue) return not mask or mask == 0 or bit.band(mask, bitValue) ~= 0 end
-- a quest's races and this character: the eight races of old by their own bit, a new race (the Skyborne, whose race
-- number is past the old masks' bits) by its side, as the journal does. By bit alone a Skyborne fitted no quest that
-- names its races or side, and their map showed hardly a "!"
local ALLIANCE, HORDE = 1 + 4 + 8 + 64, 2 + 16 + 32 + 128
local function raceFits(mask)
    if not mask or mask == 0 then return true end
    local race = select(3, UnitRace("player")) or 1
    if race <= 8 then return bit.band(mask, 2 ^ (race - 1)) ~= 0 end
    local side = UnitFactionGroup("player")
    local sideMask = side == "Alliance" and ALLIANCE or side == "Horde" and HORDE or nil
    return sideMask == nil or bit.band(mask, sideMask) ~= 0
end

-- every quest the marker data knows, whatever the zone: level, limits, title and where its giver stands
local questIndex
-- quest -> its line in the marker data, and its zone; a quest's details are unpacked only when asked for, and kept
-- while in use (unpacking all 3,800 at once kept 2.6 MB of small tables for good)
local questZone
local questDecoded = setmetatable({}, { __mode = "v" })
function M.QuestInfo(id)
    if not questIndex then
        questIndex, questZone = {}, {}
        for zone, blob in pairs((ns.Lore and ns.Lore.qmarks) or {}) do
            for line in blob:gmatch("[^\n]+") do
                local qid = tonumber(line:match("^(%d+)\t"))
                if qid and not questIndex[qid] then questIndex[qid], questZone[qid] = line, zone end
            end
        end
    end
    local q = questDecoded[id]
    if q then return q end
    local line = questIndex[id]
    if not line then return nil end
    local _, lvl, min, races, classes, prev, x, y, t = strsplit("\t", line)
    local first, prevs = prevsOf(prev)
    q = { lvl = tonumber(lvl), min = tonumber(min), races = tonumber(races), classes = tonumber(classes),
        prev = first, prevs = prevs, x = tonumber(x), y = tonumber(y), t = t, zone = questZone[id] }
    questDecoded[id] = q
    return q
end

-- the quests that come after one (theirs name it as a quest before them), from the same data, gathered once
local nextIndex
function M.NextQuests(id)
    if not nextIndex then
        nextIndex = {}
        M.QuestInfo(0) -- gathers every quest's line
        for qid, line in pairs(questIndex) do
            local _, prevs = prevsOf((select(6, strsplit("\t", line))))
            for _, p in ipairs(prevs or {}) do
                p = math.abs(p)
                local list = nextIndex[p] or {}
                list[#list + 1] = qid
                nextIndex[p] = list
            end
        end
    end
    return nextIndex[id] or {}
end

-- the map id of a zone by its English name (searched once over the world's zone maps)
local mapIDs
local function zoneMapID(zone)
    if not mapIDs then
        mapIDs = {}
        for _, root in ipairs({ 947, 1414, 1415, 12, 13 }) do -- Azeroth, Kalimdor, Eastern Kingdoms (old and new ids)
            local ok, kids = pcall(C_Map.GetMapChildrenInfo, root, Enum.UIMapType.Zone, true)
            for _, info in ipairs(ok and kids or {}) do
                local en = ns.zoneEN(info.name)
                if en and not mapIDs[en] then mapIDs[en] = info.mapID end
            end
        end
    end
    return mapIDs[zone]
end

-- The places of a zone the game's own map shows as explored: the map's pieces of fog lifted for this character
-- (C_MapExplorationInfo), matched by where they lie to the pieces Lore placeArt has for each place (the same
-- WorldMapOverlay rows, tools/place_art.py). Chronicle counted a place found only once you walked into it while it had
-- its line, so the places of the lands from 30 to 60, which got their lines in 1.6.1, all glowed for a character who
-- had explored them long before, and so did all a character explored before Chronicle came (the user, 2026-12-02, at
-- Stranglethorn Vale: "the places part doesnt know what subzones i have already explored??"). These count as found:
-- no glow, in the journal's Places. The narrator's own record (Areas.lua, areaSeen) is left alone, so the line still
-- plays the first time you walk in. The small places inside others (a mine, an inn) have no piece: walked into only.
function M.ExploredPlaces(zone, mapID)
    local out = {}
    local art = ns.Lore and ns.Lore.placeArt and ns.Lore.placeArt[zone]
    local api = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures
    if not (art and art.places and api) then return out end
    if not mapID and C_Map and C_Map.GetMapChildrenInfo and Enum and Enum.UIMapType then mapID = zoneMapID(zone) end
    if not mapID then return out end
    local ok, list = pcall(api, mapID)
    if not (ok and type(list) == "table") then return out end
    local lifted = {}
    for _, t in ipairs(list) do
        local x, y = type(t) == "table" and tonumber(t.offsetX), type(t) == "table" and tonumber(t.offsetY)
        if x and y then lifted[("%d,%d"):format(math.floor(x + 0.5), math.floor(y + 0.5))] = true end
    end
    if not next(lifted) then return out end
    for name, pieces in pairs(art.places) do
        for piece in pieces:gmatch("[^;]+") do
            local x, y = strsplit(",", piece)
            x, y = tonumber(x), tonumber(y)
            if x and y and lifted[("%d,%d"):format(x, y)] then
                out["area:" .. zone .. ":" .. name] = true
                break
            end
        end
    end
    return out
end

-- The way into Blackrock Mountain for a quest given inside it (a giver the world map cannot show): the game's own
-- dungeon entrance, on the Horde side from Searing Gorge, on the Alliance side from the Burning Steppes
local BLACKROCK = { ["Blackrock Depths"] = true, ["Blackrock Spire"] = true, ["Molten Core"] = true, ["Blackwing Lair"] = true }
function M.DungeonDoor(name)
    if not (BLACKROCK[name] and C_EncounterJournal and C_EncounterJournal.GetDungeonEntrancesForMap) then return end
    local zone = UnitFactionGroup("player") == "Horde" and "Searing Gorge" or "Burning Steppes"
    local mapID = zoneMapID(zone)
    local ok, doors = pcall(C_EncounterJournal.GetDungeonEntrancesForMap, mapID or 0)
    local pick
    for _, d in ipairs(ok and doors or {}) do
        if d.position and (not pick or d.name == name) then pick = d end
    end
    if not pick then return end
    local x, y = pick.position:GetXY()
    return zone, x * 100, y * 100
end

-- A marker where a quest giver stands: TomTom's arrow when TomTom is there, else the game's own map pin with its
-- tracking arrow, else the coordinates in chat.
function M.Waypoint(zone, x, y, title)
    if not (zone and x and y) then return false end
    local mapID = zoneMapID(zone)
    local where = ("%s %.0f, %.0f"):format(ns.zoneLocal(zone), x, y)
    local tomtom = rawget(_G, "TomTom")
    if mapID and tomtom and tomtom.AddWaypoint then
        pcall(tomtom.AddWaypoint, tomtom, mapID, x / 100, y / 100, { title = title, persistent = false })
        ns.pr((L["marked on the map: %s (%s)"]):format(title or "", where))
        return true
    end
    if mapID and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        local ok = pcall(function()
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(mapID, x / 100, y / 100))
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
        end)
        if ok then
            ns.pr((L["marked on the map: %s (%s)"]):format(title or "", where))
            return true
        end
    end
    ns.pr((L["%s: %s"]):format(title or "", where))
    return false
end

-- The world map at a zone (a land's Places page: Show on map). False when the zone has no map of its own.
-- The land's places to find show there even with their switch off (the user: "when they click what is missing it
-- opens that map with the highlights"), until the map closes
local shownFor
function M.ShowZone(zone)
    local id = zoneMapID(zone)
    if not (id and WorldMapFrame and WorldMapFrame.SetMapID) then return false end
    shownFor = zone
    local ok = pcall(function()
        if not WorldMapFrame:IsShown() then
            if ToggleWorldMap then ToggleWorldMap() else ShowUIPanel(WorldMapFrame) end
        end
        WorldMapFrame:SetMapID(id)
    end)
    return ok
end

-- can this character ever take the quest (race and class; level comes with time)
function M.ForMe(id)
    local q = M.QuestInfo(id)
    if not q then return true end
    local classBit = 2 ^ ((select(3, UnitClass("player")) or 1) - 1)
    return raceFits(q.races) and fits(q.classes, classBit)
end

local function questieRunning()
    return C_AddOns.IsAddOnLoaded("Questie")
end

local function personName(id, which)
    local l = ns.Lore or {}
    local i = l[which] and l[which][id]
    return i and l.people and l.people[i]
end

-- Our pins are our own frames on the map's canvas, placed by us. Taking them from the map's pin pool
-- (map:AcquirePin) made addon code write a counter inside the game's pool; when the game later placed its own
-- quest markers in combat, it read that counter and was blocked ("SetPassThroughButtons", thanks to a player's
-- taint log). Same look and behaviour: the templates and their mixins, positioned and sized here.
local own, ownMap = {}, nil

-- placed on the canvas like the map's own art: they zoom with the map
local function place(pin, x, y)
    local canvas = ownMap and ownMap:GetCanvas()
    if not canvas then return end
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", canvas, "TOPLEFT", x * canvas:GetWidth(), -y * canvas:GetHeight())
end

local function acquire(template, data, x, y)
    local canvas = ownMap and ownMap:GetCanvas()
    if not canvas then return end
    local list = own[template] or {}
    own[template] = list
    local pin
    for _, p in ipairs(list) do if not p:IsShown() then pin = p; break end end
    if not pin then
        pin = CreateFrame("Button", nil, canvas, template)
        pin.SetPosition = function(self, px, py) place(self, px, py) end
        pin:RegisterForClicks("LeftButtonUp")
        pin:SetScript("OnEnter", function(self) self:OnMouseEnter() end)
        pin:SetScript("OnLeave", function(self) self:OnMouseLeave() end)
        pin:SetScript("OnClick", function(self, button) if self.OnClick then self:OnClick(button) end end)
        list[#list + 1] = pin
    end
    -- above the map's own art and most of its markers (the game's layers reach about 2900 here)
    pin:SetFrameLevel(canvas:GetFrameLevel() + (template == QTEMPLATE and 2600 or 2500))
    pin:Show()
    ---@diagnostic disable-next-line: undefined-field
    pin:OnAcquired(data, x, y) -- from the template's mixin
    return pin
end

-- Places not found yet, with Show what's left (the user: "a map overlay for where the zones you're missing are"): each
-- glows on its zone map in its own shape, the game's own art of it tinted gold, with its name in its middle. From the
-- map's own pieces of fog (Lore placeArt, tools/place_art.py), laid out in tiles as the game lays out the parts of the
-- map you've explored. The small places inside them (a mine, an inn) and the cities' places have no piece: no glow.
-- Nothing in it takes the mouse, so the map's own clicks go through.
local glow, glowTex, glowText = nil, {}, {}
-- the user's first look (Scarlet Monastery): two names on one spot, and twice as bright there. A piece of the map can be
-- two places (Terrace of Repose and Whispering Gardens are one): drawn once, and their names under each other; the names
-- white on a dark edge so they read on the gold. Laid on as added light it lit a pale map with little found like a lamp
-- ("like looking into the sun", Thousand Needles): a gold tint over the map instead, never brighter than the map's art
local GLOW = { 1, 0.78, 0.3, 0.6 }

local function hideGlow()
    for _, t in ipairs(glowTex) do t:Hide() end
    for _, t in ipairs(glowText) do t:Hide() end
end

local function addPlaceGlow(map, zone)
    local art = ns.Lore and ns.Lore.placeArt and ns.Lore.placeArt[zone]
    if not (art and art.size and art.places) then return end
    local w, h, tw, th = strsplit(",", art.size)
    w, h, tw, th = tonumber(w), tonumber(h), tonumber(tw), tonumber(th)
    local canvas = map:GetCanvas()
    if not (w and h and tw and th and canvas) then return end
    local s = canvas:GetWidth() / w -- the canvas, in the map art's own pixels
    glow = glow or CreateFrame("Frame", nil, canvas)
    glow:SetParent(canvas)
    glow:ClearAllPoints(); glow:SetPoint("TOPLEFT", canvas, "TOPLEFT", 0, 0)
    glow:SetSize(canvas:GetWidth(), canvas:GetHeight())
    glow:SetFrameLevel(canvas:GetFrameLevel() + 2400) -- over the map and what you've explored of it, under our pins
    glow:Show()
    local seen, nt = ns.char.areaSeen or {}, 0
    local explored = M.ExploredPlaces(zone, map:GetMapID()) -- found on the game's own map: no glow either
    local drawn, names, spots = {}, {}, {} -- pieces drawn already; the names at each spot, and the spots in order
    for name, pieces in pairs(art.places) do
        local key = "area:" .. zone .. ":" .. name
        if ns.audio[key] and not seen[key] and not explored[key] then
            local named = false
            for piece in pieces:gmatch("[^;]+") do
                local x, y, pw, ph, cx, cy, files = strsplit(",", piece)
                if not named then -- the name at its first piece's middle
                    local at = cx .. "," .. cy
                    if not names[at] then names[at] = {}; spots[#spots + 1] = at end
                    table.insert(names[at], name)
                    named = true
                end
                local shape = table.concat({ x, y, pw, ph }, ",")
                if drawn[shape] then x = nil end -- another place's piece too: drawn once
                drawn[shape] = true
                x, y, pw, ph = tonumber(x), tonumber(y), tonumber(pw), tonumber(ph)
                local ids = {}
                for id in (x and files or ""):gmatch("%d+") do ids[#ids + 1] = tonumber(id) end
                local wide, tall = x and math.ceil(pw / tw) or 0, x and math.ceil(ph / th) or 0
                for j = 1, tall do
                    -- the last row and column are cut from a smaller file (16, 32 ... pixels): the part that is art
                    local rowH, fileH = th, th
                    if j == tall then
                        rowH = ph % th == 0 and th or ph % th
                        fileH = 16
                        while fileH < rowH do fileH = fileH * 2 end
                    end
                    for k = 1, wide do
                        local colW, fileW = tw, tw
                        if k == wide then
                            colW = pw % tw == 0 and tw or pw % tw
                            fileW = 16
                            while fileW < colW do fileW = fileW * 2 end
                        end
                        local id = ids[(j - 1) * wide + k]
                        if id then
                            nt = nt + 1
                            local t = glowTex[nt]
                            if not t then t = glow:CreateTexture(nil, "ARTWORK"); glowTex[nt] = t end
                            t:SetTexture(id)
                            t:SetTexCoord(0, colW / fileW, 0, rowH / fileH)
                            t:SetSize(colW * s, rowH * s)
                            t:ClearAllPoints()
                            t:SetPoint("TOPLEFT", glow, "TOPLEFT", (x + tw * (k - 1)) * s, -(y + th * (j - 1)) * s)
                            t:SetBlendMode("BLEND")
                            t:SetDesaturated(true)
                            t:SetVertexColor(GLOW[1], GLOW[2], GLOW[3], GLOW[4])
                            t:Show()
                        end
                    end
                end
            end
        end
    end
    for i, at in ipairs(spots) do
        local mx, my = strsplit(",", at)
        mx, my = tonumber(mx), tonumber(my)
        local fs = glowText[i]
        if not fs then
            fs = glow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            local font, size = fs:GetFont()
            if font then fs:SetFont(font, size or 12, "OUTLINE") end
            fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1, -1)
            glowText[i] = fs
        end
        table.sort(names[at])
        fs:SetText(table.concat(names[at], "\n"))
        fs:ClearAllPoints(); fs:SetPoint("CENTER", glow, "TOPLEFT", (mx or 0) * s, -(my or 0) * s)
        fs:Show()
    end
end

local function releaseAll()
    for _, list in pairs(own) do for _, pin in ipairs(list) do pin:Hide() end end
    hideGlow()
end

local function addQuestPins(map, zone)
    local level = UnitLevel("player") or 1
    local classBit = 2 ^ ((select(3, UnitClass("player")) or 1) - 1)
    local d = zoneData(zone)
    local spots, order = {}, {}
    local function spot(x, y, turnin, who)
        local k = ("%s:%.0f:%.0f"):format(turnin and "t" or "g", x * 2, y * 2) -- one pin per NPC, not per quest
        if not spots[k] then
            spots[k] = { x = x, y = y, turnin = turnin, who = who, quests = {} }
            order[#order + 1] = k
        end
        return spots[k]
    end
    local seen = {}
    -- titles in the quest log or already handed in: WoW: Forever gives some quests in several copies (one per race
    -- or class), and taking one leaves the others on offer to nobody
    local taken = {}
    local okN, n = pcall(function() return C_QuestLog.GetNumQuestLogEntries() end)
    for i = 1, okN and tonumber(n) or 0 do
        local ok, info = pcall(C_QuestLog.GetInfo, i)
        if ok and type(info) == "table" and info.title and not info.isHeader then taken[info.title:lower()] = true end
    end
    for id in pairs(ns.char.done or {}) do
        local qi = M.QuestInfo(id)
        if qi and type(qi.t) == "string" then taken[qi.t:lower()] = true end
    end
    local function consider(q)
        if not q.id or seen[q.id] then return end
        seen[q.id] = true
        if flagged(q.id) or inLog(q.id) then return end
        if type(q.t) == "string" and taken[q.t:lower()] then return end
        -- one of a group of which only one can be done (Little Pamela or Sister Pamela): gone once you took another
        if ns.Journal and ns.Journal.SiblingTaken and ns.Journal.SiblingTaken(q.id) then return end
        -- a breadcrumb (Rejold's New Brew), or a "speak with" step that leads to another quest: the game stops offering
        -- it once the quest it leads to is taken or done
        local l = ns.Lore or {}
        local to = (l.breadcrumb and l.breadcrumb[q.id]) or (l.leadsTo and l.leadsTo[q.id])
        if to and (flagged(to) or inLog(to)) then return end
        -- a new Forever quest nobody has seen the level of: it may need a higher level, an earlier quest or another
        -- class, so it only shows once the game has offered it to this character
        if not (q.lvl and q.lvl > 0) and ns.IsNew(q.id) and not (ns.char.offered or {})[q.id] then return end
        if q.min and q.min > level then return end
        if q.lvl and q.lvl > 0 and q.lvl < level - 7 then return end -- long outgrown: keeps the map calm
        if q.lvl and q.lvl > level + 5 then return end                -- far too hard for now (some have no real minimum)
        if not (raceFits(q.races) and fits(q.classes, classBit)) then return end
        -- a profession's own quest ("Camping 101: Mining"): only for those who have it
        local prof = ns.Lore and ns.Lore.optional and ns.Lore.optional[q.id]
        if type(prof) ~= "string" then prof = type(q.t) == "string" and q.t:match("^Camping 101: (.+)$") end -- other copies of it
        if type(prof) == "string" and ns.Journal and ns.Journal.HasProfession and not ns.Journal.HasProfession(prof) then return end
        -- what must come first: any one of the quests before it (done, or in the log for a negative one)
        if q.prevs then
            local open = false
            for _, p in ipairs(q.prevs) do
                if (p > 0 and flagged(p)) or (p < 0 and inLog(-p)) then open = true break end
            end
            if not open then return end
        end
        table.insert(spot(q.x, q.y, false, personName(q.id, "giverOf")).quests, q)
    end
    for _, q in ipairs(d.givers) do consider(q) end
    -- new Forever quests this account found itself, before the next release ships them
    local side = UnitFactionGroup("player")
    for id, o in pairs(ns.db.offers or {}) do
        if o.zone == zone and o.x and (not o.side or o.side == side) then
            -- class letters ("Glyphic Parchment" is a mage's) only show for that class
            local letter = o.t and (ns.Lore.classLetters or {})[o.t:match("^(%S+)")]
            consider({ id = id, lvl = o.lvl, min = o.lvl and math.max(1, o.lvl - 4), classes = letter, x = o.x, y = o.y, t = o.t or "?" })
        end
    end
    -- (where to hand in a finished quest: the game's own map already shows a "?" there)
    for _, k in ipairs(order) do
        local s = spots[k]
        acquire(QTEMPLATE, s, s.x / 100, s.y / 100)
    end
end

-- ---------------------------------------------------------------- story map
-- Zone maps get a small panel with the zone's chapters and a book where a started chapter continues; continent
-- maps show how many chapters you have found in each zone. No spoilers: chapters you haven't started are only
-- counted, never named, and the next step names who to talk to, not the quest.
local NTEMPLATE = "ChronicleNextPinTemplate"
local READY, WAITING = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12|t", "|TInterface\\RaidFrame\\ReadyCheck-Waiting:12|t"

local byZone
local function zoneArcs(zone)
    if not byZone then
        byZone = {}
        for _, a in ipairs((ns.Lore and ns.Lore.arcs) or {}) do
            local z = a.zone or ""
            byZone[z] = byZone[z] or {}
            table.insert(byZone[z], a)
        end
    end
    return byZone[zone] or {}
end

-- this character's story in a zone: started chapters (from the journal) and how many more there are to find
local function startedChapters()
    local started = {}
    for _, ch in ipairs(ns.Journal.BuildChapters()) do started[ch.key] = ch end
    return started
end

local function zoneStory(zone, started)
    started = started or startedChapters()
    local s = { zone = zone, chapters = {}, hidden = 0, done = 0 }
    for _, a in ipairs(zoneArcs(zone)) do
        local ch = started["arc:" .. a.id]
        if ch then
            s.chapters[#s.chapters + 1] = { ch = ch, arc = a }
            if ch.done >= (ch.total or #ch.entries) then s.done = s.done + 1 end
        elseif ns.Journal.ArcForMe(a) then
            -- a chapter not found yet counts as the journal counts it: only with a quest this character can take
            -- (thanks Azerail: Kamari's leatherworking quest showed as a chapter to discover to everyone)
            local first = ns.Journal.StillToDo(a.quests)[1]
            if first then
                s.hidden = s.hidden + 1
                -- Show what's left: where each undiscovered chapter starts (lowest level first)
                -- (only what you can take now or soon: a level 55 chain in Brill isn't for a level 10 character)
                local need = first.min and first.min > 0 and first.min or first.lvl or 0
                if ns.settings.showLeft and need <= (UnitLevel("player") or 1) + 2 then
                    s.starts = s.starts or {}; table.insert(s.starts, first)
                end
            end
        end
    end
    if s.starts then table.sort(s.starts, function(x, y) return (x.lvl or 99) < (y.lvl or 99) end) end
    if ns.settings.hideUnfound then s.hidden, s.starts = 0, nil end -- nothing about what isn't found yet
    s.total = #s.chapters + s.hidden
    return s
end

-- "? [12] Title  - Giver" lines for the undiscovered chapters' first quests
local function startLines(s, max)
    local out = {}
    for i, q in ipairs(s.starts or {}) do
        if i > max then
            out[#out + 1] = "|cffaaaaaa" .. (L["and %d more"]):format(#s.starts - max) .. "|r"
            break
        end
        local line, who = ns.Journal.ToDoLine(q)
        out[#out + 1] = "|cffffd100?|r " .. line .. (who and ("  |cffaaaaaa" .. q.giver .. "|r") or "")
    end
    return out
end

local function storyTooltip(owner, s, hint)
    if owner then GameTooltip:SetOwner(owner, "ANCHOR_RIGHT") end
    GameTooltip:AddLine(ns.zoneLocal(s.zone))
    for _, c in ipairs(s.chapters) do
        local total = c.ch.total or #c.ch.entries
        local finished = c.ch.done >= total
        GameTooltip:AddDoubleLine((finished and READY or WAITING) .. " " .. c.ch.title, ("%d/%d"):format(c.ch.done, total),
            1, 1, 1, 0.8, 0.8, 0.8)
    end
    if s.starts then
        GameTooltip:AddLine(L["Chapters to discover"], 0.6, 0.6, 0.6)
        for _, line in ipairs(startLines(s, 8)) do GameTooltip:AddLine(line, 1, 1, 1) end
    elseif s.hidden > 0 then
        GameTooltip:AddLine(s.hidden == 1 and L["1 chapter still to discover"] or (s.hidden .. L[" chapters still to discover"]), 0.6, 0.6, 0.6)
    end
    if hint then GameTooltip:AddLine(hint, 0.6, 0.6, 0.6) end
    GameTooltip:Show()
end

---@class ChronicleNextPinMixin: MapCanvasPinMixin
---@field Icon Texture
---@field Glow Texture
---@field step table
ChronicleNextPinMixin = CreateFromMixins and MapCanvasPinMixin and CreateFromMixins(MapCanvasPinMixin) or {}
function ChronicleNextPinMixin:OnLoad()
    if self.UseFrameLevelType then self:UseFrameLevelType(storyLevel) end
    self:SetScalingLimits(1, 1.0, 1.2)
end
function ChronicleNextPinMixin:SetPassThroughButtons() end
function ChronicleNextPinMixin:CheckMouseButtonPassthrough() end
function ChronicleNextPinMixin:OnAcquired(step, x, y)
    self.step = step
    self:SetPosition(x, y)
end
function ChronicleNextPinMixin:OnMouseEnter()
    local st = self.step
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L["The story continues"])
    GameTooltip:AddLine(st.ch.title, 1, 1, 1)
    if st.who then GameTooltip:AddLine((L["Speak with %s"]):format(st.who), 0.8, 0.8, 0.8) end
    GameTooltip:AddLine(L["Click to open the chapter"], 0.6, 0.6, 0.6)
    GameTooltip:Show()
end
function ChronicleNextPinMixin:OnMouseLeave() GameTooltip:Hide() end
function ChronicleNextPinMixin:OnClick(button)
    if button and button ~= "LeftButton" then return end
    ns.Journal.Open(self.step.ch.key)
end

-- the next quest of each started, unfinished chapter: its giver, if it stands in this zone. What is left goes by the
-- journal's rules: nothing once the chapter is finished or while one of its quests is in your log, and only a quest
-- this character can take, not another class's or race's, a profession's own or a breadcrumb (thanks Azerail: a
-- warlock's finished Burning Blade still pointed at Zureetha's Vile Familiars, which Ruzan gives warlocks instead)
local function addNextPins(map, s)
    local l = ns.Lore or {}
    for _, c in ipairs(s.chapters) do
        local busy = c.ch.done >= (c.ch.total or #c.ch.entries)
        for _, e in ipairs(c.ch.entries) do if e.state == "active" then busy = true end end
        local q = not busy and ns.Journal.StillToDo(c.arc.quests)[1]
        local at = q and ns.StepAt(q.id)
        if at and l.stepZones[at[1]] == s.zone then
            acquire(NTEMPLATE, { ch = c.ch, who = personName(q.id, "giverOf") }, at[2] / 100, at[3] / 100)
        end
    end
end

-- continent maps: hover a zone to see its story (no labels cluttering the map)
local hover = CreateFrame("Frame")
hover:Hide()
local hoverZone, hoverWait = nil, 0
hover:SetScript("OnUpdate", function(self, elapsed)
    hoverWait = hoverWait - elapsed
    if hoverWait > 0 then return end
    hoverWait = 0.1
    local map = self.map
    if not (map and map:IsShown()) then self:Hide() return end
    local sc = map.ScrollContainer
    local zone, owner = nil, sc or map
    if sc and sc:IsMouseOver() and sc.GetNormalizedCursorPosition then
        local x, y = sc:GetNormalizedCursorPosition()
        local ok, info = pcall(C_Map.GetMapInfoAtPosition, map:GetMapID(), x, y)
        if ok and info and info.mapID ~= map:GetMapID() then zone = ns.zoneEN(info.name) end
    end
    if zone == hoverZone then return end
    hoverZone = zone
    if GameTooltip:GetOwner() == owner then GameTooltip:Hide() end
    if not zone then return end
    if GameTooltip:IsShown() and GameTooltip:GetOwner() ~= owner then return end -- a pin's tooltip is showing
    local s = zoneStory(zone)
    if s.total == 0 then return end
    GameTooltip:SetOwner(owner, "ANCHOR_CURSOR")
    storyTooltip(nil, s)
end)

local function watchHover(map)
    hover.map, hoverZone = map, nil
    hover:Show()
end

-- zone maps: a small panel in the corner with the zone's story
local panel, showPanel
local function storyPanel()
    if panel then return panel end
    local host = WorldMapFrame.ScrollContainer or WorldMapFrame
    local p = CreateFrame("Frame", nil, ns.Overlay(host), "BackdropTemplate")
    p:SetPoint("TOPLEFT", host, "TOPLEFT", 44, -8) -- right of the map's own corner button, never on it
    p:SetSize(250, 60)
    p:SetFrameStrata("HIGH")
    p:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    p:SetBackdropColor(0.06, 0.05, 0.04, 0.85)
    p:SetBackdropBorderColor(0.55, 0.45, 0.25, 1)
    -- the quest log's own dark background behind the text, where the client has it
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("QuestLog-main-background") then
        local bg = p:CreateTexture(nil, "BACKGROUND")
        bg:SetAtlas("QuestLog-main-background"); bg:SetPoint("TOPLEFT", 2, -2); bg:SetPoint("BOTTOMRIGHT", -2, 2)
        p:SetBackdropColor(0, 0, 0, 0)
    end
    -- the new windows' diamond-metal border where the client has it: a little more room inside for it
    -- the quest log's own frame first (the same as the story-so-far page beside the log), else the diamond metal
    if C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("QuestLog-frame") then
        local rim = p:CreateTexture(nil, "ARTWORK", nil, -1)
        rim:SetAtlas("QuestLog-frame"); rim:SetPoint("TOPLEFT", -3, 3); rim:SetPoint("BOTTOMRIGHT", 3, -3)
        p.fancy = true
    else
        p.fancy = ns.FancyBorder(p) ~= nil
    end
    local pad = p.fancy and 5 or 0
    if p.fancy then p:SetBackdropBorderColor(0, 0, 0, 0) end
    -- a small +/- button folds the panel; clicking the title does the same
    p.fold = p:CreateTexture(nil, "OVERLAY")
    p.fold:SetSize(14, 14); p.fold:SetPoint("TOPLEFT", 8 + pad, -7 - pad)
    p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    p.title:SetPoint("LEFT", p.fold, "RIGHT", 4, 0); p.title:SetPoint("RIGHT", p, "RIGHT", -8 - pad, 0)
    p.title:SetJustifyH("LEFT")
    local toggle = CreateFrame("Button", nil, p)
    toggle:SetPoint("TOPLEFT", p.fold, "TOPLEFT", -3, 3); toggle:SetPoint("BOTTOMRIGHT", p.title, "BOTTOMRIGHT", 4, -3)
    toggle:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight", "ADD")
    toggle:GetHighlightTexture():ClearAllPoints(); toggle:GetHighlightTexture():SetAllPoints(p.fold)
    toggle:SetScript("OnClick", function()
        ns.db.storyPanelCollapsed = not ns.db.storyPanelCollapsed or nil
        if p.story then showPanel(p.story) end
    end)
    p.body = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.body:SetPoint("TOPLEFT", p.fold, "BOTTOMLEFT", 0, -5); p.body:SetPoint("RIGHT", -8 - pad, 0)
    p.body:SetJustifyH("LEFT"); p.body:SetSpacing(3)
    p.play = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    p.play:SetSize(104, 20); ns.FitButton(p.play); p.play:SetPoint("BOTTOMLEFT", 6 + pad, 6 + pad)
    p.play:SetScript("OnClick", function(b)
        if ns.Voice.Owner() == b then ns.Voice.Stop() else ns.Voice.PlayQueue(b.keys or {}, b) end
    end)
    p.open = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    p.open:SetSize(70, 20); ns.FitButton(p.open); p.open:SetPoint("LEFT", p.play, "RIGHT", 4, 0)
    p.open:SetText(L["Journal"])
    p.open:SetScript("OnClick", function(b) if b.key then ns.Journal.Open(b.key) end end)
    panel = p
    return p
end

local function plural(n, one, many) return n == 1 and ("1 " .. one) or (n .. " " .. many) end
local MAX_LINES = 7

function showPanel(s)
    local p = storyPanel()
    p.story = s
    local going, finished = {}, 0
    for _, c in ipairs(s.chapters) do
        local total = c.ch.total or #c.ch.entries
        if c.ch.done >= total then finished = finished + 1 else going[#going + 1] = c end
    end
    -- closest to done first
    table.sort(going, function(a, b)
        local fa = a.ch.done / math.max(1, a.ch.total or #a.ch.entries)
        local fb = b.ch.done / math.max(1, b.ch.total or #b.ch.entries)
        if fa ~= fb then return fa > fb end
        return a.ch.title < b.ch.title
    end)
    local collapsed = ns.db.storyPanelCollapsed
    p.fold:SetTexture(collapsed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
    p.title:SetText((L["The story of %s"]):format(ns.zoneLocal(s.zone)))
    local lines = {}
    if collapsed then
        local bits = {}
        if #going > 0 then bits[#bits + 1] = #going .. L[" in progress"] end
        if finished > 0 then bits[#bits + 1] = finished .. L[" finished"] end
        if s.hidden > 0 then bits[#bits + 1] = s.hidden .. L[" to discover"] end
        lines[1] = "|cffaaaaaa" .. table.concat(bits, "  ·  ") .. "|r"
    else
        for i, c in ipairs(going) do
            if i > MAX_LINES then
                lines[#lines + 1] = "|cffaaaaaa" .. plural(#going - MAX_LINES, L["more chapter"], L["more chapters"]) .. L[" in the journal|r"]
                break
            end
            lines[#lines + 1] = (L["%s %s  |cffaaaaaa%d/%d|r"]):format(WAITING, c.ch.title, c.ch.done, c.ch.total or #c.ch.entries)
        end
        if finished > 0 then lines[#lines + 1] = READY .. " " .. plural(finished, L["chapter finished"], L["chapters finished"]) end
        if s.starts then
            lines[#lines + 1] = "|cff999999" .. L["Chapters to discover"] .. "|r"
            for _, line in ipairs(startLines(s, 5)) do lines[#lines + 1] = line end
        elseif s.hidden > 0 then
            lines[#lines + 1] = "|cff999999" .. plural(s.hidden, L["chapter"], L["chapters"]) .. L[" still to discover|r"]
        end
    end
    p.body:SetText(table.concat(lines, "\n"))
    local keys = ns.Journal.ZoneStoryKeys and ns.Journal.ZoneStoryKeys(s.zone) or {}
    p.play.keys = keys
    p.play:SetText(ns.Voice.Owner() == p.play and L["Stop"] or L["Play story"])
    p.play:SetEnabled(#keys > 0 or ns.Voice.Owner() == p.play)
    local first = going[1] or s.chapters[1]
    p.open.key = first and first.ch.key
    local buttons = not collapsed and #s.chapters > 0
    p.play:SetShown(buttons)
    p.open:SetShown(buttons and p.open.key ~= nil)
    p:SetHeight(p.title:GetStringHeight() + p.body:GetStringHeight() + (buttons and 46 or 20) + (p.fancy and 10 or 0))
    p:Show()
end

-- Voice.lua calls this when something starts or stops talking: keep the panel's Play/Stop button honest
function M.OnVoiceChanged()
    if panel and panel:IsShown() then
        local mine = ns.Voice.Owner() == panel.play
        panel.play:SetText(mine and L["Stop"] or L["Play story"])
        panel.play:SetEnabled(mine or #(panel.play.keys or {}) > 0)
    end
end

-- data provider: which chapters to show on the map being viewed
local provider

local function refresh(self)
    local map = self:GetMap()
    ownMap = map
    releaseAll()
    hover:Hide()
    if panel then panel:Hide() end
    if not (ns.settings and ns.char) then return end
    local info = C_Map.GetMapInfo(map:GetMapID())
    if not info then return end
    local zone = ns.zoneEN(info.name)
    -- the panel and the books are separate options: some want the list without the pins
    if (ns.settings.storyPanel ~= false or ns.settings.mapPins) and Enum and Enum.UIMapType then
        local ok, err = pcall(function()
            if info.mapType == Enum.UIMapType.Continent then
                if ns.settings.storyPanel ~= false then watchHover(map) end
            elseif info.mapType == Enum.UIMapType.Zone then
                local s = zoneStory(zone)
                if s.total > 0 then
                    if ns.settings.storyPanel ~= false then showPanel(s) end
                    if ns.settings.mapPins then addNextPins(map, s) end
                end
            end
        end)
        if not ok and ns.settings.debug then ns.pr("debug: story map: " .. tostring(err)) end
    end
    if ns.settings.questMarkers and not questieRunning() then
        local ok, err = pcall(addQuestPins, map, zone)
        if not ok and ns.settings.debug then ns.pr("debug: quest markers: " .. tostring(err)) end
    end
    -- the places not found yet glow: their own switch, in the map's filter menu and the options (the user: "have this as
    -- part of the map filter") or Show on map; never with Hide what I haven't found; places are told by the voices, so
    -- not with Journal only
    if Enum and Enum.UIMapType and info.mapType == Enum.UIMapType.Zone
            and (ns.settings.placeGlow ~= false or shownFor == zone)
            and not ns.settings.hideUnfound and not ns.settings.journalOnly then
        local ok, err = pcall(addPlaceGlow, map, zone)
        if not ok and ns.settings.debug then ns.pr("debug: place glow: " .. tostring(err)) end
    end
    if not ns.settings.mapPins then return end
    local pins = {}
    for _, a in ipairs((ns.Lore and ns.Lore.arcs) or {}) do
        if a.pin and a.pin[1] == zone then pins["arc:" .. a.id] = a.pin end
    end
    for _, ch in ipairs(ns.Journal.BuildChapters()) do
        local pin = pins[ch.key]
        if pin then acquire(TEMPLATE, ch, pin[2] / 100, pin[3] / 100) end
    end
end

-- the world map's own Map Filter menu: Chronicle's map options, added the way the game's menus allow addons to
table.insert(ns.onLogin, function()
    if not (Menu and Menu.ModifyMenu) then return end
    pcall(Menu.ModifyMenu, "MENU_WORLD_MAP_TRACKING", function(_, root)
        -- a controller: nothing of ours in the game's menus (Core.lua's ns.PadMenus); all four are in Chronicle's options
        if ns.PadMenus and ns.PadMenus() then return end
        if not (root and root.CreateCheckbox) then return end
        local function toggle(key, default)
            return function() if ns.settings[key] == nil then return default end return ns.settings[key] and true or false end,
                function()
                    local on = ns.settings[key]
                    if on == nil then on = default end
                    ns.settings[key] = not on
                    M.Refresh()
                end
        end
        root:CreateDivider()
        root:CreateTitle("Chronicle")
        local get, set = toggle("mapPins", true)
        root:CreateCheckbox(L["Story pins"], get, set)
        get, set = toggle("storyPanel", true)
        root:CreateCheckbox(L["Story panel"], get, set)
        get, set = toggle("questMarkers", false)
        root:CreateCheckbox(L["Quest givers (!)"], get, set)
        get, set = toggle("placeGlow", false)
        root:CreateCheckbox(L["Places to find"], get, set)
    end)
end)

function M.Refresh()
    if provider and provider:GetMap() then refresh(provider) end
end

table.insert(ns.onLogin, function()
    if not (WorldMapFrame and WorldMapFrame.AddDataProvider and MapCanvasDataProviderMixin) then return end
    provider = CreateFromMixins(MapCanvasDataProviderMixin)
    provider.RefreshAllData = refresh
    provider.RemoveAllData = function(self)
        releaseAll()
        if panel then panel:Hide() end
    end
    provider.OnHide = function() shownFor = nil end -- the map closed: Show on map's places with it
    local ok, err = pcall(WorldMapFrame.AddDataProvider, WorldMapFrame, provider)
    if not ok then provider = nil; ns.pr(L["map pins are not available in this client: "] .. tostring(err)) end
end)

-- quests accepted, finished or handed in change the markers; the log updates in bursts, so wait a moment
local pendingRefresh
local qev = CreateFrame("Frame")
for _, e in ipairs({ "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE", "PLAYER_LEVEL_UP" }) do pcall(qev.RegisterEvent, qev, e) end
qev:SetScript("OnEvent", function(_, event)
    if pendingRefresh or not ns.settings then return end
    -- the story panel and pins change when a quest is taken, handed in or a level is reached; objective progress
    -- (QUEST_LOG_UPDATE, every kill) only matters to the markers, and a refresh would close a pin's tooltip each time
    if event == "QUEST_LOG_UPDATE" and not ns.settings.questMarkers then return end
    pendingRefresh = true
    C_Timer.After(1, function()
        pendingRefresh = false
        if WorldMapFrame and WorldMapFrame:IsShown() then M.Refresh() end
    end)
end)
