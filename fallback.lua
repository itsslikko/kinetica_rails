-- kinetica_rails/fallback.lua
-- Standalone fallback Train Seat & Rail Glue registered ONLY when Kinetica is NOT installed.
-- When Kinetica IS installed, registers silent upgrade aliases and returns immediately so
-- zero duplicate items, entities, or recipes appear in inventories or craft guides.

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    REGISTER_WHEN_KINETICA_PRESENT = false, -- Keep false so fallback items stay hidden with Kinetica
    MAX_GLUE_SPAN                  = 24,    -- Max edge length per standalone Rail Glue box
    MAX_GLUE_VOLUME                = 2048,  -- Max volume per standalone Rail Glue box
    MAX_TILE_RENDER_SPAN           = 12,    -- Cap tiled box texture span for fast rendering
    GLUE_USES                      = 250,   -- Tool durability in Survival mode
    BOX_PAD                        = 0.015,
    VISIBILITY_CHECK_SEC           = 0.20,
    HOLD_VIEW_DISTANCE             = 48,
    PREVIEW_RAY_DISTANCE           = 7.0,
    PREVIEW_AIR_DISTANCE           = 4.5,
    PREVIEW_INVALID_COLOR          = "#FF5252",
    DISMOUNT_KEY                   = "aux1",
    DISMOUNT_GRACE_SEC             = 0.25,
    ALLOW_360_BODY_TURN            = true,
    EYE_OFFSET_FIRST               = {x = 0, y = -3.5, z = 0},
    EYE_OFFSET_THIRD               = {x = 0, y = 0, z = 0},
}

local C = kinetica_rails.compat
if C.has_kinetica and not CONFIG.REGISTER_WHEN_KINETICA_PRESENT then
    -- Silent upgrade aliases (never shown in Creative/craft guides) so standalone worlds
    -- seamlessly convert to Kinetica Super Glue & Luxury Cushions if Kinetica is added later.
    if core.registered_items["kinetica:super_glue"] then
        core.register_alias("kinetica_rails:rail_glue", "kinetica:super_glue")
    end
    if core.registered_items["kinetica:cushion_red"] then
        core.register_alias("kinetica_rails:train_seat", "kinetica:cushion_red")
    end
    return
end

-- ============================================================================
-- 1. STANDALONE TRAIN SEAT (Anchor Entity Seating + group:seat = 1)
-- ============================================================================
local SEAT_NODE_NAME   = "kinetica_rails:train_seat"
local SEAT_ANCHOR_NAME = "kinetica_rails:fallback_seat_anchor"

local seated_by_player = {} -- [pname] = {pos, pos_hash, anchor, prev_eye_1, prev_eye_3}
local seated_by_pos    = {} -- [pos_hash] = pname

local function apply_sit_pose(player, pname)
    if mcl_player and mcl_player.player_set_animation then
        mcl_player.player_attached[pname] = true
        mcl_player.player_set_animation(player, "sit", 30)
    elseif player_api and player_api.set_animation then
        player_api.player_attached[pname] = true
        player_api.set_animation(player, "sit", 30)
    else
        player:set_animation({x = 81, y = 160}, 30, 0)
    end
end

local function clear_sit_pose(player, pname)
    if mcl_player and mcl_player.player_set_animation then
        mcl_player.player_attached[pname] = false
        mcl_player.player_set_animation(player, "stand", 30)
    elseif player_api and player_api.set_animation then
        player_api.player_attached[pname] = false
        player_api.set_animation(player, "stand", 30)
    else
        player:set_animation({x = 0, y = 79}, 30, 0)
    end
end

local function is_passable(pos)
    local n1 = core.get_node_or_nil(pos)
    local n2 = core.get_node_or_nil({x = pos.x, y = pos.y + 1, z = pos.z})
    if not n1 or not n2 then return true end
    local d1, d2 = core.registered_nodes[n1.name], core.registered_nodes[n2.name]
    return (not (d1 and d1.walkable)) and (not (d2 and d2.walkable))
end

