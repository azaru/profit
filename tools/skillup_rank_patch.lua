-- Profit patch: /surank, how SkillUp's route picks recipes. SkillUp ranks them by the crafts that make one skill
-- point 95% sure ("safe"); "average" ranks them by the crafts it takes on average (1 / chance), as the recipe list's
-- Cheapest skill-up sort does (Model.CostPerSkillUp). The shopping counts keep SkillUp's 95%: the budgets
-- (Model.BudgetSegments) replace these counts before anything shows them. /surank time sets what a craft's time
-- costs. Saved in SkillUp's settings. Appended to Core/Model.lua by tools/patch_skillup.py.
do
	local Model = ns.Model
	local covered, TIME = Model.CoveredCrafts, Model.CRAFT_TIME_COST
	function Model.CoveredCrafts(thresholds, from, to, skillUps, confidence)
		-- One skill point at the route's confidence is how SkillUp ranks a recipe at a skill.
		if ns.db and ns.db.profitRankAverage and to - from <= math.max(skillUps or 1, 1) and to <= thresholds[4]
			and (confidence or Model.ROUTE_CONFIDENCE) == Model.ROUTE_CONFIDENCE then
			local chance = Model.Chance(thresholds, from)
			if chance and chance > 0 then
				return 1 / chance
			end
		end
		return covered(thresholds, from, to, skillUps, confidence)
	end
	local function Apply()
		Model.CRAFT_TIME_COST = ns.db and ns.db.profitCraftTimeCost or TIME
	end
	local events = CreateFrame("Frame")
	events:RegisterEvent("PLAYER_LOGIN")
	events:SetScript("OnEvent", Apply)
	SLASH_PROFITSURANK1 = "/surank"
	SlashCmdList.PROFITSURANK = function(text)
		local word, value = strtrim(text or ""):lower():match("^(%a*)%s*(%d*)$")
		value = tonumber(value)
		if word == "average" or word == "safe" then
			ns.db.profitRankAverage = word == "average" or nil
		elseif word == "time" and value then
			ns.db.profitCraftTimeCost = value ~= TIME and value or nil
		elseif word ~= "" or value then
			print("SkillUp (Profit patch): /surank average picks the route's recipes by their average cost per skill " ..
				"point, as the Cheapest skill-up sort does; /surank safe by the crafts that make each point 95% sure " ..
				"(SkillUp's own); /surank time <copper> sets what a craft's time costs (100 is SkillUp's own).")
			return
		end
		if word ~= "" then
			Apply()
			ns.Changed("settings")
		end
		print(string.format("SkillUp (Profit patch): recipes picked by %s, a craft's time at %d copper.",
			ns.db.profitRankAverage and "average cost" or "the 95% safe cost", Model.CRAFT_TIME_COST))
	end
end
