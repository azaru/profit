# Profit

A WoW Forever addon to find the most profitable profession crafts, using Auctionator's
price data (`Auctionator.API.v1`) for materials and crafted items.

## Install (development)

Requires Auctionator. Link this repo into the client's AddOns folder; the link must be
named `Profit` to match `Profit.toc`:

```sh
ln -s "$PWD" "/Applications/World of Warcraft/_forever_/Interface/AddOns/Profit"
```

The minimap button uses LibDBIcon. Releases bundle it, but `Libs/` isn't committed, so a linked
copy needs the libraries fetched once (the same ones `.pkgmeta` lists):

```sh
W=https://repos.wowace.com/wow
mkdir -p Libs/LibStub Libs/CallbackHandler-1.0 Libs/LibDataBroker-1.1 Libs/LibDBIcon-1.0
curl -so Libs/LibStub/LibStub.lua $W/libstub/trunk/LibStub.lua
curl -so Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua $W/callbackhandler/trunk/CallbackHandler-1.0/CallbackHandler-1.0.lua
curl -so Libs/LibDataBroker-1.1/LibDataBroker-1.1.lua https://raw.githubusercontent.com/tekkub/libdatabroker-1-1/master/LibDataBroker-1.1.lua
for f in LibDBIcon-1.0.lua lib.xml; do curl -so Libs/LibDBIcon-1.0/$f $W/libdbicon-1-0/trunk/LibDBIcon-1.0/$f; done
```

In game, after an Auctionator scan:

