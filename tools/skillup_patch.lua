-- Profit patch: count what disenchanting a craft gives, from Profit's ProfitAPI.DisenchantValue (nil unless this
-- character can disenchant it), when that's worth more than SkillUp's own value for it. Every route, row and tooltip
-- reads ns.CraftCost, so wrapping it is enough. Appended to Integrations/Prices.lua by tools/patch_skillup.py.
do
	local craftCost = ns.CraftCost
	function ns.CraftCost(recipeID)
		local cost, value, net = craftCost(recipeID)
		local output = ns.RecipeOutput(recipeID)
		local api = ProfitAPI
		if not (cost and output and api and api.DisenchantValue) or ns.db.craftValue == "none" then
			return cost, value, net
		end
		local ok, each = pcall(api.DisenchantValue, output.itemID)
		local copper = ok and type(each) == "number" and each * output.quantity or nil
		if not copper or (value and value.copper >= copper) then
			return cost, value, net
		end
		return cost, { copper = copper, source = "auction", quantity = output.quantity }, cost - copper
	end
	ProfitSkillUpPatched = true
end
