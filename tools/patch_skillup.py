"""Append Profit's local patches to an installed SkillUp Forever: tools/skillup_patch.lua, so its routes count
disenchant value, and tools/skillup_detailsbar_patch.lua, so the thresholds bar on the recipe isn't hidden by mistake.

Run again after every SkillUp update (an update overwrites the files; /prof debug says whether the disenchant patch
is applied). Running it on a patched copy replaces the old blocks, so it's safe to repeat.

    python3 tools/patch_skillup.py [path to the SkillUpForever addon folder]
"""
import pathlib
import sys

DEFAULT = "/Applications/World of Warcraft/_forever_/Interface/AddOns/SkillUpForever"
MARKER = "-- Profit patch:"
# (file in SkillUp, patch block, what the block relies on in that file)
PATCHES = [
    ("Integrations/Prices.lua", "skillup_patch.lua", ["function ns.CraftCost(", "function ns.RecipeOutput("]),
    ("UI/DetailsBar.lua", "skillup_detailsbar_patch.lua", ["local function Refresh()", "function ns.AttachDetailsBar("]),
]

addon = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else DEFAULT)
for name, patch, needs in PATCHES:
    target = addon / name
    block = (pathlib.Path(__file__).parent / patch).read_text()
    with target.open(newline="") as f:  # keep its line endings (CRLF)
        text = f.read()
    nl = "\r\n" if "\r\n" in text else "\n"
    missing = [n for n in needs if n not in text]
    if missing:
        sys.exit(f"{target}: {', '.join(missing)} is gone, so {patch} needs updating for this SkillUp version")
    old = text.find(nl + MARKER)
    if old >= 0:
        text = text[:old]
    with target.open("w", newline="") as out:
        out.write(text.rstrip("\r\n") + nl + nl + block.replace("\n", nl))
    print(("Replaced" if old >= 0 else "Applied") + f" {patch} in {target}.")
print("/reload in game.")
