-- Chronicle / Books: the narrator reads letters, books and plaques (a letter signed by someone with a voice of their
-- own is read by them, which the voice packs say: nothing to do here). Each page ships a short phrase
-- (Data\Lore.lua "books") matched against the page on screen; pages nobody has voiced yet are recorded.
local _, ns = ...
local L = ns.L
local B = {}
ns.Books = B

local norm = function(s)
    -- a page written as HTML (the military ranks books): its words only, as the data's phrases are made
    if s:find("<[Hh][Tt][Mm][Ll]>") then s = s:gsub("<[^>]*>", " ") end
    return " " .. s:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[^%a]+", " ") .. " "
end

-- A page's key ends in its page number; the rest of the key is its book (another race's letter under the same title is
-- another book).
local function pageOf(key) return type(key) == "string" and tonumber(key:match(":(%d+)$")) or nil end
local function bookOf(key) return type(key) == "string" and key:match("^(.+):%d+$") or nil end

-- A page that stops in the middle of a sentence, which goes on at the top of the next one (the data says which:
-- lorekeeper.py runs_on). The voice goes straight on there: the moment between two lines sounded like the end of the
-- sentence (thanks Damokles)
function B.StopsShort(key)
    local runs = ns.Lore and ns.Lore.bookRuns
    return key ~= nil and runs ~= nil and runs[key] == true
end
function B.RunsOn(key, nextKey)
    return B.StopsShort(key) and nextKey ~= nil and bookOf(nextKey) == bookOf(key) and pageOf(nextKey) == pageOf(key) + 1
end

local reading -- the book being read aloud: { title = title, keys = { [key] = true } }, for its window to follow

-- Which voiced page is on screen: its opening, and how it ends where the data has it (a letter's signature: the same
-- letter for another race opens the same way); a page of a few words is matched whole ("=mordent evenshade":
-- Evenshade's Journal's title page never played). Pages that read the same (the journal's "<This page is missing.>",
-- until you hand in the papers) are told apart by the page number on screen, then by the version being read.
function B.PageKey(title, text, page)
    local list = ns.Lore and ns.Lore.books and ns.Lore.books[title]
    if not (list and text) then return nil end
    local shown = norm(text)
    local best, rank
    for _, item in ipairs(list) do
        if ns.Voice.PhraseMatches(shown, item[2]) and not (item[3] and not shown:find(" " .. item[3] .. " ", 1, true)) then
            local r = (page and pageOf(item[1]) == page and 2 or 0) + (reading and reading.keys[item[1]] and 1 or 0)
            if not rank or r > rank then best, rank = item[1], r end
        end
    end
    return best
end

local current -- voice key of the page on screen
local btn
local makeButton -- below: the Listen button, made the first time a book opens
local follow -- below: the book's window turns its pages with the voice

-- Voice.lua calls this whenever a line starts or ends
local function update()
    if btn then
        local has = current and ns.Voice.Get(current)
        btn:SetShown(has and true or false)
        btn:SetText((ns.Voice.PlayingKey() == current and current) and L["Stop"] or L["Listen"])
    end
    follow()
end
B.Update = update

-- DialogueUI's own book window is on (it reads books instead of the game's window)
local function dialogueBooks()
    if not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("DialogueUI")) then return false end
    local db = _G.DialogueUI_DB -- its option "BookUIEnabled", on unless the player turned it off
    return not (type(db) == "table" and db.BookUIEnabled == false)
end
local wholeBook, bookTimer
local wholePages = {} -- DialogueUI: the pages its window went through, page number -> voice key
-- which book each voiced page belongs to: a page turned in the book being read replaces it, another book waits its
-- turn (three plaques clicked one after another are all read)
local titleOf = {}
local function otherBookPlaying(title)
    local playing = ns.Voice.PlayingKey()
    return playing and playing:sub(1, 4) == "book" and titleOf[playing] ~= title
end

-- the game's book window is up with the book this line belongs to: Voice.lua keeps the speaker window out of the way
-- then (the page is on screen already), and shows it once the book is closed
function B.OnScreen(key)
    return current ~= nil and titleOf[key] ~= nil and titleOf[key] == titleOf[current] and ItemTextFrame ~= nil
        and ItemTextFrame:IsShown() and not dialogueBooks()
end

