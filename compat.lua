-- kinetica_rails/compat.lua
-- Thin compatibility bridge between Kinetica, Mineclonia/VoxeLibre, and Minetest Game.
-- Keeps kinetica_rails safe across future Kinetica updates and usable standalone.

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    STANDALONE_FLOOD_LIMIT     = 192,  -- Fallback block scan limit when Kinetica Super Glue is absent
    STANDALONE_SCAN_RADIUS     = 8,    -- Fallback carriage scan radius without Super Glue
    FIX_CREATIVE_TRACK_DIGGING = true, -- Instant AdvTrains track breaking in Mineclonia Creative mode
}

local C = {}
kinetica_rails.compat = C

C.has_kinetica = (core.get_modpath("kinetica") ~= nil) and (type(rawget(_G, "kinetica")) == "table")
C.has_mcl      = (core.get_modpath("mcl_core") ~= nil)
C.has_default  = (core.get_modpath("default") ~= nil)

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
    local wood  = C.has_mcl and "group:wood" or "group:wood"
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

-- Metadata snapshot/restore (preserves inventories, signs, filters, etc.)
function C.snapshot_meta(pos)
    local B = C.has_kinetica and kinetica.api and kinetica.api.bearings
    if B and B.snapshot_meta then
        return B.snapshot_meta(pos)
    end
    local meta = core.get_meta(pos)
    local t = meta:to_table()
    if t and t.inventory then
        local ser_inv = {}
        for listname, stacks in pairs(t.inventory) do
            ser_inv[listname] = {}
            for i, st in ipairs(stacks) do
                ser_inv[listname][i] = type(st) == "userdata" and st:to_string() or tostring(st or "")
            end
        end
        t.inventory = ser_inv
    end
    return t
end

function C.restore_meta(pos, snap)
    if not snap then return end
    local B = C.has_kinetica and kinetica.api and kinetica.api.bearings
    if B and B.restore_meta then
        B.restore_meta(pos, snap)
        return
    end
    local meta = core.get_meta(pos)
    if snap.fields then
        for k, v in pairs(snap.fields) do
            meta:set_string(k, tostring(v))
        end
    end
    if snap.inventory then
        local inv = meta:get_inventory()
        for listname, items in pairs(snap.inventory) do
            inv:set_size(listname, #items)
            for i, s in ipairs(items) do
                inv:set_stack(listname, i, ItemStack(s))
            end
        end
    end
end

-- Sliding door, glass block & glass pane classification helpers (keeps them out of opaque greedy boxes!)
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
    if C.is_sliding_door(name) or C.is_glass_pane(name) or C.is_glass_block(name) then return true end
    if C.is_seat_node(name) then return true end
    if kinetica_rails.is_train_controls and kinetica_rails.is_train_controls(name) then return true end
    local def = core.registered_nodes[name]
    if not def then return true end
    local dt = def.drawtype or "normal"
    if dt ~= "normal" then return true end
    if (def.light_source or 0) > 0 then return true end
    if core.get_item_group(name, "door") > 0 or core.get_item_group(name, "trapdoor") > 0 then return true end
    return false
end

-- Greedy mesh wrapper (uses Kinetica's greedy_merge_blocks on opaque solid cubes only;
-- keeps glass, panes, doors, seats, and 3D meshes in single_blocks so they never vanish!)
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
    local p = (param2 or 0) % 24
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
    return ax * 4 + r
end

-- Collects all connected blocks above `bogie_pos` using Kinetica Super Glue when available,
-- or a bounded flood-fill above the bogie in standalone mode.
function C.collect_glued_positions(bogie_pos, max_blocks, max_radius, exclude_hashes)
    local anchor_pos = {x = bogie_pos.x, y = bogie_pos.y + 1, z = bogie_pos.z}
    local anchor_node = core.get_node(anchor_pos)
    if anchor_node.name == "air" or anchor_node.name == "ignore" then
        -- Also check horizontal neighbors at bogie_pos.y for low-slung carriages built around the bogie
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

    local has_glue_api = C.has_kinetica and kinetica.api and kinetica.api.contraptions
        and kinetica.api.contraptions.get_glued_cluster_positions
    local sg = (not has_glue_api) and kinetica_rails.standalone_glue or nil
    local sg_positions = sg and sg.get_cluster_positions(anchor_pos) or {}

    if has_glue_api or (sg and #sg_positions > 0) then
        local src_list = has_glue_api and kinetica.api.contraptions.get_glued_cluster_positions(anchor_pos) or sg_positions
        for _, p in ipairs(src_list) do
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

    -- Collect Super Glue boxes if Kinetica glue API is active
    local glue_boxes  = {}
    local seen_gboxes = {}
    local get_boxes_fn = (C.has_kinetica and kinetica.api and kinetica.api.contraptions
        and kinetica.api.contraptions.get_glue_boxes_at)
        or (kinetica_rails.standalone_glue and kinetica_rails.standalone_glue.get_boxes_at)
    if get_boxes_fn then
        for _, wp in ipairs(raw_positions) do
            for _, gbox in ipairs(get_boxes_fn(wp)) do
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

function C.remove_glue_box(gbox_entity)
    if not gbox_entity then return end
    if C.has_kinetica and kinetica.api and kinetica.api.contraptions and kinetica.api.contraptions.remove_glue_box then
        kinetica.api.contraptions.remove_glue_box(gbox_entity)
    elseif kinetica_rails.standalone_glue then
        kinetica_rails.standalone_glue.remove_box(gbox_entity)
    elseif gbox_entity.object then
        gbox_entity.object:remove()
    end
end

function C.create_glue_box(minp, maxp, owner)
    if C.has_kinetica and kinetica.api and kinetica.api.contraptions and kinetica.api.contraptions.create_glue_box then
        kinetica.api.contraptions.create_glue_box(minp, maxp, owner)
    elseif kinetica_rails.standalone_glue then
        kinetica_rails.standalone_glue.create_box(minp, maxp, owner)
    end
end

-- ============================================================================
-- MINECLONIA CREATIVE-MODE INSTANT TRACK DIGGING FIX
-- AdvTrains registers tracks with Minetest Game dig groups, which makes them
-- dig slowly in Mineclonia Creative mode. Adding Mineclonia's creative_breakable
-- and pickaxey/handy groups makes tracks break instantly in Creative while
-- preserving normal Survival dig speed and AdvTrains's can_dig safety check.
-- ============================================================================
core.register_on_mods_loaded(function()
    if not CONFIG.FIX_CREATIVE_TRACK_DIGGING then return end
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
