local addonName, ns = ...

-- /prof path: level Enchanting and a crafting profession together. Profit plans no route of its own: it takes
-- SkillUp Forever's two routes (public API, Professions, minor 6: each route's crafts with their counts and skill
-- ranges, priced live by SkillUp) and crosses them. The crafter's items are disenchanted once Enchanting is high
-- enough, and what they give goes into Enchanting's crafts before anything is bought.

-- Expected materials from disenchanting one item, { [itemID] = count }, or nil if it doesn't disenchant.
local function Yield(itemID)
  local _, outcomes = ns.DisenchantValue(itemID)
  if not outcomes then return nil end
  local yield = {}
  for _, o in ipairs(outcomes) do yield[o.itemID] = (yield[o.itemID] or 0) + o.chance / 100 * (o.min + o.max) / 2 end
  return yield
end

-- Whether to disenchant a craft's items at this Enchanting skill: it disenchants, the skill is enough, and a vendor
-- doesn't pay more than its materials are worth (unknown when a material has no price: disenchant then too).
local function Disenchants(step, skill)
  local need = step.itemID and ns.DisenchantSkill(step.itemID)
  if not (need and skill >= need) then return nil end
  local value = ns.DisenchantValue(step.itemID)
  local item = ns.Items[step.itemID]
  if value and item and item.v >= value then return nil end
  return Yield(step.itemID)
end

local function Materials(step) -- an Enchanting step's materials, { itemID, count, ... }
  local recipe = ns.Recipes[step.spellID]
  local list = {}
  for i = 1, recipe and #recipe.r or 0, 2 do table.insert(list, { recipe.r[i], recipe.r[i + 1] * step.count }) end
  return list
end

local function Count(n) return math.floor(n + 0.5) end

-- A route step's recipe name: SkillUp's, else Profit's (SkillUp's is nil until the game has the spell's name).
local function Name(spellID, name)
  return name or ns.Recipes[spellID] and ns.Recipes[spellID].n or ("recipe " .. tostring(spellID))
end

-- The materials SkillUp's route makes for a step (API.SubComponents, minor 4), deepest first, as "30 Bolt of Silk
-- Cloth", leaving out recipes that are steps of the routes themselves; "" when none.
local function MadeFirst(step, inRoute)
  local api = SkillUpForever.API
  if not api.SubComponents then return "" end
  local ok, subs = pcall(api.SubComponents, step.spellID, step.count)
  local parts = {}
  for _, sub in ipairs(ok and type(subs) == "table" and subs or {}) do
    if not inRoute[sub.recipeID] then table.insert(parts, sub.crafts .. " " .. Name(sub.recipeID)) end
  end
  return table.concat(parts, ", ")
end

-- "12 Strange Dust, 3 Lesser Magic Essence" for { [itemID] = count }, by name, leaving out what rounds to none.
local function List(counts)
  local ids = {}
  for itemID, n in pairs(counts) do if Count(n) > 0 then table.insert(ids, itemID) end end
  table.sort(ids, function(a, b) return ns.ItemName(a) < ns.ItemName(b) end)
  for k, itemID in ipairs(ids) do ids[k] = Count(counts[itemID]) .. " " .. ns.ItemName(itemID) end
  return table.concat(ids, ", ")
end

local ROUTE_RECIPES = 25 -- the most recipes of a route SkillUp's API gives

