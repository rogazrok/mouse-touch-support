-- Mouse & Touch Support: drives the game's own cursors and A/B with the mouse,
-- through official hooks only (input.pointer, input.wheel, mod.input).
-- Works alone and next to other mods (Modern Field Moves' screens are
-- ordinary engine screens, plus its free town-map cursor, handled in the
-- adapter). Hooks are owned by this mod id, so the loader removes them on
-- reload; nothing here patches engine tables.
return function(rawMod)
  local compile = loadstring or load
  local mod = rawMod
  local function module(file)
    return assert(compile(assert(mod:read(file)), "@" .. mod.path .. "/" .. file))()
  end
  local version = require("src.core.GameVersion")
  local generation = version.generation()
  -- an engine update must never crash the game or break it silently
  local guard = assert(compile(assert(rawMod:read("guard.lua")), "@" .. rawMod.path .. "/guard.lua"))()(rawMod, generation)
  if guard.probe() then mod = guard.proxy() end
  guard.installBanner()
  if guard.broken then return end
  local ok, err = pcall(function()
  if generation == 1 or generation == 2 then
    module("typing.lua")(mod, generation)
  end
  if generation == 3 then
    local screens = {}
    for _, file in ipairs({ "gen3_core.lua", "gen3_bag.lua", "gen3_menus.lua",
      "gen3_pc.lua", "gen3_box.lua", "gen3_shop.lua", "gen3_misc.lua",
      "gen3_world.lua", "gen3_dex.lua", "gen3_link.lua", "gen3_maps.lua",
      "gen3_extra.lua", "gen3_frontier.lua", "gen3_hoenn.lua", "gen3_contest.lua", "gen3_rs.lua" }) do screens[#screens + 1] = module(file) end
    -- the cell the player faces is measured as in Gen 1 / 2
    screens[#screens + 1] = function(kit) kit.shared = module("mouse_gen1.lua")(nil) end
    local adapter = module("mouse_gen3.lua")(screens)
    -- Gen 3 Boxes brings its own mouse and touch for the PC (taps, drags, the
    -- wheel, its own layouts and ALL BOXES view). Two mods answering the same
    -- click double it, so while it is on, its screen is left to it.
    local box = adapter.kit.screens.box_storage
    if box then
      local function theirs() return mod.find and mod.find("gen3_box") end
      local regions, scroll, tap = box.regions, box.scroll, box.tap
      box.regions = function(ctx) if not theirs() then return regions and regions(ctx) end end
      box.scroll = function(ctx, delta) if not theirs() and scroll then return scroll(ctx, delta) end end
      box.tap = function(...) if not theirs() and tap then return tap(...) end return false end
    end
    module("typing.lua")(mod, generation, adapter.top, adapter.kit.namingPages)
    module("mouse.lua")(mod, adapter)
  elseif generation == 1 then
    module("mouse.lua")(mod, module("mouse_gen1.lua")(require("src.core.Game")))
  elseif generation == 2 then
    -- START > MODS is the same screen in both generations
    local shared = module("mouse_gen1.lua")(nil)
    module("mouse.lua")(mod, module("mouse_gen2.lua")(require("src.core.Game2"), shared))
  end
  end)
  if not ok then guard.trip("startup failed: " .. tostring(err)) end
end
