-- kinetica_rails/chimney.lua
-- Heavy Cast-Iron & Brass Train Chimney block for custom locomotives.
-- Emits massive, speed-reactive billowing coal smoke when assembled on a train.
-- Right-Click (or Wrench) while placed to cycle: Black Coal Smoke / White Steam / Off.

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    NODE_NAME              = "kinetica_rails:train_chimney",
    DEFAULT_SMOKE_MODE     = "black", -- "black", "white", or "off"
    ALLOW_RIGHTCLICK_CYCLE = true,    -- Right-click placed chimney to toggle smoke style
}

local C = kinetica_rails.compat

local MODE_ORDER = { "black", "white", "off" }
local MODE_LABELS = {
    black = "Heavy Black Coal Smoke",
    white = "White Steam Plume",
    off   = "Smoke Off",
}

function kinetica_rails.is_train_chimney(name)
    return name == CONFIG.NODE_NAME or core.get_item_group(name or "", "kinetica_train_chimney") > 0
end

function kinetica_rails.get_chimney_mode(pos)
    if not pos then return CONFIG.DEFAULT_SMOKE_MODE end
    local meta = core.get_meta(pos)
    local mode = meta and meta:get_string("smoke_mode") or ""
    if MODE_LABELS[mode] then
        return mode
    end
    return CONFIG.DEFAULT_SMOKE_MODE
end

local function update_chimney_infotext(pos, mode)
    local meta = core.get_meta(pos)
    if not meta then return end
    local m = MODE_LABELS[mode] and mode or CONFIG.DEFAULT_SMOKE_MODE
    meta:set_string("smoke_mode", m)
    meta:set_string("infotext", "Train Chimney (" .. MODE_LABELS[m] .. " — Right-Click to cycle)")
end

core.register_node(CONFIG.NODE_NAME, {
    description = "Train Chimney\nGlue onto a locomotive roof for massive speed-reactive coal smoke\nRight-Click placed chimney to switch: Black Smoke / White Steam / Off",
    drawtype = "mesh",
    mesh = "kinetica_rails_chimney.obj",
    inventory_image = "kinetica_rails_chimney_inv.png",
    visual_scale = 1.0,
    selection_box = {type = "fixed", fixed = {{-0.44, -0.5, -0.44, 0.44, 0.68, 0.44}}},
    collision_box = {type = "fixed", fixed = {{-0.44, -0.5, -0.44, 0.44, 0.50, 0.44}}},
    paramtype = "light",
    paramtype2 = "facedir",
    sunlight_propagates = true,
    is_ground_content = false,
    tiles = {"kinetica_rails_chimney.png"},
    groups = {
        cracky = 2,
        pickaxey = 1,
        handy = 1,
        kinetica_train_chimney = 1,
        not_blocking_trains = 1,
    },
    _mcl_hardness = 2.5,
    _mcl_blast_resistance = 6.0,
    sounds = C.get_metal_sounds(),
    on_place = core.rotate_node,
    on_construct = function(pos)
        update_chimney_infotext(pos, CONFIG.DEFAULT_SMOKE_MODE)
    end,
    on_rightclick = function(pos, node, clicker)
        if not CONFIG.ALLOW_RIGHTCLICK_CYCLE or not clicker or not clicker:is_player() then return end
        local pname = clicker:get_player_name()
        if core.is_protected(pos, pname) then return end
        local cur = kinetica_rails.get_chimney_mode(pos)
        local cur_idx = 1
        for i, m in ipairs(MODE_ORDER) do
            if m == cur then cur_idx = i; break end
        end
        local rev = clicker:get_player_control().sneak
        local next_idx = rev and (((cur_idx - 2) % #MODE_ORDER) + 1) or ((cur_idx % #MODE_ORDER) + 1)
        local next_mode = MODE_ORDER[next_idx]
        update_chimney_infotext(pos, next_mode)
        C.play_sfx("default_place_node_metal", pos, 0.5, rev and 0.9 or 1.15)
        core.chat_send_player(pname, "[Kinetica Rails] Train Chimney Mode: " .. MODE_LABELS[next_mode])
    end,
})

local mat = C.get_craft_items()
core.register_craft({
    output = CONFIG.NODE_NAME,
    recipe = {
        {mat.iron,  mat.brass,  mat.iron},
        {mat.iron,  "",         mat.iron},
        {mat.alloy, mat.casing, mat.alloy},
    },
})
