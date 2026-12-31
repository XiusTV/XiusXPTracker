--[[
    Xius Buff Tracker — WoW: Forever Buff, Consumable, Weapon, Pet & Reagent Catalog
    All spell/item/enchant IDs verified for WoW: Forever.
]]

local _, FBT = ...
local ns = FBT.BuffTracker
local Data = ns.Data

Data.CATEGORIES = {
    { key = "raid",       label = "Raid & Group Buffs" },
    { key = "presence",   label = "Presence & Auras" },
    { key = "self",       label = "Class & Self Buffs" },
    { key = "pet",        label = "Pets" },
    { key = "consumable", label = "Consumables & Weapons" },
    { key = "utility",    label = "Utility & Reagents" },
}

-- Paladin blessing choices (highest rank first)
Data.PALADIN_BLESSINGS = {
    might = {
        label = "Blessing of Might",
        ranks = { 25291, 19838, 19837, 19836, 19835, 19834, 19740 },
        groupCast = { { spellID = 25916, reagent = 21177 }, { spellID = 25782, reagent = 21177 } },
    },
    wisdom = {
        label = "Blessing of Wisdom",
        ranks = { 25290, 19854, 19853, 19852, 19850, 19742 },
        groupCast = { { spellID = 25918, reagent = 21177 }, { spellID = 25894, reagent = 21177 } },
    },
    kings = {
        label = "Blessing of Kings",
        ranks = { 20217 },
        groupCast = { { spellID = 25898, reagent = 21177 } },
    },
}

Data.ALL_BLESSING_AURAS = {
    25291, 19838, 19837, 19836, 19835, 19834, 19740, 25916, 25782,
    25290, 19854, 19853, 19852, 19850, 19742, 25918, 25894,
    20217, 25898,
}

-- Paladin aura choices
Data.PALADIN_AURAS = {
    devotion      = { label = "Devotion Aura",          ranks = { 10293, 10292, 1032, 10291, 643, 10290, 465 } },
    retribution   = { label = "Retribution Aura",       ranks = { 10301, 10300, 10299, 10298, 7294 } },
    concentration = { label = "Concentration Aura",     ranks = { 19746 } },
    sanctity      = { label = "Sanctity Aura",          ranks = { 20218 } },
    shadow        = { label = "Shadow Resistance Aura", ranks = { 19896, 19895, 19876 } },
    frost         = { label = "Frost Resistance Aura",  ranks = { 19898, 19897, 19888 } },
    fire          = { label = "Fire Resistance Aura",   ranks = { 19900, 19899, 19891 } },
}

