-- kinetica_rails/track_layer.lua
-- Create-style Smart Track Layer for AdvTrains with Live Hologram Preview:
--   • Right-Click Point A to lock start anchor (shows glowing gold beacon + live green/red preview line).
--   • Right-Click Point B to lay aligned straight runs, 45° diagonal runs, or 1:2 cardinal slopes.
--   • Sneak + Right-Click: Cancel Point A, or toggle Auto-Ballast Bridge mode.

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    ITEM_NAME                  = "kinetica_rails:track_layer",
    MAX_SPAN_LENGTH            = 64,    -- Max nodes per placement
    PREVIEW_RAY_RANGE          = 48,    -- Max look distance for live preview
    PREVIEW_TICK_SEC           = 0.14,  -- Live preview refresh interval (0 CPU when idle)
    CONSUME_TRACKS_IN_SURVIVAL = true,  -- Consumes advtrains:dtrack_placer in Survival
    AUTO_CLEAR_BUILDABLES      = true,  -- Clears grass, snow, flowers in the track path
    DEFAULT_BRIDGE_MODE        = false, -- Places gravel/cobble under airborne tracks when ON
    TRACK_PLACER_CANDIDATES    = {
        "advtrains:dtrack_placer",
        "advtrains_train_track:dtrack_placer",
    },
    SLOPE_LOW_NODE             = "advtrains:dtrack_vst1",
    SLOPE_HIGH_NODE            = "advtrains:dtrack_vst2",
}

local C = kinetica_rails.compat

-- Per-player transient state (zero-lag; cleared on leave)
local player_state = {} -- [pname] = { start_pos = vec, bridge_mode = bool }
local active_anchors = 0

core.register_on_leaveplayer(function(player)
    if not player then return end
    local pname = player:get_player_name()
    if player_state[pname] and player_state[pname].start_pos then
        active_anchors = math.max(0, active_anchors - 1)
    end
    player_state[pname] = nil
end)

local function get_pstate(pname)
    local st = player_state[pname]
    if not st then
        st = { start_pos = nil, bridge_mode = CONFIG.DEFAULT_BRIDGE_MODE }
        player_state[pname] = st
    end
    return st
end

local function set_start_pos(st, pos)
    if st.start_pos and not pos then
        active_anchors = math.max(0, active_anchors - 1)
    elseif not st.start_pos and pos then
        active_anchors = active_anchors + 1
    end
    st.start_pos = pos
end

local function resolve_track_placer_item()
    for _, name in ipairs(CONFIG.TRACK_PLACER_CANDIDATES) do
        if core.registered_items[name] then return name end
    end
    for name, _ in pairs(core.registered_items) do
        if string.find(name, "dtrack_placer", 1, true) then return name end
    end
    return nil
end

local function resolve_ballast_node()
    if core.registered_nodes["mcl_core:gravel"] then return "mcl_core:gravel" end
    if core.registered_nodes["mcl_core:cobble"] then return "mcl_core:cobble" end
    if core.registered_nodes["default:gravel"] then return "default:gravel" end
    if core.registered_nodes["default:cobble"] then return "default:cobble" end
    return nil
end

local function is_replaceable_for_track(pos)
    local n = core.get_node(pos)
    if n.name == "air" then return true end
    if advtrains.is_track(n.name) then return true end
    if not CONFIG.AUTO_CLEAR_BUILDABLES then return false end
    local def = core.registered_nodes[n.name]
    if not def then return false end
    if def.buildable_to then return true end
    if core.get_item_group(n.name, "flora") > 0
       or core.get_item_group(n.name, "grass") > 0
       or core.get_item_group(n.name, "snow") > 0 then
        return not def.walkable
    end
    return false
end

local function ensure_support_under(pos, bridge_mode, pname)
    local below = {x = pos.x, y = pos.y - 1, z = pos.z}
    local bn = core.get_node(below)
    local bdef = core.registered_nodes[bn.name]
    if bdef and bdef.walkable then return true end
    if not bridge_mode then return true end
    if core.is_protected(below, pname) then return false end
    local ballast = resolve_ballast_node()
    if ballast then core.set_node(below, {name = ballast}) end
    return true
end