local function find_safe_dismount_pos(seat_pos)
    local above = {x = seat_pos.x, y = seat_pos.y + 0.55, z = seat_pos.z}
    if is_passable({x = seat_pos.x, y = seat_pos.y + 1, z = seat_pos.z}) then return above end
    for _, o in ipairs({{x=1,y=0,z=0},{x=-1,y=0,z=0},{x=0,y=0,z=1},{x=0,y=0,z=-1}}) do
        local c = {x = seat_pos.x + o.x, y = seat_pos.y, z = seat_pos.z + o.z}
        if is_passable(c) then return {x = c.x, y = c.y + 0.1, z = c.z} end
    end
    return above
end

local function dismount_fallback_seat(player, skip_tp)
    if not player then return end
    local pname = player:get_player_name()
    local st = seated_by_player[pname]
    if not st then return end
    if st.pos_hash and seated_by_pos[st.pos_hash] == pname then
        seated_by_pos[st.pos_hash] = nil
    end
    seated_by_player[pname] = nil
    player:set_detach()
    clear_sit_pose(player, pname)
    player:set_eye_offset(st.prev_eye_1 or {x=0,y=0,z=0}, st.prev_eye_3 or {x=0,y=0,z=0})
    if st.anchor and st.anchor:get_luaentity() then st.anchor:remove() end
    if not skip_tp and st.pos then
        player:set_pos(find_safe_dismount_pos(st.pos))
    end
end

local function sit_on_fallback_seat(player, pos)
    local rpos  = vector.round(pos)
    local pname = player:get_player_name()
    local ph    = core.hash_node_position(rpos)

    local existing = seated_by_player[pname]
    if existing then
        if existing.pos_hash == ph then
            dismount_fallback_seat(player, false)
            return
        end
        dismount_fallback_seat(player, true)
    end

    local occ = seated_by_pos[ph]
    if occ and occ ~= pname and core.get_player_by_name(occ) then return end

    local anchor = core.add_entity(rpos, SEAT_ANCHOR_NAME)
    if not anchor then return end
    anchor:set_yaw(player:get_look_horizontal() or 0)
    local le = anchor:get_luaentity()
    if le then le._pname = pname; le._age = 0 end

    local prev1, prev3 = player:get_eye_offset()
    seated_by_player[pname] = {pos = rpos, pos_hash = ph, anchor = anchor, prev_eye_1 = prev1, prev_eye_3 = prev3}
    seated_by_pos[ph] = pname

    player:set_pos(rpos)
    player:set_attach(anchor, "", {x = 0, y = 0, z = 0}, {x = 0, y = 0, z = 0}, true)
    player:set_eye_offset(CONFIG.EYE_OFFSET_FIRST, CONFIG.EYE_OFFSET_THIRD)
    apply_sit_pose(player, pname)
end

core.register_entity(SEAT_ANCHOR_NAME, {
    initial_properties = {
        visual               = "sprite",
        textures             = {"blank.png"},
        use_texture_alpha    = true,
        visual_size          = {x = 1, y = 1, z = 1},
        physical             = false,
        pointable            = false,
        is_visible           = true,
        collide_with_objects = false,
        static_save          = false,
    },
    on_activate = function(self)
        self.object:set_armor_groups({immortal = 1})
        self._age = 0
    end,
    on_step = function(self, dtime)
        self._age = (self._age or 0) + dtime
        local pname = self._pname
        local st = pname and seated_by_player[pname]
        local p  = pname and core.get_player_by_name(pname)
        if not p or not st or st.anchor ~= self.object then
            self.object:remove()
            return
        end
        local node = core.get_node_or_nil(st.pos)
        if not node or node.name ~= SEAT_NODE_NAME then
            dismount_fallback_seat(p, false)
            return
        end
        if CONFIG.ALLOW_360_BODY_TURN then
            local ly = p:get_look_horizontal()
            if ly then self.object:set_yaw(ly) end
        end
        if self._age >= CONFIG.DISMOUNT_GRACE_SEC then
            local ctrl = p:get_player_control()
            if ctrl and ctrl[CONFIG.DISMOUNT_KEY] then
                dismount_fallback_seat(p, false)
            end
        end
    end,
})

local SEAT_BOX = {
    type = "fixed",
    fixed = {
        {-0.50, -0.50, -0.50, 0.50, -0.375, 0.50},
        {-0.50, -0.375, -0.50, 0.50, -0.0625, 0.50},
        {-0.4375, -0.0625, -0.4375, 0.4375, 0.0, 0.4375},
    },
}

