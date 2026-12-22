-- kinetica_rails/coupler.lua
-- Create-style Coupler Hook Tool:
--   • Right-Click (or Left-Click) Wagon A, then Wagon B (both stopped within max distance)
--     to couple them into one AdvTrains train with a live 3D drawbar.
--   • Sneak + Right-Click (or Sneak + Left-Click) any coupled wagon to decouple cleanly.

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    ITEM_NAME        = "kinetica_rails:coupler",
    COUPLER_MAX_DIST = tonumber(core.settings:get("kinetica_rails_coupler_max_dist")) or 8.0,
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

-- Resolve an AdvTrains wagon entity from a pointed_thing (works on root wagon OR child block/bogie!)
local function resolve_pointed_wagon(pointed_thing, user)
    if pointed_thing and pointed_thing.type == "object" and pointed_thing.ref then
        local obj = pointed_thing.ref
        local le  = obj:get_luaentity()
        if le then
            if le.id and advtrains.wagons[le.id] then
                return le, advtrains.wagons[le.id]
            end
            -- Climb up parent_obj chain (child block / bogie part / pivot / drawbar -> root wagon)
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
    -- Fallback: find closest wagon near the player's aim ray within 6 blocks
    if user and user:is_player() then
        local eye = vector.add(user:get_pos(), {x = 0, y = user:get_properties().eye_height or 1.47, z = 0})
        local dir = user:get_look_dir()
        local best_le, best_data, best_d = nil, nil, 2.2
        for wid, wdata in pairs(advtrains.wagons or {}) do
            local wle = advtrains.get_wagon_entity(wid)
            local wpos = wle and wle.object and wle.object:get_pos()
            if wpos then
                local to_w = vector.subtract(wpos, eye)
                local proj = vector.dot(to_w, dir)
                if proj > 0.3 and proj < 7.5 then
                    local perp = vector.distance(wpos, vector.add(eye, vector.multiply(dir, proj)))
                    if perp < best_d then
                        best_d = perp
                        best_le = wle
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
    if not sel or (core.get_gametime() - (sel.time or 0)) > 30 then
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
    local dist = vector.distance(p1, p2)
    if dist > CONFIG.COUPLER_MAX_DIST then
        core.chat_send_player(pname, string.format(
            "[Kinetica Rails] Carriages are too far apart (%.1f blocks; max %.1f blocks).",
            dist, CONFIG.COUPLER_MAX_DIST))
        return
    end

    -- Check driving/couple protection on both wagons
    if not advtrains.check_driving_couple_protection(pname, w1_data.owner, w1_data.whitelist)
       or not advtrains.check_driving_couple_protection(pname, wdata.owner, wdata.whitelist) then
        core.chat_send_player(pname, "[Kinetica Rails] You don't have permission to couple one of these carriages.")
        return
    end

    -- Join Train 2's wagons onto Train 1 cleanly (preserving flip states if facing opposite)
    local y1 = (w1_le.object:get_yaw() or 0) + (w1_data.wagon_flipped and math.pi or 0)
    local y2 = (wle.object:get_yaw() or 0) + (wdata.wagon_flipped and math.pi or 0)
    local dy = y2 - y1
    while dy >  math.pi do dy = dy - 2 * math.pi end
    while dy < -math.pi do dy = dy + 2 * math.pi end
    local opposite = math.abs(dy) > (math.pi * 0.5)

    -- Check whether Train 2 sits in front of or behind Train 1 along Train 1's heading
    local f1 = {x = -math.sin(y1), y = 0, z = math.cos(y1)}
    local d12 = vector.subtract(p2, p1)
    local prepend = (d12.x * f1.x + d12.z * f1.z) > 0

    local t2_id = wdata.train_id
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
    else
        for _, mwid in ipairs(moved_parts) do
            advtrains.add_wagon_to_train(mwid, sel.train_id)
        end
    end

    advtrains.spawn_wagons(sel.train_id)
    local mid = vector.multiply(vector.add(p1, p2), 0.5)
    C.play_sfx("default_place_node_metal", mid, 0.8, 1.05)
    spawn_couple_spark(mid)
    core.chat_send_player(pname, string.format(
        "[Kinetica Rails] Coupled! Train #%s now has %d carriages.",
        tostring(sel.train_id), #(advtrains.trains[sel.train_id].trainparts or {})))
end

core.register_tool(CONFIG.ITEM_NAME, {
    description = "Train Coupler Hook\nClick Wagon A, then Wagon B to couple stopped carriages\nSneak + Click a coupled carriage to decouple cleanly",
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
