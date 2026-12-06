-- Gen 3, more of Emerald: Pokeblocks, the roulette, the Frontier Pass and the
-- Battle Dome. Several of these keep what a cursor move changes (highlights,
-- graphs) to themselves, so the pointer walks there with the screen's own
-- keys: handed straight to it, one frame per press.
return function(kit)
  local try, call, row, rows, key = kit.try, kit.call, kit.row, kit.rows, kit.key

  local function updown(delta) return delta < 0 and "up" or "down" end
  local function wheel(_, delta) return updown(delta) end

  local function input(button, held)
    return {
      wasPressed = function(_, b) return not held and b == button end,
      isDown = function(_, b) return held and b == button or false end,
    }
  end
  local function frame(mod, button, held)
    call(mod.handleInput, input(button, held))
    call(mod.update, 1 / 60)
  end

  -- ---- the POKEBLOCK CASE --------------------------------------------------
  local function point(mod, st, to)
    local saved = mod.saved
    if saved.row == to then return end
    saved.row = to
    if st.phase ~= "list" then return end -- SWITCH draws its line there
    -- leaving a SWITCH that changes nothing redraws the highlight and the
    -- flavours for the row now chosen
    st.swapping, st.toSwap, st.phase = false, math.huge, "swap"
    frame(mod, "b")
  end
  local function slide(mod, st, delta)
    local saved = mod.saved
    local old = saved.scroll
    local button = delta > 0 and "down" or "up"
    for _ = 1, st.maxShowed or 1 do
      if saved.scroll ~= old then return true end
      frame(mod, button)
    end
    return saved.scroll ~= old
  end
  kit.screen("rse_pokeblock_case", {
    regions = function(ctx)
      local mod = ctx.mod
      local st = mod._st
      if not (st and mod.saved) or (st.fadeDir or 0) ~= 0 then return {} end
      local phase = st.phase
      if phase == "toss_yesno" then return kit.sceneYesNo(st.yesNo) end
      if phase == "toss" or phase == "tossed" then return end
      local out = { page = "blocks/" .. tostring(phase) }
      if phase == "actions" then
        local table_ = (st.opts and st.opts.actions) or mod.ACTIONS
        local list = table_ and (table_[st.caseId] or mod.ACTIONS[0]) or {}
        local w = mod.WIN and mod.WIN[#list == 3 and "ACTIONS_TALL" or "ACTIONS"]
        if kit.family() == "rs" then w = { 8, #list == 3 and 5 or 7, 5 } end
        if not w then return out end
        return rows(out, w[1] * 8, w[2] * 8 + (kit.family() == "rs" and 0 or 1), w[3] * 8, 16, #list, 0,
          function(i) st.actionCursor = i - 1 end)
      end
      if phase ~= "list" and phase ~= "swap" then return out end
      local saved, shown = mod.saved, st.maxShowed or 0
      local function arrow(y, delta)
        row(out, 164, y, 24, 8, nil, { press = false, hover = false,
          activate = function() slide(mod, st, delta) end })
      end
      if saved.scroll > 0 then arrow(0, -1) end
      if saved.scroll + shown < (st.itemsNo or 0) then arrow(147, 1) end
      return rows(out, 120, 9, 112, 16, math.min(shown, (st.itemsNo or 0) - saved.scroll), 0,
        function(i) point(mod, st, i - 1) end)
    end,
    tap = kit.textBox,
    scroll = function(ctx, delta)
      local st = ctx.mod._st
      if st.phase == "list" or st.phase == "swap" then return slide(ctx.mod, st, delta) end
      return st.phase == "actions" and updown(delta) or false
    end,
  })

  -- ---- who gets the POKEBLOCK: the party's balls down the right ------------
  local function choose(mod, st, to)
    for _ = 1, 8 do
      if st.sel == to or st.state ~= "input" then return end
      frame(mod, to > st.sel and "down" or "up", true)
      for _ = 1, 120 do -- the next one slides in
        if st.state ~= "loading" then break end
        frame(mod)
      end
    end
  end
  kit.screen("rse_use_pokeblock", {
    regions = function(ctx)
      local mod = ctx.mod
      local st = mod._st
      if not st then return {} end
      local s = st.state
      if s == "confirm" then return kit.sceneYesNo(st.yesNo) end
      if s == "wont_eat" or s == "results_wait" or s == "results_text" then return end
      local out = { page = "blockuse" }
      if s ~= "input" then return out end
      for i = 0, (st.numSelections or 1) - 2 do
        row(out, 214, i * 20, 26, 18, function() choose(mod, st, i) end)
      end
      row(out, 204, 119, 36, 20, function() choose(mod, st, st.numSelections - 1) end)
      return out
    end,
    tap = kit.anywhere,
    scroll = function(ctx, delta)
      local st = ctx.mod._st
      if st.state ~= "input" then return false end
      local n = st.numSelections or 1
      choose(ctx.mod, st, (st.sel + delta) % n)
      return true
    end,
  })
  kit.screen("rse_pokeblock_feed", { tap = kit.anywhere })

  -- ---- the roulette ---------------------------------------------------------
  local Roulette = try("src.ui.game3.rse.roulette")
  local function betTask(screen)
    local fn = screen and screen.fn and screen.fn.taskHandleBetGridInput
    local tasks = screen and screen.m and screen.m.tasks
    if not (fn and tasks and tasks.t) then return end
    for i, t in pairs(tasks.t) do
      if t.isActive and t.func == fn then return i, t.data end
    end
  end
  -- the table is five wide: row 0 holds the column heads, column 0 the row heads
  local function bet(screen, data, line, col)
    local function press(button) call(screen.frame, screen, { new = { [button] = true } }) end
    local function rowsFirst()
      for _ = 1, 4 do
        local at = math.floor(data[4] / 5)
        if at ~= line then press(line > at and "down" or "up") end
      end
    end
    if line > 0 then rowsFirst() end
    for _ = 1, 5 do
      local at = data[4] % 5
      if at ~= col then press(col > at and "right" or "left") end
    end
    if line == 0 then rowsFirst() end
  end
  kit.screen("rse_roulette", {
    regions = function()
      local screen = Roulette and call(Roulette.active)
      if not screen then return {} end
      local box = screen.yesNo
      if box and kit.family() == "rs" then -- no tile position of its own
        return rows({ page = "yesno" }, 168, 72, 40, 16, 2, 0, function(i) box.cursor = i - 1 end)
      end
      if box then return kit.sceneYesNo(box) end
      local _, data = betTask(screen)
      if not data then return end -- the ball rolls, a message waits
      local out = { page = "bet" }
      for line = 0, 3 do
        for col = 0, 4 do
          if line > 0 or col > 0 then
            row(out, 112 + col * 24, 56 + line * 24, 24, 24,
              function() bet(screen, data, line, col) end)
          end
        end
      end
      return out
    end,
    tap = kit.anywhere,
    scroll = wheel,
  })
  kit.screen("rse_roulette_entry", {
    regions = function()
      local entry = Roulette and Roulette.Entry and Roulette.Entry._entry
      if not entry then return {} end
      if entry.yesNo then return kit.sceneYesNo(entry.yesNo) end
    end,
    tap = kit.textBox,
  })

  -- ---- the Frontier Pass: its hand follows the mouse ------------------------
  local Pass = try("src.ui.game3.rse.frontier_pass")
  local function point(mod, st, px, py)
    local x = math.max(7, math.min(232, px + 5))
    local y = math.max(2, math.min(136, py - 5))
    if st.cursorX == x and st.cursorY == y then return end
    -- one step short, then the screen's own step: it lights what is under
    st.cursorX, st.cursorY = x - 2, y
    frame(mod, "right", true)
  end
  kit.screen("rse_frontier_pass", {
    regions = function(ctx)
      local mod = ctx.mod
      local st = mod._st
      if not st then return {} end
      local out = { page = "pass/" .. tostring(st.phase) }
      if st.phase ~= "input" or not (Pass and Pass.areaAt) then return out end
      for py = 0, 152, 8 do
        for px = 0, 232, 8 do
          local area = call(Pass.areaAt, px + 4, py + 4) or 0
          -- only the map, the card, the record and CANCEL open
          local opens = area > 0 and area <= 4
          row(out, px, py, 8, 8, function() point(mod, st, px + 4, py + 4) end,
            { press = (not opens) and false or nil })
        end
      end
      return out
    end,
    scroll = wheel,
  })

  -- ---- the Battle Dome's tournament -----------------------------------------
  local Dome = try("src.ui.game3.rse.dome_tourney")
  local Sheets = try("src.ui.game3.rse.pokeblock_gfx")
  local function balls()
    local ok, coords = pcall(function() return Sheets.of("rse/frontier_f2"):manifest().dome.pokeballCoords end)
    return ok and coords or {}
  end
  kit.screen("rse_dome_tourney", {
    regions = function(ctx)
      local mod = ctx.mod
      local st = mod._st
      if not st or st.phase == "wait" then return end
      local out = { page = "dome/" .. tostring(st.screen) .. "/" .. tostring(st.cardMode) }
      if st.phase ~= "input" or st.slide then return out end
      if st.screen == "tree" then
        for i, c in ipairs(balls()) do
          row(out, c[1] - 6, c[2] - 6, 12, 12, function() st.cursor = i - 1 end)
        end
        row(out, 200, 2, 40, 20, function() st.cursor = (Dome and Dome.CLOSE_BUTTON) or 31 end)
        return out
      end
      local shown = st.arrows or {}
      if st.cardMode ~= "next" then
        if shown.up then key(out, 104, 0, 32, 12, "up") end
        if shown.down then key(out, 104, 148, 32, 12, "down") end
        if shown.left then key(out, 0, 64, 16, 32, "left") end
        if shown.right then key(out, 224, 64, 16, 32, "right") end
      end
      out.advance = true -- anywhere else puts the card away
      return out
    end,
    tap = kit.anywhere,
    scroll = wheel,
  })
end
