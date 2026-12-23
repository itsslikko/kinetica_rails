-- kinetica_rails/compat.lua
-- Thin compatibility bridge between Kinetica, Mineclonia/VoxeLibre, and Minetest Game.
-- Handles Super Glue bridging, serialize_lib-safe metadata sanitization, Mineclonia
-- chest/double-chest persistence & visual fallbacks, and standalone mode.

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    STANDALONE_FLOOD_LIMIT            = 192,   -- Fallback block scan limit when Kinetica Super Glue is absent
    STANDALONE_SCAN_RADIUS            = 8,     -- Fallback carriage scan radius without Super Glue
    FIX_CREATIVE_TRACK_DIGGING        = false, -- Disabled by default; AdvTrains handles track digging & protection
    AUTO_INCLUDE_DOUBLE_CHEST_PARTNER = false, -- false = block half-glued double chests with warning; true = auto-include partner
    RESTART_KINETICA_STORAGE_TIMERS   = true,  -- Restart node timers on restored Kinetica storages containing items
    KINETICA_STORAGE_TIMER_SEC        = 0.25,  -- Timer interval when waking restored Kinetica storage nodes
    MCL_CHEST_ENTITY_SEARCH_RADIUS    = 0.45,  -- Radius used to clean/detect mcl_chests visual entities at a node
    META_FIELD_BLACKLIST              = {},    -- Optional set of volatile meta field names to omit from snapshots
}

local C = {}
kinetica_rails.compat = C

C.has_kinetica = (core.get_modpath("kinetica") ~= nil) and (type(rawget(_G, "kinetica")) == "table")
C.has_mcl      = (core.get_modpath("mcl_core") ~= nil)
C.has_default  = (core.get_modpath("default") ~= nil)

function C.should_auto_include_double_chest_partner()
    return CONFIG.AUTO_INCLUDE_DOUBLE_CHEST_PARTNER
end

-- Safe sound lookup
function C.get_metal_sounds()
    if mcl_sounds and mcl_sounds.node_sound_metal_defaults then
        return mcl_sounds.node_sound_metal_defaults()
    elseif default and default.node_sound_metal_defaults then
        return default.node_sound_metal_defaults()
    end
    return nil
end

function C.get_wood_sounds()
    if mcl_sounds and mcl_sounds.node_sound_wood_defaults then
        return mcl_sounds.node_sound_wood_defaults()
    elseif default and default.node_sound_wood_defaults then
        return default.node_sound_wood_defaults()
    end
    return nil
end

function C.play_sfx(name, pos, gain, pitch)
    if C.has_kinetica and kinetica.api and kinetica.api.sound and kinetica.api.sound.play_once then
        kinetica.api.sound.play_once(name, {pos = pos, gain = gain or 0.5, pitch = pitch or 1.0, max_hear_distance = 20})
        return
    end
    core.sound_play(name, {pos = pos, gain = gain or 0.5, pitch = pitch or 1.0, max_hear_distance = 20}, true)
end

-- Crafting material resolver (uses Kinetica Brass/Andesite when installed, otherwise MCL/MTG)
function C.get_craft_items()
    local iron  = C.has_mcl and "mcl_core:iron_ingot" or "default:steel_ingot"
    local wood  = "group:wood"
    local red   = core.registered_items["mcl_redstone:redstone"] and "mcl_redstone:redstone"
        or (core.registered_items["mesecons:redstone"] and "mesecons:redstone" or "default:mese_crystal_fragment")
    local alloy = core.registered_items["kinetica:andesite_alloy"] and "kinetica:andesite_alloy" or iron
    local brass = core.registered_items["kinetica:brass_ingot"] and "kinetica:brass_ingot"
        or (C.has_mcl and "mcl_core:gold_ingot" or "default:gold_ingot")
    local casing = core.registered_items["kinetica:brass_casing"] and "kinetica:brass_casing"
        or (core.registered_items["kinetica:andesite_casing"] and "kinetica:andesite_casing" or wood)
    return {
        iron   = iron,
        wood   = wood,
        red    = red,
        alloy  = alloy,
        brass  = brass,
        casing = casing,
    }
end

-- Seat detection (Kinetica Luxury Cushions or any node in group:seat)
function C.is_seat_node(name)
    if not name or name == "" then return false end
    if C.has_kinetica and kinetica.api and kinetica.api.seats and kinetica.api.seats.is_seat then
        if kinetica.api.seats.is_seat(name) then return true end
    end
    return core.get_item_group(name, "seat") > 0 or core.get_item_group(name, "kinetica_cushion") > 0
end

-- ============================================================================
-- DEEP METADATA SANITIZATION & RESTORATION (AdvTrains serialize_lib-safe)
-- Guarantees zero ItemStack userdata, functions, NaN/Inf, or cyclic tables ever
-- enter advtrains.wagons[wid].kinetica_data.
-- ============================================================================
local function is_finite_number(n)
    return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

local function itemstack_to_safe_string(st)
    local tv = type(st)
    if tv == "string" then
        return st
    elseif tv == "userdata" then
        local ok, s = pcall(function() return st:to_string() end)
        return (ok and type(s) == "string") and s or ""
    elseif tv == "table" and type(st.name) == "string" then
        local ok, s = pcall(function() return ItemStack(st):to_string() end)
        return (ok and type(s) == "string") and s or ""
    end
    return ""
end

