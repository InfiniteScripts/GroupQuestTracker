--[[
    clm/init.lua - Chase Loot Manager

    Counts kills and tracks looted "chase" items from a curated list - logs
    killcount, timestamp, looter name, and item name per drop. Manages AdvLoot
    filters and warns when chase items could be lost.

    Clickable item links are cached in a small local SQLite DB (clm/links.db)
    that only holds the items we track. The first run with MQ2LinkDB loaded
    populates it; afterwards links work even without the plugin.

    Usage: /lua run clm
    Commands:
        /clm     - toggle UI
        /clmstop - stop the script
]]

local mq = require('mq')
require('ImGui')
local sqlite3 = require('lsqlite3')

local SCRIPT_NAME = 'CLM'
local LINKS_DB_PATH = mq.luaDir .. '\\clm\\links.db'

-----------------------------------------
-- Tracked items (edit / extend as needed)
-----------------------------------------

local EXPANSIONS = {
    'Empires of Kunark',
    'Ring of Scale',
    'The Burning Lands',
    'Torment of Velious',
    'Claws of Veeshan',
    'Terror of Luclin',
    'Night of Shadows',
    "Laurion's Song",
    'The Outer Brood',
}

local ITEMS_BY_EXPANSION = {
    ['Empires of Kunark'] = {
        "Bard's Golden Mask", "Blade of Defense", "Blade of Protection",
        "Blooddrop Earring", "Bloodlaced Blade", "Bloodlaced Bow",
        "Bloodlaced Dagger", "Burnt Cloak", "Burnt Effigy of Tsaph Katta",
        "Collector's Heirloom Necklace", "Crush", "Di`Zok Bow", "Dust Cloak",
        "Edge of the Di`Zok", "Fisherman's Dangle", "Golden Knight's Belt",
        "Golden Minstrel's Belt", "Golden Rogue's Belt", "Golden Rogue's Crescent",
        "Golden Rogue's Necklace", "Golden Sage's Choker", "Golden Sage's Earring",
        "Golden Soldier's Belt", "Golden Soldier's Neck Guard",
        "Golden Soldier's Stud", "Grey Cloak", "Guardian of Lost Hopes",
        "Guardian's Pauldron", "Iksar Bane", "Knight's Golden Ring", "Lifecleaver",
        "Mage's Golden Hoop", "Minstrel's Golden Ring", "Pale Cloak",
        "Pauldron of the Hero", "Petrified Egg", "Ring of the Gypsy",
        "Rogue's Golden Mask", "Rogue's Golden Ring", "Sage's Golden Mask",
        "Sage's Golden Ring", "Shark's Tooth Club", "Shattered Blade",
        "Skybarrage", "Skybreaker", "Skycleaver", "Skycrusher", "Skycutter",
        "Skygouger", "Skyiron Heater", "Skyiron Kite", "Skylance", "Skymaul",
        "Skypiercer", "Skyreach", "Skyripper", "Skywrack",
        "Soldier's Golden Mask", "Soldier's Golden Ring", "Staff of the Shai'din",
        "Swift Pauldron", "Symbol of the Dragon's Scale", "Taka, Slayer of Dragons",
        "Tower of Sebilis", "Weaver's Pauldron",
    },
    ['Ring of Scale'] = {
        -- No themed chase set; notable named drops per bonzz.com
        "Crestra's Earring", "Crestra's Empowered Elegant Earring",
        "Defender's Shield", "Scout's Pocketed Sling", "Unwilling Drake Harness",
    },
    ['The Burning Lands'] = {
        "Athletic Descending Moon Belt", "Athletic Descending Moon Earring",
        "Athletic Descending Moon Ring", "Descending Moon Amice of Adroitness",
        "Descending Moon Amice of Brilliance", "Descending Moon Amice of Vigor",
        "Descending Moon Charm of Brilliance", "Descending Moon Charm of Vigor",
        "Descending Moon Cloak of Security", "Descending Moon Idol of Adroitness",
        "Descending Moon Idol of Vigor", "Descending Moon Mask of Brilliance",
        "Descending Moon Mask of Vigor", "Descending Moon Necklace of Adroitness",
        "Descending Moon Necklace of Vigor", "Fleet Descending Moon Belt",
        "Fleet Descending Moon Earring", "Fleet Descending Moon Ring",
        "Guardian's Descending Moon Mask", "Ingenious Descending Moon Belt",
        "Ingenious Descending Moon Earring", "Ingenious Descending Moon Ring",
        "Quick Descending Moon Belt", "Quick Descending Moon Earring",
        "Quick Descending Moon Ring", "Savvy Descending Moon Belt",
        "Savvy Descending Moon Ring", "Secure Descending Moon Ring",
        "Summoner's Descending Moon Earring", "Vital Descending Moon Belt",
        "Vital Descending Moon Earring", "Vital Descending Moon Ring",
    },
    ['Torment of Velious'] = {
        "Athletic Ice Encrusted Belt", "Fleet Ice Encrusted Belt",
        "Guardian's Ice Encrusted Mask", "Ice Encrusted Amice of Adroitness",
        "Ice Encrusted Amice of Brilliance", "Ice Encrusted Amice of Vigor",
        "Ice Encrusted Arcane Staff", "Ice Encrusted Athame", "Ice Encrusted Axe",
        "Ice Encrusted Battle Rod", "Ice Encrusted Battle Staff",
        "Ice Encrusted Buckler", "Ice Encrusted Charm of Brilliance",
        "Ice Encrusted Charm of Security", "Ice Encrusted Charm of Vigor",
        "Ice Encrusted Cloak of Adroitness", "Ice Encrusted Cloak of Brilliance",
        "Ice Encrusted Cloak of Security", "Ice Encrusted Club",
        "Ice Encrusted Compound Bow", "Ice Encrusted Dagger",
        "Ice Encrusted Devotional Staff", "Ice Encrusted Earring of Adroitness",
        "Ice Encrusted Earring of Brilliance", "Ice Encrusted Earring of Vigor",
        "Ice Encrusted Great Axe", "Ice Encrusted Great Sword",
        "Ice Encrusted Hammer", "Ice Encrusted Idol of Adroitness",
        "Ice Encrusted Idol of Brilliance", "Ice Encrusted Idol of Vigor",
        "Ice Encrusted Injection Dagger", "Ice Encrusted Katar",
        "Ice Encrusted Kite Shield", "Ice Encrusted Long Spear",
        "Ice Encrusted Longbow", "Ice Encrusted Mace",
        "Ice Encrusted Mask of Brilliance", "Ice Encrusted Mask of Vigor",
        "Ice Encrusted Maul", "Ice Encrusted Necklace of Adroitness",
        "Ice Encrusted Necklace of Security", "Ice Encrusted Necklace of Vigor",
        "Ice Encrusted Pick", "Ice Encrusted Ring of Adroitness",
        "Ice Encrusted Ring of Brilliance", "Ice Encrusted Ring of Vigor",
        "Ice Encrusted Short Spear", "Ice Encrusted Sword",
        "Ice Encrusted Tower Shield", "Ice Encrusted Wand",
        "Ice Encrusted War Axe", "Ice Encrusted War Hammer",
        "Ingenious Ice Encrusted Belt", "Quick Ice Encrusted Belt",
        "Savvy Ice Encrusted Belt", "Summoner's Ice Encrusted Earring",
        "Vital Ice Encrusted Belt",
    },
    ['Claws of Veeshan'] = {
        "Ornate Restless Axe", "Ornate Restless Buckler",
        "Ornate Restless Claw Primary", "Ornate Restless Claw Secondary",
        "Ornate Restless Dagger", "Ornate Restless Falchion",
        "Ornate Restless Great Axe", "Ornate Restless Greater Axe",
        "Ornate Restless Halberd", "Ornate Restless Hammer",
        "Ornate Restless Katar", "Ornate Restless Kite Shield",
        "Ornate Restless Knuckles", "Ornate Restless Lance",
        "Ornate Restless Long Spear", "Ornate Restless Mace",
        "Ornate Restless Maul", "Ornate Restless Recurve Bow",
        "Ornate Restless Short Spear", "Ornate Restless Short Staff",
        "Ornate Restless Simple Bow", "Ornate Restless Staff",
        "Ornate Restless Tower Shield", "Ornate Restless Wand",
    },
    ['Terror of Luclin'] = {
        "Blood-Soaked Amice of Adroitness", "Blood-Soaked Amice of Brilliance",
        "Blood-Soaked Amice of Vigor", "Blood-Soaked Arcane Staff",
        "Blood-Soaked Athame", "Blood-Soaked Axe", "Blood-Soaked Baton",
        "Blood-Soaked Belt of Adroitness", "Blood-Soaked Belt of Brilliance",
        "Blood-Soaked Belt of Vigor", "Blood-Soaked Bow", "Blood-Soaked Broadsword",
        "Blood-Soaked Censer", "Blood-Soaked Charm of Brilliance",
        "Blood-Soaked Charm of Security", "Blood-Soaked Charm of Vigor",
        "Blood-Soaked Claymore", "Blood-Soaked Cloak of Adroitness",
        "Blood-Soaked Cloak of Brilliance", "Blood-Soaked Cloak of Security",
        "Blood-Soaked Compound Bow", "Blood-Soaked Earring of Adroitness",
        "Blood-Soaked Earring of Brilliance", "Blood-Soaked Earring of Vigor",
        "Blood-Soaked Fighting Staff", "Blood-Soaked Flanged Mace",
        "Blood-Soaked Foil", "Blood-Soaked Great Axe", "Blood-Soaked Great Mace",
        "Blood-Soaked Halberd", "Blood-Soaked Hammer", "Blood-Soaked Hooked Knife",
        "Blood-Soaked Idol of Adroitness", "Blood-Soaked Idol of Brilliance",
        "Blood-Soaked Idol of Vigor", "Blood-Soaked Katar",
        "Blood-Soaked Kite Shield", "Blood-Soaked Knife", "Blood-Soaked Mace",
        "Blood-Soaked Mask of Adroitness", "Blood-Soaked Mask of Brilliance",
        "Blood-Soaked Necklace of Adroitness", "Blood-Soaked Necklace of Security",
        "Blood-Soaked Necklace of Vigor", "Blood-Soaked Ring of Adroitness",
        "Blood-Soaked Ring of Brilliance", "Blood-Soaked Ring of Vigor",
        "Blood-Soaked Spear", "Blood-Soaked Spiked Shield", "Blood-Soaked Sword",
        "Blood-Soaked Tower Shield", "Blood-Soaked Wand", "Blood-Soaked War Hammer",
        "Guardian's Blood-Soaked Mask", "Summoner's Blood-Soaked Earring",
    },
    ['Night of Shadows'] = {
        "Petroglyphic Athame Ornament", "Petroglyphic Axe Ornament",
        "Petroglyphic Bardiche Ornament", "Petroglyphic Basher Ornament",
        "Petroglyphic Broadsword Ornament", "Petroglyphic Buckler Ornament",
        "Petroglyphic Censer Ornament", "Petroglyphic Club Ornament",
        "Petroglyphic Fighting Staff Ornament", "Petroglyphic Fire Poker Ornament",
        "Petroglyphic Fist Ornament", "Petroglyphic Flanged Mace Ornament",
        "Petroglyphic Great Censer Ornament", "Petroglyphic Hammer Ornament",
        "Petroglyphic Hooked Dagger Ornament", "Petroglyphic Katar Ornament",
        "Petroglyphic Longbow Ornament", "Petroglyphic Mace Ornament",
        "Petroglyphic Maul Ornament", "Petroglyphic Medium Shield Ornament",
        "Petroglyphic Pick Ornament", "Petroglyphic Punching Dagger Ornament",
        "Petroglyphic Rapier Ornament", "Petroglyphic Riding Bow Ornament",
        "Petroglyphic Scimitar Ornament", "Petroglyphic Short Spear Ornament",
        "Petroglyphic Spear Ornament", "Petroglyphic Spiral Dagger Ornament",
        "Petroglyphic Staff Ornament", "Petroglyphic Sword Ornament",
        "Petroglyphic Tower Shield Ornament", "Petroglyphic Two Headed Spear Ornament",
        "Petroglyphic Wand Ornament", "Petroglyphic War Sword Ornament",
    },
    ["Laurion's Song"] = {
        "Bow of Memoryforged Desolation", "Brilliant Amice of Memoryforged Desolation",
        "Brilliant Belt of Memoryforged Desolation", "Brilliant Charm of Memoryforged Desolation",
        "Brilliant Cloak of Memoryforged Desolation", "Brilliant Earring of Memoryforged Desolation",
        "Brilliant Idol of Memoryforged Desolation", "Brilliant Mask of Memoryforged Desolation",
        "Brilliant Ring of Memoryforged Desolation", "Broadsword of Memoryforged Desolation",
        "Censer of Memoryforged Desolation", "Compound Bow of Memoryforged Desolation",
        "Fighting Staff of Memoryforged Desolation", "Flanged Mace of Memoryforged Desolation",
        "Foil of Memoryforged Desolation", "Great Axe of Memoryforged Desolation",
        "Great Mace of Memoryforged Desolation", "Guardian's Mask of Memoryforged Desolation",
        "Halberd of Memoryforged Desolation", "Hooked Knife of Memoryforged Desolation",
        "Katar of Memoryforged Desolation", "Kite Shield of Memoryforged Desolation",
        "Knife of Memoryforged Desolation", "Mace of Memoryforged Desolation",
        "Secure Cloak of Memoryforged Desolation", "Secure Necklace of Memoryforged Desolation",
        "Sword of Memoryforged Desolation", "Spiked Shield of Memoryforged Desolation",
        "Spear of Memoryforged Desolation", "Summoner's Earring of Memoryforged Desolation",
        "Tower Shield of Memoryforged Desolation", "Two Headed Spear of Memoryforged Desolation",
        "Vigorous Amice of Memoryforged Desolation", "Vigorous Charm of Memoryforged Desolation",
        "Vigorous Earring of Memoryforged Desolation", "Vigorous Idol of Memoryforged Desolation",
        "Vigorous Ring of Memoryforged Desolation", "Wand of Memoryforged Desolation",
    },
    ['The Outer Brood'] = {
        -- No new chase set; Laurion's Song "Memoryforged Desolation" loot continues
        "Bow of Memoryforged Desolation", "Brilliant Amice of Memoryforged Desolation",
        "Brilliant Belt of Memoryforged Desolation", "Brilliant Charm of Memoryforged Desolation",
        "Brilliant Cloak of Memoryforged Desolation", "Brilliant Earring of Memoryforged Desolation",
        "Brilliant Idol of Memoryforged Desolation", "Brilliant Mask of Memoryforged Desolation",
        "Brilliant Ring of Memoryforged Desolation", "Broadsword of Memoryforged Desolation",
        "Censer of Memoryforged Desolation", "Compound Bow of Memoryforged Desolation",
        "Fighting Staff of Memoryforged Desolation", "Flanged Mace of Memoryforged Desolation",
        "Foil of Memoryforged Desolation", "Great Axe of Memoryforged Desolation",
        "Great Mace of Memoryforged Desolation", "Guardian's Mask of Memoryforged Desolation",
        "Halberd of Memoryforged Desolation", "Hooked Knife of Memoryforged Desolation",
        "Katar of Memoryforged Desolation", "Kite Shield of Memoryforged Desolation",
        "Knife of Memoryforged Desolation", "Mace of Memoryforged Desolation",
        "Secure Cloak of Memoryforged Desolation", "Secure Necklace of Memoryforged Desolation",
        "Sword of Memoryforged Desolation", "Spiked Shield of Memoryforged Desolation",
        "Spear of Memoryforged Desolation", "Summoner's Earring of Memoryforged Desolation",
        "Tower Shield of Memoryforged Desolation", "Two Headed Spear of Memoryforged Desolation",
        "Vigorous Amice of Memoryforged Desolation", "Vigorous Charm of Memoryforged Desolation",
        "Vigorous Earring of Memoryforged Desolation", "Vigorous Idol of Memoryforged Desolation",
        "Vigorous Ring of Memoryforged Desolation", "Wand of Memoryforged Desolation",
    },
}

