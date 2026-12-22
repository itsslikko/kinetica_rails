-- kinetica_rails/station.lua
-- Create-style Train Station: Assembles Single-Bogie and glued Dual-Bogie
-- carriages into coupled AdvTrains trains, automatically seating carriages
-- flush on the low bogie bolsters, and disassembles losslessly back into blocks.

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    NODE_NAME                      = "kinetica_rails:train_station",
    MAX_CARRIAGE_BLOCKS            = 384,  -- Max blocks per carriage
    MAX_CARRIAGE_RADIUS            = 14,   -- Max scan radius per carriage
    MAX_STATION_SCAN_LEN           = 36,   -- How far along track to scan for bogies
    MAX_CARRIAGES                  = 6,    -- Max coupled carriages per assembly
    REQUIRE_CONTROLS               = true, -- Require at least one Train Controls block
    ENABLE_DUAL_BOGIE              = true, -- Glue 2 bogies together -> 1 articulated Dual-Bogie carriage
    MAX_DUAL_BOGIE_WHEELBASE       = 12,   -- Max block spacing between front & rear bogies of one car
    AUTO_LOWER_CARRIAGE_TO_BOLSTER = true, -- Automatically drop assembled blocks flush onto low bolster
}

local C   = kinetica_rails.compat
local API = kinetica_rails.api

