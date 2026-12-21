-- Change the default Omarchy look'n'feel.
-- https://wiki.hypr.land/Configuring/Basics/Variables/#decoration
hl.config({
	general = {
		-- HACK: at 1.25 scale the default 2px border is drawn one physical pixel
		-- past the area Hyprland repaints, so floating windows leave line trails.
		-- Remove once hyprland ships the fix: https://github.com/omacom/omarchy/issues/21134
		border_size = 1,
	},

	decoration = {
		-- Use round window corners.
		rounding = 8,

		-- Dim unfocused windows (0.0 = no dim, 1.0 = fully dimmed).
		dim_inactive = true,
		dim_strength = 0.15,
	},
})
