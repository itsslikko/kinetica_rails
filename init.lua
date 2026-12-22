-- kinetica_rails/init.lua
-- Create-style custom voxel trains powered by AdvTrains tracks & Kinetica Super Glue
-- (with built-in standalone fallback Train Seat & Rail Glue when Kinetica is absent).

local modpath = core.get_modpath(core.get_current_modname())

kinetica_rails = {
    version = "0.8.8",
    modpath = modpath,
}

dofile(modpath .. "/compat.lua")
dofile(modpath .. "/api.lua")
dofile(modpath .. "/fallback.lua")
dofile(modpath .. "/controls.lua")
dofile(modpath .. "/bogie.lua")
dofile(modpath .. "/coupler.lua")
dofile(modpath .. "/station.lua")
dofile(modpath .. "/track_layer.lua")
dofile(modpath .. "/guide.lua")

core.log("action", "[kinetica_rails] Loaded v" .. kinetica_rails.version
    .. (kinetica_rails.compat.has_kinetica and " (Kinetica integration active)" or " (Standalone AdvTrains mode + fallback Seat/Glue)"))
