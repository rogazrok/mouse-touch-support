-- Mouse & Touch Support release check: one row per supported game, one column per
-- check. Run through tests/release.ps1. Not part of the mod package.
--   lovec tests/release <engineDir> <modDir> <indexDir>
local ENGINE, MODDIR, INDEX
local GAMES = { "red", "blue", "yellow", "gold", "silver", "crystal",
  "firered", "leafgreen", "emerald", "ruby", "sapphire" }
local GEN = { red = 1, blue = 1, yellow = 1, gold = 2, silver = 2, crystal = 2,
  firered = 3, leafgreen = 3, emerald = 3, ruby = 3, sapphire = 3 }

table.insert(package.loaders, 2, function(name)
  local path = ENGINE .. "/" .. name:gsub("%.", "/") .. ".lua"
  local f = io.open(path, "rb"); if not f then return nil end
  local src = f:read("*a"); f:close()
  return assert(loadstring(src, "@" .. path))
end)
local function readFile(p) local f = io.open(p, "rb"); if not f then return nil end local s = f:read("*a"); f:close(); return s end
local function readMod(file) return assert(readFile(MODDIR .. "/" .. file)) end

local results = {}   -- game -> { {name, status, note} }
local notes = {}     -- general findings
local function rec(game, name, ok, note)
  results[game] = results[game] or {}
  table.insert(results[game], { name = name, status = ok and "PASS" or "FAIL", note = note })
end
local function guard(game, name, fn)
  local ok, res, note = pcall(fn)
  if not ok then rec(game, name, false, tostring(res):sub(1, 160))
  else rec(game, name, res == true, note) end
end

