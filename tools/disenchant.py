"""Classic disenchant results, which are server loot tables and not in the client data.

The client's ItemDisenchantLoot table gives the brackets (item class, quality, item level range);
this gives what each bracket yields. Keyed by (quality, item class, bracket MinLevel) as in
ItemDisenchantLoot; each result is (chance %, min count, max count, item name).
Source: warcraft.wiki.gg/wiki/Disenchanting_tables (Classic rows), and Wowhead Forever's observed results
(the "Disenchanted from" lists of each material) where Forever differs. Its low rare brackets are still a guess.
"""

UNCOMMON, RARE, EPIC = 2, 3, 4
WEAPON, ARMOR = 2, 4

# Uncommon brackets: (min level, dust, dust counts, essence, essence counts, shard)
_UNCOMMON = [
    (5, "Strange Dust", (1, 2), "Lesser Magic Essence", (1, 2), None),
    (16, "Strange Dust", (2, 3), "Greater Magic Essence", (1, 2), "Small Glimmering Shard"),
    (21, "Strange Dust", (4, 6), "Lesser Astral Essence", (1, 2), "Small Glimmering Shard"),
    (26, "Soul Dust", (1, 2), "Greater Astral Essence", (1, 2), "Large Glimmering Shard"),
    (31, "Soul Dust", (2, 5), "Lesser Mystic Essence", (1, 2), "Small Glowing Shard"),
    (36, "Vision Dust", (1, 2), "Greater Mystic Essence", (1, 2), "Large Glowing Shard"),
    (41, "Vision Dust", (2, 5), "Lesser Nether Essence", (1, 2), "Small Radiant Shard"),
    (46, "Dream Dust", (1, 2), "Greater Nether Essence", (1, 2), "Large Radiant Shard"),
    (51, "Dream Dust", (2, 5), "Lesser Eternal Essence", (1, 2), "Small Brilliant Shard"),
    (56, "Illusion Dust", (1, 2), "Greater Eternal Essence", (1, 2), "Large Brilliant Shard"),
    (61, "Illusion Dust", (2, 5), "Greater Eternal Essence", (2, 3), "Large Brilliant Shard"),
]
# Forever: weapons of these brackets give this essence, not the Classic one armor still does
# (Wowhead Forever: 70 to 80% of each weapon's disenchants, over 5,000 in all, and never an Astral Essence).
_WEAPON_ESSENCE = {21: "Greater Magic Essence", 26: "Greater Magic Essence"}


def _uncommon_chances(cls, level):
    """(dust %, essence %, shard %). Armor is mostly dust, weapons mostly essence."""
    if level == 5:
        dust, essence, shard = 80, 20, 0
    elif level == 21:
        dust, essence, shard = 75, 15, 10
    elif level >= 51 and cls == WEAPON:
        return 22, 75, 3
    else:
        dust, essence, shard = 75, 20, 5
    return (dust, essence, shard) if cls == ARMOR else (essence, dust, shard)


TABLE = {}
for cls in (WEAPON, ARMOR):
    for level, dust, dust_n, essence, essence_n, shard in _UNCOMMON:
        d, e, s = _uncommon_chances(cls, level)
        if cls == WEAPON:
            essence = _WEAPON_ESSENCE.get(level, essence)
        results = [(d, *dust_n, dust), (e, *essence_n, essence)]
        if shard:
            results.append((s, 1, 1, shard))
        TABLE[(UNCOMMON, cls, level)] = results

    for level, shard in [(5, "Small Glimmering Shard"), (16, "Small Glimmering Shard"),
                         (21, "Small Glimmering Shard"), (26, "Large Glimmering Shard"),
                         (31, "Small Glowing Shard"), (36, "Large Glowing Shard"), (41, "Small Radiant Shard"),
                         (46, "Large Radiant Shard"), (51, "Small Brilliant Shard")]:
        TABLE[(RARE, cls, level)] = [(100, 1, 1, shard)]
    for level in (56, 61):
        TABLE[(RARE, cls, level)] = [(99.5, 1, 1, "Large Brilliant Shard"), (0.5, 1, 1, "Nexus Crystal")]

    TABLE[(EPIC, cls, 40)] = [(100, 2, 4, "Small Radiant Shard")]
    TABLE[(EPIC, cls, 46)] = [(100, 2, 4, "Large Radiant Shard")]
    TABLE[(EPIC, cls, 51)] = [(100, 2, 4, "Small Brilliant Shard")]
    TABLE[(EPIC, cls, 56)] = [(100, 1, 1, "Nexus Crystal")]
    TABLE[(EPIC, cls, 61)] = [(100, 1, 2, "Nexus Crystal")]

# Forever's own bracket, for its new low rares: no shard (Wowhead Forever: 78% and 22% of 768 disenchants).
TABLE[(RARE, ARMOR, 5)] = [(80, 2, 3, "Strange Dust"), (20, 2, 3, "Lesser Magic Essence")]
