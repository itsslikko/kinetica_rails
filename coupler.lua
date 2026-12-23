-- kinetica_rails/coupler.lua
-- Create-style Coupler Hook Tool:
--   • Right-Click (or Left-Click) ANY part of Wagon A, then ANY part of Wagon B
--     (both stopped within max bumper-to-bumper gap) to couple them cleanly.
--   • Automatically advances train.index on prepend so coupled carriages stay in place.
--   • Sneak + Right-Click (or Sneak + Left-Click) any coupled wagon to decouple cleanly.

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    ITEM_NAME           = "kinetica_rails:coupler",
    COUPLER_MAX_GAP     = tonumber(core.settings:get("kinetica_rails_coupler_max_dist")) or 6.0,
    RAYCAST_MAX_DIST    = 12.0, -- Click reach onto any carriage wall, window, roof, or bogie
    RAYCAST_BOX_PADDING = 0.35, -- Forgiving hitbox pad around carriage bounds
    SELECTION_TIMEOUT_S = 30,   -- Seconds before pending Wagon A lock expires
    END_STOP_MARGIN     = 0.5,  -- Safety clearance from track end when advancing train.index
}

local C = kinetica_rails.compat

-- Per-player selection: [pname] = { wid = string, train_id = string, time = number }
local pending_link = {}

core.register_on_leaveplayer(function(player)
    if player then pending_link[player:get_player_name()] = nil end
end)

local function spawn_couple_spark(pos)
    if not pos then return end
    core.add_particlespawner({
        amount = 10,
        time = 0.15,
        minpos = {x = pos.x - 0.35, y = pos.y + 0.1, z = pos.z - 0.35},
        maxpos = {x = pos.x + 0.35, y = pos.y + 0.7, z = pos.z + 0.35},
        minvel = {x = -1.2, y = 0.6, z = -1.2},
        maxvel = {x =  1.2, y = 1.6, z =  1.2},
        minexptime = 0.25,
        maxexptime = 0.45,
        minsize = 1.6,
        maxsize = 2.6,
        glow = 12,
        texture = "kinetica_rails_spark.png",
    })
end

-- AdvTrains spacing half-length (wagon_span)
local function get_wagon_span(wid, wle, wdata)
    if wle and type(wle.wagon_span) == "number" and wle.wagon_span > 0 then
        return wle.wagon_span
    end
    local le = (not wle) and wid and advtrains.get_wagon_entity(wid) or nil
    if le and type(le.wagon_span) == "number" and le.wagon_span > 0 then
        return le.wagon_span
    end
    local wd = wdata or (wid and advtrains.wagons and advtrains.wagons[wid]) or nil
    if wd then
        if wd.kinetica_data and type(wd.kinetica_data.span) == "number" and wd.kinetica_data.span > 0 then
            return wd.kinetica_data.span
        end
        local proto = wd.type and advtrains.wagon_prototypes and advtrains.wagon_prototypes[wd.type]
        if proto and type(proto.wagon_span) == "number" and proto.wagon_span > 0 then
            return proto.wagon_span
        end
    end
    return 1.5
end

-- Physical carriage body half-length (used for accurate visual bumper-to-bumper gap)
local function get_wagon_body_half_len(wid, wle, wdata)
    local wd = wdata or (wid and advtrains.wagons and advtrains.wagons[wid]) or nil
    local kd = wd and wd.kinetica_data
    if kd and type(kd.body_half_len) == "number" and kd.body_half_len > 0.25 then
        return kd.body_half_len
    end
    return get_wagon_span(wid, wle, wd)
end

