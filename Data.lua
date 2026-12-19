local ADDON, ns = ...

-- Everything game-specific lives here so it is easy to tweak for WoW Forever.
-- Spell names are written in English; on other clients ns.LocalizeSpells (Auras.lua) swaps in
-- the client's own names, looked up by spell id. Oath of Light has no known id yet.

ns.CLASSES = {
    "WARRIOR", "ROGUE", "HUNTER", "MAGE", "WARLOCK",
    "PRIEST", "DRUID", "SHAMAN", "PALADIN",
}

local ICON = "Interface\\Icons\\"

-- key         : internal id used in saved data and addon messages (keep stable)
-- single      : single-target blessing spell name
-- greater     : class-wide blessing spell name
-- icon        : fixed icon so we can draw other paladins' blessings too
ns.BLESSINGS = {
    { key = "MIGHT",      single = "Blessing of Might",      greater = "Greater Blessing of Might",      icon = ICON .. "Spell_Holy_FistOfJustice", greaterIcon = ICON .. "Spell_Holy_GreaterBlessingofKings" },
    { key = "WISDOM",     single = "Blessing of Wisdom",     greater = "Greater Blessing of Wisdom",     icon = ICON .. "Spell_Holy_SealOfWisdom", greaterIcon = ICON .. "Spell_Holy_GreaterBlessingofWisdom" },
    { key = "KINGS",      single = "Blessing of Kings",      greater = "Greater Blessing of Kings",      icon = ICON .. "Spell_Magic_MageArmor", greaterIcon = ICON .. "Spell_Magic_GreaterBlessingofKings" },
}

-- Rank-1 spell ids (same ids PallyPower uses): { single, greater }
local IDS = {
    MIGHT     = { 19740, 25782 },
    WISDOM    = { 19742, 25894 },
    KINGS     = { 20217, 25898 },
}
for _, b in ipairs(ns.BLESSINGS) do
    b.singleId, b.greaterId = IDS[b.key][1], IDS[b.key][2]
end

-- Icon for the spell you'll actually cast: the Greater icon for a Greater Blessing.
-- The client's own texture is used when it has one.
function ns.BlessIcon(key, spell)
    local b = ns.BY_KEY[key]
    if not b then return nil end
    if not spell or spell ~= b.greater then return b.icon end
    if not b.greaterTex then
        local t
        pcall(function()
            if C_Spell and C_Spell.GetSpellTexture then t = C_Spell.GetSpellTexture(b.greaterId)
            elseif GetSpellTexture then t = GetSpellTexture(b.greaterId) end
        end)
        b.greaterTex = t or b.greaterIcon
    end
    return b.greaterTex
end

ns.BY_KEY = {}      -- key -> blessing
ns.NAME2KEY = {}    -- buff / spell name -> key
for _, b in ipairs(ns.BLESSINGS) do
    ns.BY_KEY[b.key] = b
    ns.NAME2KEY[b.single] = b.key
    ns.NAME2KEY[b.greater] = b.key
end

-- Preference order per class, used by Auto-assign. First entries win.
ns.PREFS = {
    WARRIOR = { "MIGHT", "KINGS", "WISDOM" },
    ROGUE   = { "MIGHT", "KINGS", "WISDOM" },
    HUNTER  = { "KINGS", "WISDOM", "MIGHT" },
    MAGE    = { "WISDOM", "KINGS", "MIGHT" },
    WARLOCK = { "KINGS", "WISDOM", "MIGHT" },
    PRIEST  = { "WISDOM", "KINGS", "MIGHT" },
    DRUID   = { "WISDOM", "KINGS", "MIGHT" },
    SHAMAN  = { "WISDOM", "KINGS", "MIGHT" },
    PALADIN = { "WISDOM", "KINGS", "MIGHT" },
}