local function Cross(ench, craft)
  local E, C = ench.recipes, craft.recipes
  local eSkill, eEnd = ench.rank, #E > 0 and E[#E].toRank or ench.rank
  local cStart, cEnd = craft.rank, #C > 0 and C[#C].toRank or craft.rank
  local stock, lines, inRoute = {}, {}, {}
  for _, step in ipairs(E) do inRoute[step.spellID] = true end
  for _, step in ipairs(C) do inRoute[step.spellID] = true end
  local i, j = 1, 1
  local function Progress(step, start, finish) return finish > start and (step.fromRank - start) / (finish - start) or 1 end
  while i <= #E or j <= #C do
    local e, c = E[i], C[j]
    local craftFirst
    if not e or not c then
      craftFirst = c ~= nil
    else
      local need = c.itemID and ns.DisenchantSkill(c.itemID)
      local yield = Disenchants(c, eSkill)
      local short = false -- does the craft give something the next Enchanting step still has to buy?
      for _, m in ipairs(yield and Materials(e) or {}) do
        if yield[m[1]] and (stock[m[1]] or 0) < m[2] then short = true end
      end
      if need and eSkill < need and eEnd >= need and Yield(c.itemID) then
        craftFirst = false -- Enchanting first, so these can be disenchanted
      elseif short then
        craftFirst = true
      else
        craftFirst = Progress(c, cStart, cEnd) <= Progress(e, ench.rank, eEnd)
      end
    end
    local step = craftFirst and c or e
    local train = step.learned == false and " (train it first)" or ""
    local made = MadeFirst(step, inRoute)
    local text = string.format("%s %d-%d: %scraft %d %s%s", craftFirst and craft.name or "Enchanting", step.fromRank,
      step.toRank, made ~= "" and ("craft " .. made .. ", then ") or "", step.count, Name(step.spellID, step.name), train)
    if craftFirst then
      local yield = Disenchants(c, eSkill)
      if yield then
        local gives = {}
        for itemID, n in pairs(yield) do
          gives[itemID] = n * c.count
          stock[itemID] = (stock[itemID] or 0) + n * c.count
        end
        text = text .. ", then disenchant them: ~" .. List(gives)
      end
      j = j + 1
    else
      local parts = {}
      for _, m in ipairs(Materials(e)) do
        local itemID, need = m[1], m[2]
        local own = math.min(stock[itemID] or 0, need)
        stock[itemID] = (stock[itemID] or 0) - own
        if Count(own) > 0 then
          table.insert(parts, string.format("%d %s (%d from your disenchants)", need, ns.ItemName(itemID), Count(own)))
        else
          table.insert(parts, need .. " " .. ns.ItemName(itemID))
        end
      end
      if #parts > 0 then text = text .. ": uses " .. table.concat(parts, ", ") end
      eSkill = e.toRank
      i = i + 1
    end
    table.insert(lines, text)
  end
  local left = List(stock)
  if left ~= "" then table.insert(lines, "Left over from disenchanting: ~" .. left .. " (sell or keep)") end
  if #E >= ROUTE_RECIPES or #C >= ROUTE_RECIPES then
    table.insert(lines, string.format("SkillUp Forever gives the first %d recipes of a route: type /prof path again " ..
      "once you're past these.", ROUTE_RECIPES))
  end
  return lines, cEnd, eEnd
end

-- The step-by-step text, or nil and why not.
function ns.PathText()
  if not (ns.Uses("SkillUpForever") and SkillUpForever.API.Professions) then
    return nil, "Profit: /prof path needs SkillUp Forever, which plans each profession's route."
  end
  local ok, list, reason = pcall(SkillUpForever.API.Professions, { recipes = ROUTE_RECIPES })
  if not ok or type(list) ~= "table" then
    return nil, reason == "loading" and "Profit: SkillUp Forever is still loading, try again in a moment."
      or "Profit: SkillUp Forever didn't give its routes."
  end
  local ench, craft
  for _, entry in ipairs(list) do
    if entry.name == "Enchanting" then
      ench = entry
    elseif ns.ProfessionNames[entry.name] and not ns.SecondaryProfessions[entry.name] then
      craft = craft or entry
    end
  end
  if not (ench and craft) then
    return nil, "Profit: /prof path is for a character with Enchanting and a profession that crafts gear."
  end
  local lines, cEnd, eEnd = Cross(ench, craft)
  local header = string.format("%s %d to %d and Enchanting %d to %d, SkillUp Forever's routes to the targets set on " ..
    "its route page. Not counting what you hold.", craft.name, craft.rank, cEnd, ench.rank, eEnd)
  return header .. "\n\n" .. table.concat(lines, "\n")
end

function ns.ShowPath()
  local text, why = ns.PathText()
  if not text then print(why) return end
  ns.ShowText("Profit: leveling path", "Recomputed with today's prices each time you type /prof path.", text)
end
