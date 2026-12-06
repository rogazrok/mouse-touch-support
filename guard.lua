-- Safety net for engine updates. The mod leans on engine internals (menu
-- classes, the Gen 3 screen stack, the renderer's frame rects). When an
-- update changes one of them the mod must not take the game down or fail
-- silently: it switches itself off, lets the game run as if it were not
-- installed, and tells the player what happened and where to report it.
--
--   * on load it probes the engine surfaces this generation needs;
--   * every hook it registers goes through a guard: an error falls through
--     to the game, and many errors in a row switch the mod off;
--   * once off, a banner is drawn over the finished frame for a while.
return function(mod, generation)
  local g = {}
  local unpack = unpack or table.unpack
  local FAILURE_LIMIT = 30      -- errors, all hooks together, before giving up
  local BANNER_FRAMES = 1200    -- about 20 s of full banner, then a thin strip
  local failures, frames = 0, 0
  local manifest = mod.manifest or {}
  local site = manifest.github and ("github.com/" .. manifest.github)
    or "the mod's GitHub page (link in the launcher)"

  local function log(fmt, ...)
    local logger = mod.log
    if logger and logger.error then pcall(logger.error, logger, fmt, ...) end
  end

  -- things to let go of when the mod switches itself off (held keys)
  local cleanups = {}
  function g.trip(reason)
    if g.broken then return end
    g.broken = tostring(reason)
    for _, fn in ipairs(cleanups) do pcall(fn) end
    log("Mouse & Touch Support switched itself off: %s", g.broken)
  end

  -- engine surfaces each generation's adapter cannot work without
  local NEED = {
    [1] = { "src.core.Game", "src.ui.Menu", "src.ui.ChoiceBox", "src.render.Renderer" },
    [2] = { "src.core.Game2", "src.ui.gen2.Chrome", "src.ui.ChoiceBox", "src.render.Renderer" },
    [3] = { "src.ui.game3.stack", "src.ui.game3.choice", "src.ui.game3.message",
      "src.render.Renderer", "src.core.game3.battle" },
  }
  function g.probe()
    for _, name in ipairs(NEED[generation] or {}) do
      local ok, m = pcall(require, name)
      if not (ok and type(m) == "table") then
        g.trip("engine module " .. name .. " is gone or changed")
        return false
      end
    end
    local R = require("src.render.Renderer")
    if type(R.frameRects) ~= "function" then
      g.trip("Renderer.frameRects is gone or changed")
      return false
    end
    return true
  end

  -- the mod object the rest of the files get: same, but every hook is guarded
  function g.proxy()
    local hooks = setmetatable({
      wrap = function(_, name, cb, priority)
        return mod.hooks:wrap(name, function(nxt, ...)
          if g.broken then return nxt(...) end
          local called = false
          local function track(...) called = true return nxt(...) end
          local res = { pcall(cb, track, ...) }
          if res[1] then return unpack(res, 2, #res) end
          failures = failures + 1
          if failures == 1 then log("hook %s failed: %s", tostring(name), tostring(res[2])) end
          if failures >= FAILURE_LIMIT then
            g.trip(("%d errors, last in hook %s: %s"):format(failures, tostring(name), tostring(res[2])))
          end
          -- the game already ran inside us: hand the error back, never run it twice
          if called then error(res[2], 0) end
          return nxt(...)
        end, priority)
      end,
    }, { __index = mod.hooks })
    return setmetatable({ hooks = hooks,
      guardCleanup = function(_, fn) cleanups[#cleanups + 1] = fn end }, { __index = mod })
  end

  local function banner()
    local gfx = love and love.graphics
    if not gfx then return end
    local w, h = gfx.getDimensions()
    gfx.push("all")
    gfx.origin()
    gfx.setScissor()
    if frames < BANNER_FRAMES then
      local pad = math.max(12, math.floor(w / 40))
      local text = "MOUSE & TOUCH SUPPORT HAS STOPPED WORKING\n\n"
        .. "A game update changed something this mod depends on. Mouse input is "
        .. "switched off; the game itself is not affected and plays as normal.\n\n"
        .. "Please wait for a mod update. If none comes, tell the author: " .. site
        .. "\n\n(details: " .. tostring(g.broken) .. ")"
      local font = gfx.getFont()
      local _, lines = font:getWrap(text, w - pad * 4)
      local boxH = #lines * font:getHeight() + pad * 2
      gfx.setColor(0, 0, 0, 0.88)
      gfx.rectangle("fill", pad, pad, w - pad * 2, boxH)
      gfx.setColor(1, 0.85, 0.3, 1)
      gfx.rectangle("line", pad, pad, w - pad * 2, boxH)
      gfx.setColor(1, 1, 1, 1)
      gfx.printf(text, pad * 2, pad * 2, w - pad * 4, "left")
    else
      gfx.setColor(0, 0, 0, 0.7)
      gfx.rectangle("fill", 0, h - 18, w, 18)
      gfx.setColor(1, 0.85, 0.3, 1)
      gfx.print("Mouse & Touch Support is off after a game update - see START > MODS", 6, h - 16)
    end
    gfx.pop()
  end

  -- registered last, so the banner sits above whatever else drew
  function g.installBanner()
    mod.hooks:wrap("render.hud", function(nxt, ...)
      local res = { nxt(...) }
      if g.broken then
        frames = frames + 1
        pcall(banner)
      end
      return unpack(res, 1, #res)
    end)
  end

  return g
end
