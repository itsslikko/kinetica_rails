-- kinetica_rails/controls.lua
-- Create-style Train Controls cab desk.
-- Placing Train Controls on a glued carriage promotes it to a Locomotive on assembly.

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    NODE_NAME = "kinetica_rails:train_controls",
}

local C = kinetica_rails.compat

function kinetica_rails.is_train_controls(name)
    return name == CONFIG.NODE_NAME or core.get_item_group(name or "", "kinetica_train_controls") > 0
end

core.register_node(CONFIG.NODE_NAME, {
    description = "Train Controls\nPlace in a locomotive cab; promotes carriage to a drivable engine",
    drawtype = "mesh",
    mesh = "kinetica_rails_controls.obj",
    inventory_image = "kinetica_rails_controls_inv.png",
    visual_scale = 1.0,
    selection_box = {type = "fixed", fixed = {{-0.44, -0.5, -0.38, 0.44, 0.5, 0.38}}},
    collision_box = {type = "fixed", fixed = {{-0.44, -0.5, -0.38, 0.44, 0.36, 0.38}}},
    paramtype = "light",
    paramtype2 = "facedir",
    sunlight_propagates = true,
    is_ground_content = false,
    tiles = {"kinetica_rails_controls.png"},
    groups = {
        cracky = 2,
        pickaxey = 1,
        handy = 1,
        kinetica_train_controls = 1,
        not_blocking_trains = 1,
    },
    _mcl_hardness = 2.0,
    _mcl_blast_resistance = 4.0,
    sounds = C.get_metal_sounds(),
    on_place = core.rotate_node,
    on_rightclick = function(pos, node, clicker)
        if clicker and clicker:is_player() then
            core.chat_send_player(clicker:get_player_name(),
                "[Kinetica Rails] Glue this Train Controls desk onto a Train Bogie and assemble at a Train Station to drive.")
        end
    end,
})

local mat = C.get_craft_items()
core.register_craft({
    output = CONFIG.NODE_NAME,
    recipe = {
        {mat.brass, mat.red,    mat.brass},
        {mat.iron,  mat.casing, mat.iron},
        {mat.wood,  mat.wood,   mat.wood},
    },
})
