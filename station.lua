-- kinetica_rails/station.lua
-- Create-style Train Station: Assembles Single-Bogie and Multi-Bogie carriages
-- (with or without Train Controls) into coupled AdvTrains trains, centers each
-- carriage geometrically to eliminate bumper gaps, protects Mineclonia double
-- chests and inventories from duping, and disassembles cleanly with Super Glue.

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local function get_clamped_int(key, default_val, min_val, max_val)
    local v = tonumber(core.settings:get(key))
    if not v then return default_val end
    v = math.floor(v + 0.5)
    if v < min_val then return min_val end
    if v > max_val then return max_val end
    return v
end

local function get_clamped_float(key, default_val, min_val, max_val)
    local v = tonumber(core.settings:get(key))
    if not v then return default_val end
    if v < min_val then return min_val end
    if v > max_val then return max_val end
    return v
end

local CONFIG = {
    NODE_NAME                      = "kinetica_rails:train_station",
    MAX_CARRIAGE_BLOCKS            = 384,  -- Max blocks per carriage
    MAX_CARRIAGE_RADIUS            = 14,   -- Max scan radius per carriage
    MAX_STATION_SCAN_LEN           = 36,   -- Symmetric scan range (+/- blocks) along track
    MAX_CARRIAGES                  = 6,    -- Max coupled carriages per assembly
    REQUIRE_CONTROLS               = core.settings:get_bool("kinetica_rails_require_controls", false),
    MAX_BOGIES_PER_CARRIAGE        = get_clamped_int("kinetica_rails_max_bogies_per_carriage", 2, 1, 8),
    MIN_BOGIE_SPACING              = 2,    -- Min block spacing between adjacent bogies on one carriage
    MAX_CARRIAGE_WHEELBASE         = get_clamped_int("kinetica_rails_max_carriage_wheelbase", 12, 2, 24),
    COUPLING_GAP_BLOCKS            = get_clamped_float("kinetica_rails_coupling_gap", 2.0, 0.0, 4.0),
    DISASSEMBLE_SEARCH_RADIUS      = 12.0, -- Fallback stopped-train lookup radius along track
    AUTO_LOWER_CARRIAGE_TO_BOLSTER = true, -- Automatically drop assembled blocks flush onto low bolster
}

local C   = kinetica_rails.compat
local API = kinetica_rails.api

local STEP_LABELS = {
    [0] = "North (+Z)",
    [1] = "East (+X)",
    [2] = "South (-Z)",
    [3] = "West (-X)",
}

-- ============================================================================
-- TRACK DETECTION & CARDINAL ALIGNMENT HELPERS
-- ============================================================================
local function find_station_track(station_pos)
    local offsets = {
        {x =  1, y =  0, z =  0}, {x = -1, y =  0, z =  0},
        {x =  0, y =  0, z =  1}, {x =  0, y =  0, z = -1},
        {x =  1, y = -1, z =  0}, {x = -1, y = -1, z =  0},
        {x =  0, y = -1, z =  1}, {x =  0, y = -1, z = -1},
    }
    for _, o in ipairs(offsets) do
        local tp = {x = station_pos.x + o.x, y = station_pos.y + o.y, z = station_pos.z + o.z}
        local tn = core.get_node(tp)
        if advtrains.is_track(tn.name) then
            local conns = advtrains.get_track_connections(tn.name, tn.param2)
            if conns and #conns >= 2 then
                return tp, tn, conns
            end
        end
    end
    return nil
end

-- Returns canonical straight axis ("ns" or "ew") for a flat straight cardinal track, or nil
local function get_straight_track_axis(conns)
    if not conns or #conns ~= 2 then return nil end
    local c1, c2 = conns[1], conns[2]
    if (c1.y or 0) ~= 0 or (c2.y or 0) ~= 0 then return nil end
    if (c1.c % 4) ~= 0 or (c2.c % 4) ~= 0 or math.abs(c1.c - c2.c) ~= 8 then return nil end
    if c1.c == 0 or c1.c == 8 then
        return "ns"
    end
    return "ew"
end

-- Find the AdvTrains connection ID pointing along cardinal `step` (0..3)
local function get_connid_for_step(track_pos, conns, step)
    local fwd = API.step_to_fwd(step)
    for cid = 1, #conns do
        local np = advtrains.get_adjacent_rail(track_pos, conns, cid)
        if np then
            local dx, dz = np.x - track_pos.x, np.z - track_pos.z
            if dx == fwd.x and dz == fwd.z and math.abs(np.y - track_pos.y) < 0.05 then
                return cid
            end
        end
    end
    local step_yaw = math.atan2(-fwd.x, fwd.z)
    return advtrains.yawToClosestConn(step_yaw, conns)
end

-- Resolve station's persistent assembly direction (locked in node meta, toggleable in UI)
local function resolve_station_direction(station_pos, track_pos, conns, player)
    local axis = get_straight_track_axis(conns)
    if not axis then return nil, nil end

    local meta = core.get_meta(station_pos)
    local flip = meta:get_int("flip_dir")
    if meta:get_int("dir_initialized") == 0 and player then
        local look = core.yaw_to_dir(player:get_look_horizontal() or 0)
        if axis == "ns" then
            flip = (look.z < 0) and 1 or 0
        else
            flip = (look.x < 0) and 1 or 0
        end
        meta:set_int("flip_dir", flip)
        meta:set_int("dir_initialized", 1)
    end

    local fwd_step
    if axis == "ns" then
        fwd_step = (flip == 1) and 2 or 0
    else
        fwd_step = (flip == 1) and 3 or 1
    end
    local connid = get_connid_for_step(track_pos, conns, fwd_step)
    return fwd_step, connid
end