function C.sanitize_meta_table(raw)
    if type(raw) ~= "table" then return nil end

    local clean_fields = nil
    if type(raw.fields) == "table" then
        for k, v in pairs(raw.fields) do
            if type(k) == "string" and not CONFIG.META_FIELD_BLACKLIST[k] then
                local tv = type(v)
                local out_v = nil
                if tv == "string" or tv == "boolean" then
                    out_v = v
                elseif is_finite_number(v) then
                    out_v = v
                elseif tv == "userdata" then
                    local ok, s = pcall(function() return v:to_string() end)
                    if ok and type(s) == "string" then out_v = s end
                end
                if out_v ~= nil then
                    if not clean_fields then clean_fields = {} end
                    clean_fields[k] = out_v
                end
            end
        end
    end

    local clean_inv = nil
    if type(raw.inventory) == "table" then
        for listname, stacks in pairs(raw.inventory) do
            if type(listname) == "string" and type(stacks) == "table" and #stacks > 0 then
                local ser_list = {}
                local any_nonempty = false
                for i = 1, #stacks do
                    local s = itemstack_to_safe_string(stacks[i])
                    ser_list[i] = s
                    if s ~= "" then any_nonempty = true end
                end
                if any_nonempty then
                    if not clean_inv then clean_inv = {} end
                    clean_inv[listname] = ser_list
                end
            end
        end
    end

    if not clean_fields and not clean_inv then
        return nil
    end
    local out = {}
    if clean_fields then out.fields = clean_fields end
    if clean_inv then out.inventory = clean_inv end
    return out
end

function C.snapshot_meta(pos)
    local raw = nil
    local B = C.has_kinetica and kinetica.api and kinetica.api.bearings
    if B and B.snapshot_meta then
        local ok, res = pcall(B.snapshot_meta, pos)
        if ok and type(res) == "table" then
            raw = res
        end
    end
    if not raw then
        local meta = core.get_meta(pos)
        raw = meta and meta:to_table() or nil
    end
    return C.sanitize_meta_table(raw)
end

