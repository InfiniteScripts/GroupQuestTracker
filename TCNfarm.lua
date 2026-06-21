--[[
    TCNfarm.lua
    Reads TCN farm lists and automates farming: zone travel, mob finding,
    combat, looting, and list progression.

    Usage: /lua run TCNfarm
    Commands:
        /tcnfarm     - Toggle UI window
        /tcnfarmstop - Stop the script
]]

local mq = require('mq')
require('ImGui')
local sqlite3 = require('lsqlite3')

local db = sqlite3.open(mq.luaDir .. '\\KTCN\\Artisan.db')

-- Configuration
local SCRIPT_NAME = "TCN Farm Runner"
local MAIN_LOOP_DELAY = 100           -- ms
local COMBAT_CHECK_INTERVAL = 500     -- ms between combat checks
local LOOT_CHECK_DELAY = 2000         -- ms to wait for AdvLoot to process
local ZONE_TRAVEL_TIMEOUT = 60000     -- ms to wait for zone change
local MOB_SEARCH_RADIUS = 500         -- spawn search radius
local XTARGET_AGGRO_THRESHOLD = 3     -- kill XTargets when count exceeds this
local PLAYER_CHECK_THRESHOLD = 2      -- other player count to trigger skip
local PLAYER_CHECK_TIMEOUT = 120000   -- ms (2 min) players must be present before skipping
local SAFE_ZONES = { poknowledge = true, guildlobby = true, guildhall = true }
local SKIP_ZONES = {
    -- Manual skips
    shardslanding = true, kael = true, kaeldrakkel = true, stratos = true,
    -- TBM (The Broken Mirror) and later - server only up to The Darkened Sea
    exalted = true, exaltedb = true, cosul = true, codecayb = true, pohealth = true,
    -- EoK (Empires of Kunark)
    chardoktwo = true, frontiermtnsb = true, korshaext = true, korshaint = true,
    lceanium = true, scorchedwoods = true, drogab = true,
    -- RoS (Ring of Scale)
    charasisb = true, gorowyn = true, charasistwo = true, skyfiretwo = true,
    overtheretwo = true, veeshantwo = true,
    -- TBL (The Burning Lands)
    esianti = true, trialsofsmoke = true, empyr = true,
    aalishai = true, mearatas = true, chamberoftears = true,
    -- GMM
    gnomemtn = true,
    -- ToV (Torment of Velious)
    eastwastestwo = true, frozenshadowtwo = true, crystaltwoa = true,
    greatdividetwo = true, velketortwo = true, kaeltwo = true, crystaltwob = true,
    -- CoV (Claws of Veeshan)
    sleepertwo = true, necropolistwo = true, cobaltscartwo = true,
    westwastestwo = true, skyshrinetwo = true, templeveeshantwo = true,
    -- ToL (Terror of Luclin)
    maidentwo = true, umbraltwo = true, akhevatwo = true, vexthaltwo = true,
    shadowvalley = true, basilica = true, bloodfalls = true, maidenhouseint = true,
    -- NoS (Night of Shadows)
    shadowhaventwo = true, sharvahltwo = true, shadeweavertwo = true,
    paludaltwo = true, deepshade = true, firefallpass = true,
    hollowshadetwo = true, darklightcaverns = true,
    -- LS (Laurion's Song)
    laurioninn = true, timorousfalls = true, ankexfen = true, moorsofnokk = true,
    unkemptwoods = true, herosforge = true, pallomen = true,
    -- TOB (The Outer Brood)
    hodstock = true, toe = true, aureatecovert = true, harbingerscradle = true,
    puissance = true, gildedspire = true,
    -- SoR (Shattering of Ro)
    candlemakers = true, embattledpogrowth = true, arcstoneruins = true,
    ruinedrelic = true, vortex = true, spite = true,
}

-- Persistent ignored zones (loaded from file, merged with SKIP_ZONES)
local IGNORED_ZONES_FILE = mq.luaDir .. '\\KTCN\\IgnoredZones.txt'
local ignoredZones = {}

local function LoadIgnoredZones()
    local f = io.open(IGNORED_ZONES_FILE, 'r')
    if not f then return end
    for line in f:lines() do
        local short = line:match("^(%S+)")
        if short and short ~= "" then
            ignoredZones[short] = true
            SKIP_ZONES[short] = true
        end
    end
    f:close()
end

local function SaveIgnoredZones()
    local f = io.open(IGNORED_ZONES_FILE, 'w')
    if not f then return end
    for short, _ in pairs(ignoredZones) do
        f:write(short .. "\n")
    end
    f:close()
end

local function AddIgnoredZone(zoneShort)
    if not zoneShort or zoneShort == "" then return end
    ignoredZones[zoneShort] = true
    SKIP_ZONES[zoneShort] = true
    SaveIgnoredZones()
end

-- Persistent ignored items (loaded from file)
local IGNORED_ITEMS_FILE = mq.luaDir .. '\\KTCN\\IgnoredItems.txt'
local ignoredItems = {} -- keyed by item ID

local function LoadIgnoredItems()
    local f = io.open(IGNORED_ITEMS_FILE, 'r')
    if not f then return end
    for line in f:lines() do
        local id = tonumber(line:match("^(%d+)"))
        if id and id > 0 then
            ignoredItems[id] = true
        end
    end
    f:close()
end

local function SaveIgnoredItems()
    local f = io.open(IGNORED_ITEMS_FILE, 'w')
    if not f then return end
    for id, _ in pairs(ignoredItems) do
        f:write(id .. "\n")
    end
    f:close()
end

local function AddIgnoredItem(itemId)
    if not itemId or itemId == 0 then return end
    ignoredItems[itemId] = true
    SaveIgnoredItems()
end

-- Persistent ignored mobs (loaded from file)
local IGNORED_MOBS_FILE = mq.luaDir .. '\\KTCN\\IgnoredMobs.txt'
local ignoredMobs = {} -- keyed by lowercase mob name

local function LoadIgnoredMobs()
    local f = io.open(IGNORED_MOBS_FILE, 'r')
    if not f then return end
    for line in f:lines() do
        local name = line:match("^(.+)%s*$")
        if name and name ~= "" then
            ignoredMobs[name:lower()] = name
        end
    end
    f:close()
end

local function SaveIgnoredMobs()
    local f = io.open(IGNORED_MOBS_FILE, 'w')
    if not f then return end
    for _, origName in pairs(ignoredMobs) do
        f:write(origName .. "\n")
    end
    f:close()
end

local function AddIgnoredMob(mobName)
    if not mobName or mobName == "" then return end
    ignoredMobs[mobName:lower()] = mobName
    SaveIgnoredMobs()
end

local function IsIgnoredMob(mobName)
    if not mobName or mobName == "" then return false end
    return ignoredMobs[mobName:lower()] ~= nil
end

-- Deferred action flags for ignore zone (set in ImGui, executed in main loop)
local needsIgnoreZone = nil
local needsIgnoreItem = nil  -- item index to permanently ignore
local needsIgnoreMob = nil   -- mob name to permanently ignore + skip current item

-- Farmable actions (only process these)
local FARMABLE_ACTIONS = {
    ["Farm"] = true,
}

-- UI State
local Open = true
local ShowUI = true

-- Deferred action flags
local needsStart = false
local needsStop = false
local returnToPokOnComplete = false  -- /travelto poknowledge after list finished
local cwtnControl = false             -- /cwtn resume(mode 3) at mobs, /cwtn pause after
local needsLoad = false
local isLoading = false
local needsSkipItem = nil  -- index of item to skip
local needsPause = false
local needsResume = false
local isPaused = false
local needsFarmThisZone = false
local needsResumeTravel = false
local needsSetItem = nil  -- index of item to switch to
local needsAddItem = nil  -- deferred: { name, id, count, zone, zoneShort }

-- Manual add item UI state
local addItemName = ""
local addItemCount = "1"
local addItemZone = ""
local addItemId = 0           -- resolved item ID (from search selection / cursor)
local itemSearchResults = {}  -- partial-match results: { {id, name, zone} }

-- Farm list file selection
local farmFiles = {}
local selectedFileIndex = 0
local selectedFileName = ""
local selectedFilePath = ""

-- Farm items parsed from file
local farmItems = {}
-- Each entry: { name, id, count, action, zone, status }
-- status: "pending", "active", "done", "skipped"

-- Loot log
local lootLog = {}

-- State machine
local farmState = {
    active = false,
    phase = "idle",
    -- Phases: idle, select_item, go_to_bank, withdraw_items,
    --         check_zone, travel_zone,
    --         find_mob, nav_to_mob, combat, loot_check, complete

    currentItemIndex = 0,
    currentMobName = "",
    statusText = "Idle",
    lastActionTime = 0,
    zoneStartTime = 0,
    retargetAttempts = 0,
    preKillCount = 0,         -- item count before the kill
    bankItems = {},           -- items to withdraw from bank { {id, name, needed} }
    bankItemIndex = 0,        -- current bank item being withdrawn
    playersDetectedTime = 0,  -- when we first saw other players in zone
    primaryItemIndex = 0,     -- original item index when opportunistically farming another item
    stuckCheckTime = 0,       -- last time we checked for stuck
    stuckCheckX = 0,          -- position at last stuck check
    stuckCheckY = 0,
    preXTargetPhase = nil,     -- phase to resume after clearing XTargets during travel
    mobWaitStartTime = 0,      -- when we started waiting for mobs to spawn
    cwtnResumed = false,       -- whether /cwtn is currently resumed (combat)
}

-- Mob name cache (for web search results)
local mobCache = {}

----------------------------------------------------------------------
-- UTILITY FUNCTIONS
----------------------------------------------------------------------

local function GetCurrentTime()
    return os.clock() * 1000
end

-- Returns total count across inventory + bank
local function GetTotalItemCount(itemId)
    if not itemId or itemId == 0 then return 0 end
    return (mq.TLO.FindItemCount(itemId)() or 0) + (mq.TLO.FindItemBankCount(itemId)() or 0)
end

-- Returns count only in bank
local function GetBankItemCount(itemId)
    if not itemId or itemId == 0 then return 0 end
    return mq.TLO.FindItemBankCount(itemId)() or 0
end

-- Zone long name -> short name lookup table (from redguides.com zone list)
local ZONE_SHORT_NAMES = {
    -- Base EQ
    ["South Qeynos"]="qeynos", ["North Qeynos"]="qeynos2", ["Surefall Glade"]="qrg",
    ["Qeynos Hills"]="qeytoqrg", ["HighKeep"]="highkeep", ["High Keep"]="highkeep",
    ["North Freeport"]="freportn", ["West Freeport"]="freportw", ["East Freeport"]="freporte",
    ["Clan RunnyEye"]="runnyeye", ["West Karana"]="qey2hh1", ["North Karana"]="northkarana",
    ["South Karana"]="southkarana", ["East Karana"]="eastkarana",
    ["Gorge of King Xorbb"]="beholder", ["BlackBurrow"]="blackburrow", ["Blackburrow"]="blackburrow",
    ["Rivervale"]="rivervale", ["Kithicor Forest"]="kithicor",
    ["West Commonlands"]="commons", ["East Commonlands"]="ecommons",
    ["Erudin Palace"]="erudnint", ["Erudin"]="erudnext",
    ["Nektulos Forest"]="nektulos", ["Lavastorm Mountains"]="lavastorm",
    ["Halas"]="halas", ["Everfrost Peaks"]="everfrost",
    ["Solusek's Eye"]="soldunga", ["Nagafen's Lair"]="soldungb",
    ["Misty Thicket"]="misty", ["North Ro"]="nro", ["South Ro"]="sro",
    ["Befallen"]="befallen", ["Oasis of Marr"]="oasis", ["Toxxulia Forest"]="tox",
    ["The Ruins of Old Paineel"]="hole",
    ["Neriak Foreign Quarter"]="neriaka", ["Neriak Commons"]="neriakb",
    ["Neriak Third Gate"]="neriakc", ["Neriak Palace"]="neriakd", ["Neriak Fourth Gate"]="neriakd",
    ["Najena"]="najena", ["Qeynos Catacombs"]="qcat",
    ["Innothule Swamp"]="innothule", ["The Feerrott"]="feerrott", ["Feerrott"]="feerrott",
    ["Cazic-Thule"]="cazicthule", ["Cazic Thule"]="cazicthule",
    ["Oggok"]="oggok", ["Mountains of Rathe"]="rathemtn", ["The Rathe Mountains"]="rathemtn",
    ["Lake Rathetear"]="lakerathe", ["Grobb"]="grobb",
    ["The Greater Faydark"]="gfaydark", ["Greater Faydark"]="gfaydark",
    ["Ak'Anon"]="akanon", ["Steamfont Mountains"]="steamfont",
    ["The Lesser Faydark"]="lfaydark", ["Lesser Faydark"]="lfaydark",
    ["Clan Crushbone"]="crushbone", ["Crushbone"]="crushbone",
    ["Castle Mistmoore"]="mistmoore", ["Estate of Unrest"]="unrest",
    ["Kedge Keep"]="kedge", ["Upper Guk"]="guktop", ["Lower Guk"]="gukbottom",
    ["Butcherblock Mountains"]="butcher", ["Ocean of Tears"]="oot",
    ["Dagnor's Cauldron"]="cauldron", ["Plane of Sky"]="airplane",
    ["Plane of Fear"]="fearplane", ["Permafrost Keep"]="permafrost", ["Permafrost Caverns"]="permafrost",
    ["Paineel"]="paineel", ["The Plane of Hate"]="hateplane",
    ["Temple of Solusek Ro"]="soltemple", ["Erud's Crossing"]="erudsxing",
    ["Stonebrunt Mountains"]="stonebrunt", ["The Warrens"]="warrens", ["Warrens"]="warrens",
    ["The Jaggedpine Forest"]="jaggedpine", ["Nedaria's Landing"]="nedaria",
    ["Plane of Knowledge"]="poknowledge", ["The Plane of Knowledge"]="poknowledge",
    ["The Guild Lobby"]="guildlobby", ["Southern Desert of Ro"]="southro",
    ["Highpass Hold"]="highpasshold", ["Commonlands"]="commonlands",
    -- Kunark
    ["The Field of Bone"]="fieldofbone", ["Field of Bone"]="fieldofbone",
    ["Warsliks Wood"]="warslikswood", ["Temple of Droga"]="droga",
    ["West Cabilis"]="cabwest", ["Swamp of No Hope"]="swampofnohope",
    ["Firiona Vie"]="firiona", ["Lake of Ill Omen"]="lakeofillomen",
    ["Dreadlands"]="dreadlands", ["The Dreadlands"]="dreadlands",
    ["Burning Woods"]="burningwood", ["Kaesora"]="kaesora",
    ["Old Sebilis"]="sebilis", ["City of Mist"]="citymist",
    ["Skyfire Mountains"]="skyfire", ["Frontier Mountains"]="frontiermtns",
    ["The Overthere"]="overthere", ["The Emerald Jungle"]="emeraldjungle",
    ["Trakanon's Teeth"]="trakanon", ["Timorous Deep"]="timorous",
    ["Kurn's Tower"]="kurn", ["Karnor's Castle"]="karnor",
    ["Chardok"]="chardok", ["Dalnir"]="dalnir",
    ["Howling Stones"]="charasis", ["East Cabilis"]="cabeast",
    ["Mines of Nurga"]="nurga", ["Veeshan's Peak"]="veeshan", ["Veksar"]="veksar",
    -- Velious
    ["Iceclad Ocean"]="iceclad", ["Tower of Frozen Shadow"]="frozenshadow",
    ["Velketor's Labyrinth"]="velketor", ["Kael Drakkal"]="kael", ["Kael Drakkel"]="kael",
    ["Skyshrine"]="skyshrine", ["Thurgadin"]="thurgadina", ["The City of Thurgadin"]="thurgadina",
    ["Eastern Wastes"]="eastwastes", ["Cobalt Scar"]="cobaltscar",
    ["Great Divide"]="greatdivide", ["The Wakening Land"]="wakening", ["Wakening Land"]="wakening",
    ["Western Wastes"]="westwastes", ["Crystal Caverns"]="crystal",
    ["Dragon Necropolis"]="necropolis", ["Temple of Veeshan"]="templeveeshan",
    ["Siren's Grotto"]="sirens", ["Plane of Mischief"]="mischiefplane",
    ["Plane of Growth"]="growthplane", ["Sleeper's Tomb"]="sleeper",
    ["Icewell Keep"]="thurgadinb",
    -- Luclin
    ["Shadow Haven"]="shadowhaven", ["The Nexus"]="nexus",
    ["Echo Caverns"]="echo", ["Acrylia Caverns"]="acrylia",
    ["Shar Vahl"]="sharvahl", ["Paludal Caverns"]="paludal",
    ["Fungus Grove"]="fungusgrove", ["Vex Thal"]="vexthal",
    ["Sanctus Seru"]="sseru", ["Katta Castellum"]="katta",
    ["Netherbian Lair"]="netherbian", ["Ssraeshza Temple"]="ssratemple",
    ["Grieg's End"]="griegsend", ["The Deep"]="thedeep",
    ["Shadeweaver's Thicket"]="shadeweaver", ["Hollowshade Moor"]="hollowshade",
    ["Grimling Forest"]="grimling", ["Marus Seru"]="mseru",
    ["Mons Letalis"]="letalis", ["The Twilight Sea"]="twilight", ["Twilight Sea"]="twilight",
    ["The Grey"]="thegrey", ["The Tenebrous Mountains"]="tenebrous",
    ["The Maiden's Eye"]="maiden", ["Maiden's Eye"]="maiden",
    ["Dawnshroud Peaks"]="dawnshroud", ["The Scarlet Desert"]="scarlet",
    ["The Umbral Plains"]="umbral", ["Akheva Ruins"]="akheva",
    -- PoP
    ["Ruins of Lxanvom"]="codecay", ["Plane of Justice"]="pojustice",
    ["Plane of Tranquility"]="potranquility", ["The Plane of Tranquility"]="potranquility",
    ["Plane of Nightmare"]="ponightmare", ["Plane of Disease"]="podisease",
    ["Plane of Innovation"]="poinnovation", ["Plane of Torment"]="potorment",
    ["Torden, The Bastion of Thunder"]="bothunder", ["The Bastion of Thunder"]="bothunder",
    ["Bastion of Thunder"]="bothunder",
    ["Plane of Storms"]="postorms", ["Halls of Honor"]="hohonora",
    ["Solusek Ro's Tower"]="solrotower", ["Plane of War"]="powar",
    ["Drunder, Fortress of Zek"]="potactics", ["Fortress of Zek"]="potactics",
    ["Eryslai, the Kingdom of Wind"]="poair", ["Eryslai"]="poair", ["Plane of Air"]="poair",
    ["Reef of Coirnav"]="powater", ["Plane of Water"]="powater",
    ["Doomfire, The Burning Lands"]="pofire", ["Doomfire"]="pofire", ["Plane of Fire"]="pofire",
    ["Vegarlson, The Earthen Badlands"]="poeartha", ["Plane of Earth"]="poeartha",
    ["Plane of Time"]="potimea", ["Temple of Marr"]="hohonorb",
    -- LoY
    ["Gulf of Gunthak"]="gunthak", ["Dulak's Harbor"]="dulak",
    ["Torgiran Mines"]="torgiran", ["Crypt of Nadox"]="nadox",
    -- GoD
    ["Abysmal Sea"]="abysmal", ["Natimbi, The Broken Shores"]="natimbi", ["Natimbi"]="natimbi",
    ["Qinimi, Court of Nihilia"]="qinimi", ["Riwwi, Coliseum of Games"]="riwwi",
    ["Barindu, Hanging Gardens"]="barindu", ["Hanging Gardens"]="barindu",
    ["Yxtta, Pulpit of Exiles"]="yxtta", ["Yxtta"]="yxtta",
    ["Kod'Taz, Broken Trial Grounds"]="kodtaz", ["Kod'Taz"]="kodtaz",
    ["Qvic, Prayer Grounds of Calling"]="qvic",
    ["Tacvi, Seat of the Slaver"]="tacvi",
    -- OoW
    ["Wall of Slaughter"]="wallofslaughter", ["The Bloodfields"]="bloodfields",
    ["Dranik's Scar"]="draniksscar", ["Nobles' Causeway"]="causeway", ["Noble's Causeway"]="causeway",
    ["Muramite Proving Grounds"]="provinggrounds", ["Asylum of Anguish"]="anguish",
    ["The Ruined City of Dranik"]="dranik", ["Ruined City of Dranik"]="dranik",
    ["Riftseekers' Sanctum"]="riftseekers",
    ["Sewers of Dranik A"]="draniksewersa", ["Sewers of Dranik B"]="draniksewersb",
    ["Sewers of Dranik C"]="draniksewersc",
    ["Catacombs of Dranik A"]="dranikcatacombsa",
    -- DoN
    ["The Broodlands"]="broodlands", ["Stillmoon Temple"]="stillmoona",
    ["Thundercrest Isles"]="thundercrest", ["Lavaspinner's Lair"]="delvea",
    -- DoDH
    ["Ruins of Illsalin"]="illsalin", ["Dreadspire Keep"]="dreadspire",
    ["The Hive"]="drachnidhive", ["Stoneroot Falls"]="westkorlach",
    ["Undershore"]="eastkorlach", ["Shadowspine"]="shadowspine",
    ["Corathus Creep"]="corathus",
    -- PoR
    ["Arcstone"]="arcstone", ["Relic"]="relic", ["Skylance"]="skylance",
    ["The Devastation"]="devastation", ["Theater of Blood"]="theater",
    ["The Elddar Forest"]="elddar",
    -- TSS
    ["Crescent Reach"]="crescent", ["Blightfire Moors"]="moors",
    ["Stone Hive"]="stonehive", ["Goru'kar Mesa"]="mesa", ["Goru`kar Mesa"]="mesa",
    ["Blackfeather Roost"]="roost", ["The Steppes"]="steppes",
    ["Icefall Glacier"]="icefall", ["Valdeholm"]="valdeholm",
    ["Frostcrypt, Throne of the Shade King"]="frostcrypt",
    ["Sunderock Springs"]="sunderock", ["Vergalid Mines"]="vergalid",
    ["Direwind Cliffs"]="direwind", ["Ashengate, Reliquary of the Scale"]="ashengate",
    -- TBS
    ["Katta Castrum"]="kattacastrum", ["Barren Coast"]="barren", ["The Buried Sea"]="buriedsea",
    -- SoF
    ["Fortress Mechanotus"]="mechanotus", ["Meldrath's Majestic Mansion"]="mansion",
    ["The Steam Factory"]="steamfactory", ["Dragonscale Hills"]="dragonscale",
    ["Loping Plains"]="lopingplains", ["Hills of Shade"]="hillsofshade",
    ["Bloodmoon Keep"]="bloodmoon", ["Crystallos, Lair of the Awakened"]="crystallos",
    ["Crypt of Shade"]="cryptofshade",
    -- SoD
    ["Old Field of Scale"]="oldfieldofbone", ["Old Kurn's Tower"]="oldkurn",
    ["Bloody Kithicor"]="oldkithicor", ["Old Commonlands"]="oldcommons",
    ["Oceangreen Hills"]="oceangreenhills", ["Oceangreen Village"]="oceangreenvillage",
    ["Old Blackburrow"]="oldblackburrow", ["Temple of Bertoxxulous"]="bertoxtemple",
    ["Korafax, Home of the Riders"]="discord", ["Korafax"]="discord",
    ["Toskirakk"]="toskirakk", ["Korascian Warrens"]="korascian",
    ["Field of Scale"]="oldfieldofboneb",
    -- Underfoot
    ["Brell's Rest"]="brellsrest", ["Fungal Forest"]="fungalforest",
    ["The Underquarry"]="underquarry", ["The Cooling Chamber"]="coolingchamber",
    ["Kernagir, The Shining City"]="shiningcity", ["Arthicrex"]="arthicrex",
    ["The Foundation"]="foundation", ["Lichen Creep"]="lichencreep",
    ["Pellucid Grotto"]="pellucid", ["Brell's Temple"]="brellstemple",
    -- HoT
    ["House of Thule"]="thulehouse1", ["The Grounds"]="housegarden",
    ["The Library"]="thulelibrary", ["The Well"]="well",
    ["Erudin Burning"]="fallen", ["Morell's Castle"]="morellcastle",
    ["Al'Kabor's Nightmare"]="alkabormare", ["Fear Itself"]="thuledream",
    -- VoA
    ["Argath"]="argath", ["Valley of Lunanyn"]="arelis",
    ["Beast's Domain"]="beastdomain", ["Beasts' Domain"]="beastdomain",
    ["City of Bronze"]="cityofbronze", ["Sarith City"]="sarithcity", ["Sarith"]="sarithcity",
    ["Rubak Oseka"]="rubak", ["Resplendent Temple"]="resplendent",
    ["Pillars of Alra"]="pillarsalra", ["Windsong"]="windsong",
    -- RoF
    ["Shard's Landing"]="shardslanding", ["Valley of King Xorbb"]="xorbb",
    ["The Breeding Grounds"]="breedinggrounds", ["Chelsith Reborn"]="chelsithreborn",
    ["Plane of Shadow"]="poshadow",
    ["Kael Drakkel: The King's Madness"]="kaelshard",
    ["East Wastes: Zeixshi-Kar's Awakening"]="eastwastesshard",
    -- CotF
    ["Ethernere Tainted West Karana"]="ethernere", ["The Dead Hills"]="deadhills",
    ["Tower of Rot"]="towerofrot", ["Argin-Hiz"]="arginhiz",
    -- TDS
    ["Arx Mentis"]="arxmentis", ["Brother Island"]="brotherisland",
    ["Caverns of Endless Song"]="endlesscaverns", ["Combine Dredge"]="dredge",
    ["Degmar, the Lost Castle"]="degmar", ["Tempest Temple"]="tempesttemple",
    ["Thuliasaur Island"]="thuliasaur",
    -- TBM
    ["Sul Vius: Demiplane of Life"]="exalted", ["Sul Vius: Demiplane of Decay"]="exaltedb",
    ["Crypt of Sul"]="cosul", ["The Plane of Health"]="pohealth",
    -- EoK
    ["Scorched Woods"]="scorchedwoods", ["Lceanium"]="lceanium",
    ["Gates of Kor-Sha"]="korshaext", ["Kor-Sha Laboratory"]="korshaint",
    ["Frontier Mountains"]="frontiermtnsb",
    ["Temple of Droga"]="drogab",
    -- RoS
    ["Gorowyn"]="gorowyn", ["Skyfire Mountains"]="skyfiretwo",
    ["The Overthere"]="overtheretwo", ["Veeshan's Peak"]="veeshantwo",
    ["Sathir's Tomb"]="charasisb",
    -- TBL
    ["Stratos: Zephyr's Flight"]="stratos", ["Stratos"]="stratos",
    ["Plane of Smoke"]="trialsofsmoke", ["Empyr: Realms of Ash"]="empyr",
    ["Aalishai: Palace of Embers"]="aalishai", ["Esianti: Palace of the Winds"]="esianti",
    ["Mearatas: The Stone Demesne"]="mearatas", ["The Chamber of Tears"]="chamberoftears",
    -- ToV
    ["The Eastern Wastes"]="eastwastestwo", ["Eastern Wastes"]="eastwastestwo",
    ["The Tower of Frozen Shadow"]="frozenshadowtwo", ["Tower of Frozen Shadow"]="frozenshadowtwo",
    ["The Great Divide"]="greatdividetwo", ["Great Divide"]="greatdividetwo",
    ["Velketor's Labyrinth"]="velketortwo", ["Kael Drakkel"]="kaeltwo",
    ["Crystal Caverns"]="crystaltwob",
    ["The Ry'Gorr Mines"]="crystaltwoa", ["Ry'Gorr Mines"]="crystaltwoa",
    -- CoV
    ["The Sleeper's Tomb"]="sleepertwo", ["Dragon Necropolis"]="necropolistwo",
    ["Cobalt Scar"]="cobaltscartwo", ["The Western Wastes"]="westwastestwo",
    ["Western Wastes"]="westwastestwo",
    ["Skyshrine"]="skyshrinetwo", ["The Temple of Veeshan"]="templeveeshantwo",
    ["Claws of Veeshan"]="cobaltscartwo",
    -- ToL
    ["Maiden's Eye"]="maidentwo", ["Umbral Plains"]="umbraltwo",
    ["Ka Vethan"]="akhevatwo", ["Vex Thal"]="vexthaltwo",
    ["Shadow Valley"]="shadowvalley", ["Basilica of Adumbration"]="basilica",
    ["Bloodfalls"]="bloodfalls",
    -- NoS
    ["Ruins of Shadow Haven"]="shadowhaventwo", ["Shar Vahl, Divided"]="sharvahltwo",
    ["Shadeweaver's Tangle"]="shadeweavertwo", ["Paludal Depths"]="paludaltwo",
    ["Deepshade"]="deepshade", ["Firefall Pass"]="firefallpass",
    ["Darklight Caverns"]="darklightcaverns",
    -- LS
    ["Laurion's Inn"]="laurioninn", ["Timorous Falls"]="timorousfalls",
    ["Ankexfen Keep"]="ankexfen", ["Moors of Nokk"]="moorsofnokk",
    ["Unkempt Woods"]="unkemptwoods", ["The Hero's Forge"]="herosforge",
    ["Pal'Lomen"]="pallomen",
    -- TOB
    ["Hodstock Hills"]="hodstock", ["The Theater of Eternity"]="toe",
    ["Aureate Covert"]="aureatecovert", ["The Harbinger's Cradle"]="harbingerscradle",
    -- SoR
    ["Scarred Grove"]="embattledpogrowth", ["Arcstone, Shattered Isles"]="arcstoneruins",
    -- GMM
    ["Gnome Memorial Mountain"]="gnomemtn",
    -- Ring of Scale expansion tag variants
    ["Ring of Scale Expansion"]="overtheretwo",
}

-- Normalize zone names with expansion tags like [CoV], [ToV], [EoK], [RoS]
local EXPANSION_ZONE_OVERRIDES = {
    ["Western Wastes [COV]"]="westwastestwo", ["Western Wastes [CoV]"]="westwastestwo",
    ["Eastern Wastes [ToV]"]="eastwastestwo", ["The Eastern Wastes [ToV]"]="eastwastestwo",
    ["Tower of Frozen Shadow [ToV]"]="frozenshadowtwo",
    ["The Great Divide [ToV]"]="greatdividetwo",
    ["Ry'Gorr Mines [ToV]"]="crystaltwoa",
    ["Cobalt Scar [CoV]"]="cobaltscartwo",
    ["Frontier Mountains [EoK]"]="frontiermtnsb",
    ["Temple of Droga [EoK]"]="drogab",
    ["Howling Stones [RoS]"]="charasistwo",
    ["The Overthere [RoS]"]="overtheretwo",
    ["Kael Drakkel (ToV)"]="kaeltwo",
    ["Dreadspire Keep: Demi-Plane of Blood"]="dreadspire",
}

local zoneShortNameCache = {}
local function GetZoneShortName(longName)
    if not longName or longName == "" or longName == "Unknown" then return nil end
    if zoneShortNameCache[longName] then return zoneShortNameCache[longName] end

    -- Check expansion tag overrides first
    if EXPANSION_ZONE_OVERRIDES[longName] then
        zoneShortNameCache[longName] = EXPANSION_ZONE_OVERRIDES[longName]
        return EXPANSION_ZONE_OVERRIDES[longName]
    end

    -- Check static lookup table
    if ZONE_SHORT_NAMES[longName] then
        zoneShortNameCache[longName] = ZONE_SHORT_NAMES[longName]
        return ZONE_SHORT_NAMES[longName]
    end

    -- Strip expansion tags like [CoV], (ToV), etc. and retry
    local cleaned = longName:gsub("%s*%[.*%]%s*$", ""):gsub("%s*%(.*%)%s*$", ""):match("^%s*(.-)%s*$")
    if cleaned ~= longName and ZONE_SHORT_NAMES[cleaned] then
        zoneShortNameCache[longName] = ZONE_SHORT_NAMES[cleaned]
        return ZONE_SHORT_NAMES[cleaned]
    end

    -- Try MQ Zone TLO lookup as fallback
    local zoneRef = mq.TLO.Zone(longName)
    if zoneRef and zoneRef.ShortName and zoneRef.ShortName() and zoneRef.ShortName() ~= "NULL" then
        zoneShortNameCache[longName] = zoneRef.ShortName()
        return zoneRef.ShortName()
    end

    -- Try cleaned name with MQ
    if cleaned ~= longName then
        zoneRef = mq.TLO.Zone(cleaned)
        if zoneRef and zoneRef.ShortName and zoneRef.ShortName() and zoneRef.ShortName() ~= "NULL" then
            zoneShortNameCache[longName] = zoneRef.ShortName()
            return zoneRef.ShortName()
        end
    end

    -- Last resort: first word lowercase
    local firstWord = longName:match("^(%S+)")
    if firstWord then
        zoneShortNameCache[longName] = firstWord:lower()
        return firstWord:lower()
    end

    return nil
end

-- Local lookup of this character's own farm list items (for peer checks / status tracking)
local localItemLookup = {}
-- Master lookup of all item names across ALL farm/shopping lists (for AdvLoot filtering only)
local farmItemLookup = {}

-- Parse item names from a single file (no status/zone resolution, just names)
local function ParseItemNamesFromFile(filepath)
    local names = {}
    local f = io.open(filepath, "r")
    if not f then return names end

    local isCSV = filepath:find("%.csv$")
    local firstLine = true
    for line in f:lines() do
        if line ~= "" then
            if isCSV and firstLine then
                firstLine = false
            else
                local parts = {}
                local delimiter = isCSV and "," or "|"
                for part in line:gmatch("([^" .. delimiter .. "]+)") do
                    table.insert(parts, part:match("^%s*(.-)%s*$"))
                end
                if #parts >= 1 then
                    local itemName = parts[1]
                    if itemName and itemName ~= "" then
                        table.insert(names, itemName)
                    end
                end
            end
        end
    end
    f:close()
    return names
end

-- Build master loot lookup from ALL farm/shopping list files
local function BuildMasterLootLookup()
    farmItemLookup = {}
    local basePath = mq.luaDir .. "\\KTCN"
    local folders = { "FarmLists", "ShoppingLists" }
    local totalItems = 0
    for _, folder in ipairs(folders) do
        local dirPath = basePath .. "\\" .. folder
        local handle = io.popen('dir "' .. dirPath .. '" /b 2>nul')
        if handle then
            for line in handle:lines() do
                if line ~= "" and not line:find("_loot_log") then
                    local filePath = dirPath .. "\\" .. line
                    local names = ParseItemNamesFromFile(filePath)
                    for _, name in ipairs(names) do
                        if not farmItemLookup[name:lower()] then
                            farmItemLookup[name:lower()] = true
                            totalItems = totalItems + 1
                        end
                    end
                end
            end
            handle:close()
        end
    end
    print(string.format("[TCNfarm] Master loot list: %d unique items across all lists", totalItems))
end

-- DanNet helpers
local function GetDanNetPeers()
    local peers = {}
    local myName = mq.TLO.Me.CleanName():lower()
    local server = mq.TLO.MacroQuest.Server() or ""
    local myPeerName = (server .. "_" .. mq.TLO.Me.CleanName()):lower()
    local peerCount = mq.TLO.DanNet.PeerCount() or 0
    for i = 1, peerCount do
        local peerName = mq.TLO.DanNet.Peers(i)()
        if peerName and peerName ~= "" then
            local peerLower = peerName:lower()
            if peerLower ~= myName and peerLower ~= myPeerName then
                table.insert(peers, peerName)
            end
        end
    end
    return peers
end

-- Query all DanNet peers for a specific item's count, update peerCount and status
local function CheckPeerItemCount(item)
    if not item or item.status == "skipped" or item.id <= 0 then return end
    local peers = GetDanNetPeers()
    if #peers == 0 then return end

    item.peerCount = 0
    for _, peer in ipairs(peers) do
        mq.cmdf('/squelch /dquery %s -q "FindItemCount[%d]"', peer, item.id)
        mq.delay(500)
        local query = string.format('FindItemCount[%d]', item.id)
        local result = tonumber(mq.TLO.DanNet(peer).Q(query)()) or 0
        item.peerCount = item.peerCount + result
    end

    local totalAll = GetTotalItemCount(item.id) + item.peerCount
    if totalAll >= item.count and item.status ~= "done" then
        item.status = "done"
    end
end

-- Query all DanNet peers for their current zone, return a set of occupied zone short names
local function GetPeerZones()
    local peerZones = {}
    local peers = GetDanNetPeers()
    if #peers == 0 then return peerZones end
    for _, peer in ipairs(peers) do
        mq.cmdf('/squelch /dquery %s -q "Zone.ShortName"', peer)
        mq.delay(500)
        local result = mq.TLO.DanNet(peer).Q("Zone.ShortName")() or ""
        if result ~= "" then
            peerZones[result:lower()] = peer
        end
    end
    return peerZones
end

local function LogLoot(itemName, mobName, zone)
    local timestamp = os.date("%Y-%m-%d %H:%M:%S")
    local entry = {
        time = timestamp,
        item = itemName,
        mob = mobName,
        zone = zone,
    }
    table.insert(lootLog, entry)

    -- Append to log file
    local logDir = mq.luaDir .. "\\KTCN\\FarmLists"
    local charName = mq.TLO.Me.CleanName()
    local logFile = logDir .. "\\" .. charName .. "_loot_log.txt"
    local f = io.open(logFile, "a")
    if f then
        f:write(string.format("[%s] %s - from %s in %s\n", timestamp, itemName, mobName, zone))
        f:close()
    end

    print(string.format("[TCNfarm] Looted: %s from %s", itemName, mobName))
end

local function ScanFarmListFiles()
    farmFiles = {}
    local basePath = mq.luaDir .. "\\KTCN"
    local folders = { "FarmLists", "ShoppingLists" }
    for _, folder in ipairs(folders) do
        local dirPath = basePath .. "\\" .. folder
        local handle = io.popen('dir "' .. dirPath .. '" /b 2>nul')
        if handle then
            for line in handle:lines() do
                if line ~= "" and not line:find("_loot_log") then
                    table.insert(farmFiles, { name = line, folder = folder, path = dirPath .. "\\" .. line })
                end
            end
            handle:close()
        end
    end
end

local function ParseFarmList(filepath)
    farmItems = {}
    local f = io.open(filepath, "r")
    if not f then
        print(string.format("[TCNfarm] Could not open: %s", filepath))
        return false
    end

    local isCSV = filepath:find("%.csv$")
    local firstLine = true
    for line in f:lines() do
        if line ~= "" then
            -- Skip CSV header row
            if isCSV and firstLine then
                firstLine = false
            else
                local parts = {}
                local delimiter = isCSV and "," or "|"
                for part in line:gmatch("([^" .. delimiter .. "]+)") do
                    table.insert(parts, part:match("^%s*(.-)%s*$"))
                end

                if #parts >= 5 then
                    local itemName, itemId, count, action, zone
                    if isCSV then
                        -- CSV format: Item,Count,ID,Action,Zone
                        itemName = parts[1]
                        itemId = tonumber(parts[3]) or 0
                        count = tonumber(parts[2]) or 1
                        action = parts[4] or "Unknown"
                        zone = parts[5] or "Unknown"
                    else
                        -- Pipe format: ItemName|ItemID|Count|Action|Zone
                        itemName = parts[1]
                        itemId = tonumber(parts[2]) or 0
                        count = tonumber(parts[3]) or 1
                        action = parts[4] or "Unknown"
                        zone = parts[5] or "Unknown"
                    end

                    -- Clean up zone name:
                    -- Restore pipes to commas (CSV escaping)
                    zone = zone:gsub("|", ",")
                    -- Strip parenthetical suffixes like (Air), (Tactics), (Fire)
                    zone = zone:gsub("%s*%(.-%)%s*$", "")
                    zone = zone:match("^%s*(.-)%s*$") -- trim

                    -- Resolve zone short name for travel and comparison
                    -- Try full name first, then try after comma (e.g. "Torden, The Bastion of Thunder" -> "The Bastion of Thunder")
                    local zoneShort = GetZoneShortName(zone)
                    if not zoneShort and zone:find(",") then
                        local afterComma = zone:match(",(.+)")
                        if afterComma then
                            afterComma = afterComma:match("^%s*(.-)%s*$")
                            zoneShort = GetZoneShortName(afterComma)
                            if zoneShort then zone = afterComma end
                        end
                    end

                    -- Only include farm items
                    if not FARMABLE_ACTIONS[action] then
                        -- skip non-farm items entirely
                    else
                        local status = "pending"
                        if itemId > 0 and ignoredItems[itemId] then
                            status = "ignored"
                        elseif not zoneShort then
                            status = "skipped"
                        elseif SKIP_ZONES[zoneShort] then
                            status = "skipped"
                        elseif itemId > 0 and GetTotalItemCount(itemId) >= count then
                            status = "done"
                        end

                        table.insert(farmItems, {
                            name = itemName,
                            id = itemId,
                            count = count,
                            action = action,
                            zone = zone,
                            zoneShort = zoneShort,
                            status = status,
                        })
                    end
                end
            end
        end
    end
    f:close()

    -- Sort items by zone so all items in the same zone are farmed together
    table.sort(farmItems, function(a, b)
        return (a.zoneShort or "") < (b.zoneShort or "")
    end)

    -- Build local lookup from this character's own list
    localItemLookup = {}
    for _, item in ipairs(farmItems) do
        if item.name then
            localItemLookup[item.name:lower()] = true
        end
    end

    -- Build master loot lookup from ALL farm/shopping lists (for AdvLoot filtering)
    BuildMasterLootLookup()

    -- Initialize peer counts
    for _, item in ipairs(farmItems) do
        item.peerCount = 0
    end

    -- Run initial peer check on first pending item
    for _, itm in ipairs(farmItems) do
        if itm.status == "pending" and itm.id > 0 then
            CheckPeerItemCount(itm)
            break
        end
    end

    print(string.format("[TCNfarm] Loaded %d items from %s", #farmItems, filepath))
    return true
end

local function LookupMobName(itemId)
    -- Check cache first
    if mobCache[itemId] then
        return mobCache[itemId]
    end

    -- Query FarmTable in Artisan.db
    local mobName = nil
    for r in db:nrows("SELECT ItemMOB FROM FarmTable WHERE ItemID=" .. itemId) do
        if r.ItemMOB and r.ItemMOB ~= "" and r.ItemMOB ~= "NULL" then
            mobName = r.ItemMOB
        end
    end

    if mobName then
        mobCache[itemId] = mobName
        return mobName
    end

    return nil
end

-- Partial-match item search against Artisan.db ItemTable.
-- Returns up to `limit` rows: { {id=, name=, zone=} }. Zone is best-effort:
-- ItemTable.ItemZone first, then FarmTable.ItemZone, else "".
local function SearchItems(term, limit)
    local results = {}
    if not term or term == "" then return results end
    limit = limit or 100
    local like = "%" .. term:gsub("'", "''") .. "%"
    local stmt = string.format(
        "SELECT ItemID, ItemName, ItemZone FROM ItemTable WHERE ItemName LIKE '%s' ORDER BY ItemName LIMIT %d",
        like, limit)
    for r in db:nrows(stmt) do
        local zone = r.ItemZone
        if not zone or zone == "" or zone == "NULL" then
            zone = nil
            for fr in db:nrows("SELECT ItemZone FROM FarmTable WHERE ItemID=" .. r.ItemID .. " LIMIT 1") do
                if fr.ItemZone and fr.ItemZone ~= "" then zone = fr.ItemZone end
            end
        end
        table.insert(results, { id = r.ItemID, name = r.ItemName, zone = zone or "" })
    end
    return results
end

-- Resolve + cache the specific farm mob for an item (FarmTable.ItemMOB).
-- Caches on item.mob ("" = looked up, none listed) so the UI doesn't hit the
-- DB every frame.
local function GetItemMob(item)
    if item.mob ~= nil then return item.mob end
    local m = item.id > 0 and LookupMobName(item.id) or nil
    item.mob = m or ""
    return item.mob
end

local function WebSearchMob(itemName, itemId, zoneName)
    -- Try to look up what drops this item via web search
    if itemId <= 0 then return nil end

    print(string.format("[TCNfarm] Web searching for mob that drops '%s' (ID: %d)...", itemName, itemId))

    local url = string.format("https://everquest.allakhazam.com/db/item.html?item=%d", itemId)
    local cmd = string.format('curl -s -L --max-time 10 "%s" 2>nul', url)
    local handle = io.popen(cmd)
    if not handle then return nil end

    local content = handle:read("*a")
    handle:close()

    if not content or content == "" then
        print("[TCNfarm] Web search failed - no response")
        return nil
    end

    -- Look for NPC names in drop tables
    local mobName = nil
    for name in content:gmatch('npc%-(%d+)[^>]*>([^<]+)</a>') do
        if name and #name > 2 then
            mobName = name
            break
        end
    end

    -- Alternative pattern: look for NPC names near "Dropped" text
    if not mobName then
        local dropSection = content:match("Dropped.-</table>")
        if dropSection then
            mobName = dropSection:match('>([%a%s\'%-]+)</a>')
        end
    end

    if mobName then
        mobName = mobName:match("^%s*(.-)%s*$") -- trim
        print(string.format("[TCNfarm] Found mob: %s", mobName))
        mobCache[itemId] = mobName
        return mobName
    end

    print("[TCNfarm] Web search: no mob found for this item")
    return nil
end

local function CountComplete()
    local done = 0
    for _, item in ipairs(farmItems) do
        if item.status == "done" then
            done = done + 1
        end
    end
    return done
end

local function CountFarmable()
    local n = 0
    for _, item in ipairs(farmItems) do
        if item.status ~= "skipped" then
            n = n + 1
        end
    end
    return n
end

----------------------------------------------------------------------
-- STATE MACHINE
----------------------------------------------------------------------

local function StartFarming()
    if #farmItems == 0 then
        print("[TCNfarm] No items loaded")
        return
    end

    -- Refresh item counts (include cached peer counts)
    for _, item in ipairs(farmItems) do
        if item.status ~= "skipped" then
            local totalAll = GetTotalItemCount(item.id) + (item.peerCount or 0)
            if item.id > 0 and totalAll >= item.count then
                item.status = "done"
            else
                item.status = "pending"
            end
        end
    end

    farmState.active = true
    farmState.phase = "select_item"
    farmState.currentItemIndex = 0
    farmState.primaryItemIndex = 0
    farmState.statusText = "Starting..."
    farmState.retargetAttempts = 0
    print("[TCNfarm] Farming started")
end

local function StopFarming()
    farmState.active = false
    farmState.phase = "idle"
    farmState.statusText = "Stopped"
    farmState.currentItemIndex = 0
    farmState.primaryItemIndex = 0

    -- Stop nav and attack
    if mq.TLO.Navigation.Active() then
        mq.cmd('/squelch /nav stop log=off')
    end
    if mq.TLO.Me.Combat() then
        mq.cmd('/squelch /attack off')
    end

    -- Pause CWTN if we had it resumed
    if cwtnControl and farmState.cwtnResumed then
        mq.cmd('/cwtn pause')
        farmState.cwtnResumed = false
    end

    -- Reset active items
    for _, item in ipairs(farmItems) do
        if item.status == "active" then
            item.status = "pending"
        end
    end

    print("[TCNfarm] Farming stopped")
end

-- Refresh farm item statuses based on current inventory counts
local function RefreshItemStatuses()
    for _, item in ipairs(farmItems) do
        if item.status ~= "skipped" then
            local totalAll = GetTotalItemCount(item.id) + (item.peerCount or 0)
            if item.id > 0 and totalAll >= item.count then
                item.status = "done"
            end
        end
    end
end

-- Check AdvLoot personal list and loot any items on the farm list
local function CheckAdvLoot()
    local pCount = mq.TLO.AdvLoot.PCount() or 0
    if pCount == 0 then return end

    -- Scan from top to bottom, loot matching items
    for i = 1, pCount do
        local lootItem = mq.TLO.AdvLoot.PList(i)
        if lootItem then
            local itemName = lootItem.Name()
            if itemName and farmItemLookup[itemName:lower()] then
                mq.cmdf('/advloot personal %d loot', i)
                mq.delay(300)
                local isLocalItem = localItemLookup[itemName:lower()]
                LogLoot(itemName, lootItem.Corpse and lootItem.Corpse.Name() or "unknown", mq.TLO.Zone())
                print(string.format("[TCNfarm] AdvLoot: Looted %s%s", itemName, isLocalItem and "" or " (for another character)"))
                -- Only do peer check and status refresh for our own list items
                if isLocalItem then
                    local activeItem = farmItems[farmState.currentItemIndex]
                    if activeItem then CheckPeerItemCount(activeItem) end
                    RefreshItemStatuses()
                end
                return -- list shifted, will catch more next tick
            end
        end
    end
end

local function ProcessFarmTick()
    if not farmState.active then return end

    -- Always check AdvLoot for farm list items
    CheckAdvLoot()

    -- Optional CWTN control: resume (mode 3) on arriving at a mob (combat),
    -- pause whenever we're not in combat.
    if cwtnControl then
        if farmState.phase == "combat" then
            if not farmState.cwtnResumed then
                mq.cmd('/cwtn mode 3')
                mq.cmd('/cwtn resume')
                farmState.cwtnResumed = true
            end
        elseif farmState.cwtnResumed then
            mq.cmd('/cwtn pause')
            farmState.cwtnResumed = false
        end
    end

    local currentTime = GetCurrentTime()

    -- If XTarget count > threshold, stop what we're doing and kill them (not in safe zones)
    local curZoneShort = mq.TLO.Zone.ShortName() or ""
    local xtCount = mq.TLO.Me.XTarget() or 0
    if xtCount > XTARGET_AGGRO_THRESHOLD and not SAFE_ZONES[curZoneShort] and farmState.phase ~= "combat" and farmState.phase ~= "go_to_bank" and farmState.phase ~= "withdraw_items" and farmState.phase ~= "travel_zone" then
        -- Save current phase so we can resume after clearing XTargets
        farmState.preXTargetPhase = farmState.phase
        -- Stop navigation if active
        if mq.TLO.Navigation.Active() then
            mq.cmd('/squelch /nav stop log=off')
        end
        -- Target first XTarget
        local xt = mq.TLO.Me.XTarget(1)
        if xt and xt.ID() and xt.ID() ~= 0 then
            mq.cmdf('/squelch /target id %d', xt.ID())
            mq.delay(200)
            farmState.phase = "combat"
            farmState.lastActionTime = currentTime
            farmState.statusText = string.format("Clearing XTargets (%d aggro)", xtCount)
            print(string.format("[TCNfarm] XTarget count %d > %d, engaging!", xtCount, XTARGET_AGGRO_THRESHOLD))
            return
        end
    end

    -- Check if current target is an ignored mob - clear and find something else
    if mq.TLO.Target() and mq.TLO.Target.Type() == "NPC" and not mq.TLO.Target.Dead() then
        local tgtName = mq.TLO.Target.CleanName()
        if tgtName and IsIgnoredMob(tgtName) then
            print(string.format("[TCNfarm] Target %s is on ignored mob list, clearing target", tgtName))
            mq.cmd('/squelch /target clear')
            if mq.TLO.Navigation.Active() then
                mq.cmd('/squelch /nav stop log=off')
            end
            -- If we were chasing this mob for the current item, skip to another item in the same zone
            if farmState.phase == "nav_to_mob" or farmState.phase == "combat" then
                local item = farmItems[farmState.currentItemIndex]
                if item then
                    local curZoneShort = item.zoneShort
                    local foundAlt = false
                    for i, altItem in ipairs(farmItems) do
                        if i ~= farmState.currentItemIndex and altItem.status == "pending"
                           and altItem.zoneShort == curZoneShort then
                            local altMob = LookupMobName(altItem.id)
                            if altMob and not IsIgnoredMob(altMob) then
                                item.status = "pending"
                                altItem.status = "active"
                                farmState.currentItemIndex = i
                                farmState.currentMobName = altMob
                                farmState.retargetAttempts = 0
                                farmState.lastActionTime = currentTime
                                farmState.phase = "nav_to_mob"
                                farmState.preKillCount = altItem.id > 0 and GetTotalItemCount(altItem.id) or 0
                                farmState.statusText = string.format("Switched to %s (ignored mob %s)", altItem.name, tgtName)
                                print(string.format("[TCNfarm] Switched to farming %s instead", altItem.name))
                                foundAlt = true
                                break
                            end
                        end
                    end
                    if not foundAlt then
                        -- No other items in this zone, skip current and move on
                        item.status = "skipped"
                        farmState.phase = "select_item"
                        print(string.format("[TCNfarm] No other items in zone, skipping %s", item.name))
                    end
                end
            end
            return
        end
    end

    -- Check for other players in zone (skip item if present for 2+ min)
    local inFarmPhase = farmState.phase == "find_mob" or farmState.phase == "nav_to_mob"
        or farmState.phase == "combat" or farmState.phase == "loot_check"
    if inFarmPhase and not SAFE_ZONES[curZoneShort] then
        -- Count PCs excluding self, group members, DanNet peers, and mercs
        local totalPCs = mq.TLO.SpawnCount('pc')() or 0
        local groupPCs = mq.TLO.SpawnCount('pc group')() or 0
        local mercCount = mq.TLO.SpawnCount('pet type merc')() or 0
        -- Subtract DanNet peers in this zone
        local peerPCCount = 0
        local peers = GetDanNetPeers()
        for _, peer in ipairs(peers) do
            local charName = peer:match("_(.+)$") or peer
            if (mq.TLO.SpawnCount(string.format('pc "%s"', charName))() or 0) > 0 then
                peerPCCount = peerPCCount + 1
            end
        end
        local otherPlayers = totalPCs - groupPCs - peerPCCount - mercCount
        if otherPlayers >= PLAYER_CHECK_THRESHOLD then
            if farmState.playersDetectedTime == 0 then
                farmState.playersDetectedTime = currentTime
                farmState.statusText = string.format("Other players detected (%d), watching...", otherPlayers)
            elseif currentTime - farmState.playersDetectedTime > PLAYER_CHECK_TIMEOUT then
                local item = farmItems[farmState.currentItemIndex]
                print(string.format("[TCNfarm] Other players in %s for 2+ min, skipping %s", item.zone, item.name))
                item.status = "skipped"
                farmState.playersDetectedTime = 0
                if mq.TLO.Me.Combat() then
                    mq.cmd('/squelch /attack off')
                end
                if mq.TLO.Navigation.Active() then
                    mq.cmd('/squelch /nav stop log=off')
                end
                farmState.phase = "select_item"
                return
            end
        else
            farmState.playersDetectedTime = 0
        end
    else
        farmState.playersDetectedTime = 0
    end

    if farmState.phase == "select_item" then

        -- First check if any pending items have stock in the bank
        local bankNeeded = {}
        for _, item in ipairs(farmItems) do
            if item.status == "pending" or item.status == "active" then
                if item.id > 0 then
                    local invCount = mq.TLO.FindItemCount(item.id)() or 0
                    local bankCount = GetBankItemCount(item.id)
                    if invCount < item.count and bankCount > 0 then
                        table.insert(bankNeeded, { id = item.id, name = item.name, needed = item.count - invCount })
                    end
                end
            end
        end

        if #bankNeeded > 0 then
            farmState.bankItems = bankNeeded
            farmState.bankItemIndex = 0
            farmState.phase = "go_to_bank"
            farmState.zoneStartTime = currentTime
            farmState.statusText = string.format("Going to bank to withdraw %d item(s)", #bankNeeded)
            print(string.format("[TCNfarm] %d item(s) found in bank, heading to withdraw", #bankNeeded))
            -- Travel to PoK for banking
            if mq.TLO.Zone.ShortName() ~= "poknowledge" then
                mq.cmd('/travelto poknowledge')
            end
            return
        end

        -- Find next pending item to farm (prioritize items in current zone)
        local foundItem = false
        local curZoneShort = mq.TLO.Zone.ShortName() or ""
        -- Get zones occupied by peers (skip items in those zones unless we're already there)
        local peerZones = GetPeerZones()
        -- Two passes: first current zone, then everything else
        for pass = 1, 2 do
            for i, item in ipairs(farmItems) do
                if item.status == "pending" then
                    local inCurrentZone = item.zoneShort == curZoneShort
                    if (pass == 1 and inCurrentZone) or (pass == 2 and not inCurrentZone) then
                        -- Skip items in zones where a peer is already farming
                        if not inCurrentZone and item.zoneShort and peerZones[item.zoneShort:lower()] then
                            print(string.format("[TCNfarm] Skipping %s - peer %s is in %s", item.name, peerZones[item.zoneShort:lower()], item.zone))
                        else
                        -- Recheck: local inventory + bank + live peer counts
                        CheckPeerItemCount(item)
                        local localCount = GetTotalItemCount(item.id)
                        local totalAll = localCount + (item.peerCount or 0)
                        if item.id > 0 and totalAll >= item.count then
                            item.status = "done"
                        else
                            item.status = "active"
                            farmState.currentItemIndex = i
                            local still_need = item.count - totalAll
                            farmState.statusText = string.format("Selected: %s (need %d more)", item.name, still_need)
                            farmState.phase = "check_zone"
                            farmState.retargetAttempts = 0
                            foundItem = true
                            print(string.format("[TCNfarm] Next item: %s (need %d, have %d local + %d peers, zone: %s)",
                                item.name, item.count, localCount, item.peerCount or 0, item.zone))
                            break
                        end
                        end -- peer zone check
                    end
                end
            end
            if foundItem then break end
        end

        if not foundItem then
            farmState.phase = "complete"
            farmState.statusText = "All items farmed!"
            farmState.active = false
            print("[TCNfarm] All farmable items complete!")
            if returnToPokOnComplete and mq.TLO.Zone.ShortName() ~= "poknowledge" then
                print("[TCNfarm] Returning to Plane of Knowledge")
                mq.cmd('/travelto poknowledge')
            end
        end

    elseif farmState.phase == "go_to_bank" then
        -- Wait to arrive in PoK
        if mq.TLO.Zone.ShortName() == "poknowledge" then
            -- Target a banker
            mq.cmd('/squelch /target npc banker')
            mq.delay(500)
            local target = mq.TLO.Target
            if target and target.ID() and target.ID() ~= 0 then
                local dist = target.Distance() or 999
                if dist > 20 then
                    if not mq.TLO.Navigation.Active() then
                        mq.cmd('/squelch /nav target distance=15 log=off')
                    end
                    farmState.statusText = "Navigating to banker..."
                else
                    -- Close enough, open bank
                    if mq.TLO.Navigation.Active() then
                        mq.cmd('/squelch /nav stop log=off')
                    end
                    mq.cmd('/squelch /face fast')
                    mq.cmd('/nomodkey /click right target')
                    mq.delay(1500)
                    if mq.TLO.Window('BigBankWnd').Open() then
                        farmState.bankItemIndex = 1
                        farmState.phase = "withdraw_items"
                        farmState.lastActionTime = currentTime
                        farmState.statusText = "Bank open, withdrawing items..."
                        print("[TCNfarm] Bank open, starting withdrawals")
                    else
                        farmState.statusText = "Could not open bank, retrying..."
                        farmState.lastActionTime = currentTime
                    end
                end
            else
                farmState.statusText = "Looking for a banker in PoK..."
            end
        elseif currentTime - farmState.zoneStartTime > ZONE_TRAVEL_TIMEOUT then
            -- Timeout getting to PoK, skip bank retrieval
            print("[TCNfarm] Could not reach PoK for banking, continuing to farm")
            farmState.bankItems = {}
            farmState.phase = "select_item"
        end

    elseif farmState.phase == "withdraw_items" then
        if currentTime - farmState.lastActionTime < 500 then return end

        if farmState.bankItemIndex <= #farmState.bankItems then
            local bankItem = farmState.bankItems[farmState.bankItemIndex]
            local bankCount = GetBankItemCount(bankItem.id)

            if bankCount > 0 then
                local bankRef = mq.TLO.FindItemBank(bankItem.id)
                if bankRef and bankRef.ItemSlot() then
                    local bankSlot = bankRef.ItemSlot() + 1
                    local slot2 = bankRef.ItemSlot2() + 1
                    local bankArea = "bank"

                    -- Check if shared bank
                    local slotName = bankRef.ItemSlot.Name and bankRef.ItemSlot.Name() or ""
                    if bankRef.ItemSlot() >= 23 then
                        bankArea = "sharedbank"
                        bankSlot = bankRef.ItemSlot() - 22
                    end

                    -- Grab the whole stack with shift
                    farmState.statusText = string.format("Withdrawing %s from bank", bankItem.name)
                    mq.cmdf('/shift /itemnotify in %s%d %d leftmouseup', bankArea, bankSlot, slot2)
                    mq.delay(500)

                    -- Put it in inventory
                    if mq.TLO.Cursor() and mq.TLO.Cursor() ~= "NULL" then
                        mq.cmd('/autoinv')
                        mq.delay(500)
                        print(string.format("[TCNfarm] Withdrew %s from bank", bankItem.name))
                    end

                    -- Check if we still need more of this item from bank
                    local newBankCount = GetBankItemCount(bankItem.id)
                    local invCount = mq.TLO.FindItemCount(bankItem.id)() or 0
                    if newBankCount > 0 and invCount < bankItem.needed then
                        -- Still more in bank and still need more, don't advance index
                        farmState.lastActionTime = currentTime
                        return
                    end
                end
            end

            farmState.bankItemIndex = farmState.bankItemIndex + 1
            farmState.lastActionTime = currentTime
        else
            -- Done withdrawing, close bank and go back to selecting items
            if mq.TLO.Window('BigBankWnd').Open() then
                mq.TLO.Window('BigBankWnd').DoClose()
                mq.delay(300)
            end
            farmState.bankItems = {}
            farmState.phase = "select_item"
            farmState.statusText = "Bank withdrawals complete"
            print("[TCNfarm] Bank withdrawals complete, resuming farm")
        end

    elseif farmState.phase == "check_zone" then
        local item = farmItems[farmState.currentItemIndex]

        -- Double-check skip zones before traveling
        if item.zoneShort and SKIP_ZONES[item.zoneShort] then
            print(string.format("[TCNfarm] %s is in a skip zone (%s), skipping", item.name, item.zone))
            item.status = "skipped"
            farmState.phase = "select_item"
            return
        end

        local currentZoneShort = mq.TLO.Zone.ShortName()

        if currentZoneShort == item.zoneShort then
            farmState.phase = "find_mob"
            farmState.statusText = string.format("In zone, finding mob for %s", item.name)
        else
            farmState.phase = "travel_zone"
            farmState.statusText = string.format("Traveling to %s", item.zone)
            print(string.format("[TCNfarm] Need to travel to: %s (%s)", item.zone, item.zoneShort))
            mq.cmdf('/travelto %s', item.zoneShort)
            -- Wait briefly to see if EasyFind can find the path
            mq.delay(3000)
            if not mq.TLO.Navigation.Active() and mq.TLO.Zone.ShortName() ~= item.zoneShort then
                -- EasyFind couldn't find a path at all, try Throne of Heroes first
                print(string.format("[TCNfarm] EasyFind can't path to %s, using Throne of Heroes", item.zone))
                mq.cmd('/alt activate 511')
                mq.delay(5000)
                mq.cmdf('/travelto %s', item.zoneShort)
                mq.delay(3000)
                if not mq.TLO.Navigation.Active() and mq.TLO.Zone.ShortName() ~= item.zoneShort then
                    -- Still can't path, skip this item
                    print(string.format("[TCNfarm] Cannot reach %s, skipping %s", item.zone, item.name))
                    item.status = "skipped"
                    farmState.phase = "select_item"
                    return
                end
            end
        end

    elseif farmState.phase == "travel_zone" then
        local item = farmItems[farmState.currentItemIndex]
        local currentZoneShort = mq.TLO.Zone.ShortName()

        if currentZoneShort == item.zoneShort then
            farmState.phase = "find_mob"
            farmState.statusText = string.format("Arrived in %s", item.zone)
            print(string.format("[TCNfarm] Arrived in %s", item.zone))
        end

    elseif farmState.phase == "find_mob" then
        local item = farmItems[farmState.currentItemIndex]

        -- Look up mob name
        local mobName = LookupMobName(item.id)

        if not mobName then
            mobName = WebSearchMob(item.name, item.id, item.zone)
        end

        if mobName and IsIgnoredMob(mobName) then
            print(string.format("[TCNfarm] Mob %s is on ignore list - skipping %s", mobName, item.name))
            item.status = "skipped"
            farmState.phase = "select_item"
        elseif mobName then
            farmState.currentMobName = mobName
            farmState.phase = "nav_to_mob"
            farmState.lastActionTime = currentTime
            farmState.mobWaitStartTime = currentTime
            farmState.statusText = string.format("Targeting %s for %s", mobName, item.name)
            -- Snapshot current item count before the kill
            farmState.preKillCount = item.id > 0 and GetTotalItemCount(item.id) or 0
        else
            print(string.format("[TCNfarm] Unknown mob for %s - skipping", item.name))
            item.status = "skipped"
            farmState.phase = "select_item"
        end

    elseif farmState.phase == "nav_to_mob" then
        if currentTime - farmState.lastActionTime < 500 then return end

        local mobName = farmState.currentMobName

        -- Stuck check: if 30s passed, haven't moved 20 units, and target is at 100% HP, skip this mob
        if farmState.stuckCheckTime > 0 and currentTime - farmState.stuckCheckTime > 30000 then
            local myX = mq.TLO.Me.X() or 0
            local myY = mq.TLO.Me.Y() or 0
            local dx = myX - farmState.stuckCheckX
            local dy = myY - farmState.stuckCheckY
            local moved = math.sqrt(dx * dx + dy * dy)
            local tgtHP = mq.TLO.Target.PctHPs() or 0
            if moved < 20 and tgtHP >= 100 then
                print(string.format("[TCNfarm] Stuck - haven't moved and target at 100%%, clearing target"))
                mq.cmd('/squelch /target clear')
                if mq.TLO.Navigation.Active() then
                    mq.cmd('/squelch /nav stop log=off')
                end
                farmState.retargetAttempts = farmState.retargetAttempts + 1
                farmState.lastActionTime = currentTime + 2000
                farmState.stuckCheckTime = 0
                return
            end
            -- Reset snapshot for next check
            farmState.stuckCheckX = myX
            farmState.stuckCheckY = myY
            farmState.stuckCheckTime = currentTime
        elseif farmState.stuckCheckTime == 0 then
            -- Start tracking
            farmState.stuckCheckX = mq.TLO.Me.X() or 0
            farmState.stuckCheckY = mq.TLO.Me.Y() or 0
            farmState.stuckCheckTime = currentTime
        end

        -- Check if current target is already the right mob
        local target = mq.TLO.Target
        local targetName = target and target.CleanName() or nil
        local needsTarget = true

        if targetName and target.Type() == "NPC" and not target.Dead() then
            -- Make sure we're not targeting ourselves, our pet, warder, or mercenary
            local targetID = target.ID()
            local myID = mq.TLO.Me.ID()
            local petID = mq.TLO.Me.Pet.ID() or 0
            local warderID = mq.TLO.Pet.ID() or 0
            local mercID = mq.TLO.Me.Mercenary.ID() or 0
            local isSelfOrPet = targetID == myID or targetID == petID or targetID == warderID or targetID == mercID
            if not isSelfOrPet and targetName:lower():find(mobName:lower(), 1, true) then
                needsTarget = false
            end
        end

        if needsTarget then
            -- Use NearestSpawn to find the mob (handles "a mobname" format)
            -- Try exact name first, then singular (drop trailing s/es), then partial word match
            local searchStr = string.format('npc "%s"', mobName)
            local spawnCount = mq.TLO.SpawnCount(searchStr)() or 0

            if spawnCount == 0 then
                -- Try singular: "Wolves" -> "Wolf", "Snakes" -> "Snake", "Foxes" -> "Fox"
                local singular = mobName
                if singular:sub(-3) == "ves" then
                    singular = singular:sub(1, -4) .. "f"  -- Wolves -> Wolf
                elseif singular:sub(-3) == "ies" then
                    singular = singular:sub(1, -4) .. "y"  -- Pixies -> Pixy
                elseif singular:sub(-2) == "es" then
                    singular = singular:sub(1, -3)         -- Foxes -> Fox
                elseif singular:sub(-1) == "s" then
                    singular = singular:sub(1, -2)         -- Snakes -> Snake
                end
                if singular ~= mobName then
                    searchStr = string.format('npc "%s"', singular)
                    spawnCount = mq.TLO.SpawnCount(searchStr)() or 0
                    if spawnCount > 0 then
                        farmState.currentMobName = singular
                        mobName = singular
                    end
                end
            end

            if spawnCount > 0 then
                local myID = mq.TLO.Me.ID()
                local petID = mq.TLO.Me.Pet.ID() or 0
                local warderID = mq.TLO.Pet.ID() or 0
                local mercID = mq.TLO.Me.Mercenary.ID() or 0
                local foundValid = false
                for s = 1, spawnCount do
                    local spawn = mq.TLO.NearestSpawn(s, searchStr)
                    if spawn and spawn.ID() and spawn.ID() ~= 0 then
                        local sID = spawn.ID()
                        if sID ~= myID and sID ~= petID and sID ~= warderID and sID ~= mercID then
                            mq.cmdf('/squelch /target id %d', sID)
                            mq.delay(200)
                            foundValid = true
                            break
                        end
                    end
                end
                if not foundValid then
                    farmState.retargetAttempts = farmState.retargetAttempts + 1
                    farmState.lastActionTime = currentTime + 2000
                    return
                end
            else
                -- No mobs found - check 15 minute timeout
                if currentTime - farmState.mobWaitStartTime > 900000 then
                    local item = farmItems[farmState.currentItemIndex]
                    print(string.format("[TCNfarm] No %s seen for 15 minutes, skipping %s", mobName, item.name))
                    item.status = "skipped"
                    farmState.primaryItemIndex = 0
                    farmState.phase = "select_item"
                    return
                end

                -- Try to farm another item in the same zone while waiting
                local item = farmItems[farmState.currentItemIndex]
                local curZoneShort = item.zoneShort
                local foundAlt = false
                for i, altItem in ipairs(farmItems) do
                    if i ~= farmState.currentItemIndex and i ~= farmState.primaryItemIndex
                       and altItem.zoneShort == curZoneShort and altItem.status == "pending" then
                        local altMob = LookupMobName(altItem.id)
                        if altMob then
                            local altSearch = string.format('npc "%s"', altMob)
                            local altCount = mq.TLO.SpawnCount(altSearch)() or 0
                            if altCount > 0 then
                                -- Switch to this item, remember the primary
                                if farmState.primaryItemIndex == 0 then
                                    farmState.primaryItemIndex = farmState.currentItemIndex
                                end
                                item.status = "pending"  -- put current back to pending
                                altItem.status = "active"
                                farmState.currentItemIndex = i
                                farmState.currentMobName = altMob
                                farmState.retargetAttempts = 0
                                farmState.lastActionTime = currentTime
                                farmState.preKillCount = altItem.id > 0 and GetTotalItemCount(altItem.id) or 0
                                farmState.statusText = string.format("Farming %s while waiting for %s",
                                    altItem.name, farmItems[farmState.primaryItemIndex].name)
                                print(string.format("[TCNfarm] No %s up, farming %s instead", mobName, altItem.name))
                                foundAlt = true
                                break
                            end
                        end
                    end
                end

                if not foundAlt then
                    farmState.retargetAttempts = farmState.retargetAttempts + 1
                    if farmState.retargetAttempts > 5 then
                        local elapsed = math.floor((currentTime - farmState.mobWaitStartTime) / 1000)
                        farmState.statusText = string.format("No %s found - waiting (%d:%02d/15:00)...", mobName, math.floor(elapsed / 60), elapsed % 60)
                    end
                    farmState.lastActionTime = currentTime + 2000
                end
                return
            end

            target = mq.TLO.Target
            if not target or not target.ID() or target.ID() == 0 then
                farmState.retargetAttempts = farmState.retargetAttempts + 1
                farmState.lastActionTime = currentTime + 2000
                return
            end
        end

        farmState.retargetAttempts = 0
        farmState.mobWaitStartTime = currentTime  -- reset timer, we found a mob

        -- Check if there's something else on XTarget to kill first
        local myTargetID = mq.TLO.Target.ID() or 0
        local xtCount = mq.TLO.Me.XTarget() or 0
        if xtCount > 0 then
            for x = 1, xtCount do
                local xt = mq.TLO.Me.XTarget(x)
                if xt and xt.ID() and xt.ID() ~= 0 and xt.ID() ~= myTargetID then
                    -- Something else on XTarget, kill it first
                    mq.cmdf('/squelch /target id %d', xt.ID())
                    mq.delay(200)
                    if mq.TLO.Navigation.Active() then
                        mq.cmd('/squelch /nav stop log=off')
                    end
                    farmState.phase = "combat"
                    farmState.lastActionTime = currentTime
                    farmState.statusText = string.format("Killing XTarget before %s", mobName)
                    return
                end
            end
        end

        -- Navigate to the mob
        local dist = mq.TLO.Target.Distance() or 999
        if dist > 20 then
            if not mq.TLO.Navigation.Active() then
                mq.cmd('/squelch /nav target distance=15 log=off')
            end
            farmState.statusText = string.format("Navigating to %s (%.0f away)", mobName, dist)
        else
            if mq.TLO.Navigation.Active() then
                mq.cmd('/squelch /nav stop log=off')
            end
            farmState.phase = "combat"
            farmState.lastActionTime = currentTime
            farmState.stuckCheckTime = currentTime
            farmState.stuckCheckX = mq.TLO.Me.X() or 0
            farmState.stuckCheckY = mq.TLO.Me.Y() or 0
            farmState.statusText = string.format("Attacking %s", mobName)
        end

    elseif farmState.phase == "combat" then
        -- Stuck check: if 30s in combat, haven't moved, and target still at 100%, skip this mob
        if farmState.stuckCheckTime > 0 and currentTime - farmState.stuckCheckTime > 30000 then
            local myX = mq.TLO.Me.X() or 0
            local myY = mq.TLO.Me.Y() or 0
            local dx = myX - farmState.stuckCheckX
            local dy = myY - farmState.stuckCheckY
            local moved = math.sqrt(dx * dx + dy * dy)
            local tgtHP = mq.TLO.Target.PctHPs() or 0
            if moved < 20 and tgtHP >= 100 then
                print(string.format("[TCNfarm] Stuck in combat - target at 100%%, clearing"))
                if mq.TLO.Me.Combat() then
                    mq.cmd('/squelch /attack off')
                end
                mq.cmd('/squelch /target clear')
                farmState.phase = "nav_to_mob"
                farmState.lastActionTime = currentTime + 2000
                farmState.stuckCheckTime = 0
                return
            end
            farmState.stuckCheckX = myX
            farmState.stuckCheckY = myY
            farmState.stuckCheckTime = currentTime
        end

        local target = mq.TLO.Target
        local targetDead = not target or not target.ID() or target.ID() == 0 or target.Dead()

        if targetDead then
            if mq.TLO.Me.Combat() then
                mq.cmd('/squelch /attack off')
            end

            -- Check if there are still XTargets to kill
            local xtRemaining = mq.TLO.Me.XTarget() or 0
            if xtRemaining > 0 then
                local xt = mq.TLO.Me.XTarget(1)
                if xt and xt.ID() and xt.ID() ~= 0 then
                    mq.cmdf('/squelch /target id %d', xt.ID())
                    mq.delay(200)
                    farmState.lastActionTime = currentTime
                    farmState.statusText = string.format("Clearing XTargets (%d remaining)", xtRemaining)
                    return
                end
            end

            -- Resume previous phase if we were interrupted (e.g. during travel)
            if farmState.preXTargetPhase and (farmState.preXTargetPhase == "travel_zone" or farmState.preXTargetPhase == "check_zone") then
                local resumePhase = farmState.preXTargetPhase
                farmState.preXTargetPhase = nil
                farmState.phase = resumePhase
                farmState.zoneStartTime = currentTime -- reset travel timer
                local item = farmItems[farmState.currentItemIndex]
                if item then
                    mq.cmdf('/travelto %s', item.zoneShort)
                    farmState.statusText = string.format("Resuming travel to %s", item.zone)
                    print(string.format("[TCNfarm] XTargets cleared, resuming travel to %s", item.zone))
                end
                return
            end
            farmState.preXTargetPhase = nil
            farmState.phase = "loot_check"
            farmState.lastActionTime = currentTime
            farmState.statusText = "Mob killed, checking loot..."
            return
        end

        -- Keep attacking
        if currentTime - farmState.lastActionTime > COMBAT_CHECK_INTERVAL then
            if not mq.TLO.Me.Combat() then
                mq.cmd('/squelch /face fast')
                mq.cmd('/squelch /attack on')
            end
            farmState.lastActionTime = currentTime
        end

    elseif farmState.phase == "loot_check" then
        -- Wait for AdvLoot to process, then check if we got what we need
        if currentTime - farmState.lastActionTime < LOOT_CHECK_DELAY then
            return
        end

        local item = farmItems[farmState.currentItemIndex]
        local have = item.id > 0 and GetTotalItemCount(item.id) or 0

        -- Detect if we got a new one (for logging purposes when AdvLoot handled it)
        if have > farmState.preKillCount then
            -- AdvLoot picked it up without us seeing it on cursor
            local gained = have - farmState.preKillCount
            if gained > 0 and #lootLog == 0 or lootLog[#lootLog].item ~= item.name then
                LogLoot(item.name .. " (x" .. gained .. ")", farmState.currentMobName, mq.TLO.Zone())
            end
        end

        if have >= item.count then
            item.status = "done"
            print(string.format("[TCNfarm] Got enough %s (%d/%d)!", item.name, have, item.count))
            -- If we were farming opportunistically, check if primary item's mobs are back
            if farmState.primaryItemIndex > 0 then
                local primaryItem = farmItems[farmState.primaryItemIndex]
                if primaryItem and primaryItem.status == "pending" then
                    local primaryMob = LookupMobName(primaryItem.id)
                    if primaryMob then
                        local pSearch = string.format('npc "%s"', primaryMob)
                        local pCount = mq.TLO.SpawnCount(pSearch)() or 0
                        if pCount > 0 then
                            -- Primary mobs are back, switch to them
                            primaryItem.status = "active"
                            farmState.currentItemIndex = farmState.primaryItemIndex
                            farmState.primaryItemIndex = 0
                            farmState.phase = "find_mob"
                            print(string.format("[TCNfarm] %s mobs are back, resuming", primaryItem.name))
                            return
                        end
                    end
                else
                    -- Primary item is done or skipped, clear it
                    farmState.primaryItemIndex = 0
                end
            end
            farmState.phase = "select_item"
        else
            -- If we're on a secondary item, check if primary mobs are back before continuing
            if farmState.primaryItemIndex > 0 then
                local primaryItem = farmItems[farmState.primaryItemIndex]
                if primaryItem and primaryItem.status == "pending" then
                    local primaryMob = LookupMobName(primaryItem.id)
                    if primaryMob then
                        local pSearch = string.format('npc "%s"', primaryMob)
                        local pCount = mq.TLO.SpawnCount(pSearch)() or 0
                        if pCount > 0 then
                            -- Primary mobs are back, put this item back to pending and switch
                            item.status = "pending"
                            primaryItem.status = "active"
                            farmState.currentItemIndex = farmState.primaryItemIndex
                            farmState.primaryItemIndex = 0
                            farmState.phase = "find_mob"
                            print(string.format("[TCNfarm] %s mobs are back, resuming", primaryItem.name))
                            return
                        end
                    end
                else
                    farmState.primaryItemIndex = 0
                end
            end
            farmState.statusText = string.format("Need more %s (%d/%d)", item.name, have, item.count)
            farmState.preKillCount = have -- update snapshot
            farmState.phase = "nav_to_mob"
            farmState.lastActionTime = currentTime
        end

    elseif farmState.phase == "complete" then
        farmState.active = false
        farmState.statusText = string.format("Complete! Farmed %d items", CountComplete())
    end
end

----------------------------------------------------------------------
-- ImGui UI
----------------------------------------------------------------------

local function TCNFarmGUI()
    if not ShowUI then return end

    Open, _ = ImGui.Begin(SCRIPT_NAME .. '##MainWindow', Open, ImGuiWindowFlags.AlwaysAutoResize)

    if not Open then
        ImGui.End()
        return
    end

    -- File selection
    ImGui.Text("Farm List:")
    ImGui.SameLine()
    ImGui.SetNextItemWidth(250)
    if ImGui.BeginCombo("##FarmFileSelect", selectedFileName ~= "" and selectedFileName or "-- Select --") then
        for i, entry in ipairs(farmFiles) do
            local label = entry.folder .. "/" .. entry.name
            if ImGui.Selectable(label, i == selectedFileIndex) then
                selectedFileIndex = i
                selectedFileName = label
                selectedFilePath = entry.path
                needsLoad = true
            end
        end
        ImGui.EndCombo()
    end
    ImGui.SameLine()
    if ImGui.SmallButton("Refresh") then
        ScanFarmListFiles()
    end

    -- Start/Stop/Pause buttons
    local notReady = #farmItems == 0 or isLoading
    if farmState.active then
        ImGui.BeginDisabled()
        ImGui.Button("Start")
        ImGui.EndDisabled()
        ImGui.SameLine()
        if ImGui.Button("Stop") then
            needsStop = true
        end
        ImGui.SameLine()
        if isPaused then
            if ImGui.Button("Resume") then
                needsResume = true
            end
        else
            if ImGui.Button("Pause") then
                needsPause = true
            end
        end
    elseif notReady then
        ImGui.BeginDisabled()
        ImGui.Button(isLoading and "Loading..." or "Start")
        ImGui.EndDisabled()
    else
        if ImGui.Button("Start") then
            needsStart = true
        end
    end

    -- Select Current Zone button - jump to first pending item in current zone
    if #farmItems > 0 and farmState.active then
        ImGui.SameLine()
        if ImGui.Button("Farm This Zone") then
            needsFarmThisZone = true
        end
        if ImGui.IsItemHovered() then
            ImGui.SetTooltip("Jump to first pending item in current zone")
        end
    end

    returnToPokOnComplete, _ = ImGui.Checkbox("Return to PoK when list finished", returnToPokOnComplete)
    if ImGui.IsItemHovered() then
        ImGui.SetTooltip("Travel to Plane of Knowledge once all farmable items are done")
    end
    cwtnControl, _ = ImGui.Checkbox("CWTN control (resume at mobs, pause after)", cwtnControl)
    if ImGui.IsItemHovered() then
        ImGui.SetTooltip("/cwtn mode 3 + /cwtn resume on arriving at a mob, /cwtn pause when not in combat")
    end

    ImGui.Separator()

    -- Status
    ImGui.Text("Status:")
    ImGui.SameLine()
    if isPaused then
        ImGui.TextColored(1, 0.5, 0, 1, "Paused")
    elseif farmState.active then
        ImGui.TextColored(0.5, 1, 0.5, 1, farmState.statusText)
    elseif farmState.phase == "complete" then
        ImGui.TextColored(1, 1, 0.5, 1, farmState.statusText)
    else
        ImGui.TextColored(0.7, 0.7, 0.7, 1, farmState.statusText)
    end

    -- Current zone and item info
    ImGui.Text(string.format("Zone: %s", mq.TLO.Zone()))
    if farmState.active and farmState.currentItemIndex > 0 and farmItems[farmState.currentItemIndex] then
        local curItem = farmItems[farmState.currentItemIndex]
        local have = curItem.id > 0 and GetTotalItemCount(curItem.id) or 0
        ImGui.Text("Item:")
        ImGui.SameLine()
        ImGui.TextColored(1, 1, 0.3, 1, string.format("%s (%d/%d)", curItem.name, have, curItem.count))
        if farmState.currentMobName ~= "" then
            ImGui.Text("Mob:")
            ImGui.SameLine()
            ImGui.TextColored(0.7, 0.9, 1, 1, farmState.currentMobName)
            ImGui.SameLine()
            if ImGui.SmallButton("Ignore Mob##ignmob") then
                needsIgnoreMob = farmState.currentMobName
            end
            if ImGui.IsItemHovered() then
                ImGui.SetTooltip("Permanently ignore this mob and skip to next item")
            end
        end
    end

    -- Resume Travel button (when stuck or after pause during travel)
    if farmState.active and (farmState.phase == "travel_zone" or farmState.phase == "check_zone") then
        if ImGui.SmallButton("Resume Travel") then
            needsResumeTravel = true
        end
        if ImGui.IsItemHovered() then
            ImGui.SetTooltip("Re-issue /travelto for current destination")
        end
    end

    -- Add Item section
    ImGui.Separator()
    if ImGui.TreeNode("Add Item to Farm List##AddItem") then
        ImGui.SetNextItemWidth(200)
        addItemName, _ = ImGui.InputText("Item Name##AddName", addItemName)
        ImGui.SameLine()
        if ImGui.SmallButton("Search##AddSearch") and addItemName ~= "" then
            itemSearchResults = SearchItems(addItemName, 100)
            addItemId = 0  -- force an explicit pick (or exact fallback on Add)
        end
        ImGui.SameLine()
        if ImGui.SmallButton("From Cursor##AddCursor") then
            local cursorItem = mq.TLO.Cursor
            if cursorItem and cursorItem.ID() then
                addItemName = cursorItem.Name() or ""
                addItemId = cursorItem.ID() or 0
                itemSearchResults = {}
            end
        end

        -- Partial-match results: click one to select before adding
        if #itemSearchResults > 0 then
            ImGui.TextColored(0.7, 0.9, 1, 1,
                string.format("%d match(es) - click to select:", #itemSearchResults))
            if ImGui.BeginChild("##SearchResults", 0, 140, true) then
                for _, res in ipairs(itemSearchResults) do
                    local label = string.format("%s  [%d]%s##sr_%d", res.name, res.id,
                        res.zone ~= "" and ("  - " .. res.zone) or "", res.id)
                    local isSel = (addItemId == res.id and addItemName == res.name)
                    if ImGui.Selectable(label, isSel) then
                        addItemName = res.name
                        addItemId = res.id
                        if res.zone ~= "" then addItemZone = res.zone end
                    end
                end
            end
            ImGui.EndChild()
        end

        ImGui.SetNextItemWidth(60)
        addItemCount, _ = ImGui.InputText("Count##AddCount", addItemCount)
        ImGui.SameLine()
        ImGui.SetNextItemWidth(200)
        addItemZone, _ = ImGui.InputText("Zone##AddZone", addItemZone)
        ImGui.SameLine()
        if ImGui.SmallButton("Current##AddCurZone") then
            addItemZone = mq.TLO.Zone() or ""
        end
        if addItemId > 0 then
            ImGui.TextColored(0.5, 1, 0.5, 1, string.format("Selected ID: %d", addItemId))
        end
        if ImGui.Button("Add Item##AddBtn") and addItemName ~= "" then
            local itemId = addItemId or 0
            if itemId == 0 then
                -- No search pick: fall back to exact inventory match
                local found = mq.TLO.FindItem("=" .. addItemName)
                if found and found.ID() then itemId = found.ID() end
            end
            local count = tonumber(addItemCount) or 1
            local zone = addItemZone ~= "" and addItemZone or (mq.TLO.Zone() or "Unknown")
            local zoneShort = GetZoneShortName(zone)
            needsAddItem = { name = addItemName, id = itemId, count = count, zone = zone, zoneShort = zoneShort }
            itemSearchResults = {}
        end
        ImGui.TreePop()
    end

    ImGui.Separator()

    -- Item list
    if #farmItems > 0 then
        local complete = CountComplete()
        local farmable = CountFarmable()
        ImGui.Text(string.format("Progress: %d/%d farmable items", complete, farmable))

        local flags = bit32.bor(ImGuiTableFlags.Borders, ImGuiTableFlags.RowBg, ImGuiTableFlags.ScrollY)
        if ImGui.BeginTable("##FarmItems", 9, flags, 0, 300) then
            ImGui.TableSetupColumn("", ImGuiTableColumnFlags.WidthFixed, 40)
            ImGui.TableSetupColumn("Item", ImGuiTableColumnFlags.WidthStretch)
            ImGui.TableSetupColumn("Need", ImGuiTableColumnFlags.WidthFixed, 40)
            ImGui.TableSetupColumn("Have", ImGuiTableColumnFlags.WidthFixed, 40)
            ImGui.TableSetupColumn("Bank", ImGuiTableColumnFlags.WidthFixed, 40)
            ImGui.TableSetupColumn("Peers", ImGuiTableColumnFlags.WidthFixed, 40)
            ImGui.TableSetupColumn("Zone", ImGuiTableColumnFlags.WidthFixed, 180)
            ImGui.TableSetupColumn("Mob", ImGuiTableColumnFlags.WidthFixed, 160)
            ImGui.TableSetupColumn("", ImGuiTableColumnFlags.WidthFixed, 100)
            ImGui.TableSetupScrollFreeze(0, 1)
            ImGui.TableHeadersRow()

            -- Build display order: current zone first, then pending, then done/skipped/ignored
            local curZoneShort = mq.TLO.Zone.ShortName() or ""
            local displayOrder = {}
            for i, item in ipairs(farmItems) do
                table.insert(displayOrder, i)
            end
            table.sort(displayOrder, function(a, b)
                local ia, ib = farmItems[a], farmItems[b]
                -- Active item always first
                if ia.status == "active" and ib.status ~= "active" then return true end
                if ib.status == "active" and ia.status ~= "active" then return false end
                -- Current zone items next
                local aInZone = ia.zoneShort == curZoneShort
                local bInZone = ib.zoneShort == curZoneShort
                if aInZone and not bInZone then return true end
                if bInZone and not aInZone then return false end
                -- Pending before done/skipped/ignored
                local aActive = ia.status == "pending"
                local bActive = ib.status == "pending"
                if aActive and not bActive then return true end
                if bActive and not aActive then return false end
                -- Done before skipped/ignored
                local aDone = ia.status == "done"
                local bDone = ib.status == "done"
                if aDone and not bDone then return true end
                if bDone and not aDone then return false end
                return a < b
            end)

            for _, i in ipairs(displayOrder) do
                local item = farmItems[i]
                ImGui.TableNextRow()

                -- Status icon
                ImGui.TableSetColumnIndex(0)
                if item.status == "done" then
                    ImGui.TextColored(0.3, 1, 0.3, 1, "done")
                elseif item.status == "active" then
                    ImGui.TextColored(1, 1, 0.3, 1, " >> ")
                elseif item.status == "ignored" then
                    ImGui.TextColored(1, 0.2, 0.2, 1, "ign")
                elseif item.status == "skipped" then
                    ImGui.TextColored(0.5, 0.5, 0.5, 1, "skip")
                else
                    ImGui.Text("    ")
                end

                -- Item name + ignore button
                ImGui.TableSetColumnIndex(1)
                if item.status == "active" then
                    ImGui.TextColored(1, 1, 0.3, 1, item.name)
                elseif item.status == "done" then
                    ImGui.TextColored(0.3, 1, 0.3, 1, item.name)
                elseif item.status == "ignored" then
                    ImGui.TextColored(1, 0.2, 0.2, 1, item.name)
                elseif item.status == "skipped" then
                    ImGui.TextColored(0.5, 0.5, 0.5, 1, item.name)
                else
                    ImGui.Text(item.name)
                end
                if item.status == "ignored" and item.id > 0 then
                    ImGui.SameLine()
                    if ImGui.SmallButton("Undo##unign" .. i) then
                        ignoredItems[item.id] = nil
                        SaveIgnoredItems()
                        item.status = "pending"
                        print(string.format("[TCNfarm] Un-ignored item: %s", item.name))
                    end
                    if ImGui.IsItemHovered() then
                        ImGui.SetTooltip("Remove from permanently ignored")
                    end
                elseif item.status ~= "done" and item.id > 0 then
                    ImGui.SameLine()
                    if ImGui.SmallButton("X##ign" .. i) then
                        needsIgnoreItem = i
                    end
                    if ImGui.IsItemHovered() then
                        ImGui.SetTooltip("Permanently ignore " .. item.name)
                    end
                end

                -- Need count (editable)
                ImGui.TableSetColumnIndex(2)
                ImGui.SetNextItemWidth(40)
                local newCount, countChanged = ImGui.InputInt("##need" .. i, item.count, 0, 0)
                if countChanged then
                    if newCount < 1 then newCount = 1 end
                    item.count = newCount
                    -- Re-evaluate done/pending against the new target
                    if item.status ~= "skipped" and item.status ~= "ignored" then
                        local totalAll = GetTotalItemCount(item.id) + (item.peerCount or 0)
                        if item.id > 0 and totalAll >= item.count then
                            item.status = "done"
                        elseif item.status == "done" then
                            item.status = "pending"
                        end
                    end
                end

                -- Have count (inventory only)
                ImGui.TableSetColumnIndex(3)
                local invHave = item.id > 0 and (mq.TLO.FindItemCount(item.id)() or 0) or 0
                if invHave >= item.count then
                    ImGui.TextColored(0.3, 1, 0.3, 1, tostring(invHave))
                elseif invHave > 0 then
                    ImGui.TextColored(1, 1, 0.3, 1, tostring(invHave))
                else
                    ImGui.Text(tostring(invHave))
                end

                -- Bank count
                ImGui.TableSetColumnIndex(4)
                local bankHave = item.id > 0 and GetBankItemCount(item.id) or 0
                if bankHave > 0 then
                    ImGui.TextColored(0.5, 0.8, 1, 1, tostring(bankHave))
                else
                    ImGui.Text("0")
                end

                -- Peer count
                ImGui.TableSetColumnIndex(5)
                local peerHave = item.peerCount or 0
                if peerHave > 0 then
                    ImGui.TextColored(0.6, 0.9, 0.6, 1, tostring(peerHave))
                else
                    ImGui.Text("0")
                end

                -- Zone
                ImGui.TableSetColumnIndex(6)
                local displayZone = (item.zone and item.zone ~= "") and item.zone or "Unknown"
                if item.status == "skipped" or item.status == "ignored" then
                    ImGui.TextColored(0.5, 0.5, 0.5, 1, displayZone)
                else
                    ImGui.Text(displayZone)
                end

                -- Mob (specific farm mob from FarmTable.ItemMOB, if listed)
                ImGui.TableSetColumnIndex(7)
                local mobName = GetItemMob(item)
                if mobName ~= "" then
                    if item.status == "skipped" or item.status == "ignored" then
                        ImGui.TextColored(0.5, 0.5, 0.5, 1, mobName)
                    else
                        ImGui.TextColored(1, 0.8, 0.5, 1, mobName)
                    end
                else
                    ImGui.TextColored(0.5, 0.5, 0.5, 1, "-")
                end

                -- Actions
                ImGui.TableSetColumnIndex(8)
                if item.status ~= "done" and item.status ~= "skipped" and item.status ~= "ignored" then
                    if farmState.active and farmState.currentItemIndex ~= i then
                        if ImGui.SmallButton("Go##" .. i) then
                            needsSetItem = i
                        end
                        if ImGui.IsItemHovered() then
                            ImGui.SetTooltip("Switch to farming this item")
                        end
                        ImGui.SameLine()
                    end
                    if ImGui.SmallButton("Skip##" .. i) then
                        needsSkipItem = i
                    end
                    if item.zoneShort and not ignoredZones[item.zoneShort] then
                        ImGui.SameLine()
                        if ImGui.SmallButton("X Zone##" .. i) then
                            needsIgnoreZone = item.zoneShort
                        end
                        if ImGui.IsItemHovered() then
                            ImGui.SetTooltip("Permanently ignore " .. item.zone)
                        end
                    end
                end
            end

            ImGui.EndTable()
        end
    elseif selectedFileName ~= "" then
        ImGui.TextColored(1, 0.5, 0, 1, "No items in farm list")
    else
        ImGui.TextColored(0.7, 0.7, 0.7, 1, "Select a farm list to begin")
    end

    -- Loot log section
    if #lootLog > 0 then
        ImGui.Separator()
        if ImGui.TreeNode(string.format("Loot Log (%d entries)##LootLog", #lootLog)) then
            for i = #lootLog, math.max(1, #lootLog - 19), -1 do
                local entry = lootLog[i]
                ImGui.TextColored(0.7, 0.9, 1, 1,
                    string.format("[%s] %s - %s", entry.time, entry.item, entry.mob))
            end
            ImGui.TreePop()
        end
    end

    ImGui.End()
end

----------------------------------------------------------------------
-- COMMANDS
----------------------------------------------------------------------

mq.bind('/tcnfarm', function()
    ShowUI = not ShowUI
    print(string.format("\ay[\at%s\ay] UI %s", SCRIPT_NAME, ShowUI and "Opened" or "Closed"))
end)

mq.bind('/tcnfarmstop', function()
    Open = false
end)

----------------------------------------------------------------------
-- MAIN
----------------------------------------------------------------------

mq.imgui.init('tcnfarm', TCNFarmGUI)

-- Load persistent ignored zones and scan for farm list files
LoadIgnoredZones()
LoadIgnoredItems()
LoadIgnoredMobs()
ScanFarmListFiles()

print(string.format("\ay[\at%s\ay] \agStarted - /tcnfarm to toggle, /tcnfarmstop to exit", SCRIPT_NAME))

while Open do
    -- Handle deferred load
    if needsLoad then
        needsLoad = false
        if selectedFilePath ~= "" then
            isLoading = true
            ParseFarmList(selectedFilePath)
            isLoading = false
        end
    end

    -- Handle deferred start
    if needsStart and not farmState.active then
        needsStart = false
        StartFarming()
    end

    -- Handle deferred stop
    if needsStop then
        needsStop = false
        isPaused = false
        StopFarming()
    end

    -- Handle deferred pause/resume
    if needsPause then
        needsPause = false
        isPaused = true
        if mq.TLO.Navigation.Active() then
            mq.cmd('/squelch /nav stop log=off')
        end
        if mq.TLO.Me.Combat() then
            mq.cmd('/squelch /attack off')
        end
        farmState.statusText = "Paused"
        print("[TCNfarm] Paused")
    end
    if needsResume then
        needsResume = false
        isPaused = false
        farmState.statusText = "Resuming..."
        print("[TCNfarm] Resumed")
    end

    -- Handle deferred skip item
    if needsSkipItem then
        local idx = needsSkipItem
        needsSkipItem = nil
        if farmItems[idx] then
            farmItems[idx].status = "skipped"
            print(string.format("[TCNfarm] Manually skipped: %s", farmItems[idx].name))
            -- If this was the active item, advance to next
            if farmState.active and farmState.currentItemIndex == idx then
                farmState.phase = "select_item"
            end
        end
    end

    -- Handle deferred ignore item
    if needsIgnoreItem then
        local idx = needsIgnoreItem
        needsIgnoreItem = nil
        if farmItems[idx] and farmItems[idx].id > 0 then
            AddIgnoredItem(farmItems[idx].id)
            farmItems[idx].status = "ignored"
            print(string.format("[TCNfarm] Permanently ignored item: %s (ID: %d)", farmItems[idx].name, farmItems[idx].id))
            if farmState.active and farmState.currentItemIndex == idx then
                farmState.phase = "select_item"
            end
        end
    end

    -- Handle deferred ignore zone
    if needsIgnoreZone then
        local zoneShort = needsIgnoreZone
        needsIgnoreZone = nil
        AddIgnoredZone(zoneShort)
        -- Skip all items in this zone
        for _, item in ipairs(farmItems) do
            if item.zoneShort == zoneShort and item.status ~= "done" then
                item.status = "skipped"
            end
        end
        print(string.format("[TCNfarm] Permanently ignored zone: %s", zoneShort))
        -- If current item was in that zone, advance
        if farmState.active and farmState.currentItemIndex > 0 then
            local item = farmItems[farmState.currentItemIndex]
            if item and item.zoneShort == zoneShort then
                farmState.phase = "select_item"
            end
        end
    end

    -- Handle deferred ignore mob
    if needsIgnoreMob then
        local mobName = needsIgnoreMob
        needsIgnoreMob = nil
        AddIgnoredMob(mobName)
        print(string.format("[TCNfarm] Permanently ignored mob: %s", mobName))
        -- Skip all items that use this mob
        for _, item in ipairs(farmItems) do
            if item.status ~= "done" then
                local itemMob = LookupMobName(item.id)
                if itemMob and itemMob:lower() == mobName:lower() then
                    item.status = "skipped"
                    print(string.format("[TCNfarm]   Skipped %s (drops from %s)", item.name, mobName))
                end
            end
        end
        -- If current item was using this mob, advance
        if farmState.active and farmState.currentMobName:lower() == mobName:lower() then
            mq.cmd('/squelch /target clear')
            if mq.TLO.Navigation.Active() then
                mq.cmd('/squelch /nav stop log=off')
            end
            farmState.phase = "select_item"
        end
    end

    -- Handle deferred Resume Travel
    if needsResumeTravel then
        needsResumeTravel = false
        if farmState.active and farmState.currentItemIndex > 0 then
            local item = farmItems[farmState.currentItemIndex]
            if item then
                print(string.format("[TCNfarm] Resuming travel to %s (%s)", item.zone, item.zoneShort))
                mq.cmdf('/travelto %s', item.zoneShort)
                farmState.phase = "travel_zone"
            end
        end
    end

    -- Handle deferred Set Item
    if needsSetItem then
        local idx = needsSetItem
        needsSetItem = nil
        if farmState.active and farmItems[idx] then
            -- Stop current activity
            if mq.TLO.Navigation.Active() then
                mq.cmd('/squelch /nav stop log=off')
            end
            if mq.TLO.Me.Combat() then
                mq.cmd('/squelch /attack off')
            end
            -- Clear current active item
            if farmState.currentItemIndex > 0 and farmItems[farmState.currentItemIndex] then
                local curItem = farmItems[farmState.currentItemIndex]
                if curItem.status == "active" then
                    curItem.status = "pending"
                end
            end
            -- Set new item
            farmItems[idx].status = "active"
            farmState.currentItemIndex = idx
            farmState.primaryItemIndex = 0
            farmState.retargetAttempts = 0
            farmState.phase = "check_zone"
            isPaused = false
            print(string.format("[TCNfarm] Switched to farming: %s", farmItems[idx].name))
        end
    end

    -- Handle deferred Farm This Zone
    if needsFarmThisZone then
        needsFarmThisZone = false
        if farmState.active then
            -- Stop any current activity
            if mq.TLO.Navigation.Active() then
                mq.cmd('/squelch /nav stop log=off')
            end
            if mq.TLO.Me.Combat() then
                mq.cmd('/squelch /attack off')
            end
            -- Clear active status on current item
            if farmState.currentItemIndex > 0 and farmItems[farmState.currentItemIndex] then
                local curItem = farmItems[farmState.currentItemIndex]
                if curItem.status == "active" then
                    curItem.status = "pending"
                end
            end
            -- Find first pending item in current zone
            local curZone = mq.TLO.Zone.ShortName()
            local found = false
            for i, item in ipairs(farmItems) do
                if item.zoneShort == curZone and item.status == "pending" then
                    item.status = "active"
                    farmState.currentItemIndex = i
                    farmState.phase = "check_zone"
                    farmState.retargetAttempts = 0
                    isPaused = false
                    found = true
                    print(string.format("[TCNfarm] Jumping to %s in %s", item.name, mq.TLO.Zone()))
                    break
                end
            end
            if not found then
                print(string.format("[TCNfarm] No pending items in %s", mq.TLO.Zone()))
            end
        end
    end

    -- Handle deferred Add Item
    if needsAddItem then
        local item = needsAddItem
        needsAddItem = nil
        local status = "pending"
        if item.zoneShort and SKIP_ZONES[item.zoneShort] then
            status = "skipped"
        elseif item.id > 0 and GetTotalItemCount(item.id) >= item.count then
            status = "done"
        end
        table.insert(farmItems, {
            name = item.name,
            id = item.id,
            count = item.count,
            action = "Farm",
            zone = item.zone,
            zoneShort = item.zoneShort,
            status = status,
        })
        print(string.format("[TCNfarm] Added item: %s (ID: %d, Count: %d, Zone: %s)",
            item.name, item.id, item.count, item.zone))
        -- Reset input fields
        addItemName = ""
        addItemCount = "1"
        addItemZone = ""
        addItemId = 0
        itemSearchResults = {}
    end

    -- Process farm state machine
    if farmState.active and not isPaused then
        ProcessFarmTick()
    end

    mq.delay(MAIN_LOOP_DELAY)
end

-- Cleanup
if farmState.active then
    StopFarming()
end

if db then
    db:close()
end

print(string.format("\ay[\at%s\ay] \agStopped", SCRIPT_NAME))
