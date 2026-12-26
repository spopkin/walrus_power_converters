-- Originally copied from kinetica/blocks/creative_motor.lua
-- added eu consumption, plus fixed up the formspec to make the presets work.
kinetica = kinetica or {}
industrialtest = industrialtest or {}

-- ============================================================================
-- TOP CONFIGURATION SECTION
-- ============================================================================
local CONFIG = {
    MAX_RPM                       = 96,       -- Slider range: -MAX_RPM (CCW) to +MAX_RPM (CW)
    DEFAULT_RPM                   = 16,       -- Initial speed when placed
    SOURCE_KU                     = 32768,    -- Full-power steam engine equivalent
    TIMER_INTERVAL                = 0.25,     -- Redstone polling & sync interval (seconds)
    ALLOW_VERTICAL_PLACEMENT      = true,
    INVERT_OUTPUT_SPIN            = false,    -- Flip true if connected shafts spin opposite to CW/CCW label
    INVERT_VISUAL_SHAFT_SPIN      = false,    -- Flip true if 3D output shaft stub spins opposite
    HIDE_INFOTEXT_WITHOUT_GLASSES = false,
    VOLTAGE                       = industrialtest.api.hvPowerFlow + 1,      --Accept from hv sources.
    EU_CAPACITY                   = 2*industrialtest.api.hvPowerFlow,       -- Internal energy buffer limit, since it's just an ic2 machine.
    CONVERSION_COST               = industrialtest.api.hvPowerFlow/64*0.25, -- ic2 eu/second per rpm.  Yes, those are mismatched time units.  Intended to pull equivalent to an hv solar array, since those are expensive. 

    TEX_FRONT                     = "kinetica_creative_motor_front.png",
    TEX_BACK                      = "kinetica_creative_motor_back.png",
    TEX_SIDE                      = "kinetica_creative_motor_side.png",

    IOCONFIG                      = "iiiiii", -- industrialtest cable sides.  Only recieves power from that mod, so all input.

}

local IDLE_NAME = "walrus_power_converters:electric_motor"
local FORM_NAME = "walrus_power_converters:electric_motor_ui"

local open_motor_pos_by_player = {}