function C.restore_meta(pos, snap)
    if type(snap) ~= "table" then return end
    local meta = core.get_meta(pos)
    if not meta then return end

    if type(snap.fields) == "table" then
        for k, v in pairs(snap.fields) do
            if type(k) == "string" and not CONFIG.META_FIELD_BLACKLIST[k] then
                meta:set_string(k, tostring(v))
            end
        end
    end

    local has_restored_items = false
    if type(snap.inventory) == "table" then
        local inv = meta:get_inventory()
        if inv then
            for listname, items in pairs(snap.inventory) do
                if type(listname) == "string" and type(items) == "table" then
                    inv:set_size(listname, #items)
                    for i = 1, #items do
                        local s = itemstack_to_safe_string(items[i])
                        inv:set_stack(listname, i, ItemStack(s))
                        if s ~= "" then has_restored_items = true end
                    end
                end
            end
        end
    end

    -- Wake up restored Kinetica storage timers (Depots, Chutes, Hoppers, etc.)
    if CONFIG.RESTART_KINETICA_STORAGE_TIMERS and has_restored_items then
        local node = core.get_node_or_nil(pos)
        local nname = node and node.name or ""
        if string.sub(nname, 1, 9) == "kinetica:" then
            local def = core.registered_nodes[nname]
            if def and def.on_timer then
                local timer = core.get_node_timer(pos)
                if timer and not timer:is_started() then
                    timer:start(CONFIG.KINETICA_STORAGE_TIMER_SEC)
                end
            end
        end
    end
end

-- ============================================================================
-- MINECLONIA CHEST / DOUBLE-CHEST SAFETY & AIRLIKE VISUAL FALLBACK
-- ============================================================================
function C.is_mcl_chest(name)
    if type(name) ~= "string" or name == "" then return false end
    if string.sub(name, 1, 11) == "mcl_chests:" then
        if string.find(name, "chest", 1, true) then
            return true
        end
    end
    local def = core.registered_nodes[name]
    if def and def.drawtype == "airlike" and (core.get_item_group(name, "chest_entity") > 0
       or string.find(name, "chest", 1, true)) then
        return true
    end
    return false
end

function C.get_mcl_double_chest_half(name)
    if type(name) ~= "string" or string.sub(name, 1, 11) ~= "mcl_chests:" then
        return nil, nil
    end
    local base, side = string.match(name, "^(mcl_chests:.+)_(left)$")
    if not side then
        base, side = string.match(name, "^(mcl_chests:.+)_(right)$")
    end
    return side, base
end

local function normalize_chest_family(base)
    if not base then return "" end
    -- Treat trapped_chest and trapped_chest_on as the same paired family
    return string.gsub(base, "_on$", "")
end

function C.find_double_chest_partner(pos, node)
    if not pos or not node or not node.name then return nil, nil end
    local side, base = C.get_mcl_double_chest_half(node.name)
    if not side or not base then return nil, nil end
    local other_side = (side == "left") and "right" or "left"
    local family = normalize_chest_family(base)
    local p2_dir = (node.param2 or 0) % 4

    -- Primary lookup via Mineclonia's mcl_util when available
    if rawget(_G, "mcl_util") and type(mcl_util.get_double_container_neighbor_pos) == "function" then
        local ok, npos = pcall(mcl_util.get_double_container_neighbor_pos, pos, node.param2 or 0, side)
        if ok and type(npos) == "table" then
            local nn = core.get_node(npos)
            local nside, nbase = C.get_mcl_double_chest_half(nn.name)
            if nside == other_side and normalize_chest_family(nbase) == family then
                return npos, nn
            end
        end
    end

    -- Fallback: scan 4 horizontal neighbors for opposite half with matching facing
    local dirs = {
        {x =  1, y = 0, z =  0}, {x = -1, y = 0, z =  0},
        {x =  0, y = 0, z =  1}, {x =  0, y = 0, z = -1},
    }
    for _, d in ipairs(dirs) do
        local npos = {x = pos.x + d.x, y = pos.y, z = pos.z + d.z}
        local nn = core.get_node(npos)
        local nside, nbase = C.get_mcl_double_chest_half(nn.name)
        if nside == other_side and normalize_chest_family(nbase) == family and ((nn.param2 or 0) % 4) == p2_dir then
            return npos, nn
        end
    end
    return nil, nil
end

function C.remove_mcl_chest_entities_at(pos)
    if not pos then return end
    local objs = core.get_objects_inside_radius(pos, CONFIG.MCL_CHEST_ENTITY_SEARCH_RADIUS)
    for _, obj in ipairs(objs or {}) do
        local le = obj and obj:get_luaentity()
        if le and type(le.name) == "string" and string.sub(le.name, 1, 11) == "mcl_chests:" then
            obj:remove()
        end
    end
end

-- Safely removes a block during contraption assembly:
--   1. Clears world inventories first so on_destruct NEVER dupes items onto the ground.
--   2. Uses swap_node("air") + entity cleanup for Mineclonia chests so partner halves
--      aren't corrupted mid-loop and no orphan visual chest entities stay behind.
function C.safe_remove_contraption_node(pos, node_name)
    if not pos then return end
    local name = node_name or core.get_node(pos).name

    -- Clear all inventory lists before removal to eliminate on_destruct item dupes
    local meta = core.get_meta(pos)
    if meta then
        local t = meta:to_table()
        if t and type(t.inventory) == "table" then
            local inv = meta:get_inventory()
            if inv then
                for listname, _ in pairs(t.inventory) do
                    inv:set_list(listname, {})
                end
            end
        end
    end

    if C.is_mcl_chest(name) then
        if meta then meta:from_table(nil) end
        core.swap_node(pos, {name = "air"})
        C.remove_mcl_chest_entities_at(pos)
    else
        core.remove_node(pos)
    end
end

-- Pass 1 of disassembly/rollback: place node without prematurely spawning broken
-- single-half Mineclonia double-chest entities before the partner node exists.
function C.place_restored_node(pos, name, param2)
    if not pos or not name then return end
    local p2 = param2 or 0
    if C.is_mcl_chest(name) then
        C.remove_mcl_chest_entities_at(pos)
        core.swap_node(pos, {name = name, param2 = p2})
    else
        core.set_node(pos, {name = name, param2 = p2})
    end
end

-- Pass 2 of disassembly/rollback: restore metadata and spawn Mineclonia chest
-- visual entities once both double-chest halves are present in the world.
function C.finalize_restored_node(pos, name, param2, meta_snap)
    if not pos or not name then return end
    local p2 = param2 or 0

    if C.is_mcl_chest(name) then
        C.remove_mcl_chest_entities_at(pos)
        local def = core.registered_nodes[name]
        local mc = rawget(_G, "mcl_chests")

        -- Ensure baseline inventory & formspec exist even if the saved chest was empty
        if def and def.on_construct then
            pcall(def.on_construct, pos)
        end
        if meta_snap then
            C.restore_meta(pos, meta_snap)
        end

        local meta = core.get_meta(pos)
        local inv = meta and meta:get_inventory()
        if inv and inv:get_size("main") == 0 then
            inv:set_size("main", 27)
        end

        -- Verify a visual entity exists; if on_construct didn't spawn one, invoke Mineclonia's helper
        local has_ent = false
        for _, obj in ipairs(core.get_objects_inside_radius(pos, CONFIG.MCL_CHEST_ENTITY_SEARCH_RADIUS) or {}) do
            local le = obj and obj:get_luaentity()
            if le and type(le.name) == "string" and string.sub(le.name, 1, 11) == "mcl_chests:" then
                has_ent = true
                break
            end
        end
        if not has_ent and type(mc) == "table" then
            if type(mc.select_and_spawn_entity) == "function" then
                pcall(mc.select_and_spawn_entity, pos, {name = name, param2 = p2})
            elseif type(mc.find_or_create_entity) == "function" then
                pcall(mc.find_or_create_entity, pos, name, nil, p2)
            end
        end
        return
    end

    if meta_snap then
        C.restore_meta(pos, meta_snap)
    end
end

-- Visual cube fallback for airlike Mineclonia chest nodes when rendered on a moving
-- train contraption entity (consumed by bogie.lua so chests stay visible while riding).
local function resolve_node_tile(candidates, fallback_tex)
    for _, nname in ipairs(candidates) do
        local def = core.registered_nodes[nname]
        if def and type(def.tiles) == "table" and def.tiles[1] then
            local t = def.tiles[1]
            if type(t) == "table" then t = t.name end
            if type(t) == "string" and t ~= "" then
                return t
            end
        end
    end
    return fallback_tex
end

local function build_chest_cube_textures(kind)
    if C.has_default and not C.has_mcl then
        return {
            "default_chest_top.png",
            "default_chest_top.png",
            "default_chest_side.png",
            "default_chest_side.png",
            "default_chest_side.png",
            "default_chest_front.png",
        }
    end
    if kind == "ender" then
        local base = resolve_node_tile({"mcl_core:obsidian", "default:obsidian"}, "default_obsidian.png")
        local gold = resolve_node_tile({"mcl_core:goldblock", "default:goldblock"}, "default_gold_block.png")
        local top   = "(" .. base .. ")^[colorize:#163038:90"
        local side  = "(" .. base .. ")^[colorize:#122830:110"
        local front = side .. "^([combine:16x16:6,5=(" .. gold .. "\\^[resize\\:4x4))"
        return {top, top, side, side, side, front}
    end
    local wood  = resolve_node_tile({"mcl_trees:wood_oak", "mcl_core:wood", "default:wood"}, "default_wood.png")
    local iron  = resolve_node_tile({"mcl_core:ironblock", "default:steelblock"}, "default_steel_block.png")
    local top   = "(" .. wood .. ")^[colorize:#5C3A18:85"
    local side  = "(" .. wood .. ")^[colorize:#4B2E12:95"
    local latch = (kind == "trapped")
        and "(" .. iron .. "\\^[colorize\\:#C62828\\:140\\^[resize\\:4x4)"
        or  "(" .. iron .. "\\^[resize\\:4x4)"
    local front = side .. "^([combine:16x16:6,5=" .. latch .. ")"
    return {top, top, side, side, side, front}
end

function C.get_airlike_visual_fallback(name)
    if not C.is_mcl_chest(name) then return nil end
    local def = core.registered_nodes[name]
    if def and def.drawtype ~= "airlike" then return nil end

    local kind = "normal"
    if string.find(name, "ender", 1, true) then
        kind = "ender"
    elseif string.find(name, "trapped", 1, true) then
        kind = "trapped"
    end

    return {
        visual        = "cube",
        visual_size   = {x = 0.875, y = 0.875, z = 0.875},
        textures      = build_chest_cube_textures(kind),
        kind          = kind,
    }
end

-- ============================================================================
-- VISUAL CLASSIFICATION & GREEDY MESHING
-- ============================================================================
function C.is_sliding_door(name)
    if not name or name == "" then return false end
    if C.has_kinetica and kinetica.is_sliding_door and kinetica.is_sliding_door(name) then
        return true
    end
    return core.get_item_group(name, "kinetica_sliding_door") > 0
end

function C.get_sliding_door_info(name)
    if C.has_kinetica and kinetica.get_sliding_door_info then
        return kinetica.get_sliding_door_info(name)
    end
    return nil
end

function C.is_glass_pane(name)
    if not name or name == "" then return false end
    if core.get_item_group(name, "pane") > 0 then return true end
    if string.find(name, "pane", 1, true) then
        local def = core.registered_nodes[name]
        if def and def.drawtype == "nodebox" then return true end
    end
    return false
end

function C.is_glass_block(name)
    if not name or name == "" then return false end
    local def = core.registered_nodes[name]
    if not def then return false end
    local dt = def.drawtype or "normal"
    if dt == "glasslike" or dt == "glasslike_framed" or dt == "glasslike_framed_optional"
       or dt == "allfaces" or dt == "allfaces_optional" then
        return true
    end
    return core.get_item_group(name, "glass") > 0 and dt == "normal"
end

function C.is_non_mergeable_visual(name)
    if not name or name == "" then return true end
    if C.is_mcl_chest(name) then return true end
    if C.is_sliding_door(name) or C.is_glass_pane(name) or C.is_glass_block(name) then return true end
    if C.is_seat_node(name) then return true end
    if kinetica_rails.is_train_controls and kinetica_rails.is_train_controls(name) then return true end
    if kinetica_rails.is_train_chimney and kinetica_rails.is_train_chimney(name) then return true end
    local def = core.registered_nodes[name]
    if not def then return true end
    local dt = def.drawtype or "normal"
    if dt ~= "normal" then return true end
    if (def.light_source or 0) > 0 then return true end
    if core.get_item_group(name, "door") > 0 or core.get_item_group(name, "trapdoor") > 0 then return true end
    return false
end

-- Greedy mesh wrapper (uses Kinetica's greedy_merge_blocks on opaque solid cubes only;
-- keeps glass, panes, doors, seats, chests, and 3D meshes in single_blocks so they never vanish!)
function C.greedy_merge_blocks(blocks)
    if not blocks or #blocks == 0 then
        return {}, {}, nil
    end
    local B = C.has_kinetica and kinetica.api and kinetica.api.bearings
    if B and B.greedy_merge_blocks and B.build_tiled_face then
        local opaque_clean = {}
        local passthrough  = {}
        for _, b in ipairs(blocks) do
            if not b or not b.rel or not b.name then
                return {}, blocks, nil
            end
            local rx = math.floor(b.rel.x + 0.5)
            local ry = math.floor(b.rel.y + 0.5)
            local rz = math.floor(b.rel.z + 0.5)
            local is_int = (math.abs(b.rel.x - rx) <= 1e-3
                        and math.abs(b.rel.y - ry) <= 1e-3
                        and math.abs(b.rel.z - rz) <= 1e-3)
            if is_int and not C.is_non_mergeable_visual(b.name) then
                opaque_clean[#opaque_clean + 1] = {
                    name   = b.name,
                    param2 = b.param2 or 0,
                    rel    = {x = rx, y = ry, z = rz},
                    meta   = b.meta,
                }
            else
                passthrough[#passthrough + 1] = b
            end
        end
        if #opaque_clean == 0 then
            return {}, passthrough, B.build_tiled_face
        end
        local ok, merged, singles = pcall(B.greedy_merge_blocks, opaque_clean)
        if ok and type(merged) == "table" and type(singles) == "table" then
            for _, pb in ipairs(passthrough) do
                singles[#singles + 1] = pb
            end
            return merged, singles, B.build_tiled_face
        end
        core.log("warning", "[kinetica_rails] greedy_merge_blocks fallback: " .. tostring(merged))
    end
    return {}, blocks, nil
end

-- Facedir -> Euler degrees for child entity attachment
function C.facedir_to_euler(param2)
    if C.has_kinetica and kinetica.api and kinetica.api.math and kinetica.api.math.facedir_to_euler then
        return kinetica.api.math.facedir_to_euler(param2)
    end
    local p = (param2 or 0) % 24
    local rot = p % 4
    local ax  = math.floor(p / 4)
    local yaw_deg = -(rot * 90)
    if ax == 0 then return {x = 0, y = yaw_deg, z = 0}
    elseif ax == 1 then return {x = 90, y = yaw_deg, z = 0}
    elseif ax == 2 then return {x = -90, y = yaw_deg, z = 0}
    elseif ax == 3 then return {x = 0, y = yaw_deg, z = -90}
    elseif ax == 4 then return {x = 0, y = yaw_deg, z = 90}
    else return {x = 180, y = yaw_deg, z = 0} end
end

-- Rotate a facedir param2 clockwise around +Y by `steps` (0..3)
local CW_AXISDIR = {
    [0] = 0, [5] = 5,
    [1] = 3, [3] = 2, [2] = 4, [4] = 1,
}

function C.rotate_facedir_y(param2, steps)
    local s = (steps or 0) % 4
    if s == 0 then return param2 or 0 end
    local raw = param2 or 0
    local color_bits = math.floor(raw / 32) * 32
    local p  = (raw % 32) % 24
    local ax = math.floor(p / 4)
    local r  = p % 4
    for _ = 1, s do
        if ax == 0 then
            r = (r + 1) % 4
        elseif ax == 5 then
            r = (r + 3) % 4
        else
            ax = CW_AXISDIR[ax] or ax
        end
    end
    return color_bits + ax * 4 + r
end

-- Rotate a wallmounted / colorwallmounted param2 clockwise around +Y by `steps` (0..3)
-- Luanti wallmounted lower 3 bits: 0=+Y(ceil), 1=-Y(floor), 2=+X, 3=-X, 4=+Z, 5=-Z
local CW_WALLMOUNTED = {
    [0] = 0, [1] = 1,
    [4] = 2, [2] = 5, [5] = 3, [3] = 4,
}

function C.rotate_wallmounted_y(param2, steps)
    local s = (steps or 0) % 4
    if s == 0 then return param2 or 0 end
    local raw = param2 or 0
    local color_bits = math.floor(raw / 8) * 8
    local w = raw % 8
    for _ = 1, s do
        w = CW_WALLMOUNTED[w] or w
    end
    return color_bits + w
end

function C.rotate_param2_y(def, param2, steps)
    local pt2 = def and def.paramtype2
    if pt2 == "facedir" or pt2 == "colorfacedir" then
        return C.rotate_facedir_y(param2, steps)
    elseif pt2 == "wallmounted" or pt2 == "colorwallmounted" then
        return C.rotate_wallmounted_y(param2, steps)
    end
    return param2 or 0
end

-- Transform a local nodebox point (x, y, z) by Luanti facedir param2
local function transform_point_facedir(x, y, z, param2)
    local p  = ((param2 or 0) % 32) % 24
    local ax = math.floor(p / 4)
    local r  = p % 4
    -- First apply horizontal CW rotation r around +Y
    local rx, ry, rz = x, y, z
    if r == 1 then
        rx, rz = z, -x
    elseif r == 2 then
        rx, rz = -x, -z
    elseif r == 3 then
        rx, rz = -z, x
    end
    -- Then tilt +Y onto facedir axisdir
    if ax == 0 then
        return rx, ry, rz
    elseif ax == 1 then
        return rx, -rz, ry
    elseif ax == 2 then
        return rx, rz, -ry
    elseif ax == 3 then
        return ry, -rx, rz
    elseif ax == 4 then
        return -ry, rx, rz
    else
        return -rx, -ry, rz
    end
end

-- Transform a local wall_side point (defined on -X wall) by wallmounted lower 3 bits
local function transform_point_wallmounted(x, y, z, w)
    if w == 2 then
        return -x, y, -z   -- +X wall
    elseif w == 4 then
        return z, y, -x    -- +Z wall
    elseif w == 5 then
        return -z, y, x    -- -Z wall
    end
    return x, y, z         -- 0, 1, 3 (-X wall / floor / ceiling)
end

local function extract_box_list(spec)
    if type(spec) ~= "table" then return nil end
    if type(spec[1]) == "number" and #spec >= 6 then
        return { spec }
    end
    if type(spec[1]) == "table" and type(spec[1][1]) == "number" then
        return spec
    end
    return nil
end

-- Resolves nodebox geometry so off-center blocks (buttons, trapdoors, pressure plates,
-- carpets, slabs, levers) stay flush against their wall/floor instead of floating in
-- the voxel center under visual = "wielditem".
function C.resolve_nodebox_visual(def, param2)
    if not def or def.drawtype ~= "nodebox" or type(def.node_box) ~= "table" then
        return nil
    end
    local nb  = def.node_box
    local nbt = nb.type
    local pt2 = def.paramtype2

    if nbt == "wallmounted" then
        local w = (param2 or 0) % 8
        local raw_box
        if w == 0 then
            raw_box = nb.wall_top or {-0.5, 0.4375, -0.5, 0.5, 0.5, 0.5}
        elseif w == 1 then
            raw_box = nb.wall_bottom or {-0.5, -0.5, -0.5, 0.5, -0.4375, 0.5}
        else
            raw_box = nb.wall_side or {-0.5, -0.5, -0.5, -0.4375, 0.5, 0.5}
        end
        local boxes = extract_box_list(raw_box)
        if not boxes or #boxes == 0 then return nil end

        if #boxes == 1 then
            local b = boxes[1]
            local ax1, ay1, az1 = transform_point_wallmounted(b[1], b[2], b[3], w)
            local ax2, ay2, az2 = transform_point_wallmounted(b[4], b[5], b[6], w)
            local x1, x2 = math.min(ax1, ax2), math.max(ax1, ax2)
            local y1, y2 = math.min(ay1, ay2), math.max(ay1, ay2)
            local z1, z2 = math.min(az1, az2), math.max(az1, az2)
            local sx, sy, sz = x2 - x1, y2 - y1, z2 - z1
            if sx > 0.005 and sy > 0.005 and sz > 0.005 then
                return {
                    mode   = "cube",
                    center = {x = (x1 + x2) * 0.5, y = (y1 + y2) * 0.5, z = (z1 + z2) * 0.5},
                    size   = {x = sx, y = sy, z = sz},
                    euler  = {x = 0, y = 0, z = 0},
                }
            end
        end
        -- Multi-box wallmounted fallback: shift wielditem by combined centroid
        local minx, miny, minz =  99,  99,  99
        local maxx, maxy, maxz = -99, -99, -99
        for _, b in ipairs(boxes) do
            local ax1, ay1, az1 = transform_point_wallmounted(b[1], b[2], b[3], w)
            local ax2, ay2, az2 = transform_point_wallmounted(b[4], b[5], b[6], w)
            minx = math.min(minx, ax1, ax2); maxx = math.max(maxx, ax1, ax2)
            miny = math.min(miny, ay1, ay2); maxy = math.max(maxy, ay1, ay2)
            minz = math.min(minz, az1, az2); maxz = math.max(maxz, az1, az2)
        end
        local cx, cy, cz = (minx + maxx) * 0.5, (miny + maxy) * 0.5, (minz + maxz) * 0.5
        if math.abs(cx) > 0.02 or math.abs(cy) > 0.02 or math.abs(cz) > 0.02 then
            return { mode = "offset_wield", offset = {x = cx, y = cy, z = cz} }
        end
        return nil
    end

    if nbt == "fixed" then
        local boxes = extract_box_list(nb.fixed)
        if not boxes or #boxes == 0 then return nil end
        local is_fd = (pt2 == "facedir" or pt2 == "colorfacedir")

        if #boxes == 1 then
            local b = boxes[1]
            local sx, sy, sz = math.abs(b[4] - b[1]), math.abs(b[5] - b[2]), math.abs(b[6] - b[3])
            if sx <= 0.005 or sy <= 0.005 or sz <= 0.005 then return nil end
            local cx, cy, cz = (b[1] + b[4]) * 0.5, (b[2] + b[5]) * 0.5, (b[3] + b[6]) * 0.5

            if not is_fd then
                return {
                    mode   = "cube",
                    center = {x = cx, y = cy, z = cz},
                    size   = {x = sx, y = sy, z = sz},
                    euler  = {x = 0, y = 0, z = 0},
                }
            end

            local p  = ((param2 or 0) % 32) % 24
            local ax = math.floor(p / 4)
            local r  = p % 4
            if ax == 0 then
                local rcx, rcy, rcz = transform_point_facedir(cx, cy, cz, p)
                return {
                    mode   = "cube",
                    center = {x = rcx, y = rcy, z = rcz},
                    size   = {x = sx, y = sy, z = sz},
                    euler  = {x = 0, y = -(r * 90), z = 0},
                }
            else
                -- Non-upright facedir (e.g., top slabs, ceiling buttons, wall trapdoors):
                -- compute exact transformed AABB so geometry & placement are never inverted
                local ax1, ay1, az1 = transform_point_facedir(b[1], b[2], b[3], p)
                local ax2, ay2, az2 = transform_point_facedir(b[4], b[5], b[6], p)
                local x1, x2 = math.min(ax1, ax2), math.max(ax1, ax2)
                local y1, y2 = math.min(ay1, ay2), math.max(ay1, ay2)
                local z1, z2 = math.min(az1, az2), math.max(az1, az2)
                return {
                    mode   = "cube",
                    center = {x = (x1 + x2) * 0.5, y = (y1 + y2) * 0.5, z = (z1 + z2) * 0.5},
                    size   = {x = x2 - x1, y = y2 - y1, z = z2 - z1},
                    euler  = {x = 0, y = 0, z = 0},
                }
            end
        end

        -- Multi-box fixed nodebox: only offset if combined centroid is genuinely off-center
        local minx, miny, minz =  99,  99,  99
        local maxx, maxy, maxz = -99, -99, -99
        for _, b in ipairs(boxes) do
            local ax1, ay1, az1 = b[1], b[2], b[3]
            local ax2, ay2, az2 = b[4], b[5], b[6]
            if is_fd then
                ax1, ay1, az1 = transform_point_facedir(ax1, ay1, az1, param2)
                ax2, ay2, az2 = transform_point_facedir(ax2, ay2, az2, param2)
            end
            minx = math.min(minx, ax1, ax2); maxx = math.max(maxx, ax1, ax2)
            miny = math.min(miny, ay1, ay2); maxy = math.max(maxy, ay1, ay2)
            minz = math.min(minz, az1, az2); maxz = math.max(maxz, az1, az2)
        end
        local cx, cy, cz = (minx + maxx) * 0.5, (miny + maxy) * 0.5, (minz + maxz) * 0.5
        if math.abs(cx) > 0.04 or math.abs(cy) > 0.04 or math.abs(cz) > 0.04 then
            return { mode = "offset_wield", offset = {x = cx, y = cy, z = cz} }
        end
    end

    return nil
end

-- ============================================================================
-- SUPER GLUE BRIDGE (Kinetica Super Glue + Standalone Rail Glue)
-- ============================================================================
local function get_kinetica_cluster_fn()
    if not C.has_kinetica then return nil end
    if kinetica.api and kinetica.api.contraptions and kinetica.api.contraptions.get_glued_cluster_positions then
        return kinetica.api.contraptions.get_glued_cluster_positions
    end
    if type(kinetica.get_glued_cluster_positions) == "function" then
        return kinetica.get_glued_cluster_positions
    end
    return nil
end

local function get_kinetica_boxes_at_fn()
    if not C.has_kinetica then return nil end
    if kinetica.api and kinetica.api.contraptions and kinetica.api.contraptions.get_glue_boxes_at then
        return kinetica.api.contraptions.get_glue_boxes_at
    end
    if type(kinetica.get_glue_boxes_at) == "function" then
        return kinetica.get_glue_boxes_at
    end
    return nil
end

-- Collects all connected blocks above `bogie_pos` using Kinetica Super Glue when available,
-- or a bounded flood-fill above the bogie in standalone mode.
function C.collect_glued_positions(bogie_pos, max_blocks, max_radius, exclude_hashes)
    local anchor_pos = {x = bogie_pos.x, y = bogie_pos.y + 1, z = bogie_pos.z}
    local anchor_node = core.get_node(anchor_pos)
    if anchor_node.name == "air" or anchor_node.name == "ignore" then
        local found_alt = nil
        for _, d in ipairs({{x=1,y=0,z=0},{x=-1,y=0,z=0},{x=0,y=0,z=1},{x=0,y=0,z=-1}}) do
            local np = {x = bogie_pos.x + d.x, y = bogie_pos.y, z = bogie_pos.z + d.z}
            local nn = core.get_node(np).name
            if nn ~= "air" and nn ~= "ignore" and not advtrains.is_track(nn) then
                found_alt = np
                break
            end
        end
        if not found_alt then
            return {}, {}
        end
        anchor_pos = found_alt
    end

    local raw_positions = {}
    local seen = {}
    if exclude_hashes then
        for h, v in pairs(exclude_hashes) do seen[h] = v end
    end
    seen[core.hash_node_position(bogie_pos)] = true

    local k_cluster_fn = get_kinetica_cluster_fn()
    local sg = (not k_cluster_fn) and kinetica_rails.standalone_glue or nil
    local sg_positions = sg and sg.get_cluster_positions(anchor_pos) or {}

    if k_cluster_fn or (sg and #sg_positions > 0) then
        local src_list = k_cluster_fn and k_cluster_fn(anchor_pos) or sg_positions
        for _, p in ipairs(src_list or {}) do
            local h = core.hash_node_position(p)
            if not seen[h] then
                if math.abs(p.x - bogie_pos.x) <= max_radius
                   and math.abs(p.y - bogie_pos.y) <= max_radius
                   and math.abs(p.z - bogie_pos.z) <= max_radius then
                    seen[h] = true
                    raw_positions[#raw_positions + 1] = p
                end
            end
        end
        local ah = core.hash_node_position(anchor_pos)
        if not seen[ah] then
            seen[ah] = true
            raw_positions[#raw_positions + 1] = anchor_pos
        end
    else
        -- Standalone fallback: BFS over contiguous non-track blocks at y >= bogie_pos.y + 1
        local limit = math.min(max_blocks, CONFIG.STANDALONE_FLOOD_LIMIT)
        local rad   = math.min(max_radius, CONFIG.STANDALONE_SCAN_RADIUS)
        local min_y = anchor_pos.y
        local queue = {anchor_pos}
        seen[core.hash_node_position(anchor_pos)] = true
        local head = 1
        local dirs = {
            {x=1,y=0,z=0},{x=-1,y=0,z=0},
            {x=0,y=1,z=0},{x=0,y=-1,z=0},
            {x=0,y=0,z=1},{x=0,y=0,z=-1},
        }
        while head <= #queue and #raw_positions < limit do
            local cur = queue[head]; head = head + 1
            raw_positions[#raw_positions + 1] = cur
            for _, d in ipairs(dirs) do
                local np = {x = cur.x + d.x, y = cur.y + d.y, z = cur.z + d.z}
                if np.y >= min_y
                   and math.abs(np.x - bogie_pos.x) <= rad
                   and math.abs(np.y - bogie_pos.y) <= rad
                   and math.abs(np.z - bogie_pos.z) <= rad then
                    local nh = core.hash_node_position(np)
                    if not seen[nh] then
                        local nn = core.get_node(np).name
                        if nn ~= "air" and nn ~= "ignore" and not advtrains.is_track(nn) then
                            seen[nh] = true
                            queue[#queue + 1] = np
                        end
                    end
                end
            end
        end
    end

    local glue_boxes  = {}
    local seen_gboxes = {}
    local get_boxes_fn = get_kinetica_boxes_at_fn()
        or (kinetica_rails.standalone_glue and kinetica_rails.standalone_glue.get_boxes_at)
    if get_boxes_fn then
        for _, wp in ipairs(raw_positions) do
            for _, gbox in ipairs(get_boxes_fn(wp) or {}) do
                if not seen_gboxes[gbox] and gbox.minp and gbox.maxp then
                    seen_gboxes[gbox] = true
                    glue_boxes[#glue_boxes + 1] = {
                        entity = gbox,
                        minp   = vector.new(gbox.minp.x, gbox.minp.y, gbox.minp.z),
                        maxp   = vector.new(gbox.maxp.x, gbox.maxp.y, gbox.maxp.z),
                    }
                end
            end
        end
    end

    return raw_positions, glue_boxes
end

local function purge_from_kinetica_active_boxes(gbox_entity)
    if not C.has_kinetica or type(kinetica.active_glue_boxes) ~= "table" then return end
    local ab = kinetica.active_glue_boxes
    if ab[gbox_entity] ~= nil then
        ab[gbox_entity] = nil
    end
    local obj = type(gbox_entity) == "table" and gbox_entity.object or nil
    if obj and ab[obj] ~= nil then
        ab[obj] = nil
    end
    local to_clear = {}
    for k, v in pairs(ab) do
        if v == gbox_entity or (obj and v == obj) then
            to_clear[#to_clear + 1] = k
        end
    end
    -- Remove array indices in reverse if numeric, otherwise nil out map keys
    table.sort(to_clear, function(a, b)
        if type(a) == "number" and type(b) == "number" then return a > b end
        return tostring(a) > tostring(b)
    end)
    for _, k in ipairs(to_clear) do
        if type(k) == "number" and k >= 1 and k <= #ab then
            table.remove(ab, k)
        else
            ab[k] = nil
        end
    end
end

function C.remove_glue_box(gbox_entity)
    if not gbox_entity then return end
    if C.has_kinetica and kinetica.api and kinetica.api.contraptions and kinetica.api.contraptions.remove_glue_box then
        pcall(kinetica.api.contraptions.remove_glue_box, gbox_entity)
    elseif C.has_kinetica and type(kinetica.remove_super_glue_box) == "function" then
        pcall(kinetica.remove_super_glue_box, gbox_entity)
    elseif kinetica_rails.standalone_glue then
        kinetica_rails.standalone_glue.remove_box(gbox_entity)
    elseif type(gbox_entity) == "table" and gbox_entity.object and gbox_entity.object:get_luaentity() then
        gbox_entity.object:remove()
    end
    purge_from_kinetica_active_boxes(gbox_entity)
end

function C.create_glue_box(minp, maxp, owner)
    if not minp or not maxp then return nil end
    local nmin = {
        x = math.min(minp.x, maxp.x),
        y = math.min(minp.y, maxp.y),
        z = math.min(minp.z, maxp.z),
    }
    local nmax = {
        x = math.max(minp.x, maxp.x),
        y = math.max(minp.y, maxp.y),
        z = math.max(minp.z, maxp.z),
    }
    if C.has_kinetica and kinetica.api and kinetica.api.contraptions and kinetica.api.contraptions.create_glue_box then
        return kinetica.api.contraptions.create_glue_box(nmin, nmax, owner)
    elseif C.has_kinetica and type(kinetica.create_super_glue_box) == "function" then
        return kinetica.create_super_glue_box(nmin, nmax, owner)
    elseif kinetica_rails.standalone_glue then
        return kinetica_rails.standalone_glue.create_box(nmin, nmax, owner)
    end
    return nil
end

-- ============================================================================
-- OPTIONAL MINECLONIA CREATIVE TRACK DIGGING OVERRIDE (OFF BY DEFAULT)
-- Disabled by default because AdvTrains enforces its own track digging and
-- occupied-track protection hooks. Set CONFIG.FIX_CREATIVE_TRACK_DIGGING = true
-- only if you explicitly want to add creative_breakable groups to tracks.
-- ============================================================================
if CONFIG.FIX_CREATIVE_TRACK_DIGGING then
    core.register_on_mods_loaded(function()
        for name, def in pairs(core.registered_nodes) do
            if def and def.groups and def.groups.advtrains_track then
                local g = table.copy(def.groups)
                g.creative_breakable = 1
                g.handy              = g.handy or 1
                g.pickaxey           = g.pickaxey or 1
                core.override_item(name, {
                    groups        = g,
                    _mcl_hardness = def._mcl_hardness or 0.7,
                })
            end
        end
    end)
end
