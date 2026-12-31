-- Chronicle / Voice: plays the pre-rendered voiceover registered by the ForeverChronicle_<Kalimdor|EasternKingdoms|Adventures> packs.
-- Keys: "q<id>:detail", "q<id>:progress", "q<id>:complete" (NPC lines), "sum:<id>" and "arc:<id>" (narrator recaps).
local _, ns = ...
local L = ns.L
local V = {}
ns.Voice = V

local handle, timer, queue
local warned = false

local function clearTimer()
    if timer then timer:Cancel(); timer = nil end
end

-- Guards, grunts, townsfolk and some enemies come as men and women under one NPC: their lines are also recorded
-- in the other voice (key .. ":w" a woman's, key .. ":m" a man's), played when the one speaking is that sex: the
-- NPC you're talking to, or for speech in the world the speaker World speech found on screen (V.SetSpeakerSex).
local speakerSex
function V.SetSpeakerSex(sex) speakerSex = sex end

local function sexOf(unit)
    if not UnitExists(unit) then return nil end
    local ok, sex = pcall(UnitSex, unit)
    if not ok or (canaccessvalue and not canaccessvalue(sex)) then return nil end
    return sex
end

-- the one a page opened with: a page that waits for another line can start after the window closed, with nobody on
-- screen to ask then (a Theramore Lieutenant, a woman, turned in The Orc Report in the man's voice; thanks
-- WildflowerWonder)
local pageSex = {}

-- Some come as more than one people under one name (the Twilight cultists: humans, orcs, dwarves and gnomes; the
-- Darkmoon Faire's carnies; thanks Lolaurian): their lines are also recorded in a voice for each look (key ..
-- ":orc-m", ":dwarf-w" ...), played when the one speaking has that body. The body is told by its model's file (the
-- game gives no race for an NPC), the files found in the shares, the new bodies and the old ones some NPCs still wear
local BODY = {
    [1011653] = "human-m", [1000764] = "human-w", [119940] = "human-m", [119563] = "human-w",
    [917116] = "orc-m", [949470] = "orc-w", [121287] = "orc-m",
    [878772] = "dwarf-m", [950080] = "dwarf-w", [118355] = "dwarf-m", [118135] = "dwarf-w",
    [974343] = "nightelf-m", [921844] = "nightelf-w", [120791] = "nightelf-m", [120590] = "nightelf-w",
    [900914] = "gnome-m", [940356] = "gnome-w", [119159] = "gnome-m",
    [968705] = "tauren-m", [986648] = "tauren-w", [122055] = "tauren-m",
    [1022938] = "troll-m", [1018060] = "troll-w", [122560] = "troll-m",
    [959310] = "undead-m", [997378] = "undead-w", [121768] = "undead-m", [121608] = "undead-w",
    [119376] = "goblin-m", [119369] = "goblin-w", [8125066] = "goblin-m", [8125068] = "goblin-w",
    [1100258] = "highelf-w",
}
-- a man or a woman by the body you see: the game calls some women men (Lorelae Wintersong and Geenia Sunshadow in
-- Moonglade wear a night elf woman's body; a Ravenholdt Guard, a woman, greeted in the man's voice; thanks Simpleton),
-- and inside dungeons it keeps the sex from addons while the body still shows. Its word counts when the body is none
-- of these
local BODY_SEX = { m = 2, w = 3 }
local function sexOfBody(body) return type(body) == "string" and BODY_SEX[body:match("%-(%a)$") or ""] or nil end
local speakerBody
function V.SetSpeakerBody(body) speakerBody = body end
local pageBody = {}
local probe
function V.BodyOf(unit)
    if type(unit) ~= "string" or not UnitExists(unit) then return nil end
    if not probe then
        local ok, f = pcall(CreateFrame, "PlayerModel", nil, UIParent)
        if not ok or not f then return nil end
        probe = f
        probe:SetSize(1, 1); probe:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 100, -100); probe:SetAlpha(0)
    end
    if not pcall(probe.SetUnit, probe, unit) or not probe.GetModelFileID then return nil end
    local ok, id = pcall(probe.GetModelFileID, probe)
    if not ok or (canaccessvalue and not canaccessvalue(id)) then return nil end
    return BODY[id]
end
-- a page opening: who you're talking to, a man or a woman and the body
local function notePage(key)
    pageSex[key] = sexOf("npc")
    pageBody[key] = V.BodyOf("npc")
end

-- One recording by its exact key: the female narrator's (Core.lua's ns.herLines) where she has it and "Female
-- narrator" is on, else the packs'. A line she hasn't read yet stays his.
local function recording(k)
    local hers = ns.settings.herNarrator and ns.herLines and ns.herLines[k]
    return hers or ns.audio[k]
end

function V.Get(key)
    if not key or ns.settings.journalOnly then return nil end -- journal only: every line counts as unvoiced
    local body = speakerBody or pageBody[key]
    if body and recording(key .. ":" .. body) then return recording(key .. ":" .. body) end
    local sex = sexOfBody(body) or speakerSex or pageSex[key] or sexOf("npc")
    local other = (sex == 3 and ":w") or (sex == 2 and ":m") or nil
    if other then
        local e = (ns.female and recording(key .. ":f" .. other)) or recording(key .. other)
        if e then return e end
    end
    return (ns.female and recording(key .. ":f")) or recording(key)
end

function V.IsPlaying() return handle ~= nil end

-- The button that started what is playing, so only that one turns into Stop.
local owner
local ownedBy = {} -- [key] = the button that queued it (PlayQueue); lines queued by the game have none
function V.Owner() return handle and owner or nil end

-- Subtitles: the text of a line, for the talking head. Recaps and chapter intros come from the lore data,
-- quest lines from the text recorded when the quest window opened, the rest from what was on screen.
local shownText = {}
function V.SetText(key, text)
    -- plaques and some books are small HTML pages (<P align="center">): the words only, a paragraph a line (thanks
    -- Azona). Quest texts' own <descriptions> are no HTML and stay
    if type(text) == "string" and (text:find("</[Pp]>") or text:find("<[Hh][Tt][Mm][Ll]>")) then
        text = text:gsub("</?[Pp][^>]*>", "\n"):gsub("<[Bb][Rr]%s*/?>", "\n"):gsub("<[^>]*>", "")
            :gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&amp;", "&"):gsub("[ \t]*\n%s*", "\n"):gsub("^%s+", ""):gsub("%s+$", "")
    end
    shownText[key] = text
end

