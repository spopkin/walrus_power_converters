local modpath = core.get_modpath("walrus_power_converters")
kinetica = kinetica or {}
walrus_power_converters = walrus_power_converters or {}

-- 1. Load the Core API, Redstone Bus & Recipes First
local kineticaPath = minetest.get_modpath("kinetica")
local industrialtestPath = minetest.get_modpath("industrialtest")

dofile(kineticaPath .. "/api.lua")

dofile(industrialtestPath .."/api/common.lua")
dofile(industrialtestPath .."/api/fluid.lua")
dofile(industrialtestPath.."/api/network.lua")
dofile(industrialtestPath.."/api/power.lua")
dofile(industrialtestPath.."/api/registration.lua")
dofile(industrialtestPath.."/api/side.lua")


-- 2. Core Utilities
kinetica.directions = {
    {x = 1,  y = 0,  z = 0},
    {x = -1, y = 0,  z = 0},
    {x = 0,  y = 1,  z = 0},
    {x = 0,  y = -1, z = 0},
    {x = 0,  y = 0,  z = 1},
    {x = 0,  y = 0,  z = -1},
}

function kinetica.make_axle_overlay(bg_texture, reverse_order)
    local axle_tex = "kinetica_shaft_connecting_overlay.png"

    local base_strip = "[combine:16x64" ..
    ":0,0=" .. bg_texture ..
    ":0,16=" .. bg_texture ..
    ":0,32=" .. bg_texture ..
    ":0,48=" .. bg_texture

    local final_tex = base_strip .. "^" .. axle_tex

    if reverse_order then
        final_tex = "[combine:16x64" ..
        ":0,0=("  .. base_strip .. "\\^[sheet\\:1x4\\:0,0)^(" .. axle_tex .. "\\^[sheet\\:1x4\\:0,0)" ..
        ":0,16=("  .. base_strip .. "\\^[sheet\\:1x4\\:0,0)^(" .. axle_tex .. "\\^[sheet\\:1x4\\:0,3)" ..
        ":0,32=("  .. base_strip .. "\\^[sheet\\:1x4\\:0,0)^(" .. axle_tex .. "\\^[sheet\\:1x4\\:0,2)" ..
        ":0,48=("  .. base_strip .. "\\^[sheet\\:1x4\\:0,0)^(" .. axle_tex .. "\\^[sheet\\:1x4\\:0,1)"
    end

    return {
        name = final_tex,
        animation = {
            type = "vertical_frames",
            aspect_w = 16,
            aspect_h = 16,
            length = 0.4,
        },
    }
end

-- 3. Load all Blocks
dofile(modpath .. "/blocks/electric_motor.lua")
dofile(modpath .. "/blocks/rotary_generator.lua")