-- Symmetrically scans +/- MAX_STATION_SCAN_LEN along the straight track (front-to-back order)
local function scan_bogies_along_track(track_pos, fwd_step)
    local fwd = API.step_to_fwd(fwd_step)
    local found = {}
    local max_bogies = CONFIG.MAX_CARRIAGES * CONFIG.MAX_BOGIES_PER_CARRIAGE
    for dist = CONFIG.MAX_STATION_SCAN_LEN, -CONFIG.MAX_STATION_SCAN_LEN, -1 do
        local tp = {
            x = track_pos.x + fwd.x * dist,
            y = track_pos.y,
            z = track_pos.z + fwd.z * dist,
        }
        local tn = core.get_node(tp)
        if advtrains.is_track(tn.name) then
            local ent = kinetica_rails.find_placed_bogie_at(tp)
            if ent then
                found[#found + 1] = {
                    track_pos = tp,
                    bogie_pos = tp, -- entity sits at Y_track; carriage floor sits at Y_track + 1
                    dist      = dist,
                    variant   = ent._variant or "standard",
                    is_entity = true,
                    entity    = ent,
                }
                if #found >= max_bogies then break end
            else
                local bp = {x = tp.x, y = tp.y + 1, z = tp.z}
                local bname = core.get_node(bp).name
                if kinetica_rails.is_train_bogie(bname) then
                    found[#found + 1] = {
                        track_pos = tp,
                        bogie_pos = bp,
                        dist      = dist,
                        variant   = kinetica_rails.get_bogie_variant(bname),
                        is_entity = false,
                    }
                    if #found >= max_bogies then break end
                end
            end
        end
    end
    return found
end

-- Check if a bogie touches any position in `cluster_set` (above or adjacent at floor level)
local function bogie_touches_cluster(bg, cluster_set)
    local bp = bg.bogie_pos
    local y_chk = bg.is_entity and (bp.y + 1) or bp.y
    local checks = {
        {x = bp.x,     y = bp.y + 1, z = bp.z},
        {x = bp.x + 1, y = y_chk,    z = bp.z},
        {x = bp.x - 1, y = y_chk,    z = bp.z},
        {x = bp.x,     y = y_chk,    z = bp.z + 1},
        {x = bp.x,     y = y_chk,    z = bp.z - 1},
    }
    for _, cp in ipairs(checks) do
        if cluster_set[core.hash_node_position(cp)] then
            return true
        end
    end
    return false
end

-- Walk rails backward from `lead_pos` (opposite `fwd_step`) to verify enough track exists
-- for the entire train so the back end never spawns hanging off-track.
local function measure_track_behind(lead_pos, fwd_step, needed_len)
    local fwd = API.step_to_fwd(fwd_step)
    local prev_pos = {x = lead_pos.x + fwd.x, y = lead_pos.y, z = lead_pos.z + fwd.z}
    local cur_pos  = {x = lead_pos.x, y = lead_pos.y, z = lead_pos.z}
    local avail    = 0.5 -- half-block at lead_pos itself
    local visited  = {[core.hash_node_position(cur_pos)] = true}
    local max_steps = math.ceil(needed_len) + 4

    for _ = 1, max_steps do
        if avail >= needed_len then return true, avail end
        local n = core.get_node(cur_pos)
        if not advtrains.is_track(n.name) then break end
        local conns = advtrains.get_track_connections(n.name, n.param2)
        if not conns or #conns < 2 then break end

        local next_pos = nil
        for cid = 1, #conns do
            local np = advtrains.get_adjacent_rail(cur_pos, conns, cid)
            if np then
                local same_prev = (math.abs(np.x - prev_pos.x) < 0.1
                               and math.abs(np.y - prev_pos.y) < 0.1
                               and math.abs(np.z - prev_pos.z) < 0.1)
                if not same_prev and not visited[core.hash_node_position(np)] then
                    next_pos = np
                    break
                end
            end
        end
        if not next_pos then break end
        avail = avail + vector.distance(cur_pos, next_pos)
        visited[core.hash_node_position(next_pos)] = true
        prev_pos = cur_pos
        cur_pos  = next_pos
    end
    return (avail >= needed_len - 0.5), avail
end

-- Find the best valid rail node at or behind `target_dist` along `fwd` for AdvTrains spawn
local function find_lead_spawn_pos(track_pos, fwd_step, front_bogie_dist, target_bumper_dist)
    local fwd = API.step_to_fwd(fwd_step)
    local best_pos, best_connid = nil, nil
    local max_d = math.max(front_bogie_dist, math.floor(target_bumper_dist + 0.5))

    for d = front_bogie_dist, max_d do
        local p = {
            x = track_pos.x + fwd.x * d,
            y = track_pos.y,
            z = track_pos.z + fwd.z * d,
        }
        local n = core.get_node(p)
        if not advtrains.is_track(n.name) then break end
        local conns = advtrains.get_track_connections(n.name, n.param2)
        if not get_straight_track_axis(conns) then break end
        local cid = get_connid_for_step(p, conns, fwd_step)
        if cid then
            best_pos, best_connid = p, cid
        end
    end
    return best_pos, best_connid
end

-- Snap disassembly world center to exact integer grid (or half-integer along track axis when z_half_shift is true)
local function snap_disassemble_center(pos, step, z_half_shift)
    if not z_half_shift then
        return vector.round(pos)
    end
    local fwd = API.step_to_fwd(step)
    if fwd.x ~= 0 then
        return {
            x = math.floor(pos.x) + 0.5,
            y = math.floor(pos.y + 0.5),
            z = math.floor(pos.z + 0.5),
        }
    end
    return {
        x = math.floor(pos.x + 0.5),
        y = math.floor(pos.y + 0.5),
        z = math.floor(pos.z) + 0.5,
    }
end