-- Combined set across all expansions for loot-event matching
local TRACKED_SET = {}
local TRACKED_COUNT = 0
for _, exp in ipairs(EXPANSIONS) do
    for _, n in ipairs(ITEMS_BY_EXPANSION[exp] or {}) do
        TRACKED_SET[n:lower()] = n
        TRACKED_COUNT = TRACKED_COUNT + 1
    end
end

-----------------------------------------
-- State
-----------------------------------------

local Open = true
local Terminate = false
local Running = true
local forceFrontTab = true   -- snap to the Counter tab whenever the window opens
local KillCount = 0
local LootCount = 0
local LootLog = {}              -- {killCount, time, character, item}
local StartTime = os.time()
local AudioAlert = true
local SelectedExpansionIdx = 1

-- AdvLoot filter management. EQ stores loot filters per character in its
-- userdata dir as LF_<type>_<Char>_<server>.ini, one line per item:
--   ITEM_ID^ICON_ID^ITEM_NAME
-- Types: AN = Always Need, AG = Always Greed, Nvr = Never, Rnd = Random/Roll.
local groupMembers = {}
local selectedMemberIdx = 1
local EQ_USERDATA = 'C:\\Users\\Public\\Daybreak Game Company\\Installed Games\\EverQuest\\userdata'
local EQ_SERVER = 'yelinak'
-- EQ Advanced Loot window + its "Apply Filters" checkbox control.
local ADVLOOT_WND = 'AdvancedLootWnd'
local ADVLOOT_FILTER_CHK = 'ADLW_ApplyFiltersCheck'
local ADVLOOT_OPEN_CMD = '/advloot'  -- command that opens the AdvLoot window
local filterStatus = ''
local lootRiskText = nil       -- red top-of-window warning, or nil when safe
local ComputeLootRisk          -- forward declaration (defined below)
-- Cached "Apply Filters" state for the character shown in the dropdown.
local applyFilterCheckChar = nil  -- char the cached state belongs to
local applyFilterState = nil      -- true/false/nil(unknown)
local needsApplyFilterCheck = false

