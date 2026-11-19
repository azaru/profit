-- Profit patch: the route's header also says what it costs on average, after "Needs X, sells back Y" (which buys the
-- crafts that finish the route 95% sure): the same money (ns.PlanMoney), reagents and fees less what the crafts sell
-- for, with each step's crafts at what its points take on average, 1 / chance each. Net, as the route ranks recipes
-- (a recipe's cost less its sale value). Appended to UI/Route.lua by tools/patch_skillup.py.
do
	local Model = ns.Model
	-- The crafts a step's points take on average, nil when a point can't be gained.
	local function AverageCrafts(craft, modifier)
		local t = Model.Get(craft.recipeID)
		local skill, to, crafts = craft.from + modifier, craft.to + modifier, 0
		while t and skill < to do
			local chance = Model.Chance(t, skill)
			local gain = Model.Gain(t, skill, craft.skillUps, to - skill)
			if not chance or chance <= 0 or gain <= 0 then
				return nil
			end
			crafts, skill = crafts + 1 / chance, skill + gain
		end
		return t and crafts
	end
	local renderMoney = RenderMoney
	RenderMoney = function(plan)
		renderMoney(plan)
		local modifier = plan.profession and plan.profession.modifier or 0
		local crafts = {}
		for index, craft in ipairs(plan.crafts or {}) do
			local average = AverageCrafts(craft, modifier)
			if not average then
				return
			end
			crafts[index] = setmetatable({ crafts = average }, { __index = craft })
		end
		local ok, money = pcall(ns.PlanMoney, setmetatable({ crafts = crafts }, { __index = plan }))
		if ok and money then
			local net = math.floor(money.buy + money.fees - money.sells + 0.5)
			page.MoneyText:SetText(page.MoneyText:GetText() .. ", net " .. Money(net) .. " on average")
		end
	end
end