function love.load(args)
  ENGINE, MODDIR, INDEX = args[1], args[2], args[3]
  require("src.core.GameVersion").set("red")
  local Renderer = require("src.render.Renderer"); Renderer:init()
  local GameVersion = require("src.core.GameVersion")
  local Sandbox = require("src.mods.Sandbox")
  local Game = require("src.core.Game")
  local manifest = readMod("manifest.json")

  -- ---- registry: manifest <-> engine --------------------------------------
  local inManifest = {}
  for id in manifest:match('"games"%s*:%s*%[(.-)%]'):gmatch('"(%w+)"') do inManifest[id] = true end
  for _, g in ipairs(GAMES) do
    guard(g, "in manifest", function() return inManifest[g] == true end)
    guard(g, "known to engine", function()
      return GameVersion.VERSIONS[g] ~= nil and GameVersion.VERSIONS[g].generation == nil
        and GEN[g] == 1 or (GameVersion.VERSIONS[g] and GameVersion.VERSIONS[g].generation == GEN[g]) or false
    end)
  end
  for id in pairs(GameVersion.VERSIONS) do
    if not inManifest[id] then notes[#notes + 1] = "FAIL: engine game '" .. id .. "' is missing from manifest.games" end
  end
  for id in pairs(inManifest) do
    if not GameVersion.VERSIONS[id] then notes[#notes + 1] = "FAIL: manifest lists '" .. id .. "', engine does not know it" end
  end
  local version = manifest:match('"version"%s*:%s*"([^"]+)"')
  notes[#notes + 1] = "INFO: manifest version " .. tostring(version)

  -- ---- every mod file compiles in the real sandbox ------------------------
  local files = {}
  for f in (readFile(INDEX .. "/modfiles.txt") or ""):gmatch("[^\r\n]+") do files[#files + 1] = f end
  local env = Sandbox.envFor({ modId = "mouse_touch_support", permissions = { engine_internals = true } })
  for _, f in ipairs(files) do
    local fn, err = Sandbox.compile(readMod(f), "@" .. f, env)
    if not fn then notes[#notes + 1] = "FAIL: " .. f .. " does not compile: " .. tostring(err) end
  end
  notes[#notes + 1] = "INFO: " .. #files .. " mod files compiled"

  -- ---- engine drift: modules the mod asks for must exist ------------------
  local engineFiles = {}
  for p in (readFile(INDEX .. "/engine_files.txt") or ""):gmatch("[^\r\n]+") do engineFiles[p] = true end
  local missing = {}
  for _, f in ipairs(files) do
    for name in readMod(f):gmatch('["\'](src%.[%w_%.]+)["\']') do
      local rel = name:gsub("%.", "/")
      if name:sub(-1) ~= "." and not (engineFiles[rel .. ".lua"] or engineFiles[rel .. "/init.lua"]) then
        missing[name] = f
      end
    end
  end
  local mm = {}
  for name, f in pairs(missing) do mm[#mm + 1] = name .. "  (" .. f .. ")" end
  table.sort(mm)
  for _, m in ipairs(mm) do notes[#notes + 1] = "WARN: engine module not found: " .. m end

  -- ---- screens: described by the mod vs pushed by the engine --------------
  local described = {}
  for _, f in ipairs(files) do
    for id in readMod(f):gmatch('kit%.screen%("@?([%w_]+)"') do described[id] = true end
  end
  local pushed = {}
  for id in (readFile(INDEX .. "/engine_ids.txt") or ""):gmatch("[^\r\n]+") do pushed[id] = true end
  local gap, stale = {}, {}
  local allText = {}
  for _, f in ipairs(files) do if f:find("^gen3_") then allText[#allText + 1] = readMod(f) end end
  allText = table.concat(allText, " ")
  -- an id also counts when it is listed in a loop: kit.screen(id, ...)
  for id in pairs(pushed) do
    if not described[id] and not described["@" .. id] and not allText:find('"' .. id .. '"', 1, true) then gap[#gap + 1] = id end
  end
  for id in pairs(described) do if not pushed[id] and not id:find("^@") then stale[#stale + 1] = id end end
  table.sort(gap); table.sort(stale)
  notes[#notes + 1] = "INFO: Gen 3 screens described: " .. (function() local n = 0 for _ in pairs(described) do n = n + 1 end return n end)()
  notes[#notes + 1] = "GAP (engine pushes, mod has no rows -> left button does nothing): " .. (#gap > 0 and table.concat(gap, ", ") or "none")
  notes[#notes + 1] = "INFO: described but not pushed by a literal id (other ways to open; fine): " .. (#stale > 0 and table.concat(stale, ", ") or "none")

  -- ---- per game: boot the real entry point ---------------------------------
  local function bootMod(version, optionGet)
    GameVersion.set(version)
    local hooks = {}
    local taps = {}
    local e = Sandbox.envFor({ modId = "mouse_touch_support", permissions = { engine_internals = true } })
    local mod = { path = MODDIR, read = function(_, f) return readMod(f) end,
      options = { get = optionGet or function(_, k) return "on" end },
      hooks = { wrap = function(_, name, cb)
        local prev = hooks[name]
        hooks[name] = not prev and cb or function(nxt, game, ev)
          return cb(function(g2, e2) return prev(nxt, g2, e2) end, game, ev)
        end
      end },
      input = { tap = function(_, _, btn) taps[#taps + 1] = btn end } }
    assert(Sandbox.compile(readMod("main.lua"), "@main.lua", e))()(mod)
    return hooks, taps
  end

  local function win(px, py)
    local R = Renderer:frameRects()
    return R.uox + px * R.Ux, R.uoy + py * R.Uy
  end
  local function ptr(hooks, game, phase, px, py, button)
    local x, y = win(px, py)
    return hooks["input.pointer"](function() end, game,
      { phase = phase, source = "mouse", id = 1, x = x, y = y, button = button or 1 })
  end

  for _, g in ipairs(GAMES) do
    local gen = GEN[g]
    local hooks, taps
    guard(g, "boots (hooks)", function()
      hooks, taps = bootMod(g)
      local need = (gen == 3) and { "input.pointer", "input.wheel", "input.key" }
        or { "input.pointer", "input.wheel" }
      for _, h in ipairs(need) do if not hooks[h] then return false, "no hook " .. h end end
      if gen == 2 and not hooks["render.hud"] then return false, "no render.hud" end
      return true
    end)
    guard(g, "option off = inert", function()
      local h2, t2 = bootMod(g, function() return "off" end)
      local game = { generation = gen, input = {}, renderer = Renderer,
        stack = { states = {}, top = function() end } }
      ptr(h2, game, "pressed", 100, 50, 1)
      return #t2 == 0
    end)

    if gen == 1 then
      guard(g, "menu: hover, click = A, right = B", function()
        local Menu = require("src.ui.Menu")
        hooks, taps = bootMod(g)
        Renderer.uiAnchors = nil
        local states = {}
        local game = { input = {}, renderer = Renderer,
          stack = { states = states, top = function() return states[#states] end } }
        local items = {}
        for i = 1, 6 do items[i] = { label = "ITEM" .. i } end
        local m = Menu.new(game, items, { tx = 10, ty = 0, tw = 10 })
        states[1] = m
        for _, x in ipairs({ 2, 70 }) do ptr(hooks, game, "moved", x, 2) end
        ptr(hooks, game, "pressed", 100, 50)
        if not (m.index == 3 and taps[1] == "a") then return false, "row 3 not chosen" end
        ptr(hooks, game, "pressed", 100, 50, 2)
        if taps[#taps] ~= "b" then return false, "right is not B" end
        return true
      end)
    elseif gen == 2 then
      guard(g, "START list: click = A, right = B", function()
        local Chrome = require("src.ui.gen2.Chrome")
        hooks, taps = bootMod(g)
        local states = {}
        local game = { input = {}, stack = { states = states, top = function() return states[#states] end } }
        hooks["render.hud"](function() end, game, { width = 800, height = 600, gameX = 80, gameY = 12, scale = 4 })
        local function at(px, py) return 80 + px * 4, 12 + py * 4 end
        local function send(phase, px, py, b)
          local x, y = at(px, py)
          return hooks["input.pointer"](function() end, game, { phase = phase, source = "mouse", x = x, y = y, button = b })
        end
        local holder = { list = Chrome.List.new({ items = { "DEX", "MON", "PACK", "GEAR", "SAVE" },
          x = 12, y = 2, spacing = 2, onMove = function() end }) }
        states[1] = holder
        send("moved", -20, -20); send("moved", -2, -20)
        send("pressed", 110, (2 + 3 * 2) * 8 + 2, 1)
        if not (holder.list.index == 4 and taps[#taps] == "a") then return false, "GEAR not chosen" end
        send("pressed", 110, 40, 2)
        return taps[#taps] == "b"
      end)
    else
      guard(g, "YES/NO, message box, right = B", function()
        local Stack = require("src.ui.game3.stack")
        local Choice = require("src.ui.game3.choice")
        local Message = require("src.ui.game3.message")
        Stack.clear(); Choice.reset()
        hooks, taps = bootMod(g)
        Renderer:setUISize(240, 160)
        local game = { generation = 3, phase = "field", input = {} }
        local RomText = require("src.core.game3.rom_text")
        for key, value in pairs({ gText_Yes = "YES", gText_No = "NO" }) do
          RomText.overrides[key] = RomText.overrides[key] or { { t = "text", s = value } }
        end
        Choice.yesNo(function() end)
        ptr(hooks, game, "moved", 236, 2); ptr(hooks, game, "moved", 200, 90); ptr(hooks, game, "moved", 2, 2)
        ptr(hooks, game, "pressed", 40, 130)
        if #taps ~= 0 then return false, "blind click answered YES/NO" end
        -- find the NO row by scanning the box (each family draws it a little differently)
        local hit
        for y = Choice.top * 8, Choice.top * 8 + 48, 2 do
          Choice.cursor = 1
          for i = #taps, 1, -1 do taps[i] = nil end
          ptr(hooks, game, "pressed", Choice.left * 8 + 10, y)
          if Choice.cursor == 2 and taps[1] == "a" then hit = y break end
        end
        if not hit then return false, "NO not chosen" end
        ptr(hooks, game, "pressed", 100, 40, 2)
        if taps[#taps] ~= "b" then return false, "right is not B" end
        Choice.reset()
        Message.open = true
        local n = #taps
        ptr(hooks, game, "pressed", 100, 50)
        if #taps ~= n then return false, "click above the text box acted" end
        ptr(hooks, game, "pressed", 100, 130)
        Message.open = false
        return taps[#taps] == "a"
      end)
    end
  end
  GameVersion.set("red")

  -- ---- report --------------------------------------------------------------
  local names = {}
  local seen = {}
  for _, g in ipairs(GAMES) do for _, r in ipairs(results[g]) do
    if not seen[r.name] then seen[r.name] = true; names[#names + 1] = r.name end
  end end
  local fail = 0
  local out = { "# Mouse & Touch Support: release check", "", "Mod version " .. tostring(version) .. ", engine " .. ENGINE:match("[^/\\]+$"), "",
    "| game | " .. table.concat(names, " | ") .. " |", "|---|" .. ("---|"):rep(#names) }
  for _, g in ipairs(GAMES) do
    local row = { g }
    for _, n in ipairs(names) do
      local cell = "-"
      for _, r in ipairs(results[g]) do if r.name == n then
        cell = r.status .. ((r.note and r.note ~= "") and (" (" .. r.note .. ")") or "")
        if r.status == "FAIL" then fail = fail + 1 end
      end end
      row[#row + 1] = cell
    end
    out[#out + 1] = "| " .. table.concat(row, " | ") .. " |"
  end
  out[#out + 1] = ""
  for _, n in ipairs(notes) do
    if n:find("^FAIL") then fail = fail + 1 end
    out[#out + 1] = "- " .. n
  end
  out[#out + 1] = ""
  out[#out + 1] = fail == 0 and "**Automatic checks: ALL PASS**" or ("**Automatic checks: " .. fail .. " FAILED**")
  local text = table.concat(out, "\n")
  print(text)
  local f = io.open(MODDIR .. "/tests/release_report.md", "wb")
  if f then f:write(text, "\n"); f:close() end
  love.event.quit(fail == 0 and 0 or 1)
end
function love.errorhandler(msg) print("ERROR: " .. tostring(msg) .. "\n" .. debug.traceback()); return nil end