-- ============================================================================
-- TRACK DETECTION & CARDINAL ALIGNMENT HELPERS
-- ============================================================================
local function find_station_track(station_pos)
    local offsets = {
        {x = 1, y = 0, z = 0}, {x = -1, y = 0, z = 0},
        {x = 0, y = 0, z = 1}, {x = 0, y = 0, z = -1},
        {x = 1, y = -1, z = 0}, {x = -1, y = -1, z = 0},
        {x = 0, y = -1, z = 1}, {x = 0, y = -1, z = -1},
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

local function get_track_cardinal_axis(track_pos, conns, prefer_yaw)
    local best_conn = advtrains.yawToClosestConn(prefer_yaw or 0, conns)
    local next_pos  = advtrains.get_adjacent_rail(track_pos, conns, best_conn)
    if not next_pos then
        local alt = (best_conn == 1) and 2 or 1
        next_pos = advtrains.get_adjacent_rail(track_pos, conns, alt)
        best_conn = alt
    end
    if not next_pos then return nil, nil end
    local dx = next_pos.x - track_pos.x
    local dz = next_pos.z - track_pos.z
    if math.abs(next_pos.y - track_pos.y) > 0.05 then return nil, nil end
    if dx ~= 0 and dz ~= 0 then return nil, nil end
    local step = API.dir_to_step({x = dx, y = 0, z = dz})
    return step, best_conn
end

local function scan_bogies_along_track(track_pos, fwd_step)
    local fwd = API.step_to_fwd(fwd_step)
    local found = {}
    for dist = 12, -CONFIG.MAX_STATION_SCAN_LEN, -1 do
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
                if #found >= CONFIG.MAX_CARRIAGES * 2 then break end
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
                    if #found >= CONFIG.MAX_CARRIAGES * 2 then break end
                end
            end
        end
    end
    return found
end

-- Check if a bogie touches any position in `cluster_set` (above or adjacent at bogie_pos.y)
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

-- ============================================================================
-- ASSEMBLE TRAIN (Single-Bogie & Glued Dual-Bogie Carriages -> AdvTrains)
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

    local fwd_step, connid = get_track_cardinal_axis(track_pos, conns, player:get_look_horizontal())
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

            -- Build cluster lookup to detect if a second bogie is glued into this same carriage
            local cluster_set = {}
            for _, wp in ipairs(raw_positions) do
                cluster_set[core.hash_node_position(wp)] = true
            end

            local partners = {}
            if CONFIG.ENABLE_DUAL_BOGIE then
                for j = i + 1, #bogies do
                    if not consumed[j] and bogie_touches_cluster(bogies[j], cluster_set) then
                        partners[#partners + 1] = j
                    end
                end
            end

            if #partners > 1 then
                return false, "Max 2 Train Bogies can be glued into one rigid carriage! Separate extra bogies into coupled cars."
            end

            local bg_rear = nil
            local dual_bogie = false
            local wheelbase = 0
            local half_wb = 0
            local center_pos = {x = bg.track_pos.x, y = bg.track_pos.y, z = bg.track_pos.z}

            if #partners == 1 then
                local j = partners[1]
                local cand = bogies[j]
                wheelbase = math.abs(bg.dist - cand.dist)
                if wheelbase < 2 then
                    return false, "Place front and rear bogies at least 2 blocks apart for a Dual-Bogie carriage."
                end
                if wheelbase > CONFIG.MAX_DUAL_BOGIE_WHEELBASE then
                    return false, string.format("Dual-Bogie wheelbase too long (%d blocks; max %d).",
                        wheelbase, CONFIG.MAX_DUAL_BOGIE_WHEELBASE)
                end
                consumed[j] = true
                bg_rear = cand
                dual_bogie = true
                half_wb = wheelbase * 0.5
                center_pos = {
                    x = (bg.track_pos.x + bg_rear.track_pos.x) * 0.5,
                    y = bg.track_pos.y,
                    z = (bg.track_pos.z + bg_rear.track_pos.z) * 0.5,
                }
            end

            local blocks = {}
            local seats  = {}
            local lights = {}
            local is_loco = false
            local min_lz, max_lz = 0, 0
            local min_ly = 999
            local ctrl_pos_loc = nil

            for _, wp in ipairs(raw_positions) do
                if #blocks >= CONFIG.MAX_CARRIAGE_BLOCKS then break end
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
                        local wrel = {
                            x = wp.x - center_pos.x,
                            y = wp.y - center_pos.y,
                            z = wp.z - center_pos.z,
                        }
                        local lrel = API.world_rel_to_local(wrel, fwd_step)
                        local pt2  = def and def.paramtype2
                        local lp2  = (pt2 == "facedir" or pt2 == "colorfacedir")
                            and C.rotate_facedir_y(n.param2, (4 - fwd_step) % 4) or n.param2

                        if lrel.z < min_lz then min_lz = lrel.z end
                        if lrel.z > max_lz then max_lz = lrel.z end
                        if lrel.y < min_ly then min_ly = lrel.y end

                        if kinetica_rails.is_train_controls(n.name) then
                            is_loco = true
                            has_any_controls = true
                            ctrl_pos_loc = {x = lrel.x, y = lrel.y, z = lrel.z}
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
                end
            end

            if is_loco and ctrl_pos_loc then
                if #seats > 1 then
                    table.sort(seats, function(a, b)
                        return vector.distance(a.rel, ctrl_pos_loc) < vector.distance(b.rel, ctrl_pos_loc)
                    end)
                end
                -- Only bind a cushion as Driver Seat #1 if it is actually next to Train Controls (<= 2.5 blocks);
                -- otherwise reserve Seat #1 as a standing driver spot behind Train Controls so distant cushions stay passengers!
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

            -- Auto-lower assembled carriage so its lowest block sits flush on the low bogie bolster!
            local bolster_top = kinetica_rails.get_bogie_bolster_top(bg.variant)
            if bg_rear then
                bolster_top = math.max(bolster_top, kinetica_rails.get_bogie_bolster_top(bg_rear.variant))
            end
            local y_shift = 0.0
            if CONFIG.AUTO_LOWER_CARRIAGE_TO_BOLSTER and min_ly < 900 then
                y_shift = bolster_top - (min_ly - 0.5)
            end

            local half_len = math.max(math.abs(min_lz), math.abs(max_lz)) + 0.5
            if dual_bogie then
                half_len = math.max(half_len, half_wb + 1.0)
            end
            local span = kinetica_rails.choose_wagon_span(half_len, bg.variant)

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
                bg            = bg,
                bg_rear       = bg_rear,
                dual_bogie    = dual_bogie,
                wheelbase     = wheelbase,
                half_wb       = half_wb,
                y_shift       = y_shift,
                blocks        = blocks,
                seats         = seats,
                light_anchors = light_anchors,
                glues         = ser_glues,
                is_loco       = is_loco,
                span          = span,
                bogie_variant = bg.variant or "standard",
                sysname       = kinetica_rails.get_wagon_sysname(is_loco, span),
            }
        end
    end

    if CONFIG.REQUIRE_CONTROLS and not has_any_controls then
        return false, "Add at least one Train Controls block to a glued carriage before assembling!"
    end

    local lead_pos   = carriages[1].bg.track_pos
    local lead_node  = core.get_node(lead_pos)
    local lead_conns = advtrains.get_track_connections(lead_node.name, lead_node.param2)
    local _, lead_connid = get_track_cardinal_axis(lead_pos, lead_conns, player:get_look_horizontal())
    if not lead_connid or not advtrains.get_adjacent_rail(lead_pos, lead_conns, lead_connid) then
        return false, "The track under the lead bogie is too short! Extend the track by a few blocks."
    end

    local wagon_ids = {}
    for _, car in ipairs(carriages) do
        for _, b in ipairs(car.blocks) do
            core.remove_node(b.wpos)
        end
        if car.bg.is_entity then
            if car.bg.entity and car.bg.entity.object then car.bg.entity.object:remove() end
        else
            core.remove_node(car.bg.bogie_pos)
        end
        if car.bg_rear then
            if car.bg_rear.is_entity then
                if car.bg_rear.entity and car.bg_rear.entity.object then car.bg_rear.entity.object:remove() end
            else
                core.remove_node(car.bg_rear.bogie_pos)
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
            blocks        = saved_blocks,
            seats         = car.seats,
            light_anchors = car.light_anchors,
            glues         = saved_glues,
            is_loco       = car.is_loco,
            span          = car.span,
            y_shift       = car.y_shift,
            bogie_variant = car.bogie_variant or "standard",
            dual_bogie    = car.dual_bogie,
            half_wb       = car.half_wb,
            z_half_shift  = car.dual_bogie and ((car.wheelbase % 2) == 1) or false,
            bogies        = car.dual_bogie and {
                {variant = car.bg.variant or "standard",      z_off =  car.half_wb},
                {variant = car.bg_rear.variant or "standard", z_off = -car.half_wb},
            } or nil,
        }
        wagon_ids[#wagon_ids + 1] = wid
    end

    local train_id = advtrains.create_new_train_at(lead_pos, lead_connid, 0, wagon_ids)
    if not train_id then
        for _, wid in ipairs(wagon_ids) do advtrains.wagons[wid] = nil end
        for _, car in ipairs(carriages) do
            kinetica_rails.spawn_placed_bogie(car.bg.track_pos, car.bogie_variant, fwd_step % 4)
            if car.bg_rear then
                kinetica_rails.spawn_placed_bogie(car.bg_rear.track_pos, car.bg_rear.variant, fwd_step % 4)
            end
            for _, b in ipairs(car.blocks) do
                local def = core.registered_nodes[b.name]
                local pt2 = def and def.paramtype2
                local wp2 = (pt2 == "facedir" or pt2 == "colorfacedir")
                    and C.rotate_facedir_y(b.param2, fwd_step) or (b.param2 or 0)
                core.set_node(b.wpos, {name = b.name, param2 = wp2})
                if b.meta then C.restore_meta(b.wpos, b.meta) end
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
    local dual_cnt = 0
    for _, car in ipairs(carriages) do if car.dual_bogie then dual_cnt = dual_cnt + 1 end end
    local extra = dual_cnt > 0 and string.format(" (%d dual-bogie)", dual_cnt) or ""
    return true, string.format("Assembled Train #%s (%d carriage%s%s)! Right-click the cab to drive.",
        tostring(train_id), #wagon_ids, #wagon_ids == 1 and "" or "s", extra)
end

-- ============================================================================
-- DISASSEMBLE TRAIN (Stopped Kinetica Train -> Solid Blocks + Train Bogies)
-- ============================================================================
local function disassemble_train_at_station(station_pos, player)
    local pname = player:get_player_name()
    local track_pos, _, conns = find_station_track(station_pos)
    if not track_pos then
        return false, "No AdvTrains track found beside this station."
    end

    local train_id = advtrains.get_train_at_pos(track_pos)
    if not train_id then
        local fwd_step = get_track_cardinal_axis(track_pos, conns, player:get_look_horizontal())
        local fwd = fwd_step and API.step_to_fwd(fwd_step) or nil
        local best_dist = 7.5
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
        plans[#plans + 1] = {
            wid   = kw.wid,
            pos   = wpos,
            step  = step,
            kd    = kw.data.kinetica_data,
            owner = kw.data.owner or pname,
        }
    end

    -- Pre-check protection for every target node before removing the train
    for _, pl in ipairs(plans) do
        local center
        if pl.kd.dual_bogie and pl.kd.half_wb and pl.kd.bogies and #pl.kd.bogies == 2 then
            local fwd = API.step_to_fwd(pl.step)
            local p_front = vector.round({
                x = pl.pos.x + fwd.x * pl.kd.half_wb,
                y = pl.pos.y,
                z = pl.pos.z + fwd.z * pl.kd.half_wb,
            })
            local p_rear = vector.round({
                x = pl.pos.x - fwd.x * pl.kd.half_wb,
                y = pl.pos.y,
                z = pl.pos.z - fwd.z * pl.kd.half_wb,
            })
            if core.is_protected(p_front, pname) or core.is_protected(p_rear, pname) then
                return false, "Cannot disassemble: track area is protected."
            end
            center = {
                x = (p_front.x + p_rear.x) * 0.5,
                y = p_front.y,
                z = (p_front.z + p_rear.z) * 0.5,
            }
        else
            center = vector.round(pl.pos)
            if core.is_protected(center, pname) then
                return false, "Cannot disassemble: track area is protected."
            end
        end
        for _, b in ipairs(pl.kd.blocks or {}) do
            local wrel = API.local_to_world_rel(b.rel, pl.step)
            local wp   = vector.round({x = center.x + wrel.x, y = center.y + wrel.y, z = center.z + wrel.z})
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
        local center
        if pl.kd.dual_bogie and pl.kd.half_wb and pl.kd.bogies and #pl.kd.bogies == 2 then
            local fwd = API.step_to_fwd(pl.step)
            local p_front = vector.round({
                x = pl.pos.x + fwd.x * pl.kd.half_wb,
                y = pl.pos.y,
                z = pl.pos.z + fwd.z * pl.kd.half_wb,
            })
            local p_rear = vector.round({
                x = pl.pos.x - fwd.x * pl.kd.half_wb,
                y = pl.pos.y,
                z = pl.pos.z - fwd.z * pl.kd.half_wb,
            })
            center = {
                x = (p_front.x + p_rear.x) * 0.5,
                y = p_front.y,
                z = (p_front.z + p_rear.z) * 0.5,
            }
            kinetica_rails.spawn_placed_bogie(p_front, pl.kd.bogies[1].variant, pl.step % 4)
            kinetica_rails.spawn_placed_bogie(p_rear,  pl.kd.bogies[2].variant, pl.step % 4)
        else
            center = vector.round(pl.pos)
            kinetica_rails.spawn_placed_bogie(center, pl.kd and pl.kd.bogie_variant, pl.step % 4)
        end

        for _, b in ipairs(pl.kd.blocks or {}) do
            local wrel = API.local_to_world_rel(b.rel, pl.step)
            local wp   = vector.round({x = center.x + wrel.x, y = center.y + wrel.y, z = center.z + wrel.z})
            local def  = core.registered_nodes[b.name]
            local pt2  = def and def.paramtype2
            local wp2  = (pt2 == "facedir" or pt2 == "colorfacedir")
                and C.rotate_facedir_y(b.param2, pl.step) or (b.param2 or 0)
            core.set_node(wp, {name = b.name, param2 = wp2})
            if b.meta then
                C.restore_meta(wp, b.meta)
            end
            restored_blocks = restored_blocks + 1
        end

        for _, g in ipairs(pl.kd.glues or {}) do
            local r1 = API.local_to_world_rel(g.minp, pl.step)
            local r2 = API.local_to_world_rel(g.maxp, pl.step)
            local p1 = vector.round({x = center.x + r1.x, y = center.y + r1.y, z = center.z + r1.z})
            local p2 = vector.round({x = center.x + r2.x, y = center.y + r2.y, z = center.z + r2.z})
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
-- STATION UI (Create-Style Assemble / Disassemble Popup)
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

    local track_pos = find_station_track(pos)
    local train_id  = track_pos and advtrains.get_train_at_pos(track_pos) or nil
    local status
    if not track_pos then
        status = core.colorize("#E53935", "No AdvTrains track detected beside station!")
    elseif train_id then
        status = core.colorize("#43A047", "Train #" .. tostring(train_id) .. " docked at station")
    else
        status = core.colorize("#FFB300", "Track ready — place 1 or 2 glued Train Bogies to assemble")
    end

    open_station_pos[pname] = vector.new(pos.x, pos.y, pos.z)
    local fs = table.concat({
        "formspec_version[4]",
        "size[8.5,5.4]",
        "no_prepend[]",
        "bgcolor[#12141AF2;true]",
        "style_type[label;textcolor=#F2F4F8]",
        "style_type[field;textcolor=#FFFFFF;bgcolor=#1E222CFF]",
        "style_type[button,button_exit;bgcolor=#2A303EFF;bgcolor_hovered=#E53935FF;textcolor=#FFFFFF]",
        "label[0.4,0.5;Kinetica Train Station]",
        "label[0.4,1.05;" .. core.formspec_escape(status) .. "]",
        "field[0.4,1.8;7.7,0.75;station_name;Station Name;" .. core.formspec_escape(sname) .. "]",
        "button_exit[0.4,2.9;3.7,0.9;btn_assemble;Assemble Train]",
        "button_exit[4.4,2.9;3.7,0.9;btn_disassemble;Disassemble Train]",
        "label[0.4,4.35;Controls when seated: W/S Throttle | Space Brake | Shift+Aux1 Exit]",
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