-----------------------------------------
-- Link cache (small local SQLite DB of only our tracked items)
-----------------------------------------

-- LinkCache[name] = string (clickable link), false (looked up, none), or nil.
local LinkCache = {}
local CachedLinkCount = 0   -- how many links loaded from / saved to the local DB

-- True only if MQ2LinkDB is loaded; required to resolve NEW links. Cached links
-- in links.db still work without it.
local LinkDBAvailable = false
do
    local ok, loaded = pcall(function() return mq.TLO.Plugin('MQ2LinkDB').IsLoaded() end)
    LinkDBAvailable = ok and loaded == true
end

-- Open (creating if missing) the small links DB and ensure the schema exists.
local linksDb = sqlite3.open(LINKS_DB_PATH)
if linksDb then
    linksDb:exec([[CREATE TABLE IF NOT EXISTS links (
        name TEXT PRIMARY KEY,
        link TEXT NOT NULL
    );]])
end

-- Load all cached links from the local DB into memory.
local function LoadCachedLinks()
    if not linksDb then return end
    for row in linksDb:nrows('SELECT name, link FROM links') do
        if row.name and row.link and row.link ~= '' then
            LinkCache[row.name] = row.link
            CachedLinkCount = CachedLinkCount + 1
        end
    end
end

-- Persist one resolved link to the local DB.
local function SaveLink(name, link)
    if not linksDb then return end
    local stmt = linksDb:prepare('INSERT OR REPLACE INTO links (name, link) VALUES (?, ?)')
    if not stmt then return end
    stmt:bind_values(name, link)
    stmt:step()
    stmt:finalize()