-- ============================================================================
-- KINETICA API & SOLVER HOOKS
-- ============================================================================
local function is_creative_motor(name)
    if not name then return false end
    return name == IDLE_NAME or string.sub(name, 1, #IDLE_NAME + 1) == (IDLE_NAME .. "_")
end
kinetica.is_creative_motor = is_creative_motor

local function get_back_dir(param2)
    local d = core.facedir_to_dir(param2 or 0) or {x = 0, y = 0, z = 1}
    return {x = d.x, y = d.y, z = d.z}
end

local function get_front_dir(param2)
    local b = get_back_dir(param2)
    return {x = -b.x, y = -b.y, z = -b.z}
end

local orig_is_source_node = kinetica.is_source_node
function kinetica.is_source_node(name, pos)
    if is_creative_motor(name) then return true end
    if orig_is_source_node then return orig_is_source_node(name, pos) end
    return false
end

local orig_is_kinetic_node = kinetica.is_kinetic_node
function kinetica.is_kinetic_node(name)
    if is_creative_motor(name) then return true end
    if orig_is_kinetic_node then return orig_is_kinetic_node(name) end
    return false
end

local orig_has_axle_port = kinetica.has_axle_port
function kinetica.has_axle_port(node, dir, pos)
    if node and is_creative_motor(node.name) then
        local front = get_front_dir(node.param2)
        return (dir.x == front.x and dir.y == front.y and dir.z == front.z)
    end
    if orig_has_axle_port then return orig_has_axle_port(node, dir, pos) end
    return false
end

-- ============================================================================
-- HELPERS (REDSTONE, SPIN, 3D SHAFT ROTOR, NODEBOX & TILES)
-- ============================================================================
local function has_redstone_signal(pos)
    if mcl_redstone and mcl_redstone.get_power then
        local ok, pwr = pcall(mcl_redstone.get_power, vector.new(pos.x, pos.y, pos.z))
        if ok and type(pwr) == "number" and pwr > 0 then
            return true
        end
    end
    return false
end

local function clamp_signed_rpm(val)
    local v = math.floor((tonumber(val) or 0) + 0.5)
    return math.max(-CONFIG.MAX_RPM, math.min(CONFIG.MAX_RPM, v))
end

local function get_net_spin_for_signed_rpm(param2, signed_rpm)
    local user_spin = (signed_rpm < 0) and -1 or 1
    local front = get_front_dir(param2)
    local axis_sign = front.x + front.y + front.z
    if axis_sign == 0 then axis_sign = 1 end

    local net_spin = (user_spin * axis_sign) * (CONFIG.INVERT_OUTPUT_SPIN and -1 or 1)
    return (net_spin >= 0) and 1 or -1
end

local function sync_motor_3d_shaft(pos, param2, is_active, abs_rpm, net_spin)
    if not (kinetica.rotors and kinetica.rotors.sync_stubs and kinetica.rotors.dir_to_face_tag) then
        return
    end
    local fdir     = get_front_dir(param2)
    local face_tag = kinetica.rotors.dir_to_face_tag(fdir)
    local vis_spin = (is_active and abs_rpm > 0) and (CONFIG.INVERT_VISUAL_SHAFT_SPIN and -net_spin or net_spin) or 0
    kinetica.rotors.sync_stubs(pos, IDLE_NAME, {
        { face = face_tag, rpm = is_active and abs_rpm or 0, spin = vis_spin },
    })
end

-- Recessed front flange (-7/16) so the 3D rotating output shaft stub protrudes cleanly!
local MOTOR_NODEBOX = {
    type = "fixed",
    fixed = {
        {-8/16, -8/16, -7/16,  8/16,  8/16, -4/16}, -- Front output flange (-Z, recessed 1px for 3D shaft)
        {-5/16, -5/16, -4/16,  5/16,  5/16, -3/16}, -- Recessed crimson collar
        {-7/16, -7/16, -3/16,  7/16,  7/16,  5/16}, -- Main charcoal & crimson body
        {-8/16, -8/16,  5/16,  8/16,  8/16,  8/16}, -- Rear gold-trimmed endcap (+Z)
    },
}

local FULL_SELECTION_BOX = {
    type = "fixed",
    fixed = {-8/16, -8/16, -8/16, 8/16, 8/16, 8/16},
}

local function build_motor_tiles()
    local s = CONFIG.TEX_SIDE
    return {
        s .. "^[transformFY",   -- +Y
        s,                      -- -Y
        s .. "^[transformR90",  -- +X
        s .. "^[transformR270", -- -X
        CONFIG.TEX_BACK,        -- +Z (back)
        CONFIG.TEX_FRONT,       -- -Z (front output shaft port)
    }
end

-- ============================================================================
-- TELEMETRY & STATE SYNC
-- ============================================================================
local function format_motor_glasses_info(pos, node)
    local meta       = core.get_meta(pos)
    local signed_rpm = meta:get_int("target_signed_rpm")
    local abs_rpm    = math.abs(signed_rpm)
    local rs_mode    = meta:get_int("rs_pause_mode")
    local rs_paused  = (rs_mode == 1) and has_redstone_signal(pos)
    local active     = (abs_rpm > 0) and (not rs_paused)
    local dir_lbl    = (signed_rpm < 0) and "CCW" or "CW"

    local state_str = "STOPPED (0 RPM)"
    if rs_paused then
        state_str = "PAUSED BY REDSTONE"
    elseif active then
        state_str = "ACTIVE (INFINITE POWER)"
    end

    local T = kinetica.api and kinetica.api.telemetry
    if not T then return "" end

    return table.concat({
        "┌─ ENGINEER'S GLASSES ──────────────",
        "│  Machine: Creative Motor",
        "│  ● STATE: " .. state_str,
        "├─ ELECTRIC MOTOR ----──────────────",
        T.kv_row("Output Speed", string.format("%d RPM (%s)", active and abs_rpm or 0, dir_lbl)),
        T.kv_row("Power Output", active and string.format("%d KU", CONFIG.SOURCE_KU) or "0 KU"),
        T.kv_row("Energy Cost", active and "TODO" or "0 EU/s"),
        T.kv_row("Redstone",     (rs_mode == 1) and "Pause on Signal" or "Ignore"),
        "│  Tip: Right-Click for Speed Slider",
        "└───────────────────────────────────",
    }, "\n")
end

if kinetica.api and kinetica.api.telemetry then
    kinetica.api.telemetry.register_formatter(IDLE_NAME, format_motor_glasses_info)
end

local function push_motor_network_update(pos, param2)
    if kinetica.api and kinetica.api.network and kinetica.api.network.update then
        kinetica.api.network.update(pos)
        local front_pos = vector.add(pos, get_front_dir(param2))
        if kinetica.is_kinetic_node and kinetica.is_kinetic_node(core.get_node(front_pos).name) then
            kinetica.api.network.update(front_pos)
        end
    end
end

local function sync_creative_motor(pos, trigger_network)
    local node = core.get_node(pos)
    if not is_creative_motor(node.name) then return false end

    if node.name ~= IDLE_NAME then
        core.swap_node(pos, {name = IDLE_NAME, param2 = node.param2})
        node = core.get_node(pos)
    end

    local meta       = core.get_meta(pos)
    local signed_rpm = clamp_signed_rpm(meta:get_int("target_signed_rpm"))
    local abs_rpm    = math.abs(signed_rpm)
    local rs_mode    = meta:get_int("rs_pause_mode")
    local rs_paused  = (rs_mode == 1) and has_redstone_signal(pos)
    local power_req  = abs_rpm * CONFIG.CONVERSION_COST / CONFIG.TIMER_INTERVAL
    local current_pwr = meta:get_int("industrialtest.powerAmount") 
    local has_pwr    = power_req <= current_pwr
    local is_active  = (abs_rpm > 0) and (not rs_paused) and has_pwr

    local prev_active = (meta:get_int("source_active") == 1)
    local prev_rpm    = meta:get_float("source_rpm")
    local prev_spin   = meta:get_int("source_spin")

    local net_spin = get_net_spin_for_signed_rpm(node.param2, signed_rpm)

    if is_active then
        meta:set_int("source_active", 1)
        meta:set_int("source_ku",     CONFIG.SOURCE_KU)
        meta:set_float("source_rpm",  abs_rpm)
        meta:set_int("source_spin",   net_spin)
        meta:set_int("local_spin",    net_spin)
        meta:set_int("network_overstressed", 0)
	industrialtest.api.addPower(meta, -power_req)
    else
        meta:set_int("source_active", 0)
        meta:set_int("source_ku",     0)
        meta:set_float("source_rpm",  0)
    end

    sync_motor_3d_shaft(pos, node.param2, is_active, abs_rpm, net_spin)

    if not CONFIG.HIDE_INFOTEXT_WITHOUT_GLASSES then
        local dir_lbl = (signed_rpm < 0) and "CCW" or "CW"
        if rs_paused then
            meta:set_string("infotext", string.format("Electric Motor: PAUSED BY REDSTONE (Set: %d RPM %s | R-Click: Menu)", abs_rpm, dir_lbl))
        elseif is_active then
            meta:set_string("infotext", string.format("Electric Motor: ACTIVE (" .. CONFIG.SOURCE_KU .. " KU @ %d RPM %s | R-Click: Speed Slider)", abs_rpm, dir_lbl))
        else
            meta:set_string("infotext", "Electric Motor: STOPPED (0 RPM | R-Click: Speed Slider)")
        end
    end
    meta:set_string("glasses_info", format_motor_glasses_info(pos, node))

    local changed = (prev_active ~= is_active) or (math.abs(prev_rpm - (is_active and abs_rpm or 0)) > 0.01) or (prev_spin ~= net_spin)
    if trigger_network or changed then
        push_motor_network_update(pos, node.param2)
    end

    local timer = core.get_node_timer(pos)
    if (rs_mode == 1 or is_active) and not timer:is_started() then
        timer:start(CONFIG.TIMER_INTERVAL)
    end
    return is_active
end

function kinetica.refresh_creative_motor(pos, node)
    return sync_creative_motor(pos, false)
end

-- ============================================================================
-- MINECLONIA-STYLED SPEED SLIDER UI
-- ============================================================================
local function build_motor_formspec(pos)
    local meta       = core.get_meta(pos)
    local signed_rpm = clamp_signed_rpm(meta:get_int("target_signed_rpm"))
    local abs_rpm    = math.abs(signed_rpm)
    local rs_mode    = meta:get_int("rs_pause_mode")
    local rs_paused  = (rs_mode == 1) and has_redstone_signal(pos)
    local slider_val = signed_rpm + CONFIG.MAX_RPM
    local max_span   = CONFIG.MAX_RPM * 2

    local dir_txt, status_col
    if rs_paused then
        dir_txt    = "PAUSED (REDSTONE)"
        status_col = "#B71C1C"
    elseif signed_rpm == 0 then
        dir_txt    = "STOPPED"
        status_col = "#555555"
    elseif signed_rpm > 0 then
        dir_txt    = "CLOCKWISE (CW)"
        status_col = "#B71C1C"
    else
        dir_txt    = "COUNTER-CLOCKWISE (CCW)"
        status_col = "#9A6B00"
    end

    local rs_label = (rs_mode == 1) and "RS: Pause on Signal" or "RS: Ignore Redstone"
    local immediate_draw = math.abs(CONFIG.CONVERSION_COST * signed_rpm)
    local stored = meta:get_int("industrialtest.powerAmount") 

    local fs = {
        "formspec_version[4]",
        "size[10.2,6.4]",
        "bgcolor[#C6C6C6;false]",
        "style_type[label;textcolor=#222222]",
        "style_type[button;bgimg=;bgcolor=#D8D8D8;bgcolor_hovered=#E8E8E8;textcolor=#1A1A1A]",

        "box[0.0,0.0;10.2,0.85;#22242A]",
        "label[0.35,0.42;" .. core.colorize("#F5C542", "ELECTRIC MOTOR") .. "]",
        "label[3.35,0.42;" .. core.colorize("#FF4C5C", "EU DRAW: " .. string.format("%d", immediate_draw) .. " EU/s") .. "]",
        "label[5.35,0.42;" .. core.colorize("#FF4C5C", "EU: " .. string.format("%d", stored) .. " EU") .. "]",
        "label[7.35,0.42;" .. core.colorize("#FF4C5C", "POWER: " .. CONFIG.SOURCE_KU .. " KU") .. "]",

        "box[0.35,1.05;9.5,1.05;#EAEAEA]",
        "label[0.6,1.42;" .. core.colorize("#111111", string.format("Speed:  %d RPM", abs_rpm)) .. "]",
        "label[0.6,1.82;" .. core.colorize(status_col, "State:  " .. dir_txt) .. "]",
        "button[7.15,1.22;2.45,0.7;btn_reverse;Reverse CW/CCW]",

        "label[0.35,2.35;" .. core.colorize("#333333", string.format("-%d CCW", CONFIG.MAX_RPM)) .. "]",
        "label[4.85,2.35;" .. core.colorize("#333333", "0") .. "]",
        "label[8.55,2.35;" .. core.colorize("#333333", string.format("+%d CW", CONFIG.MAX_RPM)) .. "]",
        string.format("scrollbaroptions[min=0;max=%d;smallstep=1;largestep=16;thumbsize=32]", max_span),
        string.format("scrollbar[0.35,2.6;9.5,0.55;horizontal;rpm_slider;%d]", slider_val),

        "button[0.35,3.4;1.2,0.65;step_m64;-64]",
        "button[1.65,3.4;1.2,0.65;step_m16;-16]",
        "button[2.95,3.4;1.1,0.65;step_m1;-1]",
        "style[btn_stop;bgcolor=#D32F2F;bgcolor_hovered=#E53935;textcolor=#FFFFFF]",
        "button[4.15,3.4;1.9,0.65;btn_stop;STOP (0)]",
        "button[6.15,3.4;1.1,0.65;step_p1;+1]",
        "button[7.35,3.4;1.2,0.65;step_p16;+16]",
        "button[8.65,3.4;1.2,0.65;step_p64;+64]",

        "label[0.35,4.3;Quick Presets:]",
        "button[0.35,4.55;1.45,0.65;pre_16;16 RPM]",
        "button[1.96,4.55;1.45,0.65;pre_32;32 RPM]",
        "button[3.57,4.55;1.45,0.65;pre_64;64 RPM]",
        "button[5.18,4.55;1.45,0.65;pre_96;96 RPM]",

        "button[0.35,5.45;4.5,0.7;btn_rs_toggle;" .. core.formspec_escape(rs_label) .. "]",
        "button_exit[7.85,5.45;2.0,0.7;btn_close;Done]",
    }
    return table.concat(fs)
end

local function show_motor_ui(player, pos)
    local pname = player:get_player_name()
    open_motor_pos_by_player[pname] = vector.new(pos.x, pos.y, pos.z)
    core.show_formspec(pname, FORM_NAME, build_motor_formspec(pos))
end

core.register_on_player_receive_fields(function(player, formname, fields)
    if formname ~= FORM_NAME then return false end
    local pname = player:get_player_name()
    local pos   = open_motor_pos_by_player[pname]

    if fields.quit then
        open_motor_pos_by_player[pname] = nil
        return true
    end

    for k,v in pairs(fields) do
	core.chat_send_all("submitted form: " .. k .. "val " .. v)
    end

    if not pos or not is_creative_motor(core.get_node(pos).name) then
        open_motor_pos_by_player[pname] = nil
        return true
    end

    if core.is_protected(pos, pname) then
        core.record_protection_violation(pos, pname)
        return true
    end

    local meta = core.get_meta(pos)
    local cur  = clamp_signed_rpm(meta:get_int("target_signed_rpm"))
    local new_val = cur
    local changed = false

    if fields.rpm_slider then
        local ev = core.explode_scrollbar_event(fields.rpm_slider)
        if ev and ev.type == "CHG" then
            new_val = clamp_signed_rpm(ev.value - CONFIG.MAX_RPM)
            changed = (new_val ~= cur)
        end
    end
    -- process buttons afte the slider, even if the slider was sent.
    -- necessary because the form sends the slider after button presses and will clobber the buttons.
    if fields.btn_stop then
        new_val = 0; changed = true
    elseif fields.btn_reverse then
        new_val = -cur; changed = true
    elseif fields.step_m64 then new_val = clamp_signed_rpm(cur - 64); changed = true
    elseif fields.step_m16 then new_val = clamp_signed_rpm(cur - 16); changed = true
    elseif fields.step_m1  then new_val = clamp_signed_rpm(cur - 1);  changed = true
    elseif fields.step_p1  then new_val = clamp_signed_rpm(cur + 1);  changed = true
    elseif fields.step_p16 then new_val = clamp_signed_rpm(cur + 16); changed = true
    elseif fields.step_p64 then new_val = clamp_signed_rpm(cur + 64); changed = true
    elseif fields.btn_rs_toggle then
        local next_rs = (meta:get_int("rs_pause_mode") == 1) and 0 or 1
        meta:set_int("rs_pause_mode", next_rs)
        changed = true
    else
        local presets = {
            pre_16 = 16, pre_32 = 32, pre_64 = 64, pre_96 = 96,
        }
        for key, mag in pairs(presets) do
            if fields[key] then
                local sign = (cur < 0) and -1 or 1
                new_val = clamp_signed_rpm(sign * mag)
                changed = true
                break
            end
        end
    end

    if changed then
        meta:set_int("target_signed_rpm", new_val)
        sync_creative_motor(pos, true)
        if kinetica.api and kinetica.api.sound then
            kinetica.api.sound.play_once("default_place_node_hard", {pos = pos, gain = 0.35, pitch = 1.15, max_hear_distance = 10})
        end
        show_motor_ui(player, pos)
    end
    return true
end)

core.register_on_leaveplayer(function(player)
    open_motor_pos_by_player[player:get_player_name()] = nil
end)

-- ============================================================================
-- PLACEMENT, TIMER & NODE REGISTRATION (SINGLE NODE + 3D ROTATING SHAFT)
-- ============================================================================
local function look_to_unit_dir(placer, allow_vertical)
    local look = placer and placer:get_look_dir() or {x = 0, y = 0, z = 1}
    local ax, ay, az = math.abs(look.x), math.abs(look.y), math.abs(look.z)
    if allow_vertical and ay > ax and ay > az then
        return {x = 0, y = (look.y > 0) and 1 or -1, z = 0}
    elseif ax >= az then
        return {x = (look.x > 0) and 1 or -1, y = 0, z = 0}
    else
        return {x = 0, y = 0, z = (look.z > 0) and 1 or -1}
    end
end

local function place_creative_motor(itemstack, placer, pointed_thing)
    if pointed_thing.type ~= "node" then return itemstack end
    local under_pos  = pointed_thing.under
    local under_node = core.get_node(under_pos)
    local under_def  = core.registered_nodes[under_node.name]
    local sneaking   = placer and placer:is_player() and placer:get_player_control().sneak

    if under_def and under_def.on_rightclick and not sneaking then
        return under_def.on_rightclick(under_pos, under_node, placer, itemstack, pointed_thing) or itemstack
    end

    local ldir   = look_to_unit_dir(placer, CONFIG.ALLOW_VERTICAL_PLACEMENT)
    local back_d = sneaking and {x = -ldir.x, y = -ldir.y, z = -ldir.z} or ldir
    local param2 = core.dir_to_facedir(back_d, CONFIG.ALLOW_VERTICAL_PLACEMENT)

    local placed_stack, final_pos = core.item_place_node(itemstack, placer, pointed_thing, param2)
    if final_pos then
        local meta = core.get_meta(final_pos)
        meta:set_int("target_signed_rpm", CONFIG.DEFAULT_RPM)
        meta:set_int("rs_pause_mode", 0)
        sync_creative_motor(final_pos, true)
    end
    return placed_stack
end

local function on_motor_rightclick(pos, node, clicker, itemstack, pointed_thing)
    if not clicker or not clicker:is_player() then return itemstack end
    local pname = clicker:get_player_name()
    if core.is_protected(pos, pname) then
        core.record_protection_violation(pos, pname)
        return itemstack
    end
    show_motor_ui(clicker, pos)
    return itemstack
end

local function motor_timer(pos, elapsed)
    local node = core.get_node(pos)
    if not is_creative_motor(node.name) then return false end
    local meta = core.get_meta(pos)
    local now  = math.floor(core.get_gametime())
    local need_keepalive = (meta:get_int("source_active") == 1) and (now >= meta:get_int("last_net_push") + 1)
    if need_keepalive then
        meta:set_int("last_net_push", now)
    end
    sync_creative_motor(pos, need_keepalive)
    return (meta:get_int("rs_pause_mode") == 1) or (meta:get_int("source_active") == 1)
end

local function configure_power_network(pos)
	local connections=industrialtest.api.getConnections(pos)
	for _,conn in ipairs(connections) do
		local connectionMeta=minetest.get_meta(conn)
		if industrialtest.api.isNetworkMaster(connectionMeta) then
			industrialtest.api.createNetworkMapForNode(conn)
			local def=minetest.get_node(conn)
			-- Support for bare definitions that don't use industrialtest pseudo-OOP
			minetest.get_node_timer(conn):start(industrialtest.config.updateDelay)
		else
			local def=minetest.registered_nodes[minetest.get_node(conn).name]
			if def.groups._industrialtest_cable then
				local networks=industrialtest.api.isAttachedToNetwork(connectionMeta)
				if networks then
					for _,network in ipairs(networks) do
						industrialtest.api.createNetworkMapForNode(network)
						-- Support for bare definitions that don't use industrialtest pseudo-OOP
						minetest.get_node_timer(network):start(industrialtest.config.updateDelay)
					end -- end for
				end --end if networks
			end --end if def.groups
		end --end else
	end --end for
end

local sound_metal = (mcl_sounds and mcl_sounds.node_sound_metal_defaults)
    and mcl_sounds.node_sound_metal_defaults() or nil

core.register_node(IDLE_NAME, {
    description           = string.format("Electric Motor (Convert ic2 EU to Kinetica KU/rpm | Up to %d/%d KU/rpm | Right-Click for Speed Slider)", CONFIG.SOURCE_KU, CONFIG.MAX_RPM),
    drawtype              = "nodebox",
    node_box              = MOTOR_NODEBOX,
    selection_box         = FULL_SELECTION_BOX,
    collision_box         = FULL_SELECTION_BOX,
    paramtype             = "light",
    paramtype2            = "facedir",
    sunlight_propagates   = true,
    is_ground_content     = false,
    light_source          = 6,
    drop                  = IDLE_NAME,
    tiles                 = build_motor_tiles(),
    groups                = {handy = 1, pickaxey = 1, axey = 1, rotational_source = 1, kinetica_creative_motor = 1, _industrialtest_hasPowerInput = 1},
    _mcl_hardness         = 3.0,
    _mcl_blast_resistance = 6.0,
    sounds                = sound_metal,
    on_place              = place_creative_motor,
    on_rightclick         = on_motor_rightclick,
    on_construct = function(pos)
        local meta = core.get_meta(pos)
        if meta:get_int("target_signed_rpm") == 0 then
            meta:set_int("target_signed_rpm", CONFIG.DEFAULT_RPM)
        end
        sync_creative_motor(pos, false)

	industrialtest.api.addPowerStorage(meta,CONFIG.EU_CAPACITY,CONFIG.VOLTAGE,CONFIG.IOCONFIG)
	industrialtest.api.createNetworkMapForNode(pos)
    end,
    on_destruct = function(pos)
        if kinetica.rotors then kinetica.rotors.clear(pos) end
    end,
    after_dig_node = function(pos, oldnode)
        if kinetica.rotors then kinetica.rotors.clear(pos) end
        if kinetica.api and kinetica.api.network and kinetica.api.network.schedule_update then
            local front_pos = vector.add(pos, get_front_dir(oldnode.param2))
            kinetica.api.network.schedule_update(front_pos)
            kinetica.api.network.schedule_update(pos)
        end
    end,
    on_timer = motor_timer,
})

minetest.register_craft({
        type="shaped",
        output=IDLE_NAME,
        recipe={
                {"industrialtest:insulated_copper_cable","industrialtest:insulated_copper_cable","industrialtest:insulated_copper_cable"},
                {"industrialtest:electronic_circuit","group:mechanical_bearing","kinetica:shaft"},
                {"industrialtest:insulated_copper_cable","industrialtest:insulated_copper_cable","industrialtest:insulated_copper_cable"}
        }
})


-- we don't need to register our own lbm, as we just use the same group as the kinetica creative motor anyway.
--[[
core.register_lbm({
    label             = "Wake power converter Motors & 3D shafts on chunk load",
    name              = "walrus_power_converters:wake_creative_motors_lbm",
    nodenames         = {"group:kinetica_creative_motor"},
    run_at_every_load = true,
    action = function(pos)
        sync_creative_motor(pos, true)
    end,
})
]]
