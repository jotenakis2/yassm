-- Add this line to ~/.config/hypr/bindings.lua (or any file loaded after
-- Omarchy's defaults). The absolute shell path keeps the binding independent
-- of the PATH a keybinding inherits; adjust it if OMARCHY_PATH differs.
o.bind("SUPER + SHIFT + S", "YASSM settings",
  "/usr/share/omarchy/bin/omarchy-shell io.github.jotenakis2.yassm open")