core.register_node(SEAT_NODE_NAME, {
    description = "Train Seat\nSit in-world (Right-Click / Aux1 to stand) or glue into a train cab / passenger car",
    drawtype = "nodebox",
    node_box = SEAT_BOX,
    selection_box = {type = "fixed", fixed = {{-0.50, -0.50, -0.50, 0.50, 0.0, 0.50}}},
    collision_box = {type = "fixed", fixed = {{-0.50, -0.50, -0.50, 0.50, 0.0, 0.50}}},
    paramtype = "light",
    paramtype2 = "facedir",
    sunlight_propagates = true,
    is_ground_content = false,
    tiles = {
        "kinetica_rails_seat_top.png",
        "kinetica_rails_seat_side.png",
        "kinetica_rails_seat_side.png",
        "kinetica_rails_seat_side.png",
        "kinetica_rails_seat_side.png",
        "kinetica_rails_seat_side.png",
    },
    groups = {
        choppy = 2,
        oddly_breakable_by_hand = 2,
        handy = 1,
        axey = 1,
        seat = 1,
        not_blocking_trains = 1,
    },
    _mcl_hardness = 0.8,
    sounds = C.get_wood_sounds(),
    on_place = core.rotate_node,
    on_rightclick = function(pos, node, clicker)
        if clicker and clicker:is_player() then
            sit_on_fallback_seat(clicker, pos)
        end
    end,
    after_dig_node = function(pos)
        local ph = core.hash_node_position(vector.round(pos))
        local occ = seated_by_pos[ph]
        if occ then
            local p = core.get_player_by_name(occ)
            if p then dismount_fallback_seat(p, false) end
        end
    end,
})

local mat = C.get_craft_items()
local wool = core.registered_items["mcl_wool:red"] and "mcl_wool:red"
    or (core.registered_items["wool:red"] and "wool:red" or mat.wood)
core.register_craft({
    output = SEAT_NODE_NAME,
    recipe = {
        {wool,     wool,     wool},
        {mat.wood, mat.iron, mat.wood},
    },
})

-- ============================================================================
-- 2. STANDALONE RAIL GLUE (Visual Glowing Box Entities + Live Preview)
-- ============================================================================
local GLUE_TOOL_NAME   = "kinetica_rails:rail_glue"
local GLUE_BOX_ENT     = "kinetica_rails:rail_glue_box"
local GLUE_PREVIEW_ENT = "kinetica_rails:rail_glue_preview"

local mod_storage       = core.get_mod_storage()
local glue_boxes        = core.deserialize(mod_storage:get_string("standalone_glue_boxes") or "") or {}
local active_box_ents   = {} -- [box_id] = luaentity
local player_selections = {} -- [pname] = {pos1 = vec}
local preview_entities  = {} -- [pname] = ObjectRef

local function save_glue_boxes()
    mod_storage:set_string("standalone_glue_boxes", core.serialize(glue_boxes))
end

local function box_contains(b, p)
    return p.x >= b.minp.x and p.x <= b.maxp.x
       and p.y >= b.minp.y and p.y <= b.maxp.y
       and p.z >= b.minp.z and p.z <= b.maxp.z
end

local function boxes_overlap(a, b)
    return a.minp.x <= b.maxp.x and a.maxp.x >= b.minp.x
       and a.minp.y <= b.maxp.y and a.maxp.y >= b.minp.y
       and a.minp.z <= b.maxp.z and a.maxp.z >= b.minp.z
end

local function bounds_equal(a1, a2, b1, b2)
    return a1.x == b1.x and a1.y == b1.y and a1.z == b1.z
       and a2.x == b2.x and a2.y == b2.y and a2.z == b2.z
end

