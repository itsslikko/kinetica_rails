-- kinetica_rails/guide.lua
-- Kinetica: Rails Engineering Guide (Exact Kinetica Create-Style 3-Column Layout
-- with Automatic Visual 3x3 Crafting Recipe Viewer & Dynamic Telemetry)

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    ITEM_NAME       = "kinetica_rails:guide_book",
    ENABLE_CHAT_CMD = true,
    CHAT_CMD_NAME   = "kinetica_rails",

    UI_COLORS = {
        OUTLINE     = "#2A2A2A",
        BEVEL_HI    = "#FFFFFF",
        BEVEL_SH    = "#555555",
        BG_WINDOW   = "#C6C6C6",
        BG_HEADER   = "#D4D4D4",
        BG_CARD     = "#E2E2E2",
        BG_PANEL    = "#D6D6D6",
        BG_SLOT     = "#B8B8B8",
        TEXT_TITLE  = "#8A5A00",
        TEXT_SUB    = "#4D4D4D",
        TEXT_NORM   = "#1E1E1E",
        TEXT_ACCENT = "#1B7A34",
        TEXT_INFO   = "#006899",
        SELECT_BG   = "#D9C382",
    },
}

local C = kinetica_rails.compat

-- ============================================================================
-- GUIDE CONTENT REGISTRY
-- ============================================================================
local API_CAT_NAME = C.has_kinetica and "Modding API" or "Standalone & API"

local CATEGORIES = {
    "Getting Started",
    "Bogies & Variants",
    "Stations & Controls",
    "Tools & Track Layer",
    API_CAT_NAME,
}

