"""Append tools/skillup_patch.lua to an installed SkillUp Forever, so its routes count disenchant value.

Run again after every SkillUp update (an update overwrites the file; /prof debug says whether the patch is applied).
Running it on a patched copy replaces the old block, so it's safe to repeat.

    python3 tools/patch_skillup.py [path to the SkillUpForever addon folder]
"""
import pathlib
import sys

DEFAULT = "/Applications/World of Warcraft/_forever_/Interface/AddOns/SkillUpForever"
MARKER = "-- Profit patch:"

addon = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else DEFAULT)
target = addon / "Integrations" / "Prices.lua"
block = (pathlib.Path(__file__).parent / "skillup_patch.lua").read_text()
with target.open(newline="") as f:  # keep its line endings (CRLF)
    text = f.read()
nl = "\r\n" if "\r\n" in text else "\n"
if "function ns.CraftCost(" not in text or "function ns.RecipeOutput(" not in text:
    sys.exit(f"{target}: ns.CraftCost or ns.RecipeOutput is gone, so the patch needs updating for this SkillUp version")
old = text.find(nl + MARKER)
if old >= 0:
    text = text[:old]
with target.open("w", newline="") as out:
    out.write(text.rstrip("\r\n") + nl + nl + block.replace("\n", nl))
print(("Replaced" if old >= 0 else "Applied") + f" the patch in {target}. /reload in game.")
