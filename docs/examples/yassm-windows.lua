-- Example Hyprland rules for the windows YASSM opens.
--
-- Copy this file to ~/.config/hypr/yassm-windows.lua and add this line to
-- ~/.config/hypr/hyprland.lua once:
--
--     require("hypr.yassm-windows")
--
-- YASSM does not write, copy or replace this file: it is yours. Sizes are
-- logical pixels. Remove a rule to leave that window under your normal layout.

local function yassm_window(class, size)
	o.window(class, {
		float = true,
		center = true,
		size = size,
	})
end

yassm_window("^org\\.omarchy\\.yassm-command$", "1400 1000") -- interactive commands (syswatch, psim…)
yassm_window("^org\\.omarchy\\.yassm-sensors$", "1400 1000") -- sensors report
yassm_window("^org\\.omarchy\\.yassm-alerts$", "1100 800") -- alerts report
yassm_window("^org\\.omarchy\\.htop$", "1400 1000") -- htop

-- btop needs the tag form, like Omarchy's own rules.
o.window({ class = "^org\\.omarchy\\.btop$", tag = "floating-window" }, {
	float = true,
	center = true,
	size = "1400 1000",
})