function V.Subtitle(key)
    if not key then return nil end
    if shownText[key] then return shownText[key] end
    local l = ns.Lore or {}
    local id = key:match("^sum:(%d+)")
    if id then return l.quests and l.quests[tonumber(id)] and l.quests[tonumber(id)].summary end
    local zone = key:match("^zone:(.+)")
    if zone then return l.zoneIntro and l.zoneIntro[zone] end
    local hist = key:match("^hist:(.+)")
    if hist then return l.history and l.history[hist] end
    local tale, n = key:match("^tale:([^:]+):(%d+)$")
    if tale then return l.campfireMore and l.campfireMore[tale] and l.campfireMore[tale][tonumber(n) - 1] end
    tale = key:match("^tale:(.+)")
    if tale then return l.campfire and l.campfire[tale] end
    local lvl = key:match("^lvl:(.+)")
    if lvl then return l.levels and l.levels[lvl] end
    local ghost = tonumber(key:match("^ghost:(%d+)$") or "")
    if ghost then return l.ghost and l.ghost[ghost] end
    local fish = tonumber(key:match("^fish:(%d+)$") or "")
    if fish then return l.fishing and l.fishing[fish] end
    local legend = key:match("^legend:(.+)")
    if legend then
        for _, e in ipairs(l.legends or {}) do if e.id == legend then return e.text end end
        return nil
    end
    if key:match("^race:") or key:match("^class:") then -- the journal's Peoples and Callings
        for _, e in ipairs(l.peoples or {}) do if e.id == key then return e.text end end
        return nil
    end
    local rare = tonumber(key:match("^rare:(%d+)$") or "")
    if rare then return l.rares and l.rares[rare] and l.rares[rare].text end
    -- a bestiary entry (beast:<group>:<n>) in its teller's words: it played without them (thanks Heybarbaruiva)
    local gid, entry = key:match("^beast:(.+):(%d+)$")
    if gid then
        local g = l.bestiary and l.bestiary.groups and l.bestiary.groups[gid]
        return g and g.text and g.text[tonumber(entry)]
    end
    if key:match("^hum:") then return nil end -- your own character humming: nothing to read
    local epi = key:match("^epi:(.+)")
    if epi then return l.epilogue and l.epilogue[epi] end
    local dng = key:match("^dng:(.+)")
    if dng then return l.dungeonIntro and l.dungeonIntro[dng] end
    local bio = tonumber(key:match("^bio:(%d+)$") or "")
    if bio then
        for _, e in pairs(l.npcs or {}) do if e.id == bio then return e.b end end
        return nil
    end
    local att = key:match("^att:(.+)")
    if att then
        for _, a in ipairs(l.attunements or {}) do if a.id == att then return a.intro end end
        return nil
    end
    local dname, boss = key:match("^dend:(.+)|(.+)$")
    if dname then return l.dungeonEnd and l.dungeonEnd[dname] and l.dungeonEnd[dname][boss] end
    local bid = tonumber(key:match("^boss:(%d+)$") or "")
    if bid then return l.bosses and l.bosses[bid] and l.bosses[bid].t end
    local arc = key:match("^arc:(.+)")
    if arc then
        for _, a in ipairs(l.arcs or {}) do if a.id == arc then return a.intro end end
        return nil
    end
    local qid, kind = key:match("^q(%d+):(%a+)")
    if qid then
        local q = ns.db.quests[tonumber(qid)]
        return q and q[kind]
    end
    -- greetings and chatter: their words come with the voice pack (or with the female narrator's, for her lines)
    local e = (ns.audio and ns.audio[key]) or (ns.herLines and ns.herLines[key])
    if e and type(e.x) == "string" then
        -- the words are as the voice was told to say them: names respelled for it ("Gold shire") read as written
        local x = e.x
        for say, word in pairs(l.respelled or {}) do
            if x:find(say, 1, true) then x = x:gsub(say:gsub("%p", "%%%0"), (word:gsub("%%", "%%%%"))) end
        end
        return x
    end
end

-- ---------------------------------------------------------------- who is speaking (TalkingHead.lua draws it)
local function showBar(entry, key)
    -- a window still up with a line that ended goes when one plays that it doesn't show: its buttons would work on
    -- that one while it shows the old one
    local function notShown() if ns.TalkingHead then pcall(ns.TalkingHead.Hide, true) end end
    -- NPCs talking in the world already have the game's speech bubble; a window popping up for every chatter line is
    -- noise (alche). The lines players shared ("sayr:") too (Donkeyman); played from the journal (a button owns it),
    -- chatter shows its words like any other line
    if key and (key:sub(1, 4) == "say:" or key:sub(1, 5) == "sayr:") and not owner then return notShown() end
    -- Immersion's talk box already shows the NPC and the text of quest pages and greetings
    local npcLine = key and (key:match("^q%d") or key:sub(1, 4) == "gos:" or key:sub(1, 3) == "qg:")
    if npcLine and ns.ExternalDialogShown and ns.ExternalDialogShown() then return notShown() end
    -- a book open in the game's own window shows its page already: the speaker window waits until it is closed (the
    -- user, 2026-11-29: the same words twice)
    if key and key:sub(1, 4) == "book" and ns.Books and ns.Books.OnScreen and ns.Books.OnScreen(key) then
        return notShown()
    end
    if ns.settings.speaker and ns.TalkingHead then
        local ok, err = pcall(ns.TalkingHead.Show, entry, key)
        if not ok and ns.settings.debug then ns.pr("debug: talking head error: " .. tostring(err)) end
    end
end

-- Alt-tab: the game mutes everything in the background unless its Sound in Background is on. While Chronicle
-- talks, it switches that on (option "Keep talking when alt-tabbed"), and back off as soon as it is quiet again, so
-- a line goes on while you're away and nothing has to be guessed or replayed. Remembered in the saved data, so a
-- crash in the middle of a line can't leave it on.
local BG = "Sound_EnableSoundWhenGameIsInBG"

local function holdBackground()
    if not ns.settings.bgVoices or (ns.db and ns.db.bgHeld) or GetCVarBool(BG) then return end
    if pcall(SetCVar, BG, "1") and ns.db then ns.db.bgHeld = true end
end

local function releaseBackground()
    if not (ns.db and ns.db.bgHeld) then return end
    ns.db.bgHeld = nil
    pcall(SetCVar, BG, "0")
end
V.ReleaseBackground = releaseBackground

table.insert(ns.onLogin, releaseBackground)

-- Ducking (option, on by default): while Chronicle talks, music and ambience go down to a third of where you set
-- them, and fade back up when it is quiet again. Your own levels are kept in the saved data until then, so a /reload
-- or logout mid-line or mid-fade puts them back at the next login. A level you changed yourself in the meantime is
-- left as you set it.
local DUCK = { "Sound_MusicVolume", "Sound_AmbienceVolume" }

-- The sound channel the voices play on (option, Dialog by default; thanks AstroCat): its name for PlaySoundFile,
-- its volume and on/off settings, and its name in the game's Audio options
local CHANNELS = {
    Dialog = { vol = "Sound_DialogVolume", on = "Sound_EnableDialog", name = "Dialog" },
    SFX = { vol = "Sound_SFXVolume", on = "Sound_EnableSFX", name = "Sound Effects" },
    Master = { vol = "Sound_MasterVolume", on = "Sound_EnableAllSound", name = "Master" },
    Music = { vol = "Sound_MusicVolume", on = "Sound_EnableMusic", name = "Music" },
    Ambience = { vol = "Sound_AmbienceVolume", on = "Sound_EnableAmbience", name = "Ambience" },
}
V.CHANNEL_ORDER = { "Dialog", "SFX", "Master", "Music", "Ambience" }
---@return string id, table channel
function V.Channel()
    local c = tostring(ns.settings and ns.settings.channel or "Dialog")
    if not CHANNELS[c] then c = "Dialog" end
    return c, CHANNELS[c]
end
local function channelOff()
    local _, ch = V.Channel()
    local function off(cvar) local v = GetCVar and GetCVar(cvar) return v ~= nil and tonumber(v) == 0 end
    return off("Sound_EnableAllSound") or off(ch.on)
end
-- the game's sound off for the voices (all sound, or the channel they play on): no line can play, and nothing shows.
-- Areas.lua keeps a place's line for a visit with the sound on.
V.SoundOff = channelOff
local function channelOffMessage(first)
    local id, ch = V.Channel()
    if id == "Dialog" then
        return first and L["could not play a voice line: the game's Dialog sound is switched off (System > Audio > Dialog)."]
            or L["the voices are silent: the game's Dialog sound is switched off (System > Audio > Dialog)."]
    end
    return (L["the voices are silent: the game's %s sound is switched off (System > Audio)."]):format(L[ch.name])
end
local DUCK_TO = 0.35
local duckFade

local function holdDuck()
    if not (ns.settings.duck and ns.db) or ns.settings.journalOnly then return end
    if duckFade then duckFade:Cancel(); duckFade = nil end
    local saved = ns.db.duckSaved
    if not saved then
        -- your level, unless it is still where Chronicle left it lowered after the last line (another addon put it back
        -- there, say): then your level is the one from before. Taken as yours, each line took it down another two
        -- thirds: 40% became 5% (thanks Heybarbaruiva)
        local last = ns.db.duckLast or {}
        local own, put = last.own or {}, last.put or {}
        saved = {}
        for _, cv in ipairs(DUCK) do
            local cur = tonumber(GetCVar(cv))
            if cur and put[cv] and own[cv] and math.abs(cur - put[cv]) < 0.006 then cur = own[cv] end
            saved[cv] = cur
        end
        ns.db.duckSaved = saved
    end
    local _, ch = V.Channel()
    ns.db.duckSet = {}
    for _, cv in ipairs(DUCK) do -- never the channel Chronicle itself plays on
        if saved[cv] and cv ~= ch.vol then
            pcall(SetCVar, cv, saved[cv] * DUCK_TO)
            ns.db.duckSet[cv] = tonumber(GetCVar(cv)) -- as the game keeps it, rounding and all
        end
    end
end

local function releaseDuck(now)
    local saved = ns.db and ns.db.duckSaved
    if not saved then return end
    -- already fading back up: let it finish (a second call mid-fade found the music half way up, took it for a
    -- change by hand and left it there; thanks Azona)
    if duckFade and not now then return end
    if duckFade then duckFade:Cancel(); duckFade = nil end
    local set = ns.db.duckSet or {}
    ns.db.duckSet = set
    local from = {} -- the levels still where Chronicle put them (not changed by hand while it talked): where they are
    for _, cv in ipairs(DUCK) do
        local cur, put = tonumber(GetCVar(cv)), set[cv] or (saved[cv] and saved[cv] * DUCK_TO)
        if saved[cv] and cur and put and math.abs(cur - put) <= math.max(0.02, put * 0.15) then from[cv] = cur end
    end
    local step, steps = 0, now and 1 or 8
    local function tick()
        step = step + 1
        for cv, a in pairs(from) do
            pcall(SetCVar, cv, a + (saved[cv] - a) * step / steps)
            -- each step kept too: a /reload or logout mid-fade found the music part way up, took it for a change by
            -- hand and left it there
            set[cv] = tonumber(GetCVar(cv))
        end
        if step >= steps then
            if duckFade then duckFade:Cancel(); duckFade = nil end
            ns.db.duckLast = { own = saved, put = set } -- for the next line (see holdDuck)
            ns.db.duckSaved, ns.db.duckSet = nil, nil
        end
    end
    if now then tick() else duckFade = C_Timer.NewTicker(0.08, tick, steps) end
