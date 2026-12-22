-- kinetica_rails/api.lua
-- Public API & Coordinate Transform Helpers for Kinetica: Rails

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    ALLOW_CUSTOM_CALLBACKS = true,
}

local API = {}
kinetica_rails.api = API

-- Cardinal step index (clockwise from +Z North):
--   0 = +Z (North), 1 = +X (East), 2 = -Z (South), 3 = -X (West)
local STEP_TO_FWD = {
    [0] = {x =  0, y = 0, z =  1},
    [1] = {x =  1, y = 0, z =  0},
    [2] = {x =  0, y = 0, z = -1},
    [3] = {x = -1, y = 0, z =  0},
}

local STEP_TO_RIGHT = {
    [0] = {x =  1, y = 0, z =  0},
    [1] = {x =  0, y = 0, z = -1},
    [2] = {x = -1, y = 0, z =  0},
    [3] = {x =  0, y = 0, z =  1},
}

function API.step_to_fwd(step)
    return STEP_TO_FWD[(step or 0) % 4]
end

function API.step_to_right(step)
    return STEP_TO_RIGHT[(step or 0) % 4]
end

-- Convert a cardinal direction vector (dx, dz) to step 0..3 (or nil if diagonal/zero)
function API.dir_to_step(dir)
    if not dir then return nil end
    local dx, dz = dir.x or 0, dir.z or 0
    if math.abs(dx) > math.abs(dz) then
        if math.abs(dx) < 0.5 then return nil end
        return dx > 0 and 1 or 3
    else
        if math.abs(dz) < 0.5 then return nil end
        return dz > 0 and 0 or 2
    end
end

-- Convert AdvTrains yaw (atan2(-vx, vz)) to closest cardinal step 0..3
function API.yaw_to_step(yaw)
    local vx = -math.sin(yaw or 0)
    local vz =  math.cos(yaw or 0)
    return API.dir_to_step({x = vx, y = 0, z = vz}) or 0
end

-- Convert world offset (wp - origin) into wagon-local coordinates where +Z = forward, +X = right, +Y = up
function API.world_rel_to_local(rel, fwd_step)
    local fwd   = API.step_to_fwd(fwd_step)
    local right = API.step_to_right(fwd_step)
    return {
        x = rel.x * right.x + rel.z * right.z,
        y = rel.y,
        z = rel.x * fwd.x   + rel.z * fwd.z,
    }
end

-- Convert wagon-local coordinates (+Z = forward, +X = right) back into world offset at target `fwd_step`
function API.local_to_world_rel(loc, fwd_step)
    local fwd   = API.step_to_fwd(fwd_step)
    local right = API.step_to_right(fwd_step)
    return {
        x = loc.x * right.x + loc.z * fwd.x,
        y = loc.y,
        z = loc.x * right.z + loc.z * fwd.z,
    }
end

-- Event hook registration for third-party addons
local hooks = {
    on_assemble    = {},
    on_disassemble = {},
}

function API.register_on_assemble(fn)
    if CONFIG.ALLOW_CUSTOM_CALLBACKS and type(fn) == "function" then
        hooks.on_assemble[#hooks.on_assemble + 1] = fn
    end
end

function API.register_on_disassemble(fn)
    if CONFIG.ALLOW_CUSTOM_CALLBACKS and type(fn) == "function" then
        hooks.on_disassemble[#hooks.on_disassemble + 1] = fn
    end
end

function API._fire(event, ...)
    local list = hooks[event]
    if not list then return end
    for _, fn in ipairs(list) do
        fn(...)
    end
end
