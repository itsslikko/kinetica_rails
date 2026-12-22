-- kinetica_rails/bogie.lua
-- Low-Profile Create-Style Train Bogies (5 Variants), Wrench Variant Cycling,
-- True 3D Mesh / Glass / Pane / Sliding Door Rendering, Glowing Lamps + Moving
-- Train Lights, Kinetica Sliding Door AdvTrains + Manual Integration, Cabin Walk
-- Mode, 24-Seat Multi-Cushion Raycast Seating, Live 3D Coupler Drawbars, and
-- Dual-Bogie Articulation.

-- ============================================================================
-- TOP CONFIGURATION SECTION (Reads Luanti settingtypes.txt with clean defaults)
-- ============================================================================
local CONFIG = {
    TRAIN_MAX_SPEED            = 15,    -- Max speed in AdvTrains units (blocks/sec)
    MAX_SEATS_PER_CARRIAGE     = 24,    -- Supports up to 24 Luxury Cushions per carriage
    CHILD_WATCHDOG_SEC         = 0.60,  -- Orphan visual cleanup interval
    BOGIE_Y_VISUAL_OFFSET      = 0.0,   -- Fallback vertical offset if auto-lower is off
    ANIM_STEP_SEC              = 0.05,  -- 20 Hz wheel spin, rods, doors, walk & drawbar
    ALLOW_WALK_WHILE_MOVING    = core.settings:get_bool("kinetica_rails_walk_while_moving", true),
    CABIN_WALK_SPEED           = tonumber(core.settings:get("kinetica_rails_walk_speed")) or 3.2,
    ENABLE_FLOOR_COLLISION     = core.settings:get_bool("kinetica_rails_enable_floor_collision", true),
    FLOOR_COLLIDER_MAX_TILE    = 3,     -- Max slab size (blocks) for grouped floor colliders
    FLOOR_COLLIDER_MOVE_TICK   = 0.12,  -- Floor collider sync interval while train is moving
    ENABLE_CAMERA_MODES        = core.settings:get_bool("kinetica_rails_enable_camera_modes", true),
    SEAT_BODY_Y_OFFSET         = -0.25, -- Fine-tunes seated player hip height on top of cushion
    SEAT_EYE_ABOVE_CUSHION     = 0.95,  -- Seated 1st-person eye height above seat_ly (blocks)
    SEAT_CLICK_RAY_DIST        = 6.5,   -- Max click distance for cushion/controls raycast
    CAM_OUTSIDE_ROOF_CLEARANCE = 2.5,   -- Outside Overview Cam clearance above carriage roof (blocks)
    CAM_OUTSIDE_BACK_EXTRA     = 4.0,   -- Outside Overview Cam pullback behind carriage rear (blocks)
    ENABLE_TRAIN_LIGHTS        = core.settings:get_bool("kinetica_rails_enable_train_lights", true),
    TRAIN_LIGHT_TICK_SEC       = 0.25,  -- Throttled world light update interval (smooth FPS)
    TRAIN_LIGHT_LEVEL          = 13,    -- Light level emitted by invisible moving train light node
    TRAIN_LIGHT_TTL_SEC        = 2.0,   -- Auto-cleanup timer so train lights never get stuck
    ENABLE_DRAWBAR             = core.settings:get_bool("kinetica_rails_enable_drawbar", true),
    ENABLE_BRAKE_SPARKS        = core.settings:get_bool("kinetica_rails_enable_brake_sparks", true),
    ENABLE_LOCO_STEAM          = false, -- Steam puffs when accelerating (off by default)
    ENABLE_STEAM_RODS          = core.settings:get_bool("kinetica_rails_enable_steam_rods", true),
    ALLOW_WRENCH_VARIANT_CYCLE = true,  -- Right-click placed bogie with Wrench to cycle variants
    DOOR_SLIDE_TRAVEL          = 0.84,  -- Matches Kinetica sliding_doors.lua slide distance
    DOOR_SLIDE_SPEED           = 4.2,   -- Smooth door slide speed (fraction/sec)
    WAGON_SPANS                = {1.5, 2.5, 3.5, 5.5, 7.5}, -- Half-lengths (3..15 block carriages)
}

local C   = kinetica_rails.compat
local API = kinetica_rails.api

local NODE_BOGIE_BASE    = "kinetica_rails:train_bogie"
local NODE_TRAIN_LIGHT   = "kinetica_rails:train_light"
local ENT_SEAT_MOUNT     = "kinetica_rails:seat_mount"
local ENT_FLOOR_COLLIDER = "kinetica_rails:floor_collider"
local ENT_BOGIE_PIVOT    = "kinetica_rails:bogie_pivot"
local ENT_BOGIE_PART     = "kinetica_rails:bogie_part_visual"
local ENT_MERGED_VIS     = "kinetica_rails:carriage_merged_visual"
local ENT_CHILD_VIS      = "kinetica_rails:carriage_block_visual"

-- ============================================================================
-- INVISIBLE SELF-CLEANING MOVING TRAIN LIGHT NODE
-- ============================================================================
core.register_node(NODE_TRAIN_LIGHT, {
    description         = "Train Moving Light (Internal)",
    drawtype            = "airlike",
    paramtype           = "light",
    sunlight_propagates = true,
    walkable            = false,
    pointable           = false,
    diggable            = false,
    buildable_to        = true,
    floodable           = true,
    is_ground_content   = false,
    light_source        = CONFIG.TRAIN_LIGHT_LEVEL,
    drop                = "",
    groups              = {
        not_in_creative_inventory = 1,
        not_blocking_trains       = 1,
    },
    on_timer = function(pos)
        if core.get_node(pos).name == NODE_TRAIN_LIGHT then
            core.remove_node(pos)
        end
        return false
    end,
})

-- ============================================================================
-- BOGIE VARIANT REGISTRY (1 Craftable + 4 Creative-Searchable / Wrench-Cycled)
-- ============================================================================
local VARIANT_ORDER = {
    "standard",
    "single_large",
    "steam_triple",
    "heavy_freight",
    "mini",
}

local VARIANT_DEFS = {
    standard = {
        node         = "kinetica_rails:train_bogie",
        label        = "Standard Bogie (2-Axle)",
        desc         = "Train Bogie (Standard)\nPlace on a straight AdvTrains track | Right-Click with Wrench to cycle styles",
        craftable    = true,
        wheel_r      = 0.42,
        wheel_y      = 0.6,
        wheel_zs     = {-5.6, 5.6},
        bolster_top  = 0.50,
        min_span     = 1.5,
        sel_box      = {-0.64, -1.36, -0.90, 0.64, -0.44, 0.90},
        col_box      = {-0.46, -0.50, -0.46, 0.46, -0.44, 0.46},
        chassis_mesh = "kinetica_rails_chassis_standard.obj",
        wheel_mesh   = "kinetica_rails_wheelset_standard.obj",
        node_mesh    = "kinetica_rails_bogie_standard.obj",
        inv_img      = "kinetica_rails_bogie_standard_inv.png",
    },
    single_large = {
        node         = "kinetica_rails:train_bogie_single_large",
        label        = "Single Large Bogie (Express 1-Axle)",
        desc         = "Train Bogie (Single Large)\nCreative variant — or Right-Click any bogie with a Wrench to switch",
        craftable    = false,
        wheel_r      = 0.62,
        wheel_y      = 2.6,
        wheel_zs     = {0.0},
        bolster_top  = 0.50,
        min_span     = 1.5,
        sel_box      = {-0.64, -1.36, -0.80, 0.64, -0.18, 0.80},
        col_box      = {-0.46, -0.50, -0.46, 0.46, -0.18, 0.46},
        chassis_mesh = "kinetica_rails_chassis_single_large.obj",
        wheel_mesh   = "kinetica_rails_wheelset_single_large.obj",
        node_mesh    = "kinetica_rails_bogie_single_large.obj",
        inv_img      = "kinetica_rails_bogie_single_large_inv.png",
    },
    steam_triple = {
        node         = "kinetica_rails:train_bogie_steam_triple",
        label        = "Steam Locomotive Bogie (3-Axle + Rods)",
        desc         = "Train Bogie (Steam Triple)\nAnimated side coupling rods & pistons | Creative or Wrench-cycle",
        craftable    = false,
        wheel_r      = 0.50,
        wheel_y      = 1.4,
        wheel_zs     = {-10.6, 0.0, 10.6},
        has_rods     = true,
        crank_r      = 1.9,
        piston_z     = 11.7,
        bolster_top  = 0.50,
        min_span     = 2.5,
        sel_box      = {-0.72, -1.36, -1.58, 0.72, -0.30, 1.88},
        col_box      = {-0.46, -0.50, -0.50, 0.46, -0.30, 0.50},
        chassis_mesh = "kinetica_rails_chassis_steam_triple.obj",
        wheel_mesh   = "kinetica_rails_wheelset_steam_triple.obj",
        node_mesh    = "kinetica_rails_bogie_steam_triple.obj",
        inv_img      = "kinetica_rails_bogie_steam_triple_inv.png",
    },
    heavy_freight = {
        node         = "kinetica_rails:train_bogie_heavy_freight",
        label        = "Heavy Freight Bogie (4-Axle)",
        desc         = "Train Bogie (Heavy Freight)\n4-axle cargo truck | Creative or Wrench-cycle",
        craftable    = false,
        wheel_r      = 0.34,
        wheel_y      = -0.2,
        wheel_zs     = {-11.4, -3.8, 3.8, 11.4},
        bolster_top  = 0.50,
        min_span     = 2.5,
        sel_box      = {-0.64, -1.36, -1.56, 0.64, -0.48, 1.56},
        col_box      = {-0.46, -0.50, -0.62, 0.46, -0.48, 0.62},
        chassis_mesh = "kinetica_rails_chassis_heavy_freight.obj",
        wheel_mesh   = "kinetica_rails_wheelset_heavy_freight.obj",
        node_mesh    = "kinetica_rails_bogie_heavy_freight.obj",
        inv_img      = "kinetica_rails_bogie_heavy_freight_inv.png",
    },
    mini = {
        node         = "kinetica_rails:train_bogie_mini",
        label        = "Mini Tram Bogie (Compact 2-Axle)",
        desc         = "Train Bogie (Mini)\nCompact low-slung tram/mine bogie | Creative or Wrench-cycle",
        craftable    = false,
        wheel_r      = 0.28,
        wheel_y      = -0.8,
        wheel_zs     = {-3.6, 3.6},
        bolster_top  = 0.50,
        min_span     = 1.5,
        sel_box      = {-0.62, -1.36, -0.64, 0.62, -0.50, 0.64},
        col_box      = {-0.40, -0.50, -0.40, 0.40, -0.50, 0.40},
        chassis_mesh = "kinetica_rails_chassis_mini.obj",
        wheel_mesh   = "kinetica_rails_wheelset_mini.obj",
        node_mesh    = "kinetica_rails_bogie_mini.obj",
        inv_img      = "kinetica_rails_bogie_mini_inv.png",
    },
}

local NODE_TO_VARIANT = {}
for vid, vdef in pairs(VARIANT_DEFS) do
    NODE_TO_VARIANT[vdef.node] = vid
end

function kinetica_rails.is_train_bogie(name)
    if not name or name == "" then return false end
    return NODE_TO_VARIANT[name] ~= nil or core.get_item_group(name, "kinetica_train_bogie") > 0
end

function kinetica_rails.get_bogie_variant(name)
    return NODE_TO_VARIANT[name or ""] or "standard"
end

function kinetica_rails.get_bogie_nodename(variant_id)
    local vdef = VARIANT_DEFS[variant_id or "standard"] or VARIANT_DEFS.standard
    return vdef.node
end

function kinetica_rails.get_bogie_min_span(variant_id)
    local vdef = VARIANT_DEFS[variant_id or "standard"] or VARIANT_DEFS.standard
    return vdef.min_span or 1.5
end

function kinetica_rails.get_bogie_bolster_top(variant_id)
    local vdef = VARIANT_DEFS[variant_id or "standard"] or VARIANT_DEFS.standard
    return vdef.bolster_top or 0.50
end

function kinetica_rails.is_kinetica_wagon_type(wtype)
    return type(wtype) == "string" and string.sub(wtype, 1, 20) == "kinetica_rails:bogie"
end