- `/prof`: opens the window. Dropdowns pick the filter (Known only, the default / Known by my characters,
  which adds recipes your other characters on this realm and faction know, with their name in the Skill column
  and their skill for its color / Known + available, which adds what you can learn now in your professions: recipes a
  trainer teaches and patterns a vendor sells or that were in Auctionator's latest full scan, that your skill can
  learn / All recipes) and the profession (all, your main professions, i.e. the primary
  ones you have, or one profession); click a column to sort and a recipe for its breakdown;
  the breakdown opens with a Confidence score, 0 to 10 in red to green (also the Conf column), for how far to trust
  the batch's profit: how far the chance it sells is above the chance it needs to sell to break even. The chance is
  a guess by Stock (fast 90%, steady 70%, slow 40%, barely 10%, no AHledger data 60%), times 0.7 for a price from
  yesterday (0.5 older), 0.5 for an inflated price (not with Sell: Safe, which counts the usual price), 0.85 for a
  falling one (7-day median 15% under the 30-day) and 0.75 when your last one came back. Break-even is the loss if
  it doesn't sell (materials and deposit less the vendor price) over that loss plus the profit. A vendor sale is 10,
  no profit 0; what learning the recipe costs is listed with the reasons but not counted;
  clicking a recipe you know also opens it in your profession window. The Skill column shows
  where an unlearned recipe comes from (trainer, pattern or both; a pattern names where it comes from when
  Zockify says: vendor, drop, world drop or quest) and the skill to learn it, with a book when your
  skill is enough to learn it at its trainer (dim when not yet; the details say how much more skill it needs, and
  with the trainer's price recorded, how many crafts pay it back), and a coin when
  its pattern was on the auction house in Auctionator's latest full scan (quick or slow; saved as
  `ProfitDB.patternScan`, per realm and faction), and a dim coin when Auctionator saw it before but not in that
  scan; the details say which, when that scan was, and when the pattern was last seen.
  The **%** column is the profit as a share of the cost, for picking crafts on a small budget.
  With AHledger installed, the **Stock** column (sortable) is the days for what's listed of the crafted item,
  plus the batch you craft (one craft without a batch), to sell (`AHledgerAPI.GetPrice`'s quantity and sold per day, estimated from auctions gone
  between players' scans, so on the high side): green under 1 day, white under 3, yellow under 14, grey beyond
  (the limits are set in `/prof config`, saved as `ProfitDB.paceDays`); the details show both numbers.
  The details also show AHledger's usual price (median over 7 days, or 30 with that set in `/prof config`) and its 30-day range, in red
  when Auctionator's price is more than 50% above it (set in `/prof config`, `ProfitDB.highPricePct`), since a listing that high may not sell; in the list, a red
  **^** after Sells for, and Stock turns red (its pace was at the usual price; not with Sell: Safe, which counts
  at most the usual price). **Sell: Safe** (with AHledger)
  counts the auction house only for items that sell fast (green Stock), at the suggested price below (1c under Auctionator's lowest, capped at the usual price or, set in `/prof config` and saved as `ProfitDB.safePrice`, the lower of AHledger's 7 and 30 day medians, or its lowest price in 30 days), else the vendor price ("none" when vendors don't buy it), so sorting by Profit ranks low-risk crafts. For a
  craft sold on the auction house, the details say when its price is from a previous day (`GetAuctionAgeByItemID`:
  Auctionator keeps the last price after the listings are gone), and what's left if it doesn't sell: its vendor price, less the
  deposit (2.5% of the vendor price an hour, for Auctionator's auction duration: its 12, 24 and 48 hour
  settings are 2, 8 and 24 hours on this client).
  With AHledger, the details also say how long to post for: the shortest duration that runs through enough of
  the evening (19:00-01:00 realm time, `GetGameTime`), 2 hours of it for fast sellers (green Stock) and 4 for
  steady ones (white), since each hour costs the same deposit; for slower ones, to post fewer or vendor it.
  With Journalator installed, the details also show your own last sale of the crafted item and your last
  auction of it that came back (expired or cancelled), with their prices, over 90 days on this realm and faction.
  Journalator's logs don't price a return, so it's the posting it came from (`Journalator.Archiving.GetRange`,
  not part of Journalator's API, so it may break with a Journalator update). Under each material bought on the
  auction house, the details say what you paid for it on average over 90 days (Journalator's buyer invoices, any
  of your characters on the realm and faction), how many and the latest price. After the material's price, a mark says
  how far today's is from what you paid ("+25% paid"), green when cheaper and red when dearer, none within 5%; the
  materials' total has the same mark, for the materials you've bought before. Under Confidence, **Cost per craft**
  puts the two side by side: the batch's materials now, and the same route (what it makes, what it buys) with each
  auction material at what you paid on average, those you never bought at today's price.
  The details suggest a price to list at (`ns.SuggestedPrice`), the one Sell: Safe counts: 1c under the cheapest
  auction, capped at AHledger's price (the usual one, or as set for Sell: Safe) and at 1c under your last return
  from Journalator when that's under 7 days old (unless you sold at that price since); "vendor it" when that
  gets less than vendors pay. It never prices above the cheapest auction: AHledger's sales a day count relisted
  auctions, so they can't say how many cheaper ones would sell first.
  **Columns & details**, the second page of `/prof config`, hides any column of the Crafts tab but the recipe's
  name (its room goes to the name; `ProfitDB.hideColumns`), disenchanting as a whole, and any part of a recipe's
  details: Confidence, Cost per
  craft, the Profit, Will it sell?, Materials, Disenchant and Learn sections, and lines within them
  (`ProfitDB.hideDetails`). A list sorted by a hidden column sorts by Profit instead. **Filters**, the third
  page, lists each of the window's dropdowns, boxes and checkboxes (`ns.WindowControls`, shared with the window)
  with its choice, which it sets too, and whether the window shows it (`ProfitDB.hideControls`; the bars close up).
  A hidden control keeps its choice, so you set it there; a hidden search empties.
  The details read the same whatever Sell counts: under Sells, the other way to sell it (what vendors pay, or
  what the auction house gives after the cut), and Will it sell? for the auction house, saying when Sell counts
  no auction sale that it's for listing it anyway.
  **Other addons** in `/prof config`: AHledger, Journalator, SkillUp Forever and Forever Leveling BiS are all
  optional (`ns.Integrations`; code checks `ns.Uses(key)`), and each can be switched off while installed
  (`ProfitDB.off[key]`), leaving out what it adds. `/prof debug` says which are switched off.
  Recipe names are colored by skill-up chance at your skill; grey recipes are listed too,
  since they can still be profitable.
  Enchanters also get **Disenchant from AH**: gear Auctionator saw today (it keeps the prices of
  items no longer listed) that's worth more
  disenchanted than it costs, leaving out items above your Enchanting skill. **Gives** lists what
  each item disenchants into; with SkillUp Forever, the materials its Enchanting route still needs
  (its API's reagents, more than you hold) are in green. Clicking an item
  with the auction house open searches for it through Auctionator.
  The **Disenchant** tab (while disenchanting is shown in Options) is Crafts with each craft disenchanted and its
  materials sold on the auction house after the cut (Sell: Disenchant, `ns.Evaluate`): Profit, Gold/h (with the
  disenchanting's cast time, `ns.SellSeconds`), the batches, Profitable only, Stock and Confidence (from the main
  material, `ns.SaleItem`) all work as on Crafts. Every item is priced, whoever can disenchant it: the
  **Enchanting** column says what it needs and whether it binds on pickup or on equip, green when one of your
  characters can (`ns.WhoDisenchants`; for an item that binds on pickup, one who knows the recipe, since the
  crafter disenchants it), and its details say who. Its own Sell picks how the materials sell: **AH**, at their lowest auction, or **Safe**
  (with AHledger; `"desafe"`, `ns.DisenchantValue(itemID, true, count)`), each on the auction house only while
  what the batch gives sells fast, at no more than its usual price, and to vendors otherwise.
  With Forever Leveling BiS installed, tabs
  under the window switch between **Crafts** (all of the above) and **Upgrades**: every way to upgrade your
  characters' gear, buying it (gear Auctionator saw today) or crafting it, for each slot of each character. BiS
  scores only for the character logged in (its public API, `ForeverLevelingBiS_API.GetGain`), so each character's
  gains are scored a few seconds after it logs in, again when its gear, level or spec change, and for new auctions
  while the tab is open (only items not scored yet for the gear worn), and kept account-wide (`gearGains` in its `ProfitDB.characters` entry); other characters' gains are as of their
  last login, prices and crafters today's. **Gain** is BiS's score over what the character wears, **%** the gain as
  a share of what it replaces ("-" for an empty slot), **Per gold** the gain for each gold of the **Price** (the
  auction price, or what crafting it costs). **From** is "AH" or the crafter: the wearer first, then who knows
  the recipe, who still gets skill from it, the highest skill; colored by their skill, "(learn)" when they have to
  learn it; only the wearer for items that bind on pickup. Filters: the character, the slot, **Max gold**,
  **Known + available** (recipes a character can learn now: trainer or a pattern on sale, enough skill), **Best per
  slot** (the biggest gain, or the most per gold, in each character's slot; two different items for rings and
  trinkets; one for the hands, since a two-hander, a one-hander and an off hand are each scored against both hands: the path to the best gear or the best value), **Cheapest way** (for an item you can buy or craft, only
  the cheaper; crafting stays when it gives skill) and **Any armor type** (also armor lighter than the wearer's
  class: each item is scored with BiS's "Armor type: Class type" off and on, switching its saved setting,
  `ForeverLevelingBiSDB.classArmorOnly`, not part of its API, for the second call and putting it back, the
  player's setting first since BiS keeps the gear it compares with under it; hidden if that setting is gone). Hand items that only another of BiS's weapon setups holds (a two-hander, shield, held item or off-hand weapon) are left out for the setup the character has chosen in BiS (`GetSpec`): BiS judges those against what you wear, so a two-hander could show as a gain for a Protection warrior. Items with random suffixes get a row per suffix Auctionator saw today ("Item of the Bear"), each scored by BiS
  with that suffix (`GetGain` with a link carrying its bonus ID, from Auctionator's Forever suffix tables,
  `Auctionator.Utilities.SuffixBonusIDs` and `SuffixLabels`, not its API; where a label has two, the item's, the one with the higher gain; only for items the character can wear) and
  priced at its own (`gr:<itemID>:<label>`), kept as `"<itemID>:<label>"` in `gearGains`; crafting one, or without
  those tables, shows the item without a suffix ("(random)"), so the suffix adds to the gain. Point at an item for its tooltip; click it to search for it on the auction house, or to open a recipe you
  know. Filters are saved per character, like the rest of the window. Each tab keeps its own sort.
  The box at the top sets the batch for the whole list. With **Crafts**, every recipe gets that many
  crafts; with **Gold to spend**, each recipe gets as many crafts as its materials fit in that much gold;
  with **Gold to earn**, the fewest crafts that make that much profit (a **Crafts** column shows each
  recipe's: ">999" when it takes more crafts, "-" when it can't, e.g. it loses money; its details say why);
  with **Best batch** (no number), where to stop buying (`ns.BatchSteps`): it keeps buying as the cheaper auctions of
  its materials run out until one more craft would cost 10% more than the one before (a big price jump; set in
  `/prof config`, `ProfitDB.jumpPct`), or the next craft no longer pays, the details saying which, never past what
  your last scan listed and, selling on the auction house with AHledger, no more than sells in the Stock's steady days (3 by default; on the
  Disenchant tab, of the main material it gives). It
  needs the auctions of the materials (a full scan in Auctionator's slower mode, or Scan materials): with only their
  lowest price, or vendor materials, every size costs the same per craft and there's no best. Each recipe's details
  have **Batch sizes**: the sizes where a material gets dearer, what those crafts cost each and the profit up to
  there, the best in green and, in red, where a craft costs more than it sells for.
  A batch never needs more of a material than your last scan listed: Gold to spend stops there, Gold to earn
  and Crafts get no batch ("-" in the batch columns; the details say how many crafts the listed materials
  allow). **Profitable only** (bottom bar) hides the recipes without a batch or a profit, so with **Sell: Safe**
  it lists the low-risk crafts you can make now. **Skill-ups only** keeps the recipes that are orange, yellow
  or green for whoever crafts them (with Known by my characters, the character named in Skill), so with
  Profitable only it shows what levels each character at a profit. **Confident only** keeps the recipes with a
  Confidence of 7 or more (green). Materials cost what buying that many would. Profit,
  Cost, Sells for and Disenchant are for the whole batch (titled "Profit x20" or "Profit total"), or per
  craft ("Profit each"): right-click a column's title to switch it. Each batch mode remembers its own choice
  (in `ProfitCharDB.window.perCraft`); by default Cost is per craft with Gold to spend and Profit per craft
  with Gold to earn, since every batch there costs or makes about the amount in the box. **Time** is how
  long the batch takes. So sorting by Profit with Gold to
  spend shows what makes the most from your gold, and sorting by Time with Gold to earn the quickest way
  to make that much.
  **Shopping list** in a recipe's details replaces the Auctionator list "Profit: <recipe>" with the
  auction house materials for the selected recipe's batch. A material you can make
  is broken down into its own materials when making that many costs less than buying them, counting
  whole crafts (3 Bronze Bars take 2 smelts, so buying them can be cheaper); vendor materials are
  printed in chat. The crafted item is added last, with no quantity, so searching the list also
  refreshes its price.
  **Gold/h** is the batch's profit divided by its time: the cast times of the recipe and of the materials made along the way,
  plus 5 s for each recipe used (queued casts follow each other; switching recipe doesn't; "Seconds to switch
  recipe" in Options changes it, saved as `ProfitDB.switchSeconds`). **Master Chef ranks** in Options (the Legacy
  perk: a cooking craft has a 10% chance per rank of an extra item, saved as `ProfitDB.masterChef`) counts the extra
  items in cooking recipes' revenue, profit and Gold/h (`ns.Yield`), to see what the perk would earn before taking
  it; **Bartering ranks** (vendors 5% cheaper per rank, `ProfitDB.bartering`) lowers vendor materials and patterns.
  Cast
  times come from the game's spell data. Auction materials for the batch cost what buying that many
  would: Profit keeps every auction of each material it sees (saved as `ProfitDB.market`, per realm and
  faction) and walks them cheapest first, so one cheap listing no longer sets the price of the whole
  batch. It sees them in Auctionator's full scan when that reads every auction (on WoW Forever's auction
  house, "Use alternate slower scan mode by default" in Auctionator's Advanced options; the fast scan gets
  only each item's lowest price and total), when you select a material in Auctionator's search
  results, and with **Scan materials** below the list: with the auction house open, it searches each auction
  material of the listed recipes (and of the materials you can make) through Auctionator's search queue,
  one at a time, skipping items Auctionator has no price for. The details say which materials have only Auctionator's lowest price. Auctions seen before
  Auctionator's latest full scan that are below its lowest price are taken as gone. A red "!" means
  fewer were listed than the batch needs; the rest are priced at the dearest auction seen.
  Profit saves each character's professions, and the materials in its bags (at logout) and bank (at each bank
  visit), account-wide in `ProfitDB.characters["realm-faction"][name]`. The details say which of the batch's
  materials you already hold and on which character, and shopping lists leave them out; costs stay at market
  prices, since you could sell them instead. Mail isn't counted. A character's own saved variables can't be read
  from another, so each one shows up after it logs in once with this version (and opens its professions).
  The details start with the batch's profit, gold per hour, sale and materials (the same numbers as its row),
  then whether it sells (Stock, usual price, your own sales), then the materials per craft of that batch,
  disenchanting, and where to learn it when you don't know it.
  **Craft materials** on the Filters page of `/prof config`, which can add it to the window's bar too (saved as
  `ProfitDB.craftMode`, and named at the end of
  the window's status line) picks how materials you can make are handled, for Cost, Profit, Gold/h, the details and the shopping list:
  *cheapest* (the default) makes them when that costs less; *best gold/h* makes them only when that
  gives more gold per hour for the batch in the box, charging the time they take at the batch's own
  rate and re-picking until the rate stops improving (Dinkelbach's method); *fastest* buys
  everything. With a recipe that loses money, *best gold/h* picks like *cheapest*, and so it does with **Gold to
  earn** (`ns.SetEarning`): there a bigger batch turning to make a material made the profit leap past the gold to
  earn, so the fewest crafts reaching 5g could make 10g. *Best gold/h* rates a batch at
  the least a craft sells for (the suggested price after the cut or a vendor's, or nothing when Sell: Safe would
  count neither), whichever Sell is chosen, so Sell changes only what a batch sells for, never its materials or how
  many crafts a budget buys; and since a faster plan that pays more per hour at one price does at any higher one,
  *best gold/h* never gives less gold per hour than *cheapest*, whatever Sell is chosen.
- `/prof config`: Profit's options window (also the **Options** button in the window, a right-click on the minimap
  button, and a link in Options > AddOns > Profit; it's a window of its own because the game's options close the
  auction house, bags and other windows): how materials you can make are handled, seconds to switch recipe, **Forget saved auctions**
  (empties `ProfitDB.market` for this realm and faction), **Show disenchanting** (the Disenchant tab,
  Disenchant from AH and the details' disenchant lines; `ProfitDB.showDisenchant`), disenchant values in
  tooltips, the minimap button, and What's new, Export and Debug buttons. The window's filter, profession,
  where you sell, sort and batch box are kept per character (`ProfitCharDB.window`).
- `/prof top [count] [profession]`: most profitable known or learnable crafts, in chat
- `/prof path`: for a character with Enchanting and a crafting profession, SkillUp Forever's two routes (to the
  targets set on its route page) crossed into one step-by-step list, in a window with a row per step (profession, skill range, what to
  craft, and the details under it in grey): the other profession's crafts are
  disenchanted once Enchanting can, Enchanting's steps say how much of each material comes from those
  disenchants and how much to buy, and what's left over is listed. Each step names the materials SkillUp's route
  makes for it first (`API.SubComponents`), and the list says so when SkillUp gave only the first 25 recipes of a
  route. Needs SkillUp Forever (`API.Professions`); Profit plans no route itself
- `/prof <recipe name>`: learn level, cost, sale value after the auction house cut, vendor value, profit,
  and for green or better gear what it disenchants into and the disenchant profit (unless Show disenchanting
  is off in Options)
- `/prof export`: a string of your trainer, merchant and disenchant recordings to copy and share
- `/prof minimap`: show or hide the minimap button (click it to open the window, right-click for the options, drag to move it)
- `/prof tooltip`: show or hide what crafting an item costs now and the estimated disenchant value in item tooltips
  (on by default; hold Shift for the disenchant materials and their chances, and the craft's reagents and profit).
  The craft cost uses the cheapest recipe you know, or the cheapest of any (marked "not known") if you know none,
  with materials bought or made as the Craft setting says.
- `/prof rested`: each character's rested XP on this realm and faction, and the days until it's full (a level and a
  half). Saved while you play (`rested` in `ProfitDB.characters`); other characters' is worked out since they
  logged out, at 5% of a level per 8 hours if they logged out resting (an inn or a city) and a quarter of that if not.
  `/prof rested <0-5>` sets the Well Rested rank (the Legacy perk: 4% more rate and cap per rank) for every
  character, which the game doesn't tell addons (`ProfitDB.wellRested`)

In the game's Professions window, at the bottom of the recipe's details: how many crafts Create All makes (what your bags hold the materials
for) and about how long they take at the recipe's cast time. It counts down as you craft. On the right, what one
craft's materials cost now, bought or made as the Craft setting says.
- `/prof changelog`: what's new in each update (also shown once after updating)
- `/prof debug`: the client build, which game API each feature uses (MISSING if one is missing),
  and what's been detected and recorded; paste it into bug reports

Vendor-sold materials are priced at their vendor price; everything else uses Auctionator.
The addon reads your profession skills from your skill list, and which recipes you know
each time you open a profession window.

## Recipe data

`export/recipes.json` (and the addon's `Data/*.lua`) is generated from the WoW Forever client's DB2 tables, downloaded as CSV
from [wago.tools](https://wago.tools). Regenerate it after each new client build:

```sh
python3 tools/build_recipes.py            # latest Forever build on wago.tools
python3 tools/build_recipes.py --build 1.60.1.70124
```

Tables are cached in `tools/.cache/<build>/`; pass `--refresh` to re-download.

Server hotfixes (Blizzard's hotfix posts) don't reach the tables until a later build, so
`tools/hotfixes.py` keeps them by hand and the build applies them. The build says when the
client data has caught up, so the entry can be removed. In game, Profit also takes what the game itself
says over its data, since hotfixes reach the game's cache first: vendor sell prices of items the game has
loaded (`ns.SellValue`, saved in `ProfitDB.liveSell` while they differ), and the materials and items made of
recipes you know, read from the profession window (`C_TradeSkillUI.GetRecipeSchematic`, saved in
`ProfitDB.liveRecipes` and used in place of the data's until it agrees). A game build newer than the data's
prints a warning once; `/prof debug` counts what came from the game.

Each recipe records what it makes (and how many), its materials, required tools and
crafting station, its skill-up range, and `sources`: every way to learn it. A recipe can
have several (e.g. `["trainer", "item"]`: taught by a trainer, or learned from a pattern
bought at the auction house).

| Source | Meaning |
|---|---|
| `trainer` | Seen at a trainer in game (see below) or listed by Zockify, with the skill needed to learn it when known; also recipes learned automatically with the profession (skill 1) |
| `item` | Taught by a recipe item (listed in `recipe_items`, with the skill needed to learn it) |
| `drop`, `vendor`, `quest` | From Zockify (below), for recipes with no recipe item in the client data and no trainer |
| `trainer_inferred` | Only when nothing else applies: no recipe item exists, so probably a trainer; could also be a quest or special source |
| `unknown` | Only when nothing else applies: the client data looks incomplete (see `issues`); likely not obtainable in Forever |

Where recipes are learned comes from [Zockify](https://www.zockify.com/forever/)'s recipe tables
(`tools/zockify.py`, cached in `tools/.cache/zockify/`; `--refresh` re-downloads them, `--no-zockify`
leaves them out). Rows are matched by profession and recipe (or product) name. Each matched recipe
gets `zockify`: Zockify's source kinds and its `where` lines (drops, vendors, quests), which the
addon shows in recipe details. Zockify only replaces `trainer_inferred` and `unknown` sources, and
patterns it says a vendor sells for gold are marked as limited vendor stock. In-game recordings
still take priority.

The client data does not include trainer skill requirements, which vendors stock an item,
or drop sources. Those fields are `null` rather than guessed, until filled in by recordings.

Items record their disenchant bracket (`disenchant`), from the client's `ItemDisenchantLoot`
table (item class, quality, item level) and its no-disenchant item flag. What each bracket
yields is a server loot table, not in the client data, so `tools/disenchant.py` keeps the
Classic results by hand, along with the Enchanting skill each bracket needs (unknown for epics
below item level 61). The top-level `disenchant` maps each bracket to its item class,
quality and item level range, its `results`, and the items in the client data in that bracket;
`no_disenchant` lists gear flagged as not disenchantable. The client data lacks many items (the
server sends them), so in game the addon matches those to a bracket from `GetItemInfo`.

## Recording trainers and merchants

The addon records into its saved variables (`ProfitDB`) whenever a window opens:

- **Trainers**: the skill needed to learn each recipe, including ones already known or not
  yet available.
  With SkillUp Forever installed, its public API (`SkillUpForever.API.RecipeRequirement`) fills the trainer
  level of recipes neither the data nor a visit has, and the training fee (its base fee, before reputation
  discounts) until a visit records it. Its `RecipeSources` (SkillUp 1.14 and later) says where a pattern comes
  from (vendors, quests, drops) when Zockify doesn't; it knows only classic patterns, and its vendors say
  "(other faction)" when your faction can't buy from them.
- **Merchants**: items sold for gold, and whether stock is limited (usually recipe items).
- **Disenchants**: what each disenchanted item gave (counts per material). If a result isn't
  in `tools/disenchant.py`'s table for that item, or the item wasn't expected to disenchant,
  a popup asks the player to share their `/prof export`. The importer prints these as
  `unexpected:` lines; fix `tools/disenchant.py` (or the bracket data) to match.
  `/prof testdisenchant` makes the next disenchant show the popup, to try it out.

Vendor materials start from the hand-kept list in `tools/vendor_items.txt`. To ship what
you've recorded, log out (so WoW writes the saved variables), then:

```sh
python3 tools/import_recorded.py   # merges WTF/Account/*/SavedVariables/Profit.lua into export/recorded.json
python3 tools/build_recipes.py
```

Strings other players send from `/prof export` import the same way: save them to a text
file (one per line) and run `python3 tools/import_recorded.py strings.txt`.

Commit `export/recorded.json` with the regenerated data.

## SkillUp Forever disenchant patch (local)

SkillUp Forever leaves disenchant value out of its routes. To level a crafting profession together with Enchanting,
`tools/skillup_patch.lua` makes SkillUp count what disenchanting a craft gives, when that's more than its own value
for it (vendor or auction, per its "Count what crafts sell for" setting). The value comes from Profit's
`ProfitAPI.DisenchantValue`: the Classic yields in `tools/disenchant.py` at auction prices after the cut, and only
when the character's Enchanting skill can disenchant the item. `tools/patch_skillup.py` no longer applies it: the
lowest auction rarely sells, so SkillUp counts its own sale value instead (vendor). The script applies the other
local patches (the thresholds bar, `/surank` and the route's average cost) and is run again after every SkillUp
update, which overwrites them:

```bash
python3 tools/patch_skillup.py
```

`/prof debug` says whether it's applied. It's for your own copy only: don't publish the patched SkillUp.
