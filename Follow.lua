-- Chronicle / Follow: while a quest page or a greeting is read aloud, the sentence being read is lit in the game's own
-- quest or talk window, so you can see where the voice is (the speaker window leaves the words out while that window
-- shows them). The light is our own, laid behind the words: the game's text is only looked at, never changed.
local _, ns = ...
local F = {}
ns.Follow = F

-- ---------------------------------------------------------------- when each sentence is read
-- how long the voice stops after a sentence, and at a comma or the like, in letters (measured on 54 recordings)
local STOP, COMMA = 10, 6
local SHORT = 12 -- a sentence with fewer letters ("Hm. Well...") goes with its neighbour: the light would only blink

-- The page in the pieces the voices take turns in: { first, last, narrator }. The narrator reads the directions
-- (<She looks at the letter.>); the little ones (<grin>) are for the eye only and stay in the piece around them. On a
-- page of quotes it is the other way round: the narrator reads what stands outside them.
---@param text string
---@param quotes boolean
---@return table[]
local function pieces(text, quotes)
    local out, from, i = {}, 1, 1
    local function add(a, b, narrator)
        if not text:sub(a, b):find("[%w\128-\255]") then return end
        local last = out[#out]
        if quotes and last and last[3] == narrator then last[2] = b else out[#out + 1] = { a, b, narrator } end
    end
    while true do
        local s, e, inside = text:find(quotes and '"([^"]*)"?' or "<([^<>\n]+)>", i)
        if not s then break end
        local _, words = inside:gsub("%S+", "")
        if quotes or words >= 3 then
            add(from, s - 1, quotes)
            add(s, e, not quotes)
            from = e + 1
        end
        i = e + 1
    end
    add(from, #text, quotes)
    return out
end

-- The sentences of one piece, added to out as { from, to, size }. One ends at its . ! or ? (and what closes it) before a
-- space, unless a small letter follows ("Well... you see"), and at the end of a line.
local function sentences(text, first, last, out)
    local from, open = nil, nil -- open: the sentence before stands in the same paragraph
    local function add(to, paragraph)
        local said = text:sub(from, to):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("<%S+%s?%S*>", "")
            :gsub("%*[^%*\n]+%*", "")
        if not said:find("[%w\128-\255]") then return end -- nobody reads it: the light stays where it is
        local _, commas = said:gsub("[,;:%-]%-*%s", "")
        local _, dots = said:gsub("%.%.%.", "")
        local size = #said + COMMA * (commas + dots) + STOP
        local prev = open and out[#out]
        if prev and (prev.letters < SHORT or paragraph and #said < SHORT) then
            prev.to, prev.size, prev.letters = to, prev.size + size, prev.letters + #said
        else
            out[#out + 1] = { from = from, to = to, size = size, letters = #said }
        end
        open = not paragraph
    end
    from = text:find("%S", first)
    if not from or from > last then return end
    for a, b in text:sub(1, last):gmatch("()%s+()") do
        if a > from and b <= last then
            local line = text:sub(a, b - 1):find("\n", 1, true)
            if line or (text:sub(math.max(from, a - 5), a - 1):find("[%.!%?][\"'%)%]>\128-\255]*$") and not text:find("^%l", b)) then
                add(a - 1, line ~= nil)
                from = b
            end
        end
    end
    local to = text:sub(1, last):find("%s*$") - 1
    if to >= from then add(to, true) end
end

-- When each sentence of a page is read: { { from, to, at }, ... }, from and to its place in the text, at in seconds. The
-- voice pack knows a line's length, and for one in more than one voice when each of them begins (turns: "0.0,4.64,
-- Narrator|4.99,16.83,Wizbang Cranktoggle"); within that, a sentence takes its share of the letters.
---@param text string
---@param length number
---@param turns string?
---@return table[]
function F.Sentences(text, length, turns)
    local list = {}
    local function share(first, t0, t1) -- the sentences from this one on fill the time from t0 to t1
        local total, before = -STOP, 0
        for i = first, #list do total = total + list[i].size end
        for i = first, #list do
            list[i].at = t0 + (t1 - t0) * before / math.max(total, 1)
            before = before + list[i].size
        end
    end
    local times = {}
    for from, to, name in (turns or ""):gmatch("([%d%.]+),([%d%.]+),([^|]+)") do
        times[#times + 1] = { tonumber(from), tonumber(to), name == "Narrator" }
    end
    for _, quotes in ipairs(#times > 1 and { false, true } or {}) do
        local got = pieces(text, quotes)
        local same = #got == #times
        for i, p in ipairs(got) do same = same and p[3] == times[i][3] end
        if same then
            for i, p in ipairs(got) do
                local first = #list + 1
                sentences(text, p[1], p[2], list)
                share(first, times[i][1], times[i][2])
            end
            return list
        end
    end
    sentences(text, 1, #text, list)
    share(1, 0, length)
    return list
end

-- ---------------------------------------------------------------- the light in the game's window
-- The text of each page in the game's quest window, and what holds it there (the quest log borrows the quest's own text)
local PAGES = {
    detail = { "QuestInfoDescriptionText", "QuestDetailScrollChildFrame" },
    progress = { "QuestProgressText", "QuestProgressScrollChildFrame" },
    complete = { "QuestInfoRewardText", "QuestRewardScrollChildFrame" },
    greeting = { "GreetingText", "QuestGreetingScrollChildFrame" },
}

-- the text on screen that a line reads
local function shownText(key)
    local kind = key:match("^q%d+:(%l+)") or "greeting"
    local page = PAGES[kind]
    local fs = page and _G[page[1]]
    if fs and fs:IsVisible() and fs:GetParent() == _G[page[2]] then return fs end
    -- the talk window is a list, and one of its rows holds the greeting
    local panel = kind == "greeting" and GossipFrame and GossipFrame:IsVisible() and GossipFrame.GreetingPanel
    local box = panel and panel.ScrollBox
    for _, row in ipairs(box and box.GetFrames and box:GetFrames() or {}) do
        if row.GreetingText and row.GreetingText:IsVisible() then return row.GreetingText end
    end
end

local FADE = 0.2
-- a warm light added to what is behind the words, so it shows on the game's parchment and on a dark skin alike
local RED, GREEN, BLUE, STRENGTH = 1, 0.8, 0.4, 0.2
local lights = { { alpha = 0 }, { alpha = 0 } } -- this sentence's, a texture for each line, and the one before it going out
local lit -- which of the two is on
local cur = {} -- the page being read: key, fs, text, list (its sentences) and i, the one that is lit

local function dark() -- at once: another page, or none
    for _, set in ipairs(lights) do
        set.alpha = 0
        for _, t in ipairs(set) do t:Hide() end
    end
    lit = nil
end

local function light(fs, s)
    lit = lit == 1 and 2 or 1
    local set = lights[lit]
    set.alpha = 0
    for _, t in ipairs(set) do t:Hide() end
    local parent, n = fs:GetParent(), 0
    -- one area for each line the sentence runs over, from the text's bottom left corner; the end is the place after it
    for _, a in ipairs(fs:CalculateScreenAreaFromCharacterSpan(s.from, s.to + 1) or {}) do
        if a.width > 1 then
            n = n + 1
            local t = set[n] or parent:CreateTexture(nil, "BACKGROUND", nil, -8)
            set[n] = t
            t:SetParent(parent); t:SetDrawLayer("BACKGROUND", -8) -- under the words, and it scrolls with them
            t:SetColorTexture(RED, GREEN, BLUE, STRENGTH); t:SetBlendMode("ADD")
            t:ClearAllPoints()
            t:SetPoint("BOTTOMLEFT", fs, "BOTTOMLEFT", a.left - 2, a.bottom)
            t:SetPoint("TOPRIGHT", fs, "BOTTOMLEFT", a.left + a.width + 2, a.bottom + a.height)
            t:SetAlpha(0); t:Show()
        end
    end
end

local driver = CreateFrame("Frame")
driver:Hide()

local function follow(elapsed)
    local V = ns.Voice
    local key = V.PlayingKey()
    if key then
        local fs = ns.settings.followText and V.OnScreen(key) and shownText(key) or nil
        local text = fs and fs:GetText()
        if text and canaccessvalue and not canaccessvalue(text) then text = nil end
        if key ~= cur.key or fs ~= cur.fs or text ~= cur.text then
            dark()
            local entry = text and V.Get(key)
            cur = { key = key, fs = fs, text = text, length = entry and entry.d or 0 }
            cur.list = entry and F.Sentences(text, cur.length, entry.s) or {}
        end
    end
    local at, i = key and V.PlayingFor(), nil
    if at and at < cur.length and cur.list[1] then
        i = 1
        while cur.list[i + 1] and at >= cur.list[i + 1].at do i = i + 1 end
    end
    if i ~= cur.i then
        cur.i = i
        if i then light(cur.fs, cur.list[i]) else lit = nil end
    end
    local left = false
    for n, set in ipairs(lights) do
        local goal = n == lit and 1 or 0
        if set.alpha ~= goal then
            local by = elapsed / FADE
            set.alpha = goal == 1 and math.min(1, set.alpha + by) or math.max(0, set.alpha - by)
            for _, t in ipairs(set) do
                t:SetAlpha(set.alpha)
                if set.alpha == 0 then t:Hide() end
            end
        end
        left = left or set.alpha > 0
    end
    if not key and not left then cur = {}; driver:Hide() end -- the voice is done and the last light is out
end

driver:SetScript("OnUpdate", function(self, elapsed)
    local ok, err = pcall(follow, elapsed)
    if ok then return end
    pcall(dark) -- never an error at every frame: no light for this line
    self:Hide()
    if ns.settings.debug then ns.pr("debug: follow error: " .. tostring(err)) end
end)

table.insert(ns.onLogin, function()
    hooksecurefunc(ns.Voice, "UpdateQuestButton", function() -- every change in what plays goes through it
        if ns.Voice.IsPlaying() then driver:Show() end
    end)
end)
