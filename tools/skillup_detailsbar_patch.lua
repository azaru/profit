-- Profit patch: measure the thresholds bar's room again on the next frame. SkillUp hears a recipe being selected
-- through the same EventRegistry event as the game's crafting page, which lays the new recipe out; the event calls
-- them in no set order, so SkillUp can measure the previous recipe's description and name and hide the bar. Every
-- caller reads the file's Refresh, so wrapping it is enough. Appended to UI/DetailsBar.lua by tools/patch_skillup.py.
do
	local refresh, pending = Refresh, false
	Refresh = function()
		refresh()
		if pending then
			return
		end
		pending = true
		C_Timer.After(0, function()
			pending = false
			refresh()
		end)
	end
end