end

-- Return a cached link (string) or false. Resolves+persists a new one via
-- MQ2LinkDB if available and not yet cached.
local function ResolveItemLink(name)
    local cached = LinkCache[name]
    if type(cached) == 'string' then return cached end
    if cached == false then
        -- Previously missed; retry only if the plugin is now available.
        if not LinkDBAvailable then return false end
    end
    if not LinkDBAvailable then return false end

    local link = mq.TLO.LinkDB('=' .. name)()
    if link and link ~= '' and link ~= 'NULL' then
        LinkCache[name] = link
        CachedLinkCount = CachedLinkCount + 1
        SaveLink(name, link)
        return link
    end
    LinkCache[name] = false
    return false
end

-----------------------------------------
-- Helpers
-----------------------------------------

local function normName(s)
    if not s then return '' end
    s = s:lower():gsub('^%s+', ''):gsub('%s+$', '')
    s = s:gsub('^a ', ''):gsub('^an ', ''):gsub('^the ', '')
    -- Strip trailing punctuation
    s = s:gsub('[%.!,]+$', '')
    return s
end

local function trackedHit(itemName)
    return TRACKED_SET[normName(itemName)]
end

local function logLoot(character, itemName)
    local canonical = trackedHit(itemName)
    if not canonical then return end
    LootCount = LootCount + 1
    table.insert(LootLog, {
        killCount = KillCount,
        time = os.date('%H:%M:%S'),
        character = character or '?',
        item = canonical,
    })
    print(string.format('\a-t[%s]\ax \ag*** %s looted %s (kill #%d)', SCRIPT_NAME,
        character or '?', canonical, KillCount))
    if AudioAlert then
        mq.cmd('/beep')
        mq.cmd('/beep')
        mq.cmd('/beep')
    end
end

-----------------------------------------
-- Events
-----------------------------------------

local function onKill()
    if Running then KillCount = KillCount + 1 end
end

local function onLootSelf(line, item)
    if not Running then return end
    logLoot(mq.TLO.Me.CleanName() or 'me', item)
end

local function onLootOther(line, who, item)
    if not Running then return end
    logLoot(who, item)
end

-- Kill events
mq.event('kc_self',  'You have slain #1#',     onKill)
mq.event('kc_group', '#1# was slain by #2#',   onKill)

-- Loot events
mq.event('kc_loot_self',   'You have looted #1#',    onLootSelf)
mq.event('kc_loot_other',  '#1# has looted #2#',     onLootOther)
mq.event('kc_loot_other2', '--#1# has looted #2#--', onLootOther)

-----------------------------------------
-- Binds
-----------------------------------------

mq.bind('/clm', function() Open = not Open; if Open then forceFrontTab = true end end)
mq.bind('/clmstop', function() Open = false; Terminate = true end)

-----------------------------------------
-- UI
-----------------------------------------

local function formatTime(sec)
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    return string.format('%02d:%02d:%02d', h, m, s)
end

-- Build the group-member dropdown list: self first, then real PCs (no mercs).
local function RefreshGroupMembers()
    groupMembers = {}
    local me = mq.TLO.Me.CleanName()
    if me then table.insert(groupMembers, me) end
    local count = mq.TLO.Group.Members() or 0
    for i = 1, count do
        local m = mq.TLO.Group.Member(i)
        local nm = m and m.CleanName() or nil
        local mtype = m and m.Type() or nil
        if nm and nm ~= me and mtype ~= 'Mercenary' and mtype ~= 'Pet' then
            table.insert(groupMembers, nm)
        end
    end
    if selectedMemberIdx > #groupMembers then selectedMemberIdx = 1 end
end