local GUIDE_PAGES = {
    ["Getting Started"] = {
        {
            id   = "kinetica_rails:train_station",
            name = "1. Quick Start",
            desc = "Build custom Create-style voxel trains that run natively on AdvTrains tracks, curves, slopes, turnouts, signals, and schedules.\n\n5-Step Quick Start:\n1. Lay a straight, flat N/S/E/W AdvTrains track (12+ blocks long).\n2. Place a Train Station directly beside the track.\n3. Place a Train Bogie on the track and build your locomotive above it.\n4. Include a Train Controls block (and a Luxury Cushion or Train Seat) and Super Glue the entire carriage together.\n5. Right-Click the Train Station and click 'Assemble Train'!",
        },
        {
            id   = "kinetica_rails:train_controls",
            name = "2. Riding, Walk & Camera",
            desc = "Driving Controls (Native AdvTrains HUD):\n• W / S: Accelerate / Coast (S reverses when stopped)\n• Space: Service Brake (S + Space = Emergency Brake)\n• A / D: Slide Open Left / Right Kinetica Sliding Doors\n• Aux1 (tap) or /kr_cam: Cycle Train Camera (Cab View / Outside Overview Cam)\n• C Key: Toggle 1st-person / 3rd-person view\n• Shift + Aux1: Exit the train\n\nCabin Walk Mode:\n• Press Space on any Passenger Cushion (or Sneak + Right-Click your seat/Train Controls) to stand up and walk freely inside with W/A/S/D!\n• Right-Click any Cushion (up to 24 per car) to sit there.\n• Right-Click any Kinetica Sliding Door to open/close it manually.\n• Walk out through an open door when stopped to step onto the platform.",
        },
        {
            id   = "kinetica_rails:coupler",
            name = "3. AdvTrains Tips",
            desc = "Getting the Most Out of AdvTrains:\n\n• Trackworker Tool: Right-click tracks to rotate, Left-click to switch track variants (switches, crossings, bumpers).\n• Coupler Hook: Click Wagon A then Wagon B (both stopped, within max distance) to couple with a live 3D drawbar. Sneak + Click any coupled carriage to decouple cleanly!\n• Chunk Unloading: Your custom voxel train is saved inside AdvTrains's persistent wagon database and rebuilds automatically when you return or rejoin.\n• Signals & ATC: All standard AdvTrains Station Rails, ATC tracks, and Interlocking Signals work with Kinetica trains.",
        },
    },
    ["Bogies & Variants"] = {
        {
            id   = "kinetica_rails:train_bogie",
            name = "Standard Bogie (2-Axle)",
            desc = "The primary craftable Train Bogie for everyday passenger and cab carriages.\n\nWrench Variant Cycling:\nOnly 1 Train Bogie recipe is needed in Survival — Right-Click any placed bogie with Kinetica's Wrench (or Sneak + Right-Click to go back) to cycle through all 5 Create-style variants!\n\nBuilding Tip:\n• Single-Bogie Car: Glue blocks above 1 bogie for compact cars.\n• Dual-Bogie Car: Glue 1 continuous floor across 2 bogies (2-12 blocks apart) and both bogies pivot independently on curves!",
        },
        {
            id   = "kinetica_rails:train_bogie_single_large",
            name = "Single Large Bogie (1-Axle)",
            desc = "Tall express driving wheel bogie built for sleek high-speed locomotives and vintage railcars.\n\nHow to Obtain:\nRight-Click any placed Standard Train Bogie with a Kinetica Wrench to cycle to Single Large, or grab it directly from the Creative inventory.",
        },
        {
            id   = "kinetica_rails:train_bogie_steam_triple",
            name = "Steam Triple Bogie (3-Axle)",
            desc = "Heavy 3-axle steam locomotive driving truck with live animated side coupling rods and reciprocating pistons!\n\nHow to Obtain:\nRight-Click any placed Standard Train Bogie with a Kinetica Wrench to cycle to Steam Triple, or grab it directly from the Creative inventory.",
        },
        {
            id   = "kinetica_rails:train_bogie_heavy_freight",
            name = "Heavy Freight Bogie (4-Axle)",
            desc = "Reinforced 4-axle heavy cargo truck designed for long freight wagons, Item Vaults, and industrial flatcars.\n\nHow to Obtain:\nRight-Click any placed Standard Train Bogie with a Kinetica Wrench to cycle to Heavy Freight, or grab it directly from the Creative inventory.",
        },
        {
            id   = "kinetica_rails:train_bogie_mini",
            name = "Mini Tram Bogie (Compact)",
            desc = "Low-slung compact 2-axle bogie ideal for street trams, narrow mine carts, and short shunter locomotives.\n\nHow to Obtain:\nRight-Click any placed Standard Train Bogie with a Kinetica Wrench to cycle to Mini, or grab it directly from the Creative inventory.",
        },
    },
    ["Stations & Controls"] = {
        {
            id   = "kinetica_rails:train_station",
            name = "Train Station",
            desc = "Place directly beside a flat, straight, cardinal (N/S/E/W) AdvTrains track to assemble and disassemble custom trains.\n\nAssemble Train:\n• Scans up to 6 coupled carriages (up to 12 bogies for Dual-Bogie cars) along the station track.\n• Requires at least one carriage with a Train Controls block.\n• Faces the direction you are looking when you click Assemble.\n• Preserves block metadata (inventories, signs, filters) and Super Glue boxes.\n\nDisassemble Train:\n• Bring your train to a complete stop (velocity = 0) at the station.\n• Click Disassemble Train to restore every carriage cleanly back into solid blocks, Train Bogies, and Super Glue boxes.",
        },
        {
            id   = "kinetica_rails:train_controls",
            name = "Train Controls",
            desc = "Create-style brass-and-oak locomotive cab desk.\n\nHow it works:\n• Glue this block onto any carriage to promote it into a drivable Locomotive on assembly.\n• Place a Luxury Cushion (or standalone Train Seat) within 2.5 blocks behind it to bind that cushion as Driver Seat #1.\n• Right-Click the Train Controls desk on an assembled train to hop straight into the driver's seat!",
        },
    },
    ["Tools & Track Layer"] = {
        {
            id   = "kinetica_rails:track_layer",
            name = "Smart Track Layer",
            desc = "Lay long AdvTrains runs, 45-degree diagonals, and 1:2 cardinal slopes point-to-point with a live hologram preview!\n\nControls:\n• Right-Click Point A: Lock start anchor (on ground or existing track).\n• Aim: Shows live green/red hologram preview line.\n• Right-Click Point B: Plots and places the track run automatically.\n• Sneak + Right-Click: Cancel Point A, or toggle Bridge Ballast Mode (auto-places gravel/cobble under airborne spans).\n\nSlope Rules:\n• Slopes run along cardinal N/S/E/W axes at max 1:2 grade (at least 2 horizontal blocks per 1 vertical block).\n• Consumes advtrains:dtrack_placer from inventory in Survival mode.",
        },
        {
            id   = "kinetica_rails:coupler",
            name = "Train Coupler Hook",
            desc = "Couples and decouples stopped train carriages with a live 3D iron-and-brass drawbar that pivots smoothly around curves.\n\nControls:\n• Click Wagon A, then Click Wagon B (both completely stopped within range) to couple them into one train.\n• Sneak + Click any coupled carriage to decouple cleanly.\n• Sneak + Click air to clear your pending selection.",
        },
        {
            id   = "kinetica_rails:guide_book",
            name = "Kinetica: Rails Guide",
            desc = "This engineering manual! Right-Click or Left-Click the book in hand, or run /kinetica_rails in chat anytime to browse blocks, controls, recipes, and live mod telemetry.",
        },
    },
    [API_CAT_NAME] = C.has_kinetica and {
        {
            id   = "kinetica_rails:guide_book",
            name = "Modding API (kinetica_rails.api)",
            desc = "Third-party Luanti mods can hook into train assembly and disassembly:\n\n• kinetica_rails.api.register_on_assemble(fn(train_id, wagon_ids, station_pos, pname))\n• kinetica_rails.api.register_on_disassemble(fn(train_id, plans, station_pos, pname))\n\nCoordinate helpers:\n• step_to_fwd, step_to_right, dir_to_step, yaw_to_step\n• world_rel_to_local, local_to_world_rel",
        },
    } or {
        {
            id   = "kinetica_rails:train_seat",
            fallback_icon = "kinetica:cushion_red",
            name = "Train Seat",
            desc = "Standalone passenger and cab seat (works in-world and inside assembled trains).\n\n• Right-Click to sit, Right-Click or Aux1 to stand up.\n• Glue up to 24 Train Seats into a carriage for drivers and passengers.",
        },
        {
            id   = "kinetica_rails:rail_glue",
            fallback_icon = "kinetica:super_glue",
            name = "Rail Glue",
            desc = "Visual 2-corner box glue for binding train carriages in Standalone mode.\n\nControls:\n• Right-Click Corner 1, then Right-Click Corner 2 (or in the air) to glue.\n• Hold Rail Glue to see glowing glue boxes.\n• Left-Click a glued box while holding Rail Glue to remove it.",
        },
        {
            id   = "kinetica_rails:guide_book",
            name = "Modding API (kinetica_rails.api)",
            desc = "Third-party Luanti mods can hook into train assembly and disassembly:\n\n• kinetica_rails.api.register_on_assemble(fn(train_id, wagon_ids, station_pos, pname))\n• kinetica_rails.api.register_on_disassemble(fn(train_id, plans, station_pos, pname))\n\nCoordinate helpers:\n• step_to_fwd, step_to_right, dir_to_step, yaw_to_step\n• world_rel_to_local, local_to_world_rel",
        },
    },
}

