--[[
    Rank chains for group reminders.
    The client supplies the level each rank is learned. This list only says
    which spell ids belong to the same trainer line.
]]

local addonName, FBT = ...
FBT.SpellUpgrade = FBT.SpellUpgrade or {}
local NS = FBT.SpellUpgrade

if NS.disabled then
    return
end

local pairs = pairs
local ipairs = ipairs
local type = type

NS.CHAINS = {
    DRUID = {
        { key = "Healing Touch", ids = { 5185, 5186, 5187, 5188, 5189, 6778, 8903, 9758, 9888, 9889, 25297 } },
        { key = "Rejuvenation", ids = { 774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299 } },
        { key = "Regrowth", ids = { 8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858 } },
        { key = "Wrath", ids = { 5176, 5177, 5178, 5179, 5180, 6780, 8905, 9912 } },
        { key = "Entangling Roots", ids = { 339, 1062, 5195, 5196, 9852, 9853 } },
        { key = "Tranquility", ids = { 740, 8918, 9862, 9863 } },
        { key = "Moonfire", ids = { 8921, 8924, 8925, 8926, 8927, 8928, 8929, 9833, 9834, 9835 } },
        { key = "Starfire", ids = { 2912, 8949, 8950, 8951, 9875, 9876, 25298 } },
        { key = "Mark of the Wild", ids = { 1126, 5232, 6756, 5234, 8907, 9884, 9885 } },
        { key = "Thorns", ids = { 467, 782, 1075, 8914, 9756, 9910 } },
        { key = "Rebirth", ids = { 20484, 20739, 20742, 20747, 20748 } },
        { key = "Faerie Fire", ids = { 770, 778, 9749, 9907 } },
    },
    HUNTER = {
        { key = "Explosive Trap", ids = { 13813, 14316, 14317 } },
        { key = "Immolation Trap", ids = { 13795, 14302, 14303, 14304, 14305 } },
        { key = "Mongoose Bite", ids = { 1495, 14269, 14270, 14271 } },
        { key = "Multi-Shot", ids = { 2643, 14288, 14289, 14290, 25294 } },
        { key = "Raptor Strike", ids = { 2973, 14260, 14261, 14262, 14263, 14264, 14265, 14266 } },
        { key = "Serpent Sting", ids = { 1978, 13549, 13550, 13551, 13552, 13553, 13554, 13555, 25295 } },
        { key = "Arcane Shot", ids = { 3044, 14281, 14282, 14283, 14284, 14285, 14286, 14287 } },
        { key = "Mend Pet", ids = { 136, 3111, 3661, 3662, 13542, 13543, 13544 } },
        { key = "Hunter's Mark", ids = { 1130, 14323, 14324, 14325 } },
        { key = "Volley", ids = { 1510, 14294, 14295 } },
        { key = "Wing Clip", ids = { 2974, 14267, 14268 } },
        { key = "Scorpid Sting", ids = { 3043, 14275, 14276, 14277 } },
        { key = "Viper Sting", ids = { 3034, 14279, 14280 } },
    },
    MAGE = {
        { key = "Fire Blast", ids = { 2136, 2137, 2138, 8412, 8413, 10197, 10199 } },
        { key = "Fireball", ids = { 133, 143, 145, 3140, 8400, 8401, 8402, 10148, 10149, 10150, 10151, 25306 } },
        { key = "Flamestrike", ids = { 2120, 2121, 8422, 8423, 10215, 10216 } },
        { key = "Scorch", ids = { 2948, 8444, 8445, 8446, 10205, 10206, 10207 } },
        { key = "Blizzard", ids = { 10, 6141, 8427, 10185, 10186, 10187 } },
        { key = "Cone of Cold", ids = { 120, 8492, 10159, 10160, 10161 } },
        { key = "Frost Nova", ids = { 122, 865, 6131, 10230 } },
        { key = "Frostbolt", ids = { 116, 205, 837, 7322, 8406, 8407, 8408, 10179, 10180, 10181, 25304 } },
        { key = "Arcane Explosion", ids = { 1449, 8437, 8438, 8439, 10201, 10202 } },
        { key = "Arcane Missiles", ids = { 5143, 5144, 5145, 8416, 8417, 10211, 10212, 25345 } },
        { key = "Polymorph", ids = { 118, 12824, 12825, 12826 } },
        { key = "Arcane Intellect", ids = { 1459, 1460, 1461, 10156, 10157 } },
        { key = "Arcane Blast", ids = { 400574, 1239696, 1239697, 1239699, 1239700 } },
    },
    PALADIN = {
        { key = "Holy Light", ids = { 635, 639, 647, 1026, 1042, 3472, 10328, 10329, 25292 } },
        { key = "Flash of Light", ids = { 19750, 19939, 19940, 19941, 19942, 19943 } },
        { key = "Exorcism", ids = { 879, 5614, 5615, 10312, 10313, 10314 } },
        { key = "Hammer of Wrath", ids = { 24275, 24274, 24239 } },
        { key = "Holy Strike", ids = { 679, 678, 1866, 680, 2495, 5569, 10332, 10333 } },
        { key = "Blessing of Might", ids = { 19740, 19834, 19835, 19836, 19837, 19838, 25291 } },
        { key = "Blessing of Wisdom", ids = { 19742, 19850, 19852, 19853, 19854, 25290 } },
        { key = "Seal of Righteousness", ids = { 21084, 20287, 20288, 20289, 20290, 20291, 20292, 20293 } },
        { key = "Seal of the Crusader", ids = { 21082, 20162, 20305, 20306, 20307 } },
    },
    PRIEST = {
        { key = "Flash Heal", ids = { 2061, 9472, 9473, 9474, 10915, 10916, 10917, 25233 } },
        { key = "Renew", ids = { 139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315, 25221 } },
        { key = "Power Word: Shield", ids = { 17, 592, 600, 3747, 6065, 6066, 10898, 10899, 10900, 10901, 25217 } },
        { key = "Holy Fire", ids = { 14914, 15262, 15263, 15264, 15265, 15266, 15267, 15261 } },
        { key = "Smite", ids = { 585, 591, 598, 984, 1004, 6060, 10933, 10934, 25363 } },
        { key = "Greater Heal", ids = { 2060, 10963, 10964, 10965, 25314, 25210 } },
        { key = "Prayer of Healing", ids = { 596, 996, 10960, 10961, 25316 } },
        { key = "Lesser Heal", ids = { 2050, 2052, 2053 } },
        { key = "Heal", ids = { 2054, 2055, 6063, 6064 } },
        { key = "Mind Blast", ids = { 8092, 8102, 8103, 8104, 8105, 8106, 10945, 10946, 10947, 25372 } },
        { key = "Shadow Word: Pain", ids = { 589, 594, 970, 992, 2767, 10892, 10893, 10894, 25367 } },
        { key = "Power Word: Fortitude", ids = { 1243, 1244, 1245, 2791, 10937, 10938 } },
        { key = "Prayer of Mending", ids = { 401859, 1240826, 1240827 } },
    },
    ROGUE = {
        { key = "Sinister Strike", ids = { 1752, 1757, 1758, 1759, 1760, 8621, 11293, 11294 } },
        { key = "Eviscerate", ids = { 2098, 6760, 6761, 6762, 8623, 8624, 11299, 11300, 31016 } },
        { key = "Backstab", ids = { 53, 2589, 2590, 2591, 8721, 11279, 11280, 11281, 25300 } },
        { key = "Gouge", ids = { 1776, 1777, 8629, 11285, 11286 } },
        { key = "Garrote", ids = { 703, 8631, 8632, 8633, 11289, 11290 } },
        { key = "Rupture", ids = { 1943, 8639, 8640, 11273, 11274, 11275 } },
        { key = "Ambush", ids = { 8676, 8724, 8725, 11267, 11268, 11269 } },
        { key = "Sap", ids = { 6770, 2070, 11297 } },
        { key = "Kick", ids = { 1766, 1767, 1768, 1769 } },
    },
    SHAMAN = {
        { key = "Lightning Bolt", ids = { 403, 529, 548, 915, 943, 6041, 10391, 10392, 15207, 15208, 25448 } },
        { key = "Chain Lightning", ids = { 421, 930, 2860, 10605, 25439 } },
        { key = "Healing Wave", ids = { 331, 332, 547, 913, 939, 959, 8005, 10395, 10396, 25357, 25391 } },
        { key = "Lesser Healing Wave", ids = { 8004, 8008, 8010, 10466, 10467, 10468 } },
        { key = "Chain Heal", ids = { 1064, 10622, 10623, 25422 } },
        { key = "Earth Shock", ids = { 8042, 8044, 8045, 8046, 10412, 10413, 10414 } },
        { key = "Flame Shock", ids = { 8050, 8052, 8053, 10447, 10448, 29228 } },
        { key = "Frost Shock", ids = { 8056, 8058, 10472, 10473 } },
        { key = "Lightning Shield", ids = { 324, 325, 905, 945, 8134, 10431, 10432 } },
    },
    WARLOCK = {
        { key = "Shadow Bolt", ids = { 686, 695, 705, 1088, 1106, 7641, 11659, 11660, 11661, 25307 } },
        { key = "Immolate", ids = { 348, 707, 1094, 2941, 11665, 11667, 11668, 25309 } },
        { key = "Corruption", ids = { 172, 6222, 6223, 7648, 11671, 11672, 25311 } },
        { key = "Curse of Agony", ids = { 980, 1014, 6217, 11711, 11712, 11713 } },
        { key = "Drain Life", ids = { 689, 699, 709, 7651, 11699, 11700 } },
        { key = "Searing Pain", ids = { 5676, 17919, 17920, 17921, 17922, 17923 } },
        { key = "Rain of Fire", ids = { 5740, 6219, 11677, 11678 } },
        { key = "Fear", ids = { 5782, 6213, 6215 } },
        { key = "Curse of the Elements", ids = { 440892, 1311676, 1311677, 1311680 } },
    },
    WARRIOR = {
        { key = "Heroic Strike", ids = { 78, 284, 285, 1608, 11564, 11565, 11566, 11567, 25286 } },
        { key = "Rend", ids = { 772, 6546, 6547, 6548, 11572, 11573, 11574 } },
        { key = "Battle Shout", ids = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 } },
        { key = "Thunder Clap", ids = { 6343, 8198, 8204, 8205, 11580, 11581 } },
        { key = "Sunder Armor", ids = { 7386, 7405, 8380, 11596, 11597 } },
        { key = "Overpower", ids = { 7384, 7887, 11584, 11585 } },
        { key = "Execute", ids = { 5308, 20658, 20660, 20661, 20662 } },
        { key = "Cleave", ids = { 845, 7369, 11608, 11609, 20569 } },
        { key = "Hamstring", ids = { 1715, 7372, 7373 } },
        { key = "Slam", ids = { 1464, 8820, 11604, 11605 } },
    },
}

function NS.BuildRankIndex()
    local index = {}
    for classToken, lines in pairs(NS.CHAINS) do
        for _, line in ipairs(lines) do
            if line.key and line.ids and #line.ids > 1 then
                local chainKey = classToken .. ":" .. line.key
                for position, spellID in ipairs(line.ids) do
                    if type(spellID) == "number" and not index[spellID] then
                        index[spellID] = {
                            classToken = classToken,
                            key = line.key,
                            chainKey = chainKey,
                            ids = line.ids,
                            position = position,
                            fallbackRank = "Rank " .. position,
                        }
                    end
                end
            end
        end
    end
    NS.rankIndex = index
end
