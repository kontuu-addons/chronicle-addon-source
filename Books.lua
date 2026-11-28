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

function B.PageKey(title, text)
    local list = ns.Lore and ns.Lore.books and ns.Lore.books[title]
    if not (list and text) then return nil end
    local shown = norm(text)
    for _, item in ipairs(list) do
        -- the opening, and how the page ends where the data has it (a letter's signature: the same letter for
        -- another race opens the same way)
        if shown:find(" " .. item[2] .. " ", 1, true) and not (item[3] and not shown:find(" " .. item[3] .. " ", 1, true)) then
            return item[1]
        end
    end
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
-- turned by hand is read from there on. A page's key ends in its page number; the rest of the key is its book (another
-- race's letter under the same title is another book).
local function pageOf(key) return type(key) == "string" and tonumber(key:match(":(%d+)$")) or nil end
local function bookOf(key) return type(key) == "string" and key:match("^(.+):%d+$") or nil end

-- this page and the voiced pages after it in its book, in page order
local function restOfBook(title, key)
    local book, from = bookOf(key), pageOf(key)
    if not (book and from) then return { key } end
    local keys, seen = {}, {}
    for _, item in ipairs(ns.Lore and ns.Lore.books and ns.Lore.books[title] or {}) do
        local k = item[1]
        if not seen[k] and bookOf(k) == book and (pageOf(k) or 0) >= from and ns.Voice.Get(k) then
            seen[k] = true
            keys[#keys + 1] = k
        end
    end
    if not seen[key] then keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return pageOf(a) < pageOf(b) end)
    return keys
end

local reading -- the book being read aloud: { title, book }, for its window to follow
local turning, turnedAt = nil, 0 -- our own page turn on its way (follow): the page it brings wasn't turned by hand

-- again: the Listen button (a page heard before, and right now, whoever is talking)
local function readFrom(title, key, again)
    if not again and ns.settings.skipHeard and ns.char.heard[key] then return end
    local keys = restOfBook(title, key)
    for _, k in ipairs(keys) do titleOf[k] = title end
    reading = { title = title, book = bookOf(key) }
    local playing = ns.Voice.PlayingKey()
    if not again and playing and (playing:sub(1, 4) ~= "book" or otherBookPlaying(title)) then
        -- someone else is talking (a quest giver, a recap, another book): the book waits its turn
        for _, k in ipairs(keys) do if not ns.Voice.Waiting(k) then ns.Voice.Enqueue(k) end end
    else
        -- nothing, or this book: from this page to the end, then whatever else was waiting (not this book's other
        -- pages: turned ahead by hand, the ones in between are skipped)
        local book = bookOf(key)
        ns.Voice.PlayFirst(keys, nil, function(k) return book ~= nil and bookOf(k) == book end)
    end
end

-- while the book being read is up, its page follows the voice, one turn at a time (past a page with no voice too)
follow = function()
    local playing = ns.Voice.PlayingKey()
    local want = pageOf(playing)
    if not (reading and want and bookOf(playing) == reading.book and titleOf[playing] == reading.title) then return end
    if turning and GetTime() - turnedAt < 3 then return end -- a turn on its way
    if not (ItemTextFrame and ItemTextFrame:IsShown() and ItemTextGetPage and ItemTextNextPage) or dialogueBooks() then
        return
    end
    if ns.clean(ItemTextGetItem and ItemTextGetItem()) ~= reading.title then return end
    local page = ItemTextGetPage()
    if not (page and page < want) or (ItemTextHasNextPage and not ItemTextHasNextPage()) then return end
    turning, turnedAt = playing, GetTime()
    ItemTextNextPage()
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
    current = B.PageKey(title, text)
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
        -- left; thanks Alche)
        wholeBook = title
        if not bookTimer then
            bookTimer = C_Timer.NewTimer(0.4, function()
                bookTimer = nil
                local keys = {}
                for _, item in ipairs(known or {}) do
                    if ns.Voice.Get(item[1]) and keys[#keys] ~= item[1] then keys[#keys + 1] = item[1] end
                end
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