-- Write/merge tracked items into the selected character's loot-filter INI.
-- lfType is the EQ file tag (AN, AG, Nvr, Rnd); label is for status text.
-- Existing entries are preserved and de-duplicated by item ID.
local function WriteLootFilter(lfType, label, doReload)
    if #groupMembers == 0 then RefreshGroupMembers() end
    local char = groupMembers[selectedMemberIdx]
    if not char then return end
    local path = string.format('%s\\LF_%s_%s_%s.ini', EQ_USERDATA, lfType, char, EQ_SERVER)
    local header = '#ITEM_ID^ICON_ID^ITEM_NAME'

    -- Read existing lines, keyed/ordered by item ID.
    local order, byId = {}, {}
    local f = io.open(path, 'r')
    if f then
        for line in f:lines() do
            if line ~= '' and line:sub(1, 1) ~= '#' then
                local id = line:match('^(%d+)%^')
                if id then
                    if not byId[id] then table.insert(order, id) end
                    byId[id] = line
                end
            end
        end
        f:close()
    end

    -- Merge in tracked items that have a resolved link (gives us the real ID).
    local added, skipped, seen = 0, 0, {}
    for _, exp in ipairs(EXPANSIONS) do
        for _, name in ipairs(ITEMS_BY_EXPANSION[exp] or {}) do
            if not seen[name] then
                seen[name] = true
                local link = ResolveItemLink(name)
                local id, icon
                if link then
                    local ok, p = pcall(mq.ParseItemLink, link)
                    if ok and p and p.itemID and p.itemID > 0 then
                        id = tostring(p.itemID)
                        icon = tostring(p.iconID or p.icon or 0)
                    end
                end
                if id then
                    if not byId[id] then table.insert(order, id); added = added + 1 end
                    byId[id] = string.format('%s^%s^%s', id, icon, name)
                else
                    skipped = skipped + 1
                end
            end
        end
    end

    local out = io.open(path, 'w')
    if not out then
        filterStatus = 'ERROR: cannot write ' .. path
        print(string.format('\a-t[%s]\ax \ar%s', SCRIPT_NAME, filterStatus))
        return
    end
    out:write(header .. '\n')
    for _, id in ipairs(order) do out:write(byId[id] .. '\n') end
    out:close()

    filterStatus = string.format('%s: +%d new, %d skipped (no link) -> %s', label, added, skipped, char)
    print(string.format('\a-t[%s]\ax \ag%s', SCRIPT_NAME, filterStatus))

    if doReload then
        -- /reload makes EQ re-read the loot-filter files immediately (the toon
        -- briefly reloads). Route to the selected character.
        local me = mq.TLO.Me.CleanName()
        if char == me then
            mq.cmd('/reload')
        else
            mq.cmdf('/dex %s /reload', char)
        end
        print(string.format('\a-t[%s]\ax \ay%s issued /reload - filters refreshed.', SCRIPT_NAME, char))
    end
    ComputeLootRisk()
end

-- Read an LF_<type> file for a character into a set of item IDs.
local function ReadLFIds(char, lfType)
    local set = {}
    local path = string.format('%s\\LF_%s_%s_%s.ini', EQ_USERDATA, lfType, char, EQ_SERVER)
    local f = io.open(path, 'r')
    if not f then return set end
    for line in f:lines() do
        if line ~= '' and line:sub(1, 1) ~= '#' then
            local id = line:match('^(%d+)%^')
            if id then set[id] = true end
        end
    end
    f:close()
    return set
end

-- Read the local toon's AdvLoot "Apply Filters" checkbox. true/false, or nil if
-- the window isn't open (state unreadable).
local function GetApplyFilters()
    local ok, v = pcall(function()
        return mq.TLO.Window(ADVLOOT_WND).Child(ADVLOOT_FILTER_CHK).Checked()
    end)
    if ok and v ~= nil then return v end
    return nil
end

-- Flip a character's "Apply Filters" checkbox (window must be open). Local toon
-- directly; peers via DanNet.
local function ToggleApplyFiltersFor(char)
    local cmd = string.format('/notify %s %s leftmouseup', ADVLOOT_WND, ADVLOOT_FILTER_CHK)
    if char == mq.TLO.Me.CleanName() then
        mq.cmd(cmd)
    else
        mq.cmdf('/dex %s %s', char, cmd)
    end
end

-- Make sure the AdvLoot window is open on a character so its filter state is
-- readable. Local toon only opens if not already open; peers via DanNet.
local function OpenAdvLootFor(char)
    if not char then return end
    if char == mq.TLO.Me.CleanName() then
        local ok, isOpen = pcall(function() return mq.TLO.Window(ADVLOOT_WND).Open() end)
        if not (ok and isOpen) then mq.cmd(ADVLOOT_OPEN_CMD) end
    else
        mq.cmdf('/dex %s %s', char, ADVLOOT_OPEN_CMD)
    end
end

-- Open the AdvLoot window on every group member.
local function OpenAdvLootForAll()
    if #groupMembers == 0 then RefreshGroupMembers() end
    for _, m in ipairs(groupMembers) do
        OpenAdvLootFor(m)
        mq.delay(150)
    end
end

-- Query a character's "Apply Filters" state. Local read for self, DanNet for a
-- peer. Returns true/false, or nil if unknown.
local function GetApplyFiltersFor(char)
    if not char then return nil end
    if char == mq.TLO.Me.CleanName() then return GetApplyFilters() end
    local q = string.format('Window[%s].Child[%s].Checked', ADVLOOT_WND, ADVLOOT_FILTER_CHK)
    local ok = pcall(function()
        mq.cmdf('/squelch /dquery %s -q "%s"', char, q)
        mq.delay(300)
    end)
    if not ok then return nil end
    local r = mq.TLO.DanNet(char).Q(q)()
    if r == 'TRUE' then return true elseif r == 'FALSE' then return false end
    return nil
end

