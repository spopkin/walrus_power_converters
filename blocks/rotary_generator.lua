-- This file uses some code from Industrialtest and some that was AI-generated based on Kinetica.
-- The AI parts were initially based on Kinetica's mechanical_bearing block,
-- while the parts based on Industrialtest were originally copied from its power_storage machine.
-- For the AI parts, the model used was Ornith-1.5-9B-GGUF, running locally.
-- Each section has a comment specifying where it came from initially, before any hand-tweaks were made.


--------------------------------------------------------------------------------
-- ORIGINAL COPYRIGHT NOTICE FROM INDUSTRIALTEST
--------------------------------------------------------------------------------
-- IndustrialTest
-- Copyright (C) 2023 mrkubax10

-- This program is free software: you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation, either version 3 of the License, or
-- (at your option) any later version.

-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.

-- You should have received a copy of the GNU General Public License
-- along with this program.  If not, see <http://www.gnu.org/licenses/>.


--------------------------------------------------------------------------------
-- Hand written variables
--------------------------------------------------------------------------------
kinetica = kinetica or {}
industrialtest = industrialtest or {}
walrus_power_converters = walrus_power_converters or {}

-- The configs are balanced to these numbers.  Intended to equate to a single, phase 2 steam engine.
local intended_rpm = 64
local ku_at_intended_rpm = 32768
local eu_at_intended_rpm = industrialtest.api.hvPowerFlow
local eu_per_rpm_base = eu_at_intended_rpm / intended_rpm
local efficiency = 0.95

local target_ku_per_rpm_coefficient = ku_at_intended_rpm / intended_rpm

--------------------------------------------------------------------------------
-- Kinetica spin variables
--------------------------------------------------------------------------------
local CONFIG = {
	NODE_NAME = "walrus_power_converters:rotary_generator",
	TEX_SIDE = "walrus_power_converters_generator_side.png",
	TEX_BACK = "walrus_power_converters_generator_back.png",
	TEX_FRONT = "walrus_power_converters_generator_front.png",
	MIN_RPM                       = 2,
	BASE_KU_PER_RPM               = target_ku_per_rpm_coefficient,  -- Create-style KU/RPM base stress.  4 on mechanical bearing
	MIN_BASE_KU                   = 16,
	KU_PER_ATTACHED_BLOCK         = 1,
	KU_PER_ACTIVE_ACTOR           = 16,    -- Extra stress per mounted Drill/Saw.  Possibly unnecessary now?
	MAX_CONTRAPTION_BLOCKS        = 2048,
	VISUAL_SPEED_MULT             = 0.10,  -- Radians/sec per RPM
	INVERT_VISUAL_SPIN            = false,
	INVERT_BACK_OVERLAY           = false,
	NEAR_INITIAL_TOLERANCE_RAD    = 0.14,  -- ~8 degrees for "Only Place near Initial Angle"
	TICK_INTERVAL                 = 0.25,
	ALLOW_VERTICAL_PLACEMENT      = true,
	HIDE_INFOTEXT_WITHOUT_GLASSES = false,

}

local WORLD_IDLE_NAME = CONFIG.NODE_NAME .. "_IDLE"        -- spinning clockwise
local IDLE_NAME       = CONFIG.NODE_NAME         -- spinning clockwise
local ACT_CW          = CONFIG.NODE_NAME .. "_active_cw"        -- spinning clockwise
local ACT_CCW         = CONFIG.NODE_NAME .. "_active_ccw"      -- spinning counter-clockwise

-- Some calculations I added that will be used further down.
local tick_rate_multiplier = CONFIG.TICK_INTERVAL / industrialtest.config.updateDelay
local eu_per_rpm_coefficient = eu_per_rpm_base * tick_rate_multiplier * efficiency


--------------------------------------------------------------------------------
-- Kinetica functions
--------------------------------------------------------------------------------
-- Anim tiers: lower RPM -> longer, slower animation (creates the sense of
-- "spinning slower"). Mirrors kinetica.api.registration.ANIM_TIERS ordering.
local ANIM_TIERS = {
    { name = "crawl",  max_rpm = 5,     length = 0.85 },
    { name = "slow",   max_rpm = 15,    length = 0.48 },
    { name = "medium", max_rpm = 63,    length = 0.24 },
    { name = "fast",   max_rpm = 255,   length = 0.11 },
    { name = "hyper",  max_rpm = 1024,  length = 0.05 },
    { name = "ultra",  max_rpm = 10000, length = 0.03 },
}