-- ============================================================================
-- ASSEMBLE TRAIN (Single-Bogie & Multi-Bogie Carriages -> AdvTrains)
-- ============================================================================
local function assemble_train_at_station(station_pos, player)
    local pname = player:get_player_name()
    if not core.check_player_privs(player, {train_operator = true}) then
        return false, "You need the 'train_operator' privilege to assemble trains."
    end

    local track_pos, _, conns = find_station_track(station_pos)
    if not track_pos then
        return false, "Place the Train Station directly beside a straight AdvTrains track."
    end

    local fwd_step, connid = resolve_station_direction(station_pos, track_pos, conns, player)
    if not fwd_step or not connid then
        return false, "Station track must be flat and straight (North/South/East/West)."
    end

    if advtrains.get_train_at_pos(track_pos) then
        return false, "A train is already occupying this station track."
    end

    local bogies = scan_bogies_along_track(track_pos, fwd_step)
    if #bogies == 0 then
        return false, "No Train Bogies found on the station track! Place a Train Bogie on the track first."
    end

    local fwd   = API.step_to_fwd(fwd_step)
    local right = API.step_to_right(fwd_step)

    local global_exclude = { [core.hash_node_position(station_pos)] = true }
    for _, bg in ipairs(bogies) do
        if not bg.is_entity then
            global_exclude[core.hash_node_position(bg.bogie_pos)] = true
        end
    end

    local consumed = {}
    local carriages = {}
    local has_any_controls = false

    for i, bg in ipairs(bogies) do
        if not consumed[i] and #carriages < CONFIG.MAX_CARRIAGES then
            consumed[i] = true
            local raw_positions, glue_boxes = C.collect_glued_positions(
                bg.bogie_pos, CONFIG.MAX_CARRIAGE_BLOCKS, CONFIG.MAX_CARRIAGE_RADIUS, global_exclude
            )

            -- Build cluster lookup for multi-bogie detection & double-chest integrity checks
            local cluster_set = {}
            for _, wp in ipairs(raw_positions) do
                cluster_set[core.hash_node_position(wp)] = true
            end

            -- Validate Mineclonia double chests so neither half is ever split across world/train
            local auto_include_chest = C.should_auto_include_double_chest_partner()
            local idx_chk = 1
            while idx_chk <= #raw_positions do
                local wp = raw_positions[idx_chk]
                idx_chk = idx_chk + 1
                local n = core.get_node(wp)
                if C.get_mcl_double_chest_half(n.name) then
                    local partner_pos = C.find_double_chest_partner(wp, n)
                    if partner_pos then
                        local ph = core.hash_node_position(partner_pos)
                        if not cluster_set[ph] then
                            if auto_include_chest and not global_exclude[ph] and not core.is_protected(partner_pos, pname) then
                                cluster_set[ph] = true
                                raw_positions[#raw_positions + 1] = partner_pos
                            else
                                return false, string.format(
                                    "Double chest at %s is only half-glued! Glue both halves together before assembling.",
                                    core.pos_to_string(wp))
                            end
                        end
                    end
                end
            end

            -- Detect all additional bogies glued into this same rigid carriage
            local car_bogies = {bg}
            for j = i + 1, #bogies do
                if not consumed[j] and bogie_touches_cluster(bogies[j], cluster_set) then
                    car_bogies[#car_bogies + 1] = bogies[j]
                    consumed[j] = true
                end
            end

            if #car_bogies > CONFIG.MAX_BOGIES_PER_CARRIAGE then
                return false, string.format(
                    "Max %d Train Bogies can be glued into one rigid carriage (found %d)! Change 'Max bogies per carriage' in Settings or separate into coupled cars.",
                    CONFIG.MAX_BOGIES_PER_CARRIAGE, #car_bogies)
            end

            -- Validate spacing & wheelbase when multiple bogies share one carriage
            local wheelbase = 0
            local half_wb   = 0
            local multi_bogie = (#car_bogies >= 2)
            if multi_bogie then
                for k = 1, #car_bogies - 1 do
                    local gap = math.abs(car_bogies[k].dist - car_bogies[k + 1].dist)
                    if gap < CONFIG.MIN_BOGIE_SPACING then
                        return false, string.format(
                            "Place bogies on the same carriage at least %d blocks apart.",
                            CONFIG.MIN_BOGIE_SPACING)
                    end
                end
                wheelbase = math.abs(car_bogies[1].dist - car_bogies[#car_bogies].dist)
                if wheelbase > CONFIG.MAX_CARRIAGE_WHEELBASE then
                    return false, string.format(
                        "Carriage wheelbase too long (%d blocks; max %d — adjustable in Settings).",
                        wheelbase, CONFIG.MAX_CARRIAGE_WHEELBASE)
                end
                half_wb = wheelbase * 0.5
            end

            -- Pass 1: Filter valid movable blocks and find true longitudinal bounds along track
            local valid_entries = {}
            local min_raw_z = car_bogies[#car_bogies].dist
            local max_raw_z = car_bogies[1].dist

            for _, wp in ipairs(raw_positions) do
                if #valid_entries >= CONFIG.MAX_CARRIAGE_BLOCKS then break end
                local h = core.hash_node_position(wp)
                global_exclude[h] = true
                local n = core.get_node(wp)
                if n.name ~= "air" and n.name ~= "ignore" and not advtrains.is_track(n.name) then
                    if core.is_protected(wp, pname) then
                        return false, "Protected block inside carriage at " .. core.pos_to_string(wp)
                    end
                    local def = core.registered_nodes[n.name]
                    local immovable = (core.get_item_group(n.name, "unbreakable") > 0)
                        or (core.get_item_group(n.name, "immovable") > 0)
                        or (def and def.liquidtype and def.liquidtype ~= "none")
                        or (def and def._mcl_hardness and def._mcl_hardness < 0)
                    if not immovable then
                        local dx = wp.x - track_pos.x
                        local dz = wp.z - track_pos.z
                        local raw_x = dx * right.x + dz * right.z
                        local raw_y = wp.y - track_pos.y
                        local raw_z = dx * fwd.x   + dz * fwd.z

                        if raw_z < min_raw_z then min_raw_z = raw_z end
                        if raw_z > max_raw_z then max_raw_z = raw_z end

                        valid_entries[#valid_entries + 1] = {
                            wp    = wp,
                            node  = n,
                            def   = def,
                            raw_x = raw_x,
                            raw_y = raw_y,
                            raw_z = raw_z,
                        }
                    end
                end
            end

            -- True geometric Z-center eliminates asymmetric front/back collision gaps
            local sum_z        = min_raw_z + max_raw_z
            local center_dist  = sum_z * 0.5
            local z_half_shift = ((sum_z % 2) ~= 0)
            local center_pos   = {
                x = track_pos.x + fwd.x * center_dist,
                y = track_pos.y,
                z = track_pos.z + fwd.z * center_dist,
            }

            -- Pass 2: Build carriage blocks, seats, lights, chimneys, bounds & door sides
            local blocks   = {}
            local seats    = {}
            local lights   = {}
            local chimneys = {}
            local is_loco  = false
            local min_lx, max_lx =  999, -999
            local min_ly, max_ly =  999, -999
            local min_lz, max_lz =  999, -999
            local ctrl_pos_loc = nil

            for _, e in ipairs(valid_entries) do
                local n   = e.node
                local def = e.def
                local wp  = e.wp
                local lrel = {
                    x = e.raw_x,
                    y = e.raw_y,
                    z = e.raw_z - center_dist,
                }
                local lp2 = C.rotate_param2_y(def, n.param2, (4 - fwd_step) % 4)

                if lrel.x < min_lx then min_lx = lrel.x end
                if lrel.x > max_lx then max_lx = lrel.x end
                if lrel.y < min_ly then min_ly = lrel.y end
                if lrel.y > max_ly then max_ly = lrel.y end
                if lrel.z < min_lz then min_lz = lrel.z end
                if lrel.z > max_lz then max_lz = lrel.z end

                if kinetica_rails.is_train_controls(n.name) then
                    is_loco = true
                    has_any_controls = true
                    ctrl_pos_loc = {x = lrel.x, y = lrel.y, z = lrel.z}
                end

                if kinetica_rails.is_train_chimney and kinetica_rails.is_train_chimney(n.name) then
                    chimneys[#chimneys + 1] = {
                        x    = math.abs(lrel.x) < 1e-4 and 0 or lrel.x,
                        y    = math.abs(lrel.y) < 1e-4 and 0 or lrel.y,
                        z    = math.abs(lrel.z) < 1e-4 and 0 or lrel.z,
                        mode = kinetica_rails.get_chimney_mode(wp),
                    }
                end

                if C.is_seat_node(n.name) then
                    local sx = math.abs(lrel.x) < 1e-4 and 0 or lrel.x
                    local sy = math.abs(lrel.y) < 1e-4 and 0 or lrel.y
                    local sz = math.abs(lrel.z) < 1e-4 and 0 or lrel.z
                    seats[#seats + 1] = {
                        rel = {x = sx, y = sy, z = sz},
                        key = string.format("%.1f,%.1f,%.1f", sx, sy, sz),
                    }
                end

                if def and (def.light_source or 0) > 0 then
                    lights[#lights + 1] = {
                        x = math.abs(lrel.x) < 1e-4 and 0 or lrel.x,
                        y = math.abs(lrel.y) < 1e-4 and 0 or lrel.y,
                        z = math.abs(lrel.z) < 1e-4 and 0 or lrel.z,
                        level = def.light_source,
                    }
                end

                local d_side = nil
                if C.is_sliding_door(n.name) then
                    if lrel.x < -0.1 then d_side = -1
                    elseif lrel.x > 0.1 then d_side = 1
                    else d_side = 0 end
                end

                blocks[#blocks + 1] = {
                    name      = n.name,
                    param2    = lp2,
                    rel       = lrel,
                    wpos      = wp,
                    meta      = C.snapshot_meta(wp),
                    door_side = d_side,
                }
            end

            if is_loco and ctrl_pos_loc then
                if #seats > 1 then
                    table.sort(seats, function(a, b)
                        return vector.distance(a.rel, ctrl_pos_loc) < vector.distance(b.rel, ctrl_pos_loc)
                    end)
                end
                if #seats == 0 or vector.distance(seats[1].rel, ctrl_pos_loc) > 2.5 then
                    table.insert(seats, 1, {
                        rel = {x = ctrl_pos_loc.x, y = ctrl_pos_loc.y, z = ctrl_pos_loc.z - 0.8},
                        key = "driver_stand",
                    })
                end
            end

            local ser_glues = {}
            for _, gb in ipairs(glue_boxes) do
                local p1 = API.world_rel_to_local({
                    x = gb.minp.x - center_pos.x,
                    y = gb.minp.y - center_pos.y,
                    z = gb.minp.z - center_pos.z,
                }, fwd_step)
                local p2 = API.world_rel_to_local({
                    x = gb.maxp.x - center_pos.x,
                    y = gb.maxp.y - center_pos.y,
                    z = gb.maxp.z - center_pos.z,
                }, fwd_step)
                ser_glues[#ser_glues + 1] = {
                    entity = gb.entity,
                    minp = {x = math.min(p1.x, p2.x), y = math.min(p1.y, p2.y), z = math.min(p1.z, p2.z)},
                    maxp = {x = math.max(p1.x, p2.x), y = math.max(p1.y, p2.y), z = math.max(p1.z, p2.z)},
                }
            end

            -- Compute bogie bolster height & per-bogie Z offsets relative to geometric center
            local bolster_top = 0
            local bogie_specs = {}
            local min_bogie_span = 1.5
            for _, cb in ipairs(car_bogies) do
                local btop = kinetica_rails.get_bogie_bolster_top(cb.variant)
                if btop > bolster_top then bolster_top = btop end
                local msp = kinetica_rails.get_bogie_min_span(cb.variant)
                if msp > min_bogie_span then min_bogie_span = msp end
                bogie_specs[#bogie_specs + 1] = {
                    variant = cb.variant or "standard",
                    z_off   = cb.dist - center_dist,
                }
            end

            local y_shift = 0.0
            if CONFIG.AUTO_LOWER_CARRIAGE_TO_BOLSTER and min_ly < 900 then
                y_shift = bolster_top - (min_ly - 0.5)
            end

            local body_half_len = (max_raw_z - min_raw_z + 1) * 0.5
            if multi_bogie then
                local max_bz = math.max(math.abs(bogie_specs[1].z_off), math.abs(bogie_specs[#bogie_specs].z_off))
                body_half_len = math.max(body_half_len, max_bz + 1.0)
            end
            -- Add half of COUPLING_GAP_BLOCKS to each end so coupled carriages always keep a clean gap
            local desired_span = body_half_len + (CONFIG.COUPLING_GAP_BLOCKS * 0.5)
            local span = kinetica_rails.choose_wagon_span(math.max(desired_span, min_bogie_span), car_bogies[1].variant)

            local car_bounds = nil
            if min_lx <= max_lx and min_ly <= max_ly and min_lz <= max_lz then
                car_bounds = {
                    min_x = min_lx - 0.5, max_x = max_lx + 0.5,
                    min_y = min_ly - 0.5, max_y = max_ly + 0.5,
                    min_z = min_lz - 0.5, max_z = max_lz + 0.5,
                }
            end

            -- Compute up to 2 moving light anchors (cabin center + optional front headlight)
            local light_anchors = {}
            if #lights > 0 then
                local best_center, best_d = lights[1], 1e9
                local front_most = lights[1]
                for _, l in ipairs(lights) do
                    local d = l.x * l.x + (l.y - 1.5) * (l.y - 1.5) + l.z * l.z
                    if d < best_d then
                        best_d = d
                        best_center = l
                    end
                    if l.z > front_most.z then
                        front_most = l
                    end
                end
                light_anchors[1] = {
                    x = best_center.x, y = best_center.y, z = best_center.z,
                    level = best_center.level,
                }
                if front_most.z > best_center.z + 1.5 then
                    light_anchors[2] = {
                        x = front_most.x, y = front_most.y, z = front_most.z + 0.8,
                        level = front_most.level,
                    }
                end
            end

            carriages[#carriages + 1] = {
                car_bogies    = car_bogies,
                bogie_specs   = bogie_specs,
                dual_bogie    = multi_bogie,
                wheelbase     = wheelbase,
                half_wb       = half_wb,
                center_dist   = center_dist,
                z_half_shift  = z_half_shift,
                y_shift       = y_shift,
                blocks        = blocks,
                seats         = seats,
                light_anchors = light_anchors,
                chimneys      = chimneys,
                bounds        = car_bounds,
                body_half_len = body_half_len,
                glues         = ser_glues,
                is_loco       = is_loco,
                span          = span,
                bogie_variant = car_bogies[1].variant or "standard",
                sysname       = kinetica_rails.get_wagon_sysname(is_loco, span),
            }
        end
    end

    if CONFIG.REQUIRE_CONTROLS and not has_any_controls then
        return false, "Add at least one Train Controls block to a glued carriage before assembling (or disable 'Require Train Controls' in Settings)!"
    end

    -- Order carriages strictly front-to-back along fwd_step
    table.sort(carriages, function(a, b) return a.center_dist > b.center_dist end)

    -- Compute exact front-bumper spawn position so the train assembles in place
    local lead_car = carriages[1]
    local target_bumper_dist = lead_car.center_dist + lead_car.span
    local lead_pos, lead_connid = find_lead_spawn_pos(
        track_pos, fwd_step, lead_car.car_bogies[1].dist, target_bumper_dist
    )
    if not lead_pos or not lead_connid then
        return false, "The track under the lead bogie is invalid or too short! Extend the straight track and try again."
    end

    -- Verify enough continuous track exists behind lead_pos for the full assembled train
    local total_train_len = 0
    for _, car in ipairs(carriages) do
        total_train_len = total_train_len + (car.span * 2)
    end
    local track_ok, avail_len = measure_track_behind(lead_pos, fwd_step, total_train_len)
    if not track_ok then
        return false, string.format(
            "Not enough track to hold the assembled train (need %.1f blocks, only %.1f blocks behind front bumper). Extend the track at the front or back!",
            total_train_len, avail_len)
    end

    local wagon_ids = {}
    for _, car in ipairs(carriages) do
        for _, b in ipairs(car.blocks) do
            C.safe_remove_contraption_node(b.wpos, b.name)
        end
        for _, cb in ipairs(car.car_bogies) do
            if cb.is_entity then
                if cb.entity and cb.entity.object then cb.entity.object:remove() end
            else
                core.remove_node(cb.bogie_pos)
            end
        end

        local saved_blocks = {}
        for _, b in ipairs(car.blocks) do
            saved_blocks[#saved_blocks + 1] = {
                name      = b.name,
                param2    = b.param2,
                rel       = b.rel,
                meta      = b.meta,
                door_side = b.door_side,
            }
        end
        local saved_glues = {}
        for _, g in ipairs(car.glues) do
            saved_glues[#saved_glues + 1] = {minp = g.minp, maxp = g.maxp}
        end

        local wid = advtrains.create_wagon(car.sysname, pname)
        advtrains.wagons[wid].kinetica_data = {
            blocks          = saved_blocks,
            seats           = car.seats,
            light_anchors   = car.light_anchors,
            chimneys        = car.chimneys,
            bounds          = car.bounds,
            body_half_len   = car.body_half_len,
            glues           = saved_glues,
            is_loco         = car.is_loco,
            span            = car.span,
            y_shift         = car.y_shift,
            bogie_variant   = car.bogie_variant or "standard",
            dual_bogie      = car.dual_bogie,
            half_wb         = car.half_wb,
            z_half_shift    = car.z_half_shift,
            wheel_positions = car.dual_bogie and {
                car.bogie_specs[1].z_off,
                car.bogie_specs[#car.bogie_specs].z_off,
            } or nil,
            bogies          = car.bogie_specs,
        }
        wagon_ids[#wagon_ids + 1] = wid
    end

    local train_id = advtrains.create_new_train_at(lead_pos, lead_connid, 0, wagon_ids)
    if not train_id then
        for _, wid in ipairs(wagon_ids) do advtrains.wagons[wid] = nil end
        for _, car in ipairs(carriages) do
            for _, cb in ipairs(car.car_bogies) do
                kinetica_rails.spawn_placed_bogie(cb.track_pos, cb.variant, fwd_step % 4)
            end
            -- Two-pass rollback so double-chest halves both exist before entity/meta restore
            local rollback_placed = {}
            for _, b in ipairs(car.blocks) do
                local def = core.registered_nodes[b.name]
                local wp2 = C.rotate_param2_y(def, b.param2, fwd_step)
                C.place_restored_node(b.wpos, b.name, wp2)
                rollback_placed[#rollback_placed + 1] = {wp = b.wpos, name = b.name, wp2 = wp2, meta = b.meta}
            end
            for _, item in ipairs(rollback_placed) do
                C.finalize_restored_node(item.wp, item.name, item.wp2, item.meta)
            end
        end
        return false, "AdvTrains failed to spawn the train (extend the track behind the bogies and try again)."
    end

    for _, car in ipairs(carriages) do
        for _, g in ipairs(car.glues) do
            C.remove_glue_box(g.entity)
        end
    end
    advtrains.spawn_wagons(train_id)
    C.play_sfx("default_place_node_metal", lead_pos, 0.7, 1.15)
    API._fire("on_assemble", train_id, wagon_ids, station_pos, pname)

    local multi_cnt = 0
    for _, car in ipairs(carriages) do if car.dual_bogie then multi_cnt = multi_cnt + 1 end end
    local extra = multi_cnt > 0 and string.format(" (%d multi-bogie)", multi_cnt) or ""
    if has_any_controls then
        return true, string.format("Assembled Train #%s (%d carriage%s%s)! Right-click the cab to drive.",
            tostring(train_id), #wagon_ids, #wagon_ids == 1 and "" or "s", extra)
    end
    return true, string.format("Assembled unpowered Train #%s (%d carriage%s%s)! Couple it to a locomotive with Train Controls to drive.",
        tostring(train_id), #wagon_ids, #wagon_ids == 1 and "" or "s", extra)
end

-- ============================================================================
-- DISASSEMBLE TRAIN (Stopped Kinetica Train -> Solid Blocks + Train Bogies)
-- ============================================================================
local function get_bogie_list_for_disassemble(kd)
    if kd and kd.bogies and #kd.bogies > 0 then
        return kd.bogies
    end
    return {
        {variant = (kd and kd.bogie_variant) or "standard", z_off = 0},
    }
end

local function disassemble_train_at_station(station_pos, player)
    local pname = player:get_player_name()
    local track_pos, _, conns = find_station_track(station_pos)
    if not track_pos then
        return false, "No AdvTrains track found beside this station."
    end

    local train_id = advtrains.get_train_at_pos(track_pos)
    if not train_id then
        local fwd_step = resolve_station_direction(station_pos, track_pos, conns, player)
        local fwd = fwd_step and API.step_to_fwd(fwd_step) or nil
        local best_dist = CONFIG.DISASSEMBLE_SEARCH_RADIUS
        for wid, wdata in pairs(advtrains.wagons or {}) do
            if wdata and kinetica_rails.is_kinetica_wagon_type(wdata.type) and wdata.train_id then
                local ent = advtrains.get_wagon_entity(wid)
                local wpos = ent and ent.object and ent.object:get_pos()
                if wpos and math.abs(wpos.y - track_pos.y) <= 1.5 then
                    local dx, dz = wpos.x - track_pos.x, wpos.z - track_pos.z
                    local aligned = true
                    if fwd then
                        local perp = math.abs(dx * fwd.z - dz * fwd.x)
                        aligned = (perp <= 1.2)
                    end
                    local d = math.sqrt(dx * dx + dz * dz)
                    if aligned and d < best_dist then
                        best_dist = d
                        train_id = wdata.train_id
                    end
                end
            end
        end
    end
    if not train_id then
        return false, "No Kinetica train is stopped at this station track."
    end

    local train = advtrains.trains[train_id]
    if not train then return false, "Train data not found." end
    if math.abs(train.velocity or 0) > 0.05 then
        return false, "Stop the train completely before disassembling!"
    end

    local k_wagons = {}
    for _, wid in ipairs(train.trainparts or {}) do
        local wdata = advtrains.wagons[wid]
        if wdata and kinetica_rails.is_kinetica_wagon_type(wdata.type) and wdata.kinetica_data then
            if wdata.owner and wdata.owner ~= pname and not core.check_player_privs(player, {train_admin = true}) then
                return false, "This train belongs to " .. wdata.owner .. "."
            end
            k_wagons[#k_wagons + 1] = {wid = wid, data = wdata}
        end
    end
    if #k_wagons == 0 then
        return false, "The train at this station is not a Kinetica custom train."
    end
    if #k_wagons < #(train.trainparts or {}) then
        return false, "Decouple non-Kinetica AdvTrains wagons before disassembling this train!"
    end

    local plans = {}
    for _, kw in ipairs(k_wagons) do
        local ent = advtrains.get_wagon_entity(kw.wid)
        local wpos, wyaw
        if ent and ent.object and ent.object:get_pos() then
            wpos = ent.object:get_pos()
            wyaw = ent.object:get_yaw() or 0
        else
            local idx = advtrains.path_get_index_by_offset(train, train.index, -(kw.data.pos_in_train or 0))
            local p, y = advtrains.path_get_interpolated(train, idx)
            wpos = p or track_pos
            wyaw = y or 0
        end
        if kw.data.wagon_flipped then
            wyaw = wyaw + math.pi
        end
        local step = API.yaw_to_step(wyaw)
        local kd   = kw.data.kinetica_data
        local center = snap_disassemble_center(wpos, step, kd and kd.z_half_shift)
        plans[#plans + 1] = {
            wid    = kw.wid,
            pos    = wpos,
            center = center,
            step   = step,
            kd     = kd,
            owner  = kw.data.owner or pname,
        }
    end

    -- Pre-check protection for every target bogie & block before removing the train
    for _, pl in ipairs(plans) do
        local fwd = API.step_to_fwd(pl.step)
        for _, binfo in ipairs(get_bogie_list_for_disassemble(pl.kd)) do
            local z_off = binfo.z_off or 0
            local bpos  = vector.round({
                x = pl.center.x + fwd.x * z_off,
                y = pl.center.y,
                z = pl.center.z + fwd.z * z_off,
            })
            if core.is_protected(bpos, pname) then
                return false, "Cannot disassemble: track area is protected."
            end
        end
        for _, b in ipairs(pl.kd.blocks or {}) do
            local wrel = API.local_to_world_rel(b.rel, pl.step)
            local wp   = vector.round({x = pl.center.x + wrel.x, y = pl.center.y + wrel.y, z = pl.center.z + wrel.z})
            if core.is_protected(wp, pname) then
                return false, "Cannot disassemble: protected area at " .. core.pos_to_string(wp)
            end
        end
    end

    for _, kw in ipairs(k_wagons) do
        local ent = advtrains.get_wagon_entity(kw.wid)
        if ent then
            for seatno, _ in pairs(kw.data.seatp or {}) do
                ent:get_off(seatno)
            end
            if ent.custom_on_destroy then ent:custom_on_destroy() end
            ent.object:remove()
        end
    end
    advtrains.remove_train(train_id)
    for _, kw in ipairs(k_wagons) do
        advtrains.wagons[kw.wid] = nil
    end

    local restored_blocks = 0
    for _, pl in ipairs(plans) do
        local fwd = API.step_to_fwd(pl.step)
        for _, binfo in ipairs(get_bogie_list_for_disassemble(pl.kd)) do
            local z_off = binfo.z_off or 0
            local bpos  = vector.round({
                x = pl.center.x + fwd.x * z_off,
                y = pl.center.y,
                z = pl.center.z + fwd.z * z_off,
            })
            kinetica_rails.spawn_placed_bogie(bpos, binfo.variant, pl.step % 4)
        end

        -- Two-pass block restoration so Mineclonia double-chest halves both exist
        -- in the world before chest visual entities spawn and inventories restore.
        local placed_list = {}
        for _, b in ipairs(pl.kd.blocks or {}) do
            local wrel = API.local_to_world_rel(b.rel, pl.step)
            local wp   = vector.round({x = pl.center.x + wrel.x, y = pl.center.y + wrel.y, z = pl.center.z + wrel.z})
            local def  = core.registered_nodes[b.name]
            local wp2  = C.rotate_param2_y(def, b.param2, pl.step)
            C.place_restored_node(wp, b.name, wp2)
            placed_list[#placed_list + 1] = {wp = wp, name = b.name, wp2 = wp2, meta = b.meta}
            restored_blocks = restored_blocks + 1
        end
        for _, item in ipairs(placed_list) do
            C.finalize_restored_node(item.wp, item.name, item.wp2, item.meta)
        end

        for _, g in ipairs(pl.kd.glues or {}) do
            local r1 = API.local_to_world_rel(g.minp, pl.step)
            local r2 = API.local_to_world_rel(g.maxp, pl.step)
            local p1 = vector.round({x = pl.center.x + r1.x, y = pl.center.y + r1.y, z = pl.center.z + r1.z})
            local p2 = vector.round({x = pl.center.x + r2.x, y = pl.center.y + r2.y, z = pl.center.z + r2.z})
            C.create_glue_box(
                {x = math.min(p1.x, p2.x), y = math.min(p1.y, p2.y), z = math.min(p1.z, p2.z)},
                {x = math.max(p1.x, p2.x), y = math.max(p1.y, p2.y), z = math.max(p1.z, p2.z)},
                pl.owner
            )
        end
    end

    C.play_sfx("default_place_node_hard", track_pos, 0.7, 0.9)
    API._fire("on_disassemble", train_id, plans, station_pos, pname)
    return true, string.format("Disassembled train (%d carriage%s, %d blocks restored).",
        #plans, #plans == 1 and "" or "s", restored_blocks)
end

-- ============================================================================
-- STATION UI (Create-Style Assemble / Disassemble + Direction Flip Popup)
-- ============================================================================
local open_station_pos = {}

core.register_on_leaveplayer(function(player)
    if player then open_station_pos[player:get_player_name()] = nil end
end)

local function show_station_formspec(pos, player)
    local pname = player:get_player_name()
    local meta  = core.get_meta(pos)
    local sname = meta:get_string("station_name")
    if sname == "" then sname = "Train Station" end

    local track_pos, _, conns = find_station_track(pos)
    local train_id = track_pos and advtrains.get_train_at_pos(track_pos) or nil
    local fwd_step = (track_pos and conns) and resolve_station_direction(pos, track_pos, conns, player) or nil
    local dir_text = fwd_step and ("Assembly Facing: " .. (STEP_LABELS[fwd_step] or "?")) or "Assembly Facing: Straight track needed"

    local status
    if not track_pos then
        status = core.colorize("#E53935", "No AdvTrains track detected beside station!")
    elseif not fwd_step then
        status = core.colorize("#E53935", "Station track must be flat and straight (N/S/E/W)!")
    elseif train_id then
        status = core.colorize("#43A047", "Train #" .. tostring(train_id) .. " docked at station")
    else
        local found = scan_bogies_along_track(track_pos, fwd_step)
        status = core.colorize("#FFB300", string.format(
            "Track ready — %d bogie%s detected (max %d/car)",
            #found, #found == 1 and "" or "s", CONFIG.MAX_BOGIES_PER_CARRIAGE))
    end

    open_station_pos[pname] = vector.new(pos.x, pos.y, pos.z)
    local fs = table.concat({
        "formspec_version[4]",
        "size[8.5,6.2]",
        "no_prepend[]",
        "bgcolor[#12141AF2;true]",
        "style_type[label;textcolor=#F2F4F8]",
        "style_type[field;textcolor=#FFFFFF;bgcolor=#1E222CFF]",
        "style_type[button,button_exit;bgcolor=#2A303EFF;bgcolor_hovered=#E53935FF;textcolor=#FFFFFF]",
        "label[0.4,0.5;Kinetica Train Station]",
        "label[0.4,1.02;" .. core.formspec_escape(status) .. "]",
        "field[0.4,1.72;7.7,0.72;station_name;Station Name;" .. core.formspec_escape(sname) .. "]",
        "label[0.4,2.82;" .. core.formspec_escape(dir_text) .. "]",
        "button[5.4,2.48;2.7,0.68;btn_flip_dir;Flip Direction]",
        "button_exit[0.4,3.55;3.7,0.9;btn_assemble;Assemble Train]",
        "button_exit[4.4,3.55;3.7,0.9;btn_disassemble;Disassemble Train]",
        "label[0.4,4.95;Controls when seated: W/S Throttle | Space Brake | Shift+Aux1 Exit]",
        "label[0.4,5.45;Add Train Controls to a carriage to drive (optional for cargo cars)]",
    })
    core.show_formspec(pname, "kinetica_rails:station_ui", fs)
end

core.register_on_player_receive_fields(function(player, formname, fields)
    if formname ~= "kinetica_rails:station_ui" then return end
    local pname = player:get_player_name()
    local pos = open_station_pos[pname]
    if not pos then return true end

    if fields.station_name and not core.is_protected(pos, pname) then
        local meta = core.get_meta(pos)
        meta:set_string("station_name", fields.station_name)
        meta:set_string("infotext", "Train Station: " .. (fields.station_name ~= "" and fields.station_name or "Unnamed"))
    end

    if fields.btn_flip_dir then
        if not core.is_protected(pos, pname) then
            local meta = core.get_meta(pos)
            local cur  = meta:get_int("flip_dir")
            meta:set_int("flip_dir", (cur == 1) and 0 or 1)
            meta:set_int("dir_initialized", 1)
            C.play_sfx("default_place_node_hard", pos, 0.4, 1.15)
        end
        show_station_formspec(pos, player)
        return true
    end

    if fields.btn_assemble then
        local ok, msg = assemble_train_at_station(pos, player)
        core.chat_send_player(pname, (ok and "[Kinetica Rails] " or "[Kinetica Rails] Error: ") .. msg)
    elseif fields.btn_disassemble then
        local ok, msg = disassemble_train_at_station(pos, player)
        core.chat_send_player(pname, (ok and "[Kinetica Rails] " or "[Kinetica Rails] Error: ") .. msg)
    end

    if fields.quit then
        open_station_pos[pname] = nil
    end
    return true
end)

-- ============================================================================
-- REGISTER TRAIN STATION NODE & CRAFT RECIPE
-- ============================================================================
core.register_node(CONFIG.NODE_NAME, {
    description = "Train Station\nPlace beside a straight AdvTrains track to Assemble & Disassemble custom trains",
    drawtype = "mesh",
    mesh = "kinetica_rails_station.obj",
    inventory_image = "kinetica_rails_station_inv.png",
    visual_scale = 1.0,
    paramtype = "light",
    paramtype2 = "facedir",
    sunlight_propagates = true,
    is_ground_content = false,
    selection_box = {type = "fixed", fixed = {{-0.48, -0.5, -0.48, 0.48, 0.78, 0.48}}},
    collision_box = {type = "fixed", fixed = {{-0.48, -0.5, -0.48, 0.48, 0.36, 0.48}}},
    tiles = {"kinetica_rails_station.png"},
    groups = {
        cracky = 2,
        pickaxey = 1,
        handy = 1,
        not_blocking_trains = 1,
    },
    _mcl_hardness = 2.5,
    _mcl_blast_resistance = 6.0,
    sounds = C.get_wood_sounds(),
    on_construct = function(pos)
        local meta = core.get_meta(pos)
        meta:set_string("station_name", "Train Station")
        meta:set_string("infotext", "Train Station (Right-Click to Assemble / Disassemble)")
    end,
    on_rightclick = function(pos, node, clicker)
        if clicker and clicker:is_player() then
            show_station_formspec(pos, clicker)
        end
    end,
})

local mat = C.get_craft_items()
core.register_craft({
    output = CONFIG.NODE_NAME,
    recipe = {
        {mat.brass, mat.casing, mat.brass},
        {mat.red,   mat.alloy,  mat.red},
        {mat.wood,  mat.iron,   mat.wood},
    },
})