-- ============================================================================
-- AUTOMATIC VISUAL RECIPE LOOKUP (Matches kinetica/guide.lua)
-- ============================================================================
local GROUP_DISPLAY_ITEMS = {
    ["group:wood"]      = {"mcl_core:wood",         "default:wood"},
    ["group:tree"]      = {"mcl_core:tree",         "default:tree"},
    ["group:glass"]     = {"mcl_core:glass",        "default:glass"},
    ["group:wool"]      = {"mcl_wool:white",        "wool:white"},
    ["group:stone"]     = {"mcl_core:stone",        "default:stone"},
    ["group:stick"]     = {"mcl_core:stick",        "default:stick"},
    ["group:wood_slab"] = {"mcl_stairs:slab_wood",  "stairs:slab_wood"},
}

local function clean_item_label(item_name)
    if not item_name or item_name == "" then return "" end
    if string.sub(item_name, 1, 6) == "group:" then
        local g = string.gsub(string.sub(item_name, 7), "_", " ")
        return "Any " .. string.gsub(" " .. g, "%W%l", string.upper):sub(2)
    end
    local clean_id = string.match(item_name, "^(%S+)") or item_name
    local idef = core.registered_items[clean_id]
    local raw  = (idef and (idef._tt_original_description or idef.short_description or idef.description)) or ""
    if raw ~= "" and core.strip_colors then raw = core.strip_colors(raw) end
    raw = string.gsub(raw, "\27%([^)]*%)", "")
    raw = string.gsub(raw, "\27.", "")
    local line = string.match(raw, "^%s*([^\r\n]+)") or ""
    line = string.gsub(line, "%s+$", "")
    if line == "" then
        local short = string.match(clean_id, ":(.+)$") or clean_id
        short = string.gsub(short, "_", " ")
        line = string.gsub(" " .. short, "%W%l", string.upper):sub(2)
    end
    return line