local function set_generator_idle(pos, node, reason_text)
    node = node or core.get_node(pos)
    local meta = core.get_meta(pos)

    if node.name ~= WORLD_IDLE_NAME then
        core.swap_node(pos, {name = WORLD_IDLE_NAME, param2 = node.param2})
        node = core.get_node(pos)
    end

    meta:set_float("rpm", 0)
    meta:set_int("spin_dir", 0)
    meta:set_int("network_supply_ku", 0)
    meta:set_int("rotational_power", 0)
    meta:set_int("machine_demand_ku", 0)
    meta:set_int("lit_until", math.max(meta:get_int("lit_until"), math.floor(core.get_gametime()) + 1))

    if reason_text and not CONFIG.HIDE_INFotext_without_glasses then
        meta:set_string("infotext", reason_text)
    end
    walrus_power_converters.rotary_generator:updateFormspec(pos)
end


--------------------------------------------------------------------------------
-- My generate_eu functions.  Hand-written.
--------------------------------------------------------------------------------
-- NOTE: these are per-kinetica tick, in spite of being industrialtest power and
-- this means that the tick_rate_multiplier has to be divided out to get the
-- power per industrialtest tick.
local function calculate_eu(rpm)
    return rpm * eu_per_rpm_coefficient
end
local function generate_eu(pos, meta, rpm)
    local produced = calculate_eu(rpm)

    industrialtest.api.addPower(meta, produced)
    walrus_power_converters.rotary_generator:updateFormspec(pos)
end

--------------------------------------------------------------------------------
-- Kinetica helper functions
--------------------------------------------------------------------------------
local function has_redstone_lock(pos)
    local mcl_redstone = kinetica.api and kinetica.api.redstone
    if mcl_redstone and mcl_redstone.get_power then
        local ok, pwr = pcall(mcl_redstone.get_power, vector.new(pos.x, pos.y, pos.z))
        if ok and type(pwr) == "number" and pwr > 0 then return true end
    end
    return false
end

local function get_back_dir(param2)
    local d = core.facedir_to_dir(param2 or 0) or {x = 0, y = 0, z = 1}
    return {x = d.x, y = d.y, z = d.z}
end

local function get_front_dir(param2)
    local b = get_back_dir(param2)
    return {x = -b.x, y = -b.y, z = -b.z}
end