-- Auras. pp = PallyPower's aura number, so aura assignments sync with PallyPower users.
-- Forever reportedly removed Retribution and Sanctity Aura; they stay listed but only show up
-- for a paladin who actually knows them.
ns.AURAS = {
    { key = "DEVOTION",      name = "Devotion Aura",          id = 465,   pp = 1, icon = ICON .. "Spell_Holy_DevotionAura" },
    { key = "RETRIBUTION",   name = "Retribution Aura",       id = 7294,  pp = 2, icon = ICON .. "Spell_Holy_AuraOfLight" },
    { key = "CONCENTRATION", name = "Concentration Aura",     id = 19746, pp = 3, icon = ICON .. "Spell_Holy_MindSooth" },
    { key = "SHADOW",        name = "Shadow Resistance Aura", id = 19876, pp = 4, icon = ICON .. "Spell_Shadow_SealOfKings" },
    { key = "FROST",         name = "Frost Resistance Aura",  id = 19888, pp = 5, icon = ICON .. "Spell_Frost_WizardMark" },
    { key = "FIRE",          name = "Fire Resistance Aura",   id = 19891, pp = 6, icon = ICON .. "Spell_Fire_SealOfFire" },
    { key = "SANCTITY",      name = "Sanctity Aura",          id = 20218, pp = 7, icon = ICON .. "Spell_Holy_MindVision" },
    { key = "CRUSADER",      name = "Crusader Aura",          id = 32223, pp = 8, icon = ICON .. "Spell_Holy_CrusaderAura" },
}
ns.AURA_BY_KEY, ns.AURA_BY_PP = {}, {}
for _, a in ipairs(ns.AURAS) do ns.AURA_BY_KEY[a.key] = a; ns.AURA_BY_PP[a.pp] = a end
-- Auto-assign hands these out in order, one per paladin.
ns.AURA_PREFS = { "DEVOTION", "CONCENTRATION", "RETRIBUTION", "SANCTITY", "FIRE", "FROST", "SHADOW", "CRUSADER" }

ns.RF = { name = "Righteous Fury", id = 25780, icon = ICON .. "Spell_Holy_SealOfFury" }

-- Greater Blessing reagent
ns.REAGENT = { id = 21177, name = "Symbol of Kings" }

ns.VIGIL = { name = "Light's Vigil", icon = ICON .. "Spell_Holy_Restoration" }

-- Role guessing (spec-aware assignments). What each kind of player wants, best first.
-- Specs per class for Priorities, each with the role whose order it starts from (or its
-- own prefs). Classes with one row ("") are treated as one spec.
ns.SPECS = {
    WARRIOR = { { key = "ARMS", label = "Arms", role = "MELEE" }, { key = "FURY", label = "Fury", role = "MELEE" },
                { key = "PROTECTION", label = "Protection", role = "TANK" } },
    ROGUE   = { { key = "", label = "Rogue", role = "MELEE" } },
    HUNTER  = { { key = "", label = "Hunter", role = "RANGED" } },
    MAGE    = { { key = "", label = "Mage", role = "CASTER" } },
    WARLOCK = { { key = "", label = "Warlock", role = "CASTER", prefs = { "KINGS", "WISDOM", "MIGHT" } } },
    PRIEST  = { { key = "DISCIPLINE", label = "Discipline", role = "HEALER" }, { key = "HOLY", label = "Holy", role = "HEALER" },
                { key = "SHADOW", label = "Shadow", role = "CASTER" } },
    DRUID   = { { key = "BALANCE", label = "Balance", role = "CASTER" }, { key = "CAT", label = "Feral (Cat)", role = "MELEE" },
                { key = "BEAR", label = "Feral (Bear)", role = "TANK" }, { key = "RESTORATION", label = "Restoration", role = "HEALER" } },
    SHAMAN  = { { key = "ELEMENTAL", label = "Elemental", role = "CASTER" }, { key = "ENHANCEMENT", label = "Enhancement", role = "MELEE" },
                { key = "RESTORATION", label = "Restoration", role = "HEALER" } },
    PALADIN = { { key = "HOLY", label = "Holy", role = "HEALER" }, { key = "PROTECTION", label = "Protection", role = "TANK" },
                { key = "RETRIBUTION", label = "Retribution", role = "MELEE" } },
}

ns.ROLE_PREFS = {
    TANK   = { "KINGS", "MIGHT", "WISDOM" },
    MELEE  = { "MIGHT", "KINGS", "WISDOM" },
    RANGED = { "KINGS", "WISDOM", "MIGHT" },
    CASTER = { "WISDOM", "KINGS", "MIGHT" },
    HEALER = { "WISDOM", "KINGS", "MIGHT" },
}
ns.ROLE_LABEL = { TANK = "Tank", MELEE = "Melee", RANGED = "Ranged", CASTER = "Caster", HEALER = "Healer" }

-- Short "hand" blessings. A paladin can only have one blessing on a player, so casting one of
-- these replaces your normal blessing on them. Smart Buff won't overwrite them while they run,
-- and re-blesses that player first once they end.
ns.HAND = {
    ["Blessing of Freedom"]    = true,
    ["Blessing of Protection"] = true,
    ["Blessing of Sacrifice"]  = true,
}
ns.HAND_IDS = { 1044, 1022, 6940 }   -- Freedom, Protection, Sacrifice (for other languages)
ns.REBLESS_WINDOW = 120   -- seconds after a hand blessing during which that player is re-blessed first