-- ============================================================================
-- PATH PLANNER (Straight, 45° Diagonal, and 1:2 Cardinal Slopes)
-- ============================================================================
local function plan_flat_path(p1, p2)
    local pts = {}
    local cx, cz = p1.x, p1.z
    local tx, tz = p2.x, p2.z
    local y = p1.y

    local dx = tx - cx
    local dz = tz - cz
    local sx = dx == 0 and 0 or (dx > 0 and 1 or -1)
    local sz = dz == 0 and 0 or (dz > 0 and 1 or -1)
    local ax, az = math.abs(dx), math.abs(dz)

    local diag = math.min(ax, az)
    local straight = math.abs(ax - az)
    local lead = math.floor(straight / 2)
    local tail = straight - lead

    pts[#pts + 1] = {x = cx, y = y, z = cz, kind = "flat"}
    local function step_straight(count)
        for _ = 1, count do
            if ax >= az then cx = cx + sx else cz = cz + sz end
            pts[#pts + 1] = {x = cx, y = y, z = cz, kind = "flat"}
        end
    end

    step_straight(lead)
    for _ = 1, diag do
        cx = cx + sx; cz = cz + sz
        pts[#pts + 1] = {x = cx, y = y, z = cz, kind = "flat"}
    end
    step_straight(tail)
    return pts
end

local function cardinal_to_slope_param2(dx, dz)
    if dz > 0 then return 0
    elseif dx > 0 then return 1
    elseif dz < 0 then return 2
    else return 3 end
end

local function plan_sloped_path(p1, p2)
    local dx, dy, dz = p2.x - p1.x, p2.y - p1.y, p2.z - p1.z
    if dx ~= 0 and dz ~= 0 then
        return nil, "Sloped tracks must run along a straight cardinal axis (N/S/E/W)."
    end
    local hdist = math.max(math.abs(dx), math.abs(dz))
    local vdist = math.abs(dy)
    if hdist < vdist * 2 then
        return nil, string.format("Slope too steep (need at least %d blocks horizontal for %d vertical).", vdist * 2, vdist)
    end
    if not core.registered_nodes[CONFIG.SLOPE_LOW_NODE] or not core.registered_nodes[CONFIG.SLOPE_HIGH_NODE] then
        return nil, "AdvTrains slope track nodes (dtrack_vst1/vst2) not found."
    end

    local sx = dx == 0 and 0 or (dx > 0 and 1 or -1)
    local sz = dz == 0 and 0 or (dz > 0 and 1 or -1)
    local climbing = (dy > 0)
    local slope_p2 = climbing and cardinal_to_slope_param2(sx, sz) or cardinal_to_slope_param2(-sx, -sz)

    local pts = {}
    local cx, cy, cz = p1.x, p1.y, p1.z
    local extra_flat = hdist - (vdist * 2)
    local lead_flat = math.floor(extra_flat / 2)
    local tail_flat = extra_flat - lead_flat

    pts[#pts + 1] = {x = cx, y = cy, z = cz, kind = "flat"}
    for _ = 1, lead_flat do
        cx = cx + sx; cz = cz + sz
        pts[#pts + 1] = {x = cx, y = cy, z = cz, kind = "flat"}
    end
    for _ = 1, vdist do
        if climbing then
            cx = cx + sx; cz = cz + sz
            pts[#pts + 1] = {x = cx, y = cy, z = cz, kind = "slope", node = CONFIG.SLOPE_LOW_NODE, param2 = slope_p2}
            cx = cx + sx; cz = cz + sz
            pts[#pts + 1] = {x = cx, y = cy, z = cz, kind = "slope", node = CONFIG.SLOPE_HIGH_NODE, param2 = slope_p2}
            cy = cy + 1
        else
            cy = cy - 1
            cx = cx + sx; cz = cz + sz
            pts[#pts + 1] = {x = cx, y = cy, z = cz, kind = "slope", node = CONFIG.SLOPE_HIGH_NODE, param2 = slope_p2}
            cx = cx + sx; cz = cz + sz
            pts[#pts + 1] = {x = cx, y = cy, z = cz, kind = "slope", node = CONFIG.SLOPE_LOW_NODE, param2 = slope_p2}
        end
    end
    for _ = 1, tail_flat do
        cx = cx + sx; cz = cz + sz
        pts[#pts + 1] = {x = cx, y = cy, z = cz, kind = "flat"}
    end
    if pts[#pts].x ~= p2.x or pts[#pts].z ~= p2.z then
        pts[#pts + 1] = {x = p2.x, y = p2.y, z = p2.z, kind = "flat"}
    end
    return pts
end

local function plan_path(p1, p2)
    if p1.y == p2.y then
        return plan_flat_path(p1, p2), nil
    end
    return plan_sloped_path(p1, p2)
end

-- Exact segment-aligned flat track placement (never twists sideways from player camera!)
local function place_aligned_flat_track(pos, dx, dz, is_corner, yaw, player)
    if advtrains.is_track(core.get_node(pos).name) then
        return true, false
    end

    -- On corner transitions, let AdvTrains trackplacer auto-bend if available
    if is_corner and advtrains.trackplacer and advtrains.trackplacer.placetrack then
        local ok = pcall(advtrains.trackplacer.placetrack, pos, "default", player, yaw)
        if ok and advtrains.is_track(core.get_node(pos).name) then
            return true, true
        end
    end

    -- Straight N-S / E-W or 45° diagonal exact node placement
    local node_name = "advtrains:dtrack_st"
    local p2 = 0
    if dx ~= 0 and dz ~= 0 then
        if core.registered_nodes["advtrains:dtrack_st_45"] then
            node_name = "advtrains:dtrack_st_45"
            -- (dx,dz) same sign -> NE/SW (param2 0), opposite sign -> NW/SE (param2 1)
            p2 = ((dx * dz) > 0) and 0 or 1
        end
    elseif dx ~= 0 then
        p2 = 1 -- East-West
    else
        p2 = 0 -- North-South
    end

    if core.registered_nodes[node_name] then
        core.set_node(pos, {name = node_name, param2 = p2})
        if advtrains.ndb and advtrains.ndb.update then advtrains.ndb.update(pos) end
        return true, true
    end
    return false, false
end

local function execute_track_run(p1, p2, player, bridge_mode)
    local pname = player:get_player_name()
    if core.registered_privileges["track_builder"]
       and not core.check_player_privs(player, {track_builder = true})
       and not core.is_creative_enabled(pname) then
        return false, "You need the 'track_builder' privilege to lay AdvTrains tracks."
    end

    local placer_item = resolve_track_placer_item()
    local pts, err = plan_path(p1, p2)
    if not pts then return false, err end
    if #pts > CONFIG.MAX_SPAN_LENGTH then
        return false, string.format("Track span too long (%d blocks; max is %d).", #pts, CONFIG.MAX_SPAN_LENGTH)
    end

    local needed = 0
    for _, pt in ipairs(pts) do
        local pos = {x = pt.x, y = pt.y, z = pt.z}
        if core.is_protected(pos, pname) then
            return false, "Protected area at " .. core.pos_to_string(pos)
        end
        if not is_replaceable_for_track(pos) then
            return false, "Path blocked by " .. core.get_node(pos).name .. " at " .. core.pos_to_string(pos)
        end
        if bridge_mode then
            local below = {x = pos.x, y = pos.y - 1, z = pos.z}
            local bdef = core.registered_nodes[core.get_node(below).name]
            if not (bdef and bdef.walkable) and core.is_protected(below, pname) then
                return false, "Protected area beneath bridge at " .. core.pos_to_string(below)
            end
        end
        if not advtrains.is_track(core.get_node(pos).name) then
            needed = needed + 1
        end
    end

    local creative = core.is_creative_enabled(pname)
    local inv = player:get_inventory()
    if CONFIG.CONSUME_TRACKS_IN_SURVIVAL and not creative and needed > 0 and placer_item then
        local req = ItemStack(placer_item .. " " .. needed)
        if not inv:contains_item("main", req) then
            return false, string.format("Need %d x %s in your inventory.", needed, placer_item)
        end
    end

    local placed = 0
    local corners = {}
    -- Pass 1: Place all slopes and straight/diagonal segments first so corner neighbors exist
    for i, pt in ipairs(pts) do
        local pos = {x = pt.x, y = pt.y, z = pt.z}
        ensure_support_under(pos, bridge_mode, pname)

        local cur_name = core.get_node(pos).name
        local was_track = advtrains.is_track(cur_name)
        if cur_name ~= "air" and not was_track then
            core.remove_node(pos)
        end

        if pt.kind == "slope" then
            core.set_node(pos, {name = pt.node, param2 = pt.param2})
            if advtrains.ndb and advtrains.ndb.update then advtrains.ndb.update(pos) end
            if not was_track then placed = placed + 1 end
        else
            local p_prev = pts[i - 1]
            local p_next = pts[i + 1]
            local d1x = p_prev and (pt.x - p_prev.x) or nil
            local d1z = p_prev and (pt.z - p_prev.z) or nil
            local d2x = p_next and (p_next.x - pt.x) or nil
            local d2z = p_next and (p_next.z - pt.z) or nil
            local is_corner = (d1x ~= nil and d2x ~= nil) and (d1x ~= d2x or d1z ~= d2z)
            local dx = d2x or d1x or 0
            local dz = d2z or d1z or 1
            local yaw = math.atan2(-dx, dz)
            if is_corner then
                corners[#corners + 1] = {pos = pos, dx = dx, dz = dz, yaw = yaw}
            else
                local ok, consumed = place_aligned_flat_track(pos, dx, dz, false, yaw, player)
                if ok and consumed then placed = placed + 1 end
            end
        end
    end

    -- Pass 2: Place corner transitions now that adjacent tracks are in place
    for _, c in ipairs(corners) do
        local ok, consumed = place_aligned_flat_track(c.pos, c.dx, c.dz, true, c.yaw, player)
        if ok and consumed then placed = placed + 1 end
    end

    if CONFIG.CONSUME_TRACKS_IN_SURVIVAL and not creative and placed > 0 and placer_item then
        inv:remove_item("main", ItemStack(placer_item .. " " .. placed))
    end

    C.play_sfx("default_place_node_metal", p2, 0.65, 1.1)
    return true, string.format("Laid %d track node%s%s.",
        placed, placed == 1 and "" or "s", bridge_mode and " (with ballast bridge)" or "")
end

-- ============================================================================
-- LIVE HOLOGRAM PREVIEW LINE (Zero-Lag: Skips completely when no Point A locked)
-- ============================================================================
local preview_acc = 0

local function raycast_target_for_player(player)
    local eye = vector.add(player:get_pos(), {x = 0, y = player:get_properties().eye_height or 1.47, z = 0})
    local dir = player:get_look_dir()
    local dst = vector.add(eye, vector.multiply(dir, CONFIG.PREVIEW_RAY_RANGE))
    local ray = core.raycast(eye, dst, false, false)
    for hit in ray do
        if hit.type == "node" and hit.under then
            if advtrains.is_track(core.get_node(hit.under).name) then
                return vector.new(hit.under.x, hit.under.y, hit.under.z)
            elseif hit.above then
                return vector.new(hit.above.x, hit.above.y, hit.above.z)
            end
        end
    end
    return nil
end

core.register_globalstep(function(dtime)
    if active_anchors <= 0 then return end
    preview_acc = preview_acc + dtime
    if preview_acc < CONFIG.PREVIEW_TICK_SEC then return end
    preview_acc = 0

    for pname, st in pairs(player_state) do
        if st.start_pos then
            local player = core.get_player_by_name(pname)
            if player and player:get_wielded_item():get_name() == CONFIG.ITEM_NAME then
                -- Gold pulsing beacon at Point A
                core.add_particle({
                    pos = {x = st.start_pos.x, y = st.start_pos.y + 0.15, z = st.start_pos.z},
                    velocity = {x = 0, y = 0.35, z = 0},
                    expirationtime = CONFIG.PREVIEW_TICK_SEC * 1.8,
                    size = 4.0,
                    glow = 14,
                    playername = pname,
                    texture = "kinetica_rails_preview_pin.png",
                })
                local aim = raycast_target_for_player(player)
                if aim then
                    local pts = plan_path(st.start_pos, aim)
                    if pts and #pts <= CONFIG.MAX_SPAN_LENGTH then
                        for _, pt in ipairs(pts) do
                            local p = {x = pt.x, y = pt.y, z = pt.z}
                            local ok = is_replaceable_for_track(p) and not core.is_protected(p, pname)
                            core.add_particle({
                                pos = {x = pt.x, y = pt.y - 0.15, z = pt.z},
                                expirationtime = CONFIG.PREVIEW_TICK_SEC * 1.6,
                                size = 3.2,
                                glow = 12,
                                playername = pname,
                                texture = ok and "kinetica_rails_preview_ok.png" or "kinetica_rails_preview_bad.png",
                            })
                        end
                    else
                        -- Invalid slope / too far: show red marker at aim point
                        core.add_particle({
                            pos = {x = aim.x, y = aim.y + 0.1, z = aim.z},
                            expirationtime = CONFIG.PREVIEW_TICK_SEC * 1.6,
                            size = 4.2,
                            glow = 14,
                            playername = pname,
                            texture = "kinetica_rails_preview_bad.png",
                        })
                    end
                end
            end
        end
    end
end)

-- ============================================================================
-- REGISTER SMART TRACK LAYER TOOL & RECIPE
-- ============================================================================
core.register_tool(CONFIG.ITEM_NAME, {
    description = "Smart Track Layer\nRight-Click Point A (live preview line), then Right-Click Point B to lay tracks\nSneak + Right-Click: Cancel anchor / Toggle Bridge Ballast mode",
    inventory_image = "kinetica_rails_track_layer.png",
    wield_image     = "kinetica_rails_track_layer.png",
    stack_max       = 1,

    on_place = function(itemstack, placer, pointed_thing)
        if not placer or not placer:is_player() then return itemstack end
        local pname = placer:get_player_name()
        local st = get_pstate(pname)
        local ctrl = placer:get_player_control()

        if ctrl and ctrl.sneak then
            if st.start_pos then
                set_start_pos(st, nil)
                core.chat_send_player(pname, "[Kinetica Rails] Track Layer: Point A cancelled.")
            else
                st.bridge_mode = not st.bridge_mode
                core.chat_send_player(pname, "[Kinetica Rails] Track Layer Bridge Ballast Mode: "
                    .. (st.bridge_mode and "ON (auto-supports airborne spans)" or "OFF"))
            end
            return itemstack
        end

        if not pointed_thing or pointed_thing.type ~= "node" then return itemstack end
        local under = pointed_thing.under
        local target_pos
        if advtrains.is_track(core.get_node(under).name) then
            target_pos = vector.new(under.x, under.y, under.z)
        else
            target_pos = vector.new(pointed_thing.above.x, pointed_thing.above.y, pointed_thing.above.z)
        end

        if not st.start_pos then
            set_start_pos(st, target_pos)
            C.play_sfx("default_place_node_hard", target_pos, 0.45, 1.25)
            core.chat_send_player(pname, "[Kinetica Rails] Point A locked at "
                .. core.pos_to_string(target_pos) .. " — aim to preview, then Right-Click Point B.")
        else
            local ok, msg = execute_track_run(st.start_pos, target_pos, placer, st.bridge_mode)
            set_start_pos(st, nil)
            core.chat_send_player(pname, (ok and "[Kinetica Rails] " or "[Kinetica Rails] Error: ") .. msg)
        end
        return itemstack
    end,

    on_secondary_use = function(itemstack, user)
        if not user or not user:is_player() then return itemstack end
        local pname = user:get_player_name()
        local st = get_pstate(pname)
        if user:get_player_control().sneak then
            if st.start_pos then
                set_start_pos(st, nil)
                core.chat_send_player(pname, "[Kinetica Rails] Track Layer: Point A cancelled.")
            else
                st.bridge_mode = not st.bridge_mode
                core.chat_send_player(pname, "[Kinetica Rails] Track Layer Bridge Ballast Mode: "
                    .. (st.bridge_mode and "ON (auto-supports airborne spans)" or "OFF"))
            end
        end
        return itemstack
    end,
})

local mat = C.get_craft_items()
core.register_craft({
    output = CONFIG.ITEM_NAME,
    recipe = {
        {mat.iron,  mat.brass, ""},
        {"",        mat.alloy, mat.iron},
        {mat.wood,  "",        ""},
    },
})
