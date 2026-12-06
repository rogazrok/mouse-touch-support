-- Gen 3: Pokemon Contests and secret base / room decorating (Emerald).
return function(kit)
  local try, call, row, rows, key = kit.try, kit.call, kit.row, kit.rows, kit.key

  local function updown(delta) return delta < 0 and "up" or "down" end
  local function wheel(_, delta) return updown(delta) end
  local function pressed(button, held)
    return {
      wasPressed = function(_, b) return b == button end,
      isDown = function(_, b) return held and b == button or false end,
    }
  end

  -- ---- who enters: the party menu under a layer of its own ----------------
  kit.screen("rs_contest_party", {
    regions = function(ctx)
      if ctx.mod.phase ~= "select" then return {} end
      local party = try("src.ui.game3.party_menu")
      local spec = party and kit.screens.party
      if not (spec and spec.regions) then return {} end
      return spec.regions({ game = ctx.game, token = ctx.token, mod = party })
    end,
    scroll = wheel,
  })

  -- ---- the contest itself --------------------------------------------------
  local Contest = try("src.ui.game3.rse.contest")
  local function choosing(screen)
    local fn = screen and screen.fn and screen.fn.taskHandleMoveSelectInput
    return fn and screen.m and screen.m.tasks and screen.m.tasks:isActive(fn)
  end
  kit.screen("rse_contest", {
    regions = function()
      local screen = Contest and call(Contest.active)
      if not screen then return {} end
      if screen.yesNo then return kit.sceneYesNo(screen.yesNo) end
      if not choosing(screen) then return end -- the show goes on: click it along
      local c = screen.c
      local mon = c and c.mons[c.playerIndex]
      local out = { page = "moves" }
      if not mon then return out end
      local function press(button)
        local k = { [button] = true }
        call(screen.frame, screen, { new = k, rep = k })
      end
      for i = 0, 3 do
        if (mon.moves[i] or 0) ~= 0 then
          row(out, 0, 88 + i * 16, 80, 16, function()
            for _ = 1, 3 do
              local at = c.contest.playerMoveChoice
              if at == i then return end
              press(i > at and "down" or "up")
            end
          end)
        end
      end
      return out
    end,
    tap = kit.anywhere,
    scroll = wheel,
  })
  kit.screen("rse_contest_results", { tap = kit.anywhere, scroll = wheel })

  -- ---- decorating ----------------------------------------------------------
  local DecorInv = try("src.core.game3.rse.decoration_inventory")
  local Decor = try("src.core.game3.rse.decoration")
  local Rse = try("src.core.game3.rse.init")
  local Window = try("src.ui.game3.window")
  -- the menus rewrite their description as the game's own keys move them
  local function walk(D, field, to)
    for _ = 1, 12 do
      local at = D[field]
      if at == to then return end
      call(D.handleInput, pressed(to > at and "down" or "up"))
    end
  end
  local function items(D)
    local session = D._session or (Rse and call(Rse.session))
    return (DecorInv and call(DecorInv.countInCategory, D.category, session) or 0) + 1
  end
  local function slide(D, delta)
    local total = items(D)
    local new = math.max(0, math.min(total - 8, (D.scroll or 0) + delta))
    if total <= 8 or new == D.scroll then return false end
    D.scroll = new
    return true
  end
  kit.screen("rse_decoration", {
    regions = function(ctx)
      local D = ctx.mod
      local s = D.state
      if s == "wait_press" or s == "printing" then return end
      local out = { page = "decor/" .. tostring(s) }
      local pitch = (Window and call(Window.optionHeight)) or 16
      local rs = kit.family() == "rs" -- its own drawing: no pixel of margin
      if rs then pitch = 16 end
      local top = rs and 8 or 9
      if s == "yesno" then
        if rs then
          return rows(out, 168, 72, 40, 16, 2, 0, function(i) D.yesCursor = i end)
        end
        local t = (Decor and (call(Decor.manifest) or {}).yesNoWindow) or { left = 21, top = 9, width = 5 }
        return rows(out, t.left * 8, t.top * 8 + 1, t.width * 8, pitch, 2, 0,
          function(i) D.yesCursor = i end)
      elseif s == "actions" then
        local w = rs and 72 or (D.WIN.main.width or D.WIN.main.w or 18) * 8
        return rows(out, 8, top, w, pitch, 4, 0, function(i) walk(D, "actionCursor", i - 1) end)
      elseif s == "categories" then
        local n = (Decor and Decor.CATEGORY_COUNT or 8) + 1
        return rows(out, 8, top, 104, 16, n, 0, function(i) walk(D, "catCursor", i - 1) end)
      elseif s == "items" then
        local total = items(D)
        local function arrow(y, delta)
          row(out, 48, y, 24, 8, nil, { press = false, hover = false,
            activate = function() slide(D, delta) end })
        end
        if (D.scroll or 0) > 0 then arrow(2, -1) end
        if (D.scroll or 0) + 8 < total then arrow(146, 1) end
        return rows(out, 8, top + 8, 104, 16, math.min(8, total - (D.scroll or 0)), 0,
          function(i) D.row = i - 1 end)
      elseif s == "registry" then
        return rows(out, 144, top + 8, 88, 16, 8, 0, function(i) D.regRow = i - 1 end)
      elseif s == "registry_actions" then
        return rows(out, 16, top, rs and 80 or 224, pitch, 2, 0, function(i) D.regAction = i - 1 end)
      elseif s == "place" or s == "putaway" then
        -- the piece (or hand) stands at the middle: a click on it is A, a
        -- click beside it steps that way, as the d-pad does
        local function step(x, y, w, h, button)
          row(out, x, y, w, h, nil, { press = false, hover = false,
            activate = function() call(D.handleInput, pressed(button, true)) end })
        end
        key(out, 112, 72, 16, 16, "a")
        step(112, 40, 16, 32, "up")
        step(112, 88, 16, 32, "down")
        step(80, 72, 32, 16, "left")
        step(128, 72, 32, 16, "right")
      end
      return out
    end,
    tap = kit.textBox,
    scroll = function(ctx, delta)
      local D = ctx.mod
      if D.state == "items" then return slide(D, delta) end
      return updown(delta)
    end,
  })
end
