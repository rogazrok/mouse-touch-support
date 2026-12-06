-- Gen 3 (FireRed / LeafGreen / Emerald / Ruby / Sapphire) for mouse.lua.
--
-- Game3 is built unlike Gen 1 / 2: there is no state stack on the game.
-- Menus are module singletons, pushed on src.ui.game3.stack as { id, mod }
-- layers; choices, messages, battle and the field live outside it. This file
-- picks the one that has the input (the order of Hud.update) and hands it out
-- as a "screen" token; the gen3_*.lua files describe each screen's rows.
--
-- Rects are pixels of the 240x160 UI canvas. Engine fields are read
-- defensively; an unknown screen gets nothing from the left button.
return function(files)
  local kit = {}

  function kit.try(name)
    local ok, value = pcall(require, name)
    return ok and type(value) == "table" and value or nil
  end
  local try = kit.try

  function kit.call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
  end

  local GameVersion = try("src.core.GameVersion")
  function kit.family()
    local v = GameVersion and GameVersion.get()
    if v == "emerald" then return "emerald" end
    if v == "ruby" or v == "sapphire" then return "rs" end
    return "frlg"
  end

  -- one clickable rect; extra fields (press, hover, activate, drag*) merge in
  function kit.row(out, x, y, w, h, select, extra)
    local r = { x = x, y = y, w = w, h = h, select = select }
    for k, v in pairs(extra or {}) do r[k] = v end
    out[#out + 1] = r
    return r
  end

  -- a button on screen that is only a key: arrows, tabs, captions
  function kit.key(out, x, y, w, h, press)
    return kit.row(out, x, y, w, h, nil, { press = press, hover = false })
  end

  -- `count` rows one `pitch` apart, the first showing item scroll + 1
  function kit.rows(out, x, y, w, pitch, count, scroll, set)
    for r = 1, count do
      local i = r + (scroll or 0)
      kit.row(out, x, y + (r - 1) * pitch, w, pitch, function() set(i) end)
    end
    return out
  end

  -- scroll a list view by one row, keeping its cursor inside the window
  function kit.scrollList(obj, cursor, scroll, delta, window, total)
    if not (obj and total and window) or total <= window then return false end
    local old = obj[scroll] or 0
    local new = math.max(0, math.min(total - window, old + delta))
    if new == old then return false end
    obj[scroll] = new
    local i = obj[cursor] or 1
    if i < new + 1 then obj[cursor] = new + 1 end
    if i > new + window then obj[cursor] = new + window end
    return true
  end

  -- left-button answers away from rows
  function kit.anywhere() return true end
  function kit.within(x, y, w, h)
    return function(_, cx, cy) return cx >= x and cy >= y and cx < x + w and cy < y + h end
  end
  -- the message box at the bottom of the screen (rows 14..19)
  kit.textBox = kit.within(0, 112, 240, 48)

  -- screens by stack layer id: { regions = fn(ctx), scroll = fn(ctx, delta),
  -- tap = fn(ctx, cx, cy) }. A function instead of a table means regions only.
  local screens = {}
  function kit.screen(id, spec)
    if type(spec) == "function" then spec = { regions = spec } end
    screens[id] = spec
  end
  kit.screens = screens

  for _, build in ipairs(files) do build(kit) end

  -- ---- which screen has the input ---------------------------------------
  local Stack = try("src.ui.game3.stack")
  local Choice = try("src.ui.game3.choice")
  local Message = try("src.ui.game3.message")

  local function loaded(name, method)
    local m = try(name)
    if not m then return nil end
    if method and not kit.call(m[method]) then return nil end
    return m
  end

  local layerTokens = setmetatable({}, { __mode = "k" })
  local fixed = {}
  local function special(id)
    local t = fixed[id]
    if not t then t = { id = "@" .. id }; fixed[id] = t end
    return t
  end

  local function layerToken()
    local layer = Stack and Stack.top()
    if not layer then return nil end
    local t = layerTokens[layer]
    if not t then
      t = { id = layer.id, mod = layer.mod, layer = layer }
      layerTokens[layer] = t
    end
    return t
  end

  local function battleActive()
    local Battle = try("src.core.game3.battle")
    return Battle and kit.call(Battle.isActive) and true or false
  end

  local adapter = {}
  local lastGame -- the wheel is asked about a screen, not about the game

  function adapter.top(game)
    if type(game) ~= "table" or not Stack then return nil end
    lastGame = game
    local Help = loaded("src.ui.game3.help_system", "isOpen")
    if Help then return special("help") end
    if game.phase == "arena" then return special("arena") end
    if loaded("src.ui.game3.naming", "isOpen") then return special("naming") end
    local layer = layerToken()
    if game.phase == "quest_log" then return special("anywhere") end
    if game.phase == "boot" then return layer or special("boot") end
    if layer then
      local mod = layer.mod
      -- a layer that takes no input of its own leaves it to what is under it
      if screens[layer.id] or (type(mod) == "table" and mod.handleInput) then return layer end
    end
    if battleActive() then return special("battle") end
    if Choice and Choice.active then return special("choice") end
    if Message and kit.call(Message.isOpen) then return special("message") end
    local Hud = try("src.ui.game3.hud")
    if Hud and Hud._waitButton then return special("anywhere") end
    return special("field")
  end

  local function spec(token)
    if type(token) ~= "table" or not token.id then return nil end
    return screens[token.id]
  end

  local function context(game, token)
    return { game = game, token = token, mod = token.mod }
  end

  function adapter.regions(game, token)
    local s = spec(token)
    if not (s and s.regions) then return end
    local ok, regions = pcall(s.regions, context(game, token))
    -- a title screen and its menu are one token: tell their phases apart
    if token.id == "@boot" then token.phase = game.boot and game.boot.phase end
    if not ok or type(regions) ~= "table" then return end
    return regions, 0
  end

  function adapter.tap(game, token, x, y)
    local s = spec(token)
    if not (s and s.tap) then return false end
    local cx, cy = adapter.toCanvas(game, x, y)
    if not cx then return false end
    local ok, hit = pcall(s.tap, context(game, token), cx, cy, x, y)
    return (ok and hit) and true or false
  end

  function adapter.scroll(token, delta)
    local s = spec(token)
    if not (s and s.scroll) then return false end
    local ok, result = pcall(s.scroll, context(lastGame, token), delta)
    return ok and result or false
  end

  -- window -> 240x160, the inverse of what the engine draws: Renderer's plane
  -- path, or Display.fit's flat blit when that path is off
  local Renderer = try("src.render.Renderer")
  local Display = try("src.core.game3.display")
  function adapter.toCanvas(_, x, y)
    if Display and Display.planesBroken then
      local ok, sx, ox, oy, _, _, sy = pcall(Display.fit)
      if ok and sx and sx > 0 then return (x - ox) / sx, (y - oy) / (sy or sx) end
      return
    end
    if not (Renderer and Renderer.frameRects) then return end
    local ok, R = pcall(Renderer.frameRects, Renderer)
    if not (ok and R and R.Ux and R.Ux > 0 and R.Uy > 0) then return end
    return (x - R.uox) / R.Ux, (y - R.uoy) / R.Uy
  end

  adapter.kit = kit
  adapter.shoulders = true -- side mouse buttons are L / R
  return adapter
end