Data.ALL_PALADIN_AURA_IDS = {}
for _, info in pairs(Data.PALADIN_AURAS) do
    for i = 1, #info.ranks do
        Data.ALL_PALADIN_AURA_IDS[#Data.ALL_PALADIN_AURA_IDS + 1] = info.ranks[i]
    end
end

-- Mage armors
Data.MAGE_ARMORS = {
    ice  = { label = "Ice / Frost Armor", ranks = { 10220, 10219, 7320, 7302, 7301, 7300, 168 } },
    mage = { label = "Mage Armor",        ranks = { 22783, 22782, 6117 } },
}

Data.ALL_MAGE_ARMOR_IDS = { 10220, 10219, 7320, 7302, 7301, 7300, 168, 22783, 22782, 6117 }

-- Shaman weapon imbues
Data.SHAMAN_IMBUES = {
    windfury    = { label = "Windfury Weapon",    ranks = { 16362, 10486, 8235, 8232 } },
    flametongue = { label = "Flametongue Weapon", ranks = { 16342, 16341, 16339, 8030, 8027, 8024 } },
    rockbiter   = { label = "Rockbiter Weapon",   ranks = { 16316, 16315, 16314, 10399, 8019, 8018, 8017 } },
    frostbrand  = { label = "Frostbrand Weapon",  ranks = { 16356, 16355, 10456, 8038, 8033 } },
}

Data.SHAMAN_IMBUE_ENCHANTS = {
    [29]=true,[6]=true,[1]=true,[503]=true,[1663]=true,[683]=true,[1664]=true,
    [5]=true,[4]=true,[3]=true,[523]=true,[1665]=true,[1666]=true,
    [2]=true,[12]=true,[524]=true,[1667]=true,[1668]=true,
    [283]=true,[284]=true,[525]=true,[1669]=true,
    [7566]=true,[7567]=true,[7568]=true,[7569]=true,
}

-- Rogue poisons (highest rank item first)
Data.ROGUE_POISONS = {
    [8679]  = { label = "Instant Poison",      items = { 8928, 8927, 8926, 6950, 6949, 6947 }, enchants = { 323, 324, 325, 623, 624, 625 } },
    [2823]  = { label = "Deadly Poison",       items = { 20844, 8985, 8984, 2893, 2892 },      enchants = { 7, 8, 626, 627, 2630 } },
    [13219] = { label = "Wound Poison",        items = { 10922, 10921, 10920, 10918 },         enchants = { 703, 704, 705, 706 } },
    [3408]  = { label = "Crippling Poison",    items = { 3776, 3775 },                         enchants = { 22, 603 } },
    [5761]  = { label = "Mind-numbing Poison", items = { 9186, 6951, 5237 },                   enchants = { 35, 23, 643 } },
}

Data.POISON_ENCHANT_SET = {}
for _, p in pairs(Data.ROGUE_POISONS) do
    for i = 1, #p.enchants do
        Data.POISON_ENCHANT_SET[p.enchants[i]] = true
    end
end

-- Warlock summon spells (ordered by solo/group priority)
Data.WARLOCK_DEMONS = { 697, 691, 688, 712, 713 } -- Voidwalker, Felhunter, Imp, Succubus, Incubus

-- Consumable item lists (ordered highest/preferred first)
Data.CONSUMABLES = {
    flask = {
        items = { 274276, 274275, 274274, 274273, 13512, 13510, 13511, 13513 },
        auras = { 17626, 17627, 17628, 17629, 1293740, 1293741, 1293742, 1293743, 17624 },
    },
    food = {
        items = {
            287974, 287973, 286152, 274976, 274971, 267341, 263512, 263509,
            250081, 250080, 250079, 250078, 250077, 250076, 250075, 250074,
            250073, 250072, 250071, 250070, 250069, 250068, 250067, 250066, 250065,
            249876, 249875, 249874, 249873, 249872, 249871,
            249870, 249869, 249868, 249867, 249866, 249865,
            238638, 206177, 21217, 21072, 21023, 20452, 20074, 18254, 18045,
            13935, 13934, 13933, 13932, 13931, 13929, 13928, 13927, 13851,
            13813, 13810, 12224, 12218, 12216, 12215, 12214, 12213, 12212, 12210, 12209,
            11950, 6887, 5095, 3729, 3728, 3727, 3726, 3666, 3665, 3664, 3663, 3662,
            2888, 2687, 2685, 2684, 2683, 2682, 2681, 2680, 1082, 1017, 733, 724,
        },
        auras = {
            1248406, 1248420, 1248421, 1248422, 1302064, 1249519, 1249520, 1249521,
            1249523, 1319310, 1225779, 1248688, 1294007, 1249907, 1249926, 1249927,
            1302310, 1302308, 1302217, 1302311, 1302312, 1295720,
            19705, 19706, 19708, 19709, 19710, 19711, 24799, 24800, 25694,
            22730, 18192, 18194, 18222, 25661, 18191, 18125, 18141,
        },
        auraName = "Well Fed",
        iconFallback = 136000,
    },
    elixir = {
        items = {
            20004, 13454, 13452, 13453, 9088, 250328, 250329, 250333, 250335, 250336,
            250337, 250338, 250341, 250343, 250347, 250348, 250350, 250351,
            13445, 9264, 20007, 21546, 9187, 9206, 9155, 9179, 250332, 250334,
            250346, 250349, 250354, 13447, 8951, 17708, 217398, 8949, 3826,
            3825, 3391, 3390, 6373, 3389, 3388, 12820, 12451, 12460,
        },
        -- Forever custom elixir aura IDs (verified from Forever 1.60.1)
        auras = {
            1250889, 1250918, 1250920, 1250925, 1250926, 1250928, 1250931, 1250932,
            1250940, 1250941, 1250948, 1250972, 1250978, 1250979, 1250981, 1250984,
            1250985, 1250986, 1250989,
        },
    },
    -- Forever custom scroll / consumable buff aura IDs
    scroll = {
        auras = { 1302310, 1302308, 1302217, 1302311, 1302312, 1295720 },
    },
    weapon = {
        -- Oils work on any weapon; sharpening stones require edged; weightstones require blunt.
        any = { 23123, 20749, 20748, 20750, 20747, 20746, 20745, 20744, 18262, 23122, 3824, 3829 },
        edged = { 12404, 7964, 2871, 2863, 2862 },
        blunt = { 12643, 7965, 3241, 3240, 3239 },
    },
    -- Magical Awareness (1297774) lasts 2 hours and is required to loot Motes of Unstable Magic.
    -- Alliance: Arcane Censer. Horde: Elemental Attractor. Both items cast the same buff.
    unstableMagic = {
        items = { 275730, 281371 },
        auras = { 1297774 },
        auraName = "Magical Awareness",
        iconFallback = 971283,
    },
}

Data.EDGED_SUBCLASSES = { [0]=true, [1]=true, [6]=true, [7]=true, [8]=true, [15]=true }
Data.BLUNT_SUBCLASSES = { [4]=true, [5]=true, [10]=true, [13]=true }

-- Class vendor reagents (highest rank first)
Data.REAGENTS = {
    { key = "arcanePowder",  class = "MAGE",    warnBelow = 20, ranks = { { item = 17020, icon = 133848, spells = { 23028 } } } },
    { key = "teleportRune",  class = "MAGE",    warnBelow = 3,  ranks = { { item = 17031, icon = 134419, spells = { 3561, 3562, 3563, 3565, 3566, 3567, 1297659 } } } },
    { key = "portalRune",    class = "MAGE",    warnBelow = 3,  ranks = { { item = 17032, icon = 134421, spells = { 10059, 11416, 11417, 11418, 11419, 11420 } } } },
    { key = "prayerCandle",  class = "PRIEST",  warnBelow = 20, ranks = {
        { item = 17029, icon = 133751, spells = { 21564, 27681, 27683 } },
        { item = 17028, icon = 133752, spells = { 21562 } },
    } },
    { key = "wildReagent",   class = "DRUID",   warnBelow = 20, ranks = {
        { item = 17026, icon = 134412, spells = { 21850 } },
        { item = 17021, icon = 133749, spells = { 21849 } },
    } },
    { key = "symbolOfKings", class = "PALADIN", warnBelow = 20, ranks = { { item = 21177, icon = 134471, spells = { 25782, 25916, 25894, 25918, 25898 } } } },
    { key = "ankh",          class = "SHAMAN",  warnBelow = 3,  ranks = { { item = 17030, icon = 133439, spells = { 20608 } } } },
    { key = "flashPowder",   class = "ROGUE",   warnBelow = 10, ranks = { { item = 5140,  icon = 134387, spells = { 1856, 1857, 27617, 457437, 1285372 } } } },
}

-- Minimap tracking spells
Data.TRACKING_SPELLS = {
    2383, 2580, 2481, 1494, 19883, 19884, 19878, 19880, 19882, 19879, 19885, 5502, 5500,
}

-- Master ordered buff definitions
Data.BUFFS = {
    -- RAID / GROUP BUFFS
    {
        key = "intellect",
        category = "raid",
        name = "Arcane Intellect",
        label = "INT",
        class = "MAGE",
        icon = 135932,
        auraIDs = { 10157, 10156, 1461, 1460, 1459, 23028 },
        castRanks = { 10157, 10156, 1461, 1460, 1459 },
        groupCast = { { spellID = 23028, reagent = 17020 } },
        groupBuff = true,
    },
    {
        key = "fortitude",
        category = "raid",
        name = "Power Word: Fortitude",
        label = "FORT",
        class = "PRIEST",
        icon = 135987,
        auraIDs = { 10938, 10937, 2791, 1245, 1244, 1243, 21564, 21562 },
        castRanks = { 10938, 10937, 2791, 1245, 1244, 1243 },
        groupCast = { { spellID = 21564, reagent = 17029 }, { spellID = 21562, reagent = 17028 } },
        groupBuff = true,
    },
    {
        key = "spirit",
        category = "raid",
        name = "Divine Spirit",
        label = "SPIRIT",
        class = "PRIEST",
        icon = 135898,
        auraIDs = { 27841, 14819, 14818, 14752, 27681 },
        castRanks = { 27841, 14819, 14818, 14752 },
        groupCast = { { spellID = 27681, reagent = 17029 } },
        groupBuff = true,
    },
    {
        key = "shadowProtection",
        category = "raid",
        name = "Shadow Protection",
        label = "SHAD",
        class = "PRIEST",
        icon = 136121,
        auraIDs = { 10958, 10957, 976, 27683 },
        castRanks = { 10958, 10957, 976 },
        groupCast = { { spellID = 27683, reagent = 17029 } },
        groupBuff = true,
        defaultEnabled = false,
    },
    {
        key = "motw",
        category = "raid",
        name = "Mark of the Wild",
        label = "MOTW",
        class = "DRUID",
        icon = 136078,
        auraIDs = { 9885, 9884, 8907, 5234, 6756, 5232, 1126, 21850, 21849 },
        castRanks = { 9885, 9884, 8907, 5234, 6756, 5232, 1126 },
        groupCast = { { spellID = 21850, reagent = 17026 }, { spellID = 21849, reagent = 17021 } },
        groupBuff = true,
    },
    {
        key = "battleShout",
        category = "raid",
        name = "Battle Shout",
        label = "SHOUT",
        class = "WARRIOR",
        icon = 132333,
        auraIDs = { 25289, 11551, 11550, 11549, 6192, 5242, 6673 },
        castRanks = { 25289, 11551, 11550, 11549, 6192, 5242, 6673 },
        selfCastOnly = true,
        shortBuff = true,
    },
    {
        key = "paladinBlessing",
        category = "raid",
        name = "Paladin Blessing",
        label = "BLESS",
        class = "PALADIN",
        icon = 135906,
        kind = "blessing",
        groupBuff = true,
    },

    -- PRESENCE & AURAS
    {
        key = "paladinAura",
        category = "presence",
        name = "Paladin Aura",
        label = "AURA",
        class = "PALADIN",
        icon = 135893,
        kind = "paladinAura",
    },
    {
        key = "soulstone",
        category = "presence",
        name = "Soulstone",
        label = "SS",
        class = "WARLOCK",
        icon = 136210,
        kind = "soulstone",
        auraIDs = { 20765, 20764, 20763, 20762, 20707 },
        items = { 16896, 16895, 16893, 16892, 5232 },
        createRanks = { 20757, 20756, 20755, 20752, 693 },
    },

    -- CLASS & SELF BUFFS
    {
        key = "mageArmor",
        category = "self",
        name = "Mage / Ice Armor",
        label = "ARMOR",
        class = "MAGE",
        icon = 135843,
        kind = "mageArmor",
    },
    {
        key = "innerFire",
        category = "self",
        name = "Inner Fire",
        label = "FIRE",
        class = "PRIEST",
        icon = 135926,
        auraIDs = { 10952, 10951, 1006, 602, 7128, 588 },
        castRanks = { 10952, 10951, 1006, 602, 7128, 588 },
    },
    {
        key = "shadowform",
        category = "self",
        name = "Shadowform",
        label = "FORM",
        class = "PRIEST",
        icon = 136200,
        auraIDs = { 15473 },
        castRanks = { 15473 },
        noExpiry = true,
    },
    {
        key = "warlockArmor",
        category = "self",
        name = "Demon Armor / Skin",
        label = "ARMOR",
        class = "WARLOCK",
        icon = 136185,
        auraIDs = { 11735, 11734, 11733, 1086, 706, 696, 687 },
        castRanks = { 11735, 11734, 11733, 1086, 706, 696, 687 },
    },
    {
        key = "hunterAspect",
        category = "self",
        name = "Hunter Aspect",
        label = "ASPECT",
        class = "HUNTER",
        icon = 136076,
        auraIDs = { 25296, 14322, 14321, 14320, 14319, 14318, 13165, 13163, 20190, 20043, 1299447, 1299446, 1299445, 13161, 5118, 13159 },
        castRanks = { 25296, 14322, 14321, 14320, 14319, 14318, 13165, 13163 },
        noExpiry = true,
    },
    {
        key = "trueshotAura",
        category = "self",
        name = "Trueshot Aura",
        label = "TRUE",
        class = "HUNTER",
        icon = 132329,
        auraIDs = { 20906, 20905, 19506, 1299348, 1299346 },
        castRanks = { 20906, 20905, 19506, 1299348, 1299346 },
    },
    {
        key = "shamanShield",
        category = "self",
        name = "Water / Lightning Shield",
        label = "SHIELD",
        class = "SHAMAN",
        icon = 136051,
        auraIDs = { 408510, 10432, 10431, 8134, 945, 905, 325, 324 },
        castRanks = { 408510, 10432, 10431, 8134, 945, 905, 325, 324 },
    },
    {
        key = "shamanImbue",
        category = "self",
        name = "Shaman Weapon Imbue",
        label = "IMBUE",
        class = "SHAMAN",
        icon = 136114,
        kind = "shamanImbue",
    },
    {
        key = "righteousFury",
        category = "self",
        name = "Righteous Fury",
        label = "FURY",
        class = "PALADIN",
        icon = 135962,
        auraIDs = { 25780 },
        castRanks = { 25780 },
        defaultEnabled = false,
    },
    {
        key = "thorns",
        category = "self",
        name = "Thorns",
        label = "THORNS",
        class = "DRUID",
        icon = 136104,
        auraIDs = { 9910, 9756, 8914, 1075, 782, 467 },
        castRanks = { 9910, 9756, 8914, 1075, 782, 467 },
    },
    {
        key = "roguePoisons",
        category = "self",
        name = "Rogue Poisons",
        label = "POISON",
        class = "ROGUE",
        icon = 132273,
        kind = "roguePoisons",
    },

    -- PETS
    {
        key = "hunterPet",
        category = "pet",
        name = "Hunter Pet",
        label = "PET",
        class = "HUNTER",
        icon = 132161,
        kind = "hunterPet",
    },
    {
        key = "warlockPet",
        category = "pet",
        name = "Warlock Demon",
        label = "DEMON",
        class = "WARLOCK",
        icon = 136218,
        kind = "warlockPet",
    },
    {
        key = "petPassive",
        category = "pet",
        name = "Pet on Passive",
        label = "PASSIVE",
        icon = 132311,
        kind = "petPassive",
    },

    -- CONSUMABLES & WEAPONS
    {
        key = "food",
        category = "consumable",
        name = "Well Fed (Food)",
        label = "FOOD",
        icon = 133943,
        kind = "consumable",
        consumableKey = "food",
    },
    {
        key = "flask",
        category = "consumable",
        name = "Flask",
        label = "FLASK",
        icon = 134821,
        kind = "consumable",
        consumableKey = "flask",
    },
    {
        key = "elixir",
        category = "consumable",
        name = "Elixir",
        label = "ELIXIR",
        icon = 134812,
        kind = "elixir",
    },
    {
        key = "weaponMH",
        category = "consumable",
        name = "Weapon Buff (MH)",
        label = "MH",
        icon = 134727,
        kind = "weaponBuff",
        slot = 16,
    },
    {
        key = "weaponOH",
        category = "consumable",
        name = "Weapon Buff (OH)",
        label = "OH",
        icon = 134727,
        kind = "weaponBuff",
        slot = 17,
    },
    {
        key = "healthstone",
        category = "consumable",
        name = "Healthstone",
        label = "HS",
        class = "WARLOCK",
        icon = 135230,
        kind = "conjureItem",
        items = { 9421, 19012, 19013, 5510, 19010, 19011, 5509, 19008, 19009, 5511, 19006, 19007, 5512, 19004, 19005 },
        createRanks = { 11730, 11729, 5699, 6202, 6201 },
    },
    {
        key = "manaGem",
        category = "consumable",
        name = "Mana Gem",
        label = "GEM",
        class = "MAGE",
        icon = 134128,
        kind = "conjureItem",
        items = { 8008, 8007, 5513, 5514 },
        createRanks = { 10054, 10053, 3552, 759 },
    },

    -- UTILITY & REAGENTS
    {
        key = "lowReagents",
        category = "utility",
        name = "Low Reagents",
        label = "REAG",
        icon = 133848,
        kind = "lowReagents",
    },
    {
        key = "repairGear",
        category = "utility",
        name = "Repair Gear",
        label = "REPAIR",
        icon = 136241,
        kind = "repairGear",
        defaultEnabled = false,
    },
    {
        key = "tracking",
        category = "utility",
        name = "Minimap Tracking",
        label = "TRACK",
        icon = 136025,
        kind = "tracking",
        defaultEnabled = true,
    },
    {
        key = "unstableMagic",
        category = "utility",
        name = "Unstable Magic",
        label = "MOTES",
        icon = 971283,
        kind = "consumable",
        consumableKey = "unstableMagic",
    },
}