local function compute_glue_bounds(p1, p2)
    local minp = {x = math.min(p1.x, p2.x), y = math.min(p1.y, p2.y), z = math.min(p1.z, p2.z)}
    local maxp = {x = math.max(p1.x, p2.x), y = math.max(p1.y, p2.y), z = math.max(p1.z, p2.z)}
    local sx, sy, sz = (maxp.x - minp.x) + 1, (maxp.y - minp.y) + 1, (maxp.z - minp.z) + 1
    local vol = sx * sy * sz
    local center = {x = (minp.x + maxp.x) * 0.5, y = (minp.y + maxp.y) * 0.5, z = (minp.z + maxp.z) * 0.5}
    local vsize  = {x = sx + CONFIG.BOX_PAD, y = sy + CONFIG.BOX_PAD, z = sz + CONFIG.BOX_PAD}
    if sx > CONFIG.MAX_GLUE_SPAN or sy > CONFIG.MAX_GLUE_SPAN or sz > CONFIG.MAX_GLUE_SPAN then
        return minp, maxp, center, vsize, vol, false, string.format("Glue box too wide (%dx%dx%d; max %d).", sx, sy, sz, CONFIG.MAX_GLUE_SPAN)
    end
    if vol > CONFIG.MAX_GLUE_VOLUME then
        return minp, maxp, center, vsize, vol, false, string.format("Glue volume too large (%d; max %d).", vol, CONFIG.MAX_GLUE_VOLUME)
    end
    return minp, maxp, center, vsize, vol, true, nil
end

local function is_holding_rail_glue(player)
    if not player or not player:is_player() then return false end
    local w = player:get_wielded_item()
    if w and w:get_name() == GLUE_TOOL_NAME then return true end
    local inv = player:get_inventory()
    if inv and inv:get_size("offhand") > 0 then
        local off = inv:get_stack("offhand", 1)
        if off and off:get_name() == GLUE_TOOL_NAME then return true end
    end
    return false
end

local function is_any_player_holding_glue_near(pos)
    for _, player in ipairs(core.get_connected_players()) do
        if is_holding_rail_glue(player) then
            local ppos = player:get_pos()
            if not pos or not ppos or vector.distance(pos, ppos) <= CONFIG.HOLD_VIEW_DISTANCE then
                return true
            end
        end
    end
    return false
end