end
V.ReleaseDuck = releaseDuck

table.insert(ns.onLogin, function() releaseDuck(true) end)

local paused -- Pause: the line that was talking and the ones waiting after it, for Resume

-- Refresh anything that shows play/stop state.
local function changed()
    if not handle and ns.TalkingHead then pcall(paused and ns.TalkingHead.ShowPaused or ns.TalkingHead.Hide) end
    if not handle then
        C_Timer.After(1, function()
            if handle then return end
            if V.ReleaseBackground then V.ReleaseBackground() end
            if V.ReleaseDuck then V.ReleaseDuck() end
        end)
    end
    if V.UpdateQuestButton then V.UpdateQuestButton() end
    if ns.Books and ns.Books.Update then ns.Books.Update() end
    if ns.Journal and ns.Journal.OnVoiceChanged then ns.Journal.OnVoiceChanged() end
    if ns.Map and ns.Map.OnVoiceChanged then ns.Map.OnVoiceChanged() end
end

local ttsActive = false

-- A quest page or book page counts as heard (option "Don't repeat lines I've heard") once at least half of it has
-- played, not the moment it starts: a page cut off at once (by a line waiting before it, a window closed, the game's
-- own sounds) plays again the next time, instead of staying silent for good (thanks Azona)
local heardKey, heardNeed
local startedTime = 0
local function markHeard()
    if not heardKey then return end
    local played = GetTime() - startedTime
    if played >= heardNeed then
        if ns.char and ns.char.heard then ns.char.heard[heardKey] = true end
        if ns.settings.debug then ns.pr(("debug: heard %s (%.1f s played)"):format(heardKey, played)) end
    elseif ns.settings.debug then
        ns.pr(("debug: %s stopped after %.1f s: not counted as heard"):format(heardKey, played))
    end
    heardKey = nil
end

local function stopSound()
    clearTimer()
    if handle then markHeard(); StopSound(handle, 400); handle = nil end
    if ns.db then ns.db.playing = nil end
    if ttsActive then
        ttsActive = false
        if C_VoiceChat and C_VoiceChat.StopSpeakingText then pcall(C_VoiceChat.StopSpeakingText) end
    end
    changed()
end

-- ---------------------------------------------------------------- stand-in voice
-- Lines nobody has recorded yet can be read by the game's built-in text-to-speech (off by default: it sounds
-- robotic). A proper voice replaces it once the line is recorded and rendered.
local function ttsVoiceID(female)
    local ok, voices = pcall(C_VoiceChat.GetTtsVoices)
    if not ok or type(voices) ~= "table" or #voices == 0 then return nil end
    local want = female and { "zira", "hazel", "susan", "female" } or { "david", "george", "mark", "male" }
    for _, v in ipairs(voices) do
        local n = (v.name or ""):lower()
        for _, w in ipairs(want) do
            if n:find(w, 1, true) and not (not female and n:find("female", 1, true)) then return v.voiceID end
        end
    end
    return voices[1].voiceID
end

function V.Speak(text, female)
    if ns.settings.journalOnly or not (text and text ~= "" and C_VoiceChat and C_VoiceChat.SpeakText) then return false end
    if handle then return false end -- a real recording is playing: the stand-in voice never talks over it or empties the queue
    local id = ttsVoiceID(female)
    if not id then return false end
    stopSound()
    queue = nil
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[\r\n]+", " ")
    -- the call changed between client versions; try the newer form, then the older one
    local ok = pcall(C_VoiceChat.SpeakText, id, text, 0, 100, true)
    if not ok and Enum and Enum.VoiceTtsDestination then
        ---@diagnostic disable-next-line: type-mismatch
        ok = pcall(C_VoiceChat.SpeakText, id, text, Enum.VoiceTtsDestination.LocalPlayback, 0, 100)
    end
    ttsActive = ok
    if ns.settings.debug then ns.pr("debug: stand-in voice " .. (ok and "speaking" or "not available in this client")) end
    return ok
end

function V.Stop()
    queue, paused, ownedBy = nil, nil, {}
    stopSound()
    -- stopped on purpose: the speaker window goes too (a line that ends by itself leaves it up until it is closed)
    if ns.TalkingHead then pcall(ns.TalkingHead.Hide, true) end
end

local playNext
local playingKey
-- option "Quest text only once accepted": a new quest's text waits until you take the quest (onQuestPage)
local held           -- the page waiting: { id = questID, key = key, speak = function }
local accepted = {}  -- [questID] = when you took it: an auto-accept addon can take it before the page has spoken
local playedOnAccept -- the page that started as you accepted: the window closing with it doesn't stop it
local lastKey -- the last line that played, for Replay
local history = {} -- the lines of this list that started, newest last: for the speaker window's Back
local HISTORY = 10 -- lines kept for Back

-- the speaker window shows how many lines wait: tell it when that changes outside of a line starting or stopping
local function queueChanged()
    if ns.TalkingHead and ns.TalkingHead.UpdateQueue then pcall(ns.TalkingHead.UpdateQueue) end
end

V.GAP = 0.35 -- the moment between a line and the next one waiting

