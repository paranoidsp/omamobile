-- Omamobile: a minimal Hyprland for SDDM's login screen (from Omarchy 4.5's
-- default/sddm/hyprland.lua, MIT). A phone logs in by itself and shows it
-- only when that fails.
hl.config({
  misc = {
    disable_hyprland_logo = true,
    disable_splash_rendering = true,
    background_color = "rgb(000000)",
    force_default_wallpaper = 0,
  },
  animations = { enabled = false },
})