local function get_anim_tier_name(rpm)
    local clamped = math.min(CONFIG.MAX_RPM_CAP or 512, math.max(0, rpm or 0))
    for _, tier in ipairs(ANIM_TIERS) do
        if clamped <= tier.max_rpm then return tier.name end
    end
    return ANIM_TIERS[#ANIM_TIERS].name
end


local function get_target_node_name(is_active, rpm, spin_dir, param2)
	local IDLE_NAME = CONFIG.NODE_NAME
	if not is_active or not rpm or rpm < CONFIG.MIN_RPM then
		return WORLD_IDLE_NAME
	end
	local back = get_back_dir(param2)
	local axis_sign = back.x + back.y + back.z
	if axis_sign == 0 then axis_sign = 1 end
	local vis = (spin_dir * axis_sign >= 0) and 1 or -1
	if CONFIG.INVERT_VISUAL_SPIN then vis = -vis end
	local dir_tag = (vis >= 0) and "cw" or "ccw"
	local tier_name = get_anim_tier_name(rpm)
	local cand = IDLE_NAME .. "_" .. tier_name .. "_" .. dir_tag 
	return core.registered_nodes[cand] and cand or (IDLE_NAME .. "_active_" .. dir_tag)
end


local function wake_generator(pos, node, rpm, spin_dir, demand_ku, avail_ku, supply_ku)
    node = node or core.get_node(pos)
    local meta = core.get_meta(pos)

    if has_redstone_lock(pos) or not rpm or rpm < CONFIG.MIN_RPM then
        set_generator_idle(pos, node)
        return
    end

    local sdir = (spin_dir and spin_dir ~= 0) and spin_dir or 1
    meta:set_float("rpm", rpm)
    meta:set_int("spin_dir", sdir)
    if supply_ku then meta:set_int("network_supply_ku", supply_ku) end
    if avail_ku  then meta:set_int("rotational_power", avail_ku) end
    if demand_ku then meta:set_int("machine_demand_ku", demand_ku) end
    meta:set_int("lit_until", math.max(meta:get_int("lit_until"), math.floor(core.get_gametime()) + 2))

    local target_node = get_target_node_name(true, rpm, sdir, node.param2)
    if node.name ~= target_node then
        core.swap_node(pos, {name = target_node, param2 = node.param2})
        node = core.get_node(pos)
    end

    local timer = core.get_node_timer(pos)
    if not timer:is_started() then timer:start(CONFIG.TICK_INTERVAL) end

    generate_eu(pos,meta,rpm)
end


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

--------------------------------------------------------------------------------
-- Industrialtest getFormspec, with a number of modifications.
--------------------------------------------------------------------------------
local function getFormspec(self,pos)
        local parentFormspec=industrialtest.ElectricMachine.getFormspec(self,pos)
        local meta=minetest.get_meta(pos)
        local charged=meta:get_int("industrialtest.powerAmount")/meta:get_int("industrialtest.powerCapacity")
	local def=minetest.registered_nodes[minetest.get_node(pos).name] or {}
	local rpm=meta:get_float("rpm")
	local ku_demand=meta:get_float("machine_demand_ku")
	--we have to divide the tick rate back out, as calculate_eu is per-kinetica-tick
	local eu_calculation=calculate_eu(rpm)/tick_rate_multiplier
        local formspec={
                "label[0.9,3.4;".. string.format("RPM %d", rpm) .."]",
                "label[0.9,3.9;".. string.format("KU Consumption %d", ku_demand) .."]",
                "label[0.9,4.5;".. string.format("EU Generation %d", eu_calculation) .."]",
                self.createPowerIndicatorWidget(charged,9,1),
                "listring[context;charged]",
                "listring[context;discharged]"
        }
        return parentFormspec..table.concat(formspec,"")
end

local function onConstruct(self,pos)
	local def=minetest.registered_nodes[minetest.get_node(pos).name] or {}
        industrialtest.ElectricMachine.onConstruct(self,pos)
	def.groups["rotary_generator"]=1
end


--------------------------------------------------------------------------------
-- Kinetica nodebox
--------------------------------------------------------------------------------
local idle_nodebox = {
    type = "fixed",
    fixed = {
        {-8/16, -8/16, -3/16,  8/16,  8/16,  8/16}, -- Main housing (+Z back)
        {-6/16, -6/16, -5/16,  6/16,  6/16, -3/16}, -- Recessed bearing collar
        {-8/16, -8/16, -8/16,  8/16,  8/16, -5/16}, -- Front turntable plate (-Z front)
    },
}


--------------------------------------------------------------------------------
-- Industrialtest psuedo-OOP and registration
--------------------------------------------------------------------------------
walrus_power_converters.rotary_generator=industrialtest.internal.derive(industrialtest.PowerStorage,{
	name=CONFIG.NODE_NAME,
	description="Rotary Generator",
	tiles = build_motor_tiles(),
	getFormspec = getFormspec,
	sounds="metal",
	requiresWrench=false,
	storageLists = {},
	capacity=4*industrialtest.api.hvPowerFlow,
	flow=industrialtest.api.hvPowerFlow,
	onConstruct = onConstruct,
})

walrus_power_converters.rotary_generator:register()

--------------------------------------------------------------------------------
-- Kinetica ku calculation, rotary machine registration, and LBM
--------------------------------------------------------------------------------
local function get_demand_ku(rpm, pos, node)
    if not rpm or rpm < CONFIG.MIN_RPM then
        return CONFIG.MIN_BASE_KU
    end
    local base_ku = math.max(CONFIG.MIN_BASE_KU, math.floor(rpm * CONFIG.BASE_KU_PER_RPM))
    if not pos then return base_ku end

    local meta = core.get_meta(pos)
    local block_cnt = meta:get_int("block_count")
    local actor_cnt = meta:get_int("actor_count")
    local glue_ku   = meta:get_int("glue_attached_ku")
    return base_ku
         + (block_cnt * CONFIG.KU_PER_ATTACHED_BLOCK)
         + (actor_cnt * CONFIG.KU_PER_ACTIVE_ACTOR)
         + glue_ku
end

-- is_kinetic_node chain can recognise it (porting the bearing's hook).
kinetica.is_rotary_generator = function(name)
    return name == CONFIG.NODE_NAME or name == WORLD_IDLE_NAME or name:match("^" .. CONFIG.NODE_NAME .. "_active") or name:match("^" .. WORLD_IDLE_NAME .. "$")
end

-- ============================================================================
-- POWER API REGISTRATION
-- ============================================================================
-- groups_idle MUST include kinetic_receiver = 1 so the solver treats this as a
-- consumer and runs wake()/set_idle() every tick.
if kinetica.register_kinetic_machine then
	local def=minetest.registered_nodes[CONFIG.NODE_NAME] or {}
	kinetica.register_kinetic_machine(CONFIG.NODE_NAME, {
		description   = "Rotary Generator (consumes rotational power | spins when supplied KU)",
		drawtype      = "nodebox",
		node_box      = idle_nodebox,
		selection_box = idle_nodebox,
		collision_box = idle_nodebox,
		groups_idle   = def.groups,
		hardness      = 3.0,
		sounds        = SOUND,
		tiles_idle    = { TEX_SIDE, TEX_CASING, TEX_TOP, TEX_SIDE, TEX_SIDE, TEX_SIDE },

		-- True axial port: the face the generator spins towards.
		has_axle_port = function(node, dir)
		    local back = get_back_dir(node.param2)
		    return (dir.x == back.x and dir.y == back.y and dir.z == back.z)
		end,

		-- Create-style demand curve.
		get_demand_ku = get_demand_ku,

		-- Spin / stop hooks.
		set_idle = set_generator_idle,
		wake     = wake_generator,

		-- Solver calls this when demand > supply.
		on_overstress = on_generator_overstress,

		can_ride_piston = false,
    })
end
	
local function register_variant(self, node_name, node_box)
    local base_def=minetest.registered_nodes[CONFIG.NODE_NAME] or {}

    local variant = industrialtest.internal.derive(walrus_power_converters.rotary_generator,{
	name=node_name,
        description = "Rotary Generator: consumes rotational power (KU/rpm) while spinning",
        drawtype              = "nodebox",
        node_box              = node_box,
        collision_box         = idle_nodebox,
        selection_box         = idle_nodebox,
        paramtype             = "light",
        paramtype2            = "facedir",
        sunlight_propagates   = true,
        is_ground_content     = false,
        tiles                 = build_motor_tiles(),
        _mcl_hardness         = 3.0,
        _mcl_blast_resistance = 4.0,
        sounds                = metal,
        on_construct = function(pos)
            local meta = core.get_meta(pos)
            meta:set_float("rpm", 0)
            meta:set_int("spin_dir", 0)
            meta:set_int("network_supply_ku", 0)
            meta:set_int("rotational_power", 0)
            meta:set_int("machine_demand_ku", 0)
            meta:set_int("block_count", 0)
            meta:set_int("actor_count", 0)
            meta:set_int("lit_until", math.floor(core.get_gametime()))

	    industrialtest.ElectricMachine.onConstruct(self,pos)
        end,
        --after_dig_node = function(pos, oldnode) core.swap_node(pos, {name = WORLD_IDLE_NAME, param2 = oldnode and oldnode.param2 or 0}) end,
        on_destruct = function(pos)
                if kinetica.rotors then kinetica.rotors.clear(pos) end
        end,
        after_dig_node = function(pos, oldnode)
                if kinetica.rotors then kinetica.rotors.clear(pos) end
                if kinetica.api and kinetica.api.network and kinetica.api.network.schedule_update then
                    local front_pos = vector.add(pos, get_front_dir(oldnode.param2))
                    kinetica.api.network.schedule_update(front_pos)
                    kinetica.api.network.schedule_update(pos)
                end --end kinetica.api
        end, --end after_dig_node
    })
    variant:register()
end



-- Idle casing (registered first so other variants can alias to it).
register_variant(self, WORLD_IDLE_NAME, idle_nodebox)

-- Active variants (one per spin direction, plus one per anim tier).
core.register_alias(CONFIG.NODE_NAME .. "_active_cw", ACT_CW)
core.register_alias(CONFIG.NODE_NAME .. "_active_ccw", ACT_CCW)
for _, tier in ipairs(ANIM_TIERS) do
    register_variant(self, CONFIG.NODE_NAME .. "_" .. tier.name .. "_cw",  active_tiles)
    register_variant(self, CONFIG.NODE_NAME .. "_" .. tier.name .. "_ccw", active_tiles)
end
-- Sanity alias so the base active names resolve to a registered variant.
core.register_alias(CONFIG.NODE_NAME .. "_active_cw", CONFIG.NODE_NAME .. "_hyper_cw")
core.register_alias(CONFIG.NODE_NAME .. "_active_ccw", CONFIG.NODE_NAME .. "_hyper_ccw")


minetest.register_craft({
	type="shaped",
	output=CONFIG.NODE_NAME,
	recipe={
		{"industrialtest:insulated_copper_cable","industrialtest:insulated_copper_cable","industrialtest:insulated_copper_cable"},
                {"industrialtest:refined_iron_ingot","group:mechanical_bearing","kinetica:shaft"},
                {"industrialtest:insulated_copper_cable","industrialtest:insulated_copper_cable","industrialtest:insulated_copper_cable"}
	}
})


core.register_lbm({
    label             = "Sync walrus_power_converters rotary generators on chunk load",
    name              = "walrus_power_converters:wake_rotary_generators_lbm",
    nodenames         = {"group:rotary_generator"},
    run_at_every_load = true,
    action = function(pos, node)
        if node.name == IDLE_NAME then
            local meta = core.get_meta(pos)
            if math.floor(core.get_gametime()) >= meta:get_int("lit_until") and kinetica.api.network and kinetica.api.network.update then
                kinetica.api.network.update(pos)
            end
            local timer = core.get_node_timer(pos)
            if not timer:is_started() then timer:start(CONFIG.TICK_INTERVAL) end
        end
    end,
})