end

local function resolve_display_item(item_name)
    if not item_name or item_name == "" then return "" end
    local clean_id = string.match(item_name, "^(%S+)") or item_name
    if string.sub(clean_id, 1, 6) == "group:" then
        local cands = GROUP_DISPLAY_ITEMS[clean_id]
        if cands then
            for _, c in ipairs(cands) do
                if core.registered_items[c] then return c end
            end
        end
        local gname = string.sub(clean_id, 7)
        for iname, _ in pairs(core.registered_items) do
            if core.get_item_group(iname, gname) > 0 then
                return iname
            end
        end
        return ""
    end
    return core.registered_items[clean_id] and clean_id or ""
end

local function collect_recipes_for_item(item_id)
    local out  = {}
    local seen = {}
    if not item_id or not core.registered_items[item_id] then return out end

    local crafts = core.get_all_craft_recipes(item_id)
    if crafts then
        for _, cr in ipairs(crafts) do
            if cr.method == "normal" and type(cr.items) == "table" then
                local grid = {}
                local w = cr.width or 0
                if w == 0 then
                    local slot = 1
                    for k = 1, 9 do
                        if cr.items[k] and cr.items[k] ~= "" then
                            grid[slot] = cr.items[k]
                            slot = slot + 1
                            if slot > 9 then break end
                        end
                    end
                else
                    for k, itm in pairs(cr.items) do
                        if type(k) == "number" and itm and itm ~= "" then
                            local r = math.floor((k - 1) / w)
                            local c = (k - 1) % w
                            if r >= 0 and r < 3 and c >= 0 and c < 3 then
                                grid[r * 3 + c + 1] = itm
                            end
                        end
                    end
                end
                local sig = "craft:" .. tostring(cr.output) .. ":" .. table.concat({
                    grid[1] or "", grid[2] or "", grid[3] or "",
                    grid[4] or "", grid[5] or "", grid[6] or "",
                    grid[7] or "", grid[8] or "", grid[9] or "",
                }, "|")
                if not seen[sig] then
                    seen[sig] = true
                    local ost = ItemStack(cr.output or item_id)
                    out[#out + 1] = {
                        kind       = "craft",
                        title      = (w == 0) and "Shapeless Crafting" or "3x3 Crafting Table",
                        grid       = grid,
                        output_id  = ost:get_name(),
                        output_cnt = ost:get_count(),
                    }
                end
            end
        end
    end
    return out
end