-- A book is read from the page it opens at to its end (the user, 2026-11-28, from Art's idea): most players open a
-- book and go on with their quest, so closing it doesn't stop the reading (unless "Stop when the window closes" is on),
-- the words come as subtitles in the speaker window, and while the book is up its pages turn with the voice. A page
-- turned by hand is read from there on. A book can come in versions under one title (Evenshade's Journal: its pages
-- missing until you hand in the papers, whole after; the user, 2026-12-12): the page the window turns to decides
-- which version is read on (pageDecides).

-- two versions of one book are recorded pages ("bookr:") under the same title: lorekeeper.py merge_book keeps a page
-- that reads differently as "<title>|2", and a page that reads the same only once
local function isRecorded(key) return key:sub(1, 6) == "bookr:" end

-- this page and the voiced pages after it in its book, in page order. A page this version lacks between its own pages
-- reads the same in the other version, and comes from there (Evenshade's Journal's third page, the same in both)
local function restOfBook(title, key)
    local book, from = bookOf(key), pageOf(key)
    if not (book and from) then return { key } end
    local mine, other, last = { [from] = key }, {}, from
    for _, item in ipairs(ns.Lore and ns.Lore.books and ns.Lore.books[title] or {}) do
        local k = item[1]
        local n = pageOf(k)
        if n and n > from and ns.Voice.Get(k) then
            if bookOf(k) == book then
                mine[n] = mine[n] or k
                if n > last then last = n end
            elseif isRecorded(k) and isRecorded(key) then
                other[n] = other[n] or k
            end
        end
    end
    local keys = {}
    for n = from, last do
        if mine[n] or other[n] then keys[#keys + 1] = mine[n] or other[n] end
    end
    return keys
end

local turning, turnedAt = nil, 0 -- our own page turn on its way (follow): the page it brings wasn't turned by hand

-- the book with this title is read aloud, these pages of it
local function newReading(title, keys)
    local set = {}
    for _, k in ipairs(keys) do titleOf[k] = title; set[k] = true end
    reading = { title = title, keys = set }
end

-- again: the Listen button (a page heard before, and right now, whoever is talking)
local function readFrom(title, key, again)
    if not again and ns.settings.skipHeard and ns.char.heard[key] then return end
    local keys = restOfBook(title, key)
    local before = reading
    newReading(title, keys)
    local playing = ns.Voice.PlayingKey()
    if not again and playing and (playing:sub(1, 4) ~= "book" or otherBookPlaying(title)) then
        -- someone else is talking (a quest giver, a recap, another book): the book waits its turn
        for _, k in ipairs(keys) do if not ns.Voice.Waiting(k) then ns.Voice.Enqueue(k) end end
    else
        -- nothing, or this book: from this page to the end, then whatever else was waiting (not this book's other
        -- pages, in either version: turned ahead by hand, the ones in between are skipped)
        local book = bookOf(key)
        ns.Voice.PlayFirst(keys, nil, function(k)
            return (book ~= nil and bookOf(k) == book) or (before ~= nil and before.title == title and before.keys[k] == true)
        end)
    end
end

-- the game's own book window is up with this book in it
local function windowShows(title)
    return ItemTextFrame ~= nil and ItemTextFrame:IsShown() and ItemTextGetPage ~= nil and ItemTextNextPage ~= nil
        and not dialogueBooks() and ns.clean(ItemTextGetItem and ItemTextGetItem()) == title
end

-- the window one page on (the page comes a moment later: onPage)
local function turn(key)
    turning, turnedAt = key, GetTime()
    ItemTextNextPage()
end

-- A page's words are over: the window turns to the next page before its line begins (in the moment between two
-- lines), so the page it brings decides what is read on before anything is (pageDecides). A book on screen that ends
-- here ends the reading: the pages waiting are of another, longer version.
local function pageEnded(key, at)
    if ns.Voice.PlayingKey() ~= key or ns.Voice.StartedAt() ~= at then return end -- moved on, stopped or replayed
    if not (reading and reading.keys[key] and windowShows(reading.title)) then return end
    if turning and GetTime() - turnedAt < 3 then return end -- a turn on its way
    local nextKey = ns.Voice.NextWaiting()
    if not (nextKey and reading.keys[nextKey]) then return end
    local page = ItemTextGetPage()
    if page ~= pageOf(key) or (pageOf(nextKey) or 0) <= page then return end
    if ItemTextHasNextPage and not ItemTextHasNextPage() then
        local r = reading
        reading = nil
        ns.Voice.Drop(function(k) return r.keys[k] == true end)
        return
    end
    turn(nextKey)
end

local turnTimerFor -- when the line whose end turns the page began (one timer per line)

-- while the book being read is up, its page follows the voice, one turn at a time (past a page with no voice too)
follow = function()
    local playing = ns.Voice.PlayingKey()
    local want = pageOf(playing)
    if not (reading and want and reading.keys[playing]) then return end
    local at = ns.Voice.StartedAt()
    if at and at ~= turnTimerFor then
        turnTimerFor = at
        local entry = ns.Voice.Get(playing)
        -- a page whose sentence goes on with the next one turns that much sooner: the page still comes before its line
        local sooner = B.RunsOn(playing, ns.Voice.NextWaiting()) and ns.Voice.GAP or 0
        C_Timer.After(math.max(0, (entry and entry.d or 5) - sooner - (GetTime() - at)), function() pageEnded(playing, at) end)
    end
    if turning and GetTime() - turnedAt < 3 then return end -- a turn on its way
    if not windowShows(reading.title) then return end
    local page = ItemTextGetPage()
    if not (page and page < want) or (ItemTextHasNextPage and not ItemTextHasNextPage()) then return end
    turn(playing)
end

-- The page our own turn brought decides what is read on: another version's line when the page is that version's
-- (whole where the version being read has it missing, or the other way round), nothing when the page has no voice (a
-- page nobody has shared yet: "This page is missing." isn't read over it). Before the line for the page has begun
-- (the turn as the page before ended) nothing is cut; a page that came late cuts the line that began.
local function pageDecides(title, page)
    if not (reading and reading.title == title) or ns.Voice.Paused() then return end
    local want, waiting
    local playing, nextKey = ns.Voice.PlayingKey(), ns.Voice.NextWaiting()
    if playing and reading.keys[playing] and pageOf(playing) == page then
        want = playing
    elseif nextKey and reading.keys[nextKey] and pageOf(nextKey) == page then
        want, waiting = nextKey, true
    end
    if not want or want == current then return end
    local r = reading
    local function drop(k) return r.keys[k] == true end
    if current and ns.Voice.Get(current) then
        local keys = restOfBook(title, current)
        newReading(title, keys)
        if waiting then ns.Voice.PlayNext(keys, drop) else ns.Voice.PlayFirst(keys, nil, drop) end
    else
        reading = nil
        ns.Voice.Drop(drop)
        if not waiting then ns.Voice.Skip() end -- the line that began is of a page that isn't the one on screen
    end
end

local function onPage()
    local title = ns.clean(ItemTextGetItem and ItemTextGetItem())
    local text = ns.clean(ItemTextGetText and ItemTextGetText())
    local page = ItemTextGetPage and ItemTextGetPage() or 1
    if not (title and text and text ~= "") then return end
    -- a letter written by a player (mail): private, never recorded, shared or read aloud
    local creator = ItemTextGetCreator and ns.clean(ItemTextGetCreator())
    if creator and creator ~= "" then
        current = nil
        update()
        return
    end
    makeButton()
    current = B.PageKey(title, text, page)
    if current then titleOf[current] = title end
    -- brought by our own turn following the voice: not a page turned by hand
    local ours = turning and GetTime() - turnedAt < 3 and reading and reading.title == title
    turning = nil
    if ns.settings.debug then
        ns.pr(("debug: book %q page %d -> %s"):format(title, page, current and (ns.Voice.Get(current) and current or current .. " (not voiced yet)") or "no match"))
    end
    local known = ns.Lore and ns.Lore.books and ns.Lore.books[title]
    if known and ns.char then -- the journal's Library: the books, letters and plaques this character has read
        ns.char.library = ns.char.library or {}
        ns.char.library[title] = ns.char.library[title] or time()
    end
    local count = 0
    for _ in pairs(ns.db.books or {}) do count = count + 1 end
    if not current and ns.english and ((ns.db.books or {})[title] or count < 100) then
        -- a book, letter or plaque nobody has voiced, or a page of a known one that reads differently (another
        -- race's letter under the same title, a page Blizzard rewrote): keep it for /lore share and the next release
        ns.db.books = ns.db.books or {}
        local b = ns.db.books[title] or { pages = {} }
        b.pages[page] = text
        local _, class = UnitClass("player")
        b.by = { class = ns.clean(class), name = ns.clean(UnitName("player")) }
        ns.db.books[title] = b
        if ns.settings.books and ns.settings.ttsFallback and not ours then ns.Voice.Speak(text, false) end
    elseif current and ns.settings.books and ns.Voice.Get(current) and dialogueBooks() then
        -- DialogueUI's book window turns through every page at once to keep the whole book: wait for that to settle,
        -- then read the book from its first page, in order (each page started on its own and only the last one was
        -- left; thanks Alche). The pages it went through are read, so a book in two versions under one title is read
        -- in the version on screen (Evenshade's Journal), not every page of both
        if wholeBook ~= title then wholePages = {} end
        wholeBook = title
        wholePages[page] = current
        if not bookTimer then
            bookTimer = C_Timer.NewTimer(0.4, function()
                bookTimer = nil
                local nums, keys = {}, {}
                for n in pairs(wholePages) do nums[#nums + 1] = n end
                table.sort(nums)
                for _, n in ipairs(nums) do
                    if keys[#keys] ~= wholePages[n] then keys[#keys + 1] = wholePages[n] end
                end
                wholePages = {}
                local heard = ns.char.heard
                if wholeBook ~= title or #keys == 0 or (ns.settings.skipHeard and heard[keys[1]]) then return end
                for _, k in ipairs(keys) do heard[k] = true end
                -- someone else talking (a quest giver, a recap) finishes first; the book follows
                local playing = ns.Voice.PlayingKey()
                for _, k in ipairs(keys) do titleOf[k] = title end
                if playing and (playing:sub(1, 4) ~= "book" or otherBookPlaying(title)) then
                    for _, k in ipairs(keys) do if not ns.Voice.Waiting(k) then ns.Voice.Enqueue(k) end end
                else
                    ns.Voice.PlayQueue(keys)
                end
            end)
        end
    elseif current and ns.settings.books and ns.Voice.Get(current) then
        ns.Voice.SetText(current, text)
        -- a page turned by hand is read from there on; anything else that is talking (a quest giver, a recap) is not
        -- cut off: the book waits its turn. A page counts as heard once half of it has played (Voice.lua; thanks Pylo).
        -- The page being read already (our own turn, the window showing it again) goes on as it is.
        local playing = ns.Voice.PlayingKey()
        local queued = ns.Voice.Waiting(current) and not (playing and titleOf[playing] == title)
        if not (ours or playing == current or queued) then readFrom(title, current) end
    end
    if ours then pageDecides(title, page) end
    update()
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event)
    if not ns.db then return end
    if event == "ITEM_TEXT_READY" then
        onPage()
    elseif event == "ITEM_TEXT_CLOSED" then
        local k = ns.Voice.PlayingKey()
        if ns.settings.stopOnClose and k and k:sub(1, 4) == "book" then ns.Voice.Stop() end
        current, turning = nil, nil
        -- the book goes on being read: its words come in the speaker window from here
        k = ns.Voice.PlayingKey()
        if k and k:sub(1, 4) == "book" then ns.Voice.ShowCurrent() end
    end
end)
for _, e in ipairs({ "ITEM_TEXT_READY", "ITEM_TEXT_CLOSED" }) do pcall(ev.RegisterEvent, ev, e) end

-- The Listen button on the book window. Made the first time a book opens: on newer clients the game only loads
-- that window then, so at login there was nothing to put it on (books played, but couldn't be played again).
-- It sits at the bottom right, or where you moved it (shift-drag, as on the quest window). At the top, by the page
-- number, it covered the book's own Prev button from the second page on (thanks AstroCat).
function makeButton()
    if btn or not ItemTextFrame then return end
    btn = CreateFrame("Button", nil, ns.Overlay(ItemTextFrame), "UIPanelButtonTemplate")
    btn:SetSize(70, 20); ns.FitButton(btn)
    local function place()
        local pos = ns.settings.bookBtnPos
        btn:ClearAllPoints()
        btn:SetPoint("BOTTOMRIGHT", ItemTextFrame, "BOTTOMRIGHT", pos and pos[1] or -40, pos and pos[2] or 12)
    end
    place()
    btn:SetMovable(true); btn:SetClampedToScreen(true)
    btn:RegisterForDrag("LeftButton")
    btn:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self.moving = true; self:StartMoving() end end)
    btn:SetScript("OnDragStop", function(self)
        if not self.moving then return end
        self.moving = nil
        self:StopMovingOrSizing()
        local s = self:GetEffectiveScale() / ItemTextFrame:GetEffectiveScale()
        ns.settings.bookBtnPos = { math.floor(self:GetRight() * s - ItemTextFrame:GetRight() + 0.5),
            math.floor(self:GetBottom() * s - ItemTextFrame:GetBottom() + 0.5) }
        place()
    end)
    btn:SetScript("OnClick", function()
        if current and ns.Voice.PlayingKey() == current then ns.Voice.Stop()
        elseif current and titleOf[current] then readFrom(titleOf[current], current, true) -- this page to the end
        elseif current then ns.Voice.Play(current) end
        update()
    end)
    btn:Hide()
end
table.insert(ns.onLogin, makeButton)

-- books read before the Library existed are only in "heard": put them on the shelf too (time unknown: 0, so they
-- sort after the ones read since; thanks Pylo)
table.insert(ns.onLogin, function()
    local heard, books = ns.char and ns.char.heard, ns.Lore and ns.Lore.books
    if not (heard and books) then return end
    ns.char.library = ns.char.library or {}
    -- a page shared by several titles (the same text on different objects) can't tell which one was read
    local titlesOf = {}
    for _, pages in pairs(books) do
        for _, page in ipairs(pages) do titlesOf[page[1]] = (titlesOf[page[1]] or 0) + 1 end
    end
    for title, pages in pairs(books) do
        if not ns.char.library[title] then
            for _, page in ipairs(pages) do
                if heard[page[1]] and titlesOf[page[1]] == 1 then ns.char.library[title] = 0; break end
            end
        end
    end
end)
