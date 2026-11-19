-- Profit patch: how sure the route's choice of recipe is, and what a craft's time costs, set with /surank. SkillUp
-- ranks recipes by the crafts that make one skill point 95% sure; this ranks them at the chosen confidence (70 to
-- 95%; 70 is close to the average cost). The shopping counts keep SkillUp's 95%: Model.BudgetSegments doesn't go
-- through Model.CoveredCrafts. Saved in SkillUp's settings. Appended to Core/Model.lua by tools/patch_skillup.py.
do
	local Model = ns.Model
	local covered, TIME = Model.CoveredCrafts, Model.CRAFT_TIME_COST
	function Model.CoveredCrafts(thresholds, from, to, skillUps, confidence)
		local rank = ns.db and ns.db.profitRankConfidence
		-- One skill point at the route's confidence is how SkillUp ranks a recipe at a skill.
		if rank and to - from <= math.max(skillUps or 1, 1)
			and (confidence or Model.ROUTE_CONFIDENCE) == Model.ROUTE_CONFIDENCE then
			confidence = rank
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
		if word == "" and value and value >= 70 and value <= 95 then
			ns.db.profitRankConfidence = value ~= 95 and value / 100 or nil
		elseif word == "time" and value then
			ns.db.profitCraftTimeCost = value ~= TIME and value or nil
		elseif not (word == "" and not value) then
			print("SkillUp (Profit patch): /surank 70-95 sets how sure each skill point must be when the route picks " ..
				"recipes (95 is SkillUp's own, 70 is close to the average cost); /surank time <copper> sets what a " ..
				"craft's time costs (100 is SkillUp's own).")
			return
		end
		if value then
			Apply()
			ns.Changed("settings")
		end
		print(string.format("SkillUp (Profit patch): recipes picked at %d%% sure, a craft's time at %d copper.",
			math.floor((ns.db.profitRankConfidence or Model.ROUTE_CONFIDENCE) * 100 + 0.5), Model.CRAFT_TIME_COST))
	end
end