local function build_recipe_panel_fs(recipes, rec_idx, selected, U)
    local fs = {}
    fs[#fs + 1] = "box[10.75,1.35;4.35,3.33;" .. U.BG_PANEL .. "]"

    if not recipes or #recipes == 0 then
        fs[#fs + 1] = "label[11.00,1.50;" .. core.colorize(U.TEXT_TITLE, "RECIPE") .. "]"
        if selected and string.find(selected.id or "", "train_bogie_", 1, true) then
            fs[#fs + 1] = "label[11.00,2.30;" .. core.colorize(U.TEXT_SUB, "Wrench-Cycled Variant.") .. "]"
            fs[#fs + 1] = "label[11.00,2.70;" .. core.colorize(U.TEXT_SUB, "Craft Standard Bogie &") .. "]"
            fs[#fs + 1] = "label[11.00,3.05;" .. core.colorize(U.TEXT_SUB, "Right-Click with Wrench!") .. "]"
        elseif selected and not core.registered_items[selected.id] then
            fs[#fs + 1] = "label[11.00,2.30;" .. core.colorize(U.TEXT_SUB, "Standalone-only item.") .. "]"
            fs[#fs + 1] = "label[11.00,2.70;" .. core.colorize(U.TEXT_SUB, "Kinetica integration is") .. "]"
            fs[#fs + 1] = "label[11.00,3.05;" .. core.colorize(U.TEXT_ACCENT, "active on this world!") .. "]"
        else
            fs[#fs + 1] = "label[11.00,2.45;" .. core.colorize(U.TEXT_SUB, "No direct craft recipe.") .. "]"
            fs[#fs + 1] = "label[11.00,2.85;" .. core.colorize(U.TEXT_SUB, "See description below") .. "]"
            fs[#fs + 1] = "label[11.00,3.20;" .. core.colorize(U.TEXT_SUB, "for details & usage!") .. "]"
        end
        return table.concat(fs)
    end

    local idx = math.max(1, math.min(#recipes, rec_idx or 1))
    local rec = recipes[idx]
    local hdr = rec.title .. ((#recipes > 1) and string.format(" (%d/%d)", idx, #recipes) or "")
    fs[#fs + 1] = "label[10.90,1.42;" .. core.colorize(U.TEXT_TITLE, core.formspec_escape(hdr)) .. "]"

    local gx0, gy0 = 10.90, 1.85
    local step, sz = 0.72, 0.66
    for row = 0, 2 do
        for col = 0, 2 do
            local sidx = row * 3 + col + 1
            local sx = gx0 + col * step
            local sy = gy0 + row * step
            fs[#fs + 1] = string.format("box[%.2f,%.2f;%.2f,%.2f;%s]", sx, sy, sz, sz, U.BG_SLOT)
            local raw_itm = rec.grid[sidx]
            if raw_itm and raw_itm ~= "" then
                local disp = resolve_display_item(raw_itm)
                if disp ~= "" then
                    fs[#fs + 1] = string.format("item_image[%.2f,%.2f;%.2f,%.2f;%s]",
                        sx + 0.03, sy + 0.03, sz - 0.06, sz - 0.06, core.formspec_escape(disp))
                end
                fs[#fs + 1] = string.format("tooltip[%.2f,%.2f;%.2f,%.2f;%s]",
                    sx, sy, sz, sz, core.formspec_escape(clean_item_label(raw_itm)))
            end
        end
    end

    fs[#fs + 1] = "label[13.20,2.78;" .. core.colorize(U.TEXT_ACCENT, "=>") .. "]"
    fs[#fs + 1] = string.format("box[13.85,2.52;0.92,0.92;%s]", U.BG_SLOT)
    if rec.output_id and rec.output_id ~= "" then
        fs[#fs + 1] = string.format("item_image[13.91,2.58;0.80,0.80;%s]", core.formspec_escape(rec.output_id))
        fs[#fs + 1] = string.format("tooltip[13.85,2.52;0.92,0.92;%s]",
            core.formspec_escape(clean_item_label(rec.output_id) .. " x" .. tostring(rec.output_cnt or 1)))
    end
    if (rec.output_cnt or 1) > 1 then
        fs[#fs + 1] = "label[14.42,3.18;" .. core.colorize(U.TEXT_NORM, "x" .. tostring(rec.output_cnt)) .. "]"
    end

    if #recipes > 1 then
        fs[#fs + 1] = "button[10.90,4.12;1.85,0.48;rec_prev;< Prev Recipe]"
        fs[#fs + 1] = "button[13.10,4.12;1.85,0.48;rec_next;Next Recipe >]"
    end

    return table.concat(fs)
end

-- ============================================================================
-- DYNAMIC TELEMETRY (Reflects live Luanti settings & active mod environment)
-- ============================================================================
local function get_dynamic_telemetry(selected)
    local lines = {}
    local walk_moving = core.settings:get_bool("kinetica_rails_walk_while_moving", true)
    local cam_modes   = core.settings:get_bool("kinetica_rails_enable_camera_modes", true)
    local drawbar     = core.settings:get_bool("kinetica_rails_enable_drawbar", true)
    local tlights     = core.settings:get_bool("kinetica_rails_enable_train_lights", true)
    local coupler_d   = tonumber(core.settings:get("kinetica_rails_coupler_max_dist")) or 8.0
    local walk_spd    = tonumber(core.settings:get("kinetica_rails_walk_speed")) or 3.2
    local id          = selected and selected.id or ""

    if string.find(id, "train_bogie", 1, true) then
        local vid = kinetica_rails.get_bogie_variant and kinetica_rails.get_bogie_variant(id) or "standard"
        local min_sp = kinetica_rails.get_bogie_min_span and kinetica_rails.get_bogie_min_span(vid) or 1.5
        lines[#lines + 1] = "• <b color=#1E1E1E>Min Carriage Span:</b> " .. tostring(min_sp * 2) .. " blocks"
        lines[#lines + 1] = "• <b color=#1E1E1E>Max Seats / Car:</b> 24 Cushions"
        lines[#lines + 1] = "• <b color=#1E1E1E>Dual-Bogie Wheelbase:</b> 2 - 12 blocks"
    elseif id == "kinetica_rails:train_station" then
        lines[#lines + 1] = "• <b color=#1E1E1E>Max Blocks / Car:</b> 384 blocks (radius 14)"
        lines[#lines + 1] = "• <b color=#1E1E1E>Max Coupled Cars:</b> 6 carriages"
        lines[#lines + 1] = "• <b color=#1E1E1E>Scan Range:</b> 36 blocks along track"
    elseif id == "kinetica_rails:train_controls" then
        lines[#lines + 1] = "• <b color=#1E1E1E>Cabin Walk (Moving):</b> " .. (walk_moving and "Enabled" or "Stopped Only") .. string.format(" (%.1f blk/s)", walk_spd)
        lines[#lines + 1] = "• <b color=#1E1E1E>Camera Modes (Aux1):</b> " .. (cam_modes and "Enabled (Cab / Outside)" or "Disabled")
        lines[#lines + 1] = "• <b color=#1E1E1E>Moving Train Lights:</b> " .. (tlights and "Enabled" or "Disabled")
    elseif id == "kinetica_rails:track_layer" then
        lines[#lines + 1] = "• <b color=#1E1E1E>Max Span:</b> 64 blocks per run"
        lines[#lines + 1] = "• <b color=#1E1E1E>Preview Ray Range:</b> 48 blocks"
        lines[#lines + 1] = "• <b color=#1E1E1E>Max Slope Grade:</b> 1:2 (cardinal N/S/E/W)"
    elseif id == "kinetica_rails:coupler" then
        lines[#lines + 1] = string.format("• <b color=#1E1E1E>Max Couple Distance:</b> %.1f blocks", coupler_d)
        lines[#lines + 1] = "• <b color=#1E1E1E>Live 3D Drawbar:</b> " .. (drawbar and "Enabled" or "Disabled")
    else
        lines[#lines + 1] = "• <b color=#1E1E1E>Version:</b> v" .. tostring(kinetica_rails.version or "0.8.8")
        lines[#lines + 1] = "• <b color=#1E1E1E>Mode:</b> " .. (C.has_kinetica and "Kinetica Integration Active" or "Standalone AdvTrains Mode")
    end

    return table.concat(lines, "\n")
end

-- ============================================================================
-- UI GENERATION & STATE MANAGEMENT (Exact Kinetica 3-Column Beveled Layout)
-- ============================================================================
local player_states = {}

core.register_on_leaveplayer(function(player)
    if player then player_states[player:get_player_name()] = nil end
end)

local function get_guide_formspec(pname)
    local state = player_states[pname] or { cat_idx = 1, item_idx = 1, rec_idx = 1 }
    local U     = CONFIG.UI_COLORS

    local cat_name = CATEGORIES[state.cat_idx] or CATEGORIES[1]
    local items    = GUIDE_PAGES[cat_name] or {}
    local selected = items[state.item_idx] or items[1]
    local recipes  = collect_recipes_for_item(selected.id)

    if state.rec_idx > math.max(1, #recipes) then state.rec_idx = 1 end

    local cat_list_str = table.concat(CATEGORIES, ",")
    local item_names = {}
    for _, itm in ipairs(items) do
        item_names[#item_names + 1] = core.formspec_escape(itm.name)
    end
    local item_list_str = table.concat(item_names, ",")

    local preview_id = selected.id
    if not core.registered_items[preview_id] then
        if selected.fallback_icon and core.registered_items[selected.fallback_icon] then
            preview_id = selected.fallback_icon
        else
            preview_id = CONFIG.ITEM_NAME
        end
    end

    local ht_body = string.format(
        "<global size=15 color=%s font=normal halign=left valign=top>" ..
        "<center><b color=%s size=19>%s</b></center>\n" ..
        "%s\n\n" ..
        "<b color=%s size=17>Dynamic Telemetry:</b>\n" ..
        "%s",
        U.TEXT_NORM,
        U.TEXT_TITLE, selected.name,
        selected.desc,
        U.TEXT_ACCENT,
        get_dynamic_telemetry(selected)
    )

    local fs = {
        "size[15.5,9.5]",
        "bgcolor[#00000000;false]",
        "box[0,0;15.5,9.5;" .. U.OUTLINE .. "]",
        "box[0.05,0.05;15.40,9.40;" .. U.BEVEL_HI .. "]",
        "box[0.10,0.10;15.35,9.35;" .. U.BEVEL_SH .. "]",
        "box[0.10,0.10;15.30,9.30;" .. U.BG_WINDOW .. "]",

        "box[0.15,0.15;15.20,0.85;" .. U.BG_HEADER .. "]",
        "box[0.15,0.98;15.20,0.04;" .. U.BEVEL_SH .. "]",
        "label[0.35,0.35;" .. core.colorize(U.TEXT_TITLE, "KINETICA: RAILS ENGINEERING GUIDE  —  TRAINS & RECIPES") .. "]",

        "style_type[button;bgcolor=#B8B8B8;textcolor=#1E1E1E;border=true]",

        -- Left: Categories
        "box[0.20,1.15;3.60,8.15;" .. U.BEVEL_SH .. "]",
        "box[0.23,1.18;3.54,8.09;" .. U.BG_CARD .. "]",
        "textlist[0.30,1.25;3.40,7.95;cat_list;" .. cat_list_str .. ";" .. state.cat_idx .. ";false]",

        -- Middle: Items
        "box[4.00,1.15;4.00,8.15;" .. U.BEVEL_SH .. "]",
        "box[4.03,1.18;3.94,8.09;" .. U.BG_CARD .. "]",
        "textlist[4.10,1.25;3.80,7.95;item_list;" .. item_list_str .. ";" .. state.item_idx .. ";false]",

        -- Right: Preview + Visual Recipe Panel + Description
        "box[8.20,1.15;7.10,8.15;" .. U.BEVEL_SH .. "]",
        "box[8.23,1.18;7.04,8.09;" .. U.BG_CARD .. "]",

        "box[8.40,1.35;2.20,2.20;" .. U.BG_PANEL .. "]",
        "item_image[8.55,1.50;1.90,1.90;" .. core.formspec_escape(preview_id) .. "]",
        "label[8.45,3.70;" .. core.colorize(U.TEXT_SUB, "Hover slots for") .. "]",
        "label[8.45,4.02;" .. core.colorize(U.TEXT_SUB, "ingredient names") .. "]",

        build_recipe_panel_fs(recipes, state.rec_idx, selected, U),

        "hypertext[8.40,4.82;6.70,4.35;item_desc;" .. core.formspec_escape(ht_body) .. "]",
    }

    return table.concat(fs)
end

local function show_guide(pname, cat_idx)
    if type(pname) == "userdata" and pname.get_player_name then
        pname = pname:get_player_name()
    end
    if not pname or pname == "" then return end
    if cat_idx then
        local st = player_states[pname] or { cat_idx = 1, item_idx = 1, rec_idx = 1 }
        st.cat_idx  = math.max(1, math.min(#CATEGORIES, tonumber(cat_idx) or 1))
        st.item_idx = 1
        st.rec_idx  = 1
        player_states[pname] = st
    end
    core.show_formspec(pname, "kinetica_rails:guide_ui", get_guide_formspec(pname))
end

kinetica_rails.show_guide = show_guide

core.register_on_player_receive_fields(function(player, formname, fields)
    if formname ~= "kinetica_rails:guide_ui" then return false end

    local pname = player:get_player_name()
    local state = player_states[pname] or { cat_idx = 1, item_idx = 1, rec_idx = 1 }
    local needs_update = false

    if fields.cat_list then
        local e = core.explode_textlist_event(fields.cat_list)
        if e.type == "CHG" then
            state.cat_idx  = e.index
            state.item_idx = 1
            state.rec_idx  = 1
            needs_update   = true
        end
    end

    if fields.item_list then
        local e = core.explode_textlist_event(fields.item_list)
        if e.type == "CHG" then
            state.item_idx = e.index
            state.rec_idx  = 1
            needs_update   = true
        end
    end

    if fields.rec_prev or fields.rec_next then
        local cat_name = CATEGORIES[state.cat_idx] or CATEGORIES[1]
        local items    = GUIDE_PAGES[cat_name] or {}
        local selected = items[state.item_idx] or items[1]
        local count    = #collect_recipes_for_item(selected.id)
        if count > 1 then
            if fields.rec_next then
                state.rec_idx = (state.rec_idx % count) + 1
            else
                state.rec_idx = ((state.rec_idx - 2) % count) + 1
            end
            needs_update = true
        end
    end

    if fields.quit then
        player_states[pname] = nil
    elseif needs_update then
        player_states[pname] = state
        show_guide(pname)
    end

    return true
end)

-- ============================================================================
-- REGISTER GUIDE BOOK ITEM, RECIPE & CHAT COMMAND
-- ============================================================================
core.register_craftitem(CONFIG.ITEM_NAME, {
    description     = "Kinetica: Rails Guide\nRead to learn about custom trains, controls & view recipes.",
    inventory_image = "kinetica_rails_guide_book.png",
    wield_image     = "kinetica_rails_guide_book.png",
    groups          = {book = 1, handy = 1},
    stack_max       = 1,
    on_use = function(itemstack, user)
        if user and user:is_player() then show_guide(user:get_player_name()) end
        return itemstack
    end,
    on_place = function(itemstack, placer)
        if placer and placer:is_player() then show_guide(placer:get_player_name()) end
        return itemstack
    end,
    on_secondary_use = function(itemstack, user)
        if user and user:is_player() then show_guide(user:get_player_name()) end
        return itemstack
    end,
})

local mat = C.get_craft_items()
local book_item = core.registered_items["mcl_books:book"] and "mcl_books:book"
    or (core.registered_items["default:book"] and "default:book" or mat.wood)
core.register_craft({
    type   = "shapeless",
    output = CONFIG.ITEM_NAME,
    recipe = {book_item, mat.alloy},
})

if CONFIG.ENABLE_CHAT_CMD then
    core.register_chatcommand(CONFIG.CHAT_CMD_NAME, {
        description = "Open the Kinetica: Rails Engineering Guide",
        func = function(name)
            show_guide(name)
            return true
        end,
    })
end
