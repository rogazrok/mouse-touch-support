-- Mouse & Touch Support regression tests. Not part of the mod package.
--   lovec tests <engineDir> <modDir>      (normally via tests/run.ps1)
-- Mod files run inside the engine's real mod sandbox, against real engine
-- classes; screens are built as light stand-ins of those classes.
local ENGINE = os.getenv("ENGINE_DIR")
local MODDIR = os.getenv("MOD_DIR")
table.insert(package.loaders, 2, function(name)
  local path = ENGINE .. "/" .. name:gsub("%.", "/") .. ".lua"
  local f = io.open(path, "rb"); if not f then return nil end
  local src = f:read("*a"); f:close()
  return assert(loadstring(src, "@" .. path))
end)
local function readMod(file)
  local f = assert(io.open(MODDIR .. "/" .. file, "rb")); local s = f:read("*a"); f:close(); return s
end
local failures, passed = 0, 0
local function check(cond, msg)
  if cond then passed = passed + 1 else failures = failures + 1; print("FAIL: " .. msg) end
end

-- Overlap audit over every region table the tests produce: an earlier zone
-- that is not smaller than a later one it overlaps takes its clicks. Printed
-- at the end as AUDIT lines (not failures: some overlaps are meant).
local auditFound, auditSeen = {}, {}
-- cursor audit: every zone with a select() the tests met is selected again at
-- the end, the screen's own draw runs, and the cursor it paints must lie in
-- that zone (hover -> the highlight is where the pointer is)
local cursorSeen, cursorOrder, cursorLog = {}, {}, {}
local function auditRegions(regions, state, refresh)
  if type(regions) ~= "table" then return end
  if state ~= nil and regions.page ~= nil or state ~= nil then
    local key = tostring(state) .. "|" .. tostring(regions.page) .. "|" .. #regions
    if not cursorSeen[key] then cursorOrder[#cursorOrder + 1] = key end
    cursorSeen[key] = { regions = regions, state = state, refresh = refresh }
  end
  local page = tostring(regions.page)
  for i = 1, #regions do
    local r = regions[i]
    for j = i + 1, #regions do
      local s = regions[j]
      local ix = math.min(r.x + r.w, s.x + s.w) - math.max(r.x, s.x)
      local iy = math.min(r.y + r.h, s.y + s.h) - math.max(r.y, s.y)
      if ix > 0 and iy > 0 and r.w * r.h >= s.w * s.h
          and not (r.x == s.x and r.y == s.y and r.w == s.w and r.h == s.h) then
        local key = ("%s|%d,%d,%d,%d|%d,%d,%d,%d"):format(page, r.x, r.y, r.w, r.h, s.x, s.y, s.w, s.h)
        if not auditSeen[key] then
          auditSeen[key] = true
          auditFound[#auditFound + 1] = ("AUDIT %s: zone %d,%d %dx%d (%s) covers %d,%d %dx%d (%s)%s"):format(
            page, r.x, r.y, r.w, r.h, r.press or "select", s.x, s.y, s.w, s.h, s.press or "select",
            (ix * iy >= s.w * s.h) and "  -> UNREACHABLE" or "")
        end
      end
    end
  end
end

function love.load(args)
  ENGINE = (args and args[1]) or ENGINE
  MODDIR = (args and args[2]) or MODDIR
  assert(ENGINE and MODDIR, "usage: lovec tests <engineDir> <modDir>")
  require("src.core.GameVersion").set("red")
  local Renderer = require("src.render.Renderer")
  Renderer:init()
  local Game = require("src.core.Game")
  local Menu = require("src.ui.Menu")
  local ChoiceBox = require("src.ui.ChoiceBox")
  local ListMenu = require("src.ui.ListMenu")
  local BattleState = require("src.battle.BattleState")

  local function setup(opts)
    opts = opts or {}
    local hooks, taps = {}, {}
    local option = opts.option or "on"
    local mod = {
      audit = auditRegions,
      options = { get = function(_, k) if k == "mouse_control" then return option end end },
      hooks = { wrap = function(_, name, cb)
        local prev = hooks[name]
        hooks[name] = not prev and cb or function(nxt, a, b)
          return cb(function(a2, b2) return prev(nxt, a2, b2) end, a, b)
        end
      end },
      input = { tap = function(_, game, btn) taps[#taps + 1] = btn end,
        press = function(_, _, btn) taps[#taps + 1] = btn return { btn = btn } end,
        release = function(_, token) taps.released = (taps.released or 0) + 1 end },
    }
    -- run the mod files inside the engine's real mod sandbox
    local Sandbox = require("src.mods.Sandbox")
    local env = Sandbox.envFor({ modId = "mouse_touch_support",
      permissions = { engine_internals = true } })
    local adapter = assert(Sandbox.compile(readMod("mouse_gen1.lua"), "@mouse_gen1.lua", env))()(Game)
    assert(Sandbox.compile(readMod("mouse.lua"), "@mouse.lua", env))()(mod, adapter)
    local states = {}
    local game = { input = {}, renderer = Renderer,
      stack = { states = states, top = function() return states[#states] end } }
    return hooks, taps, game, states
  end

  -- window coords of a classic pixel (no anchors, no wide battle)
  local function win(px, py)
    local R = Renderer:frameRects()
    return R.uox + px * R.Ux, R.uoy + py * R.Uy
  end
  local function click(hooks, game, px, py, button)
    local x, y = win(px, py)
    local nextCalled = false
    local res = hooks["input.pointer"](function() nextCalled = true end, game,
      { phase = "pressed", source = "mouse", x = x, y = y, button = button or 1 })
    return res, nextCalled
  end
  local function hover(hooks, game, px, py)
    local x, y = win(px, py)
    hooks["input.pointer"](function() end, game, { phase = "moved", source = "mouse", x = x, y = y })
  end
  -- a deliberate mouse move outside any row: arms the screen on top
  local function aim(hooks, game)
    for _, x in ipairs({ 2, 70 }) do
      hooks["input.pointer"](function() end, game, { phase = "moved", source = "mouse", x = x, y = 2 })
    end
  end
  Renderer.uiAnchors = nil
  print("frameRects", Renderer:frameRects().uox, Renderer:frameRects().uoy, Renderer:frameRects().Ux)

  -- 1. generic Menu (start-menu shape): 6 items, box tx=10 ty=0 tw=10
  do
    local hooks, taps, game, states = setup()
    local items = {}
    for i = 1, 6 do items[i] = { label = "ITEM" .. i } end
    local m = Menu.new(game, items, { tx = 10, ty = 0, tw = 10 })
    states[1] = m
    aim(hooks, game)
    -- row r label y = (ty + th - 2 - (visible - r) * 2) * 8 ; th = 14 -> row3 y=(12-6)*8=48
    local res = click(hooks, game, 100, 50)
    check(res == true and m.index == 3 and taps[1] == "a", "menu click row 3 (index " .. m.index .. ")")
    hover(hooks, game, 100, 82) -- row 5: y = (12-2)*8 = 80
    check(m.index == 5, "menu hover row 5 (index " .. m.index .. ")")
    local before = #taps
    res = click(hooks, game, 20, 50) -- outside the box
    check(res == true and #taps == before, "click outside known menu is swallowed")
    res = click(hooks, game, 20, 50, 2)
    check(taps[#taps] == "b", "right click = B")
    local wheelNext, before2, idx = false, #taps, m.index
    hooks["input.wheel"](function() wheelNext = true end, game, 1)
    check(not wheelNext and #taps == before2 and m.index == idx,
      "wheel in a short menu: no cursor move, no zoom")
  end

  -- 1b. hover does not fight the wheel: jitter inside a row keeps the
  -- wheel's cursor, entering another row takes over again
  do
    local hooks, taps, game, states = setup()
    local items = {}
    for i = 1, 6 do items[i] = { label = "ITEM" .. i } end
    local m = Menu.new(game, items, { tx = 10, ty = 0, tw = 10 })
    states[1] = m
    aim(hooks, game)
    hover(hooks, game, 100, 49)            -- enter row 3
    check(m.index == 3, "hover enters row 3")
    m.index = 4                            -- the wheel moved the cursor
    hover(hooks, game, 102, 51)            -- small jitter, same row
    check(m.index == 4, "jitter inside row keeps wheel cursor (index " .. m.index .. ")")
    hover(hooks, game, 100, 82)            -- enter row 5
    check(m.index == 5, "entering another row moves cursor (index " .. m.index .. ")")
    hover(hooks, game, 20, 82)             -- leave the menu
    m.index = 2                            -- keyboard moved it meanwhile
    hover(hooks, game, 100, 82)            -- come back to row 5
    check(m.index == 5, "re-entering a row selects it")
  end

  -- 1c. wheel scrolls a long menu's view; cursor = row under the pointer
  do
    local hooks, taps, game, states = setup()
    local items = {}
    for i = 1, 8 do items[i] = { label = "ITEM" .. i } end
    local m = Menu.new(game, items, { tx = 10, ty = 0, tw = 10, maxVisible = 4 })
    states[1] = m
    aim(hooks, game)
    -- th = 4*2+2 = 10; row r label y = (8 - (4 - r) * 2) * 8 -> row2 = 32
    hover(hooks, game, 100, 33)
    check(m.index == 2, "long menu hover row 2 (index " .. m.index .. ")")
    hooks["input.wheel"](function() end, game, -1)   -- wheel down
    check(m.scroll == 1 and m.index == 3 and #taps == 0,
      ("wheel down scrolls view (scroll %d index %d taps %d)"):format(m.scroll, m.index, #taps))
    for _ = 1, 10 do hooks["input.wheel"](function() end, game, -1) end
    check(m.scroll == 4 and m.index == 6, ("scroll stops at the end (scroll %d index %d)"):format(m.scroll, m.index))
    hooks["input.wheel"](function() end, game, 1)    -- wheel up
    check(m.scroll == 3 and m.index == 5, ("wheel up (scroll %d index %d)"):format(m.scroll, m.index))
  end

  -- 1d. full-screen list scrolls too
  do
    local hooks, taps, game, states = setup()
    local items = {}
    for i = 1, 12 do items[i] = { label = "L" .. i } end
    local l = ListMenu.new(game, "LIST", items, {})
    states[1] = l
    aim(hooks, game)
    hover(hooks, game, 60, 8 + 1 * 16 + 2)   -- row 1
    hooks["input.wheel"](function() end, game, -1)
    check(l.scroll == 1 and l.index == 2, ("list wheel (scroll %d index %d)"):format(l.scroll, l.index))
  end

  -- 1e. Gen 1 PC "WITHDREW ..." line: A or B dismisses it, so a click on the
  -- text is A and the rows behind it are not picked
  do
    local hooks, taps, game, states = setup()
    local items = {}
    for i = 1, 6 do items[i] = { label = "L" .. i } end
    local l = ListMenu.new(game, "LIST", items, {})
    l.pcCompletion = true
    states[1] = l
    aim(hooks, game)
    local n0 = #taps
    click(hooks, game, 60, 8 + 2 * 16 + 2)
    check(#taps == n0 and l.index == 1, "gen1 pc completion: a click on a row behind the text does nothing")
    click(hooks, game, 60, 120)
    check(taps[#taps] == "a" and #taps == n0 + 1 and l.index == 1, "gen1 pc completion: click on the text = A")
  end

  -- 2. anchored menu (DYNAMIC layout, START menu docked top-right)
  do
    local hooks, taps, game, states = setup()
    local items = {}
    for i = 1, 6 do items[i] = { label = "ITEM" .. i } end
    local m = Menu.new(game, items, { tx = 10, ty = 0, tw = 10, anchor = "topright" })
    states[1] = m
    aim(hooks, game)
    Renderer.uiAnchors = { { x = 80, y = 0, w = 80, h = 112, anchor = "topright",
      windowClamped = false, extract = true } }
    local R = Renderer:frameRects()
    local dx, dy = Renderer.placeUIAnchor(R, Renderer.uiAnchors[1])
    local x, y = dx + (100 - 80) * R.Ux, dy + 50 * R.Uy
    hooks["input.pointer"](function() end, game, { phase = "pressed", source = "mouse", x = x, y = y, button = 1 })
    check(m.index == 3, "anchored menu click row 3 (index " .. m.index .. ")")
    Renderer.uiAnchors = nil
  end

  -- 3. YES/NO
  do
    local hooks, taps, game, states = setup()
    local c = ChoiceBox.new(game, function() end)
    states[1] = c
    aim(hooks, game)
    local y = (c.ty + c.firstItem + 2) * 8 + 2
    click(hooks, game, (c.tx + 2) * 8, y)
    check(c.index == 2 and taps[1] == "a", "choice box NO (index " .. c.index .. ")")
  end

  -- 4. item box list
  do
    local hooks, taps, game, states = setup()
    local items = {}
    for i = 1, 8 do items[i] = { label = "IT" .. i } end
    local l = ListMenu.new(game, "ITEM", items, { itemBox = true })
    states[1] = l
    aim(hooks, game)
    hover(hooks, game, 60, 32 + 3 * 16 + 2) -- look-ahead row 4: no hover
    check(l.index == 1, "look-ahead row ignores hover (index " .. l.index .. ")")
    click(hooks, game, 60, 32 + 1 * 16 + 2)
    check(l.index == 2 and taps[1] == "a", "item box click row 2 (index " .. l.index .. ")")
  end

  -- 5. battle command menu + move list
  do
    local hooks, taps, game, states = setup()
    local b = setmetatable({ phase = "menu", menuIndex = 1, moveIndex = 1,
      player = { curMoves = { {}, {}, {} } }, wideLayout = function() return false end }, BattleState)
    states[1] = b
    aim(hooks, game)
    click(hooks, game, 130, 132) -- RUN
    check(b.menuIndex == 4 and taps[1] == "a", "battle RUN (menuIndex " .. b.menuIndex .. ")")
    click(hooks, game, 80, 116) -- FIGHT
    check(b.menuIndex == 1, "battle FIGHT (menuIndex " .. b.menuIndex .. ")")
    b.phase = "moveSelect"
    click(hooks, game, 60, 96 + 3 * 8 + 3)
    check(b.moveIndex == 3, "battle move 3 (moveIndex " .. b.moveIndex .. ")")
    b.phase = "messages"
    local before = #taps
    click(hooks, game, 60, 60)
    check(#taps == before, "battle messages: click above the text box does nothing")
    local res = click(hooks, game, 60, 120)
    check(res == true and taps[#taps] == "a", "battle messages: click on the box = A")
  end

  -- 6. unknown screen, option off
  do
    local hooks, taps, game, states = setup()
    states[1] = { draw = function() end }
    click(hooks, game, 10, 10, 3)
    check(taps[1] == "start", "middle click on unknown screen = START")
    local wheelNext = false
    hooks["input.wheel"](function() wheelNext = true end, game, 1)
    check(wheelNext, "wheel on unknown screen keeps zoom")
    local h2, t2, g2, s2 = setup({ option = "off" })
    s2[1] = { draw = function() end }
    local res, nextCalled = click(h2, g2, 10, 10)
    check(nextCalled and #t2 == 0, "option off passes through")
  end

  -- 7. Android: touch mode. Taps pick rows on lift, drags switch party
  -- mons, touches elsewhere pass through, the mouse and wheel are ignored.
  do
    local getOS = love.system.getOS
    love.system.getOS = function() return "Android" end
    local hooks, taps, game, states = setup()
    love.system.getOS = getOS
    check(hooks["input.pointer"] and not hooks["input.wheel"], "Android: pointer hook only, no wheel")
    local function touch(phase, px, py, id)
      local x, y = win(px, py)
      local passed = false
      local res = hooks["input.pointer"](function() passed = true end, game,
        { phase = phase, source = "touch", id = id or 1, x = x, y = y })
      return res, passed
    end
    local items = {}
    for i = 1, 6 do items[i] = { label = "ITEM" .. i } end
    local m = Menu.new(game, items, { tx = 10, ty = 0, tw = 10 })
    states[1] = m
    touch("pressed", 100, 50)
    check(m.index == 3 and #taps == 0, "touch down selects the row, does not pick yet")
    touch("released", 100, 51)
    check(taps[1] == "a", "lift on the same row picks it")
    touch("pressed", 100, 50); touch("moved", 20, 50); touch("released", 20, 50)
    check(#taps == 1, "lift off the row picks nothing")
    local res, passed = touch("pressed", 20, 120)
    check(passed and not res, "touch outside the menu passes through")
    touch("released", 20, 120)
    local x, y = win(100, 50)
    local _, mousePassed = nil, false
    hooks["input.pointer"](function() mousePassed = true end, game,
      { phase = "pressed", source = "mouse", x = x, y = y, button = 1 })
    check(mousePassed and #taps == 1, "Android: mouse events are left alone")
    -- party drag by finger
    local PartyMenu = require("src.ui.PartyMenu")
    game.save = { party = { {}, {}, {}, {} } }
    local pm = setmetatable({ game = game, index = 1 }, PartyMenu)
    states[1] = pm
    touch("pressed", 80, 4); touch("moved", 80, 20); touch("moved", 80, 36)
    check(pm.swapFrom == 1 and pm.index == 3, "finger drag starts SWITCH and follows")
    touch("released", 80, 36)
    check(taps[#taps] == "a", "lifting on slot 3 confirms the switch")
  end

  -- 8. options schema evaluates in the sandbox and shows the row on desktop
  do
    local Sandbox = require("src.mods.Sandbox")
    local env = Sandbox.envFor({ modId = "mouse_touch_support",
      permissions = { engine_internals = true } })
    local schema = assert(Sandbox.compile(readMod("options_schema.lua"), "@options_schema.lua", env))()
    local found = false
    for _, row in ipairs(schema) do if row.key == "mouse_control" then found = true end end
    check(found, "schema has MOUSE SUPPORT row in Red")
    local getOS = love.system.getOS
    love.system.getOS = function() return "Android" end
    local mschema = assert(Sandbox.compile(readMod("options_schema.lua"), "@options_schema.lua", env))()
    love.system.getOS = getOS
    check(mschema[1] and mschema[1].key == "touch_menus", "schema on Android: TOUCH MENUS row")
  end

  -- 9. a menu that opens under a resting pointer is not aimed yet
  do
    local hooks, taps, game, states = setup()
    local items = {}
    for i = 1, 6 do items[i] = { label = "ITEM" .. i } end
    local m = Menu.new(game, items, { tx = 10, ty = 0, tw = 10 })
    states[1] = m                               -- opens with cursor on row 1
    hover(hooks, game, 100, 82)                 -- pointer already sits on row 5
    hover(hooks, game, 101, 83)                 -- tiny twitch
    check(m.index == 1, "fresh menu: cursor does not drop under the pointer (index " .. m.index .. ")")
    click(hooks, game, 101, 83)
    check(m.index == 5 and #taps == 0, "fresh menu: first click only moves the cursor")
    click(hooks, game, 101, 83)
    check(#taps == 1 and taps[1] == "a", "second click confirms")
    -- same, but the player really moves first
    local m2 = Menu.new(game, items, { tx = 10, ty = 0, tw = 10 })
    states[1] = m2
    hover(hooks, game, 100, 82)
    hover(hooks, game, 100, 50)                 -- moved up to row 3 (32 window units)
    check(m2.index == 3, "after a real move hover works (index " .. m2.index .. ")")
    click(hooks, game, 100, 50)
    check(#taps == 2, "and a click confirms at once")
  end

  -- 10. battle: each phase is a fresh screen
  do
    local hooks, taps, game, states = setup()
    local b = setmetatable({ phase = "menu", menuIndex = 1, moveIndex = 1,
      player = { curMoves = { {}, {}, {} } }, wideLayout = function() return false end }, BattleState)
    states[1] = b
    aim(hooks, game)
    click(hooks, game, 80, 116)                 -- FIGHT, aimed
    check(#taps == 1, "battle FIGHT confirms")
    b.phase = "moveSelect"                      -- move list opens under the pointer
    click(hooks, game, 80, 116)                 -- same spot = move 2 row area
    check(#taps == 1, "move list: click without aiming does not pick a move")
  end

  -- 11. party: click, drag-to-switch, cancel, battle picker, submenu
  do
    local PartyMenu = require("src.ui.PartyMenu")
    local hooks, taps, game, states = setup()
    game.save = { party = { {}, {}, {}, {}, {} } }
    local pm = setmetatable({ game = game, index = 1 }, PartyMenu)
    states[1] = pm
    aim(hooks, game)
    local function ev(phase, px, py)
      local x, y = win(px, py)
      return hooks["input.pointer"](function() end, game,
        { phase = phase, source = "mouse", x = x, y = y, button = phase ~= "moved" and 1 or nil })
    end
    ev("pressed", 80, 2 * 16 + 4); ev("released", 80, 2 * 16 + 4)   -- click slot 3
    check(pm.index == 3 and taps[#taps] == "a", "party click slot 3")
    local n = #taps
    ev("pressed", 80, 0 * 16 + 4)                                   -- grab slot 1
    ev("moved", 80, 1 * 16 + 4)
    check(pm.swapFrom == 1, "drag start = native SWITCH from slot 1")
    ev("moved", 80, 3 * 16 + 4)
    check(pm.index == 4, "cursor follows the drag (index " .. pm.index .. ")")
    ev("released", 80, 3 * 16 + 4)
    check(#taps == n + 1 and taps[#taps] == "a" and pm.swapFrom == 1,
      "drop on slot 4 confirms the switch with A")
    pm.swapFrom = nil
    n = #taps
    ev("pressed", 80, 1 * 16 + 4); ev("moved", 80, 3 * 16 + 4); ev("released", 80, 120)
    check(#taps == n and pm.swapFrom == nil and pm.index == 2, "drop outside cancels")
    pm.battle, pm.onSwitch = true, function() end
    ev("pressed", 80, 0 * 16 + 4)
    check(taps[#taps] == "a" and pm.index == 1, "battle party: press = pick, no drag")
    pm.battle, pm.onSwitch = nil, nil
    pm.submenu, pm.subItems, pm.subIndex = true, { {}, {}, {} }, 1
    -- 3 items: y0 = (18-6)*8 = 96 ; item 2 at 112
    ev("pressed", 100, 114)
    check(pm.subIndex == 2, "party submenu row 2 (subIndex " .. pm.subIndex .. ")")
  end

  -- 12. quantity box, options, naming, pokedex, prizes
  do
    local QuantityBox = require("src.ui.QuantityBox")
    local hooks, taps, game, states = setup()
    local q = setmetatable({ game = game, qty = 1, max = 10 }, QuantityBox)
    states[1] = q
    aim(hooks, game)
    hooks["input.wheel"](function() end, game, 1)
    check(taps[#taps] == "up", "quantity: wheel up = +1")
    hooks["input.wheel"](function() end, game, -1)
    check(taps[#taps] == "down", "quantity: wheel down = -1")
    click(hooks, game, 130, 80)
    check(taps[#taps] == "a", "quantity: click = OK")
  end
  do
    local OptionsMenu = require("src.ui.OptionsMenu")
    local hooks, taps, game, states = setup()
    local rows = {}
    for i = 1, 7 do rows[i] = { label = "R" .. i } end
    local o = setmetatable({ game = game, rows = rows, index = 1, scroll = 0 }, OptionsMenu)
    states[1] = o
    aim(hooks, game)
    click(hooks, game, 80, 2 * 32 + 10)
    check(o.index == 3 and taps[#taps] == "a", "options: click 3rd box")
    click(hooks, game, 40, 138)
    check(o.index == 8, "options: BACK row")
    o.index = 2
    hooks["input.wheel"](function() end, game, -1)
    check(o.scroll == 1, "options: wheel scrolls boxes")
  end
  do
    local NamingScreen = require("src.ui.NamingScreen")
    local hooks, taps, game, states = setup()
    local ns = setmetatable({ game = game, row = 1, col = 1, glyphs = {}, maxLen = 7 }, NamingScreen)
    states[1] = ns
    aim(hooks, game)
    click(hooks, game, 3 * 16 - 4, 24 + 2 * 16 + 2)   -- row 2, col 3 = "L"
    check(ns.row == 2 and ns.col == 3 and taps[#taps] == "a", ("naming: letter (row %d col %d)"):format(ns.row, ns.col))
    click(hooks, game, 120, 24 + 6 * 16 + 2)          -- lower case row
    check(ns.row == 6 and ns.col == 1, "naming: case switch row")
  end
  do
    local PokedexMenu = require("src.ui.PokedexMenu")
    local hooks, taps, game, states = setup()
    local items = {}
    for i = 1, 20 do items[i] = { name = "M" .. i, num = i } end
    local pd = setmetatable({ game = game, items = items, index = 1, scroll = 0 }, PokedexMenu)
    states[1] = pd
    aim(hooks, game)
    click(hooks, game, 50, 24 + 2 * 16 + 2)
    check(pd.index == 3 and taps[#taps] == "a", "pokedex: 3rd entry")
    hooks["input.wheel"](function() end, game, -1)
    check(pd.scroll == 1, "pokedex: wheel scrolls")
  end
  do
    local PrizeCounter = require("src.ui.PrizeCounter")
    local hooks, taps, game, states = setup()
    local pc = setmetatable({ game = game, index = 1, prizes = {} }, PrizeCounter)
    states[1] = pc
    aim(hooks, game)
    click(hooks, game, 60, 32 + 3 * 16 + 2)
    check(pc.index == 4 and taps[#taps] == "a", "prize counter: NO THANKS")
  end

  -- 13. wide battle layout
  do
    local hooks, taps, game, states = setup()
    local b = setmetatable({ phase = "menu", menuIndex = 1, moveIndex = 1,
      player = { curMoves = { {}, {}, {}, {} } }, wideLayout = function() return true end,
      isWideBattleLayout = function() return true end }, BattleState)
    states[1] = b
    aim(hooks, game)
    click(hooks, game, 260, 132)
    check(b.menuIndex == 4 and taps[#taps] == "a", "wide battle: RUN (menuIndex " .. b.menuIndex .. ")")
    click(hooks, game, 200, 116)
    check(b.menuIndex == 1, "wide battle: FIGHT")
    b.phase = "moveSelect"
    aim(hooks, game)
    click(hooks, game, 150, 130)
    check(b.moveIndex == 4, "wide battle: move 4 (moveIndex " .. b.moveIndex .. ")")
  end

  -- 13b. forgetting a move and the slot machine: rows only, no blind picks
  do
    local MoveLearnMenu = require("src.ui.MoveLearnMenu")
    local hooks, taps, game, states = setup()
    local ml = setmetatable({ game = game, selecting = true, index = 1, mon = { moves = { {}, {}, {}, {} } } }, MoveLearnMenu)
    states[1] = ml
    aim(hooks, game)
    click(hooks, game, 20, 30)
    check(#taps == 0, "learn move: click in the air forgets nothing")
    click(hooks, game, 80, 10 * 8 + 3)
    check(ml.index == 3 and taps[1] == "a", "learn move: 3rd move")
    local SlotMachine = require("src.ui.SlotMachine")
    local sl = setmetatable({ game = game, stage = "bet", betIndex = 0 }, SlotMachine)
    states[1] = sl
    aim(hooks, game)
    click(hooks, game, 130, 16 * 8 + 2)
    check(sl.betIndex == 2 and sl.bet == 1 and taps[#taps] == "a", "slots: bet x1")
    sl.stage, sl.yesno = "onemore", 1
    aim(hooks, game)
    click(hooks, game, 130, 15 * 8 + 2)
    check(sl.yesno == 2, "slots: one more go NO")
  end

  -- 13c. Gen 1 summary: the wheel turns pages, a click is A
  do
    local SummaryMenu = require("src.ui.SummaryMenu")
    local hooks, taps, game, states = setup()
    local sm = setmetatable({ game = game, page = 1, mon = {} }, SummaryMenu)
    states[1] = sm
    aim(hooks, game)
    click(hooks, game, 80, 80)
    check(taps[#taps] == "a" and #taps == 1, "gen1 summary: left click anywhere = A (pages turn, then close)")
    sm.closing = true
    local n0 = #taps
    click(hooks, game, 80, 80)
    check(#taps == n0, "gen1 summary: no click while it closes")
    sm.closing = nil
    n0 = #taps
    hooks["input.wheel"](function() end, game, -1)
    check(sm.page == 2 and #taps == n0, "gen1 summary: wheel down = page 2")
    hooks["input.wheel"](function() end, game, -1)
    check(sm.page == 2 and #taps == n0, "gen1 summary: wheel never closes")
    hooks["input.wheel"](function() end, game, 1)
    check(sm.page == 1, "gen1 summary: wheel up = page 1")
    click(hooks, game, 80, 80, 2)
    check(taps[#taps] == "b", "gen1 summary: right button = B")
  end

  -- 13d. windows the engine keeps private, which only wait for A
  do
    local TitleState = require("src.ui.TitleState")
    local ContinueInfo
    for i = 1, 60 do
      local name, value = debug.getupvalue(TitleState.openMenu, i)
      if name == "ContinueInfo" then ContinueInfo = value end
    end
    check(ContinueInfo ~= nil, "found the engine's CONTINUE info class")
    local hooks, taps, game, states = setup()
    states[1] = ContinueInfo.new({ game = game }, {})
    click(hooks, game, 10, 130)
    check(taps[1] == "a", "gen1 CONTINUE info: click loads the game")
    click(hooks, game, 10, 130, 2)
    check(taps[2] == "b", "gen1 CONTINUE info: right button goes back")
    states[1] = require("src.battle.BattleState").StatBox.new(game, {})
    click(hooks, game, 100, 40)
    check(taps[3] == "a", "gen1 level-up stats: click dismisses")
  end

  -- 14. town map: free cursor cells and the classic place list
  do
    local TownMap = require("src.ui.TownMap")
    local hooks, taps, game, states = setup()
    local set = {}
    local tm = setmetatable({ game = game, mode = "grid", freeCursor = {},
      setFreeCursor = function(_, x, y) set.x, set.y = x, y end, locs = {} }, TownMap)
    states[1] = tm
    aim(hooks, game)
    hover(hooks, game, 5 * 8 + 20, 7 * 8 + 13)        -- centre of cell (5,7)
    check(set.x == 5 and set.y == 7, ("free cursor follows the mouse (%s,%s)"):format(tostring(set.x), tostring(set.y)))
    tm.blink = 30                                    -- frame currently hidden
    hover(hooks, game, 5 * 8 + 21, 7 * 8 + 14)        -- small move inside the cell
    check(tm.blink == 0, "mouse move keeps the frame lit (blink " .. tostring(tm.blink) .. ")")
    tm.blink = 30
    hover(hooks, game, 5 * 8 + 24, 7 * 8 + 13)        -- in the gutter
    check(tm.blink == 0, "gutter move keeps the frame lit too")
    hover(hooks, game, 5 * 8 + 24, 7 * 8 + 13)        -- on the border with (6,7)
    check(set.x == 5, "border between cells keeps the frame")
    hover(hooks, game, 6 * 8 + 20, 7 * 8 + 13)
    check(set.x == 6, "clearly inside the next cell moves it")
    -- the cell from the screenshot: frame centre on canvas ~(68, 29) = cell (6, 2)
    hover(hooks, game, 68, 29)
    check(set.x == 6 and set.y == 2, ("screenshot cell (%s,%s)"):format(tostring(set.x), tostring(set.y)))
    click(hooks, game, 9 * 8 + 20, 2 * 8 + 13)
    check(set.x == 9 and set.y == 2 and taps[#taps] == "a", "click a map cell = A there")
    local tm2 = setmetatable({ game = game, mode = "grid", sel = 1,
      locs = { { x = 2, y = 13 }, { x = 2, y = 9 }, { x = 4, y = 3 } } }, TownMap)
    states[1] = tm2
    aim(hooks, game)
    click(hooks, game, 2 * 8 + 20, 9 * 8 + 13)
    check(tm2.sel == 2 and taps[#taps] == "a", "classic list: click a town (sel " .. tm2.sel .. ")")
  end

  -- 14a. the Gen 1 map cursor stands still; nests keep blinking
  do
    local TownMap = require("src.ui.TownMap")
    local hooks, taps, game, states = setup()
    local tm = setmetatable({ game = game, mode = "grid", blink = 30 }, TownMap)
    states[1] = tm
    hooks["input.step"](function() end, game, 0)
    check(tm.blink == 0, "gen1 map: cursor does not blink")
    tm.blink, tm.nestSpecies = 30, "PIDGEY"
    hooks["input.step"](function() end, game, 0)
    check(tm.blink == 30, "gen1 map: nests still blink")
    local h2, t2, g2, s2 = setup({ option = "off" })
    s2[1] = setmetatable({ game = g2, blink = 30 }, TownMap)
    h2["input.step"](function() end, g2, 0)
    check(s2[1].blink == 30, "gen1 map: mod off leaves the blink")
  end

  -- 14b. Modern Field Moves' free map cursor without a setter (MFM 1.3.1)
  do
    local TownMap = require("src.ui.TownMap")
    local hooks, taps, game, states = setup()
    local pewter = { x = 2, y = 6, name = "PEWTER CITY", index = 3 }
    local cursor = { x = 0, y = 0, name = "" }
    local tm = setmetatable({ game = game, mode = "grid", freeCursor = cursor,
      locs = { [0] = cursor, pewter }, allLocs = { pewter } }, TownMap)
    states[1] = tm
    aim(hooks, game)
    hover(hooks, game, 2 * 8 + 20, 6 * 8 + 13)
    check(cursor.x == 2 and cursor.y == 6 and tm.hoverLocation == pewter and cursor.name == "PEWTER CITY",
      "MFM free cursor names the place under the mouse")
    hover(hooks, game, 3 * 8 + 20, 6 * 8 + 13)
    check(cursor.x == 3 and tm.hoverLocation == nil and cursor.name == "", "empty cell names nothing")
  end

  -- 15. mod manager: detail page (screenshot), confirm overlay, list
  do
    local ManagerState = require("src.mods.ManagerState")
    local hooks, taps, game, states = setup()
    local rows = { { label = "DISABLE" }, { label = "OPTIONS.." }, { label = "PERMISSIONS.." }, { label = "LOAD POKE" }, { label = "X" } }
    local ms = setmetatable({ game = game, screen = "detail", cursor = 1, scroll = 1,
      rowsForScreen = function() return rows end }, ManagerState)
    states[1] = ms
    aim(hooks, game)
    click(hooks, game, 60, 12 * 8 + 3)     -- OPTIONS.. on tile row 12
    check(ms.cursor == 2 and taps[#taps] == "a", "manager detail: OPTIONS.. (cursor " .. ms.cursor .. ")")
    click(hooks, game, 60, 14 * 8 + 3)
    check(ms.cursor == 4, "manager detail: 4th row")
    ms.overlay = { kind = "confirm", lines = { "DISABLE BOTH?" }, index = 1 }
    -- 1 line: th = 6, ty = 6, YES on row 8, NO on row 9
    aim(hooks, game)
    click(hooks, game, 50, 9 * 8 + 3)
    check(ms.overlay.index == 2 and taps[#taps] == "a", "manager confirm: NO")
    ms.overlay = nil
    ms.screen = "list"
    aim(hooks, game)
    click(hooks, game, 60, 5 * 8 + 3)      -- row index 3 (scroll 1)
    check(ms.cursor == 3, "manager list row 3 (cursor " .. ms.cursor .. ")")
  end

  -- 16. the real entry point in the sandbox: Red registers both hooks,
  -- Gold and the Gen 3 games register theirs too
  do
    local Sandbox = require("src.mods.Sandbox")
    local GameVersion = require("src.core.GameVersion")
    local function boot(versionName)
      GameVersion.set(versionName)
      local env = Sandbox.envFor({ modId = "mouse_touch_support", permissions = { engine_internals = true } })
      local wrapped = {}
      local mod = { path = MODDIR, read = function(_, f) return readMod(f) end,
        options = { get = function() return "on" end },
        hooks = { wrap = function(_, name) wrapped[name] = true end },
        input = { tap = function() end } }
      assert(Sandbox.compile(readMod("main.lua"), "@main.lua", env))()(mod)
      return wrapped
    end
    local red = boot("red")
    check(red["input.pointer"] and red["input.wheel"], "entry: Red registers pointer + wheel hooks")
    local gold = boot("gold")
    check(gold["input.pointer"] and gold["input.wheel"] and gold["render.hud"],
      "entry: Gold registers pointer + wheel + render.hud hooks")
    for _, v in ipairs({ "firered", "leafgreen", "emerald", "ruby", "sapphire" }) do
      local g3 = boot(v)
      check(g3["input.pointer"] and g3["input.wheel"] and g3["input.key"],
        "entry: " .. v .. " registers pointer, wheel and key hooks")
    end
    GameVersion.set("red")
  end

  -- 17. Gen 2: panel mapping from render.hud, START list, script menu,
  -- YES/NO, battle commands / moves / in-battle YES/NO
  do
    local GameVersion = require("src.core.GameVersion")
    GameVersion.set("gold")
    local Sandbox = require("src.mods.Sandbox")
    local Chrome = require("src.ui.gen2.Chrome")
    local ScriptMenu = require("src.ui.gen2.ScriptMenu")
    local BattleState2 = require("src.ui.gen2.BattleState")
    local env = Sandbox.envFor({ modId = "mouse_touch_support", permissions = { engine_internals = true } })
    local hooks, taps = {}, {}
    local mod = {
      audit = auditRegions,
      options = { get = function() return "on" end },
      hooks = { wrap = function(_, name, cb) hooks[name] = cb end },
      input = { tap = function(_, _, btn) taps[#taps + 1] = btn end },
    }
    local adapter = assert(Sandbox.compile(readMod("mouse_gen2.lua"), "@mouse_gen2.lua", env))()(require("src.core.Game2"))
    assert(Sandbox.compile(readMod("mouse.lua"), "@mouse.lua", env))()(mod, adapter)
    local states = {}
    local game = { input = {}, stack = { states = states, top = function() return states[#states] end } }
    local VP = { width = 800, height = 600, gameX = 80, gameY = 12, scale = 4 }
    hooks["render.hud"](function() end, game, VP)
    local panel = { scale = 4, ox = 80, oy = 12 }
    local function at(px, py) return panel.ox + px * panel.scale, panel.oy + py * panel.scale end
    local function send(phase, px, py, button)
      local x, y = at(px, py)
      return hooks["input.pointer"](function() end, game,
        { phase = phase, source = "mouse", x = x, y = y, button = button })
    end
    local function aim2() send("moved", -20, -20); send("moved", -2, -20) end
    local function click2(px, py) return send("pressed", px, py, 1) end

    -- START menu shaped list
    local moved = {}
    local holder = { list = Chrome.List.new({ items = { "DEX", "MON", "PACK", "GEAR", "SAVE" },
      x = 12, y = 2, spacing = 2, onMove = function(_, i) moved[#moved + 1] = i end }) }
    states[1] = holder
    aim2()
    click2(110, (2 + 3 * 2) * 8 + 2)                -- 4th label (GEAR) at tile row 8
    check(holder.list.index == 4 and taps[#taps] == "a" and moved[#moved] == 4,
      "gen2 START list: GEAR (index " .. holder.list.index .. ")")

    -- script menu (vending machine shaped)
    local sm = setmetatable({ items = { "FRESH WATER", "SODA POP", "LEMONADE", "CANCEL" },
      textX = 2, textY = 3, cols = 1, spacing = 6, row = 1, col = 1, showCursor = true,
      header = { left = 0, top = 1, right = 19, bottom = 11 } }, ScriptMenu)
    states[1] = sm
    aim2()
    click2(40, 7 * 8 + 2)                            -- item 3 at tile row 7
    check(sm.row == 3 and taps[#taps] == "a", "gen2 script menu: LEMONADE (row " .. sm.row .. ")")

    -- YES/NO
    local ChoiceBox = require("src.ui.ChoiceBox")
    local cb = ChoiceBox.new(game, function() end)
    states[1] = cb
    aim2()
    click2((cb.tx + 2) * 8, (cb.ty + cb.firstItem + 2) * 8 + 2)
    check(cb.index == 2, "gen2 YES/NO: NO")

    -- battle: its own panel scale (fill) moves the origin
    local b = setmetatable({ phase = "menu", menuIndex = 1, moveIndex = 1,
      game = { options = {} }, playerMoves = function() return { {}, {}, {} } end,
      battlePanelScale = function() return 5 end, drawsWidescreen = function() return true end }, BattleState2)
    states[1] = b
    panel.scale = 5
    panel.ox, panel.oy = Chrome.fitOrigin(800, 600, 5)
    aim2()
    click2((8 + 2 + 6) * 8 + 4, 16 * 8 + 2)        -- RUN: col 2, row 2
    check(b.menuIndex == 4 and taps[#taps] == "a", "gen2 battle: RUN (menuIndex " .. b.menuIndex .. ")")
    b.phase = "moves"
    aim2()
    click2(60, 15 * 8 + 3)                           -- move 3 on tile row 15
    check(b.moveIndex == 3, "gen2 battle: move 3 (moveIndex " .. b.moveIndex .. ")")
    b.phase, b.messageTimer, b.nicknameIndex = "ask-nickname", 0, 1
    aim2()
    click2(17 * 8, 10 * 8 + 2)
    check(b.nicknameIndex == 2, "gen2 battle: nickname NO")

    -- party: rows, CANCEL, drag SWITCH, submenu
    local PartyMenu2 = require("src.ui.gen2.PartyMenu")
    panel.scale, panel.ox, panel.oy = 4, 80, 12
    local beganFrom
    local pm = setmetatable({ party = { {}, {}, {} }, index = 1, wantsSubmenu = true,
      beginSwitch = function(self, i) beganFrom = i; self.switchFrom = i end,
      storeCursor = function() end }, PartyMenu2)
    states[1] = pm
    aim2()
    click2(80, (1 + 2 * 2) * 8 + 3)                 -- mon 3 row
    send("released", 80, (1 + 2 * 2) * 8 + 3, 1)
    check(pm.index == 3 and taps[#taps] == "a", "gen2 party: click mon 3")
    click2(20, (1 + 3 * 2) * 8 + 3)                 -- CANCEL row
    check(pm.index == 4, "gen2 party: CANCEL")
    local n = #taps
    send("pressed", 80, 1 * 8 + 3, 1); send("moved", 80, 3 * 8 + 3); send("moved", 80, 5 * 8 + 3)
    check(beganFrom == 1 and pm.index == 3, "gen2 party: drag uses beginSwitch, cursor follows")
    send("released", 80, 5 * 8 + 3, 1)
    check(#taps == n + 1 and taps[#taps] == "a", "gen2 party: drop confirms with A")
    pm.switchFrom = nil
    pm.submenu = { items = { {}, {}, {} }, index = 1 }
    local tx, ty = PartyMenu2.submenuLabelCoord(3, 2)
    aim2()
    click2(tx * 8 + 4, ty * 8 + 3)
    check(pm.submenu.index == 2, "gen2 party submenu row 2")

    -- pack: list rows, pocket arrows, submenu, quantity wheel
    local PackMenu = require("src.ui.gen2.PackMenu")
    local pk = setmetatable({ index = 1, scroll = 0, rows = { {}, {}, {}, {}, {}, {}, {} },
      total = function(self) return #self.rows + 1 end, submenuColumn = function() return 13 end }, PackMenu)
    states[1] = pk
    aim2()
    click2(80, (2 + 2 * 2) * 8 + 3)                 -- 3rd item
    check(pk.index == 3 and taps[#taps] == "a", "gen2 pack: 3rd item")
    click2(3, 4)
    check(taps[#taps] == "left", "gen2 pack: left pocket arrow")
    click2(11, 4)
    check(taps[#taps] == "right", "gen2 pack: right pocket arrow")
    hooks["input.wheel"](function() end, game, -1)
    check(pk.scroll == 1 and pk.index == 3, "gen2 pack: wheel scrolls items")
    -- the bag picture opens the pocket whose part was clicked
    pk.pocketIndex = 1
    pk.switchPocket = function(self, delta) self.pocketIndex = self.pocketIndex + delta end
    local function bag(px, py)
      local count = #taps
      send("pressed", px, py, 1)
      check(#taps == count, "gen2 bag: a pocket click presses no button")
      return PackMenu.POCKETS[pk.pocketIndex].id
    end
    check(bag(20, 28) == "KEY_ITEM", "gen2 bag: top = KEY ITEMS")
    check(bag(20, 43) == "BALL", "gen2 bag: front pocket = BALLS")
    check(bag(34, 38) == "TM_HM", "gen2 bag: right pouch = TM/HM")
    check(bag(8, 38) == "ITEM", "gen2 bag: left pouch = ITEMS")
    -- the header's item arrows
    pk.index, pk.scroll = 1, 0
    local count = #taps
    send("pressed", 85, 4, 1)
    check(pk.scroll == 1 and pk.index == 2 and #taps == count, "gen2 pack: down arrow scrolls the list")
    send("pressed", 95, 4, 1)
    check(pk.scroll == 0 and #taps == count, "gen2 pack: up arrow scrolls back")
    local rows = pk.rows
    pk.rows, pk.index = { {}, {} }, 1
    send("pressed", 85, 4, 1)
    check(taps[#taps] == "down", "gen2 pack: short list, down arrow moves the cursor")
    send("pressed", 95, 4, 1)
    check(taps[#taps] == "up", "gen2 pack: short list, up arrow moves it back")
    pk.rows, pk.index, pk.scroll = rows, 3, 1
    pk.submenu = { rows = { "USE", "GIVE", "TOSS", "QUIT" }, index = 1 }
    -- 4 rows at column 13: bottom 11, top 3, row 3 label on tile row 8
    aim2()
    click2(15 * 8, 8 * 8 + 3)
    check(pk.submenu.index == 3, "gen2 pack submenu: TOSS")
    pk.submenu = nil
    pk.qtyState = { qty = 1, max = 10 }
    hooks["input.wheel"](function() end, game, 1)
    check(taps[#taps] == "up", "gen2 pack quantity: wheel up = +1")
    pk.qtyState = nil

    -- mart: top menu, buy list
    local MartMenu = require("src.ui.gen2.MartMenu")
    local mm = setmetatable({ phase = "top", topIndex = 1, index = 1, scroll = 0,
      entries = { {}, {}, {}, {}, {} }, total = function(self) return #self.entries + 1 end }, MartMenu)
    states[1] = mm
    aim2()
    click2(30, 6 * 8 + 2)                            -- QUIT on tile row 6
    check(mm.topIndex == 3, "gen2 mart: QUIT")
    mm.phase = "buy"
    aim2()
    click2(40, 8 * 8 + 2)                            -- 3rd item on tile row 8
    check(mm.index == 3, "gen2 mart: buy 3rd item")

    -- center PC
    local CenterPcMenu = require("src.ui.gen2.CenterPcMenu")
    local cp = setmetatable({ entries = { {}, {}, {}, {} }, index = 1 }, CenterPcMenu)
    states[1] = cp
    aim2()
    click2(40, 6 * 8 + 2)
    check(cp.index == 3, "gen2 PC: 3rd entry")

    -- confirmations: a click picks YES or NO, a click elsewhere confirms nothing
    local function ask(name, state, field, boxX)
      states[1] = state
      aim2()
      local count = #taps
      click2(80, 130)                                 -- away from the box
      check(#taps == count, name .. ": click outside YES/NO does nothing")
      click2((boxX + 2) * 8, 10 * 8 + 2)
      check(state[field] == 2 and #taps == count + 1 and taps[#taps] == "a",
        name .. ": click NO")
      click2((boxX + 2) * 8, 8 * 8 + 2)
      check(state[field] == 1 and #taps == count + 2, name .. ": click YES")
    end
    local SaveMenu = require("src.ui.gen2.SaveMenu")
    local sv = setmetatable({ phase = "overwrite", choice = 1, page = 1, pages = { {} },
      yesNoVisible = function() return true end }, SaveMenu)
    ask("gen2 save", sv, "choice", 0)
    sv.yesNoVisible = function() return false end     -- still typing
    local count = #taps
    click2(16, 10 * 8 + 2)
    check(#taps == count, "gen2 save: no click while the question types")
    sv.pages = { {}, {} }
    click2(80, 130)
    check(#taps == count + 1 and taps[#taps] == "a", "gen2 save: click turns the page")

    local StartMenu = require("src.ui.gen2.StartMenu")
    local function quitList()
      return Chrome.List.new({ items = { "A", "B" }, x = 12, y = 2, spacing = 2 })
    end
    local st = setmetatable({ phase = "confirm", confirmChoice = 2, list = quitList(),
      promptTyping = function() return false end }, StartMenu)
    ask("gen2 QUIT", st, "confirmChoice", 0)
    st.phase, st.confirmChoice = "confirmContest", 1
    ask("gen2 contest", st, "confirmChoice", 14)
    st.phase = nil
    aim2()
    click2(110, 4 * 8 + 2)
    check(st.list.index == 2, "gen2 START list still clickable")

    local MainMenu = require("src.ui.gen2.MainMenu")
    states[1] = setmetatable({ phase = "confirm", list = quitList() }, MainMenu)
    count = #taps
    click2(80, 130)
    check(#taps == count + 1 and taps[#taps] == "a", "gen2 CONTINUE panel: click = A")

    local PcMenu = require("src.ui.gen2.PcMenu")
    local box = setmetatable({ picking = true, savePhase = "confirm", saveChoice = 1, savePage = 1,
      savePages = function() return { {} } end,
      saveYesNoVisible = function() return true end }, PcMenu)
    ask("gen2 change box", box, "saveChoice", 14)
    box.savePhase, box.saveChoice = "overwrite", 1    -- new question, pointer resting
    count = #taps
    click2(16 * 8, 8 * 8 + 2)
    check(#taps == count, "gen2 change box: overwrite question needs aiming again")

    local fg = setmetatable({ phase = "choose-forget", forgetIndex = 1, messageTimer = 0,
      game = { options = {} }, battlePanelScale = function() return 4 end,
      pendingLearn = { index = 1 }, battle = { party = { { moves = { {}, {}, {}, {} } } } } }, BattleState2)
    states[1] = fg
    aim2()
    count = #taps
    click2(20, 130)
    check(#taps == count, "gen2 forget move: click outside does nothing")
    click2(80, 8 * 8 + 2)                             -- 3rd move on tile row 8
    check(fg.forgetIndex == 3 and taps[#taps] == "a", "gen2 forget move: 3rd")
    fg.wideLayout = function() return true end
    count = #taps
    click2(80, 8 * 8 + 2)
    check(#taps == count, "gen2 wide battle: blind click on a question does nothing")
    GameVersion.set("red")
  end

  -- 18. Gen 2: the rest of the screens. Each: a click on a row moves that
  -- screen's own cursor and presses the button; a click in the air presses
  -- nothing
  do
    require("src.core.GameVersion").set("gold")
    local Sandbox = require("src.mods.Sandbox")
    local env = Sandbox.envFor({ modId = "mouse_touch_support", permissions = { engine_internals = true } })
    local hooks, taps = {}, {}
    local mod = {
      audit = auditRegions,
      options = { get = function() return "on" end },
      hooks = { wrap = function(_, name, cb) hooks[name] = cb end },
      input = { tap = function(_, _, btn) taps[#taps + 1] = btn end },
    }
    local shared = assert(Sandbox.compile(readMod("mouse_gen1.lua"), "@mouse_gen1.lua", env))()(nil)
    local adapter = assert(Sandbox.compile(readMod("mouse_gen2.lua"), "@mouse_gen2.lua", env))()(require("src.core.Game2"), shared)
    assert(Sandbox.compile(readMod("mouse.lua"), "@mouse.lua", env))()(mod, adapter)
    local states = {}
    local game = { input = {}, stack = { states = states, top = function() return states[#states] end } }
    hooks["render.hud"](function() end, game, { width = 800, height = 600, gameX = 80, gameY = 12, scale = 4 })
    local function send(phase, px, py, button)
      hooks["input.pointer"](function() end, game,
        { phase = phase, source = "mouse", x = 80 + px * 4, y = 12 + py * 4, button = button })
    end
    local function show(name, fields)
      local class = require("src.ui.gen2." .. name)
      local state = setmetatable(fields, { __index = function(_, k) return class[k] end })
      -- the adapter finds the class through __index == class
      setmetatable(fields, class)
      states[1] = state
      send("moved", -20, -20); send("moved", -2, -20)
      return state
    end
    local function press(px, py)
      local n = #taps
      send("pressed", px, py, 1); send("released", px, py, 1)
      return taps[n + 1]
    end
    local function expect(label, px, py, button, got)
      local tapped = press(px, py)
      check(tapped == button and (not got or got()),
        label .. " (tap " .. tostring(tapped) .. ")")
    end

    local s = show("OptionsMenu", { index = 1, scroll = 0,
      layout = function() return { { index = 1, labelY = 2, valueY = 3 }, { index = 2, labelY = 4, valueY = 5 } }, false end })
    expect("gen2 options: 2nd row", 80, 36, "a", function() return s.index == 2 end)
    expect("gen2 options: air", 80, 120, nil)

    s = show("NamingScreen", { row = 0, col = 0, bottomRow = function() return 4 end,
      keyboardTop = function() return 8 end })
    expect("gen2 naming: letter", 6 * 8 + 3, 10 * 8 + 3, "a", function() return s.row == 1 and s.col == 2 end)
    expect("gen2 naming: END", 130, 16 * 8 + 3, "a", function() return s.row == 4 and s.col == 6 end)
    expect("gen2 naming: air", 80, 20, nil)

    s = show("NamePick", { cursor = 1, items = { "NEW", "GOLD", "HIRO" } })
    expect("gen2 name pick: 3rd", 30, 6 * 8 + 2, "a", function() return s.cursor == 3 end)

    s = show("GenderSelect", { cursor = 1, menuOpen = function() return true end })
    expect("gen2 gender: 2nd", 70, 8 * 8 + 2, "a", function() return s.cursor == 2 end)

    s = show("PokedexMenu", { view = "list", index = 1, scroll = 0, rows = { {}, {}, {}, {}, {}, {}, {}, {}, {} },
      mode = function() return "NEW" end })
    expect("gen2 dex: 3rd name", 100, 3 * 16 + 2, "a", function() return s.index == 3 end)
    expect("gen2 dex: OPTION caption", 30, 139, "select")
    expect("gen2 dex: SEARCH caption", 100, 139, "start")
    expect("gen2 dex: air", 20, 30, nil)
    hooks["input.wheel"](function() end, game, -1)
    check(s.scroll == 1, "gen2 dex: wheel scrolls")
    s.view, s.entryAction = "entry", 1
    send("moved", -20, -20); send("moved", -2, -20)
    expect("gen2 dex entry: CRY", 95, 139, "a", function() return s.entryAction == 3 end)
    expect("gen2 dex entry: the P.1 tab turns the page (PAGE)", 14, 80, "a", function() return s.entryAction == 1 end)
    s.entryAction = 3
    send("moved", 80, 105)
    check(s.entryAction == 3, "gen2 dex entry: hovering the text leaves the arrow alone")
    expect("gen2 dex entry: a click on the text turns the page (PAGE)", 80, 105, "a", function() return s.entryAction == 1 end)

    s = show("SummaryMenu", { page = 2, moveIndex = 1, moveList = function() return { {}, {}, {} } end })
    expect("gen2 summary: moves open", 100, 100, "select")
    expect("gen2 summary: air", 20, 30, nil, function() return s.page == 2 end)
    s.turnPage = function(self, d) self.page = self.page + d end
    send("moved", 142, 50)
    check(s.page == 2, "gen2 summary: hover leaves the page")
    expect("gen2 summary: blue square", 142, 50, nil, function() return s.page == 3 end)
    expect("gen2 summary: pink square", 110, 50, nil, function() return s.page == 1 end)
    expect("gen2 summary: green square", 126, 50, nil, function() return s.page == 2 end)
    expect("gen2 summary: left arrow", 99, 50, "left")
    expect("gen2 summary: right arrow", 155, 50, "right")
    s.mon = { isEgg = true }
    expect("gen2 egg card: a click anywhere = A", 20, 30, "a")
    s.mon = nil
    s.moveDetail = true
    send("moved", -20, -20); send("moved", -2, -20)
    expect("gen2 move screen: 3rd move", 40, 7 * 8 + 4, "a", function() return s.moveIndex == 3 end)
    expect("gen2 move screen: air", 80, 130, nil)

    s = show("BoxMenu", { index = 1, scroll = 0, mode = "move", total = function() return 4 end })
    expect("gen2 box: 2nd mon", 100, 6 * 8 + 2, "a", function() return s.index == 2 end)
    expect("gen2 box: right arrow", 154, 12, "right")
    expect("gen2 box: air", 30, 60, nil)
    s.phase, s.submenuIndex, s.submenuRows = "submenu", 1, function() return { {}, {}, {}, {} } end
    send("moved", -20, -20); send("moved", -2, -20)
    expect("gen2 box submenu: 3rd", 110, 10 * 8 + 2, "a", function() return s.submenuIndex == 3 end)

    local chosen
    s = show("Pokegear", { mode = "strip", cardIndex = 1, cards = { { id = "clock", iconX = 0 }, { id = "map", iconX = 2 } },
      card = function(self) return self.cards[self.cardIndex] end,
      switchCard = function(self, id) chosen = id; self.cardIndex = 2; return true end,
      stopRadio = function() end })
    send("moved", 20, 8)
    check(s.cardIndex == 1, "gen2 pokegear: hover leaves the tab alone")
    expect("gen2 pokegear: map icon", 20, 8, nil, function() return s.cardIndex == 2 and s.mode == "card" end)
    s.mode, s.cardIndex, s.cursorLimits = "card", 1, function() return 0, 1 end
    send("moved", -20, -20); send("moved", -2, -20)
    expect("gen2 pokegear: tab switches without a button", 20, 8, nil, function() return chosen == "map" end)
    -- Modern Field Moves' free cursor: follows the mouse, a click asks (A)
    local cursor = { x = 0, y = 0, index = -1, name = "" }
    local saffron = { x = 100, y = 68, index = 72, name = "SAFFRON" }
    s = show("Pokegear", { mode = "strip", cardIndex = 1, cards = { { id = "map", iconX = 2 } },
      card = function(self) return self.cards[1] end, region = function() return "kanto" end,
      landmarks = { landmarks = { S = saffron, J = { x = 60, y = 68, index = 5, name = "JOHTO" } } },
      freeCursor = cursor })
    send("moved", 101, 69)
    check(cursor.x == 100 and cursor.y == 68 and cursor.index == 72 and s.hoverLocation == saffron
      and s.mode == "strip", "gen2 free cursor: hover snaps to the town under the mouse")
    send("moved", 40, 100)
    check(cursor.x == 40 and cursor.y == 100 and cursor.index == -1, "gen2 free cursor: follows over empty map")
    send("moved", 60, 68)
    check(cursor.index == -1, "gen2 free cursor: other region's towns are not there")
    expect("gen2 free cursor: click a town", 100, 68, "a", function() return s.mode == "card" and cursor.index == 72 end)
    -- without other mods: the same free look, no button, keys take over again
    local own = { x = 20, y = 30, name = "HERE" }
    s = show("Pokegear", { mode = "card", cardIndex = 1, cards = { { id = "map", iconX = 2 } },
      card = function(self) return self.cards[1] end, region = function() return "kanto" end,
      landmarks = { landmarks = { S = saffron } }, mapCursor = 50,
      mapLandmark = function() return own end })
    send("moved", 101, 69)
    check(s:mapLandmark() == saffron and s.mapCursor == 50, "gen2 plain map: hover shows the town")
    send("moved", 40, 100)
    local blank = s:mapLandmark()
    check(blank.x == 40 and blank.y == 100 and blank.name == "", "gen2 plain map: cursor is free")
    expect("gen2 plain map: a click flies nowhere", 100, 68, nil, function() return s:mapLandmark() == saffron end)
    s.mapCursor = 51
    check(s:mapLandmark() == own, "gen2 plain map: the keys take the cursor back")

    s = show("HeldItemMenu", { index = 1 })
    expect("gen2 held item: 2nd", 120, 16 * 8 + 2, "a", function() return s.index == 2 end)
    expect("gen2 held item: air", 30, 30, nil)
    s.confirm = { page = 1, pages = { {} }, choice = 1 }
    send("moved", -20, -20); send("moved", -2, -20)
    expect("gen2 held item: NO", 130, 10 * 8 + 2, "a", function() return s.confirm.choice == 2 end)

    s = show("MailMenu", { index = 1 })
    expect("gen2 mail: 3rd", 100, 16 * 8 + 2, "a", function() return s.index == 3 end)
    s = show("MailboxMenu", { index = 1, scroll = 0, count = function() return 3 end })
    expect("gen2 mailbox: 2nd", 90, 5 * 8 + 2, "a", function() return s.index == 2 end)
    s = show("MailCompose", { row = 0, col = 0 })
    expect("gen2 mail keyboard", 5 * 8 + 3, 9 * 8 + 3, "a", function() return s.row == 1 and s.col == 2 end)
    s = show("DayCareMenu", {})
    expect("gen2 day care text: air", 30, 30, nil)
    expect("gen2 day care text: click on the box goes on", 30, 120, "a")
    s = show("DayCareMenu", { confirm = { page = 1, pages = { {} }, choice = 1 }, yesNoVisible = function() return false end })
    expect("gen2 day care: the YES / NO box is not there while the question types", 130, 8 * 8 + 4, nil)
    s.yesNoVisible = function() return true end
    expect("gen2 day care: NO once the box is shown", 130, 10 * 8 + 4, "a", function() return s.confirm.choice == 2 end)
    s = show("TradeMenu", { confirm = { page = 1, pages = { {} }, choice = 1 } })
    expect("gen2 trade: air", 30, 30, nil)
    s = show("MoveDeleter", { row = 1, list = { {}, {}, {} } })
    expect("gen2 move deleter: 2nd", 40, 5 * 8 + 4, "a", function() return s.row == 2 end)
    s = show("BankOfMom", { position = 0 })
    expect("gen2 bank: digit", 15 * 8 + 3, 50, nil, function() return s.position == 2 end)
    expect("gen2 bank: OK on the label", 30, 50, "a")
    s = show("BattleTowerMenu", { phase = "pick" })
    expect("gen2 tower: up arrow", 132, 66, "up")
    expect("gen2 tower: air", 30, 30, nil)
    s = show("BuenaPassword", { index = 1, count = function() return 3 end })
    expect("gen2 password: 3rd", 40, 6 * 8 + 2, "a", function() return s.index == 3 end)
    s = show("ContestMenu", { choice = 1 })
    expect("gen2 contest switch: NO", 130, 10 * 8 + 2, "a", function() return s.choice == 2 end)
    s = show("ElevatorMenu", { index = 1, scroll = 0, floors = { {}, {}, {} } })
    expect("gen2 elevator: 2nd floor", 120, 4 * 8 + 2, "a", function() return s.index == 2 end)
    s = show("DecorationMenu", { mode = "items", index = 1, scroll = 0, rows = { {}, {}, {} } })
    expect("gen2 decorations: 3rd", 40, 6 * 8 + 2, "a", function() return s.index == 3 end)
    s = show("InitClock", { phase = "hour" })
    expect("gen2 clock: up arrow", 40, 7 * 8, "up")
    expect("gen2 clock: air", 140, 20, nil)
    s = show("SlotMachine", { phase = "bet", betIndex = 1 })
    expect("gen2 slots: bet row 3", 135, 16 * 8 + 2, "a", function() return s.betIndex == 3 end)
    s = show("CardFlip", { phase = "bet", cursorX = 2, cursorY = 2 })
    local bx, by = require("src.ui.gen2.CardFlip").cursorBounds({ cursorX = 4, cursorY = 5 })
    expect("gen2 card flip: a cell", bx + 4, by + 4, "a", function() return s.cursorX == 4 and s.cursorY == 5 end)
    s = show("UnownPuzzle", { cursor = 0 })
    expect("gen2 puzzle: cell 7", 8 + 24 + 5, 24 + 5, "a", function() return s.cursor == 7 end)
    expect("gen2 puzzle: quit strip", 80, 130, "start")
    require("src.core.GameVersion").set("red")
  end

  -- 19. the left button is a mouse: text box, the thing in front of the
  -- player, cutscenes; nothing in the air or on unknown screens
  do
    local TextBox = require("src.render.TextBox")
    local hooks, taps, game, states = setup()
    states[1] = setmetatable({ boxTx = 0, boxTy = 12, boxTw = 20, boxTh = 6 }, TextBox)
    click(hooks, game, 80, 40)
    check(#taps == 0, "gen1 dialogue: click above the box does nothing")
    click(hooks, game, 80, 120)
    check(taps[1] == "a", "gen1 dialogue: click on the box = A")
    states[1] = { draw = function() end }
    local n = #taps
    local _, passed = click(hooks, game, 80, 120)
    check(#taps == n and passed, "unknown screen: left button passes, no A")
    click(hooks, game, 80, 120, 2)
    check(taps[#taps] == "b", "unknown screen: right button = B")
    states[1] = setmetatable({}, require("src.ui.TrainerCard"))
    click(hooks, game, 10, 10)
    check(taps[#taps] == "a", "gen1 cutscene / card: click anywhere = A")

    -- Gen 1 overworld: player at cell (10, 10) facing up
    local R = { Sp = 4, pw = 640, ph = 576, vx = 0, vy = 0, dpiX = 1, dpiY = 1, lift = 0 }
    game.renderer = { frameRects = function() return R end,
      worldViewSize = function() return 160, 144 end }
    states[1] = { isOverworld = true, camera = { x = 96, y = 96 },
      player = { px = 160, py = 160, cellX = 10, cellY = 10,
        facingCell = function() return 10, 9 end } }
    local function at(x, y)
      local count = #taps
      hooks["input.pointer"](function() end, game, { phase = "pressed", source = "mouse", x = x, y = y, button = 1 })
      return taps[count + 1]
    end
    local zoom = require("src.render.Zoom").scale(4)
    local ox, oy = math.floor((640 - 160 * zoom) / 2), math.floor((576 - 144 * zoom) / 2)
    check(at(ox + (160 - 96 + 8) * zoom, oy + (144 - 96 + 8) * zoom) == "a", "gen1 world: click the cell in front")
    check(at(ox + 4 * zoom, oy + 4 * zoom) == nil, "gen1 world: click elsewhere does nothing")

    -- Gen 2 overworld: no state on the stack, facing right
    require("src.core.GameVersion").set("gold")
    local Sandbox = require("src.mods.Sandbox")
    local env = Sandbox.envFor({ modId = "mouse_touch_support", permissions = { engine_internals = true } })
    local h2, t2 = {}, {}
    local mod = { options = { get = function() return "on" end },
      hooks = { wrap = function(_, name, cb) h2[name] = cb end },
      input = { tap = function(_, _, btn) t2[#t2 + 1] = btn end } }
    local shared = assert(Sandbox.compile(readMod("mouse_gen1.lua"), "@mouse_gen1.lua", env))()(nil)
    local adapter = assert(Sandbox.compile(readMod("mouse_gen2.lua"), "@mouse_gen2.lua", env))()(require("src.core.Game2"), shared)
    assert(Sandbox.compile(readMod("mouse.lua"), "@mouse.lua", env))()(mod, adapter)
    local g2 = { input = {}, phase = "play", stack = { states = {}, top = function() end },
      world = { camera = { x = 100, y = 100 }, pixelZoomScale = function() return 4 end,
        facingObjectCell = function() return 11, 10 end,
        player = { px = 160, py = 160, cellX = 10, cellY = 10, facing = "right" } } }
    local d = require("src.render.Playfield").ratio()
    local function go(wx, wy)
      local count = #t2
      h2["input.pointer"](function() end, g2, { phase = "pressed", source = "mouse",
        x = (wx - 100) * 4 / d, y = (wy - 100) * 4 / d, button = 1 })
      return t2[count + 1]
    end
    check(go(184, 168) == "a", "gen2 world: click the cell in front")
    check(go(120, 120) == nil, "gen2 world: click elsewhere does nothing")
    -- TILT camera: click where the tilted ground and the standing sprite are
    local Tilt = require("src.render.Tilt")
    local Playfield = require("src.render.Playfield")
    local oldAngle, oldLevel = Tilt.angle, Tilt.level
    Tilt.angle, Tilt.level = math.rad(35), 2
    local W, H = Playfield.dimensions()
    local pw, ph = math.floor(W * d + 0.5), math.floor(H * d + 0.5)
    local gw, gh = math.ceil(pw * Tilt.viewGrowth()), math.ceil(ph * Tilt.viewGrowth())
    local function tilted(wx, wy)
      local sx, sy = Tilt.groundPoint((wx - 100) * 4, (wy - 100) * 4, gw, gh)
      local count = #t2
      h2["input.pointer"](function() end, g2, { phase = "pressed", source = "mouse",
        x = (sx + (pw - gw) / 2) / d, y = (sy + (ph - gh) / 2) / d, button = 1 })
      return t2[count + 1]
    end
    check(tilted(184, 168) == "a", "gen2 tilt: click the tilted cell in front")
    check(tilted(184, 220) == nil, "gen2 tilt: click below it does nothing")
    Tilt.angle, Tilt.level = oldAngle, oldLevel
    g2.world.waitButton = {}
    check(go(120, 120) == "a", "gen2 world: a picture waiting for A takes a click")
    require("src.core.GameVersion").set("red")
  end

  -- 20. Gen 2: DYNAMIC layout, other mods' menus, online list, finger on a
  -- tab; Gen 1: tilt camera, palette editor
  do
    require("src.core.GameVersion").set("gold")
    local Sandbox = require("src.mods.Sandbox")
    local function boot(os_)
      local env = Sandbox.envFor({ modId = "mouse_touch_support", permissions = { engine_internals = true } })
      local hooks, taps = {}, {}
      local mod = { options = { get = function() return "on" end },
        hooks = { wrap = function(_, n, cb) hooks[n] = cb end },
        input = { tap = function(_, _, b) taps[#taps + 1] = b end } }
      local getOS = love.system.getOS
      if os_ then love.system.getOS = function() return os_ end end
      local shared = assert(Sandbox.compile(readMod("mouse_gen1.lua"), "@mouse_gen1.lua", env))()(nil)
      local adapter = assert(Sandbox.compile(readMod("mouse_gen2.lua"), "@mouse_gen2.lua", env))()(require("src.core.Game2"), shared)
      assert(Sandbox.compile(readMod("mouse.lua"), "@mouse.lua", env))()(mod, adapter)
      love.system.getOS = getOS
      local states = {}
      local game = { input = {}, stack = { states = states, top = function() return states[#states] end,
        visibleBase = function() return 1 end } }
      hooks["render.hud"](function() end, game, { width = 800, height = 600, gameX = 80, gameY = 12, scale = 4 })
      local function send(phase, px, py, source)
        return hooks["input.pointer"](function() end, game, { phase = phase, source = source or "mouse",
          id = 1, x = 80 + px * 4, y = 12 + py * 4, button = 1 })
      end
      local function press(px, py)
        send("moved", -20, -20); send("moved", -2, -20)
        local n = #taps
        send("pressed", px, py); send("released", px, py)
        return taps[n + 1]
      end
      return hooks, taps, game, states, press, send
    end
    local hooks, taps, game, states, press = boot()
    local Chrome = require("src.ui.gen2.Chrome")
    local StartMenu = require("src.ui.gen2.StartMenu")
    game.uiDock = function() return { dx = 40, dy = 20, dt = -3 } end
    local st = setmetatable({ list = Chrome.List.new({ items = { "A", "B", "C" }, x = 12, y = 2, spacing = 2 }) }, StartMenu)
    states[1] = st
    check(press(150, 6 * 8 - 1) == "a" and st.list.index == 3, "gen2 dynamic: START list at the top right")
    local TextBox = require("src.render.TextBox")
    states[1] = setmetatable({ boxTx = 0, boxTy = 12, boxTw = 20, boxTh = 6 }, TextBox)
    check(press(80, 100) == nil and press(80, 150) == "a", "gen2 dynamic: dialogue at the bottom edge")
    local ChoiceBox = require("src.ui.ChoiceBox")
    local cb = ChoiceBox.new(game, function() end)
    states[1] = cb
    check(press((cb.tx + 2) * 8, (cb.ty + cb.firstItem + 2) * 8 + 22) == "a" and cb.index == 2,
      "gen2 dynamic: YES/NO moved down")
    game.uiDock = nil
    local Menu = require("src.ui.Menu")
    local m = Menu.new(game, { { label = "A" }, { label = "B" }, { label = "C" } }, { tx = 10, ty = 0, tw = 10 })
    states[1] = m
    local mth = m.th
    check(press(100, (m.ty + mth - 2 - 1 * 2) * 8 + 2) == "a" and m.index == 2,
      "gen2: another mod's menu (index " .. m.index .. ")")
    local UnionList = require("src.ui.gen2.union.List")
    local ul = UnionList.new(game, "ROOM", { { label = "A" }, { label = "B" } })
    states[1] = ul
    check(press(40, 5 * 8 + 2) == "a" and ul.index == 2, "gen2 online list: 2nd entry")

    local _, t3, _, s3, _, send3 = boot("Android")
    local Pokegear = require("src.ui.gen2.Pokegear")
    local gear = setmetatable({ mode = "strip", cardIndex = 1, cards = { { id = "clock", iconX = 0 }, { id = "radio", iconX = 6 } },
      card = function(self) return self.cards[self.cardIndex] end,
      switchCard = function(self) self.cardIndex = 2 end, stopRadio = function() end }, Pokegear)
    s3[1] = gear
    send3("pressed", 56, 8, "touch"); send3("released", 56, 8, "touch")
    check(gear.cardIndex == 2 and gear.mode == "card" and #t3 == 0, "gen2 touch: a finger opens a Pokegear tab")

    require("src.core.GameVersion").set("red")
    local PaletteScreen = require("src.ui.PaletteScreen")
    local h4, t4, g4, s4 = setup()
    local items = {}
    for i = 1, 30 do items[i] = { label = "P" .. i } end
    local pal = setmetatable({ game = g4, index = 1, scroll = 0, items = function() return items end,
      isGrid = function() return false end }, PaletteScreen)
    s4[1] = pal
    aim(h4, g4)
    click(h4, g4, 60, 16 + 2 * 8 + 3)
    check(pal.index == 3 and t4[#t4] == "a", "gen1 palette list: 3rd row")
    h4["input.wheel"](function() end, g4, -1)
    check(pal.scroll == 1, "gen1 palette list: wheel scrolls")
    pal.isGrid, pal.scroll = function() return true end, 0
    aim(h4, g4)
    click(h4, g4, 2 + 32 + 10, 14 + 24 + 10)
    check(pal.index == 7, "gen1 palette grid: swatch 7")
  end

  -- 21. LINK: the cable club's stages and the online rooms' preparation
  do
    require("src.core.GameVersion").set("red")
    local LinkState = require("src.link.LinkState")
    local hooks, taps, game, states = setup()
    game.save = { party = { {}, {}, {} } }
    local ls = setmetatable({ game = game, stage = "menu", index = 1 }, LinkState)
    states[1] = ls
    local function fresh() aim(hooks, game) end
    local function press(px, py)
      fresh()
      local n = #taps
      click(hooks, game, px, py)
      return taps[n + 1]
    end
    check(press(60, 68) == "a" and ls.index == 2, "link menu: JOIN A GAME")
    check(press(60, 110) == nil, "link menu: air does nothing")
    ls.stage = "addrEntry"
    ls.addr = LinkState.addrEntry("192.168.0.14")
    check(press(3 * 8 + 3, 66) == nil and ls.addr.pos == 3, "link address: pick a character")
    check(press(40, 129) == "a", "link address: connect line")
    check(press(120, 129) == "b", "link address: back")
    local n = #taps
    hooks["input.wheel"](function() end, game, 1)
    check(taps[n + 1] == "up", "link address: wheel changes the digit")
    ls.stage = "battleOptions"
    check(press(100, 58) == "up", "link battle options: level cycles")
    ls.stage = "trade"
    ls.trade = { stage = "picking", theirParty = { {}, {} } }
    check(press(40, 2 * 8 + 3) == "a" and ls.side == "mine" and ls.index == 2, "link trade: my 2nd")
    check(press(40, 64 + 2 * 8 + 3) == "a" and ls.side == "theirs" and ls.theirIndex == 2, "link trade: their 2nd")
    check(press(30, 130) == "a" and ls.side == "cancel", "link trade: CANCEL")
    ls.pickChoice = 1
    check(press(120, 130) == "a" and ls.pickChoice == 2, "link trade: TRADE, not STATS")
    ls.pickChoice, ls.trade.stage, ls.willText, ls.confirmChoice = nil, "confirming", { done = true }, 1
    check(press(110, 82) == "a" and ls.confirmChoice == 2, "link trade: confirm NO")
    check(press(30, 40) == nil, "link trade confirm: air does nothing")
    -- the question appears under a resting pointer: first click only moves
    ls.willText, ls.confirmChoice = { done = false }, 2
    fresh()
    click(hooks, game, 110, 66)
    ls.willText = { done = true }
    n = #taps
    click(hooks, game, 110, 66)
    check(#taps == n and ls.confirmChoice == 1, "link trade: a new question needs aiming")

    local function prepCase(name, key)
      local Screen = require("src.ui.union.prep." .. name)
      local source = { cursor = 1, step = "x", scroll = 0,
        page = function(self) return { title = "t", lines = {}, info = {}, items = { { label = "A" }, { label = "B" } }, cursor = self.cursor, step = "x" } end,
        label = function(_, v) return tostring(v) end, formatLines = function() return {} end,
        formatGroups = function() return {} end, fitGroups = function() return {} end }
      states[1] = setmetatable({ game = game, [key] = source }, Screen)
      local L = Screen.layout and Screen.layout(source:page(), source)
        or require("src.ui.union.prep." .. name:gsub("Gen2", "Gen1")).layout(source:page(), source)
      check(press(60, (L.infoH + 2) * 8 + 3) == "a" and source.cursor == 2, name .. ": 2nd item")
    end
    prepCase("Gen1BattlePrep", "model")
    prepCase("Gen1TradePrep", "ctl")
  end

  -- 22. typing names, mail, the address and the bank on a real keyboard
  do
    local Sandbox = require("src.mods.Sandbox")
    local function boot(version, generation, option)
      require("src.core.GameVersion").set(version)
      local env = Sandbox.envFor({ modId = "mouse_touch_support", permissions = { engine_internals = true } })
      local hooks, taps = {}, {}
      local mod = { options = { get = function(_, k) if k == "keyboard_typing" then return option or "on" end end },
        hooks = { wrap = function(_, n, cb) hooks[n] = cb end },
        input = { tap = function(_, _, b) taps[#taps + 1] = b end } }
      assert(Sandbox.compile(readMod("typing.lua"), "@typing.lua", env))()(mod, generation)
      local states = {}
      local game = { data = {}, stack = { states = states, top = function() return states[#states] end } }
      local function key(k, phase)
        local passed = false
        hooks["input.key"](function() passed = true end, game, { phase = phase or "pressed", key = k })
        return passed
      end
      local function typed(...)
        for _, k in ipairs({ ... }) do key(k); key(k, "released") end
      end
      local function step() hooks["input.step"](function() end, game, 0) end
      return states, key, typed, taps, step
    end

    local states, key, typed, _, step = boot("red", 1)
    local NamingScreen = require("src.ui.NamingScreen")
    local done
    local ns = setmetatable({ game = {}, glyphs = {}, maxLen = 7, row = 1, col = 1,
      confirm = function(self) done = table.concat(self.glyphs) end }, NamingScreen)
    states[1] = ns
    step()
    check(ns.lower == true, "typing gen1: the keyboard opens in small letters")
    key("lshift")
    check(ns.lower == false, "typing gen1: Shift held shows capitals")
    typed("r"); key("lshift", "released")
    check(ns.lower == true, "typing gen1: released shows small letters")
    ns.lower = false; step()
    check(ns.lower == false, "typing gen1: the screen's own case key still works")
    typed("e", "d", "space", ".")
    check(table.concat(ns.glyphs) == "Red <DOT>", "typing gen1: letters, case, dot (" .. table.concat(ns.glyphs) .. ")")
    key("capslock"); key("capslock", "released")
    check(ns.lower == false, "typing gen1: Caps Lock shows capitals")
    key("capslock"); key("capslock", "released")
    check(ns.lower == true, "typing gen1: Caps Lock off again")
    check(not key("z") and not key("z", "released"), "typing gen1: letters do not act as buttons")
    check(key("up") and key("escape") and key("f1"), "typing gen1: other keys pass")
    typed("a", "b", "c")
    check(#ns.glyphs == 7, "typing gen1: stops at the name length (" .. #ns.glyphs .. ")")
    typed("backspace", "backspace")
    check(#ns.glyphs == 5, "typing gen1: backspace deletes")
    typed("return")
    check(done == "Red <DOT>", "typing gen1: Enter finishes (" .. tostring(done) .. ")")
    ns.glyphs = {}
    typed("ф", "ы")
    check(table.concat(ns.glyphs) == "as", "typing: a Russian layout types by key place (" .. table.concat(ns.glyphs) .. ")")
    ns.choosing = true
    check(key("a"), "typing gen1: the preset menu keeps its buttons")
    states[1] = {}
    check(key("z") and key("x"), "typing: other screens keep every key")

    local LinkState = require("src.link.LinkState")
    local ls = setmetatable({ stage = "addrEntry", addr = LinkState.addrEntry("192.168.0.1") }, LinkState)
    ls.addr.pos = 1
    states[1] = ls
    typed("1", "0", ".", "0", ".", "0", ".", "5")
    local CodeEntry = require("src.link.CodeEntry")
    check(CodeEntry.text(ls.addr):sub(1, 8) == "10.0.0.5", "typing: cable club address (" .. CodeEntry.text(ls.addr) .. ")")

    local s2, k2, t2 = boot("red", 1, "off")
    s2[1] = ns
    ns.choosing = nil
    check(k2("a"), "typing off: keys are left alone")

    local s3, k3, t3, taps, step3 = boot("gold", 2)
    local Naming2 = require("src.ui.gen2.NamingScreen")
    local boards = { upper = { { "A", "B", "R" } }, lower = { { "a", "b", "r" } } }
    local name
    local n2 = setmetatable({ text = "", maxLength = 3, lower = false,
      rows = function(self) return self.lower and boards.lower or boards.upper end,
      accept = function(self) name = self.text end }, Naming2)
    s3[1] = n2
    step3()
    check(n2.lower == true, "typing gen2: the keyboard opens in small letters")
    k3("rshift")
    check(n2.lower == false, "typing gen2: Shift held shows capitals")
    t3("b"); k3("rshift", "released")
    check(n2.lower == true, "typing gen2: released shows small letters")
    t3("a", "r", "a")
    check(n2.text == "Bar", "typing gen2: name (" .. n2.text .. ")")
    t3("backspace", "return")
    check(name == "Ba", "typing gen2: backspace and Enter")
    local MailCompose = require("src.ui.gen2.MailCompose")
    local mail = setmetatable({ text = "", lower = false, upper = { { "H", "I" } }, lowerKeys = { { "h", "i" } },
      length = function(self) return #self.text end }, MailCompose)
    s3[1] = mail
    k3("lshift")
    check(mail.lower == false, "typing gen2: mail keyboard follows Shift")
    k3("lshift", "released")
    t3("h", "i", "space", "h")
    check(mail.text == "hi h", "typing gen2: mail (" .. mail.text .. ")")
    local Bank = require("src.ui.gen2.BankOfMom")
    local bank = setmetatable({ amount = 0, position = 0 }, Bank)
    s3[1] = bank
    t3("0", "0", "1", "2", "3", "4")
    check(bank.amount == 1234, "typing gen2: bank amount (" .. bank.amount .. ")")
    t3("return")
    check(taps[#taps] == "a", "typing gen2: bank Enter confirms")
    require("src.core.GameVersion").set("red")
  end

  -- 23. Shift through the engine's real key handling: the game binds it to
  -- SELECT, which flips the case page, so it must not reach the buttons here
  do
    local Sandbox = require("src.mods.Sandbox")
    local Input = require("src.core.Input")
    for _, case in ipairs({ { "red", 1, "src.ui.NamingScreen" }, { "gold", 2, "src.ui.gen2.NamingScreen" } }) do
      require("src.core.GameVersion").set(case[1])
      Input:init()
      local env = Sandbox.envFor({ modId = "mouse_touch_support", permissions = { engine_internals = true } })
      local hooks = {}
      local mod = { options = { get = function() return "on" end },
        hooks = { wrap = function(_, n, cb) hooks[n] = cb end }, input = { tap = function() end } }
      assert(Sandbox.compile(readMod("typing.lua"), "@typing.lua", env))()(mod, case[2])
      local class = require(case[3])
      local states = {}
      local game = { input = Input, data = {}, stack = { states = states, top = function() return states[#states] end } }
      local screen = setmetatable({ game = game, lower = false, row = case[2] == 1 and 1 or 0,
        col = case[2] == 1 and 1 or 0, glyphs = {}, maxLen = 7, text = "", maxLength = 7,
        rows = function() return { { "A" } } end, bottomRow = function() return 4 end }, class)
      states[1] = screen
      local function frame()
        hooks["input.step"](function() end, game, 0)
        Input:step()
        screen:update(1 / 60)
      end
      local function key(k, down)
        hooks["input.key"](function()
          if down then Input:keypressed(k) else Input:keyreleased(k) end
        end, game, { phase = down and "pressed" or "released", key = k })
      end
      frame()
      for _, shift in ipairs({ "lshift", "rshift" }) do
        key(shift, true); frame(); frame(); frame()
        check(screen.lower == false, case[1] .. " " .. shift .. " held: capitals stay (lower " .. tostring(screen.lower) .. ")")
        key(shift, false); frame(); frame()
        check(screen.lower == true, case[1] .. " " .. shift .. " released: small letters")
      end
      -- on other screens Shift is still the game's SELECT
      states[1] = { update = function() end }
      screen = states[1]
      key("rshift", true); Input:step()
      check(Input:wasPressed("select"), case[1] .. ": elsewhere Shift still reaches the game")
      key("rshift", false); Input:step()
    end
    require("src.core.GameVersion").set("red")
  end

  -- 24. a finger is the left button, a swipe is the wheel
  do
    require("src.core.GameVersion").set("red")
    local getOS = love.system.getOS
    love.system.getOS = function() return "Android" end
    local hooks, taps, game, states = setup()
    love.system.getOS = getOS
    local function touch(phase, px, py, id)
      local x, y = win(px, py)
      local passed = false
      local res = hooks["input.pointer"](function() passed = true end, game,
        { phase = phase, source = "touch", id = id or 1, x = x, y = y })
      return res, passed
    end
    local function tap(px, py)
      local n = #taps
      touch("pressed", px, py); touch("released", px, py)
      return taps[n + 1]
    end
    local unit = ({ win(0, 1) })[2] - ({ win(0, 0) })[2]   -- window units per pixel
    local TextBox = require("src.render.TextBox")
    states[1] = setmetatable({ boxTx = 0, boxTy = 12, boxTw = 20, boxTh = 6 }, TextBox)
    check(tap(80, 120) == "a", "touch: tap the dialogue box = A")
    local _, passed = touch("pressed", 80, 40)
    touch("released", 80, 40)
    check(passed and #taps == 1, "touch: tap above the box passes through")
    local n = #taps
    touch("pressed", 80, 120); touch("moved", 80, 120 - 30 / unit); touch("released", 80, 120 - 30 / unit)
    check(#taps == n, "touch: a finger that wandered off is not a tap")
    states[1] = setmetatable({}, require("src.ui.TrainerCard"))
    check(tap(10, 10) == "a", "touch: tap a cutscene / card = A")
    states[1] = { draw = function() end }
    check(tap(10, 10) == nil, "touch: unknown screen passes")
    -- swipe scrolls a long list and picks nothing
    local ListMenu = require("src.ui.ListMenu")
    local items = {}
    for i = 1, 12 do items[i] = { label = "L" .. i } end
    local l = ListMenu.new(game, "LIST", items, {})
    states[1] = l
    n = #taps
    local y = 8 + 3 * 16
    touch("pressed", 60, y); touch("moved", 60, y - 60 / unit); touch("released", 60, y - 60 / unit)
    check(l.scroll == 2 and #taps == n, "touch: swipe up scrolls down the list (scroll " .. l.scroll .. ")")
    touch("pressed", 60, y); touch("moved", 60, y + 30 / unit); touch("released", 60, y + 30 / unit)
    check(l.scroll == 1 and #taps == n, "touch: swipe down scrolls back (scroll " .. l.scroll .. ")")
    check(tap(60, 8 + 1 * 16 + 2) == "a", "touch: a tap on a list row still picks")
    -- a swipe that starts beside the rows is watched, not taken
    local _, p1 = touch("pressed", 2, y)
    local _, p2 = touch("moved", 2, y - 30 / unit)
    local _, p3 = touch("released", 2, y - 30 / unit)
    check(p1 and p2 and p3 and l.scroll == 2, "touch: swipe beside the rows scrolls and passes")
    -- a quantity follows the finger like any list: a swipe up is the wheel turned down
    local QuantityBox = require("src.ui.QuantityBox")
    states[1] = setmetatable({ game = game, qty = 1, max = 10 }, QuantityBox)
    n = #taps
    touch("pressed", 130, 80); touch("moved", 130, 80 - 30 / unit); touch("released", 130, 80 - 30 / unit)
    check(#taps == n + 1 and taps[#taps] == "down", "touch: swipe up turns the quantity down (" .. tostring(taps[#taps]) .. ")")
    local sm = setmetatable({ game = game, page = 1, mon = {} }, require("src.ui.SummaryMenu"))
    states[1] = sm
    touch("pressed", 80, 80); touch("moved", 80, 80 - 30 / unit); touch("released", 80, 80 - 30 / unit)
    check(sm.page == 2, "touch: swipe turns the Gen 1 summary page")
  end

  -- 25. Gen 3: the mod on the engine's real Gen 3 modules. The UI canvas is
  -- 240x160; screens are the real module singletons on the real stack
  local function gen3(version, option)
    require("src.core.GameVersion").set(version)
    local Sandbox = require("src.mods.Sandbox")
    local env = Sandbox.envFor({ modId = "mouse_touch_support", permissions = { engine_internals = true } })
    local hooks, taps = {}, {}
    local others = {}
    local mod = { path = MODDIR, read = function(_, f) return readMod(f) end,
      audit = auditRegions,
      find = function(a, b) local id = b or a; if others[id] then return { id = id } end end,
      options = { get = function(_, k) if k == "keyboard_typing" then return "on" end return option or "on" end },
      hooks = { wrap = function(_, name, cb)
        local prev = hooks[name]
        hooks[name] = not prev and cb or function(nxt, game, ev)
          return cb(function(g2, e2) return prev(nxt, g2, e2) end, game, ev)
        end
      end },
      input = { tap = function(_, _, btn) taps[#taps + 1] = btn end,
        press = function(_, _, btn) taps[#taps + 1] = btn return { btn = btn } end,
        release = function() taps.released = (taps.released or 0) + 1 end } }
    assert(Sandbox.compile(readMod("main.lua"), "@main.lua", env))()(mod)
    Renderer:setUISize(240, 160)
    local game = { generation = 3, phase = "field", input = {} }
    local function send(hook, phase, px, py, button, source)
      local x, y = win(px, py)
      local passed = false
      local res = hooks[hook](function() passed = true end, game,
        { phase = phase, source = source or "mouse", id = 1, x = x, y = y, button = button or 1 })
      return res, passed
    end
    local g = { hooks = hooks, taps = taps, game = game, others = others }
    function g.press(px, py, b) return send("input.pointer", "pressed", px, py, b) end
    function g.move(px, py) return send("input.pointer", "moved", px, py) end
    function g.release(px, py) return send("input.pointer", "released", px, py) end
    function g.cancel() return send("input.pointer", "cancelled", 0, 0) end
    function g.click(px, py) g.press(px, py) g.release(px, py) end
    function g.aim() g.move(236, 2) g.move(200, 90) g.move(2, 2) end
    function g.wheel(px, py, dy)
      g.move(px, py)
      local passed = false
      hooks["input.wheel"](function() passed = true end, game, dy)
      return passed
    end
    function g.drag(ax, ay, ...)
      local path = { ... }
      g.press(ax, ay)
      local x, y = ax, ay
      for i = 1, #path, 2 do x, y = path[i], path[i + 1] g.move(x, y) end
      g.release(x, y)
    end
    return g
  end

  do
    local Stack = require("src.ui.game3.stack")
    Stack.clear()
    local g = gen3("firered")

    -- the Pokémon Storage System: dragging in MOVE POKéMON
    local Storage = require("src.core.game3.storage")
    local Box = require("src.ui.game3.box_storage_ui")
    local function mon(name) return { species = 1, nickname = name, name = name, hp = 5, maxHp = 20, moves = {} } end
    local session
    local function reset(subMode)
      session = { party = { mon("P1"), mon("P2"), mon("P3") }, version = "firered" }
      local store = Storage.ensure(session)
      store.currentBox = 1
      store.boxes[1].mons[1], store.boxes[1].mons[2] = mon("B1"), mon("B2")
      Box.open, Box.mode, Box.subMode, Box._session = true, "browse", subMode or "move", session
      Box.drawerOpen, Box.holdingMon, Box.holdingSource, Box._presentation = false, nil, nil, nil
      Box.cursorSlot, Box.partyCursor = 1, 1
      Stack.clear(); Stack.push("box_storage", Box, { hideBelow = true })
      for i = #g.taps, 1, -1 do g.taps[i] = nil end
      g.aim()
    end
    local function name(m) return m and m.nickname or "-" end
    local function box(b, i) return name(Storage.ensure(session).boxes[b].mons[i]) end
    local function party()
      local out = {}
      for _, m in ipairs(session.party) do out[#out + 1] = name(m) end
      return table.concat(out, " ")
    end
    local function total()
      local n = #session.party + (Box.holdingMon and 1 or 0)
      for _, b in pairs(Storage.ensure(session).boxes) do
        for _ in pairs(b.mons) do n = n + 1 end
      end
      return n
    end
    -- centres of grid slots and drawer slots
    local function slot(i) return 84 + ((i - 1) % 6) * 24 + 12, 36 + math.floor((i - 1) / 6) * 24 + 14 end
    local function drawer(i) if i == 1 then return 100, 60 end return 150, 6 + (i - 2) * 24 + 12 end

    reset()
    local ax, ay = slot(1); local bx, by = slot(9)
    g.drag(ax, ay, bx, by)
    check(box(1, 1) == "-" and box(1, 9) == "B1" and not Box.holdingMon and #g.taps == 0 and total() == 5,
      "gen3 box: drag to an empty slot (" .. box(1, 9) .. " total " .. total() .. ")")
    reset()
    bx, by = slot(2)
    g.drag(ax, ay, bx, by)
    check(box(1, 1) == "B2" and box(1, 2) == "B1" and total() == 5, "gen3 box: drag onto a Pokémon swaps")
    reset()
    g.press(ax, ay); g.move(slot(9))
    check(Box.holdingMon and Box.holdingMon.nickname == "B1" and box(1, 1) == "-",
      "gen3 box: while dragging the hand carries the Pokémon")
    g.release(40, 80)
    check(box(1, 1) == "B1" and not Box.holdingMon and total() == 5, "gen3 box: dropped nowhere, it goes back")
    reset()
    g.press(ax, ay); g.move(slot(9)); g.cancel()
    check(box(1, 1) == "B1" and not Box.holdingMon and total() == 5, "gen3 box: focus lost, it goes back")
    reset()
    g.drag(ax, ay, 120, 8, drawer(4))
    check(party() == "P1 P2 P3 B1" and box(1, 1) == "-" and total() == 5,
      "gen3 box: drag into the party (" .. party() .. ")")
    reset()
    g.drag(ax, ay, 120, 8, drawer(2))
    check(party() == "P1 B1 P3" and box(1, 1) == "P2" and total() == 5,
      "gen3 box: drag onto a party member swaps (" .. party() .. " / " .. box(1, 1) .. ")")
    reset()
    Box.mode, Box.drawerOpen = "party_drawer", true; g.aim()
    bx, by = slot(11)
    local x2, y2 = drawer(2)
    g.drag(x2, y2, 200, 90, bx, by)
    check(party() == "P1 P3" and box(1, 11) == "P2" and total() == 5,
      "gen3 box: drag from the party into the box (" .. party() .. " / " .. box(1, 11) .. ")")
    reset()
    Box.mode, Box.drawerOpen = "party_drawer", true; g.aim()
    local x3, y3 = drawer(3)
    local x1, y1 = drawer(1)
    g.drag(x1, y1, x3, y3)
    check(total() == 5 and #session.party == 3 and not Box.holdingMon,
      "gen3 box: drag inside the party loses nothing (" .. party() .. ")")
    reset()
    session.party = { mon("ONLY") }
    Box.mode, Box.drawerOpen = "party_drawer", true; g.aim()
    g.drag(x1, y1, 200, 90, slot(11))
    check(party() == "ONLY" and not Box.holdingMon, "gen3 box: the last party Pokémon stays")
    reset()
    -- carried onto the box arrow: the next box, once per visit
    bx, by = slot(5)
    g.drag(ax, ay, 228, 26, 230, 28, bx, by)
    check(Storage.ensure(session).currentBox == 2 and box(2, 5) == "B1" and total() == 5,
      "gen3 box: drag across boxes (box " .. Storage.ensure(session).currentBox .. ")")
    reset()
    g.press(ax, ay); g.move(slot(9)); g.wheel(120, 80, -1); g.move(slot(3)); g.release(slot(3))
    check(Storage.ensure(session).currentBox == 2 and box(2, 3) == "B1" and total() == 5,
      "gen3 box: wheel pages boxes during a drag")
    reset("withdraw")
    g.drag(ax, ay, slot(9))
    check(box(1, 1) == "B1" and box(1, 9) == "-" and not Box.holdingMon, "gen3 box: no dragging in WITHDRAW")
    reset()
    g.click(ax, ay)
    check(Box.cursorSlot == 1 and g.taps[1] == "a", "gen3 box: a click on a Pokémon is still A")
    reset()
    g.wheel(slot(15)); g.wheel(120, 90, -1)
    check(Box.cursorSlot == 0 and g.taps[#g.taps] == "right", "gen3 box: wheel pages boxes, cursor stays on the name")
    Box.open = false; Stack.clear()
  end

  do
    local Stack = require("src.ui.game3.stack")
    local Choice = require("src.ui.game3.choice")
    Stack.clear(); Choice.reset()
    local g = gen3("firered")
    local RomText = require("src.core.game3.rom_text")
    for key, value in pairs({ gText_Yes = "YES", gText_No = "NO" }) do
      RomText.overrides[key] = RomText.overrides[key] or { { t = "text", s = value } }
    end
    local answer
    Choice.yesNo(function(yes) answer = yes end)
    g.aim()
    local res = g.press(40, 130)
    check(res == true and #g.taps == 0, "gen3 yes/no: a click elsewhere never answers")
    g.press(Choice.left * 8 + 10, Choice.top * 8 + 2 + 14 + 6)
    check(Choice.cursor == 2 and g.taps[1] == "a", "gen3 yes/no: click NO (cursor " .. Choice.cursor .. ")")
    g.press(100, 40, 2)
    check(g.taps[#g.taps] == "b", "gen3: right click = B")
    Choice.multi({ "ONE", "TWO", "THREE" }, 0, function() end)
    g.aim()
    g.press((30 - 10) * 8 + 20, 5 * 8 + 2 * 15 + 6)
    check(Choice.cursor == 3, "gen3 list choice: click the third (cursor " .. Choice.cursor .. ")")
    Choice.reset()

    local Message = require("src.ui.game3.message")
    Message.open = true
    local n = #g.taps
    g.press(100, 50)
    check(#g.taps == n, "gen3 message: a click above the box does nothing")
    g.press(100, 130)
    check(g.taps[#g.taps] == "a", "gen3 message: a click on the box = A")
    Message.open = false

    local Naming = require("src.ui.game3.naming")
    Naming.openFlag = true
    Naming._state = { name = "", maxLen = 7, page = 1, row = 1, col = 1, btn = 1 }
    local st = Naming._state
    g.aim()
    g.press(30 + 24 + 8, 80 + 16 + 8)
    check(st.row == 2 and st.col == 3 and g.taps[#g.taps] == "a",
      ("gen3 naming: click a letter (row %d col %d)"):format(st.row, st.col))
    local function key(k, down)
      local passed = false
      g.hooks["input.key"](function() passed = true end, g.game,
        { phase = down == false and "released" or "pressed", key = k })
      return passed
    end
    g.hooks["input.step"](function() end, g.game, 0)
    local passed = key("lshift")
    check(not passed and st.page == 1, "gen3 naming: Shift is only Shift here, capitals shown")
    key("r"); key("r", false); key("lshift", false)
    check(st.page == 2, "gen3 naming: Shift released shows small letters")
    key("e"); key("e", false); key("d"); key("d", false); key("x"); key("backspace")
    check(st.name == "Red", "gen3 naming: typed name (" .. st.name .. ")")
    local n2 = #g.taps
    key("return")
    check(st.btn == 3 and st.row == 4 and g.taps[n2 + 1] == "a", "gen3 naming: Enter = OK")
    Naming.openFlag, Naming._state = false, nil
    require("src.core.GameVersion").set("red")
  end

  -- 26. Gen 3: field, battle, party drag, network screens, maps, chat typing
  do
    local Stack = require("src.ui.game3.stack")
    local Choice = require("src.ui.game3.choice")
    Stack.clear(); Choice.reset()
    local g = gen3("firered")

    -- the field: only the cell the player faces
    local Player = require("src.core.game3.player")
    Player.cellX, Player.cellY, Player.px, Player.py, Player.facing = 10, 10, 160, 160, "up"
    local keepCanvas = Renderer.worldCanvas
    Renderer.worldCanvas = love.graphics.newCanvas(240, 160, { dpiscale = 1 })
    local R = Renderer:frameRects()
    local sp = require("src.render.Zoom").scale(R.Sp)
    local function world(cx, cy) -- window point of a pixel of the world canvas
      return (R.vx + math.floor((R.pw - 240 * sp) / 2) + cx * sp) / R.dpiX,
        (R.vy + math.floor((R.ph - 160 * sp) / 2) - (R.lift or 0) + cy * sp) / R.dpiY
    end
    local function clickWorld(cx, cy)
      local x, y = world(cx, cy)
      local n = #g.taps
      g.hooks["input.pointer"](function() end, g.game, { phase = "pressed", source = "mouse", x = x, y = y, button = 1 })
      return g.taps[n + 1]
    end
    check(clickWorld(120, 64) == "a", "gen3 field: click the cell in front = A")
    check(clickWorld(120, 100) == nil, "gen3 field: click behind does nothing")
    check(clickWorld(40, 64) == nil, "gen3 field: click aside does nothing")
    Renderer.worldCanvas = keepCanvas

    -- battle: the four commands, then the moves
    local Battle = require("src.core.game3.battle")
    local Ui = require("src.core.game3.battle.ui")
    local active = Battle.isActive
    Battle.isActive = function() return true end
    Ui._mode, Ui._menuIndex, Ui._moveIndex, Ui._swap, Ui._wally = "menu", 1, 1, nil, nil
    Ui._st = { player = { mon = { moves = { 33, 45 } } } }
    g.aim()
    g.click(186 + 20, 138 + 4)
    check(Ui._menuIndex == 4 and g.taps[#g.taps] == "a", "gen3 battle: click RUN (" .. Ui._menuIndex .. ")")
    local n = #g.taps
    g.click(60, 60)
    check(#g.taps == n, "gen3 battle: click on the field does nothing")
    Ui._mode = "moves"; g.aim()
    g.click(100, 126)
    check(Ui._moveIndex == 2, "gen3 battle: click the second move (" .. Ui._moveIndex .. ")")
    n = #g.taps
    g.click(40, 142)
    check(#g.taps == n, "gen3 battle: an empty move slot does nothing")
    Ui._mode, Ui._st = "none", nil
    Battle.isActive = active

    -- party: dragging one onto another runs SWITCH
    local Party = require("src.ui.game3.party_menu")
    Stack.clear()
    Party.open, Party.mode, Party.cursor, Party._party, Party._battle = true, "list", 1, { {}, {}, {} }, nil
    Party._hpAnim, Party._layout = nil, nil
    Stack.push("party", Party, {})
    g.aim()
    n = #g.taps
    g.drag(40, 50, 150, 44)
    check(Party.mode == "switch" and Party.switchFrom == 1 and Party.cursor == 3 and g.taps[n + 1] == "a",
      ("gen3 party: drag to switch (mode %s cursor %d)"):format(Party.mode, Party.cursor))
    Party.mode, Party.switchFrom = "list", nil; g.aim()
    g.press(40, 50); g.move(150, 20); g.release(230, 5)
    check(Party.mode == "list" and not Party.switchFrom, "gen3 party: drag dropped nowhere cancels")
    Party.open = false; Stack.clear()

    -- Direct Corner: a row of its list; a click elsewhere does nothing
    local Link = require("src.ui.game3.link_menu")
    local ListMenu = require("src.ui.game3.list_menu")
    local Direct = Link.Direct
    if Direct then
      Direct.open, Direct.view, Direct.notice, Direct.frozen = true, "modes", false, false
      Direct.modes = ListMenu.new({ template = { left = 2, top = 2, width = 12 }, rowHeight = 14, upTextY = 0,
        items = { { label = "A" }, { label = "B" }, { label = "C" } }, maxShowed = 3, game = g.game })
      Stack.push("direct_corner", Direct, { drawUnder = true })
      g.aim(); n = #g.taps
      g.click(40, 16 + 2 * 14 + 4)
      check(Direct.modes.row == 2 and g.taps[n + 1] == "a", "gen3 Direct Corner: click the third mode (" .. Direct.modes.row .. ")")
      n = #g.taps
      g.click(200, 60)
      check(#g.taps == n, "gen3 Direct Corner: click aside does nothing")
      Direct.open = false; Stack.clear()
    else
      check(false, "gen3 Direct Corner is exported")
    end

    -- trade: its YES / NO is never answered by a miss
    local Trade = require("src.ui.game3.link_trade_menu")
    Trade.open, Trade.cb, Trade.fadeDir, Trade.yesNoCursor, Trade._art = true, "confirm_prompt", 0, 1, nil
    Stack.push("link_trade", Trade, {}); g.aim(); n = #g.taps
    g.click(40, 40)
    check(#g.taps == n, "gen3 trade: a miss does not answer")
    g.click(180, 122)
    check(Trade.yesNoCursor == 2 and g.taps[n + 1] == "a", "gen3 trade: click NO")
    Trade.open = false; Stack.clear()

    -- Union Room chat: typed on the real keyboard
    local Chat = require("src.core.game3.link.chat")
    local keyboardRow = Chat.keyboardRow
    local rowsOf = { [0] = { "H", "I", "E" }, [1] = { "h", "i", "e" } }
    Chat.keyboardRow = function(page, line) return line == 0 and rowsOf[page] or {} end
    Chat.state, Chat.routine, Chat.slide, Chat.page, Chat.buffer = "on", "input", nil, 0, {}
    local UnionChat = require("src.ui.game3.union_chat")
    Stack.push("union_chat", UnionChat, {})
    local function key(k, down)
      g.hooks["input.key"](function() end, g.game, { phase = down == false and "released" or "pressed", key = k })
    end
    g.hooks["input.step"](function() end, g.game, 0)
    key("lshift"); key("h"); key("h", false); key("lshift", false)
    key("i"); key("i", false); key("e"); key("backspace")
    check(table.concat(Chat.buffer) == "Hi", "gen3 chat: typed line (" .. table.concat(Chat.buffer) .. ")")
    n = #g.taps
    key("return")
    check(g.taps[n + 1] == "start", "gen3 chat: Enter sends")
    Chat.keyboardRow, Chat.state, Chat.buffer = keyboardRow, nil, {}
    Stack.clear()

    -- the FireRed map: the game's cursor follows the mouse, then it is told
    local Map = require("src.ui.game3.region_map")
    local state, ready, switch = Map.state, Map.inputReady, Map.hasSwitchButton
    local s = { task = "regionMap", cursor = {} }
    Map.state, Map.inputReady, Map.hasSwitchButton = function() return s end, function() return true end, function() return false end
    Map.cursorX, Map.cursorY = 0, 0
    Stack.push("region_map", Map, {}); g.aim()
    g.move(32 + 4 * 8 + 3, 32 + 11 * 8 + 3)
    check(Map.cursorX == 4 and Map.cursorY == 11 and s.cursor.handler == "move",
      ("gen3 map: cursor follows (%d,%d)"):format(Map.cursorX, Map.cursorY))
    Map.state, Map.inputReady, Map.hasSwitchButton = state, ready, switch
    Stack.clear()

    -- a screen not measured yet: the wheel works, a click does nothing
    Stack.push("rse_decoration", { handleInput = function() end }, {})
    g.aim(); n = #g.taps
    g.click(100, 80)
    check(#g.taps == n, "gen3 unmeasured screen: left click does nothing")
    g.wheel(100, 80, -1)
    check(g.taps[#g.taps] == "down", "gen3 unmeasured screen: wheel = down")
    Stack.clear()
    require("src.core.GameVersion").set("red")
  end

  -- 27. Gen 3 on a phone: a finger is the left button, and drags in the PC
  do
    local Stack = require("src.ui.game3.stack")
    local getOS = love.system.getOS
    love.system.getOS = function() return "Android" end
    Stack.clear()
    local g = gen3("emerald")
    love.system.getOS = getOS
    local function finger(phase, px, py)
      local x, y = win(px, py)
      g.hooks["input.pointer"](function() end, g.game, { phase = phase, source = "touch", id = 1, x = x, y = y })
    end
    local Storage = require("src.core.game3.storage")
    local Box = require("src.ui.game3.box_storage_ui")
    local session = { party = { { species = 1, nickname = "P1", moves = {} } } }
    local store = Storage.ensure(session)
    store.currentBox = 1
    store.boxes[1].mons[1] = { species = 1, nickname = "B1", hp = 1, maxHp = 1, moves = {} }
    Box.open, Box.mode, Box.subMode, Box._session = true, "browse", "move", session
    Box.drawerOpen, Box.holdingMon, Box._presentation = false, nil, nil
    Stack.push("box_storage", Box, {})
    finger("pressed", 96, 50); finger("moved", 144, 74); finger("released", 144, 74)
    check(store.boxes[1].mons[9] and store.boxes[1].mons[9].nickname == "B1" and not Box.holdingMon,
      "gen3 phone: a finger drags a Pokémon in the PC")
    Box.open = false; Stack.clear()
    -- the same tab walk as with the mouse: a finger on the SIZE tab presses right
    local DexP = require("src.ui.game3.rse.pokedex")
    local dexP = { page = DexP.PAGE.CRY, fn = "cryInput", pal = { fadeActive = function() return false end } }
    Stack.push("rse_pokedex", { _s = dexP, handleInput = function() end }, {})
    local before = #g.taps
    finger("pressed", 150, 8); finger("released", 150, 8)
    for _ = 1, 3 do g.hooks["input.step"](function() end, g.game, 0) end
    check(g.taps[before + 1] == "right", "gen3 phone: a finger on the SIZE tab presses right (" .. tostring(g.taps[before + 1]) .. ")")
    Stack.clear()
    -- the Hoenn list follows the finger: a drag down shows what is above (up),
    -- a drag up goes further down
    local dexL = { page = DexP.PAGE.MAIN, pal = { fadeActive = function() return false end } }
    Stack.push("rse_pokedex", { _s = dexL, handleInput = function() end }, {})
    local nL = #g.taps
    finger("pressed", 120, 40); finger("moved", 120, 80); finger("released", 120, 80)
    for _ = 1, 3 do g.hooks["input.step"](function() end, g.game, 0) end
    check(g.taps[nL + 1] == "up", "gen3 phone: a swipe down in the Hoenn Pokédex list goes up (" .. tostring(g.taps[nL + 1]) .. ")")
    finger("pressed", 120, 80); finger("moved", 120, 40); finger("released", 120, 40)
    for _ = 1, 3 do g.hooks["input.step"](function() end, g.game, 0) end
    check(g.taps[#g.taps] == "down", "gen3 phone: a swipe up in the Hoenn Pokédex list goes down (" .. tostring(g.taps[#g.taps]) .. ")")
    Stack.clear()
    require("src.core.GameVersion").set("red")
  end

  -- 28. PokéNav main menu: the highlight must stay with the cursor however
  -- fast the mouse runs over the rows (the real MainMenu and its animations)
  do
    local Stack = require("src.ui.game3.stack")
    Stack.clear()
    local g = gen3("emerald")
    local MainMenu = require("src.ui.game3.rse.pokenav.main_menu")
    local screen = setmetatable({ menuType = 2, cursorPos = 0, currMenuItem = MainMenu.ITEMS[2][1],
      iconCursor = 1, icons = {}, handler = "main" }, { __index = MainMenu })
    function screen:printDescription() self.description = self.currMenuItem end
    for i = 1, 5 do screen.icons[i] = { x = i == 1 and 130 or 140, y = 42 + (i - 1) * 20 } end
    local shell = { phase = "menu", menuId = "main_menu", screen = screen, tasks = {} }
    function shell:busy(co) return co ~= nil end
    function shell:run() return true end
    Stack.push("rse_pokenav", { _s = shell, handleInput = function() end }, {})
    local function y(i) return 42 + (i - 1) * 20 end
    g.aim()
    g.move(180, y(2)); g.move(180, y(1)); g.move(180, y(4)); g.move(180, y(2)); g.move(180, y(1)); g.move(180, 20)
    check(screen.cursorPos == 0 and screen.iconCursor == 1 and screen.description == MainMenu.ITEMS[2][1],
      ("pokenav: highlight follows a fast mouse (cursor %d, lit %s)"):format(screen.cursorPos, tostring(screen.iconCursor)))
    for _ = 1, 8 do
      for i = 1, 5 do
        local ic = screen.icons[i]
        if ic.cb == "slide" then ic.x, ic.cb = ic.slideEndX, nil end
      end
    end
    local lit = {}
    for i = 1, 5 do if screen.icons[i].x == 130 then lit[#lit + 1] = i end end
    check(#lit == 1 and lit[1] == 1, "pokenav: exactly one entry stands out (" .. table.concat(lit, ",") .. ")")
    g.click(180, y(3))
    check(screen.cursorPos == 2 and screen.iconCursor == 3 and g.taps[#g.taps] == "a",
      "pokenav: a click lights and picks the same entry")
    shell.loopTask = true
    local n = #g.taps
    g.move(180, y(5)); g.click(180, y(5))
    check(screen.cursorPos == 2 and #g.taps == n, "pokenav: nothing moves while the menu changes pages")
    Stack.clear()
    require("src.core.GameVersion").set("red")
  end

  -- 29. maps next to Modern Field Moves: left = fly, middle = the closer look
  do
    local Stack = require("src.ui.game3.stack")
    local Choice = require("src.ui.game3.choice")
    Stack.clear(); Choice.reset()
    local g = gen3("emerald")
    local rm = { cursorX = 1, cursorY = 2 }
    local screen = { rm = rm, inputFn = "full", handler = "map", zoomed = false }
    function screen:moveTo(x, y) self.at = x .. "," .. y end
    local shell = { phase = "menu", menuId = "region_map", screen = screen }
    function shell:busy() return false end
    Stack.push("rse_pokenav", { _s = shell, handleInput = function() end }, {})
    g.aim()
    g.move(5 * 8 + 4, 9 * 8 + 4)
    g.click(5 * 8 + 4, 9 * 8 + 4)
    check(rm.cursorX == 5 and rm.cursorY == 9 and screen.at == "5,9" and g.taps[#g.taps] == "select",
      "pokenav map: left click = SELECT (fly) on the spot (" .. tostring(g.taps[#g.taps]) .. ")")
    screen.inputFn = "full"
    g.press(7 * 8 + 4, 4 * 8 + 4, 3)
    check(rm.cursorX == 7 and rm.cursorY == 4 and g.taps[#g.taps] == "a", "pokenav map: middle click = A (zoom) there")
    g.press(60, 60, 2)
    check(g.taps[#g.taps] == "b", "pokenav map: right click = B")
    screen.zoomed, screen.inputFn = true, "zoomed"; g.aim()
    g.click(56, 72)
    check(g.taps[#g.taps] == "select", "pokenav map zoomed: left click on the cursor = SELECT")
    Stack.clear()

    -- the question over the map: only YES / NO answer it
    local RomText = require("src.core.game3.rom_text")
    for key, value in pairs({ gText_Yes = "YES", gText_No = "NO" }) do
      RomText.overrides[key] = RomText.overrides[key] or { { t = "text", s = value } }
    end
    Stack.push("mfm_fly_prompt", { handleInput = function() end }, { drawUnder = true })
    g.aim()
    local n = #g.taps
    g.click(100, 40)
    check(#g.taps == n, "fly prompt: a click above the question does nothing")
    g.click(100, 130)
    check(g.taps[#g.taps] == "a", "fly prompt: a click on the question reads on")
    Choice.yesNo(function() end); g.aim()
    n = #g.taps
    g.click(40, 40)
    check(#g.taps == n, "fly prompt: a miss never answers")
    g.click((Choice.left + 1) * 8, Choice.top * 8 + 2 + 14 + 6)
    check(Choice.cursor == 2 and g.taps[#g.taps] == "a", "fly prompt: click NO")
    Choice.reset(); Stack.clear()

    -- FireRed: middle = the guide, on SELECT when Modern Field Moves moved it
    local f = gen3("firered")
    local Map = require("src.ui.game3.region_map")
    local keep = { Map.state, Map.inputReady, Map.hasSwitchButton, Map.canGuideCursor }
    local s = { task = "regionMap", cursor = {} }
    Map.state, Map.inputReady = function() return s end, function() return true end
    Map.hasSwitchButton, Map.canGuideCursor = function() return false end, function() return true end
    Stack.push("region_map", Map, {}); f.aim()
    f.press(80, 90, 3)
    check(f.taps[#f.taps] == "a", "map: middle click = the guide (A)")
    RomText.overrides.mfm_SELECT_GUIDE = { { t = "text", s = "SEL GUIDE" } }
    f.press(80, 90, 3)
    check(f.taps[#f.taps] == "select", "map with Modern Field Moves: middle click = the guide (SELECT)")
    f.click(90, 100); f.click(90, 100)
    check(f.taps[#f.taps] == "a", "map: left click = A (FLY)")
    RomText.overrides.mfm_SELECT_GUIDE = nil
    Map.state, Map.inputReady, Map.hasSwitchButton, Map.canGuideCursor = unpack(keep)
    Stack.clear()

    -- the Hoenn wall map only looks: a click does not close it
    local h = gen3("emerald")
    local wall = { mode = "wall", state = 4, inputFn = "full", cursorX = 1, cursorY = 2 }
    Stack.push("rse_region_map", { _s = wall, handleInput = function() end }, {}); h.aim()
    h.move(44, 44); n = #h.taps
    h.click(44, 44)
    check(#h.taps == n and wall.cursorX == 5, "wall map: a click moves the cursor and presses nothing")
    Stack.clear()
    require("src.core.GameVersion").set("red")
  end

  -- 30. Gen 3 bag: a click on a part of the bag picture opens that pocket,
  -- turned with the real bag's own left / right
  do
    local Stack = require("src.ui.game3.stack")
    local Screens = require("src.ui.game3.screens")
    local Bag = require("src.ui.game3.bag_menu")
    local Items = require("src.core.game3.items_data")
    -- a click spot on each part: boy, girl
    local FR = {
      { ITEMS = { 18, 80 }, KEY_ITEMS = { 40, 45 }, POKE_BALLS = { 60, 80 } },
      { ITEMS = { 20, 80 }, KEY_ITEMS = { 40, 70 }, POKE_BALLS = { 60, 80 } },
    }
    local EM = {
      { ITEMS = { 45, 80 }, POKE_BALLS = { 65, 88 }, TM_CASE = { 90, 88 },
        BERRY_POUCH = { 88, 68 }, KEY_ITEMS = { 70, 48 } },
      { TM_CASE = { 43, 75 }, ITEMS = { 58, 80 }, POKE_BALLS = { 77, 80 },
        BERRY_POUCH = { 92, 75 }, KEY_ITEMS = { 66, 55 } },
    }
    for _, case in ipairs({ { "firered", FR, 0, 0 }, { "emerald", EM, 0, 0 }, { "ruby", EM, -10, -26 } }) do
      local version, spots, dx, dy = unpack(case)
      for gender = 0, 1 do
        Stack.clear()
        local g = gen3(version)
        local session = { version = version, gender = gender, party = {}, bag = {} }
        Bag.show(session.bag, { session = session })
        if not (Stack.top() and Stack.top().mod == Bag) then
          Stack.clear(); Stack.push("bag", Bag, {})
        end
        local fed = 0
        local function frames(n)
          for _ = 1, n do
            g.hooks["input.step"](function() end, g.game, 0)
            local button
            if #g.taps > fed then fed = fed + 1; button = g.taps[fed] end
            Screens.handleInput("bag", Bag, { wasPressed = function(_, b) return b == button end,
              isDown = function() return false end }, session)
          end
        end
        frames(80)
        local who = version .. (gender == 0 and " boy" or " girl")
        local order = {}
        for i = 1, #Items.BAG_POCKET_ORDER do order[#order + 1] = i end
        for i = #Items.BAG_POCKET_ORDER - 1, 1, -1 do order[#order + 1] = i end
        order[#order + 1] = #Items.BAG_POCKET_ORDER
        for _, i in ipairs(order) do
          local id = Items.BAG_POCKET_ORDER[i]
          local spot = spots[gender + 1][id]
          g.aim()
          local before = #g.taps
          g.click(spot[1] + dx, spot[2] + dy)
          local atOnce = Bag.pocketIdx
          frames(150)
          check(atOnce == i and Bag.pocketIdx == i and Bag.mode == "list" and #g.taps == before,
            who .. " bag: click " .. tostring(id) .. " (pocket " .. tostring(Bag.pocketIdx) .. " of " .. i .. ")")
          local count = #g.taps
          g.aim(); g.click(spot[1] + dx, spot[2] + dy); frames(30)
          check(#g.taps == count, who .. " bag: a click on the open pocket does nothing")
        end
        Stack.clear()
      end
    end
    require("src.core.GameVersion").set("red")
  end

  -- 31. FireRed's FAME CHECKER on the real screen
  do
    local Stack = require("src.ui.game3.stack")
    local Checker = require("src.core.game3.fame_checker")
    local Ui = require("src.ui.game3.fame_checker")
    local keep = { Checker.unlockedPersons, Checker.hasFlavorText, Ui.rows, Ui.personName }
    Checker.unlockedPersons = function() return { 0, 1, 2, 3, 4, 5, 6 } end
    Checker.hasFlavorText = function(_, _, slot) return slot < 4 end
    Ui.rows = function()
      local list = {}
      for i = 1, 7 do list[i] = { person = i - 1, label = "N" .. i } end
      list[8] = { cancel = true, label = "CANCEL" }
      Ui._rows, Ui._view = list, nil
      return list
    end
    local flavor = Ui.flavorText
    Ui.flavorText = function() return "text" end
    Stack.clear()
    local g = gen3("firered")
    Ui.show({}, {})
    local function step()
      local fed = g.taps[#g.taps]
      Ui.handleInput({ wasPressed = function(_, b) return b == fed end, isDown = function() return false end })
    end
    local function name(i) g.aim(); g.click(30, 28 + (i - 1) * 14 + 7); step() end
    local function icon(slot) g.aim(); g.click(114 + 47 * (slot % 3), slot < 3 and 30 or 60) end
    name(2)
    check(Ui.cursor == 2 and Ui.mode == "flavor", "fame: a click on a name opens it")
    for _, slot in ipairs({ 5, 0, 4, 2, 3, 1 }) do
      local n = #g.taps
      icon(slot)
      check(Ui.mode == "flavor" and Ui.iconCursor == slot and #g.taps == n,
        "fame: click picture " .. slot .. " (" .. Ui.iconCursor .. ")")
    end
    Ui._pages, Ui.textPage = { "one", "two" }, 1
    icon(1)
    check(Ui.textPage == 2 and Ui.iconCursor == 1, "fame: the picture being read flips its text")
    g.click(114 + 47, 30) -- again, the mouse not moved
    check(Ui.textPage == 1, "fame: and again without moving")
    local n = #g.taps
    g.aim(); g.click(80, 60)
    check(#g.taps == n and Ui.mode == "flavor", "fame: empty space does nothing")
    g.aim(); g.click(100, 130)
    check(g.taps[#g.taps] == "a", "fame: the text box reads on")
    name(4)
    check(Ui.cursor == 4 and Ui.mode == "flavor", "fame: another name while reading")
    g.aim(); g.click(220, 8); step()
    check(g.taps[#g.taps] == "b" and Ui.mode == "top", "fame: B CANCEL goes back")
    icon(4)
    check(Ui.mode == "flavor" and Ui.iconCursor == 4, "fame: a picture from the list screen opens on it")
    g.aim(); g.click(220, 8); step()
    g.wheel(30, 60, -1)
    check(Ui.cursor > 1 or Ui.scroll > 0, "fame: the wheel moves the names")
    Ui.cursor, Ui.scroll = 1, 0
    g.aim(); g.click(40, 103)
    check(Ui.scroll == 1, "fame: the down arrow scrolls")
    g.aim(); g.click(150, 8); step()
    check(g.taps[#g.taps] == "start" and Ui.pickMode, "fame: START PICK")
    n = #g.taps
    icon(1)
    check(#g.taps == n and Ui.mode == "top", "fame: no pictures in pick mode")
    g.aim(); g.click(220, 8); step()
    check(not Ui.pickMode and Ui.open, "fame: B leaves pick mode")
    Ui.close()
    Checker.unlockedPersons, Checker.hasFlavorText, Ui.rows, Ui.personName = unpack(keep)
    Ui.flavorText = flavor
    Stack.clear()
    require("src.core.GameVersion").set("red")
  end

  -- 32. FireRed / LeafGreen: TEACHY TV, the L / R help and EASY CHAT
  do
    local Stack = require("src.ui.game3.stack")
    local g = gen3("firered")
    local function hit(x, y) g.aim(); g.click(x, y) end

    local Chat = require("src.ui.game3.easy_chat")
    local groups = {}
    for i = 1, 12 do
      local words = {}
      for w = 1, 20 do words[w] = { id = w } end
      groups[i] = { words = words }
    end
    local st = { mode = "SLOT", count = 4, cols = 2, rows = 2, selectedSlot = 1, footerIdx = 3,
      groups = groups, groupCursor = 1, wordCursor = 1, wordPage = 0, confirmChoice = 1 }
    Chat.openFlag, Chat._state = true, st
    Stack.clear(); Stack.push("easy_chat", Chat, {})
    local n = #g.taps
    hit(5, 5)
    check(#g.taps == n, "easy chat: empty space does nothing")
    hit(150, 58)
    check(st.selectedSlot == 4 and st.mode == "SLOT" and g.taps[#g.taps] == "a", "easy chat: a slot")
    hit(130, 92)
    check(st.mode == "FOOTER" and st.footerIdx == 2, "easy chat: CANCEL in the footer")
    st.mode = "GROUP"
    hit(150, 101)
    check(st.groupCursor == 2 and g.taps[#g.taps] == "a", "easy chat: a group")
    st.groupCursor = 5 -- rows 2..4 of 6 are shown
    g.aim(); g.move(40, 133)
    check(st.groupCursor == 5, "easy chat: hover does not slide the group list")
    hit(40, 133)
    check(st.groupCursor == 7 and g.taps[#g.taps] == "a",
      "easy chat: a click on the last row shown picks it (" .. st.groupCursor .. ")")
    st.groupCursor = 1
    g.wheel(40, 117, -1)
    check(st.groupCursor == 5 or st.groupCursor == 3, "easy chat: the wheel slides the groups")
    st.mode = "WORD"
    hit(150, 115)
    check(st.wordCursor == 4 and g.taps[#g.taps] == "a", "easy chat: a word")
    hit(118, 149)
    check(st.wordPage == 1, "easy chat: the down arrow turns the page")
    g.wheel(40, 100, -1)
    check(st.wordPage == 2, "easy chat: the wheel turns the page")
    st.mode, n = "CANCEL_CONFIRM", #g.taps
    hit(60, 60)
    check(#g.taps == n, "easy chat: a miss never answers")
    hit(200, 89)
    check(st.confirmChoice == 2 and g.taps[#g.taps] == "a", "easy chat: NO")
    Chat.openFlag, Chat._state = false, nil

    local Tv = require("src.ui.game3.teachy_tv")
    local keep = { Tv.state, Tv.cursor, Tv.scroll, Tv._rows, Tv._session, Tv._bag }
    Tv.state, Tv.cursor, Tv.scroll, Tv._session, Tv._bag = "list", 1, 0, {}, {}
    Tv._rows = { {}, {}, {}, {}, {} }
    Stack.clear(); Stack.push("teachy_tv", Tv, {})
    n = #g.taps
    hit(120, 140)
    check(#g.taps == n, "teachy tv: a click below the list does nothing")
    hit(100, 22 + 2 * 16 + 8)
    check(Tv.cursor == 3 and g.taps[#g.taps] == "a", "teachy tv: a lesson (" .. Tv.cursor .. ")")
    Tv.state, n = "lesson", #g.taps
    hit(100, 50)
    check(#g.taps == n + 1 and g.taps[#g.taps] == "a", "teachy tv: a lesson reads on anywhere")
    Tv.state, Tv.cursor, Tv.scroll, Tv._rows, Tv._session, Tv._bag = unpack(keep)
    Stack.clear()

    local Help = require("src.ui.game3.help_system")
    local was = { Help.open, Help.level, Help.rows, Help.cursor, Help.scroll }
    Help.open, Help.level, Help.cursor, Help.scroll = true, "main", 1, 0
    Help.rows = { { id = 1 }, { id = 2 }, {} }
    hit(100, 50)
    check(Help.cursor == 2 and g.taps[#g.taps] == "a", "help: a topic")
    hit(225, 8)
    check(g.taps[#g.taps] == "b", "help: the B caption")
    Help.level, Help.rows, Help.cursor = "submenu", {}, 1
    for i = 1, 10 do Help.rows[i] = { id = i } end
    g.wheel(100, 70, -1)
    check(Help.scroll == 1, "help: the wheel scrolls the questions")
    Help.level, n = "article", #g.taps
    hit(100, 90)
    check(#g.taps == n + 1 and g.taps[#g.taps] == "a", "help: an answer is read past")
    Help.open, Help.level, Help.rows, Help.cursor, Help.scroll = unpack(was, 1, 5)
    require("src.core.GameVersion").set("red")
  end

  -- 33. Emerald: the Battle Factory, the Pyramid bag, the slot machine
  do
    local Stack = require("src.ui.game3.stack")
    local g = gen3("emerald")
    local function hit(x, y) g.aim(); g.click(x, y) end

    local st = { phase = "choose", cursor = 1, balls = {}, menuCursor = 0, yesNoCursor = 0 }
    for i = 1, 6 do st.balls[i] = { x = 35 * (i - 1) + 32 } end
    Stack.clear(); Stack.push("rse_factory_select", { _st = st, handleInput = function() end }, {})
    local n = #g.taps
    hit(120, 8)
    check(#g.taps == n, "factory: empty space does nothing")
    hit(137, 64)
    check(st.cursor == 4 and g.taps[#g.taps] == "a", "factory: a ball")
    st.phase, st.menuShown = "menu", true
    hit(200, 130)
    check(st.menuCursor == 1 and g.taps[#g.taps] == "a", "factory: RENT")
    st.menuShown, st.yesNoShown, n = false, true, #g.taps
    hit(60, 60)
    check(#g.taps == n, "factory: a miss never answers")
    hit(200, 134)
    check(st.yesNoCursor == 1, "factory: NO")

    st = { phase = "choose", cursor = 0, inEnemyScreen = true, actions = { 1, 2, 3, 4, 5 },
      balls = { { x = 72 }, { x = 120 }, { x = 168 } } }
    Stack.clear(); Stack.push("rse_factory_swap", { _st = st, handleInput = function() end }, {})
    hit(168, 64)
    check(st.cursor == 2, "factory swap: a ball")
    hit(200, 127)
    check(st.cursor == 3, "factory swap: PKMN FOR SWAP")
    hit(210, 151)
    check(st.cursor == 4, "factory swap: CANCEL")

    local Pyramid = require("src.core.game3.rse.frontier.pyramid")
    local keep = Pyramid.bagCursor
    Pyramid.bagCursor = { cursor = 0, scroll = 0 }
    st = { mode = "list", count = 11, maxShown = 8, fade = 0 }
    Stack.clear(); Stack.push("rse_pyramid_bag", { _st = st, handleInput = function() end }, {})
    hit(150, 17 + 2 * 16 + 8)
    check(Pyramid.bagCursor.cursor == 2 and g.taps[#g.taps] == "a", "pyramid bag: third item")
    g.wheel(150, 60, -1)
    check(Pyramid.bagCursor.scroll == 1, "pyramid bag: the wheel scrolls")
    Pyramid.bagCursor = keep

    local Slots = require("src.ui.game3.rse.slot_machine")
    local active = Slots.active
    local screen = {}
    Slots.active = function() return screen end
    Stack.clear(); Stack.push("rse_slot_machine", { handleInput = function() end }, {})
    hit(100, 50)
    check(g.taps[#g.taps] == "a", "slots: the reels")
    hit(100, 130)
    check(g.taps[#g.taps] == "down", "slots: bet a coin")
    screen.yesNo, n = { tx = 21, ty = 7, cursor = 0 }, #g.taps
    hit(60, 60)
    check(#g.taps == n, "slots: a miss never quits")
    hit(180, 7 * 8 + 24)
    check(screen.yesNo.cursor == 1 and g.taps[#g.taps] == "a", "slots: NO")
    Slots.active = active

    -- FireRed's own slot machine: B asks "Quit playing?", YES / NO are rows
    local Fr = require("src.ui.game3.slot_machine")
    local keepFr = { Fr.task, Fr._yesNo }
    Fr.task, Fr._yesNo = "quit", 1
    Stack.clear(); Stack.push("slot_machine", Fr, {})
    n = #g.taps
    hit(60, 60)
    check(#g.taps == n, "frlg slots: a miss never answers the quit question")
    hit(170, 9 * 8 + 18)
    check(Fr._yesNo == 2 and g.taps[#g.taps] == "a", "frlg slots: NO under the pointer")
    hit(170, 9 * 8 + 5)
    check(Fr._yesNo == 1 and g.taps[#g.taps] == "a", "frlg slots: YES under the pointer")
    Fr.task, Fr._yesNo = keepFr[1], keepFr[2]

    -- Ruby / Sapphire PC: the MARK window's rows
    local BoxS = require("src.ui.game3.box_storage_ui")
    local keepBox = { BoxS.mode, BoxS._markings, BoxS.open }
    BoxS.open, BoxS.mode, BoxS._markings = true, "markings", { cursor = 0, value = 0, original = 0 }
    Stack.clear(); Stack.push("box_storage", BoxS, {})
    hit(200, 24 + 3 * 16 + 4)
    check(BoxS._markings.cursor == 3 and g.taps[#g.taps] == "a", "pc marks: a mark under the pointer")
    hit(200, 24 + 5 * 16 + 4)
    check(BoxS._markings.cursor == 5, "pc marks: CANCEL row")
    BoxS.mode, BoxS._markings, BoxS.open = keepBox[1], keepBox[2], keepBox[3]
    Stack.clear()

    -- Ruby / Sapphire MYSTERY EVENT from the main menu
    local ev = { state = "list", cursor = 1, scroll = 0, VISIBLE = 4, rows = { {}, {}, {}, {}, {}, {} } }
    local keepPhase = g.game.phase
    g.game.phase = "boot"
    g.game.boot = { custom = { menu = { state = "events", items = { "x" }, events = ev } } }
    hit(100, 8 + 2 * 16 + 4)
    check(ev.cursor == 3 and g.taps[#g.taps] == "a", "mystery events: an event under the pointer")
    n = #g.taps
    hit(100, 8 + 4 * 16 + 4)
    check(#g.taps == n, "mystery events: below the four rows nothing")
    ev.state = "ready"
    hit(100, 80)
    check(g.taps[#g.taps] == "a" and #g.taps == n + 1, "mystery events: the ready page waits for A")
    ev.state = "fetching"
    n = #g.taps
    hit(100, 80)
    check(#g.taps == n, "mystery events: a click while it fetches does nothing")
    g.game.boot, g.game.phase = nil, keepPhase

    -- Ruby / Sapphire starter: the confirm box has no tx / ty
    local rsx = gen3("ruby")
    local conf = { cursor = 0 }
    Stack.clear(); Stack.push("starter_choose", { _screen = { state = "confirm", confirm = conf }, handleInput = function() end }, {})
    rsx.aim(); rsx.click(190, 80 + 4)
    check(conf.cursor == 1 and rsx.taps[#rsx.taps] == "a", "rs starter: NO under the pointer")
    rsx.click(190, 64 + 4)
    check(conf.cursor == 0, "rs starter: YES under the pointer")
    Stack.clear()

    -- Ruby / Sapphire START > MODS confirm: the box is one tile down and right
    local ov = { kind = "confirm", index = 1, _box = { ynTop = 5 } }
    Stack.clear(); Stack.push("mod_manager", { _mgr = { overlay = ov }, handleInput = function() end }, {})
    rsx.aim(); rsx.click(190, 6 * 8 + 16 + 12)
    check(ov.index == 2 and rsx.taps[#rsx.taps] == "a", "rs mods confirm: NO under the pointer")
    Stack.clear()

    -- Ruby / Sapphire summary: swapping moves moves the target, not the carried move
    local rsg = gen3("ruby")
    local mv = { 1, 2, 3, 0 }
    local sm = { _state = "swap", _page = 2, _party = { { moves = mv } }, _cursor = 1,
      _selected = 0, _switch = 0, handleInput = function() end }
    Stack.clear(); Stack.push("summary", sm, {})
    rsg.aim(); rsg.click(150, 32 + 2 * 16 + 4)
    check(sm._switch == 2 and sm._selected == 0 and rsg.taps[#rsg.taps] == "a",
      "rs summary: swap target follows the pointer, the carried move stays")
    n = #rsg.taps
    rsg.click(150, 32 + 4 * 16 + 4)
    check(#rsg.taps == n, "rs summary: no 5th row while swapping")
    sm._state = "detail"
    rsg.click(150, 32 + 1 * 16 + 4)
    check(sm._selected == 1, "rs summary: detail picks the move")
    Stack.clear()
    require("src.core.GameVersion").set("red")
  end

  -- 34. Emerald: roulette, Battle Dome, contests, decorating, PokeNav pages
  do
    local Stack = require("src.ui.game3.stack")
    local g = gen3("emerald")
    local function hit(x, y) g.aim(); g.click(x, y) end
    local function layer(id, mod)
      mod.handleInput = mod.handleInput or function() end
      Stack.clear(); Stack.push(id, mod, {})
    end

    local Roulette = require("src.ui.game3.rse.roulette")
    local active = Roulette.active
    local data = { [4] = 6 }
    local fn = function() end
    local screen = { fn = { taskHandleBetGridInput = fn },
      m = { tasks = { t = { { isActive = true, func = fn, data = data } } } } }
    function screen:frame(inp)
      local d = inp.new
      data[4] = data[4] + (d.up and -5 or d.down and 5 or d.left and -1 or d.right and 1 or 0)
    end
    Roulette.active = function() return screen end
    layer("rse_roulette", {})
    for _, c in ipairs({ { 3, 4 }, { 0, 1 }, { 2, 0 }, { 0, 3 }, { 1, 1 } }) do
      hit(112 + c[2] * 24 + 12, 56 + c[1] * 24 + 12)
      check(data[4] == c[1] * 5 + c[2] and g.taps[#g.taps] == "a",
        "roulette: bet on " .. (c[1] * 5 + c[2]) .. " (" .. data[4] .. ")")
    end
    local n = #g.taps
    hit(30, 30)
    check(#g.taps == n, "roulette: no bet beside the table")
    screen.yesNo, n = { tx = 21, ty = 9, cursor = 0 }, #g.taps
    hit(60, 60)
    check(#g.taps == n, "roulette: a miss never answers")
    Roulette.active = active

    local st = { phase = "input", screen = "card", cardMode = "trainer", arrows = { left = true } }
    layer("rse_dome_tourney", { _st = st })
    hit(8, 80)
    check(g.taps[#g.taps] == "left", "dome card: the left arrow")
    hit(120, 90)
    check(g.taps[#g.taps] == "a", "dome card: anywhere else puts it away")

    local Contest = require("src.ui.game3.rse.contest")
    local was = Contest.active
    local choose = function() end
    local c = { playerIndex = 0, contest = { playerMoveChoice = 0 }, mons = { [0] = { moves = { [0] = 1, 2, 3, 0 } } } }
    local show = { c = c, fn = { taskHandleMoveSelectInput = choose },
      m = { tasks = { isActive = function() return true end } } }
    function show:frame(inp) c.contest.playerMoveChoice = c.contest.playerMoveChoice + (inp.new.down and 1 or -1) end
    Contest.active = function() return show end
    layer("rse_contest", {})
    hit(40, 88 + 2 * 16 + 8)
    check(c.contest.playerMoveChoice == 2 and g.taps[#g.taps] == "a", "contest: the third move")
    n = #g.taps
    hit(40, 88 + 3 * 16 + 8)
    check(#g.taps == n, "contest: an empty move slot does nothing")
    Contest.active = was

    local D = { state = "categories", catCursor = 0, WIN = { main = { width = 18 } } }
    function D.handleInput(inp) D.catCursor = D.catCursor + (inp:wasPressed("down") and 1 or -1) end
    layer("rse_decoration", D)
    hit(40, 9 + 3 * 16 + 8)
    check(D.catCursor == 3 and g.taps[#g.taps] == "a", "decorating: a category (" .. D.catCursor .. ")")
    D.state, n = "yesno", #g.taps
    hit(60, 140)
    check(#g.taps == n, "decorating: a miss never answers")

    local list = { entries = { 1, 2, 3 }, top = 0, sel = 0 }
    layer("rse_pokenav", { _s = { phase = "menu", busy = function() return false end,
      screen = { handler = "input", list = list } } })
    hit(150, 8 + 2 * 16 + 8)
    check(list.sel == 2 and g.taps[#g.taps] == "a", "pokenav list: the third Pokemon")
    -- the CONDITION graph reads up / down as HELD keys: the wheel holds them,
    -- a ball is walked to, CANCEL is B
    local cond = { handler = "input", graph = {}, list = { listCount = 4, currIndex = 0 } }
    layer("rse_pokenav", { _s = { phase = "menu", busy = function() return false end, screen = cond } })
    g.aim()
    n = #g.taps
    g.hooks["input.wheel"](function() end, g.game, -1)
    g.hooks["input.wheel"](function() end, g.game, 1)
    check(g.taps[n + 1] == "down" and g.taps[n + 2] == "up", "condition graph: the wheel presses down / up")
    n = #g.taps
    g.click(226, 2 * 20 + 8)
    for _ = 1, 3 do g.hooks["input.step"](function() end, g.game, 0) end
    check(g.taps[n + 1] == "down", "condition graph: a ball below is walked to with down")
    cond.list.currIndex = 2
    n = #g.taps
    for _ = 1, 30 do g.hooks["input.step"](function() end, g.game, 0) end
    check(#g.taps == n, "condition graph: it stops once there")
    g.click(220, 128)
    check(g.taps[#g.taps] == "b", "condition graph: CANCEL is B")
    -- MATCH CALL: CALL / CHECK / CANCEL beside the list
    local call = { handler = "options", options = { 0, 1, 2 }, optionCursor = 0, entries = { 1, 2, 3 }, top = 0, sel = 0 }
    layer("rse_pokenav", { _s = { phase = "menu", busy = function() return false end, screen = call } })
    hit(40, 72 + 2 * 16 + 8)
    check(call.optionCursor == 2 and g.taps[#g.taps] == "a", "match call: CANCEL in the option box (" .. call.optionCursor .. ")")
    -- the Hoenn Pokedex list (nothing in the real game answered to the mouse)
    local DexE = require("src.ui.game3.rse.pokedex")
    local dexS = { page = DexE.PAGE.MAIN, fn = "mainInput", menuIsOpen = false,
      pal = { fadeActive = function() return false end } }
    layer("rse_pokedex", { _s = dexS })
    local nd = #g.taps
    hit(180, 72 + 8)
    check(g.taps[nd + 1] == "a", "hoenn dex: a click on the chosen name is A (" .. tostring(g.taps[nd + 1]) .. ")")
    -- the screen's inner step changes on its own: it must not disarm the pointer
    g.aim()
    dexS.fn = "scrolling"; g.move(180, 80); dexS.fn = "mainInput"
    nd = #g.taps
    g.click(180, 80)
    check(g.taps[nd + 1] == "a", "hoenn dex: a change of its inner step does not eat the click")
    dexS.page = DexE.PAGE.INFO
    g.aim(); dexS.fn = "switch"; g.move(150, 8); dexS.fn = "infoInput"
    nd = #g.taps
    g.click(150, 8)
    check(dexS.selectedScreen == 2 and g.taps[nd + 1] == "a", "hoenn dex info: the SIZE tab is clicked at once")
    -- the tabs of the CRY page: SIZE is reached with the game's own right key
    dexS.page, dexS.fn = DexE.PAGE.CRY, "cryInput"
    g.aim(); g.move(150, 8)
    local keysBefore = #g.taps
    g.click(150, 8)
    for _ = 1, 3 do g.hooks["input.step"](function() end, g.game, 0) end
    check(g.taps[keysBefore + 1] == "right", "hoenn dex cry: the SIZE tab presses right (the game's own sound) (" .. tostring(g.taps[keysBefore + 1]) .. ")")
    for _ = 1, 40 do g.hooks["input.step"](function() end, g.game, 0) end
    check(#g.taps == keysBefore + 1, "hoenn dex cry: a refused tab is not pressed again")
    keysBefore = #g.taps
    g.click(210, 8)
    check(g.taps[keysBefore + 1] == "b", "hoenn dex cry: B CANCEL is a click away")
    -- AREA -> SIZE: the game goes by way of CRY; the mouse skips the loading of it
    dexS.page, dexS.fn, dexS.state, dexS.area = DexE.PAGE.AREA, "areaInput", 0, { inputState = 1 }
    g.aim(); g.move(150, 8)
    keysBefore = #g.taps
    g.click(150, 8)
    g.hooks["input.step"](function() end, g.game, 0)
    dexS.area.inputState = 2                -- the game reacts to the key: it fades the page out ...
    for _ = 1, 3 do g.hooks["input.step"](function() end, g.game, 0) end
    check(g.taps[keysBefore + 1] == "right", "hoenn dex: AREA to SIZE starts with the game's right key")
    dexS.fn, dexS.state = "loadCry", 0      -- ... and is about to load CRY
    for _ = 1, 4 do g.hooks["input.step"](function() end, g.game, 0) end
    check(dexS.fn == "loadSize", "hoenn dex: AREA to SIZE does not stop to load CRY (" .. tostring(dexS.fn) .. ")")
    dexS.area, dexS.state = nil, nil
    -- the search page: a click walks to the row with the game's keys and opens it
    local S = DexE.SEARCH
    local q = { phase = "topbar", topBar = 0, menuItem = S.NAME, cursor = {}, scroll = {}, paramBox = false }
    dexS.page, dexS.fn, dexS.searchState, dexS.nationalEnabled = DexE.PAGE.SEARCH, "searchTopBar", q, true
    local seenKeys = #g.taps
    local function game(key) -- a little of the game's own rules
      if q.paramBox then
        local c = q.cursor[q.menuItem] or 0
        if key == "down" then q.cursor[q.menuItem] = c + 1
        elseif key == "up" and c > 0 then q.cursor[q.menuItem] = c - 1
        elseif key == "a" or key == "b" then q.paramBox, q.phase = false, "menu" end
      elseif q.phase == "topbar" then
        if key == "a" then q.phase, q.menuItem = "menu", S.NAME
        elseif key == "right" then q.topBar = q.topBar + 1
        elseif key == "left" then q.topBar = q.topBar - 1 end
      else
        local row = { [S.NAME] = 0, [S.COLOR] = 1, [S.TYPE_LEFT] = 2, [S.TYPE_RIGHT] = 2, [S.ORDER] = 3, [S.MODE] = 4, [S.OK] = 5 }
        local byRow = { [0] = S.NAME, S.COLOR, S.TYPE_LEFT, S.ORDER, S.MODE, S.OK }
        if key == "down" and row[q.menuItem] < 5 then q.menuItem = byRow[row[q.menuItem] + 1]
        elseif key == "up" and row[q.menuItem] > 0 then q.menuItem = byRow[row[q.menuItem] - 1]
        elseif key == "a" then q.paramBox, q.phase = true, "param" end
      end
    end
    local function run()
      for _ = 1, 80 do
        g.hooks["input.step"](function() end, g.game, 0)
        while seenKeys < #g.taps do seenKeys = seenKeys + 1; game(g.taps[seenKeys]) end
      end
    end
    g.aim(); g.move(60, 40)
    g.click(60, 40)   -- the COLOR row while only the top bar is shown: nothing yet
    run()
    check(q.phase == "topbar" and not q.paramBox, "hoenn dex search: the rows wait until SEARCH has been opened")
    g.move(20, 8)
    run()
    check(q.phase == "topbar" and q.topBar == 0, "hoenn dex search: pointing at a tab only highlights it")
    g.click(20, 8)    -- SEARCH
    run()
    check(q.phase == "menu", "hoenn dex search: a click on SEARCH opens its rows")
    g.aim(); g.move(60, 40)
    g.click(60, 40)   -- now the COLOR row
    run()
    check(q.paramBox and q.menuItem == S.COLOR, "hoenn dex search: one click on COLOR opens its list (item " .. tostring(q.menuItem) .. ")")
    g.click(200, 9 + 3 * 16 + 8) -- the fourth option
    run()
    check(not q.paramBox and q.cursor[S.COLOR] == 3, "hoenn dex search: one click on an option picks it (" .. tostring(q.cursor[S.COLOR]) .. ")")
    g.click(20, 96 + 8)           -- OK, two rows further down
    run()
    check(q.menuItem == S.OK and q.paramBox, "hoenn dex search: a click on OK walks down to it and presses A")
    -- pointing alone only moves the highlight; a click then opens
    q.phase, q.menuItem, q.paramBox, q.cursor = "menu", S.NAME, false, {}
    g.aim(); g.move(60, 56) -- the TYPE row
    run()
    check(q.menuItem == S.TYPE_LEFT and not q.paramBox, "hoenn dex search: pointing at a row only highlights it (" .. tostring(q.menuItem) .. ")")
    g.click(60, 56)
    run()
    check(q.paramBox, "hoenn dex search: a click on the highlighted row opens it")
    g.aim(); g.move(200, 9 + 2 * 16 + 8)
    run()
    check(q.paramBox and (q.cursor[q.menuItem] or 0) == 2, "hoenn dex search: pointing at an option moves its arrow (" .. tostring(q.cursor[q.menuItem]) .. ")")
    g.click(200, 9 + 2 * 16 + 8)
    run()
    check(not q.paramBox, "hoenn dex search: a click on the option under the arrow picks it")
    -- the search ran: its message waits for A, a click anywhere is A
    dexS.fn = "searchDone"
    g.aim(); g.move(60, 40)
    keysBefore = #g.taps
    g.click(60, 40)
    check(g.taps[keysBefore + 1] == "a", "hoenn dex search: the result message is closed by a click")
    dexS.fn = "searchTopBar"
    dexS.searchState = nil
    dexS.page = DexE.PAGE.MAIN
    local shelf = { handler = "input", normalIds = { 1, 2, 3 }, giftIds = {}, selectedPos = 0 }
    layer("rse_pokenav", { _s = { phase = "menu", busy = function() return false end, screen = shelf } })
    hit(88 + 2 * 16 + 8, 40)
    check(shelf.selectedPos == 2 and g.taps[#g.taps] == "a", "pokenav ribbons: the third ribbon")
    Stack.clear()
    require("src.core.GameVersion").set("red")
  end

  -- 35. Ruby / Sapphire: the word editors, their PokeNav, their YES / NOs
  do
    local Stack = require("src.ui.game3.stack")
    local g = gen3("ruby")
    local function hit(x, y) g.aim(); g.click(x, y) end
    local function layer(id, mod)
      mod.handleInput = mod.handleInput or function() end
      Stack.clear(); Stack.push(id, mod, {})
    end
    local groups = {}
    for i = 1, 12 do groups[i] = {} end
    local C = { _state = "input", _view = "phrase", row = 0, col = 0, groups = groups,
      _group = { row = 0, col = 0, top = 0 },
      _man = { rows = 2, columns = 2, wordCount = 4, footer = { x = 28, y = 96, stride = 56 },
        wordPens = { { x = 48, y = 24 }, { x = 136, y = 24 }, { x = 48, y = 40 }, { x = 136, y = 40 } } } }
    layer("rs_easy_chat_editor", C)
    local n = #g.taps
    hit(5, 70)
    check(#g.taps == n, "rs words: empty space does nothing")
    hit(150, 48)
    check(C.row == 1 and C.col == 1 and g.taps[#g.taps] == "a", "rs words: a slot")
    hit(100, 96)
    check(C.row == 2 and C.col == 1, "rs words: CANCEL")
    C._view = "groups"
    hit(120, 88 + 16 + 8)
    check(C._group.row == 1 and C._group.col == 1 and not C._group.sidebar, "rs words: a group")
    hit(220, 88 + 16 + 8)
    check(C._group.sidebar and C._group.row == 1, "rs words: the switch at the side")
    C._group = { row = 0, col = 0, top = 0 }
    g.wheel(40, 100, -1)
    check(C._group.top == 1, "rs words: the wheel scrolls the groups")
    C._view, C._confirm, n = "phrase", { kind = "save", cursor = 0 }, #g.taps
    hit(60, 60)
    check(#g.taps == n, "rs words: a miss never answers")
    hit(210, 96)
    check(C._confirm.cursor == 1 and g.taps[#g.taps] == "a", "rs words: NO")

    local Nav = require("src.ui.game3.rs.pokenav.init")
    local active = Nav.active
    local s = { phase = "active", busy = 0, menu = "main", cursor = 0, rows = { true, true, true },
      nav = { menus = { main = { count = 3, optionX = 136, top = 56, spacing = 20 } } } }
    Nav.active = function() return s end
    layer("rs_pokenav", {})
    hit(180, 56 + 2 * 20)
    check(s.cursor == 2 and g.taps[#g.taps] == "a", "rs pokenav: the third item")
    s.menu, s.feature = "condition_results", { top = 1, index = 1, rows = { 1, 2, 3 } }
    hit(150, 8 + 16 + 8)
    check(s.feature.index == 2, "rs pokenav: a Pokemon in the list")
    s.menu, s.feature = "map", { x = 1, y = 2, setSection = function() end, moveFrames = 0 }
    n = #g.taps
    hit(84, 84)
    check(s.feature.x == 10 and s.feature.y == 10 and #g.taps == n, "rs pokenav map: the cursor follows")
    s.menu, s.feature = "ribbons_detail", { normal = { 1, 2, 3 }, gift = {}, row = 0, column = 0 }
    hit(88 + 2 * 16 + 8, 40)
    check(s.feature.column == 2 and g.taps[#g.taps] == "a", "rs pokenav: a ribbon")
    Nav.active = active

    local Slots = require("src.ui.game3.rse.slot_machine")
    local was = Slots.active
    local screen = { yesNo = { tx = 21, ty = 7, cursor = 0 } }
    Slots.active = function() return screen end
    layer("rse_slot_machine", {})
    hit(190, 64 + 24)
    check(screen.yesNo.cursor == 1, "rs slots: NO one tile lower")
    Slots.active = was

    local Blender = require("src.ui.game3.rs.berry_blender")
    local blend = Blender.active
    local select = 0
    local box = { input = function(_, inp)
      if inp.new.up then select = 1 - select end
      if inp.new.a then return select end
    end }
    Blender.active = function() return { yesNo = box } end
    layer("rs_berry_blender", {})
    hit(205, 96)
    check(select == 1 and g.taps[#g.taps] == "a", "rs blender: NO")
    hit(205, 80)
    check(select == 0, "rs blender: YES")
    Blender.active = blend
    Stack.clear()
    require("src.core.GameVersion").set("red")
  end

  -- 36. screens with nothing to point at: the left button is A
  do
    local Stack = require("src.ui.game3.stack")
    local g = gen3("emerald")
    for _, id in ipairs({ "frlg_mail", "rs_mail", "rse_mail", "hall_of_fame", "trade_scene",
      "cable_car", "rayquaza_scene", "rse_credits", "evolution_scene" }) do
      Stack.clear(); Stack.push(id, { handleInput = function() end }, {})
      g.aim()
      local n = #g.taps
      g.click(120, 80)
      check(g.taps[n + 1] == "a", id .. ": a click anywhere is A")
      g.press(120, 80, 2)
      check(g.taps[#g.taps] == "b", id .. ": right = B")
    end
    -- the evolution scene's own YES / NO: rows only, a blind click does nothing
    local Choice = require("src.ui.game3.choice")
    Stack.clear(); Choice.reset(); Stack.push("evolution_scene", { handleInput = function() end }, {})
    Choice.yesNo(function() end)
    g.aim()
    local n = #g.taps
    g.click(20, 20)
    check(#g.taps == n, "evolution YES/NO: a blind click does nothing")
    Choice.reset(); Stack.clear()
    require("src.core.GameVersion").set("red")
  end

  -- 37. Gen 3: the side mouse buttons are L / R (the keys Q / E stay)
  do
    local Stack = require("src.ui.game3.stack")
    local g = gen3("firered")
    Stack.clear()
    local seen = {}
    g.game.input = { sourcePress = function(_, b) seen[#seen + 1] = b end, sourceRelease = function() end }
    g.press(100, 80, 4); g.press(100, 80, 5)
    check(seen[1] == "l" and seen[2] == "r" and #g.taps == 0, "gen3: side buttons are L and R")
    g.game.input = {}
    require("src.core.GameVersion").set("red")
  end

  -- 38. an engine update must not crash the game: the mod falls through,
  -- then switches itself off and shows a banner
  do
    local Sandbox = require("src.mods.Sandbox")
    local GameVersion = require("src.core.GameVersion")
    GameVersion.set("firered")
    local env = Sandbox.envFor({ modId = "mouse_touch_support", permissions = { engine_internals = true } })
    local hooks, logged = {}, {}
    local mod = { path = MODDIR, read = function(_, f) return readMod(f) end,
      manifest = { github = "someone/mouse-support" },
      options = { get = function() return "on" end },
      log = { error = function(_, fmt, ...) logged[#logged + 1] = fmt:format(...) end },
      hooks = { wrap = function(_, name, cb) hooks[name] = cb end },
      input = { tap = function() end } }
    assert(Sandbox.compile(readMod("main.lua"), "@main.lua", env))()(mod)
    check(hooks["input.pointer"] and hooks["render.hud"], "guard: hooks and the banner hook are registered")
    -- break the engine under the mod: the pointer hook now throws
    local Renderer = require("src.render.Renderer")
    local Stk = require("src.ui.game3.stack")
    local real = Stk.top
    Stk.top = function() error("engine changed") end
    local passes = 0
    local game = { generation = 3, phase = "field", input = {}, renderer = Renderer }
    for _ = 1, 40 do
      hooks["input.pointer"](function() passes = passes + 1 end, game,
        { phase = "pressed", source = "mouse", x = 100, y = 100, button = 1 })
    end
    Stk.top = real
    check(passes == 40, "guard: a broken hook never swallows the game's own input (" .. passes .. ")")
    check(#logged > 0, "guard: the mod says it switched itself off (" .. tostring(logged[#logged]) .. ")")
    local drawn = false
    local gfx = love.graphics
    local oldPrintf = gfx.printf
    gfx.printf = function() drawn = true end
    hooks["render.hud"](function() end, game, {})
    gfx.printf = oldPrintf
    check(drawn, "guard: a banner is drawn once the mod is off")
    -- an engine without a module the mod needs: off from the start, no error
    local hooks2 = {}
    local pkg = package.loaded["src.ui.game3.choice"]
    package.loaded["src.ui.game3.choice"] = nil
    local saved = package.loaders[2]
    local engineLoader = package.loaders[2]
    table.remove(package.loaders, 2)
    local okLoad = pcall(function()
      local mod2 = { path = MODDIR, read = mod.read, options = mod.options, log = mod.log,
        hooks = { wrap = function(_, n, cb) hooks2[n] = cb end }, input = mod.input }
      assert(Sandbox.compile(readMod("main.lua"), "@main.lua", env))()(mod2)
    end)
    table.insert(package.loaders, 2, engineLoader)
    package.loaded["src.ui.game3.choice"] = pkg
    check(okLoad and hooks2["render.hud"] and not hooks2["input.pointer"],
      "guard: a missing engine module leaves only the banner, no crash")
    require("src.core.GameVersion").set("red")
  end

  -- 39. a click we answered is ours until released: another mod's pointer hook
  -- (Gen 3 Boxes taps on release) must not see its release as a tap of its own
  do
    local Stack = require("src.ui.game3.stack")
    local Choice = require("src.ui.game3.choice")
    local g = gen3("emerald")
    Stack.clear(); Choice.reset()
    local RomText = require("src.core.game3.rom_text")
    for key, value in pairs({ gText_Yes = "YES", gText_No = "NO" }) do
      RomText.overrides[key] = RomText.overrides[key] or { { t = "text", s = value } }
    end
    Choice.yesNo(function() end)
    g.aim()
    local x, y = Choice.left * 8 + 10, Choice.top * 8 + 2 + 14 + 6
    local seen = 0
    local function send(phase)
      local wx, wy = win(x, y)
      return g.hooks["input.pointer"](function() seen = seen + 1 end, g.game,
        { phase = phase, source = "mouse", id = 1, x = wx, y = wy, button = 1 })
    end
    send("pressed"); send("released")
    check(seen == 0, "a click we answered never reaches the next mod, press or release (" .. seen .. ")")
    send("released")
    check(seen == 1, "a release we did not answer still passes on")
    -- a press that another mod consumed down the chain: its release must reach it
    Choice.reset(); Stack.clear()
    g.aim()
    local released = 0
    local wx, wy = win(100, 60)
    g.hooks["input.pointer"](function() return true end, g.game,
      { phase = "pressed", source = "mouse", id = 1, x = wx, y = wy, button = 1 })
    g.hooks["input.pointer"](function() released = released + 1 end, g.game,
      { phase = "released", source = "mouse", id = 1, x = wx, y = wy, button = 1 })
    check(released == 1, "a press consumed by another mod: its release still reaches it")
    Choice.reset(); Stack.clear()
    require("src.core.GameVersion").set("red")
  end

  -- 40. Gen 3 Boxes answers the PC's mouse itself: its screen is left to it.
  -- Useful Bag draws its lists over the window: no row is guessed there.
  do
    local Stack = require("src.ui.game3.stack")
    local g = gen3("firered")
    local Box = require("src.ui.game3.box_storage_ui")
    Box.open, Box.mode, Box.subMode, Box.drawerOpen, Box.cursorSlot = true, "browse", "move", false, 1
    Stack.clear(); Stack.push("box_storage", Box, { hideBelow = true })
    g.others.gen3_box = true
    g.aim()
    local passes = 0
    local wx, wy = win(100, 60)
    g.hooks["input.pointer"](function() passes = passes + 1 end, g.game,
      { phase = "pressed", source = "mouse", id = 1, x = wx, y = wy, button = 1 })
    local wheelPassed = false
    g.hooks["input.wheel"](function() wheelPassed = true end, g.game, -1)
    check(passes == 1 and wheelPassed and #g.taps == 0,
      "Gen 3 Boxes present: its click and wheel on the PC are left to it")
    g.press(100, 60, 2)
    check(g.taps[#g.taps] == "b", "Gen 3 Boxes present: right = B still works")
    g.others.gen3_box = nil
    Box.open = false; Stack.clear()

    require("src.core.GameVersion").set("red")
    local hooks, taps, game, states = setup()
    local items = {}
    for i = 1, 4 do items[i] = { label = "ITEM" .. i } end
    local l = setmetatable({ items = items, index = 1, scroll = 0, rows = 4, __usefulBagKind = "bag" },
      require("src.ui.ListMenu"))
    states[1] = l
    aim(hooks, game)
    click(hooks, game, 80, 40)
    check(l.index == 1 and #taps == 0, "Useful Bag list: a click picks nothing it cannot see")
    require("src.core.GameVersion").set("red")
  end

  -- 41. dialogue speeds up while A / B is kept down: the mouse button holds it
  do
    local Stack = require("src.ui.game3.stack")
    local Message = require("src.ui.game3.message")
    local g = gen3("emerald")
    Stack.clear()
    Message.open = true
    g.aim()
    local n = #g.taps
    g.press(100, 130)
    check(g.taps[n + 1] == "a" and (g.taps.released or 0) == 0, "hold: a click on the text box keeps A down")
    g.release(100, 130)
    check(g.taps.released == 1, "hold: letting go of the mouse button lets go of A")
    g.press(100, 130, 2)
    g.cancel()
    check(g.taps.released == 2, "hold: a lost focus lets go of B too")
    Message.open = false
    require("src.core.GameVersion").set("red")
  end

  -- 42. FireRed's habitat pages: the arrow beside the third Pokemon turns the page
  do
    local Stack = require("src.ui.game3.stack")
    local g = gen3("firered")
    local Data = require("src.core.game3.pokedex_data")
    local was = Data.getUnlockedCategoryPages
    Data.getUnlockedCategoryPages = function() return { { mons = { 1, 2, 3 } }, { mons = { 4, 5, 6 } } } end
    local dex = { screen = "category_grid", currentCategory = 1, categoryPage = 1, categorySlot = 1,
      handleInput = function() end }
    Stack.clear(); Stack.push("pokedex", dex, {})
    g.aim()
    local n = #g.taps
    g.click(225, 78) -- on the arrow, under the third picture
    check(g.taps[n + 1] == "right", "frlg habitat: a click on the arrow turns the page (" .. tostring(g.taps[n + 1]) .. ")")
    g.click(190, 50) -- on the picture itself
    check(g.taps[#g.taps] == "a" and dex.categorySlot == 3, "frlg habitat: a click on the picture still opens it")
    -- the data screen: the captions swap their buttons on its second page
    local data = { screen = "data", dataPage = 1, handleInput = function() end }
    Stack.clear(); Stack.push("pokedex", data, {})
    g.aim()
    n = #g.taps
    g.click(165, 152)
    check(g.taps[n + 1] == "a", "frlg data page 1: NEXT DATA is A")
    g.click(215, 152)
    check(g.taps[#g.taps] == "b", "frlg data page 1: CANCEL is B")
    data.dataPage = 2
    g.aim()
    g.click(200, 152)
    check(g.taps[#g.taps] == "b", "frlg data page 2: PREVIOUS DATA is B, not CANCEL")
    g.click(140, 152)
    check(g.taps[#g.taps] == "a", "frlg data page 2: CANCEL is A")
    Data.getUnlockedCategoryPages = was
    Stack.clear()
    require("src.core.GameVersion").set("red")
  end

  -- ---- cursor audit ----------------------------------------------------
  do
    local function record(kind, x, y) cursorLog[#cursorLog + 1] = { kind = kind, x = x, y = y } end
    local okF, Font = pcall(require, "src.render.Font")
    local okT, Theme = pcall(require, "src.ui.Theme")
    if okF and okT and Font.drawCode and not Font.__cursorWrapped then
      local old = Font.drawCode
      Font.__cursorWrapped = true
      Font.drawCode = function(code, x, y, ...)
        if code == Theme.cursor or code == Theme.cursorHollow then record("g1", x, y) end
        return old(code, x, y, ...)
      end
    end
    local okC, Chrome2 = pcall(require, "src.ui.gen2.Chrome")
    if okC and Chrome2.cursorThrough and not Chrome2.__cursorWrapped then
      local old = Chrome2.cursorThrough
      Chrome2.__cursorWrapped = true
      Chrome2.cursorThrough = function(tx, ty, ...)
        record("g2", tx * 8, ty * 8)
        return old(tx, ty, ...)
      end
    end
    local okW, Win = pcall(require, "src.ui.game3.window")
    if okW and Win.cursorPx and not Win.__cursorWrapped then
      local old = Win.cursorPx
      Win.__cursorWrapped = true
      Win.cursorPx = function(px, py, ...) record("g3", px, py) return old(px, py, ...) end
    end
    local okM, MC = pcall(require, "src.ui.game3.rs.menu_cursor")
    if okM and MC.draw and not MC.__cursorWrapped then
      local old = MC.draw
      MC.__cursorWrapped = true
      MC.draw = function(x, y, ...) record("g3", x, y) return old(x, y, ...) end
    end
    local stat = { zones = 0, ok = 0, bad = 0, nocursor = 0, nodraw = 0 }
    local badLines, pagesNoCursor = {}, {}
    for _, key in ipairs(cursorOrder) do
      local e = cursorSeen[key]
      local regions, state = e.regions, e.state
      if e.refresh then
        local okR, fresh = pcall(e.refresh)
        if okR and type(fresh) == "table" then regions = fresh else regions = {} end
      end
      local mod = type(state) == "table" and (state.mod or state) or nil
      local drawFn = type(mod) == "table" and mod.draw
      local label = tostring(regions.page or (type(state) == "table" and state.id) or "?")
      local any = false
      for _, r in ipairs(regions) do
        if r.select and r.hover ~= false then
          stat.zones = stat.zones + 1
          for i = #cursorLog, 1, -1 do cursorLog[i] = nil end
          local okS = pcall(r.select)
          local errD
          local okD = okS and drawFn and xpcall(function()
            love.graphics.push("all")
            drawFn(mod)
            love.graphics.pop()
          end, function(m) errD = tostring(m):sub(1, 110) return m end)
          if not okD then
            pcall(love.graphics.pop)
            stat.nodraw = stat.nodraw + 1
            local why = drawFn and (errD or "select failed") or "no draw function"
            pagesNoCursor[label .. " :: " .. why] = (pagesNoCursor[label .. " :: " .. why] or 0) + 1
          elseif #cursorLog == 0 then
            stat.nocursor = stat.nocursor + 1
          else
            any = true
            local c = cursorLog[#cursorLog]
            local inside = c.x >= r.x - 24 and c.x < r.x + r.w + 4 and c.y >= r.y - 8 and c.y < r.y + r.h + 2
            if inside then stat.ok = stat.ok + 1
            else
              stat.bad = stat.bad + 1
              badLines[#badLines + 1] = ("CURSOR %s: zone %d,%d %dx%d but %s cursor drawn at %d,%d"):format(
                label, r.x, r.y, r.w, r.h, c.kind, c.x, c.y)
            end
          end
        end
      end
    end
    table.sort(badLines)
    local shown = {}
    for _, l in ipairs(badLines) do if not shown[l] then shown[l] = true print(l) end end
    local why = {}
    for k, n in pairs(pagesNoCursor) do why[#why + 1] = ("%5d %s"):format(n, k) end
    table.sort(why, function(a, b) return a > b end)
    for i = 1, math.min(#why, 60) do print("NODRAW " .. why[i]) end
    print(("cursor audit: %d zones, %d cursor on the zone, %d OFF, %d drew no cursor, %d could not draw"):format(
      stat.zones, stat.ok, stat.bad, stat.nocursor, stat.nodraw))
  end

  table.sort(auditFound)
  for _, line in ipairs(auditFound) do print(line) end
  print(("audit: %d overlapping zone pairs seen while testing"):format(#auditFound))
  print(("passed %d, failed %d"):format(passed, failures))
  love.event.quit(failures == 0 and 0 or 1)
end

-- print errors and exit instead of showing the blue error screen
function love.errorhandler(msg) print("ERROR: " .. tostring(msg)); return nil end
