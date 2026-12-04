# Profit

Profit shows which of your profession crafts actually make gold: what the materials cost, what the item sells for and the profit left, from Auctionator's auction house prices.

*   **Requires Auctionator.** Built for WoW Forever.
*   **English clients only for now:** in another language Profit can't read your professions, and lists recipes only with Filter: All recipes.
*   **Optional:** AHledger, Journalator, SkillUp Forever and Forever Leveling BiS each add features when installed, and each can be switched off in the options.

## How to use

1.  Install **Auctionator** and run a scan at the auction house: Profit takes every price from it.
2.  Open each of your profession windows once, so Profit knows your skill and recipes.
3.  Type **/prof**, or click the minimap button.

Until the first two are done, the window says which one is missing.

## The window

Each row is a recipe: what its materials cost, what it sells for and the profit left, at your last Auctionator scan's prices.

*   Click a recipe for its details: its materials, where to learn it and whether it's likely to sell. One you know also opens in your profession window.
*   Point at a column's title, or at a dropdown, for what it means.
*   Click a column's title to sort by it. Right-click it to switch between per craft and the whole batch.
*   **Filter:** your favorites (the star on a recipe's left), the recipes you know, the ones your characters know, the ones you know plus what you can learn now (from a trainer, or a pattern on sale from a vendor or on the auction house), or all recipes.
*   **Profession:** all, your main ones, or one.
*   **Sell:** the auction house (after the cut), a vendor, whichever pays more, or **Safe** (AHledger): the auction house only for items that sell fast, at no more than their usual price, and the vendor otherwise.
*   **Batch:** a number of crafts, the gold you want to spend, the profit you want to make, or **Best batch**: where to stop buying, before the materials get dearer, the margin gets thin, your gold runs out or (AHledger) you make more than sells in a few days.
*   **Profitable only**, **Skill-ups only** and **Confident only** (a Confidence of 7 or more). The first two together show what levels a profession at a profit.
*   **Shopping list** fills an Auctionator shopping list with the batch's materials, less what you already hold.
*   **Scan materials** searches the auction house for each material of the listed recipes.

## What it counts

*   **Material cost:** auction prices, vendor prices for vendor materials like thread, dye and vials, or what it costs to make a material yourself (like bolts of cloth) when that's cheaper. The **Craft** setting picks between cheapest, best gold per hour and fastest.
*   **Market depth:** a batch's materials are priced from every auction Profit has seen of them, cheapest first, so one cheap listing doesn't set the price of the whole batch.
*   **Time** and **gold per hour**, from the cast times of the recipe and of the materials you make yourself.
*   **Confidence:** 0 to 10, how far to trust the profit: the chance it sells against what you lose if it doesn't.
*   **Stock** (AHledger): how many days what's listed of an item, plus your batch, takes to sell, and a red ^ when its price is far above the usual one.
*   **Suggested price:** what to list at, just under the cheapest auction and never above the usual price, or "vendor it" when vendors pay more. With AHledger, how long to post it for.
*   **Your own sales** (Journalator): your last sale and return of each craft, and what you paid for each material against today's price.
*   **All your characters:** what your other characters on the realm can craft, and the materials each one holds in bags and bank, so the details say what you already have and shopping lists leave it out.
*   **Skill color** at your skill. Grey recipes are listed too: they can still be profitable.
*   **Where to learn it:** the trainer (with the skill needed and the cost), the pattern (with its vendor or auction price), the drop or the quest. SkillUp Forever fills in what Profit hasn't recorded.
*   **Options** (`/prof config`, right-click the minimap button, or Options > AddOns > Profit): which columns, details and filters the window shows, the Stock colors, what counts as an inflated price, your Master Chef and Bartering ranks (Legacy perks), tooltips and the minimap button. The window remembers its filters, sort and batch for each character.

## Other tabs

*   **Disenchant:** every craft priced as if you disenchanted it and sold the materials, so you see what pays best to craft for disenchanting. Its Enchanting column says the skill each item needs, in green when one of your characters can disenchant it. **One result only** keeps the crafts that always disenchant into the same material, and the shopping list also searches what a craft disenchants into, to refresh those prices.
*   **Disenchant from AH** (a filter, for enchanters): gear on the auction house worth more disenchanted than it costs. Click an item with the auction house open to search for it.
*   **Upgrades** (Forever Leveling BiS): every way to upgrade each of your characters' gear, bought on the auction house or crafted by any of your characters, with its gain, its cost and its gain per gold. Each character's upgrades update when you log in on it.

## Elsewhere

*   **Item tooltips:** what an item costs to craft right now, and the disenchant value of green, blue and epic weapons and armor. Hold **Shift** for the details.
*   **Professions window:** how many crafts Create All makes and about how long they take.

## Commands

*   `/prof`: open the window
*   `/prof config`: Profit's options
*   `/prof top [count] [profession]`: most profitable crafts, in chat
*   `/prof <recipe>`: breakdown of one recipe, in chat
*   `/prof path` (SkillUp Forever): level Enchanting and your other profession together, step by step, disenchanting your crafts once Enchanting can
*   `/prof rested`: every character's rested XP and when it's full; `/prof rested <0-5>` sets your Well Rested Legacy rank
*   `/prof tooltip`: show or hide Profit's lines in item tooltips
*   `/prof minimap`: show or hide the minimap button
*   `/prof changelog`: what's new in each update
*   `/prof help`: this list, in game

For bug reports and sharing data:

*   `/prof export`: share what you've recorded (see below)
*   `/prof debug`: details to include in a bug report

## Help fill in the data

Some information isn't in the game files, like the skill needed to learn trainer recipes, which vendors sell what, and what disenchanting gives. Profit records this automatically when you open trainer and merchant windows and when you disenchant. When the data is missing, Profit says so instead of guessing. If a disenchant gives something Profit didn't expect, a popup asks you to share it. To help everyone, type `/prof export`, copy the text, and post it at [github.com/ExcEssIv3/profit/issues](https://github.com/ExcEssIv3/profit/issues).

## Notes

*   Faction auction houses only (5% cut).
*   Disenchant results use the Classic loot tables; WoW Forever may differ, which is why Profit records what your disenchants actually give.
*   More detail in the [README](https://github.com/ExcEssIv3/profit#readme). Please report any issues.