local function start(entry, key)
    paused = nil -- something new is talking: the paused line is let go
    stopSound()
    startedTime = GetTime()
    holdBackground()
    holdDuck()
    local willPlay, h = PlaySoundFile("Interface\\AddOns\\" .. entry.p .. "\\Audio\\" .. entry.f, (V.Channel()))
    if ns.settings.debug then
        ns.pr(("debug: play %s -> %s"):format(entry.f, willPlay and "playing" or "FAILED (file not loaded by the game, or Dialog sound muted)"))
    end
    if not willPlay then
        if not warned then
            warned = true
            -- say which of the two it is: a sound channel switched off, or a voice file the game can't find
            if channelOff() then
                ns.pr(channelOffMessage(true))
            else
                local pack = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(entry.p, "Title") or entry.p
                ns.pr((L["could not play %s: the game can't find the file. Restart the game after installing or updating voice packs. If that doesn't help, reinstall %s."]):format(entry.f, pack))
            end
        end
        return false
    end
    handle = h
    playingKey = key -- only a line that really plays: Replay and Back work on it
    -- heard once half of it has played (markHeard, when it ends or is stopped): a file that failed, or a page cut off at
    -- once, would otherwise be skipped as "already heard" from then on
    heardKey = key and (key:match("^q%d") or key:sub(1, 4) == "book") and key or nil
    heardNeed = (entry.d or 5) * 0.5
    -- a campfire tale counts as heard once it really plays, not when it was queued (a Play may drop the queue)
    local tale = ns.char and key and key:match("^tale:(.+)")
    if tale then ns.char.tales = ns.char.tales or {}; ns.char.tales[tale] = time() end
    local legend = ns.char and key and key:match("^legend:(.+)") -- a legend by the fire, the same
    if legend then ns.char.legends = ns.char.legends or {}; ns.char.legends[legend] = time() end
    lastKey = key or lastKey -- only a line that really plays: Replay, Play/Stop and /lore report use it
    if key and history[#history] ~= key then -- Back steps through the lines that really played
        history[#history + 1] = key
        if #history > HISTORY then table.remove(history, 1) end
    end
    ns.db.playing = h -- a /reload keeps the sound going; the next login stops it
    showBar(entry, key)
    local function over()
        markHeard() -- played to the end
        handle, timer = nil, nil
        ns.db.playing = nil
        if queue then playNext() end
        if not handle then changed() end -- the last line in the queue ended: close the speaker window
    end
    local length = entry.d or 5
    if ns.Books and ns.Books.StopsShort and ns.Books.StopsShort(key) then
        -- a book's page that stops in the middle of a sentence: the next page goes straight on, when it is its turn
        timer = C_Timer.NewTimer(length, function()
            if ns.Books.RunsOn(key, V.NextWaiting()) then over() else timer = C_Timer.NewTimer(V.GAP, over) end
        end)
    else
        timer = C_Timer.NewTimer(length + V.GAP, over)
    end
    changed()
    return true
end

playNext = function()
    while queue and #queue > 0 do
        local key = table.remove(queue, 1)
        local entry = V.Get(key)
        owner, ownedBy[key] = ownedBy[key], nil -- each line its own owner: a chapter's button, or none for the game's
        if entry and start(entry, key) then return end
    end
    queue = nil
end

-- How many lines wait for their turn (after a pause: the ones kept after the paused line).
function V.QueueLength()
    if paused then return #paused.keys - 1 end
    return queue and #queue or 0
end

-- The lines waiting for their turn, as a list of their own.
local function waitingLines()
    return { unpack(paused and paused.keys or queue or {}, paused and 2 or 1) }
end

-- Play a line now with the given lines waiting after it. False when it can't play (the ones waiting go on then).
local function playNow(key, rest)
    local entry = V.Get(key)
    if not entry then return false end
    queue = #rest > 0 and rest or nil
    if start(entry, key) then return true end
    playNext()
    return false
end

-- The speaker window's Replay: this line again from its start, the lines waiting still follow it.
function V.Restart()
    if not playingKey then return false end
    return playNow(playingKey, waitingLines())
end

-- The line before this one in the same list (nil: the first, or a line played on its own), and where it is in the
-- history.
local function lineBefore()
    local now = playingKey
    if not now then return nil end
    local i = #history
    if history[i] == now then i = i - 1 end
    local back = history[i]
    if back and back ~= now and V.Get(back) then return back, i end
end

-- The speaker window's Back: the line before in the same list; this one waits first in line again. Greyed out (false)
-- when there is none.
function V.HasPrev() return lineBefore() ~= nil end
function V.Prev()
    local back, i = lineBefore()
    if not back then return false end
    ownedBy[playingKey] = owner -- this line waits again with the button that started it
    local rest = { playingKey, unpack(waitingLines()) }
    for j = #history, i, -1 do history[j] = nil end -- both leave the history; start() adds the line before again
    return playNow(back, rest)
end

-- The talking head's next button (and a right-click on it, the Skip key): skip to the next line waiting in the queue,
-- or stop if nothing is waiting.
function V.Skip()
    if paused then -- paused: on to the line after the paused one
        local p = paused
        if #p.keys < 2 then return end
        paused = nil
        V.PlayQueue({ unpack(p.keys, 2) }, p.owner, true)
        return
    end
    if queue and #queue > 0 then
        stopSound()
        playNext()
        if not handle then changed() end
    else
        V.Stop()
    end
end

-- Pause: the game can't hold a sound halfway, so the line stops and is kept, with everything waiting after it.
-- Resume plays it again from its start and carries on with the rest (thanks Rhiload). Talking to someone or
-- opening a quest in between lets the pause go; chatter around you and place lines wait until you resume.
function V.Pause()
    if not (handle and playingKey) then return false end
    local keys = { playingKey }
    for _, k in ipairs(queue or {}) do keys[#keys + 1] = k end
    paused = { keys = keys, owner = owner }
    queue = nil
    stopSound()
    return true
end

function V.Paused() return paused ~= nil end

function V.Resume()
    local p = paused
    if not p then return false end
    paused = nil
    if not V.PlayQueue(p.keys, p.owner, true) then changed() return false end
    return true
end

-- Play the last line again (the speaker window's replay button, /lore replay). False when nothing has played yet.
function V.Replay()
    if not lastKey or not V.Get(lastKey) then return false end
    return V.Play(lastKey)
end

-- The options' Test button: a short narrator line, the welcome of the zone you're in if it has one. Says why when
-- nothing can play.
local TEST_KEYS = { "zone:Elwynn Forest", "zone:Durotar", "zone:Tirisfal Glades", "zone:Dun Morogh", "zone:Mulgore",
    "zone:Teldrassil", "zone:Westfall", "zone:The Barrens" }
function V.Test()
    if ns.settings.journalOnly then ns.pr(L["voices are off: Journal only is on."]); return false end
    local here = ns.zoneEN and ns.zoneEN(GetRealZoneText() or "")
    local key = here and V.Get("zone:" .. here) and "zone:" .. here
    if not key then for _, k in ipairs(TEST_KEYS) do if V.Get(k) then key = k; break end end end
    if not key then ns.pr(L["no voice found to test: are the voice packs installed and turned on?"]); return false end
    warned = false -- say why if it doesn't play, even when that was said before
    return V.Play(key)
end

-- Play one line now. Returns false when there is no recording for it. Lines waiting their turn keep waiting and
-- follow it (a Listen click used to throw them away); only Stop empties the queue.
function V.Play(key, by)
    local entry = V.Get(key)
    if not entry then return false end
    if held and held.key == key then held = nil end -- Listen played the page waiting for the accept: not again then
    for i = #(queue or {}), 1, -1 do if queue[i] == key then table.remove(queue, i) end end -- not twice
    owner = by
    history = {} -- a line played on its own: Back has nothing to go back to
    if start(entry, key) then return true end
    playNext() -- it did not play and start() had already stopped the old line: the lines waiting go on
    return false
end

-- Play after whatever is talking now (or right away if nothing is).
-- seconds since the current line started (DialogueUI: a "stop" right after a page change is the page change itself)
function V.PlayingFor() return handle and (GetTime() - startedTime) or nil end
-- when the line playing now began (a book turns its page as that line's words end: Books.lua)
function V.StartedAt() return handle and startedTime or nil end

-- is this line already waiting its turn?
function V.Waiting(key)
    for _, k in ipairs(queue or {}) do if k == key then return true end end
    for _, k in ipairs(paused and paused.keys or {}) do if k == key then return true end end -- kept by a pause
    return false
end

function V.Enqueue(key)
    if not V.Get(key) then return false end
    -- already playing or already waiting (a turn-in event twice, a page opened again): once is enough
    if (handle and playingKey == key) or V.Waiting(key) then return true end
    if paused then -- a recap after a turn-in, a book: after the paused lines
        paused.keys[#paused.keys + 1] = key
        queueChanged()
        return true
    end
    if handle then
        queue = queue or {}
        queue[#queue + 1] = key
        ownedBy[key] = nil
        queueChanged()
        return true
    end
    return V.Play(key)
end

-- The narrator's recap once a quest is handed in, after the NPC has finished speaking.
local RACE_SLUG = { Scourge = "Undead", NightElf = "NightElf" }
local lastReaction

-- Your own character's short line after a turn-in (about half the time, never the same line twice in a row).
local function reactionKey()
    local _, race = UnitRace("player")
    local slug = RACE_SLUG[race] or race
    local sex = UnitSex("player") == 3 and 3 or 2
    if not slug or math.random() > 0.5 then return nil end
    local options = {}
    for n = 1, 6 do
        local k = ("react:%s:%d:%d"):format(slug, sex, n)
        if k ~= lastReaction and V.Get(k) then options[#options + 1] = k end
    end
    if #options == 0 then return nil end
    lastReaction = options[math.random(#options)]
    return lastReaction
end

-- The recap waits while you're still talking to the NPC: when they offer the next quest, the quest giver speaks
-- first, and the recap comes once you close the window or walk away (thanks to a player on Reddit).
local talking = false   -- a gossip or quest window is open (by the game's events, so Immersion-style addons count too)
local heldRecaps = {}
local function releaseRecaps()
    if talking or #heldRecaps == 0 then return end
    local keys = heldRecaps
    heldRecaps = {}
    for _, k in ipairs(keys) do V.Enqueue(k) end
end
V.ReleaseRecaps = releaseRecaps

function V.OnQuestTurnedIn(questID)
    C_Timer.After(0.2, function()
        if ns.settings.reactions then
            local k = reactionKey()
            if k then V.Enqueue(k) end
        end
        if ns.settings.recapAfterTurnIn then heldRecaps[#heldRecaps + 1] = "sum:" .. questID end
    end)
    -- the window closes on hand-in; when the NPC has more to say it opens again within a moment
    C_Timer.After(0.6, releaseRecaps)
    -- never lost: a window that closed without telling us doesn't keep the recap forever
    C_Timer.After(120, function() talking = false; releaseRecaps() end)
end

-- Play several lines back to back (chapter recaps). A new list starts a new history for Back; keep: the same list
-- goes on (after a pause, a skip while paused, a quest window closing).
function V.PlayQueue(keys, by, keep)
    if not keep then history = {} end
    stopSound()
    owner = by
    queue, ownedBy = {}, {}
    for _, k in ipairs(keys) do if V.Get(k) then queue[#queue + 1] = k; ownedBy[k] = by end end
    if #queue == 0 then queue = nil; return false end
    playNext()
    return true
end

-- Play these lines now, one after another, then the lines that were waiting (a book read from the page it opens at:
-- a recap waiting its turn still comes, after the book). A line of the list that was waiting isn't played twice;
-- drop(key) true: a waiting line let go (the pages of a book skipped by turning ahead).
function V.PlayFirst(keys, by, drop)
    local first, rest, mine = nil, {}, {}
    for _, k in ipairs(keys) do
        if V.Get(k) and not mine[k] then
            mine[k] = true
            if first then rest[#rest + 1] = k else first = k end
        end
    end
    if not first then return false end
    for _, k in ipairs(waitingLines()) do if not (mine[k] or (drop and drop(k))) then rest[#rest + 1] = k end end
    history = {}
    owner = by
    return playNow(first, rest)
end

-- The line waiting first in line (nil: none).
function V.NextWaiting() return queue and queue[1] or nil end

-- Let the waiting lines go that drop(key) says (a book's pages in a version that isn't the one on screen).
function V.Drop(drop)
    for i = #(queue or {}), 1, -1 do
        if drop(queue[i]) then ownedBy[queue[i]] = nil; table.remove(queue, i) end
    end
    if paused then
        for i = #paused.keys, 2, -1 do if drop(paused.keys[i]) then table.remove(paused.keys, i) end end
    end
    queueChanged()
end

-- These lines next: after the one playing, before whatever else waits (a book's pages in the version its window
-- shows); drop(key) true: a waiting line let go. Nothing playing: they play now.
function V.PlayNext(keys, drop)
    if not handle then return V.PlayFirst(keys, nil, drop) end
    if drop then V.Drop(drop) end
    local order, mine = {}, {}
    for _, k in ipairs(keys) do
        if V.Get(k) and not mine[k] and k ~= playingKey then mine[k] = true; order[#order + 1] = k end
    end
    for _, k in ipairs(queue or {}) do if not mine[k] then order[#order + 1] = k end end
    queue = #order > 0 and order or nil
    queueChanged()
    return true
end

function V.PlayingKey() return handle and playingKey or nil end

-- The speaker window for the line playing now (a book closed while it is read: its words come there from now on)
function V.ShowCurrent()
    local key = V.PlayingKey()
    local entry = key and V.Get(key)
    if entry then showBar(entry, key) end
end
function V.LastKey() return lastKey end

-- ---------------------------------------------------------------- greetings
-- Which voiced greeting is on screen: each variant ships a short phrase (Data\Lore.lua "greet") that is
-- matched against the window text, so a line only plays when it is really the one being shown.
local function norm(s)
    return " " .. s:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("[^%a]+", " ") .. " "
end

-- Words in a language your character doesn't know, which the game shows scrambled ("Lon algos vil wirsh...", a Scarlet
-- Zealot to the Horde; a few trainers' greetings it marks as Common by mistake): the data marks their key "tongue:".
-- With "Languages you don't know" on, the key to play; off, the marked key, which matches the line (so it isn't kept
-- for sharing) but has no voice. World speech (Speech.lua) and greetings both go through here. Thanks Kaesemuffin.
local function isTongue(key) return type(key) == "string" and key:sub(1, 7) == "tongue:" end
function V.Tongue(key)
    if isTongue(key) and ns.settings.tongues then return key:sub(8) end
    return key
end

-- Does a line's phrase in Lore.lua match the words shown (norm)? A phrase is a stretch of the line's words; a short
-- line is matched whole: "=hail *" is "Hail, paladin!" ("*" = the name, race or class the game filled in). Greetings
-- and world speech (Speech.lua) both match this way
function V.PhraseMatches(shown, phrase)
    if phrase:sub(1, 1) == "=" then
        local pattern = phrase:sub(2):gsub("%*", "%%a[%%a ]-")
        return shown:match("^ *" .. pattern .. " *$") ~= nil
    end
    return shown:find(" " .. phrase .. " ", 1, true) ~= nil
end

function V.GreetingKey(npcID, text)
    local list = ns.Greetings(npcID)
    if not list then return nil end
    local shown = norm(text)
    for _, item in ipairs(list) do
        if V.PhraseMatches(shown, item[2]) then return V.Tongue(item[1]) end
    end
end

-- Inside dungeons and raids the game keeps the NPC you talk to from addons: no name or id, only the body (the Disciple
-- of Naralex never greeted anyone; thanks Donkeyman). Its greeting is found by the words instead, among the NPCs who
-- may greet you in such places (Lore.hiddenGreet, lowest id first, each with its body: "tauren-m"). Where some say
-- the same words, the one with the body of the one you talk to (the Lunar Festival's elders), then one with a voice,
-- else the first (the Gordok ogres' "Hail to da new king!": one of their voices for them all). Returns key, npcID
function V.GreetingKeyHidden(text, body)
    local list = ns.Lore and ns.Lore.hiddenGreet
    if not list or type(text) ~= "string" then return nil end
    local shown = norm(text)
    local best, bestID, rank
    for _, npc in ipairs(list) do
        for _, item in ipairs(ns.Greetings(npc[1]) or {}) do
            if V.PhraseMatches(shown, item[2]) then
                local key = V.Tongue(item[1])
                local r = (body and npc[2] == body and 2 or 0) + (ns.audio[key] and 1 or 0)
                if not rank or r > rank then best, bestID, rank = key, npc[1], r end
                break
            end
        end
    end
    return best, bestID
end

local function isGreeting(key) return key and (key:sub(1, 4) == "gos:" or key:sub(1, 3) == "qg:") end
-- pages you clicked to in a conversation (the answer behind a chat option), not its welcome: they wait their turn like
-- a quest page, also once the window is closed
local answers = {}

-- With the game's own greetings audible, the first line of a new conversation waits until the NPC's
-- "Greetings" is over instead of talking over it. Walking away before then cancels it.
local GAME_GREETING = 1.5
local lastGUID, ended, endTime = nil, false, 0
local waitID = 0 -- the page or greeting asked for last: one still waiting for the game's greeting plays only if it is that
local function npcGUID()
    local g = UnitGUID("npc") -- nil for quests from items: no game greeting then
    if g and canaccessvalue and not canaccessvalue(g) then return nil end
    return g
end
local function afterGameGreeting(fn)
    waitID = waitID + 1
    local mine = waitID
    local guid = npcGUID()
    if guid and canaccessvalue and not canaccessvalue(guid) then guid = nil end -- (npcGUID already does; the checker wants it here)
    -- gossip closing into a quest page (same frame) is still the same conversation
    local fresh = guid and (guid ~= lastGUID or (ended and GetTime() - endTime > 0.5))
    local further = guid ~= nil and not fresh -- a page of the conversation already open, not its welcome
    lastGUID, ended = guid, false
    if not fresh or (ns.GreetingsMuted and ns.GreetingsMuted()) or ns.settings.journalOnly then return fn(further) end
    C_Timer.After(GAME_GREETING, function()
        -- clicked on to another page in the meantime: that one has played already, this one is out of date
        if waitID ~= mine then return end
        local now = npcGUID()
        if now and canaccessvalue and not canaccessvalue(now) then now = nil end
        if now == guid then fn(further) end
    end)
end
local closeEv = CreateFrame("Frame")
for _, e in ipairs({ "GOSSIP_CLOSED", "QUEST_FINISHED" }) do pcall(closeEv.RegisterEvent, closeEv, e) end
local openEv = CreateFrame("Frame")
for _, e in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE" }) do
    pcall(openEv.RegisterEvent, openEv, e)
end
local pageTime -- when the last gossip or quest page opened (DialogueUI's stop that comes with a page is the page change)
-- The voiced page in the game's own quest or talk window, and when it came. While it is on screen the speaker window
-- leaves its words out (TalkingHead.lua): the same words stood there twice, side by side (a comment on CurseForge)
local shownPage, shownAt
local function pageShown(key) shownPage, shownAt = key, GetTime() end
---@param key string?
---@return boolean
function V.OnScreen(key)
    if not key or key ~= shownPage then return false end
    return (QuestFrame and QuestFrame:IsVisible()) or (GossipFrame and GossipFrame:IsVisible()) or false
end
openEv:SetScript("OnEvent", function()
    talking = true; pageTime = GetTime()
    -- another page: the one before is off the screen, its line may still be playing (this page's own key comes with the
    -- same event, before or after this)
    if shownAt ~= pageTime then shownPage = nil end
end)
function V.PageTime() return pageTime end
closeEv:SetScript("OnEvent", function()
    talking = false
    -- held recaps go once the conversation is really over (a gossip page closing into a quest page is not)
    C_Timer.After(0.6, releaseRecaps)
    ended, endTime = true, GetTime()
    -- a greeting still waiting its turn belongs to a conversation that is over: it would play long after (the wind
    -- rider master greeting you in Thunder Bluff), so it goes, and greets you next time instead (thanks Alche). A page
    -- you clicked to stays: you asked for it (the paladins of Touring the Grounds; thanks Donkeyman)
    for i = #(queue or {}), 1, -1 do
        if isGreeting(queue[i]) and not answers[queue[i]] then
            ns.char.greeted[queue[i]] = nil
            table.remove(queue, i)
        end
    end
    queueChanged()
end)

local onGreeting
function V.OnGreeting(...)
    local args = { ... }
    afterGameGreeting(function(further) onGreeting(args[1], args[2], args[3], args[4], further) end)
end

function onGreeting(npcID, key, text, female, clicked)
    pageShown(key)
    if key then notePage(key) end
    local entry = key and V.Get(key)
    if ns.settings.debug then
        ns.pr(("debug: greeting from npc %s -> %s"):format(tostring(npcID),
            key and (entry and (key .. " found in " .. entry.p) or (key .. " matched but not voiced yet")) or "no matching voiced greeting"))
    end
    if not ns.settings.greetings then return end
    if not entry then
        -- scrambled words with "Languages you don't know" off: silent, not read by the game's text-to-speech either
        if isTongue(key) then return end
        if ns.settings.ttsFallback and text then
            local k = "tts:gos:" .. tostring(npcID)
            local last = ns.char.greeted[k]
            if (not last or time() - last >= (ns.settings.greetCooldown or 10) * 60) and V.Speak(text, female) then
                ns.char.greeted[k] = time() -- only once it really spoke, else it would be skipped for the cooldown
            end
        end
        return
    end
    -- greetings come back after a cooldown (like an NPC greeting you again when you return later),
    -- instead of the once-only rule for quest lines. 0 minutes = every time.
    local last = ns.char.greeted[key]
    local wait = (ns.settings.greetCooldown or 10) * 60
    if last and time() - last < wait then
        if ns.settings.debug then ns.pr(("debug: greeting on cooldown, %d s left"):format(wait - (time() - last))) end
        return
    end
    -- a greeting never cuts anyone off: it waits for whoever is talking. Only the newest welcome waits; the pages you
    -- clicked to wait in order behind the line they came after (the paladins' long welcomes in Touring the Grounds)
    local now = V.PlayingKey()
    if now == key then return end
    if text then V.SetText(key, text) end
    -- the cooldown starts once the greeting really plays or waits in line, not when it only tried
    if not now then
        answers[key] = clicked or nil -- an answer playing isn't cut by the quest you open next (onQuestPage)
        if V.Play(key) then ns.char.greeted[key] = time() end
        return
    end
    if queue then
        for i = #queue, 1, -1 do
            if isGreeting(queue[i]) and not answers[queue[i]] then table.remove(queue, i) end
        end
    end
    answers[key] = clicked or nil
    if V.Enqueue(key) then ns.char.greeted[key] = time() end
end

-- Called by Capture when a quest dialog page opens. If someone is still talking, the line waits its turn.
-- Lines this character already heard are skipped; the Listen buttons always replay.
local onQuestPage
function V.OnQuestPage(...)
    local args = { ... }
    afterGameGreeting(function() onQuestPage(unpack(args, 1, 4)) end)
end

-- Some quests are handed out by more than one NPC (Report to Gryan Stoutmantle: Farmer Saldean and Marshal
-- Dughan). The line is voiced by one of them; when another known character is talking, play their own
-- recording if a release has one, otherwise stay silent rather than speak in the wrong voice, and keep the
-- NPC for /lore share so the next release can voice it.
local function otherSpeakerKey(questID, kind, key)
    local entry = V.Get(key)
    if not (ns.english and entry and entry.w and entry.w ~= "" and entry.w ~= "Narrator") then return key end
    local guid, shown = npcGUID(), UnitName("npc")
    if not (guid and shown) or (canaccessvalue and not canaccessvalue(shown)) or shown == entry.w then return key end
    local unitType, _, _, _, _, id = strsplit("-", guid)
    local npcID = tonumber(id)
    -- a recording of this very NPC plays whoever they are: Shara Blazen, who takes Strahnbrad Mystery from the Horde,
    -- isn't among the people the journal knows, so Kundric Zanden's take played for her (Donkeyman, 2026-12-18)
    local alt = unitType == "Creature" and npcID and ("%s:n%d"):format(key, npcID)
    if alt and V.Get(alt) then return alt end
    local people = ns.Lore and ns.Lore.people
    local known = false
    for _, n in ipairs(people or {}) do if n == shown then known = true; break end end
    if unitType ~= "Creature" or not npcID or not known then return key end -- a renamed NPC, an object, a player
    ns.db.otherGivers = ns.db.otherGivers or {}
    local o = ns.db.otherGivers[questID] or {}
    o[kind] = { name = shown, npcID = npcID, sex = UnitSex("npc") }
    ns.db.otherGivers[questID] = o
    if ns.settings.debug then ns.pr(("debug: %s is voiced by %s, not %s: silent"):format(key, entry.w, shown)) end
    return nil
end

-- A page that reads differently for some characters ("Hail, young warrior..." for warriors, "Though you are not a
-- warrior..." for everyone else) has a recording for each version: the one whose words are on screen
local PAGE_TEXT = { detail = "GetQuestText", progress = "GetProgressText", complete = "GetRewardText" }
local function versionKey(questID, kind, key, text)
    local want = ns.TextCheck(questID)
    if not (key and want and want[kind:sub(1, 1) .. "2"] and ns.Share and ns.Share.TextCheck) then return key end
    if not text then
        local get = _G[PAGE_TEXT[kind] or ""]
        if get then
            local ok, t = pcall(get)
            text = ok and t or nil
        end
    end
    if type(text) ~= "string" or (canaccessvalue and not canaccessvalue(text)) then return key end
    local h = ns.Share.TextCheck(text, { name = ns.clean(UnitName("player")) })
    for i = 2, 5 do
        local check = want[kind:sub(1, 1) .. i]
        if not check then break end
        local alt = "q" .. questID .. ":" .. kind .. ":v" .. i
        if h == check and V.Get(alt) then return alt end
    end
    return key
end

-- A quest page played from the journal or the quest log: the version you were given, by the text you recorded, in the
-- voice of the NPC you had it from (or handed it to) when there is a recording of theirs. The Islander comes from the
-- warrior trainer of every capital: the log played Torm Ragetotem to one who took it from Baltus Fowler (Donkeyman)
function V.PageKey(questID, kind)
    local q = ns.db and ns.db.quests[questID]
    local key = "q" .. questID .. ":" .. kind
    local npc = q and (kind == "detail" and q.giver or q.ender)
    local npcID = type(npc) == "table" and (npc.kind == nil or npc.kind == "Creature") and tonumber(npc.npcID)
    if npcID and V.Get(key .. ":n" .. npcID) then key = key .. ":n" .. npcID end
    return versionKey(questID, kind, key, q and q[kind] or "")
end

-- The key for a quest page, with the right speaker when several NPCs give it (nil: stay silent). For DialogueUI.
function V.QuestKey(questID, kind)
    return versionKey(questID, kind, otherSpeakerKey(questID, kind, "q" .. questID .. ":" .. kind))
end

function onQuestPage(questID, kind, text, female)
    local key = versionKey(questID, kind, otherSpeakerKey(questID, kind, "q" .. questID .. ":" .. kind), text)
    pageShown(key)
    if key then notePage(key) end
    local silenced = not key
    local entry = key and V.Get(key)
    key = key or ("q" .. questID .. ":" .. kind)
    ns.lastQuestID = questID
    ns.lastKey = not silenced and key or nil -- no Play button with someone else's voice behind it
    if ns.settings.debug then
        ns.pr(("debug: %s page, quest %s -> %s %s"):format(kind, tostring(questID), key,
            entry and ("found in " .. entry.p) or "NOT in any voice pack"))
        if entry and not ns.settings.voice then ns.pr("debug: voice is turned off (/lore voice)") end
        if entry and ns.settings.skipHeard and ns.char.heard[key] then ns.pr("debug: skipped, already heard (option: don't repeat lines)") end
    end
    local function speak()
        if ns.settings.voice and entry then
            local heard = ns.char.heard
            -- a welcome you've been listening to for a while and then clicked past (thanks tranced93) stops for the
            -- quest, also when the quest page itself stays quiet (already heard). A quest that opens right after the
            -- welcome began (an auto-accept addon, a quick click) lets it finish first, then plays: in the background.
            -- A page you clicked to (an answer: Mordent Evenshade's long talks about Shen'dralas) is never cut: you asked
            -- for it, and the quest waits like any other page (the user, 2026-12-12: "when i talk and grab quests it
            -- overrides the other quest talking")
            local cutWelcome = handle and playingKey ~= key and isGreeting(playingKey) and not answers[playingKey]
            and GetTime() - startedTime >= 2 and ns.settings.questEndsGreeting ~= false
            if handle and playingKey == key then
                -- the same page event fired twice: keep talking, don't restart
            elseif ns.settings.skipHeard and heard[key] then
                if cutWelcome then V.Skip() end
            else
                local now = playingKey and handle and V.Get(playingKey)
                -- nobody is cut off: whoever is talking finishes first, and every page you open waits its turn, in
                -- order (several quests picked up in a row all get their voice; the speaker window's X skips ahead).
                -- A line counts as heard once it has really started (start below), not while it is still waiting.
                -- except a greeting: opening a quest means you've moved on, so the quest page takes over (long
                -- welcome speeches kept talking over the quest; thanks tranced93)
                if now and playingKey ~= key and not cutWelcome then
                    local waiting = false
                    for _, k in ipairs(queue or {}) do if k == key then waiting = true end end
                    if not waiting then V.Enqueue(key) end
                else
                    V.Play(key)
                end
            end
        elseif ns.settings.voice and ns.settings.ttsFallback and text then
            local heard = ns.char.heard
            if not (ns.settings.skipHeard and heard["tts:" .. key]) and V.Speak(text, female) then
                heard["tts:" .. key] = true
            end
        end
    end
    if V.WaitsForAccept(questID, kind) then
        -- option "Quest text only once accepted": it plays when you take the quest (V.OnQuestAccepted), the man's or
        -- the woman's voice noted now, while they're on screen; Listen plays it before that
        held = { id = questID, key = key, speak = speak }
        if ns.settings.debug then ns.pr("debug: the quest text waits until you accept the quest (option)") end
    else
        speak()
    end
    if not entry and not silenced and ns.PackHint then ns.PackHint(questID) end
    V.UpdateQuestButton()
end

-- option "Quest text only once accepted": a new quest's text plays once you take the quest, not when its window
-- opens. A leveling addon hands in a quest, the giver's next one opens by itself and started talking, also when it is
-- never taken (thanks Donkeyman). Turn-in pages play as before. DialogueUI's own auto-play asks here too
---@param questID number|string
---@param kind string?
function V.WaitsForAccept(questID, kind)
    if not (ns.settings.waitForAccept and kind == "detail") then return false end
    local t = accepted[questID]
    return not (t and GetTime() - t < 30)
end

function V.OnQuestAccepted(questID)
    if type(questID) ~= "number" then return end
    accepted[questID] = GetTime()
    local h = held
    if not (h and h.id == questID) then return end
    held = nil
    playedOnAccept = h.key
    h.speak()
end

-- the page that started as you took its quest: the quest window closing with the accept doesn't stop it
function V.PlayedOnAccept() return playedOnAccept end

function V.OnQuestClosed()
    -- only NPC lines stop with the window; the narrator's recap after a turn-in keeps going
    local k = V.PlayingKey()
    if ns.settings.stopOnClose and k and k:sub(1, 1) == "q" and k ~= playedOnAccept then
        local pending = queue
        V.Stop()
        if pending and #pending > 0 then V.PlayQueue(pending, nil, true) end
    end
end

-- ---------------------------------------------------------------- play/stop button on the quest window
local btn, marker, recapBtn, listenTab, recapTab
local ICON_LISTEN, ICON_STOP = "Interface\\Icons\\Ability_Warrior_BattleShout", "Interface\\Icons\\Spell_Holy_Silence"
-- the quest window's Listen, as a button or a side tab, while it is on screen (the tour's tip points at it)
function V.ListenButton()
    if btn and btn:IsVisible() then return btn end
    if listenTab and listenTab:IsVisible() then return listenTab end
end

function V.UpdateQuestButton()
    if not btn then return end
    local has = ns.lastKey and V.Get(ns.lastKey)
    local tabs = ns.settings.questTabs and listenTab ~= nil -- option: tabs on the window's side instead of buttons in it
    btn:SetShown(has and not tabs and true or false)
    btn:SetText(handle and L["Stop"] or L["Listen"])
    if listenTab then
        listenTab:SetShown(has and tabs and true or false)
        listenTab.icon:SetTexture(handle and ICON_STOP or ICON_LISTEN)
    end
    -- Recap: the story so far in this quest's chapter, as the panel beside the quest log tells it (the last step you
    -- finished, or the chapter's introduction); handy when handing in a quest whose start you've forgotten
    local rkey
    if recapBtn and ns.lastQuestID and ns.StoryLog and not ns.settings.journalOnly then
        local arc, step = ns.StoryLog.ChapterOf(ns.lastQuestID)
        if arc then
            local _, k = ns.StoryLog.StorySoFar(arc, step)
            if k and V.Get(k) then rkey = k; recapBtn.chapter = arc.title; if recapTab then recapTab.chapter = arc.title end end
        end
    end
    if recapBtn then
        recapBtn.key = rkey
        recapBtn:SetShown(rkey and not tabs and true or false)
        recapBtn:SetText(owner == recapBtn and handle and L["Stop"] or L["Recap"])
        -- beside Listen on one row, or in its place when the quest has no voice (thanks Azona)
        recapBtn:ClearAllPoints()
        if btn:IsShown() then recapBtn:SetPoint("RIGHT", btn, "LEFT", -4, 0)
        else recapBtn:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0) end
    end
    if recapTab then
        recapTab.key = rkey
        recapTab:SetShown(rkey and tabs and true or false)
        recapTab.icon:SetTexture(owner == recapTab and handle and ICON_STOP or "Interface\\Icons\\INV_Misc_Book_09")
        recapTab:ClearAllPoints()
        if has then recapTab:SetPoint("TOPLEFT", listenTab, "BOTTOMLEFT", 0, -4)
        else recapTab:SetPoint("TOPLEFT", listenTab, "TOPLEFT", 0, 0) end
    end
    -- "New in WoW: Forever" for quests that were not in Classic, and whether it has a voice yet
    local new = ns.settings.newMarker and ns.lastQuestID and ns.IsNew(ns.lastQuestID)
    marker:SetShown(new and true or false)
    if new then
        -- next to the Listen button, or where it would be; never behind the portrait on the left
        marker:ClearAllPoints()
        if has and not tabs and recapBtn and recapBtn:IsShown() then marker:SetPoint("TOPRIGHT", btn, "BOTTOMRIGHT", 0, -4)
        elseif has and not tabs then marker:SetPoint("RIGHT", btn, "LEFT", -8, 0)
        else marker:SetPoint("RIGHT", QuestFrame, "TOPRIGHT", -30, -40) end
        marker:SetText(has and L["New in WoW: Forever"] or L["New in WoW: Forever  |cff9d9d9d· voice coming soon|r"])
    end
end

-- The saved handle is for a /reload, where the line keeps playing and is stopped here. After a real login (or a crash)
-- the same number belongs to some other sound, which must not be stopped.
local entering = CreateFrame("Frame")
entering:RegisterEvent("PLAYER_ENTERING_WORLD")
entering:SetScript("OnEvent", function(self, _, isInitialLogin)
    self:UnregisterAllEvents()
    if ns.db.playing and not isInitialLogin then StopSound(ns.db.playing, 400) end
    ns.db.playing = nil
end)

table.insert(ns.onLogin, function()
    if not QuestFrame then return end
    local layer = ns.Overlay(QuestFrame)
    btn = CreateFrame("Button", nil, layer, "UIPanelButtonTemplate")
    btn:SetSize(70, 20); ns.FitButton(btn)
    -- where it sits: the top right of the quest window, or where you moved it (shift-drag; it overlapped other
    -- addons' buttons, thanks AstroCat). The Recap button and the "New in WoW: Forever" note go along.
    local function place()
        local pos = ns.settings.questBtnPos
        btn:ClearAllPoints()
        btn:SetPoint("TOPRIGHT", QuestFrame, "TOPRIGHT", pos and pos[1] or -30, pos and pos[2] or -30)
    end
    place()
    btn:SetMovable(true); btn:SetClampedToScreen(true)
    btn:RegisterForDrag("LeftButton")
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self.moving = true; self:StartMoving() end end)
    btn:SetScript("OnDragStop", function(self)
        if not self.moving then return end
        self.moving = nil
        self:StopMovingOrSizing()
        local s = self:GetEffectiveScale() / QuestFrame:GetEffectiveScale()
        ns.settings.questBtnPos = { math.floor(self:GetRight() * s - QuestFrame:GetRight() + 0.5),
            math.floor(self:GetTop() * s - QuestFrame:GetTop() + 0.5) }
        place()
    end)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(handle and L["Stop"] or L["Listen"])
        GameTooltip:AddLine(L["Shift-drag to move it, shift-right-click to put it back"], 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    btn.text = btn:GetFontString()
    btn:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            if IsShiftKeyDown() then ns.settings.questBtnPos = nil; place() end
            return
        end
        if handle then V.Stop() elseif ns.lastKey then V.Play(ns.lastKey) end
        V.UpdateQuestButton()
    end)
    btn:Hide()
    recapBtn = CreateFrame("Button", nil, layer, "UIPanelButtonTemplate")
    recapBtn:SetSize(70, 20); ns.FitButton(recapBtn)
    recapBtn:SetPoint("RIGHT", btn, "LEFT", -4, 0)
    recapBtn:SetScript("OnClick", function(self)
        if owner == self and handle then V.Stop() elseif self.key then V.Play(self.key, self) end
        V.UpdateQuestButton()
    end)
    recapBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(L["The story so far"])
        if self.chapter then GameTooltip:AddLine(self.chapter, 1, 1, 1) end
        GameTooltip:Show()
    end)
    recapBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    recapBtn:Hide()
    -- the same two as tabs on the window's right side, like the journal's (option "Side tabs on the quest window"):
    -- the game's own side tab where it has one (the icon fills the tab, cut to its shape), else one of our own
    local function sideTab(icon, onClick, tip)
        local ok, tab = pcall(CreateFrame, "Button", nil, layer, "LargeSideTabButtonTemplate")
        if ok and tab and tab.Icon and tab.SetFillToInterior and tab.SetCustomOnMouseUpHandler then
            tab.Icon:SetTexture(icon)
            tab:SetFillToInterior(true)
            tab.icon = tab.Icon -- the code below swaps the icon (Listen / Stop)
            tab:SetCustomOnMouseUpHandler(function(self, button, upInside)
                if button == "LeftButton" and upInside then onClick(self) end
            end)
            tab.tooltipText = "" -- its text comes from tip(), which knows whether it talks
            function tab:GetTooltipTextSetupFunction() return function() tip(self) return true end end
            tab:Hide()
            return tab
        end
        local b = CreateFrame("Button", nil, layer)
        b:SetSize(48, 48)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        if not (b.bg.SetAtlas and pcall(b.bg.SetAtlas, b.bg, "common-sidetab")) then
            b.bg:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
        end
        b.bg:SetSize(48, 52); b.bg:SetPoint("CENTER")
        b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(30, 30); b.icon:SetPoint("CENTER", -2, 0)
        b.icon:SetTexture(icon); b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
        hl:SetBlendMode("ADD"); hl:SetPoint("TOPLEFT", b.icon, -2, 2); hl:SetPoint("BOTTOMRIGHT", b.icon, 2, -2)
        b:SetScript("OnClick", onClick)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); tip(self); GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:Hide()
        return b
    end
    listenTab = sideTab(ICON_LISTEN, function()
        if handle then V.Stop() elseif ns.lastKey then V.Play(ns.lastKey) end
        V.UpdateQuestButton()
    end, function() GameTooltip:AddLine(handle and L["Stop"] or L["Listen"], 1, 1, 1) end)
    -- just outside the window's right edge: the classic quest window's art ends about 30 pixels inside its frame
    local modern = QuestFrame.NineSlice or QuestFrame.PortraitContainer
    listenTab:SetPoint("TOPLEFT", QuestFrame, "TOPRIGHT", modern and -3 or -33, -60)
    recapTab = sideTab("Interface\\Icons\\INV_Misc_Book_09", function(self)
        if owner == self and handle then V.Stop() elseif self.key then V.Play(self.key, self) end
        V.UpdateQuestButton()
    end, function(self)
        GameTooltip:AddLine(L["Recap"], 1, 1, 1)
        GameTooltip:AddLine(L["The story so far"])
        if self.chapter then GameTooltip:AddLine(self.chapter, 1, 1, 1) end
    end)
    marker = layer:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    marker:SetPoint("RIGHT", btn, "LEFT", -8, 0)
    marker:SetTextColor(0.35, 0.85, 0.8) -- teal, like the WoW: Forever logo
    marker:Hide()
    layer.onClose = function() ns.lastQuestID = nil; marker:Hide() end
end)

-- ---------------------------------------------------------------- "Listen" in the quest log
-- Replays the quest giver's words for the selected quest. The client may use the classic quest log
-- (QuestLogFrame) or the retail map-based one (QuestMapFrame); a button is added to whichever exists.
local function selectedQuestID()
    local id = C_QuestLog.GetSelectedQuest and C_QuestLog.GetSelectedQuest()
    if (not id or id == 0) and GetQuestLogSelection and GetQuestLogTitle then
        local idx = GetQuestLogSelection()
        if idx and idx > 0 then id = select(8, GetQuestLogTitle(idx)) end
    end
    return (id and id > 0) and id or nil
end

local function logButton(parent, point, x, y, id)
    local b = CreateFrame("Button", nil, ns.Overlay(parent), "UIPanelButtonTemplate")
    b:SetSize(70, 20); ns.FitButton(b)
    -- where it sits, or where you moved it with shift-drag (saved per quest log, like the quest window's)
    local function place()
        local pos = ns.settings.logBtnPos and ns.settings.logBtnPos[id]
        b:ClearAllPoints()
        if pos then b:SetPoint("TOPRIGHT", parent, "TOPRIGHT", pos[1], pos[2]) else b:SetPoint(point, parent, point, x, y) end
    end
    place()
    b:SetMovable(true); b:SetClampedToScreen(true)
    b:RegisterForDrag("LeftButton")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self.moving = true; self:StartMoving() end end)
    b:SetScript("OnDragStop", function(self)
        if not self.moving then return end
        self.moving = nil
        self:StopMovingOrSizing()
        local sc = self:GetEffectiveScale() / parent:GetEffectiveScale()
        ns.settings.logBtnPos = ns.settings.logBtnPos or {}
        ns.settings.logBtnPos[id] = { math.floor(self:GetRight() * sc - parent:GetRight() + 0.5),
            math.floor(self:GetTop() * sc - parent:GetTop() + 0.5) }
        place()
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine((handle and playingKey == self.key) and L["Stop"] or L["Listen"])
        GameTooltip:AddLine(L["Shift-drag to move it, shift-right-click to put it back"], 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            if IsShiftKeyDown() and ns.settings.logBtnPos then ns.settings.logBtnPos[id] = nil; place() end
            return
        end
        if handle and playingKey == self.key then V.Stop() elseif self.key then V.Play(self.key) end
    end)
    local elapsed = 0
    b:SetScript("OnUpdate", function(self, dt)
        elapsed = elapsed + dt
        if elapsed < 0.25 then return end
        elapsed = 0
        local qid = selectedQuestID()
        self.key = qid and V.PageKey(qid, "detail") or nil
        local has = self.key and V.Get(self.key)
        self:SetAlpha(has and 1 or 0)
        self:EnableMouse(has and true or false)
        self:SetText((handle and playingKey == self.key) and L["Stop"] or L["Listen"])
    end)
end

table.insert(ns.onLogin, function()
    if QuestLogFrame then logButton(QuestLogFrame, "TOPRIGHT", -44, -44, "log") end
    if QuestLogDetailFrame then logButton(QuestLogDetailFrame, "TOPRIGHT", -44, -44, "detail") end
    -- inside the details page, level with its Back button: above it sat on the map's full-screen button
    if QuestMapFrame and QuestMapFrame.DetailsFrame then logButton(QuestMapFrame.DetailsFrame, "TOPRIGHT", -28, -12, "map") end
end)

-- The voices play on the game's Dialog channel: switched off, Chronicle is silent and nothing says why. Say it once
-- at login (thanks Kryx).
table.insert(ns.onLogin, function()
    C_Timer.After(8, function()
        if not ns.settings.voice or ns.settings.journalOnly then return end
        if channelOff() then
            warned = true -- no second message when the first line can't play
            ns.pr(channelOffMessage(false))
        end
    end)
end)

-- ---------------------------------------------------------------- after a fight
-- What waits for "once the fight is over" (a Bestiary entry, a famous rare's story, a zone's note, a place found in a
-- fight) came when the game said you left combat. A paladin's bubble drops combat in the middle of a fight, and they
-- came then (the user, 2026-11-15: "when i bubble as paladin i think i loose combat and sometimes i get the zone
-- popup"). Calm: out of combat for CALM seconds, with no bubble or feigned death up.
local CALM = 5
-- Divine Shield, Divine Protection, Blessing of Protection, Feign Death: out of the fight a moment, still in it
local SHIELDS = { 642, 1020, 498, 5573, 1022, 5599, 10278, 5384 }
local SHIELD_NAMES = { "Divine Shield", "Divine Protection", "Blessing of Protection", "Feign Death" }
local fightEnd, fights, calmWaiting = -CALM, 0, {}
local function inFight() return InCombatLockdown() or UnitAffectingCombat("player") end
local function shielded()
    local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    for _, id in ipairs(get and SHIELDS or {}) do
        local ok, a = pcall(get, id)
        if ok and a ~= nil then return true end
    end
    -- English clients: a rank the list above lacks
    local byName = C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName
    for _, n in ipairs(byName and SHIELD_NAMES or {}) do
        local ok, a = pcall(byName, "player", n, "HELPFUL")
        if ok and a ~= nil then return true end
    end
    return false
end

function V.Calm()
    return not inFight() and GetTime() - fightEnd >= CALM - 0.1 and not shielded()
end

local function calmLater()
    local mine = fights
    C_Timer.After(CALM, function()
        if fights ~= mine or #calmWaiting == 0 or inFight() then return end -- a new fight: its end looks again
        if not V.Calm() then calmLater() return end -- a bubble still up
        local run = calmWaiting
        calmWaiting = {}
        for _, fn in ipairs(run) do fn() end
    end)
end

-- fn once it is calm: at once when it is, else after the fight (the same fn waiting twice runs once)
function V.WhenCalm(fn)
    if V.Calm() and #calmWaiting == 0 then return fn() end
    for _, f in ipairs(calmWaiting) do if f == fn then return end end
    calmWaiting[#calmWaiting + 1] = fn
    if not inFight() then calmLater() end
end

local fightEv = CreateFrame("Frame")
fightEv:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then fights = fights + 1 return end
    fightEnd = GetTime()
    if #calmWaiting > 0 then calmLater() end
end)
fightEv:RegisterEvent("PLAYER_REGEN_DISABLED")
fightEv:RegisterEvent("PLAYER_REGEN_ENABLED")
