-- Profit patch: /surank switches how SkillUp's route picks recipes. SkillUp ranks them by the crafts that make one
-- skill point 95% sure, plus 1 silver of time per craft; switched on, it ranks them as the recipe list's Cheapest
-- skill-up sort does (Model.CostPerSkillUp): the crafts it takes on average (1 / chance) and no time cost. The
-- shopping counts keep SkillUp's 95%: the budgets (Model.BudgetSegments) replace these counts before anything shows
-- them. Saved in SkillUp's settings. Appended to Core/Model.lua by tools/patch_skillup.py.
do
	local Model = ns.Model
	local covered, TIME = Model.CoveredCrafts, Model.CRAFT_TIME_COST
	function Model.CoveredCrafts(thresholds, from, to, skillUps, confidence)
		-- One skill point at the route's confidence is how SkillUp ranks a recipe at a skill.
		if ns.db and ns.db.profitRankCheapest and to - from <= math.max(skillUps or 1, 1) and to <= thresholds[4]
			and (confidence or Model.ROUTE_CONFIDENCE) == Model.ROUTE_CONFIDENCE then
			local chance = Model.Chance(thresholds, from)
			if chance and chance > 0 then
				return 1 / chance
			end
		end
		return covered(thresholds, from, to, skillUps, confidence)
	end
	local function Apply()
		Model.CRAFT_TIME_COST = ns.db and ns.db.profitRankCheapest and 0 or TIME
	end
	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_LOGIN")
	events:SetScript("OnEvent", Apply)
	SLASH_PROFITSURANK1 = "/surank"
	SlashCmdList.PROFITSURANK = function()
		ns.db.profitRankCheapest = not ns.db.profitRankCheapest or nil
		Apply()
		ns.Changed("settings")
		print(ns.db.profitRankCheapest
			and "SkillUp (Profit patch): the route picks recipes as the Cheapest skill-up sort orders them. /surank again for SkillUp's own."
			or "SkillUp (Profit patch): the route picks recipes as SkillUp does. /surank again for the Cheapest skill-up order.")
	end
end