-- Oriented local-space AABB raycast helper (hits anywhere on a carriage's body!)
local function ray_aabb_hit(o, d, bmin, bmax, max_t)
    local tmin, tmax = 0.0, max_t
    for _, axis in ipairs({"x", "y", "z"}) do
        local oa, da = o[axis], d[axis]
        if math.abs(da) < 1e-6 then
            if oa < bmin[axis] or oa > bmax[axis] then return nil end
        else
            local t1 = (bmin[axis] - oa) / da
            local t2 = (bmax[axis] - oa) / da
            if t1 > t2 then t1, t2 = t2, t1 end
            if t1 > tmin then tmin = t1 end
            if t2 < tmax then tmax = t2 end
            if tmin > tmax then return nil end
        end
    end
    return tmin
end

local function get_wagon_local_bounds(wle, wdata)
    local kd = wdata and wdata.kinetica_data
    local y_off = (kd and kd.y_shift) or 0
    if kd and kd.bounds then
        local b = kd.bounds
        return
            {x = b.min_x, y = math.min(-0.4, b.min_y + y_off), z = b.min_z},
            {x = b.max_x, y = math.max( 0.8, b.max_y + y_off), z = b.max_z}
    end
    if kd and kd.blocks and #kd.blocks > 0 then
        local min_x, max_x =  999, -999
        local min_y, max_y =  999, -999
        local min_z, max_z =  999, -999
        for _, blk in ipairs(kd.blocks) do
            if blk.rel then
                if blk.rel.x < min_x then min_x = blk.rel.x end
                if blk.rel.x > max_x then max_x = blk.rel.x end
                if blk.rel.y < min_y then min_y = blk.rel.y end
                if blk.rel.y > max_y then max_y = blk.rel.y end
                if blk.rel.z < min_z then min_z = blk.rel.z end
                if blk.rel.z > max_z then max_z = blk.rel.z end
            end
        end
        if min_x <= max_x then
            kd.bounds = {
                min_x = min_x - 0.5, max_x = max_x + 0.5,
                min_y = min_y - 0.5, max_y = max_y + 0.5,
                min_z = min_z - 0.5, max_z = max_z + 0.5,
            }
            return
                {x = kd.bounds.min_x, y = math.min(-0.4, kd.bounds.min_y + y_off), z = kd.bounds.min_z},
                {x = kd.bounds.max_x, y = math.max( 0.8, kd.bounds.max_y + y_off), z = kd.bounds.max_z}
        end
    end
    local sp = get_wagon_span(wdata and wdata.id, wle, wdata)
    return {x = -1.6, y = -0.4, z = -sp}, {x = 1.6, y = 3.0, z = sp}
end

-- Resolve an AdvTrains wagon entity from a pointed_thing OR full-carriage oriented AABB raycast
local function resolve_pointed_wagon(pointed_thing, user)
    if pointed_thing and pointed_thing.type == "object" and pointed_thing.ref then
        local obj = pointed_thing.ref
        local le  = obj:get_luaentity()
        if le then
            if le.id and advtrains.wagons[le.id] then
                return le, advtrains.wagons[le.id]
            end
            local cur = le.parent_obj
            for _ = 1, 3 do
                if not cur then break end
                local ple = cur:get_luaentity()
                if ple and ple.id and advtrains.wagons[ple.id] then
                    return ple, advtrains.wagons[ple.id]
                end
                cur = ple and ple.parent_obj or nil
            end
        end
    end

    if user and user:is_player() then
        local ppos = user:get_pos()
        if not ppos then return nil, nil end
        local props = user:get_properties()
        local eye = {x = ppos.x, y = ppos.y + ((props and props.eye_height) or 1.47), z = ppos.z}
        local dir = user:get_look_dir()
        local max_d = CONFIG.RAYCAST_MAX_DIST or 12.0
        local pad   = CONFIG.RAYCAST_BOX_PADDING or 0.35

        local best_le, best_data, best_t = nil, nil, max_d
        for wid, wdata in pairs(advtrains.wagons or {}) do
            local wle = advtrains.get_wagon_entity(wid)
            local wpos = wle and wle.object and wle.object:get_pos()
            if wpos then
                -- Quick broad-phase rejection before local AABB raycast
                local sp = get_wagon_span(wid, wle, wdata)
                if vector.distance(eye, wpos) <= (max_d + sp + 4.0) then
                    local yaw = wle.object:get_yaw() or wle.old_yaw or 0
                    local cy, sy = math.cos(yaw), math.sin(yaw)
                    local ox, oy, oz = eye.x - wpos.x, eye.y - wpos.y, eye.z - wpos.z
                    local lo = {
                        x =  ox * cy + oz * sy,
                        y =  oy,
                        z = -ox * sy + oz * cy,
                    }
                    local ld = {
                        x =  dir.x * cy + dir.z * sy,
                        y =  dir.y,
                        z = -dir.x * sy + dir.z * cy,
                    }
                    local bmin, bmax = get_wagon_local_bounds(wle, wdata)
                    local hit_t = ray_aabb_hit(
                        lo, ld,
                        {x = bmin.x - pad, y = bmin.y - pad, z = bmin.z - pad},
                        {x = bmax.x + pad, y = bmax.y + pad, z = bmax.z + pad},
                        best_t
                    )
                    if hit_t and hit_t < best_t then
                        best_t    = hit_t
                        best_le   = wle
                        best_data = wdata
                    end
                end
            end
        end
        return best_le, best_data
    end
    return nil, nil
end

local function handle_coupler_action(user, pointed_thing)
    if not user or not user:is_player() then return end
    local pname = user:get_player_name()
    local ctrl  = user:get_player_control()
    local sneak = ctrl and ctrl.sneak

    if not core.check_player_privs(user, {train_operator = true}) then
        core.chat_send_player(pname, "[Kinetica Rails] You need the 'train_operator' privilege to couple or decouple trains.")
        return
    end

    local wle, wdata = resolve_pointed_wagon(pointed_thing, user)
    if not wle or not wdata then
        if sneak and pending_link[pname] then
            pending_link[pname] = nil
            core.chat_send_player(pname, "[Kinetica Rails] Coupler selection cleared.")
        else
            core.chat_send_player(pname, "[Kinetica Rails] Aim at a stopped train carriage or bogie to couple/decouple.")
        end
        return
    end

    local train = wdata.train_id and advtrains.trains[wdata.train_id]
    if not train then return end
    if math.abs(train.velocity or 0) > 0.05 then
        core.chat_send_player(pname, "[Kinetica Rails] Stop the train completely before coupling or decoupling!")
        return
    end

    -- SNEAK + CLICK: DECOUPLE this wagon from its train
    if sneak then
        pending_link[pname] = nil
        local nparts = #(train.trainparts or {})
        if nparts <= 1 then
            core.chat_send_player(pname, "[Kinetica Rails] This carriage is already a single uncoupled unit.")
            return
        end
        local split_idx = wdata.pos_in_trainparts or 1
        if split_idx <= 1 then split_idx = 2 end
        local target_wid = train.trainparts[split_idx]
        if target_wid and advtrains.safe_decouple_wagon(target_wid, pname) then
            if kinetica_rails.refresh_train_couplers then
                kinetica_rails.refresh_train_couplers(wdata.train_id)
                local new_wd = advtrains.wagons and advtrains.wagons[target_wid]
                if new_wd and new_wd.train_id and new_wd.train_id ~= wdata.train_id then
                    kinetica_rails.refresh_train_couplers(new_wd.train_id)
                end
            end
            local pos = wle.object:get_pos()
            C.play_sfx("default_place_node_metal", pos, 0.7, 0.8)
            spawn_couple_spark(pos)
            core.chat_send_player(pname, "[Kinetica Rails] Decoupled carriage cleanly!")
        else
            core.chat_send_player(pname, "[Kinetica Rails] Could not decouple here (make sure both ends are fully on track).")
        end
        return
    end

    -- NORMAL CLICK: Select Wagon A, then Wagon B to COUPLE
    local sel = pending_link[pname]
    if not sel or (core.get_gametime() - (sel.time or 0)) > CONFIG.SELECTION_TIMEOUT_S then
        pending_link[pname] = {
            wid      = wdata.id,
            train_id = wdata.train_id,
            time     = core.get_gametime(),
        }
        local pos = wle.object:get_pos()
        C.play_sfx("default_place_node_hard", pos, 0.5, 1.25)
        spawn_couple_spark(pos)
        core.chat_send_player(pname, "[Kinetica Rails] Coupler locked onto Train #" .. tostring(wdata.train_id)
            .. " — click a neighboring stopped carriage to couple (Sneak+Click to decouple).")
        return
    end

    pending_link[pname] = nil

    if sel.train_id == wdata.train_id then
        core.chat_send_player(pname, "[Kinetica Rails] Both carriages are already part of the same train! Use Sneak+Click to decouple.")
        return
    end

    local t1 = advtrains.trains[sel.train_id]
    local w1_le = advtrains.get_wagon_entity(sel.wid)
    local w1_data = advtrains.wagons[sel.wid]
    if not t1 or not w1_le or not w1_data then
        core.chat_send_player(pname, "[Kinetica Rails] First carriage is no longer available — try again.")
        return
    end
    if math.abs(t1.velocity or 0) > 0.05 then
        core.chat_send_player(pname, "[Kinetica Rails] Both trains must be completely stopped to couple!")
        return
    end

    local p1 = w1_le.object:get_pos()
    local p2 = wle.object:get_pos()
    if not p1 or not p2 then return end

    -- Measure true bumper-to-bumper gap between actual carriage ends
    local body_hl1 = get_wagon_body_half_len(sel.wid, w1_le, w1_data)
    local body_hl2 = get_wagon_body_half_len(wdata.id, wle, wdata)
    local center_dist = vector.distance(p1, p2)
    local bumper_gap  = math.max(0, center_dist - body_hl1 - body_hl2)
    if bumper_gap > CONFIG.COUPLER_MAX_GAP then
        core.chat_send_player(pname, string.format(
            "[Kinetica Rails] Carriages are too far apart (%.1f block bumper gap; max %.1f blocks).",
            bumper_gap, CONFIG.COUPLER_MAX_GAP))
        return
    end

    if not advtrains.check_driving_couple_protection(pname, w1_data.owner, w1_data.whitelist)
       or not advtrains.check_driving_couple_protection(pname, wdata.owner, wdata.whitelist) then
        core.chat_send_player(pname, "[Kinetica Rails] You don't have permission to couple one of these carriages.")
        return
    end

    local y1 = (w1_le.object:get_yaw() or 0) + (w1_data.wagon_flipped and math.pi or 0)
    local y2 = (wle.object:get_yaw() or 0) + (wdata.wagon_flipped and math.pi or 0)
    local dy = y2 - y1
    while dy >  math.pi do dy = dy - 2 * math.pi end
    while dy < -math.pi do dy = dy + 2 * math.pi end
    local opposite = math.abs(dy) > (math.pi * 0.5)

    local f1 = {x = -math.sin(y1), y = 0, z = math.cos(y1)}
    local d12 = vector.subtract(p2, p1)
    local prepend = (d12.x * f1.x + d12.z * f1.z) > 0

    local t2_id = wdata.train_id
    local t2    = advtrains.trains[t2_id]
    if not t2 or not t2.trainparts or #t2.trainparts == 0 then
        core.chat_send_player(pname, "[Kinetica Rails] Second train is no longer available.")
        return
    end

    -- Precompute AdvTrains path length (2 * wagon_span per wagon) BEFORE removing Train 2
    local added_len = 0
    for _, mwid in ipairs(t2.trainparts) do
        added_len = added_len + (get_wagon_span(mwid) * 2)
    end

    local prepend_target_idx = nil
    if prepend and t1.index and added_len > 0 then
        local ok_idx, new_idx = pcall(advtrains.path_get_index_by_offset, t1, t1.index, added_len)
        if ok_idx and type(new_idx) == "number" then
            if type(t1.path_extent_max) == "number" then
                new_idx = math.min(new_idx, t1.path_extent_max - CONFIG.END_STOP_MARGIN)
            end
            if new_idx > t1.index then
                prepend_target_idx = new_idx
            end
        end
    end

    local moved_parts = advtrains.remove_train(t2_id)
    if not moved_parts or #moved_parts == 0 then
        core.chat_send_player(pname, "[Kinetica Rails] Failed to merge trains.")
        return
    end

    if opposite then
        local rev = {}
        for i = #moved_parts, 1, -1 do
            local mwid = moved_parts[i]
            if advtrains.wagons[mwid] then
                advtrains.wagons[mwid].wagon_flipped = not advtrains.wagons[mwid].wagon_flipped
            end
            rev[#rev + 1] = mwid
        end
        moved_parts = rev
    end

    if prepend then
        for i = #moved_parts, 1, -1 do
            advtrains.add_wagon_to_train(moved_parts[i], sel.train_id, 1)
        end
        if prepend_target_idx and advtrains.trains[sel.train_id] then
            advtrains.trains[sel.train_id].index = prepend_target_idx
        end
    else
        for _, mwid in ipairs(moved_parts) do
            advtrains.add_wagon_to_train(mwid, sel.train_id)
        end
    end

    if type(advtrains.update_trainpart_properties) == "function" then
        advtrains.update_trainpart_properties(sel.train_id)
    end
    advtrains.spawn_wagons(sel.train_id)
    if kinetica_rails.refresh_train_couplers then
        core.after(0, function()
            kinetica_rails.refresh_train_couplers(sel.train_id)
        end)
    end
    local mid = vector.multiply(vector.add(p1, p2), 0.5)
    C.play_sfx("default_place_node_metal", mid, 0.8, 1.05)
    spawn_couple_spark(mid)
    core.chat_send_player(pname, string.format(
        "[Kinetica Rails] Coupled! Train #%s now has %d carriages.",
        tostring(sel.train_id), #(advtrains.trains[sel.train_id].trainparts or {})))
end

core.register_tool(CONFIG.ITEM_NAME, {
    description = "Train Coupler Hook\nClick anywhere on Wagon A, then Wagon B to couple stopped carriages\nSneak + Click a coupled carriage to decouple cleanly",
    inventory_image = "kinetica_rails_coupler.png",
    wield_image     = "kinetica_rails_coupler.png",
    stack_max       = 1,
    on_use = function(itemstack, user, pointed_thing)
        handle_coupler_action(user, pointed_thing)
        return itemstack
    end,
    on_place = function(itemstack, placer, pointed_thing)
        handle_coupler_action(placer, pointed_thing)
        return itemstack
    end,
    on_secondary_use = function(itemstack, user, pointed_thing)
        handle_coupler_action(user, pointed_thing)
        return itemstack
    end,
})

local mat = C.get_craft_items()
core.register_craft({
    output = CONFIG.ITEM_NAME,
    recipe = {
        {"",        mat.brass, mat.iron},
        {"",        mat.iron,  mat.brass},
        {mat.wood,  "",        ""},
    },
})