-- Does a character already hold an item (inventory + worn + bank)? Items are
-- LORE, so anyone who owns one can't win another - they're ineligible to roll.
-- Self is read locally; peers via DanNet. Cached per (char,id) for one scan.
local function CharOwnsItem(char, id, me, cache)
    local key = char .. '|' .. id
    if cache[key] ~= nil then return cache[key] end
    local has
    if char == me then
        local inv = mq.TLO.FindItemCount(tonumber(id))() or 0    -- inventory + worn
        local bank = mq.TLO.FindItemBankCount(tonumber(id))() or 0
        has = (inv + bank) > 0
    else
        local c = 0
        pcall(function()
            mq.cmdf('/squelch /dquery %s -q "FindItemCount[%s]"', char, id)
            mq.delay(250)
            c = c + (tonumber(mq.TLO.DanNet(char).Q('FindItemCount[' .. id .. ']')()) or 0)
            mq.cmdf('/squelch /dquery %s -q "FindItemBankCount[%s]"', char, id)
            mq.delay(250)
            c = c + (tonumber(mq.TLO.DanNet(char).Q('FindItemBankCount[' .. id .. ']')()) or 0)
        end)
        has = c > 0
    end
    cache[key] = has
    return has
end

-- A chase item is safe to drop only if ALL of:
--   * a master looter is set with "Apply Filters" on,
--   * the ML has the item on AR (Rnd) so it actually rolls, and
--   * at least one member who does NOT already own it (lore) has it on AN, so
--     there's an eligible winner.
-- Otherwise it can rot in the shared window or fail to roll. One red warning.
function ComputeLootRisk()
    RefreshGroupMembers()
    local me = mq.TLO.Me.CleanName()

    -- Resolve master looter name.
    local ml = nil
    local okml, mlname = pcall(function() return mq.TLO.Group.MasterLooter.CleanName() end)
    if okml and mlname and mlname ~= '' and mlname ~= 'NULL' then ml = mlname end

    local mlFiltersOn = ml and GetApplyFiltersFor(ml) or nil
    local mlRnd = ml and ReadLFIds(ml, 'Rnd') or {}

    -- Each member's Always-Need set.
    local anByMember = {}
    for _, m in ipairs(groupMembers) do anByMember[m] = ReadLFIds(m, 'AN') end

    -- Hard stops first (don't bother with ownership scans).
    if not ml then
        lootRiskText = 'No master looter set - chase items can be lost. Set an ML and put all items on AR.'
        return
    elseif mlFiltersOn == false then
        lootRiskText = string.format('Master looter %s has "Apply Filters" OFF - nothing will roll even with AR. Turn it on.', ml)
        return
    end

    print(string.format('\a-t[%s]\ax \ayChecking loot risk (scanning group inventories)...', SCRIPT_NAME))
    local ownCache = {}
    local atRisk, unknown, firstRisk, seen = 0, 0, nil, {}
    for _, exp in ipairs(EXPANSIONS) do
        for _, name in ipairs(ITEMS_BY_EXPANSION[exp] or {}) do
            if not seen[name] then
                seen[name] = true
                local link = ResolveItemLink(name)
                local id
                if link then
                    local ok, p = pcall(mq.ParseItemLink, link)
                    if ok and p and p.itemID and p.itemID > 0 then id = tostring(p.itemID) end
                end
                if not id then
                    unknown = unknown + 1
                else
                    local safe = false
                    if mlRnd[id] then
                        -- Need an eligible needer: AN set and doesn't already own it.
                        for _, m in ipairs(groupMembers) do
                            if anByMember[m][id] and not CharOwnsItem(m, id, me, ownCache) then
                                safe = true
                                break
                            end
                        end
                    end
                    if not safe then
                        atRisk = atRisk + 1
                        if not firstRisk then firstRisk = name end
                    end
                end
            end
        end
    end

    if atRisk > 0 then
        lootRiskText = string.format(
            '%d chase item(s) at risk: ML %s missing AR, or everyone with AN already owns the lore item (e.g. %s)',
            atRisk, ml, firstRisk)
    else
        lootRiskText = nil
    end
    if unknown > 0 and lootRiskText then
        lootRiskText = lootRiskText .. string.format('  [%d unlinked, unchecked]', unknown)
    end
end

local function renderUI()
    local opened, show = ImGui.Begin('Chase Loot Manager##MainWindow', Open, ImGuiWindowFlags.AlwaysAutoResize)
    if not opened then Open = false; ImGui.End(); return end
    if not show then ImGui.End(); return end

    if lootRiskText then
        ImGui.PushTextWrapPos(460)
        ImGui.TextColored(1, 0.2, 0.2, 1, 'WARNING: ' .. lootRiskText)
        ImGui.PopTextWrapPos()
        ImGui.Separator()
    end

    if not ImGui.BeginTabBar('##kcTabs') then ImGui.End(); return end

    local counterFlags = forceFrontTab and ImGuiTabItemFlags.SetSelected or 0
    local counterSel = ImGui.BeginTabItem('Counter', nil, counterFlags)
    forceFrontTab = false
    if counterSel then

    if Running then
        ImGui.PushStyleColor(ImGuiCol.Button, 0.7, 0.2, 0.2, 1)
        if ImGui.Button('Pause##kcToggle', 90, 0) then Running = false end
        ImGui.PopStyleColor()
    else
        ImGui.PushStyleColor(ImGuiCol.Button, 0.2, 0.6, 0.2, 1)
        if ImGui.Button('Start##kcToggle', 90, 0) then
            Running = true
            if StartTime == 0 then StartTime = os.time() end
        end
        ImGui.PopStyleColor()
    end
    ImGui.SameLine()
    if ImGui.Button('Reset##kcReset', 90, 0) then
        KillCount = 0
        LootCount = 0
        LootLog = {}
        StartTime = os.time()
    end

    ImGui.Separator()
    AudioAlert = ImGui.Checkbox('Audio alert on loot##kcAudio', AudioAlert)
    ImGui.Separator()
    ImGui.Text(string.format('Kills: %d', KillCount))
    ImGui.Text(string.format('Tracked loot: %d', LootCount))
    local elapsed = os.time() - StartTime
    ImGui.Text(string.format('Time: %s', formatTime(elapsed)))
    local hours = math.max(elapsed / 3600, 1 / 3600)
    ImGui.Text(string.format('Kills/hr: %.1f', KillCount / hours))

    ImGui.Separator()
    ImGui.Text(string.format('Loot Log (%d):', #LootLog))
    -- Height grows with entries: 1 row when empty, +1 per loot, capped so the
    -- window doesn't run off-screen (extra rows scroll).
    local rows = math.min(math.max(1, #LootLog), 15)
    local logHeight = rows * ImGui.GetTextLineHeightWithSpacing() + 8
    ImGui.BeginChild('##kcLootLog', 460, logHeight, true)
    local startIdx = math.max(1, #LootLog - 100) -- show last 100
    for idx = startIdx, #LootLog do
        local e = LootLog[idx]
        ImGui.TextColored(0.5, 1, 0.5, 1,
            string.format('#%d  %s  %s  %s', e.killCount, e.time, e.character, e.item))
    end
    ImGui.EndChild()

        ImGui.EndTabItem()
    end

    if ImGui.BeginTabItem('Tracked Items') then
        if not LinkDBAvailable then
            ImGui.TextColored(1, 0.8, 0.3, 1,
                string.format('MQ2LinkDB not loaded - using %d cached links only.', CachedLinkCount))
            ImGui.TextColored(1, 0.8, 0.3, 1, 'Load it to build/refresh: /plugin MQ2LinkDB load')
            ImGui.Separator()
        end
        ImGui.PushItemWidth(220)
        local newIdx = ImGui.Combo('Expansion##kcExp', SelectedExpansionIdx,
            EXPANSIONS, #EXPANSIONS)
        ImGui.PopItemWidth()
        if newIdx and newIdx >= 1 and newIdx <= #EXPANSIONS then
            SelectedExpansionIdx = newIdx
        end
        local exp = EXPANSIONS[SelectedExpansionIdx]
        local items = ITEMS_BY_EXPANSION[exp] or {}
        ImGui.SameLine()
        ImGui.TextColored(0.7, 0.9, 1, 1, string.format('%d items', #items))
        ImGui.Separator()

        ImGui.BeginChild('##kcItemList', 480, 360, true)
        for _, name in ipairs(items) do
            local hasLink = type(LinkCache[name]) == 'string'
            local label = name .. '##itm_' .. name
            if hasLink then
                ImGui.PushStyleColor(ImGuiCol.Text, 0.7, 0.4, 1, 1)   -- active link: purple
            else
                ImGui.PushStyleColor(ImGuiCol.Text, 1, 1, 1, 1)       -- no link: white
            end
            local clicked = ImGui.Selectable(label, false)
            ImGui.PopStyleColor()
            if clicked then
                -- Resolve from cache (or LinkDB), then execute the link directly so
                -- the item display window opens immediately (no chat middle-step).
                local link = ResolveItemLink(name)
                if link then
                    local ok = pcall(function()
                        local links = mq.ExtractLinks(link)
                        if links and #links > 0 then
                            mq.ExecuteTextLink(links[1])
                        else
                            print(link) -- fallback: show clickable link in chat
                        end
                    end)
                    if not ok then print(link) end
                else
                    print(string.format('\a-t[%s]\ax \ayNo link cached for %s (load MQ2LinkDB to build it)', SCRIPT_NAME, name))
                end
            end
        end
        ImGui.EndChild()
        ImGui.EndTabItem()
    end

    if ImGui.BeginTabItem('AdvLoot Filters') then
        if #groupMembers == 0 then RefreshGroupMembers() end
        if ImGui.SmallButton('Refresh Group##kcGrp') then RefreshGroupMembers() end
        ImGui.SameLine()
        if ImGui.SmallButton('Recheck Risk##kcRisk') then ComputeLootRisk() end
        ImGui.SameLine()
        if ImGui.SmallButton('Open AdvLoot (all)##kcOpenAL') then OpenAdvLootForAll() end
        ImGui.SameLine()
        ImGui.PushItemWidth(180)
        local idx = ImGui.Combo('Character##kcMember', selectedMemberIdx, groupMembers, #groupMembers)
        ImGui.PopItemWidth()
        if idx and idx >= 1 and idx <= #groupMembers then selectedMemberIdx = idx end

        local char = groupMembers[selectedMemberIdx] or '?'
        ImGui.Separator()

        -- Mirror the selected character's AdvLoot "Apply Filters" checkbox.
        -- State is read in the main loop (DanNet) whenever the dropdown changes.
        if applyFilterCheckChar ~= char then needsApplyFilterCheck = true end
        local cur = (applyFilterState == true)
        local newAf, afChanged = ImGui.Checkbox(string.format('Apply Filters - %s', char), cur)
        if afChanged then
            ToggleApplyFiltersFor(char)
            applyFilterState = newAf       -- optimistic; reconfirmed next loop
            needsApplyFilterCheck = true
        end
        if applyFilterCheckChar ~= char then
            ImGui.SameLine(); ImGui.TextColored(1, 0.6, 0.2, 1, '(checking...)')
        elseif applyFilterState == nil then
            ImGui.SameLine(); ImGui.TextColored(1, 0.6, 0.2, 1, '(unknown - AdvLoot window closed)')
        end
        ImGui.Separator()

        ImGui.SetNextItemWidth(420)
        EQ_USERDATA = ImGui.InputText('EQ userdata##kcUD', EQ_USERDATA)
        ImGui.SetNextItemWidth(120)
        EQ_SERVER = ImGui.InputText('Server##kcSrv', EQ_SERVER)
        ImGui.TextColored(0.7, 0.7, 0.7, 1,
            string.format('Writes: LF_<AN|Rnd>_%s_%s.ini', char, EQ_SERVER))
        ImGui.Separator()

        if ImGui.Button('Add AN (Always Need) for all items') then
            WriteLootFilter('AN', 'AN')
        end
        if ImGui.IsItemHovered() then
            ImGui.SetTooltip('Add every tracked item to ' .. char .. "'s Always Need filter")
        end
        if ImGui.Button('Add AR (Always Roll) for all items') then
            WriteLootFilter('Rnd', 'AR', true)
        end
        if ImGui.IsItemHovered() then
            ImGui.SetTooltip('Add every tracked item to ' .. char .. "'s Random/Roll filter, then /reload")
        end
        ImGui.TextColored(1, 0.5, 0, 1, 'AR will issue /reload on ' .. char .. ' - they will briefly reload.')

        ImGui.Separator()
        if filterStatus ~= '' then
            ImGui.TextColored(0.5, 1, 0.5, 1, filterStatus)
        end
        ImGui.EndTabItem()
    end

    if ImGui.BeginTabItem('Instructions') then
        ImGui.BeginChild('##kcHelp', 480, 360, true)
        ImGui.PushTextWrapPos(470)

        ImGui.TextColored(0.7, 0.9, 1, 1, 'What KC does')
        ImGui.TextWrapped('Counts kills and logs whenever a tracked "chase" item is looted (who, when, kill #). It also helps make sure those items get distributed instead of rotting in the master-looter window.')
        ImGui.Spacing(); ImGui.Separator(); ImGui.Spacing()

        ImGui.TextColored(0.7, 0.9, 1, 1, 'Commands')
        ImGui.BulletText('/kc      - toggle this window')
        ImGui.BulletText('/kcstop  - stop the script')
        ImGui.Spacing(); ImGui.Separator(); ImGui.Spacing()

        ImGui.TextColored(0.7, 0.9, 1, 1, 'Counter tab')
        ImGui.TextWrapped('Start/Pause counting, Reset clears the run. "Audio alert on loot" beeps when a tracked item drops. The loot log grows as items are looted.')
        ImGui.Spacing(); ImGui.Separator(); ImGui.Spacing()

        ImGui.TextColored(0.7, 0.9, 1, 1, 'Tracked Items tab')
        ImGui.TextWrapped('Pick an expansion to see its chase items. Purple = a clickable link is cached; click it to open the item display. White = no link cached yet. Links come from MQ2LinkDB and are saved to kc/links.db, so they keep working even if the plugin is unloaded later.')
        ImGui.Spacing(); ImGui.Separator(); ImGui.Spacing()

        ImGui.TextColored(0.7, 0.9, 1, 1, 'AdvLoot Filters tab')
        ImGui.TextWrapped('Pick a character, then add every tracked item to their EQ loot filter:')
        ImGui.BulletText('AN (Always Need) - writes LF_AN_<char>.ini.')
        ImGui.BulletText('AR (Always Roll) - writes LF_Rnd_<char>.ini and runs /reload so it applies immediately (the toon briefly reloads).')
        ImGui.TextWrapped('"Apply Filters" mirrors the same checkbox on your AdvLoot window - filters do nothing while it is off. Edit the EQ userdata path / Server if they differ. Items with no cached link are skipped (load MQ2LinkDB first to cover them).')
        ImGui.Spacing(); ImGui.Separator(); ImGui.Spacing()

        ImGui.TextColored(1, 0.5, 0.5, 1, 'The red loss warning')
        ImGui.TextWrapped('In master-looter mode an item only gets handed out if the MASTER LOOTER has it on AR AND has "Apply Filters" on. Because chase items are LORE, it also needs an eligible winner: at least one group member who does NOT already own it (checked across inventory, worn, and bank) must have it on AN. If everyone with AN already has the lore item, it can\'t roll to them and is at risk.')
        ImGui.Spacing()
        ImGui.TextWrapped('The red banner up top warns when: no ML set, the ML has Apply Filters off, or items have no AR / no eligible AN-needer. Recheck Risk re-scans (queries peers via DanNet, so it can take a moment). Clear it: ML has Apply Filters on, all items on the ML\'s AR, and someone without each item has it on AN.')

        ImGui.PopTextWrapPos()
        ImGui.EndChild()
        ImGui.EndTabItem()
    end

    ImGui.EndTabBar()
    ImGui.End()
end

-----------------------------------------
-- Main
-----------------------------------------

ImGui.Register(SCRIPT_NAME, renderUI)
print(string.format('\a-t[%s]\ax \agLoaded - /kc toggle, /kcstop exit. Tracking %d items.',
    SCRIPT_NAME, TRACKED_COUNT))

-- Load whatever links we already have cached locally.
LoadCachedLinks()
print(string.format('\a-t[%s]\ax \agLoaded %d cached links from links.db.', SCRIPT_NAME, CachedLinkCount))

-- If MQ2LinkDB is available, resolve+persist any tracked items not yet cached.
if LinkDBAvailable then
    local added = 0
    for _, exp in ipairs(EXPANSIONS) do
        for _, n in ipairs(ITEMS_BY_EXPANSION[exp] or {}) do
            if type(LinkCache[n]) ~= 'string' then
                if ResolveItemLink(n) then added = added + 1 end
            end
        end
    end
    if added > 0 then
        print(string.format('\a-t[%s]\ax \agResolved %d new links into links.db.', SCRIPT_NAME, added))
    end
else
    print(string.format('\a-t[%s]\ax \ayMQ2LinkDB not loaded - using cached links only.', SCRIPT_NAME))
end

RefreshGroupMembers()
OpenAdvLootForAll()   -- open AdvLoot on every toon so filter state is readable
ComputeLootRisk()

while Open and not Terminate do
    mq.doevents()

    -- Re-read the selected character's Apply Filters state when it changes.
    if needsApplyFilterCheck then
        needsApplyFilterCheck = false
        local c = groupMembers[selectedMemberIdx]
        if c then
            OpenAdvLootFor(c)
            applyFilterState = GetApplyFiltersFor(c)
            applyFilterCheckChar = c
        end
    end

    mq.delay(200)
end

if linksDb then linksDb:close() end
print(string.format('\a-t[%s]\ax \agStopped - kills %d, tracked loot %d',
    SCRIPT_NAME, KillCount, LootCount))
mq.exit()