local function build_face_tex(bw, bh, is_preview, invalid)
    local w = math.max(1, math.min(CONFIG.MAX_TILE_RENDER_SPAN, math.floor(bw + 0.5)))
    local h = math.max(1, math.min(CONFIG.MAX_TILE_RENDER_SPAN, math.floor(bh + 0.5)))
    local pw, ph = w * 16, h * 16
    local tile = "kinetica_rails_glue_box.png\\^[resize\\:16x16"
    local parts = {"[combine:" .. pw .. "x" .. ph}
    for gx = 0, w - 1 do
        for gy = 0, h - 1 do
            parts[#parts + 1] = ":" .. (gx * 16) .. "," .. (gy * 16) .. "=" .. tile
        end
    end
    local combined = table.concat(parts)
    if invalid then
        combined = combined .. "^[colorize:" .. CONFIG.PREVIEW_INVALID_COLOR .. ":160"
    end
    return combined .. "^[opacity:" .. tostring(is_preview and 195 or 165)
end

local function build_box_textures(minp, maxp, is_preview, invalid)
    local bw, bh, bd = (maxp.x - minp.x) + 1, (maxp.y - minp.y) + 1, (maxp.z - minp.z) + 1
    local ty = build_face_tex(bw, bd, is_preview, invalid)
    local tx = build_face_tex(bd, bh, is_preview, invalid)
    local tz = build_face_tex(bw, bh, is_preview, invalid)
    return {ty, ty, tx, tx, tz, tz}
end

local function apply_box_ent_visuals(le)
    if not le or not le.minp or not le.maxp then return end
    local minp, maxp, center, vsize = compute_glue_bounds(le.minp, le.maxp)
    local show = is_any_player_holding_glue_near(center)
    le._shown = show
    le.object:set_pos(center)
    le.object:set_properties({
        visual            = "cube",
        visual_size       = vsize,
        textures          = build_box_textures(minp, maxp, false, false),
        use_texture_alpha = true,
        backface_culling  = false,
        shaded            = false,
        glow              = 8,
        is_visible        = show,
        pointable         = false,
    })
end

local function spawn_box_entity_for(b)
    if active_box_ents[b.id] and active_box_ents[b.id].object and active_box_ents[b.id].object:get_luaentity() then
        return active_box_ents[b.id]
    end
    local _, _, center = compute_glue_bounds(b.minp, b.maxp)
    local obj = core.add_entity(center, GLUE_BOX_ENT, core.serialize({id = b.id, minp = b.minp, maxp = b.maxp}))
    if obj and obj:get_luaentity() then
        local le = obj:get_luaentity()
        le.box_id = b.id
        le.minp   = {x = b.minp.x, y = b.minp.y, z = b.minp.z}
        le.maxp   = {x = b.maxp.x, y = b.maxp.y, z = b.maxp.z}
        active_box_ents[b.id] = le
        apply_box_ent_visuals(le)
        return le
    end
    return nil
end

local function find_box_by_id(id)
    for _, b in ipairs(glue_boxes) do
        if b.id == id then return b end
    end
    return nil
end

core.register_entity(GLUE_BOX_ENT, {
    initial_properties = {
        physical = false, collide_with_objects = false, pointable = false,
        visual = "cube", visual_size = {x = 1.015, y = 1.015, z = 1.015},
        textures = {"blank.png","blank.png","blank.png","blank.png","blank.png","blank.png"},
        use_texture_alpha = true, backface_culling = false, shaded = false, glow = 8,
        is_visible = false, static_save = false,
    },
    on_activate = function(self, staticdata)
        self.object:set_armor_groups({immortal = 1})
        self._vis_timer = 0
        if staticdata and staticdata ~= "" then
            local d = core.deserialize(staticdata)
            if type(d) == "table" and d.id and d.minp and d.maxp then
                self.box_id = d.id
                self.minp   = d.minp
                self.maxp   = d.maxp
                active_box_ents[d.id] = self
                apply_box_ent_visuals(self)
                return
            end
        end
        self.object:remove()
    end,
    on_deactivate = function(self)
        if self.box_id and active_box_ents[self.box_id] == self then
            active_box_ents[self.box_id] = nil
        end
    end,
    on_step = function(self, dtime)
        self._vis_timer = (self._vis_timer or 0) + dtime
        if self._vis_timer < CONFIG.VISIBILITY_CHECK_SEC then return end
        self._vis_timer = 0
        if not self.box_id or not find_box_by_id(self.box_id) then
            self.object:remove()
            return
        end
        local center = {
            x = (self.minp.x + self.maxp.x) * 0.5,
            y = (self.minp.y + self.maxp.y) * 0.5,
            z = (self.minp.z + self.maxp.z) * 0.5,
        }
        local show = is_any_player_holding_glue_near(center)
        if show ~= self._shown then apply_box_ent_visuals(self) end
    end,
})

core.register_entity(GLUE_PREVIEW_ENT, {
    initial_properties = {
        physical = false, collide_with_objects = false, pointable = false,
        visual = "cube", visual_size = {x = 1.02, y = 1.02, z = 1.02},
        textures = {"blank.png","blank.png","blank.png","blank.png","blank.png","blank.png"},
        use_texture_alpha = true, backface_culling = false, shaded = false, glow = 11,
        static_save = false,
    },
    on_activate = function(self) self.object:set_armor_groups({immortal = 1}) end,
    on_step = function(self)
        if not self.owner_name then self.object:remove(); return end
        local p = core.get_player_by_name(self.owner_name)
        if not p or not player_selections[self.owner_name] or not is_holding_rail_glue(p) then
            preview_entities[self.owner_name] = nil
            self.object:remove()
        end
    end,
})

local function remove_player_preview(pname)
    local obj = preview_entities[pname]
    if obj and obj:get_luaentity() then obj:remove() end
    preview_entities[pname] = nil
end

local function get_player_target_pos(player, allow_air)
    local eye = vector.add(player:get_pos(), {x = 0, y = player:get_properties().eye_height or 1.47, z = 0})
    local dir = player:get_look_dir()
    local dst = vector.add(eye, vector.multiply(dir, CONFIG.PREVIEW_RAY_DISTANCE))
    for hit in core.raycast(eye, dst, false, false) do
        if hit.type == "node" and hit.under then
            local nn = core.get_node(hit.under).name
            if nn ~= "air" and nn ~= "ignore" then return vector.round(hit.under) end
        end
    end
    if allow_air then
        return vector.round(vector.add(eye, vector.multiply(dir, CONFIG.PREVIEW_AIR_DISTANCE)))
    end
    return nil
end

local function update_player_preview(pname, pos1, pos2)
    local minp, maxp, center, vsize, _, valid = compute_glue_bounds(pos1, pos2)
    local obj = preview_entities[pname]
    if not obj or not obj:get_luaentity() then
        obj = core.add_entity(center, GLUE_PREVIEW_ENT)
        if not obj then return end
        local le = obj:get_luaentity()
        if le then le.owner_name = pname end
        preview_entities[pname] = obj
    end
    local le = obj:get_luaentity()
    if not le then return end
    obj:set_pos(center)
    if not le.last_minp or not bounds_equal(le.last_minp, le.last_maxp, minp, maxp) or le.last_valid ~= valid then
        le.last_minp  = {x = minp.x, y = minp.y, z = minp.z}
        le.last_maxp  = {x = maxp.x, y = maxp.y, z = maxp.z}
        le.last_valid = valid
        obj:set_properties({
            visual_size = {x = vsize.x + 0.01, y = vsize.y + 0.01, z = vsize.z + 0.01},
            textures    = build_box_textures(minp, maxp, true, not valid),
        })
    end
end

local function ray_hits_box(o, d, max_d, minp, maxp)
    local bmin = {x = minp.x - 0.51, y = minp.y - 0.51, z = minp.z - 0.51}
    local bmax = {x = maxp.x + 0.51, y = maxp.y + 0.51, z = maxp.z + 0.51}
    local tmin, tmax = 0.0, max_d
    for _, axis in ipairs({"x", "y", "z"}) do
        local oa, da = o[axis], d[axis]
        if math.abs(da) < 1e-6 then
            if oa < bmin[axis] or oa > bmax[axis] then return nil end
        else
            local t1, t2 = (bmin[axis] - oa) / da, (bmax[axis] - oa) / da
            if t1 > t2 then t1, t2 = t2, t1 end
            if t1 > tmin then tmin = t1 end
            if t2 < tmax then tmax = t2 end
            if tmin > tmax then return nil end
        end
    end
    return tmin
end

local function find_raycasted_glue_box(player)
    local eye = vector.add(player:get_pos(), {x = 0, y = player:get_properties().eye_height or 1.47, z = 0})
    local dir = player:get_look_dir()
    local best_b, best_t = nil, math.huge
    for _, b in ipairs(glue_boxes) do
        local t = ray_hits_box(eye, dir, CONFIG.PREVIEW_RAY_DISTANCE, b.minp, b.maxp)
        if t and t < best_t then best_t = t; best_b = b end
    end
    return best_b
end

local function spawn_glue_particles(minp, maxp, count)
    core.add_particlespawner({
        amount = count or 20, time = 0.15,
        minpos = {x = minp.x - 0.45, y = minp.y - 0.45, z = minp.z - 0.45},
        maxpos = {x = maxp.x + 0.45, y = maxp.y + 0.45, z = maxp.z + 0.45},
        minvel = {x = -0.5, y = 0.2, z = -0.5}, maxvel = {x = 0.5, y = 0.9, z = 0.5},
        minexptime = 0.25, maxexptime = 0.55, minsize = 1.2, maxsize = 2.2, glow = 12,
        texture = "kinetica_rails_glue_box.png",
    })
end

-- Ensure nearby persisted glue boxes spawn visual entities when a player holds Rail Glue
local vis_scan_acc = 0
local preview_acc  = 0
core.register_globalstep(function(dtime)
    preview_acc = preview_acc + dtime
    if preview_acc >= 0.08 then
        preview_acc = 0
        for pname, sel in pairs(player_selections) do
            local p = core.get_player_by_name(pname)
            if not p or not is_holding_rail_glue(p) then
                remove_player_preview(pname)
            else
                local tgt = get_player_target_pos(p, true)
                if tgt then update_player_preview(pname, sel.pos1, tgt) end
            end
        end
    end

    if #glue_boxes == 0 then return end
    vis_scan_acc = vis_scan_acc + dtime
    if vis_scan_acc < 0.35 then return end
    vis_scan_acc = 0

    local holders = {}
    for _, p in ipairs(core.get_connected_players()) do
        if is_holding_rail_glue(p) then
            holders[#holders + 1] = p:get_pos()
        end
    end
    if #holders == 0 then return end

    for _, b in ipairs(glue_boxes) do
        if not (active_box_ents[b.id] and active_box_ents[b.id].object and active_box_ents[b.id].object:get_luaentity()) then
            local c = {x = (b.minp.x + b.maxp.x) * 0.5, y = (b.minp.y + b.maxp.y) * 0.5, z = (b.minp.z + b.maxp.z) * 0.5}
            for _, hp in ipairs(holders) do
                if vector.distance(c, hp) <= CONFIG.HOLD_VIEW_DISTANCE then
                    spawn_box_entity_for(b)
                    break
                end
            end
        end
    end
end)

core.register_on_leaveplayer(function(player)
    if not player then return end
    local pn = player:get_player_name()
    dismount_fallback_seat(player, true)
    player_selections[pn] = nil
    remove_player_preview(pn)
end)

core.register_on_dieplayer(function(player)
    if player then dismount_fallback_seat(player, true) end
end)

kinetica_rails.standalone_glue = {
    create_box = function(minp, maxp, owner)
        local nmin = {x = math.min(minp.x, maxp.x), y = math.min(minp.y, maxp.y), z = math.min(minp.z, maxp.z)}
        local nmax = {x = math.max(minp.x, maxp.x), y = math.max(minp.y, maxp.y), z = math.max(minp.z, maxp.z)}
        for _, existing in ipairs(glue_boxes) do
            if bounds_equal(existing.minp, existing.maxp, nmin, nmax) then
                spawn_box_entity_for(existing)
                return existing
            end
        end
        local b = {
            id    = tostring(core.get_us_time()) .. "_" .. tostring(math.random(1000, 9999)),
            minp  = nmin,
            maxp  = nmax,
            owner = owner or "",
        }
        glue_boxes[#glue_boxes + 1] = b
        save_glue_boxes()
        spawn_box_entity_for(b)
        return b
    end,
    remove_box = function(box_ref)
        if not box_ref then return end
        for i = #glue_boxes, 1, -1 do
            if glue_boxes[i] == box_ref or (box_ref.id and glue_boxes[i].id == box_ref.id) then
                local removed = table.remove(glue_boxes, i)
                save_glue_boxes()
                local le = active_box_ents[removed.id]
                if le and le.object and le.object:get_luaentity() then le.object:remove() end
                active_box_ents[removed.id] = nil
                return
            end
        end
    end,
    get_boxes_at = function(pos)
        local out = {}
        for _, b in ipairs(glue_boxes) do
            if box_contains(b, pos) then out[#out + 1] = b end
        end
        return out
    end,
    get_cluster_positions = function(start_pos)
        local queue, visited = {}, {}
        for _, b in ipairs(glue_boxes) do
            if box_contains(b, start_pos) then
                visited[b] = true
                queue[#queue + 1] = b
            end
        end
        if #queue == 0 then return {} end
        local head = 1
        while head <= #queue do
            local cur = queue[head]; head = head + 1
            for _, other in ipairs(glue_boxes) do
                if not visited[other] and boxes_overlap(cur, other) then
                    visited[other] = true
                    queue[#queue + 1] = other
                end
            end
        end
        local positions, seen = {}, {}
        for _, b in ipairs(queue) do
            for x = b.minp.x, b.maxp.x do
                for y = b.minp.y, b.maxp.y do
                    for z = b.minp.z, b.maxp.z do
                        local p = {x = x, y = y, z = z}
                        local h = core.hash_node_position(p)
                        if not seen[h] then
                            seen[h] = true
                            positions[#positions + 1] = p
                        end
                    end
                end
            end
        end
        return positions
    end,
}

local function handle_rail_glue_rightclick(itemstack, player, pointed_thing)
    if not player or not player:is_player() then return itemstack end
    local pname = player:get_player_name()
    local sel   = player_selections[pname]

    if not sel then
        local target_pos = nil
        if pointed_thing and pointed_thing.type == "node" and pointed_thing.under then
            local nn = core.get_node(pointed_thing.under).name
            if nn ~= "air" and nn ~= "ignore" then target_pos = vector.round(pointed_thing.under) end
        end
        if not target_pos then target_pos = get_player_target_pos(player, false) end
        if not target_pos then
            core.chat_send_player(pname, "[Kinetica Rails] Right-click a solid block to start Rail Glue Corner 1!")
            return itemstack
        end
        if core.is_protected(target_pos, pname) then
            core.record_protection_violation(target_pos, pname)
            return itemstack
        end
        player_selections[pname] = {pos1 = target_pos}
        spawn_glue_particles(target_pos, target_pos, 14)
        C.play_sfx("default_place_node_hard", target_pos, 0.5, 1.25)
        update_player_preview(pname, target_pos, target_pos)
        core.chat_send_player(pname, string.format(
            "[Kinetica Rails] Rail Glue Corner 1 set at (%d, %d, %d) — Right-Click Corner 2 (Left-Click to cancel).",
            target_pos.x, target_pos.y, target_pos.z))
        return itemstack
    end

    local end_pos = (pointed_thing and pointed_thing.type == "node" and pointed_thing.under)
        and vector.round(pointed_thing.under) or get_player_target_pos(player, true)
    if not end_pos then return itemstack end

    local minp, maxp, _, _, vol, valid, err = compute_glue_bounds(sel.pos1, end_pos)
    if not valid then
        C.play_sfx("default_place_node_hard", end_pos, 0.5, 0.65)
        core.chat_send_player(pname, "[Kinetica Rails] " .. (err or "Invalid Rail Glue region!"))
        return itemstack
    end
    if core.is_protected(minp, pname) or core.is_protected(maxp, pname) then
        core.record_protection_violation(end_pos, pname)
        return itemstack
    end

    player_selections[pname] = nil
    remove_player_preview(pname)
    kinetica_rails.standalone_glue.create_box(minp, maxp, pname)
    spawn_glue_particles(minp, maxp, 28)
    C.play_sfx("default_place_node_metal", end_pos, 0.5, 1.1)

    local sx, sy, sz = (maxp.x - minp.x) + 1, (maxp.y - minp.y) + 1, (maxp.z - minp.z) + 1
    core.chat_send_player(pname, string.format("[Kinetica Rails] Rail Glued %dx%dx%d region (%d block%s)!",
        sx, sy, sz, vol, vol == 1 and "" or "s"))

    if not core.is_creative_enabled(pname) then
        itemstack:add_wear(math.floor(65535 / CONFIG.GLUE_USES))
    end
    return itemstack
end

local function handle_rail_glue_leftclick(itemstack, player, pointed_thing)
    if not player or not player:is_player() then return itemstack end
    local pname = player:get_player_name()

    if player_selections[pname] then
        player_selections[pname] = nil
        remove_player_preview(pname)
        core.chat_send_player(pname, "[Kinetica Rails] Rail Glue selection cancelled.")
        return itemstack
    end

    local hit = find_raycasted_glue_box(player)
    if not hit and pointed_thing and pointed_thing.type == "node" and pointed_thing.under then
        local boxes = kinetica_rails.standalone_glue.get_boxes_at(pointed_thing.under)
        if #boxes > 0 then hit = boxes[#boxes] end
    end
    if hit then
        local bypass = core.check_player_privs(player, {protection_bypass = true})
        if not bypass and hit.owner ~= "" and hit.owner ~= pname and core.is_protected(hit.minp, pname) then
            core.record_protection_violation(hit.minp, pname)
            return itemstack
        end
        spawn_glue_particles(hit.minp, hit.maxp, 20)
        C.play_sfx("default_place_node_hard", hit.minp, 0.5, 0.85)
        kinetica_rails.standalone_glue.remove_box(hit)
        core.chat_send_player(pname, "[Kinetica Rails] Rail Glue region removed.")
    end
    return itemstack
end

core.register_tool(GLUE_TOOL_NAME, {
    description = "Rail Glue\n"
        .. "• Right-Click Corner 1, then Right-Click Corner 2 (or in the air) to glue carriage blocks\n"
        .. "• Overlap multiple glue boxes for custom carriage shapes & Dual-Bogie floors\n"
        .. "• Left-Click a glued region while holding Rail Glue to remove it",
    inventory_image  = "kinetica_rails_glue.png",
    wield_image      = "kinetica_rails_glue.png",
    stack_max        = 1,
    on_place         = handle_rail_glue_rightclick,
    on_secondary_use = handle_rail_glue_rightclick,
    on_use           = handle_rail_glue_leftclick,
})

local slime_item = core.registered_items["mcl_mobitems:slimeball"] and "mcl_mobitems:slimeball"
    or (core.registered_items["default:mese_crystal_fragment"] and "default:mese_crystal_fragment" or mat.brass)
core.register_craft({
    output = GLUE_TOOL_NAME,
    recipe = {
        {slime_item, mat.iron},
        {mat.brass,  slime_item},
    },
})