function kinetica_rails.choose_wagon_span(half_len, variant_id)
    local min_sp = kinetica_rails.get_bogie_min_span(variant_id)
    local h = math.max(min_sp, half_len or 1.5)
    for _, sp in ipairs(CONFIG.WAGON_SPANS) do
        if h <= sp + 0.1 then
            return sp
        end
    end
    return CONFIG.WAGON_SPANS[#CONFIG.WAGON_SPANS]
end

function kinetica_rails.get_wagon_sysname(is_loco, span)
    local tag = string.gsub(string.format("%.1f", span), "%.", "_")
    return "kinetica_rails:bogie_" .. (is_loco and "loco_" or "car_") .. tag
end

local function is_wrench_item(itemstack)
    if not itemstack or itemstack:is_empty() then return false end
    local name = itemstack:get_name()
    if name == "kinetica:wrench" then return true end
    if core.get_item_group(name, "wrench") > 0 then return true end
    return string.find(name, "wrench", 1, true) ~= nil
end

local function norm_zero(v)
    return (math.abs(v or 0) < 1e-4) and 0 or v
end

local function fmt_key(x, y, z)
    return string.format("%.1f,%.1f,%.1f", norm_zero(x), norm_zero(y), norm_zero(z))
end

local function grid_key(ix, iy, iz)
    return ix .. "," .. iy .. "," .. iz
end

local function extract_node_tiles(tiles)
    if type(tiles) ~= "table" then return {"blank.png"} end
    local out = {}
    for i, t in ipairs(tiles) do
        if type(t) == "string" then
            out[i] = t
        elseif type(t) == "table" and type(t.name) == "string" then
            out[i] = t.name
        else
            out[i] = "blank.png"
        end
    end
    return (#out > 0) and out or {"blank.png"}
end

local function expand_6_tiles(tiles)
    local t = extract_node_tiles(tiles)
    local n = #t
    if n == 1 then return {t[1], t[1], t[1], t[1], t[1], t[1]}
    elseif n == 2 then return {t[1], t[2], t[2], t[2], t[2], t[2]}
    elseif n == 3 then return {t[1], t[2], t[3], t[3], t[3], t[3]}
    elseif n < 6 then
        local last = t[n]
        return {t[1], t[2] or last, t[3] or last, t[4] or last, t[5] or last, t[6] or last}
    end
    return {t[1], t[2], t[3], t[4], t[5], t[6]}
end

local function set_player_pose(player, pname, pose, attached)
    local is_att = (attached ~= nil) and (attached == true) or (pose == "sit")
    if mcl_player and mcl_player.player_set_animation then
        mcl_player.player_attached[pname] = is_att
        mcl_player.player_set_animation(player, pose, 30)
    elseif player_api and player_api.set_animation then
        player_api.player_attached[pname] = is_att
        player_api.set_animation(player, pose, 30)
    end
end

-- ============================================================================
-- DIRECT RIGID WAGON SEATING + ZERO-JITTER NATIVE TRAIN CAMERA (Option 2)
-- • Character body attaches DIRECTLY to wle.object at exact cushion coords
--   so the player and carriage share one parent: 0 relative jitter, 0 extra
--   entity overhead, and 100% free 360-degree mouse look on curves.
-- • Cab View adds m.seat_ly into pure-vertical eye_offset ({0, dy, 0}) set
--   ONCE on mount so the camera sits cleanly at cushion height inside the cab.
-- • Outside Overview Cam uses a static pullback ({0, roof_dy, -back}) set ONCE
--   on toggle so Luanti natively orbits 360 degrees around the train at full FPS.
-- ============================================================================
local player_mounts  = {} -- [pname] = { wagon_id, seat_lx, seat_ly, seat_lz, y_off, roof_y, span, cam_mode, prev_aux1 }
local active_walkers = {} -- [pname] = { wagon_id, x, y, z, pose }

local CAMERA_MODES = {
    { id = "cab",     name = "Cab View (Inside)" },
    { id = "outside", name = "Outside Overview Cam" },
}

local function local_to_wagon_world(wpos, yaw, lx, ly, lz)
    local cy, sy = math.cos(yaw), math.sin(yaw)
    return {
        x = wpos.x + lx * cy - lz * sy,
        y = wpos.y + ly,
        z = wpos.z + lx * sy + lz * cy,
    }
end

local function world_vec_to_wagon_local(dx, dy, dz, yaw)
    local cy, sy = math.cos(yaw), math.sin(yaw)
    return {
        x =  dx * cy + dz * sy,
        y =  dy,
        z = -dx * sy + dz * cy,
    }
end

local function compute_carriage_roof_y(kd, y_off)
    local max_y = 2.5
    if kd and kd.blocks then
        for _, b in ipairs(kd.blocks) do
            if b.rel and b.rel.y and b.rel.y > max_y then
                max_y = b.rel.y
            end
        end
    end
    return max_y + 0.5 + (y_off or 0)
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- Applies native client-side eye_offset ONCE on mount or camera mode switch (0 server chasing!)
local function update_player_eye_offsets(player, pname, m)
    if not player or not m then return end

    local props   = player:get_properties()
    local base_eh = (props and props.eye_height) or 1.47
    local cm      = CAMERA_MODES[m.cam_mode or 1] or CAMERA_MODES[1]
    local wk      = active_walkers[pname]
    local seat_ly = m.seat_ly or 1.0

    if wk and wk.wagon_id == m.wagon_id then
        -- Cabin Walk Mode: lift camera from wagon origin up to standing cabin floor height
        local walk_dy = seat_ly * 10
        player:set_eye_offset(
            {x = 0, y = walk_dy, z = 0},
            {x = 0, y = walk_dy, z = 0},
            {x = 0, y = walk_dy, z = 0}
        )
        return
    end

    if cm.id == "outside" then
        -- Smooth native 360-degree client orbit above & behind the carriage roof
        local target_y = (m.roof_y or 3.5) + (CONFIG.CAM_OUTSIDE_ROOF_CLEARANCE or 2.5)
        local fp_y     = (target_y - base_eh) * 10
        local fp_back  = ((m.span or 2.5) + (CONFIG.CAM_OUTSIDE_BACK_EXTRA or 4.0)) * 10
        local fp       = {x = 0, y = fp_y, z = -fp_back}
        local tp       = {x = 0, y = clamp(seat_ly * 10 + 15, 10, 45), z = -5}
        player:set_eye_offset(fp, tp, tp)
        return
    end

    -- Cab View (Inside): pure vertical offset lifted by seat_ly to sit cleanly at cushion height
    local seat_dy = (seat_ly + (CONFIG.SEAT_EYE_ABOVE_CUSHION or 0.95) - base_eh) * 10
    local tp_y    = clamp(seat_dy, -10, 40)
    player:set_eye_offset(
        {x = 0, y = seat_dy, z = 0},
        {x = 0, y = tp_y,    z = 0},
        {x = 0, y = tp_y,    z = 0}
    )
end

local function apply_camera_mode(player, pname, mode_idx)
    local m = player_mounts[pname]
    if not m or not player then return end
    local idx = ((mode_idx - 1) % #CAMERA_MODES) + 1
    m.cam_mode = idx
    update_player_eye_offsets(player, pname, m)
    return (CAMERA_MODES[idx] or CAMERA_MODES[1]).name
end

local function cycle_player_camera(player, pname)
    local m = player_mounts[pname]
    if not m or not player then return false end
    local next_idx = ((m.cam_mode or 1) % #CAMERA_MODES) + 1
    local cname = apply_camera_mode(player, pname, next_idx)
    core.chat_send_player(pname, "[Kinetica Rails] Camera: " .. cname .. " (Aux1: toggle | C: 1st/3rd person)")
    return true
end

core.register_chatcommand("kr_cam", {
    description = "Toggle Train Camera Mode (Cab View / Outside Overview Cam) while seated",
    func = function(name)
        local p = core.get_player_by_name(name)
        if not p or not player_mounts[name] then
            return false, "[Kinetica Rails] Sit on a train cushion first to switch Train Camera modes."
        end
        if active_walkers[name] then
            return false, "[Kinetica Rails] Sit down on a cushion first before switching Train Camera modes."
        end
        cycle_player_camera(p, name)
        return true
    end,
})

local function remove_player_mount(pname, player)
    local p = player or core.get_player_by_name(pname)
    if p then
        p:set_detach()
        p:set_eye_offset({x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0})
        set_player_pose(p, pname, "stand", false)
    else
        if mcl_player and mcl_player.player_attached then
            mcl_player.player_attached[pname] = false
        elseif player_api and player_api.player_attached then
            player_api.player_attached[pname] = false
        end
    end
    player_mounts[pname] = nil
end

local function attach_player_via_mount(wle, player, pname, lx, ly, lz, eye_fp, eye_tp, pose, cam_mode)
    local wpos = wle.object:get_pos()
    if not wpos then return false end
    local data   = wle.id and advtrains.wagons[wle.id]
    local kd     = data and data.kinetica_data
    local y_off  = (kd and kd.y_shift ~= nil) and kd.y_shift or CONFIG.BOGIE_Y_VISUAL_OFFSET
    local roof_y = compute_carriage_roof_y(kd, y_off)
    local yaw    = wle.object:get_yaw() or wle.old_yaw or 0
    local wp     = local_to_wagon_world(wpos, yaw, lx, ly, lz)

    local prev_m = player_mounts[pname]
    local cm_idx = (pose == "sit") and (cam_mode or (prev_m and prev_m.cam_mode) or 1) or 1

    local m = {
        wagon_id  = wle.id,
        seat_lx   = lx,
        seat_ly   = ly,
        seat_lz   = lz,
        y_off     = y_off,
        roof_y    = roof_y,
        span      = wle.wagon_span or 2.5,
        cam_mode  = cm_idx,
        prev_aux1 = true, -- prevent immediate re-trigger on the click frame
    }
    player_mounts[pname] = m

    -- Attach DIRECTLY to the AdvTrains wagon at exact local coordinates (ZERO drift, ZERO jitter!)
    player:set_detach()
    player:set_pos(wp)
    player:set_attach(wle.object, "", {
        x = lx * 10,
        y = ly * 10,
        z = lz * 10,
    }, {x = 0, y = 0, z = 0}, true)

    set_player_pose(player, pname, pose, true)
    update_player_eye_offsets(player, pname, m)
    return true
end

local function update_wagon_mounts(self, dtime, data, train)
    if not CONFIG.ENABLE_CAMERA_MODES then return end
    for pname, m in pairs(player_mounts) do
        if m.wagon_id == self.id then
            local p = core.get_player_by_name(pname)
            if p then
                local pc = p:get_player_control()
                local aux_only = (pc.aux1 == true) and (not pc.sneak)
                if aux_only and not m.prev_aux1 and not active_walkers[pname] then
                    cycle_player_camera(p, pname)
                end
                m.prev_aux1 = (pc.aux1 == true)
            else
                player_mounts[pname] = nil
            end
        end
    end
end

-- ============================================================================
-- LOCAL-SPACE CUSHION & CONTROLS RAYCAST (Makes ALL 24 Cushions Clickable!)
-- ============================================================================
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

local function get_player_camera_eye(wle, player)
    local pname   = player:get_player_name()
    local props   = player:get_properties()
    local base_eh = (props and props.eye_height) or 1.47
    local m       = player_mounts[pname]
    local wpos    = wle.object and wle.object:get_pos()

    if m and m.wagon_id == wle.id and wpos then
        local wk = active_walkers[pname]
        if wk and wk.wagon_id == wle.id then
            return {x = wpos.x, y = wpos.y + (m.seat_ly or 1.0) + base_eh, z = wpos.z}
        end
        return {x = wpos.x, y = wpos.y + (m.seat_ly or 1.0) + (CONFIG.SEAT_EYE_ABOVE_CUSHION or 0.95), z = wpos.z}
    end

    local ppos = player:get_pos()
    if not ppos then return nil end
    return {x = ppos.x, y = ppos.y + base_eh, z = ppos.z}
end

local function find_raycasted_seat_index(wle, player)
    local data = wle.id and advtrains.wagons[wle.id]
    local kd   = data and data.kinetica_data
    local wpos = wle.object and wle.object:get_pos()
    if not kd or not wpos then return nil, nil end

    local eye = get_player_camera_eye(wle, player)
    local dir = player:get_look_dir()
    if not eye or not dir then return nil, nil end

    local yaw   = wle.object:get_yaw() or wle.old_yaw or 0
    local y_off = (kd.y_shift ~= nil) and kd.y_shift or CONFIG.BOGIE_Y_VISUAL_OFFSET
    local lo    = world_vec_to_wagon_local(eye.x - wpos.x, eye.y - wpos.y, eye.z - wpos.z, yaw)
    local ld    = world_vec_to_wagon_local(dir.x, dir.y, dir.z, yaw)
    local max_d = CONFIG.SEAT_CLICK_RAY_DIST or 6.5

    local best_idx, best_loc, best_t = nil, nil, max_d

    if kd.seats then
        for idx, s in ipairs(kd.seats) do
            if idx <= CONFIG.MAX_SEATS_PER_CARRIAGE and s.rel then
                local rx, ry, rz = s.rel.x, s.rel.y + y_off, s.rel.z
                local t = ray_aabb_hit(
                    lo, ld,
                    {x = rx - 0.55, y = ry - 0.55, z = rz - 0.55},
                    {x = rx + 0.55, y = ry + 0.35, z = rz + 0.55},
                    best_t
                )
                if t and t < best_t then
                    best_t   = t
                    best_idx = idx
                    best_loc = {x = s.rel.x, y = s.rel.y, z = s.rel.z}
                end
            end
        end
    end

    if kd.is_loco and kd.blocks then
        for _, b in ipairs(kd.blocks) do
            if b.rel and kinetica_rails.is_train_controls(b.name) then
                local rx, ry, rz = b.rel.x, b.rel.y + y_off, b.rel.z
                local t = ray_aabb_hit(
                    lo, ld,
                    {x = rx - 0.50, y = ry - 0.50, z = rz - 0.50},
                    {x = rx + 0.50, y = ry + 0.55, z = rz + 0.50},
                    best_t
                )
                if t and t < best_t then
                    best_t   = t
                    best_idx = 1
                    best_loc = {x = b.rel.x, y = b.rel.y, z = b.rel.z}
                end
            end
        end
    end

    return best_idx, best_loc
end

-- Lightweight self-cleaning stub for legacy seat_mount entities
core.register_entity(ENT_SEAT_MOUNT, {
    initial_properties = {
        physical = false, collide_with_objects = false, pointable = false,
        visual = "cube", visual_size = {x = 0.01, y = 0.01, z = 0.01},
        is_visible = false, static_save = false,
    },
    on_activate = function(self) self.object:remove() end,
})

-- ============================================================================
-- MOVING TRAIN LIGHTS (Throttled Invisible Light Nodes for Illuminated Cabins)
-- ============================================================================
local LIGHT_NEIGHBOR_OFFSETS = {
    {x =  0, y =  0, z =  0},
    {x =  0, y =  1, z =  0},
    {x =  0, y = -1, z =  0},
    {x =  1, y =  0, z =  0},
    {x = -1, y =  0, z =  0},
    {x =  0, y =  0, z =  1},
    {x =  0, y =  0, z = -1},
}

local function clear_wagon_lights(self)
    if self._kr_light_nodes then
        for _, p in pairs(self._kr_light_nodes) do
            if p and core.get_node(p).name == NODE_TRAIN_LIGHT then
                core.remove_node(p)
            end
        end
    end
    self._kr_light_nodes = {}
    self._kr_light_acc   = 0
end

local function find_open_light_cell(center_pos)
    for _, o in ipairs(LIGHT_NEIGHBOR_OFFSETS) do
        local p = {x = center_pos.x + o.x, y = center_pos.y + o.y, z = center_pos.z + o.z}
        local nn = core.get_node(p).name
        if nn == "air" or nn == NODE_TRAIN_LIGHT then
            return p
        end
    end
    return nil
end

local function ensure_light_anchors(kd)
    if not kd then return nil end
    if kd.light_anchors ~= nil then return kd.light_anchors end
    -- Lazy-compute for trains assembled before v0.8.8
    local lights = {}
    for _, b in ipairs(kd.blocks or {}) do
        local def = core.registered_nodes[b.name]
        if def and (def.light_source or 0) > 0 and b.rel then
            lights[#lights + 1] = {
                x = norm_zero(b.rel.x),
                y = norm_zero(b.rel.y),
                z = norm_zero(b.rel.z),
                level = def.light_source,
            }
        end
    end
    local anchors = {}
    if #lights > 0 then
        local best_c, best_d = lights[1], 1e9
        local front_m = lights[1]
        for _, l in ipairs(lights) do
            local d = l.x * l.x + (l.y - 1.5) * (l.y - 1.5) + l.z * l.z
            if d < best_d then best_d = d; best_c = l end
            if l.z > front_m.z then front_m = l end
        end
        anchors[1] = {x = best_c.x, y = best_c.y, z = best_c.z, level = best_c.level}
        if front_m.z > best_c.z + 1.5 then
            anchors[2] = {x = front_m.x, y = front_m.y, z = front_m.z + 0.8, level = front_m.level}
        end
    end
    kd.light_anchors = anchors
    return anchors
end

local function update_wagon_lights(self, dtime, data, train)
    if not CONFIG.ENABLE_TRAIN_LIGHTS then return end
    local kd = data and data.kinetica_data
    local anchors = kd and kd.light_anchors
    if not anchors or #anchors == 0 then return end

    self._kr_light_acc = (self._kr_light_acc or 0) + (dtime or 0)
    if self._kr_light_acc < (CONFIG.TRAIN_LIGHT_TICK_SEC or 0.25) then return end
    self._kr_light_acc = 0

    local wpos = self.object:get_pos()
    if not wpos then return end
    local yaw   = self.object:get_yaw() or self.old_yaw or 0
    local y_off = (kd.y_shift ~= nil) and kd.y_shift or CONFIG.BOGIE_Y_VISUAL_OFFSET
    self._kr_light_nodes = self._kr_light_nodes or {}

    for idx, a in ipairs(anchors) do
        local wp   = local_to_wagon_world(wpos, yaw, a.x, a.y + y_off, a.z)
        local rpos = vector.round(wp)
        local cell = find_open_light_cell(rpos)
        local prev = self._kr_light_nodes[idx]

        if cell then
            local changed = (not prev) or (prev.x ~= cell.x or prev.y ~= cell.y or prev.z ~= cell.z)
            if changed then
                if prev and core.get_node(prev).name == NODE_TRAIN_LIGHT then
                    core.remove_node(prev)
                end
                if core.get_node(cell).name == "air" then
                    core.set_node(cell, {name = NODE_TRAIN_LIGHT})
                end
                core.get_node_timer(cell):start(CONFIG.TRAIN_LIGHT_TTL_SEC or 2.0)
                self._kr_light_nodes[idx] = cell
            else
                -- Refresh TTL so parked illuminated trains stay lit
                if core.get_node(cell).name == "air" then
                    core.set_node(cell, {name = NODE_TRAIN_LIGHT})
                end
                core.get_node_timer(cell):start(CONFIG.TRAIN_LIGHT_TTL_SEC or 2.0)
            end
        elseif prev then
            if core.get_node(prev).name == NODE_TRAIN_LIGHT then
                core.remove_node(prev)
            end
            self._kr_light_nodes[idx] = nil
        end
    end
end

-- ============================================================================
-- GROUPED PHYSICAL FLOOR COLLIDERS (physical = true + collide_with_objects = true)
-- ============================================================================
local function compute_floor_cbox(sx, sz, yaw)
    local ac = math.abs(math.cos(yaw or 0))
    local as = math.abs(math.sin(yaw or 0))
    local hx, hz
    if ac >= 0.85 then
        hx, hz = sx * 0.5, sz * 0.5
    elseif as >= 0.85 then
        hx, hz = sz * 0.5, sx * 0.5
    else
        local rx = (sx * ac + sz * as) * 0.42
        local rz = (sx * as + sz * ac) * 0.42
        hx = math.max(0.45, math.min(math.max(sx, sz) * 0.5, rx))
        hz = math.max(0.45, math.min(math.max(sx, sz) * 0.5, rz))
    end
    return {-hx, -0.5, -hz, hx, 0.5, hz}
end

local function build_grouped_floor_slabs(blocks, solid_grid, z_half)
    local by_y = {}
    for _, b in ipairs(blocks) do
        local ix = math.floor(b.rel.x + 0.5)
        local iy = math.floor(b.rel.y + 0.5)
        local iz = math.floor(b.rel.z + z_half + 0.5)
        local gk = grid_key(ix, iy, iz)
        if solid_grid[gk] and not solid_grid[grid_key(ix, iy + 1, iz)] then
            by_y[iy] = by_y[iy] or {}
            by_y[iy][ix .. "," .. iz] = {x = ix, z = iz}
        end
    end

    local max_t = math.max(1, CONFIG.FLOOR_COLLIDER_MAX_TILE or 3)
    local slabs = {}
    for iy, cell_map in pairs(by_y) do
        local coords = {}
        for _, c in pairs(cell_map) do coords[#coords + 1] = c end
        table.sort(coords, function(a, b)
            return (a.z < b.z) or (a.z == b.z and a.x < b.x)
        end)
        local used = {}
        for _, c in ipairs(coords) do
            local k0 = c.x .. "," .. c.z
            if not used[k0] then
                local w = 1
                while w < max_t do
                    local nk = (c.x + w) .. "," .. c.z
                    if cell_map[nk] and not used[nk] then w = w + 1 else break end
                end
                local d = 1
                while d < max_t do
                    local row_ok = true
                    for dx = 0, w - 1 do
                        local nk = (c.x + dx) .. "," .. (c.z + d)
                        if not cell_map[nk] or used[nk] then row_ok = false; break end
                    end
                    if row_ok then d = d + 1 else break end
                end
                for dx = 0, w - 1 do
                    for dz = 0, d - 1 do
                        used[(c.x + dx) .. "," .. (c.z + dz)] = true
                    end
                end
                slabs[#slabs + 1] = {
                    cx = c.x + (w - 1) * 0.5,
                    cy = iy,
                    cz = c.z + (d - 1) * 0.5 - z_half,
                    sx = w,
                    sz = d,
                }
            end
        end
    end
    return slabs
end

local function update_wagon_floor_colliders(self, dtime, train)
    if not self._kr_colliders or #self._kr_colliders == 0 then return end
    local wpos = self.object:get_pos()
    if not wpos then return end
    local yaw   = self.object:get_yaw() or self.old_yaw or 0
    local speed = train and math.abs(train.velocity or 0) or 0

    if speed > 0.05 then
        self._kr_fc_acc = (self._kr_fc_acc or 0) + (dtime or 0)
        if self._kr_fc_acc < (CONFIG.FLOOR_COLLIDER_MOVE_TICK or 0.12) then return end
        self._kr_fc_acc = 0
    else
        self._kr_fc_acc = 0
    end

    local dist = self._kr_fc_pos and vector.distance(wpos, self._kr_fc_pos) or 999
    local moved = (dist > 0.02) or (math.abs(yaw - (self._kr_fc_yaw or 99)) > 0.02)
    if not moved then return end

    local yaw_box_dirty = (not self._kr_fc_box_yaw) or (math.abs(yaw - self._kr_fc_box_yaw) > 0.16)
    local use_interp = (speed > 0.05) and (dist < 4.0)

    for _, fc in ipairs(self._kr_colliders) do
        if fc.obj and fc.obj:get_luaentity() then
            local wp = local_to_wagon_world(wpos, yaw, fc.lx, fc.ly, fc.lz)
            if use_interp then
                fc.obj:move_to(wp, true)
            else
                fc.obj:set_pos(wp)
                fc.obj:set_velocity({x = 0, y = 0, z = 0})
            end
            if yaw_box_dirty then
                fc.obj:set_properties({collisionbox = compute_floor_cbox(fc.sx, fc.sz, yaw)})
            end
        end
    end

    self._kr_fc_pos = vector.new(wpos.x, wpos.y, wpos.z)
    self._kr_fc_yaw = yaw
    if yaw_box_dirty then self._kr_fc_box_yaw = yaw end
end

core.register_entity(ENT_FLOOR_COLLIDER, {
    initial_properties = {
        physical             = true,
        collide_with_objects = true,
        pointable            = false,
        collisionbox         = {-0.5, -0.5, -0.5, 0.5, 0.5, 0.5},
        visual               = "cube",
        visual_size          = {x = 0.05, y = 0.05, z = 0.05},
        textures             = {"blank.png","blank.png","blank.png","blank.png","blank.png","blank.png"},
        use_texture_alpha    = true,
        is_visible           = false,
        static_save          = false,
    },
    on_activate = function(self)
        self.object:set_armor_groups({immortal = 1})
        self.object:set_acceleration({x = 0, y = 0, z = 0})
        self.object:set_velocity({x = 0, y = 0, z = 0})
        self._wd = 0
    end,
    on_step = function(self, dtime)
        self._wd = (self._wd or 0) + dtime
        if self._wd >= CONFIG.CHILD_WATCHDOG_SEC then
            self._wd = 0
            if not self.parent_obj or not self.parent_obj:get_luaentity() then
                self.object:remove()
            end
        end
    end,
})

-- ============================================================================
-- CABIN WALK MODE TRACKER (Players walking freely inside assembled carriages)
-- ============================================================================
core.register_on_leaveplayer(function(player)
    if player then
        local pn = player:get_player_name()
        active_walkers[pn] = nil
        remove_player_mount(pn, player)
    end
end)

core.register_on_dieplayer(function(player)
    if player then
        local pn = player:get_player_name()
        active_walkers[pn] = nil
        remove_player_mount(pn, player)
    end
end)

local function exit_cabin_walk(player, pname, teleport_pos)
    local wk = active_walkers[pname]
    if not wk then return end
    local m = player_mounts[pname]
    local exit_pos = teleport_pos
    if not exit_pos and m and m.wagon_id then
        local wle = advtrains.get_wagon_entity(m.wagon_id)
        local wpos = wle and wle.object and wle.object:get_pos()
        local yaw  = (wle and (wle.object and wle.object:get_yaw() or wle.old_yaw)) or 0
        if wpos then
            exit_pos = local_to_wagon_world(wpos, yaw, m.seat_lx, m.seat_ly + 0.35, m.seat_lz)
        end
    end
    active_walkers[pname] = nil
    advtrains.player_to_train_mapping[pname] = nil
    advtrains.clear_driver_hud(pname)
    remove_player_mount(pname, player)
    if player and exit_pos then
        player:set_pos(exit_pos)
    end
    if exit_pos then
        core.after(0.06, function()
            local p = core.get_player_by_name(pname)
            if p and not player_mounts[pname] and not active_walkers[pname] then
                p:set_pos(exit_pos)
            end
        end)
    end
end

local function enter_cabin_walk(wle, player, start_loc)
    if not wle or not wle.id or not player then return false end
    local data  = advtrains.wagons[wle.id]
    local train = data and data.train_id and advtrains.trains[data.train_id]
    if not data or not train then return false end

    local pname = player:get_player_name()
    local speed = math.abs(train.velocity or 0)
    if speed > 0.05 and not CONFIG.ALLOW_WALK_WHILE_MOVING then
        core.chat_send_player(pname,
            "[Kinetica Rails] Stop the train to walk inside (or enable 'Allow walking inside moving trains' in Settings).")
        return false
    end

    -- Vacate any seat currently held on this wagon
    local cur_seat = wle:get_seatno(pname)
    if cur_seat then
        data.seatp[cur_seat] = nil
        if wle.seatpc then wle.seatpc[cur_seat] = nil end
        advtrains.clear_driver_hud(pname)
    end

    local kd    = data.kinetica_data
    local y_off = (kd and kd.y_shift ~= nil) and kd.y_shift or CONFIG.BOGIE_Y_VISUAL_OFFSET
    local lx    = start_loc and start_loc.x or 0
    local ly    = start_loc and start_loc.y or 1.0
    local lz    = start_loc and start_loc.z or 0

    active_walkers[pname] = {
        wagon_id = wle.id,
        x        = lx,
        y        = ly,
        z        = lz,
        pose     = "stand",
    }
    advtrains.player_to_train_mapping[pname] = data.train_id

    attach_player_via_mount(
        wle, player, pname,
        lx, ly - 0.45 + y_off, lz,
        {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}, "stand"
    )
    core.chat_send_player(pname,
        "[Kinetica Rails] Cabin Walk Mode: W/A/S/D to walk | Right-Click Cushion/Controls/Doors | Shift+Aux1 to exit")
    return true
end

local function handle_seat_click(wle, clicker, target_idx, target_loc)
    if not wle or not wle.id or not clicker or not target_idx then return false end
    local pname = clicker:get_player_name()
    local sneak = clicker:get_player_control().sneak
    local cur   = wle:get_seatno(pname)

    if cur == target_idx then
        if sneak then
            enter_cabin_walk(wle, clicker, target_loc)
        else
            wle:get_off(cur)
        end
        return true
    end

    if active_walkers[pname] then
        active_walkers[pname] = nil
    end
    wle:get_on(clicker, target_idx)
    return true
end

-- ============================================================================
-- SLIDING DOOR MANUAL TOGGLE HELPER (Toggles half + partner + double door!)
-- ============================================================================
local function toggle_train_sliding_door(wle, door_idx, clicker)
    if not wle or not wle._kr_doors or not wle._kr_doors[door_idx] then return end
    local d = wle._kr_doors[door_idx]
    local want_open = not (d.cur_open == true)
    d.manual_open = want_open

    for i, other in ipairs(wle._kr_doors) do
        if i ~= door_idx and other.prefix == d.prefix and other.side == d.side then
            local dx = math.abs(d.rel_pos.x - other.rel_pos.x)
            local dy = math.abs(d.rel_pos.y - other.rel_pos.y)
            local dz = math.abs(d.rel_pos.z - other.rel_pos.z)
            if dx <= 1.15 and dy <= 1.15 and dz <= 1.15 then
                other.manual_open = want_open
            end
        end
    end

    local pos = wle.object:get_pos()
    if pos then
        C.play_sfx("default_place_node_metal", pos, 0.45, want_open and 1.18 or 0.88)
    end
end

-- ============================================================================
-- CHILD VISUAL ENTITIES (Bogie Pivot, Bogie Parts, Merged Boxes, Single Blocks)
-- ============================================================================
core.register_entity(ENT_BOGIE_PIVOT, {
    initial_properties = {
        physical             = false,
        collide_with_objects = false,
        pointable            = false,
        visual               = "cube",
        visual_size          = {x = 1, y = 1, z = 1},
        textures             = {"blank.png","blank.png","blank.png","blank.png","blank.png","blank.png"},
        use_texture_alpha    = true,
        is_visible           = true,
        static_save          = false,
    },
    on_activate = function(self)
        self.object:set_armor_groups({immortal = 1})
        self._wd = 0
    end,
    on_step = function(self, dtime)
        self._wd = (self._wd or 0) + dtime
        if self._wd >= CONFIG.CHILD_WATCHDOG_SEC then
            self._wd = 0
            if not self.parent_obj or not self.parent_obj:get_luaentity() then
                self.object:set_detach()
                self.object:remove()
            end
        end
    end,
})

core.register_entity(ENT_BOGIE_PART, {
    initial_properties = {
        physical             = false,
        collide_with_objects = false,
        pointable            = false,
        visual               = "mesh",
        mesh                 = "kinetica_rails_chassis_standard.obj",
        textures             = {"kinetica_rails_bogie.png"},
        visual_size          = {x = 10, y = 10, z = 10},
        is_visible           = true,
        static_save          = false,
        shaded               = true,
    },
    on_activate = function(self)
        self.object:set_armor_groups({immortal = 1})
        self._wd = 0
    end,
    on_step = function(self, dtime)
        self._wd = (self._wd or 0) + dtime
        if self._wd >= CONFIG.CHILD_WATCHDOG_SEC then
            self._wd = 0
            if not self.parent_obj or not self.parent_obj:get_luaentity() then
                self.object:set_detach()
                self.object:remove()
            end
        end
    end,
})

core.register_entity(ENT_MERGED_VIS, {
    initial_properties = {
        physical             = false,
        collide_with_objects = false,
        pointable            = false,
        visual               = "cube",
        visual_size          = {x = 1, y = 1, z = 1},
        textures             = {"blank.png","blank.png","blank.png","blank.png","blank.png","blank.png"},
        is_visible           = true,
        static_save          = false,
        shaded               = true,
    },
    on_activate = function(self)
        self.object:set_armor_groups({immortal = 1})
        self._wd = 0
    end,
    on_step = function(self, dtime)
        self._wd = (self._wd or 0) + dtime
        if self._wd >= CONFIG.CHILD_WATCHDOG_SEC then
            self._wd = 0
            if not self.parent_obj or not self.parent_obj:get_luaentity() then
                self.object:set_detach()
                self.object:remove()
            end
        end
    end,
})

core.register_entity(ENT_CHILD_VIS, {
    initial_properties = {
        physical             = false,
        collide_with_objects = false,
        pointable            = true,
        selectionbox         = {-0.5, -0.5, -0.5, 0.5, 0.5, 0.5},
        visual               = "wielditem",
        visual_size          = {x = 0.667, y = 0.667, z = 0.667},
        is_visible           = true,
        static_save          = false,
        shaded               = true,
    },
    on_activate = function(self, staticdata)
        self.object:set_armor_groups({immortal = 1})
        self._wd = 0
        if staticdata and staticdata ~= "" then
            self.object:set_properties({wield_item = staticdata, textures = {staticdata}})
        end
    end,
    on_step = function(self, dtime)
        self._wd = (self._wd or 0) + dtime
        if self._wd >= CONFIG.CHILD_WATCHDOG_SEC then
            self._wd = 0
            if not self.parent_obj or not self.parent_obj:get_luaentity() then
                self.object:set_detach()
                self.object:remove()
            end
        end
    end,
    on_rightclick = function(self, clicker)
        if not clicker or not clicker:is_player() or not self.parent_obj then return end
        local wle = self.parent_obj:get_luaentity()
        if not wle or not wle.id then return end

        -- 1. Manual toggle of Kinetica Sliding Doors on the train
        if self.door_index then
            toggle_train_sliding_door(wle, self.door_index, clicker)
            return
        end

        -- 2. Sitting on any Luxury Cushion or taking Train Controls
        if self.seat_index then
            handle_seat_click(wle, clicker, self.seat_index, self.local_pos)
            return
        end

        -- 3. Fallback to wagon raycast / smart boarding
        if wle.on_rightclick then
            wle:on_rightclick(clicker)
        end
    end,
})

-- ============================================================================
-- VISUAL REBUILD, COLLISION GRID, WHEEL SPIN, DOORS, WALK & LIVE DRAWBAR
-- ============================================================================
local function clear_wagon_children(self)
    clear_wagon_lights(self)
    if self._kr_children then
        for _, obj in ipairs(self._kr_children) do
            if obj and obj:get_luaentity() then
                obj:set_detach()
                obj:remove()
            end
        end
    end
    if self._kr_drawbar and self._kr_drawbar:get_luaentity() then
        self._kr_drawbar:set_detach()
        self._kr_drawbar:remove()
    end
    if self._kr_colliders then
        for _, fc in ipairs(self._kr_colliders) do
            if fc.obj and fc.obj:get_luaentity() then
                fc.obj:remove()
            end
        end
    end
    self._kr_children   = {}
    self._kr_bogies     = {}
    self._kr_doors      = {}
    self._kr_colliders  = {}
    self._kr_fc_pos     = nil
    self._kr_fc_yaw     = nil
    self._kr_fc_box_yaw = nil
    self._kr_fc_acc     = 0
    self._kr_drawbar    = nil
    self._kr_solid_grid = {}
    self._kr_floor_grid = {}
end

local function attach_bogie_rig(self, pos, z_off, variant_id, children)
    local vdef = VARIANT_DEFS[variant_id or "standard"] or VARIANT_DEFS.standard

    local pivot = core.add_entity(pos, ENT_BOGIE_PIVOT)
    if not pivot then return nil end
    local ple = pivot:get_luaentity()
    if ple then ple.parent_obj = self.object end
    pivot:set_attach(self.object, "", {x = 0, y = 0, z = z_off * 10}, {x = 0, y = 0, z = 0})
    children[#children + 1] = pivot

    local chassis = core.add_entity(pos, ENT_BOGIE_PART)
    if chassis then
        local cle = chassis:get_luaentity()
        if cle then cle.parent_obj = pivot end
        chassis:set_properties({
            mesh        = vdef.chassis_mesh,
            textures    = {"kinetica_rails_bogie.png"},
            visual_size = {x = 10, y = 10, z = 10},
        })
        chassis:set_attach(pivot, "", {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0})
        children[#children + 1] = chassis
    end

    local wheels = {}
    for _, wz in ipairs(vdef.wheel_zs) do
        local wobj = core.add_entity(pos, ENT_BOGIE_PART)
        if wobj then
            local wle = wobj:get_luaentity()
            if wle then wle.parent_obj = pivot end
            wobj:set_properties({
                mesh        = vdef.wheel_mesh,
                textures    = {"kinetica_rails_bogie.png"},
                visual_size = {x = 10, y = 10, z = 10},
            })
            local apos = {x = 0, y = vdef.wheel_y, z = wz}
            wobj:set_attach(pivot, "", apos, {x = 0, y = 0, z = 0})
            children[#children + 1] = wobj
            wheels[#wheels + 1] = {obj = wobj, apos = apos}
        end
    end

    local side_rod, piston = nil, nil
    if CONFIG.ENABLE_STEAM_RODS and vdef.has_rods then
        side_rod = core.add_entity(pos, ENT_BOGIE_PART)
        if side_rod then
            local sle = side_rod:get_luaentity()
            if sle then sle.parent_obj = pivot end
            side_rod:set_properties({
                mesh        = "kinetica_rails_steam_side_rod.obj",
                textures    = {"kinetica_rails_bogie.png"},
                visual_size = {x = 10, y = 10, z = 10},
            })
            side_rod:set_attach(pivot, "", {x = 0, y = vdef.wheel_y, z = 0}, {x = 0, y = 0, z = 0})
            children[#children + 1] = side_rod
        end

        piston = core.add_entity(pos, ENT_BOGIE_PART)
        if piston then
            local pile = piston:get_luaentity()
            if pile then pile.parent_obj = pivot end
            piston:set_properties({
                mesh        = "kinetica_rails_steam_piston_rod.obj",
                textures    = {"kinetica_rails_bogie.png"},
                visual_size = {x = 10, y = 10, z = 10},
            })
            piston:set_attach(pivot, "", {x = 0, y = vdef.wheel_y, z = vdef.piston_z}, {x = 0, y = 0, z = 0})
            children[#children + 1] = piston
        end
    end

    return {
        pivot     = pivot,
        z_off     = z_off,
        vdef      = vdef,
        wheels    = wheels,
        side_rod  = side_rod,
        piston    = piston,
        wheel_deg = 0,
        last_yaw  = 0,
    }
end

local function rebuild_wagon_visuals(self)
    clear_wagon_children(self)
    local pos = self.object:get_pos()
    if not pos then return end

    local data = self.id and advtrains.wagons[self.id]
    local kd   = data and data.kinetica_data
    local children = {}
    local bogies   = {}
    local doors    = {}

    if kd and kd.dual_bogie and kd.half_wb and kd.half_wb > 0.25 and kd.bogies and #kd.bogies == 2 then
        self.wheel_positions = { kd.half_wb, -kd.half_wb }
        for _, binfo in ipairs(kd.bogies) do
            local rig = attach_bogie_rig(self, pos, binfo.z_off, binfo.variant, children)
            if rig then bogies[#bogies + 1] = rig end
        end
    else
        self.wheel_positions = nil
        local vid = (kd and kd.bogie_variant) or "standard"
        local rig = attach_bogie_rig(self, pos, 0, vid, children)
        if rig then bogies[#bogies + 1] = rig end
    end

    self._kr_bogies       = bogies
    self._kr_init_aligned = false

    if not kd or not kd.blocks then
        self._kr_children = children
        return
    end

    ensure_light_anchors(kd)

    local blocks = kd.blocks
    local y_off  = (kd.y_shift ~= nil) and kd.y_shift or CONFIG.BOGIE_Y_VISUAL_OFFSET
    local z_half = kd.z_half_shift and 0.5 or 0.0

    -- Build local occupancy & floor grid for Cabin Walk Mode + pane orientation
    local solid_grid = {}
    local occ_set    = {}
    for _, b in ipairs(blocks) do
        local ix = math.floor(b.rel.x + 0.5)
        local iy = math.floor(b.rel.y + 0.5)
        local iz = math.floor(b.rel.z + z_half + 0.5)
        local gk = grid_key(ix, iy, iz)
        occ_set[gk] = b.name
        local bdef = core.registered_nodes[b.name]
        local is_seat = C.is_seat_node(b.name)
        local is_door = C.is_sliding_door(b.name)
        if bdef and bdef.walkable ~= false and not is_seat and not is_door then
            solid_grid[gk] = true
        end
    end
    self._kr_solid_grid = solid_grid
    self._kr_z_half     = z_half

    -- Build normalized seat lookup map (works for both integer and .5 odd-wheelbase coords, avoids -0.0 mismatch!)
    local seat_lookup = {}
    if kd.seats and #kd.seats > 0 then
        for idx, s in ipairs(kd.seats) do
            if idx <= CONFIG.MAX_SEATS_PER_CARRIAGE then
                if s.rel then
                    seat_lookup[fmt_key(s.rel.x, s.rel.y, s.rel.z)] = idx
                end
                if s.key then
                    seat_lookup[s.key] = idx
                end
            end
        end
    end

    -- Shift to integer grid for greedy meshing opaque solid blocks
    local merge_input = blocks
    if z_half ~= 0 then
        merge_input = {}
        for i, b in ipairs(blocks) do
            merge_input[i] = {
                name      = b.name,
                param2    = b.param2,
                rel       = {x = b.rel.x, y = b.rel.y, z = b.rel.z + z_half},
                meta      = b.meta,
                door_side = b.door_side,
            }
        end
    end

    local merged_boxes, single_blocks, tile_fn = C.greedy_merge_blocks(merge_input)
    if tile_fn and merged_boxes then
        for _, box in ipairs(merged_boxes) do
            local child = core.add_entity(pos, ENT_MERGED_VIS)
            if child then
                local cle = child:get_luaentity()
                if cle then cle.parent_obj = self.object end
                local sx, sy, sz = box.size.x, box.size.y, box.size.z
                local t = box.tiles
                child:set_properties({
                    visual_size = {x = sx, y = sy, z = sz},
                    textures = {
                        tile_fn(t[1], sx, sz), tile_fn(t[2], sx, sz),
                        tile_fn(t[3], sz, sy), tile_fn(t[4], sz, sy),
                        tile_fn(t[5], sx, sy), tile_fn(t[6], sx, sy),
                    },
                })
                child:set_attach(self.object, "", {
                    x = box.center.x * 10,
                    y = (box.center.y + y_off) * 10,
                    z = (box.center.z - z_half) * 10,
                }, {x = 0, y = 0, z = 0})
                children[#children + 1] = child
            end
        end
    else
        single_blocks = merge_input
    end

    for _, b in ipairs(single_blocks or {}) do
        local vis_name   = b.name
        local real_z     = b.rel.z - z_half
        local bdef       = core.registered_nodes[b.name]
        local is_mesh    = bdef and bdef.drawtype == "mesh" and type(bdef.mesh) == "string" and bdef.mesh ~= ""
        local is_door    = C.is_sliding_door(b.name)
        local is_pane    = C.is_glass_pane(b.name)
        local is_glass   = C.is_glass_block(b.name)
        local is_ctrl    = kinetica_rails.is_train_controls(b.name)
        local is_seat    = C.is_seat_node(b.name)
        local light_glow = (bdef and (bdef.light_source or 0) > 0) and math.min(14, bdef.light_source) or 0

        local child = core.add_entity(pos, ENT_CHILD_VIS, (is_mesh or is_door or is_pane or is_glass) and "" or vis_name)
        if child then
            local bkey = fmt_key(b.rel.x, b.rel.y, real_z)
            local sidx = seat_lookup[bkey]
            local cle  = child:get_luaentity()
            if cle then
                cle.parent_obj = self.object
                cle.seat_index = sidx or (is_ctrl and 1 or nil)
                cle.local_pos  = {x = b.rel.x, y = b.rel.y, z = real_z}
            end
            local pt2   = bdef and bdef.paramtype2
            local euler = (pt2 == "facedir" or pt2 == "colorfacedir")
                and C.facedir_to_euler(b.param2) or {x = 0, y = 0, z = 0}

            if is_door then
                local dinfo = C.get_sliding_door_info(b.name) or {prefix = b.name, part = "bot", hinge = "l", open = false}
                local d_tiles = expand_6_tiles(bdef and bdef.tiles)
                local p2 = (b.param2 or 0) % 4
                local bvec = core.facedir_to_dir(p2) or {x = 0, y = 0, z = 1}
                local rvec = {x = bvec.z, y = 0, z = -bvec.x}
                local yaw_deg = -(p2 * 90)
                local base_attach = {
                    x = (b.rel.x + bvec.x * (6.5 / 16)) * 10,
                    y = (b.rel.y + y_off) * 10,
                    z = (real_z  + bvec.z * (6.5 / 16)) * 10,
                }
                child:set_properties({
                    visual            = "cube",
                    visual_size       = {x = 1.0, y = 1.0, z = 0.1875},
                    textures          = d_tiles,
                    use_texture_alpha = true,
                    backface_culling  = false,
                    glow              = light_glow,
                    pointable         = true,
                    selectionbox      = {-0.5, -0.5, -0.15, 0.5, 0.5, 0.15},
                })
                local init_frac = dinfo.open and 1.0 or 0.0
                local init_sign = ((dinfo.hinge or "l") == "l") and -1 or 1
                local init_off  = init_frac * CONFIG.DOOR_SLIDE_TRAVEL * init_sign * 10
                child:set_attach(self.object, "", {
                    x = base_attach.x + rvec.x * init_off,
                    y = base_attach.y,
                    z = base_attach.z + rvec.z * init_off,
                }, {x = 0, y = yaw_deg, z = 0})
                local d_idx = #doors + 1
                if cle then cle.door_index = d_idx end
                local d_side = b.door_side
                if d_side == nil then
                    d_side = (b.rel.x < -0.1) and -1 or ((b.rel.x > 0.1) and 1 or 0)
                end
                doors[d_idx] = {
                    obj         = child,
                    base_attach = base_attach,
                    rvec        = rvec,
                    yaw_deg     = yaw_deg,
                    hinge       = dinfo.hinge or "l",
                    prefix      = dinfo.prefix or b.name,
                    part        = dinfo.part or "bot",
                    side        = d_side,
                    rel_pos     = {x = b.rel.x, y = b.rel.y, z = real_z},
                    gkey        = grid_key(math.floor(b.rel.x + 0.5), math.floor(b.rel.y + 0.5), math.floor(b.rel.z + 0.5)),
                    cur_frac    = dinfo.open and 1.0 or 0.0,
                    cur_open    = dinfo.open == true,
                    manual_open = nil,
                }

            elseif is_pane then
                local ix = math.floor(b.rel.x + 0.5)
                local iy = math.floor(b.rel.y + 0.5)
                local iz = math.floor(b.rel.z + 0.5)
                local has_z = occ_set[grid_key(ix, iy, iz + 1)] or occ_set[grid_key(ix, iy, iz - 1)]
                local has_x = occ_set[grid_key(ix + 1, iy, iz)] or occ_set[grid_key(ix - 1, iy, iz)]
                local pane_yaw = (has_z and not has_x) and 90 or 0
                local p_tiles = expand_6_tiles(bdef and bdef.tiles)
                child:set_properties({
                    visual            = "cube",
                    visual_size       = {x = 1.0, y = 1.0, z = 0.14},
                    textures          = p_tiles,
                    use_texture_alpha = true,
                    backface_culling  = false,
                    glow              = light_glow,
                    pointable         = false,
                })
                child:set_attach(self.object, "", {
                    x = b.rel.x * 10,
                    y = (b.rel.y + y_off) * 10,
                    z = real_z * 10,
                }, {x = 0, y = pane_yaw, z = 0})

            elseif is_glass then
                local g_tiles = expand_6_tiles(bdef and bdef.tiles)
                child:set_properties({
                    visual            = "cube",
                    visual_size       = {x = 1.0, y = 1.0, z = 1.0},
                    textures          = g_tiles,
                    use_texture_alpha = true,
                    backface_culling  = false,
                    glow              = light_glow,
                    pointable         = false,
                })
                child:set_attach(self.object, "", {
                    x = b.rel.x * 10,
                    y = (b.rel.y + y_off) * 10,
                    z = real_z * 10,
                }, euler)

            elseif is_mesh then
                local vs = (bdef.visual_scale or 1.0) * 10
                child:set_properties({
                    visual       = "mesh",
                    mesh         = bdef.mesh,
                    textures     = extract_node_tiles(bdef.tiles),
                    visual_size  = {x = vs, y = vs, z = vs},
                    glow         = light_glow,
                    pointable    = (is_seat or is_ctrl),
                    selectionbox = {-0.45, -0.5, -0.45, 0.45, 0.5, 0.45},
                })
                child:set_attach(self.object, "", {
                    x = b.rel.x * 10,
                    y = (b.rel.y + y_off) * 10,
                    z = real_z * 10,
                }, euler)

            else
                child:set_properties({
                    visual       = "wielditem",
                    wield_item   = vis_name,
                    textures     = {vis_name},
                    visual_size  = {x = 0.667, y = 0.667, z = 0.667},
                    glow         = light_glow,
                    pointable    = (is_seat or is_ctrl),
                    selectionbox = is_seat and {-0.5, -0.5, -0.5, 0.5, 0.15, 0.5} or {-0.5, -0.5, -0.5, 0.5, 0.5, 0.5},
                })
                child:set_attach(self.object, "", {
                    x = b.rel.x * 10,
                    y = (b.rel.y + y_off) * 10,
                    z = real_z * 10,
                }, euler)
            end

            children[#children + 1] = child
        end
    end

    self._kr_children = children
    self._kr_doors    = doors

    -- Spawn grouped walkable physical floor colliders (unattached so players can stand/walk on them!)
    local colliders = {}
    if CONFIG.ENABLE_FLOOR_COLLISION and blocks and #blocks > 0 then
        local yaw = self.object:get_yaw() or self.old_yaw or 0
        local slabs = build_grouped_floor_slabs(blocks, solid_grid, z_half)
        for _, sl in ipairs(slabs) do
            local ly = sl.cy + y_off
            local wp = local_to_wagon_world(pos, yaw, sl.cx, ly, sl.cz)
            local fobj = core.add_entity(wp, ENT_FLOOR_COLLIDER)
            if fobj then
                local fle = fobj:get_luaentity()
                if fle then fle.parent_obj = self.object end
                fobj:set_properties({
                    collisionbox = compute_floor_cbox(sl.sx, sl.sz, yaw),
                })
                colliders[#colliders + 1] = {
                    obj = fobj,
                    lx  = sl.cx,
                    ly  = ly,
                    lz  = sl.cz,
                    sx  = sl.sx,
                    sz  = sl.sz,
                }
            end
        end
    end
    self._kr_colliders = colliders
end

-- Helper: check if a local cabin coordinate (lx, ly, lz) is walkable for Cabin Walk Mode
local function is_cabin_walkable(self, lx, ly, lz)
    local z_half = self._kr_z_half or 0
    local ix = math.floor(lx + 0.5)
    local iy = math.floor(ly + 0.5)
    local iz = math.floor(lz + z_half + 0.5)

    local body_k = grid_key(ix, iy, iz)
    local head_k = grid_key(ix, iy + 1, iz)
    if self._kr_solid_grid[body_k] or self._kr_solid_grid[head_k] then
        return false, false
    end

    local stepped_open_door = false
    for _, d in ipairs(self._kr_doors or {}) do
        if d.gkey == body_k or d.gkey == head_k then
            if d.cur_frac < 0.5 then
                return false, false
            else
                stepped_open_door = true
            end
        end
    end

    local floor_k = grid_key(ix, iy - 1, iz)
    if self._kr_solid_grid[floor_k] then
        return true, false
    end
    return false, stepped_open_door
end

local function step_cabin_walkers(self, dt, data, train, wagon_yaw)
    local kd    = data and data.kinetica_data
    local y_off = (kd and kd.y_shift ~= nil) and kd.y_shift or CONFIG.BOGIE_Y_VISUAL_OFFSET
    local speed = math.abs(train.velocity or 0)

    if data and data.seatp then
        for seatno, pname in pairs(data.seatp) do
            local seatdef = self.seats and self.seats[seatno]
            if seatdef and seatdef.group ~= "dstand" then
                local p = core.get_player_by_name(pname)
                if p and p:get_player_control().jump then
                    local s_loc = (kd and kd.seats and kd.seats[seatno] and kd.seats[seatno].rel) or {x = 0, y = 1.0, z = 0}
                    enter_cabin_walk(self, p, s_loc)
                end
            end
        end
    end

    for pname, wk in pairs(active_walkers) do
        if wk.wagon_id == self.id then
            local p = core.get_player_by_name(pname)
            if not p then
                active_walkers[pname] = nil
            else
                local pc = p:get_player_control()
                if pc.aux1 and pc.sneak then
                    exit_cabin_walk(p, pname, nil)
                elseif speed > 0.05 and not CONFIG.ALLOW_WALK_WHILE_MOVING then
                    active_walkers[pname] = nil
                    local seated = false
                    for sno, sdef in ipairs(self.seats or {}) do
                        if not data.seatp[sno] then
                            self:get_on(p, sno)
                            seated = true
                            break
                        end
                    end
                    if not seated then exit_cabin_walk(p, pname, nil) end
                else
                    local fwd_in   = (pc.up and 1 or 0) - (pc.down and 1 or 0)
                    local right_in = (pc.right and 1 or 0) - (pc.left and 1 or 0)
                    if fwd_in ~= 0 or right_in ~= 0 then
                        local mag = math.sqrt(fwd_in * fwd_in + right_in * right_in)
                        fwd_in, right_in = fwd_in / mag, right_in / mag

                        local rel_yaw = (p:get_look_horizontal() or 0) - wagon_yaw
                        local fx, fz  = -math.sin(rel_yaw), math.cos(rel_yaw)
                        local rx, rz  =  math.cos(rel_yaw), math.sin(rel_yaw)

                        local step_d = CONFIG.CABIN_WALK_SPEED * dt
                        local dx = (fx * fwd_in + rx * right_in) * step_d
                        local dz = (fz * fwd_in + rz * right_in) * step_d

                        local nx, nz = wk.x + dx, wk.z + dz
                        local ok, open_door = is_cabin_walkable(self, nx, wk.y, nz)
                        if ok then
                            wk.x, wk.z = nx, nz
                        elseif open_door and speed < 0.05 then
                            local wpos = self.object:get_pos()
                            if wpos then
                                local cy, sy = math.cos(wagon_yaw), math.sin(wagon_yaw)
                                local wx = wpos.x + (nx * cy - nz * sy)
                                local wz = wpos.z + (nx * sy + nz * cy)
                                exit_cabin_walk(p, pname, {x = wx, y = wpos.y + wk.y + y_off, z = wz})
                            end
                        else
                            if is_cabin_walkable(self, nx, wk.y, wk.z) then
                                wk.x = nx
                            elseif is_cabin_walkable(self, wk.x, wk.y, nz) then
                                wk.z = nz
                            end
                        end

                        if active_walkers[pname] then
                            local m = player_mounts[pname]
                            local wy = wk.y - 0.45 + y_off
                            if m then
                                m.seat_lx = wk.x
                                m.seat_ly = wy
                                m.seat_lz = wk.z
                            end
                            p:set_attach(self.object, "", {
                                x = wk.x * 10,
                                y = wy * 10,
                                z = wk.z * 10,
                            }, {x = 0, y = 0, z = 0}, true)
                            if wk.pose ~= "walk" then
                                wk.pose = "walk"
                                set_player_pose(p, pname, "walk", true)
                            end
                        end
                    elseif wk.pose ~= "stand" then
                        wk.pose = "stand"
                        set_player_pose(p, pname, "stand", true)
                    end
                end
            end
        end
    end
end

local function step_sliding_doors(self, dt, data, train)
    if not self._kr_doors or #self._kr_doors == 0 then return end
    local fct = (data and data.wagon_flipped) and -1 or 1
    local at_door = (train.door_open or 0) * fct

    if self._kr_last_at_door ~= at_door then
        local had_prev = (self._kr_last_at_door ~= nil)
        self._kr_last_at_door = at_door
        for _, d in ipairs(self._kr_doors) do
            if d.side ~= 0 then d.manual_open = nil end
        end
        if had_prev then
            local p = self.object:get_pos()
            if p then C.play_sfx("default_place_node_metal", p, 0.45, at_door ~= 0 and 1.18 or 0.88) end
        end
    end

    for _, d in ipairs(self._kr_doors) do
        local want_open
        if d.manual_open ~= nil then
            want_open = d.manual_open
        elseif d.side ~= 0 then
            want_open = (at_door == d.side)
        else
            want_open = false
        end
        d.cur_open = want_open

        local target = want_open and 1.0 or 0.0
        if math.abs(d.cur_frac - target) > 0.005 then
            if d.cur_frac < target then
                d.cur_frac = math.min(target, d.cur_frac + CONFIG.DOOR_SLIDE_SPEED * dt)
            else
                d.cur_frac = math.max(target, d.cur_frac - CONFIG.DOOR_SLIDE_SPEED * dt)
            end
            if d.obj and d.obj:get_luaentity() then
                local sign = (d.hinge == "l") and -1 or 1
                local off  = d.cur_frac * CONFIG.DOOR_SLIDE_TRAVEL * sign * 10
                d.obj:set_attach(self.object, "", {
                    x = d.base_attach.x + d.rvec.x * off,
                    y = d.base_attach.y,
                    z = d.base_attach.z + d.rvec.z * off,
                }, {x = 0, y = d.yaw_deg, z = 0})
            end
        end
    end
end

local function step_live_drawbar(self, data, train, wagon_yaw)
    if not CONFIG.ENABLE_DRAWBAR or not data or not train then return end
    local idx = data.pos_in_trainparts
    local parts = train.trainparts
    if not idx or not parts or idx >= #parts then
        if self._kr_drawbar and self._kr_drawbar:get_luaentity() then
            self._kr_drawbar:set_detach()
            self._kr_drawbar:remove()
        end
        self._kr_drawbar = nil
        return
    end

    local next_wid = parts[idx + 1]
    local next_le  = next_wid and advtrains.get_wagon_entity(next_wid)
    local p1 = self.object:get_pos()
    local p2 = next_le and next_le.object and next_le.object:get_pos()
    if not p1 or not p2 then return end

    local span1 = self.wagon_span or 1.5
    local span2 = next_le.wagon_span or 1.5
    local pin1_off = math.max(0.5, span1 - 0.5)
    local pin2_off = math.max(0.5, span2 - 0.5)

    local y1 = wagon_yaw
    local y2 = next_le.old_yaw or next_le.object:get_yaw() or y1
    local rpin = {
        x = p1.x + math.sin(y1) * pin1_off,
        y = p1.y + 0.15,
        z = p1.z - math.cos(y1) * pin1_off,
    }
    local fpin = {
        x = p2.x - math.sin(y2) * pin2_off,
        y = p2.y + 0.15,
        z = p2.z + math.cos(y2) * pin2_off,
    }

    local vx, vz = fpin.x - rpin.x, fpin.z - rpin.z
    local gap = math.sqrt(vx * vx + vz * vz)
    if gap < 0.15 or gap > 6.0 then return end

    local target_yaw = math.atan2(vx, -vz)
    local dy = target_yaw - y1
    while dy >  math.pi do dy = dy - 2 * math.pi end
    while dy < -math.pi do dy = dy + 2 * math.pi end
    local deg = math.max(-60, math.min(60, -dy * (180 / math.pi)))

    if not self._kr_drawbar or not self._kr_drawbar:get_luaentity() then
        local db = core.add_entity(p1, ENT_BOGIE_PART)
        if db then
            local dle = db:get_luaentity()
            if dle then dle.parent_obj = self.object end
            db:set_properties({
                mesh        = "kinetica_rails_drawbar.obj",
                textures    = {"kinetica_rails_bogie.png"},
                visual_size = {x = 10, y = 10, z = gap * 10},
            })
            db:set_attach(self.object, "", {x = 0, y = 1.5, z = -pin1_off * 10}, {x = 0, y = deg, z = 0})
            self._kr_drawbar = db
            self._kr_db_yaw  = deg
            self._kr_db_gap  = gap
        end
    else
        if math.abs(deg - (self._kr_db_yaw or 0)) > 0.35 or math.abs(gap - (self._kr_db_gap or 0)) > 0.05 then
            self._kr_db_yaw = deg
            self._kr_db_gap = gap
            self._kr_drawbar:set_properties({visual_size = {x = 10, y = 10, z = gap * 10}})
            self._kr_drawbar:set_attach(self.object, "", {x = 0, y = 1.5, z = -pin1_off * 10}, {x = 0, y = deg, z = 0})
        end
    end
end

local function step_bogie_animations(self, dtime, data, train)
    if not train or not self._kr_bogies or #self._kr_bogies == 0 then return end
    if not self.old_yaw then return end

    local raw_vel   = train.velocity or 0
    local speed     = math.abs(raw_vel)
    local is_dual   = (#self._kr_bogies > 1)
    local wagon_yaw = self.old_yaw
    local yaw_moved = (self._kr_last_wagon_yaw == nil) or (math.abs(wagon_yaw - self._kr_last_wagon_yaw) > 1e-3)

    local has_occupants = (data and data.seatp and next(data.seatp) ~= nil)
    if not has_occupants then
        for _, wk in pairs(active_walkers) do
            if wk.wagon_id == self.id then has_occupants = true; break end
        end
    end
    local door_active = false
    if self._kr_doors and #self._kr_doors > 0 then
        local fct     = (data and data.wagon_flipped) and -1 or 1
        local at_door = (train.door_open or 0) * fct
        if self._kr_last_at_door ~= at_door then
            door_active = true
        else
            for _, d in ipairs(self._kr_doors) do
                local want_open
                if d.manual_open ~= nil then
                    want_open = d.manual_open
                elseif d.side ~= 0 then
                    want_open = (at_door == d.side)
                else
                    want_open = false
                end
                local target = want_open and 1.0 or 0.0
                if math.abs((d.cur_frac or 0) - target) > 0.005 then
                    door_active = true
                    break
                end
            end
        end
    end

    if speed < 0.02 and self._kr_init_aligned and not yaw_moved and not has_occupants and not door_active then
        return
    end

    self._kr_anim_acc = (self._kr_anim_acc or 0) + dtime
    if self._kr_anim_acc < CONFIG.ANIM_STEP_SEC and self._kr_init_aligned and not yaw_moved then return end
    local dt = self._kr_anim_acc
    self._kr_anim_acc = 0

    if has_occupants then
        step_cabin_walkers(self, dt, data, train, wagon_yaw)
    end
    if door_active then
        step_sliding_doors(self, dt, data, train)
    end
    if speed >= 0.02 or not self._kr_init_aligned or yaw_moved then
        step_live_drawbar(self, data, train, wagon_yaw)
    end

    local dir_sign   = (data and data.wagon_flipped) and -1 or 1
    local center_idx = (is_dual and train.path and data and data.pos_in_train)
        and advtrains.path_get_index_by_offset(train, train.index, -data.pos_in_train) or nil

    for _, bogie in ipairs(self._kr_bogies) do
        local vdef = bogie.vdef
        local wrad = vdef.wheel_r or 0.42

        if is_dual and center_idx and bogie.pivot and bogie.pivot:get_luaentity() then
            local b_idx = advtrains.path_get_index_by_offset(train, center_idx, bogie.z_off * dir_sign)
            local _, b_yaw = advtrains.path_get_interpolated(train, b_idx)
            if b_yaw then
                if data.wagon_flipped then b_yaw = b_yaw + math.pi end
                local dy = b_yaw - wagon_yaw
                while dy >  math.pi do dy = dy - 2 * math.pi end
                while dy < -math.pi do dy = dy + 2 * math.pi end
                local deg = math.max(-45, math.min(45, -dy * (180 / math.pi)))
                if not self._kr_init_aligned or math.abs(deg - (bogie.last_yaw or 0)) > 0.25 then
                    bogie.last_yaw = deg
                    bogie.pivot:set_attach(self.object, "", {x = 0, y = 0, z = bogie.z_off * 10}, {x = 0, y = deg, z = 0})
                end
            end
        end

        if speed >= 0.02 then
            local deg_step = (raw_vel * dir_sign / wrad) * (180 / math.pi) * dt
            bogie.wheel_deg = ((bogie.wheel_deg or 0) + deg_step) % 360
            local wd = bogie.wheel_deg
            for _, w in ipairs(bogie.wheels) do
                if w.obj and w.obj:get_luaentity() then
                    w.obj:set_attach(bogie.pivot, "", w.apos, {x = wd, y = 0, z = 0})
                end
            end

            if CONFIG.ENABLE_STEAM_RODS and vdef.has_rods then
                local rad = wd * (math.pi / 180)
                local cr  = vdef.crank_r or 1.9
                local dy  = -math.sin(rad) * cr
                local dz  =  math.cos(rad) * cr
                if bogie.side_rod and bogie.side_rod:get_luaentity() then
                    bogie.side_rod:set_attach(bogie.pivot, "", {x = 0, y = vdef.wheel_y + dy, z = dz}, {x = 0, y = 0, z = 0})
                end
                if bogie.piston and bogie.piston:get_luaentity() then
                    bogie.piston:set_attach(bogie.pivot, "", {x = 0, y = vdef.wheel_y, z = (vdef.piston_z or 11.7) + dz}, {x = 0, y = 0, z = 0})
                end
            end
        end
    end

    self._kr_last_wagon_yaw = wagon_yaw
    self._kr_init_aligned   = true

    if speed < 0.02 then return end
    self._kr_fx_acc = (self._kr_fx_acc or 0) + dt
    if self._kr_fx_acc >= 0.14 then
        self._kr_fx_acc = 0
        local pos = self.object:get_pos()
        if not pos then return end
        local lever = train.lever
        if CONFIG.ENABLE_BRAKE_SPARKS and (lever == 0 or lever == 1) and speed > 1.5 then
            core.add_particle({
                pos = {x = pos.x + (math.random() - 0.5) * 0.9, y = pos.y - 0.25, z = pos.z + (math.random() - 0.5) * 0.9},
                velocity = {x = (math.random() - 0.5) * 1.6, y = 0.6 + math.random() * 0.8, z = (math.random() - 0.5) * 1.6},
                acceleration = {x = 0, y = -4.0, z = 0},
                expirationtime = 0.35,
                size = 1.4,
                glow = 12,
                texture = "kinetica_rails_spark.png",
            })
        end
        if CONFIG.ENABLE_LOCO_STEAM and self.is_locomotive and lever == 4 and speed > 0.2 then
            core.add_particle({
                pos = {x = pos.x + (math.random() - 0.5) * 0.4, y = pos.y + 2.6, z = pos.z + (math.random() - 0.5) * 0.4},
                velocity = {x = (math.random() - 0.5) * 0.4, y = 1.4 + math.random() * 0.6, z = (math.random() - 0.5) * 0.4},
                acceleration = {x = 0, y = 0.3, z = 0},
                expirationtime = 1.1,
                size = 3.2,
                texture = "kinetica_rails_steam.png",
            })
        end
    end
end

-- ============================================================================
-- REGISTER ADVTRAINS WAGON PROTOTYPES (Locomotive + Carriage across spans)
-- ============================================================================
local function build_seat_defs(is_loco)
    local seats = {}
    if is_loco then
        seats[1] = {
            name = "Driver Cab",
            attach_offset = {x = 0, y = 10, z = 0},
            view_offset   = {x = 0, y = 0, z = 0},
            group = "dstand",
        }
    end
    local start_idx = is_loco and 2 or 1
    for i = start_idx, CONFIG.MAX_SEATS_PER_CARRIAGE do
        seats[i] = {
            name = "Passenger Seat " .. i,
            attach_offset = {x = 0, y = 10, z = 0},
            view_offset   = {x = 0, y = 0, z = 0},
            group = "pass",
        }
    end
    return seats
end

local function register_bogie_prototype(is_loco, span)
    local sysname = kinetica_rails.get_wagon_sysname(is_loco, span)
    local seat_groups = is_loco and {
        dstand = {
            name = "Driver Stand",
            access_to = {"pass"},
            require_doors_open = false,
            driving_ctrl_access = true,
        },
        pass = {
            name = "Passenger Area",
            access_to = {},
            require_doors_open = false,
        },
    } or {
        pass = {
            name = "Passenger Area",
            access_to = {},
            require_doors_open = false,
        },
    }

    local proto = {
        visual            = "cube",
        visual_size       = {x = 1, y = 1, z = 1},
        textures          = {"blank.png", "blank.png", "blank.png", "blank.png", "blank.png", "blank.png"},
        use_texture_alpha = true,
        collisionbox      = {-0.62, -0.36, -0.88, 0.62, 0.55, 0.88},
        is_locomotive     = is_loco,
        max_speed         = CONFIG.TRAIN_MAX_SPEED,
        wagon_span        = span,
        wagon_width       = 3,
        extent_h          = 1,
        extent_v          = 2,
        has_inventory     = false,
        seats             = build_seat_defs(is_loco),
        seat_groups       = seat_groups,
        assign_to_seat_group = is_loco and {"dstand", "pass"} or {"pass"},
        drops             = {NODE_BOGIE_BASE},

        custom_on_activate = function(self)
            rebuild_wagon_visuals(self)
        end,

        custom_on_step = function(self, dtime, data, train)
            update_wagon_mounts(self, dtime, data, train)
            update_wagon_floor_colliders(self, dtime, train)
            update_wagon_lights(self, dtime, data, train)
            step_bogie_animations(self, dtime, data, train)
        end,

        custom_on_destroy = function(self)
            clear_wagon_lights(self)
            for pname, wk in pairs(active_walkers) do
                if wk.wagon_id == self.id then
                    exit_cabin_walk(core.get_player_by_name(pname), pname, nil)
                end
            end
            for pname, m in pairs(player_mounts) do
                if m.wagon_id == self.id then
                    remove_player_mount(pname)
                end
            end
            clear_wagon_children(self)
        end,

        custom_may_destroy = function(self, puncher)
            local data = self.id and advtrains.wagons[self.id]
            if data and data.kinetica_data and data.kinetica_data.blocks and #data.kinetica_data.blocks > 0 then
                if puncher and puncher:is_player() then
                    core.chat_send_player(puncher:get_player_name(),
                        "[Kinetica Rails] Disassemble this train at a Train Station so you don't lose its blocks!")
                end
                return false
            end
            return true
        end,

        on_rightclick = function(self, clicker)
            if not clicker or not clicker:is_player() then return end
            local data = self.id and advtrains.wagons[self.id]
            if not data then return end
            local pname = clicker:get_player_name()

            -- 1. Check if player aimed directly at ANY passenger cushion or Train Controls
            local hit_idx, hit_loc = find_raycasted_seat_index(self, clicker)
            if hit_idx then
                handle_seat_click(self, clicker, hit_idx, hit_loc)
                return
            end

            -- 2. If already seated on this wagon and clicked non-seat area, don't open AdvTrains menu accidentally
            local cur = self:get_seatno(pname)
            if cur then
                if clicker:get_player_control().sneak then
                    local kd = data.kinetica_data
                    local s_loc = (kd and kd.seats and kd.seats[cur] and kd.seats[cur].rel) or {x = 0, y = 1.0, z = 0}
                    enter_cabin_walk(self, clicker, s_loc)
                end
                return
            end

            -- 3. Boarding from outside / Cabin Walk Mode: pick first free seat
            local kd = data.kinetica_data
            local max_s = (kd and kd.seats and #kd.seats > 0) and math.min(#kd.seats, CONFIG.MAX_SEATS_PER_CARRIAGE) or #self.seats
            data.seatp = data.seatp or {}
            for i = 1, max_s do
                if not data.seatp[i] then
                    if active_walkers[pname] then active_walkers[pname] = nil end
                    self:get_on(clicker, i)
                    return
                end
            end
            core.chat_send_player(pname, "[Kinetica Rails] All seats in this carriage are occupied!")
        end,

        get_on = function(self, clicker, seatno)
            local data = advtrains.wagons[self.id]
            if not data then return end
            data.seatp = data.seatp or {}
            self.seatpc = self.seatpc or {}
            if not self.seats[seatno] then return end

            local pname = clicker:get_player_name()
            if active_walkers[pname] then
                active_walkers[pname] = nil
            end
            local oldno = self:get_seatno(pname)
            if oldno then
                advtrains.player_to_train_mapping[pname] = nil
                advtrains.clear_driver_hud(pname)
                data.seatp[oldno] = nil
            end
            if data.seatp[seatno] and data.seatp[seatno] ~= pname then
                self:get_off(seatno)
            end

            data.seatp[seatno] = pname
            self.seatpc[seatno] = clicker:get_player_control_bits()
            advtrains.player_to_train_mapping[pname] = data.train_id

            local kd    = data.kinetica_data
            local y_off = (kd and kd.y_shift ~= nil) and kd.y_shift or CONFIG.BOGIE_Y_VISUAL_OFFSET
            local seat_loc = {x = 0, y = 1.0, z = 0}
            if kd and kd.seats and kd.seats[seatno] and kd.seats[seatno].rel then
                local r = kd.seats[seatno].rel
                seat_loc = {x = r.x, y = r.y, z = r.z}
            end

            attach_player_via_mount(
                self, clicker, pname,
                seat_loc.x, seat_loc.y + CONFIG.SEAT_BODY_Y_OFFSET + y_off, seat_loc.z,
                nil, nil, "sit", 1
            )
        end,

        get_off = function(self, seatno)
            local data = self.id and advtrains.wagons[self.id]
            if not data or not data.seatp or not data.seatp[seatno] then return end
            local pname = data.seatp[seatno]
            local clicker = core.get_player_by_name(pname)
            advtrains.player_to_train_mapping[pname] = nil
            advtrains.clear_driver_hud(pname)
            data.seatp[seatno] = nil
            if self.seatpc then self.seatpc[seatno] = nil end
            local m = player_mounts[pname]
            local exit_pos = nil
            local wpos = self.object and self.object:get_pos()
            local yaw  = (self.object and self.object:get_yaw()) or self.old_yaw or 0
            if wpos and m then
                exit_pos = local_to_wagon_world(wpos, yaw, m.seat_lx, m.seat_ly + 0.30, m.seat_lz)
            elseif wpos then
                exit_pos = {x = wpos.x, y = wpos.y + 1.2, z = wpos.z}
            end

            remove_player_mount(pname, clicker)
            if clicker and exit_pos then
                clicker:set_pos(exit_pos)
            end
            if exit_pos then
                core.after(0.06, function()
                    local p = core.get_player_by_name(pname)
                    if p and not player_mounts[pname] and not active_walkers[pname] then
                        p:set_pos(exit_pos)
                    end
                end)
            end
        end,
    }

    advtrains.register_wagon(
        sysname,
        proto,
        "Kinetica Train Bogie (" .. (is_loco and "Locomotive" or "Carriage") .. ")",
        "kinetica_rails_bogie_standard_inv.png",
        true
    )
end

for _, sp in ipairs(CONFIG.WAGON_SPANS) do
    register_bogie_prototype(true,  sp)
    register_bogie_prototype(false, sp)
end

-- ============================================================================
-- PERSISTENT TRACK-ANCHORED BOGIE ENTITY (Leaves Y_track+1 Open for Building!)
-- ============================================================================
local ENT_PLACED_BOGIE = "kinetica_rails:placed_bogie"

local PARAM2_TO_YAW = {
    [0] = 0,
    [1] = -math.pi * 0.5,
    [2] = math.pi,
    [3] = math.pi * 0.5,
}

function kinetica_rails.find_placed_bogie_at(track_pos)
    if not track_pos then return nil end
    local objs = core.get_objects_inside_radius(track_pos, 0.55)
    for _, obj in ipairs(objs) do
        local le = obj:get_luaentity()
        if le and le.name == ENT_PLACED_BOGIE then
            return le
        end
    end
    return nil
end

function kinetica_rails.spawn_placed_bogie(track_pos, variant_id, param2)
    local vid  = VARIANT_DEFS[variant_id] and variant_id or "standard"
    local vdef = VARIANT_DEFS[vid]
    local p2   = (param2 or 0) % 4
    local sdata = core.serialize({
        variant   = vid,
        param2    = p2,
        track_pos = {x = track_pos.x, y = track_pos.y, z = track_pos.z},
    })
    local obj = core.add_entity(track_pos, ENT_PLACED_BOGIE, sdata)
    if obj then
        obj:set_yaw(PARAM2_TO_YAW[p2] or 0)
        obj:set_properties({
            mesh        = vdef.node_mesh,
            textures    = {"kinetica_rails_bogie.png"},
            visual_size = {x = 10, y = 10, z = 10},
        })
        return obj:get_luaentity()
    end
    return nil
end

core.register_entity(ENT_PLACED_BOGIE, {
    initial_properties = {
        physical             = false,
        collide_with_objects = false,
        pointable            = true,
        collisionbox         = {-0.58, -0.36, -0.82, 0.58, 0.46, 0.82},
        selectionbox         = {-0.58, -0.36, -0.82, 0.58, 0.46, 0.82},
        visual               = "mesh",
        mesh                 = "kinetica_rails_bogie_standard.obj",
        textures             = {"kinetica_rails_bogie.png"},
        visual_size          = {x = 10, y = 10, z = 10},
        is_visible           = true,
        static_save          = true,
        shaded               = true,
    },
    on_activate = function(self, staticdata)
        self.object:set_armor_groups({immortal = 1})
        local st = staticdata and staticdata ~= "" and core.deserialize(staticdata) or nil
        self._variant   = (st and VARIANT_DEFS[st.variant]) and st.variant or "standard"
        self._param2    = (st and st.param2) and (st.param2 % 4) or 0
        self._track_pos = (st and st.track_pos) or vector.round(self.object:get_pos() or {x=0,y=0,z=0})
        local vdef = VARIANT_DEFS[self._variant]
        self.object:set_yaw(PARAM2_TO_YAW[self._param2] or 0)
        self.object:set_properties({
            mesh        = vdef.node_mesh,
            textures    = {"kinetica_rails_bogie.png"},
            visual_size = {x = 10, y = 10, z = 10},
        })
    end,
    get_staticdata = function(self)
        return core.serialize({
            variant   = self._variant or "standard",
            param2    = self._param2 or 0,
            track_pos = self._track_pos or vector.round(self.object:get_pos() or {x=0,y=0,z=0}),
        })
    end,
    on_punch = function(self, puncher)
        if not puncher or not puncher:is_player() then return end
        local pname = puncher:get_player_name()
        local tpos  = self._track_pos or vector.round(self.object:get_pos())
        if core.is_protected(tpos, pname) then return end
        self.object:remove()
        C.play_sfx("default_dig_metal", tpos, 0.5, 1.0)
        if not core.is_creative_enabled(pname) then
            local inv = puncher:get_inventory()
            local left = inv:add_item("main", ItemStack(NODE_BOGIE_BASE))
            if not left:is_empty() then
                core.add_item({x = tpos.x, y = tpos.y + 0.6, z = tpos.z}, left)
            end
        end
    end,
    on_rightclick = function(self, clicker)
        if not clicker or not clicker:is_player() then return end
        local pname = clicker:get_player_name()
        local tpos  = self._track_pos or vector.round(self.object:get_pos())
        local itemstack = clicker:get_wielded_item()

        if CONFIG.ALLOW_WRENCH_VARIANT_CYCLE and is_wrench_item(itemstack) then
            if core.is_protected(tpos, pname) then return end
            local cur_idx = 1
            for i, vid in ipairs(VARIANT_ORDER) do
                if vid == self._variant then cur_idx = i; break end
            end
            local reverse  = clicker:get_player_control().sneak
            local next_idx = reverse and (((cur_idx - 2) % #VARIANT_ORDER) + 1) or ((cur_idx % #VARIANT_ORDER) + 1)
            local next_vid = VARIANT_ORDER[next_idx]
            local next_def = VARIANT_DEFS[next_vid]
            self._variant  = next_vid
            self.object:set_properties({
                mesh        = next_def.node_mesh,
                textures    = {"kinetica_rails_bogie.png"},
                visual_size = {x = 10, y = 10, z = 10},
            })
            C.play_sfx("default_place_node_metal", tpos, 0.55, reverse and 0.9 or 1.15)
            core.chat_send_player(pname, "[Kinetica Rails] Bogie Style: " .. next_def.label)
            return
        end

        if itemstack and not itemstack:is_empty() then
            local iname = itemstack:get_name()
            if core.registered_nodes[iname] and not kinetica_rails.is_train_bogie(iname) then
                local above = {x = tpos.x, y = tpos.y + 1, z = tpos.z}
                if core.get_node(above).name == "air" and not core.is_protected(above, pname) then
                    local pt = {type = "node", under = tpos, above = above}
                    local new_stack = core.item_place_node(itemstack, clicker, pt)
                    if new_stack then
                        clicker:set_wielded_item(new_stack)
                    end
                end
            end
        end
    end,
})

-- ============================================================================
-- PLACEABLE TRAIN BOGIE ITEMS (All 5 Low-Profile Variants)
-- ============================================================================
local function get_aligned_bogie_param2(node, placer)
    if not node or not advtrains.is_track(node.name) then
        return nil, "Train Bogies can ONLY be placed directly on a straight AdvTrains track."
    end
    local conns = advtrains.get_track_connections(node.name, node.param2)
    if not conns or #conns ~= 2 then
        return nil, "Train Bogies cannot be placed on switches or crossings — use a straight track."
    end
    local c1, c2 = conns[1], conns[2]
    if (c1.y or 0) ~= 0 or (c2.y or 0) ~= 0 then
        return nil, "Train Bogies require flat track (cannot be placed on slopes)."
    end
    if (c1.c % 4) ~= 0 or (c2.c % 4) ~= 0 or math.abs(c1.c - c2.c) ~= 8 then
        return nil, "Train Bogies require a straight cardinal track (North-South or East-West)."
    end

    local look = placer and core.yaw_to_dir(placer:get_look_horizontal() or 0) or {x = 0, y = 0, z = 1}
    if c1.c == 0 or c1.c == 8 then
        return (look.z >= 0) and 0 or 2, nil
    else
        return (look.x >= 0) and 1 or 3, nil
    end
end

for _, vid in ipairs(VARIANT_ORDER) do
    local vdef = VARIANT_DEFS[vid]
    core.register_node(vdef.node, {
        description     = vdef.desc,
        drawtype        = "mesh",
        mesh            = vdef.node_mesh,
        visual_scale    = 1.0,
        inventory_image = vdef.inv_img,
        selection_box   = {type = "fixed", fixed = {vdef.sel_box}},
        collision_box   = {type = "fixed", fixed = {vdef.col_box}},
        paramtype       = "light",
        paramtype2      = "facedir",
        sunlight_propagates = true,
        is_ground_content   = false,
        tiles           = {"kinetica_rails_bogie.png"},
        drop            = NODE_BOGIE_BASE,
        groups = {
            cracky               = 2,
            pickaxey             = 1,
            handy                = 1,
            creative_breakable   = 1,
            kinetica_train_bogie = 1,
            not_blocking_trains  = 1,
            not_in_craft_guide   = vdef.craftable and 0 or 1,
        },
        _mcl_hardness         = 2.0,
        _mcl_blast_resistance = 6.0,
        sounds = C.get_metal_sounds(),

        on_place = function(itemstack, placer, pointed_thing)
            if not pointed_thing or pointed_thing.type ~= "node" then return itemstack end
            local under = pointed_thing.under
            local unode = core.get_node(under)

            local aligned_p2, err = get_aligned_bogie_param2(unode, placer)
            if not aligned_p2 then
                if placer and placer:is_player() then
                    core.chat_send_player(placer:get_player_name(), "[Kinetica Rails] " .. err)
                end
                return itemstack
            end

            if kinetica_rails.find_placed_bogie_at(under) then
                if placer and placer:is_player() then
                    core.chat_send_player(placer:get_player_name(),
                        "[Kinetica Rails] A Train Bogie is already placed on this track tile!")
                end
                return itemstack
            end
            if placer and placer:is_player() and core.is_protected(under, placer:get_player_name()) then
                return itemstack
            end

            kinetica_rails.spawn_placed_bogie(under, vid, aligned_p2)
            C.play_sfx("default_place_node_metal", under, 0.55, 0.95)
            if not (placer and core.is_creative_enabled(placer:get_player_name())) then
                itemstack:take_item(1)
            end
            return itemstack
        end,
    })
end

local mat = C.get_craft_items()
core.register_craft({
    output = NODE_BOGIE_BASE,
    recipe = {
        {mat.iron,  mat.casing, mat.iron},
        {mat.alloy, mat.iron,   mat.alloy},
    },
})
