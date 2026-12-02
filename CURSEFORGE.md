# Profit

Profit shows which of your profession crafts actually make gold. It combines Auctionator's auction house prices with recipe data from WoW Forever to show, for every recipe:

*   **Material cost**, using auction prices, vendor prices for vendor-bought materials like thread, dye and vials, or the crafting cost of materials you can make yourself (like bolts of cloth) when that's cheaper
*   **Confidence**: a score from 0 to 10, red to green, in the Conf column and at the top of recipe details, for how far to trust the profit: the chance it sells (from how fast it sells, lowered for an old, inflated or falling price or your own returns) against the chance it needs to sell to break even, given what you lose if it doesn't
*   **What it sells for** after the auction house cut, and a warning when a vendor would pay more or when that price is from a previous day (none listed since)
*   **Profit** for the number of crafts you enter, for the gold you want to spend, or for the profit you want to make (with how many crafts that takes), or at the **Best batch**: where to stop buying, at the first big price jump in the materials' auctions, where the next craft's margin falls under half the first's (or 10%; both set in the options), at your gold, or (with AHledger) at what sells in a few days, counting a sale price well over the usual one at no more than that, with the price jumps in each recipe's details, per craft or for the whole batch (right-click a column's title to switch it), and as a **%** of the cost
*   **Craft** setting: make the materials you can make when it's cheapest (the most profit), only when it gives more gold per hour even at the lowest price the item sells for (faster crafting, never less gold per hour than cheapest, the same whatever you sell to), or fastest (always buy them)
*   **Time** and **gold per hour** for that batch, counting the cast times of the recipe and of the materials you make yourself, and batches stop at what the auction house listed of each material in your last scan; **Profitable only** hides the recipes that don't make a profit or can't make their batch, and **Skill-ups only** the ones that can't give a skill point anymore (with "Known by my characters", at that character's skill), so together they show what levels each of your characters at a profit; **Confident only** keeps the ones with a Confidence of 7 or more
*   **Market depth**: a batch's materials are priced from every auction Profit has seen (in a full scan with Auctionator's slower scan mode, when you select the material in Auctionator's search results, or with **Scan materials**, which searches the materials of the listed recipes one at a time), cheapest first, not just the lowest price, so one cheap listing doesn't throw off the numbers
*   **Stock** (with AHledger installed): how many days what's listed of a crafted item, plus the batch you craft, takes to sell on your auction house, colored from fast to barely selling (you set the limits in the options) and sortable, so you don't craft something that's listed high but never sells; a red ^ after the price, and recipe details, warn when the current price is far above what it usually sells for
*   **Vendor flips**: rank crafts by what a vendor pays instead of the auction house, or by whichever pays more, or with **Sell: Safe** (with AHledger installed) count the auction house only for items that sell fast, at no more than their usual price (or, if you prefer, the lower of the 7 and 30 day medians or the lowest price in 30 days), and the vendor otherwise, for low-risk crafts. Recipe details say what you'd get back if it doesn't sell (the vendor price, less the deposit), and how long to post it for so it runs through the evening, when most buyers are on, without paying deposit for empty hours
*   **Your own sales** (with Journalator installed): recipe details show the price your last auction of the item sold at, and the price of your last one that came back, so you know what it sells at. Under each material bought on the auction house: what you paid for it on average and the latest time, so you know when it's cheap. A colored mark after each material's price, and after the materials' total, says it at a glance: green when it's cheaper than what you paid, red when it's dearer
*   **All your characters**: "Known by my characters" lists what your other characters on the realm can craft too, and Profit remembers the materials in each character's bags and bank (each of them, and other characters, can be switched off), so recipe details say what you already have and on whom, and shopping lists leave it out
*   **Suggested price**: recipe details suggest what to list at, and what you get after the cut: just under the cheapest auction, never above the usual price or one of yours that just came back, and "vendor it" when vendors pay more. Sell: Safe counts this same price
*   **Every other addon is optional**: AHledger, Journalator, SkillUp Forever and Forever Leveling BiS each add features when installed, and each can be switched off in the options
*   **Skill color** at your current level (grey recipes are included, since they can still be profitable)
*   **Where to learn it** if you don't know it yet: trainer (with the skill needed; a book in the list when you can learn it now, and the training cost with how many crafts pay it back; with SkillUp Forever installed, its trainer levels, where classic patterns come from, and fees fill in the ones Profit hasn't recorded), pattern or recipe item (with its vendor or auction price, and whether it was in Auctionator's last full scan; in the list, a coin marks patterns that were, and a dim coin ones seen only before), or both, plus where it drops, which vendor sells it, or which quest gives it (the list says vendor, drop, world or quest for a pattern)
*   **Options** (`/prof config`, right-click the minimap button, or Options > AddOns > Profit), in a window of their own so the auction house stays open. A second page picks which columns the list shows and which parts of a recipe's details you see; a third lists every filter of the window with its current choice, to set it there and hide it from the window if you like, and the Craft setting, which you can add to the window. The first page has the time to switch between recipes, your Master Chef and Bartering ranks (extra food from cooking, cheaper vendor materials: set them to see what those Legacy perks would earn before you take them), forgetting saved auctions, the Stock colors, the usual price's period and what counts as an inflated price, tooltips and the minimap button. The window remembers its filters, sort and batch for each character.

## Disenchanting

*   **Create All time**: the game's Professions window shows under the recipe's details how many crafts Create All will make and about how long they take, counting down as you craft.
*   **Item tooltips** show the estimated disenchant value of green, blue and epic weapons and armor, based on the auction prices of the materials. Hold **Shift** to see each material with its chance and price.
*   **Craft costs in tooltips:** any item a profession makes shows what it costs to craft right now, using the cheapest recipe you know (or the cheapest of any, marked "not known"). Hold **Shift** for the reagents and the profit from selling it on the auction house.
*   **Upgrades** (with Forever Leveling BiS installed): every way to upgrade each of your characters' gear, buying it on the auction house or crafting it with any of your characters, with its gain (in points and %), price or crafting cost, and gain per gold. Pick a character, a slot or the most you want to pay, and "Best per slot" shows the path: the biggest upgrade in each slot (the hands count as one), or the best value for the gold. Add recipes your characters can learn now, keep only the cheaper way to get each item (crafting stays when it gives skill), and choose whether armor lighter than the wearer's class counts. Weapons follow the weapon setup picked in Forever Leveling BiS: no two-handers for a sword-and-board tank. Items with random suffixes are listed once per suffix on the auction house, each with its own gain and price, so you know which "of the Bear" or "of the Eagle" to buy. Each character's upgrades update when you log in on it.
*   **Disenchant tab**: every craft priced as if you disenchanted it and sold the materials, with profit, gold per hour, batches and the Profitable and Confident filters, so you see what pays best to craft for disenchanting. Its Enchanting column says the skill each item needs and whether it binds on pickup or on equip, in green when one of your characters can disenchant it (for items that bind on pickup, one who knows the recipe, since the crafter has to), and the details say who. Its own Sell counts the materials at their lowest auction (AH) or, with **Safe** (AHledger installed), on the auction house only when they sell fast, at no more than their usual price, so one shard listed high doesn't make a craft look good.
*   **Disenchant from AH** (enchanters only): a list of gear seen on the auction house today that's worth more disenchanted than it costs. It shows what each item disenchants into, in green the materials your SkillUp Forever Enchanting route still needs. Click an item with the auction house open to search for it.
*   Recipe details show what crafted gear disenchants into, and say when disenchanting beats selling.

## How to use

1.  Install **Auctionator** (required) and run a scan at the auction house.
2.  Open each of your profession windows once so Profit knows your skill and recipes.
3.  Type **/prof**, or click the minimap button.

Until the first two are done, the window says which one is missing. Point at a column's title or a dropdown for what it means.

In the window you can filter to recipes you know, recipes your characters know, recipes you know plus the ones you can learn now (from a trainer, or a pattern on sale from a vendor or on the auction house in your last scan), all recipes, or your favorites; pick one profession or your main professions; choose whether to sell on the auction house, to a vendor, or wherever pays more; search; and sort by any column. Click a recipe for its full breakdown. If you know it, the recipe also opens in your profession window. Click the star to the left of a recipe to add it to your favorites. **Shopping list** under the details creates an Auctionator shopping list with the materials for the crafts entered at the top; materials you can make yourself (like bolts of cloth) are replaced by what they're made from when making that many is cheaper than buying them, and vendor materials are listed in chat. The crafted item is added last, without a quantity, so searching the list also refreshes what it sells for.

## Commands

*   `/prof`: open the window
*   `/prof config`: Profit's options
*   `/prof top [count] [profession]`: most profitable crafts, in chat
*   `/prof path` (with SkillUp Forever): level Enchanting and your other profession together, step by step in a table: SkillUp Forever's two routes crossed, disenchanting your crafts once Enchanting can and using what they give before buying more
*   `/prof <recipe>`: breakdown of one recipe
*   `/prof minimap`: show or hide the minimap button
*   `/prof tooltip`: show or hide craft costs and disenchant values in item tooltips
*   `/prof rested`: every character's rested XP and how many days until it's full, worked out for the ones logged out; `/prof rested <0-5>` counts your Well Rested Legacy rank
*   `/prof export`: share what you've recorded (see below)
*   `/prof changelog`: what's new in each update
*   `/prof debug`: details to include in a bug report

## Help fill in the data

Some information isn't in the game files, like the skill needed to learn trainer recipes, which vendors sell what, and what disenchanting gives. Profit records this automatically when you open trainer and merchant windows and when you disenchant. When the data is missing, Profit says so instead of guessing. If a disenchant gives something Profit didn't expect, a popup asks you to share it. To help everyone, type `/prof export`, copy the text, and post it at [github.com/ExcEssIv3/profit/issues](https://github.com/ExcEssIv3/profit/issues).

## Notes

*   Built for WoW Forever. Please report any issues.
*   English clients only for now.
*   Faction auction houses only (5% cut).
*   Disenchant results use the Classic loot tables; WoW Forever may differ, which is why Profit records what your disenchants actually give.