-- Oath of Light: single target, 5 minutes, one target per paladin.
-- Kept apart from the class blessings; each paladin picks one player for it.
ns.OATH = {
    id       = nil,   -- set once found on an English client (Forever's own talent)
    name     = "Oath of Light",
    icon     = ICON .. "Spell_Holy_HolyBolt",  -- fallback; replaced by the real spell icon at runtime if found
    duration = 3600,
    warn     = 300,  -- seconds left before the bar starts warning
}

ns.DEFAULTS = {
    skin = "Blizzard",
    refresh = 300,   -- seconds remaining below which a blessing counts as "needs refresh"
    scale = 1,
    locked = false,
    compat = true,   -- speak PallyPower's "PLPWR" protocol alongside our own
    greaterMin = 2,
    override = {},        -- [paladin][player] = KEY   blessings set by hand for one player
    autoOverride = {},    -- [paladin][player] = KEY   set by spec-aware auto-assign
    requests = {},        -- [player] = { KEY, ... }   from "!bless want" or the Players tab
    roleOverride = {},    -- [player] = ROLE           role set by hand on the Players tab
    specs = {},           -- [player] = { name, role, t }  from inspect, kept 60 days
    auraAssign = {},      -- [paladin] = AURA KEY
    idleOath = true,
    rfReminder = true,    -- put Righteous Fury in Smart Buff while you're marked as tank
    reagentWarn = 20,     -- warn under this many Symbols of Kings (0 = off)
    selfCastWarned = false,
    chatRequests = true,  -- answer "!bless" chat commands
    showSolo = true,      -- bar shown solo / in a party / in a raid (battlegrounds are raids)
    showParty = true,
    showRaid = true,
    frameIcons = true,    -- big blessing icons on Blizzard's party / raid frames
    frameIconSize = 18,
    iconsLeft = false,
    frameIconClick = true,  -- click the blessing icon on a frame to cast it (works in combat)
    autoOath = true,      -- Oath of Light follows the tank
    collapsed = false,
    showMinimap = true,
    minimapAngle = 200,
    presets = {},    -- [name] = { [slot] = { [CLASS] = KEY } }
    assign = {},     -- [paladin][CLASS] = KEY
    oath = {},       -- [paladin] = target name (Oath of Light)
    pos = {},
    font = "Default",     -- LibSharedMedia font name, or the game's fonts
    specPrefs = {},       -- ["CLASS:SPEC"] = { KEY, KEY, KEY }  your own blessing order per spec
    barMode = "focus", -- new profiles start with the next action. Existing preferences are retained.
    rowHeight = 22,
    iconSize = 18,
    barAlpha = 0.85,      -- tracker row background opacity
    barClassNames = false, -- class names beside the class icons on the tracker
    hideEmptyClasses = false, -- Blessings tab: hide class columns with nobody in the group
    rcOpen = {},          -- ready check sections opened or closed by hand
}

-- Look: one theme for every window. Dark neutral panels, thin bronze edges, restrained gold.
local function C(hex, a)
    -- no alpha unless given, so unpack(color) can end a tooltip line's arguments
    return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255, a }
end
ns.STYLE = {
    font     = (STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"),   -- body text, client default
    head     = "Fonts\\FRIZQT__.TTF",                            -- headings
    num      = "Fonts\\ARIALN.TTF",                              -- counts and timers on icons
    bg       = C("141311", 0.98),   -- window background (nearly opaque, so the world doesn't show through)
    panel    = C("201E1A"),         -- content panels, buttons
    header   = C("242019"),         -- title bars, section headers
    cell     = C("171613", 0.9),     -- icon wells
    border   = C("51432B"),         -- thin bronze edges
    frame    = C("51432B"),
    gold     = C("FFD174"),         -- accent
    accent   = C("FFD174"),
    paladin  = { 0.96, 0.55, 0.73 },
    text     = C("E0DBD0"),
    dim      = C("B4A995"),
    -- status colours: one meaning each, in every window
    good     = C("9ECC88"),         -- active blessing, ready
    warn     = C("FFD174"),         -- expiring
    bad      = C("F58B73"),         -- your blessing missing
    other    = C("B89D67"),         -- another paladin's blessing missing
    off      = C("B4A995"),         -- dead or offline
    rowSel   = C("38301E"),         -- your row, selected
    rowMiss  = C("35231E"),         -- your blessing missing
    rowHover = C("2C2820"),
    rowAlt   = { 1, 1, 1, 0.025 },  -- alternate rows
}

