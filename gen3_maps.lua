-- Gen 3 maps and the PokéNav. On a map the game's own cursor follows the
-- mouse cell by cell; the game is then told the cursor has arrived, so the
-- names, sounds and fly check are its own.
return function(kit)
  local try, call, row, rows, key = kit.try, kit.call, kit.row, kit.rows, kit.key

  local function updown(delta) return delta < 0 and "up" or "down" end

  -- ---- FireRed / LeafGreen (src/ui/game3/region_map.lua) ------------------
  local function frlg(ctx)
    local map = ctx.mod
    local s = call(map.state)
    if not s then return end
    local out = { page = "map/" .. tostring(s.task) }
    if s.switch and s.switch.highlight and not call(map.inputReady) then
      -- choosing a region: the highlighted one is A, the wheel moves it
      row(out, 80, s.switch.highlight[2], 80, 32, nil)
      return out
    end
    if not call(map.inputReady) then return out end
    -- middle button: the dungeon's guide. Modern Field Moves, which gives A
    -- (the left click) to FLY, moves the guide to SELECT
    if call(map.canGuideCursor) then
      local RomText = try("src.core.game3.rom_text")
      local moved = RomText and RomText.overrides and RomText.overrides.mfm_SELECT_GUIDE
      out.buttons = { [3] = moved and "select" or "a" }
    end
    local function at(x, y, left, top, w, h, press)
      row(out, left, top, w, h, function()
        if map.cursorX == x and map.cursorY == y then return end
        map.cursorX, map.cursorY = x, y
        -- a finished step of zero length: the next frame reads the new spot
        local c = s.cursor
        c.handler, c.moveCounter, c.horizontalMove, c.verticalMove, c.snapId = "move", 0, 0, 0, 0
      end, { press = press })
    end
    if call(map.hasSwitchButton) then at(21, 11, 192, 112, 48, 16) end
    at(21, 13, 192, 136, 48, 16) -- CANCEL
    for y = 0, 14 do
      for x = 0, 21 do at(x, y, 32 + x * 8, 32 + y * 8, 8, 8) end
    end
    return out
  end
  kit.screen("region_map", {
    regions = frlg,
    -- a town's preview picture is read past
    tap = function(ctx)
      local s = call(ctx.mod.state)
      return s and not call(ctx.mod.inputReady) and s.preview and true or false
    end,
    scroll = function(ctx, delta)
      local s = call(ctx.mod.state)
      return s and s.switch and updown(delta) or false
    end,
  })

  -- ---- Hoenn map (rse/region_map.lua): the wall map and FLY ---------------
  -- cells of 8 pixels; x 1..28, y 2..16
  local function grid(out, press, put)
    for y = 2, 16 do
      for x = 1, 28 do
        row(out, x * 8, y * 8, 8, 8, function() put(x, y) end, { press = press })
      end
    end
    return out
  end

  -- reading input, or about to finish the zero-length step a pointer move
  -- left behind: a second event in the same frame still finds the cells
  local function settled(obj, reading, moving)
    return obj.inputFn == reading
      or (obj.inputFn == moving and obj.dx == 0 and obj.dy == 0 and (obj.moveCounter or 0) == 0)
  end

  kit.screen("rse_region_map", {
    regions = function(ctx)
      local s = ctx.mod._s
      if not s then return end
      local fly = s.mode == "fly"
      local ready = s.state == (fly and 12 or 4) and settled(s, "full", "move")
      if not ready then return {} end
      local press -- FLY: A on the spot
      if not fly then press = false end -- the wall map: A would close it
      return grid({ page = "hmap" }, press, function(x, y)
        if s.cursorX == x and s.cursorY == y then return end
        s.cursorX, s.cursorY = x, y
        s.cursorSx, s.cursorSy = 8 * x + 4, 8 * y + 4
        s.inputFn, s.moveCounter, s.dx, s.dy = "move", 0, 0, 0
      end)
    end,
  })

  -- ---- PokéNav (rse/pokenav) ---------------------------------------------
  local function shell(ctx) return ctx.mod._s end

  local function mainMenu(s, screen, out)
    local Menu = try("src.ui.game3.rse.pokenav.main_menu")
    local items = Menu and Menu.ITEMS and Menu.ITEMS[screen.menuType]
    -- the menu is busy changing pages: it takes no input meanwhile
    if not items or call(s.busy, s, s.loopTask) then return out end
    local pos = 0
    for i = 1, 6 do
      local icon = screen.icons[i]
      if icon then
        local at = pos
        if not icon.invisible and items[at + 1] then
          row(out, 116, (icon.y or 0) - 10, 124, 20, function()
            if screen.cursorPos == at then return end
            screen.cursorPos, screen.currMenuItem = at, items[at + 1]
            -- the highlight and the description move at once. Not through the
            -- menu's loopTask: while that waits out its slide the next row
            -- would be chosen unseen, and the A of a click would be lost
            call(screen.cursorMovedAnimations, screen)
            call(screen.printDescription, screen)
          end)
        end
        pos = pos + 1
      end
    end
    return out
  end

  local function navMap(screen, out)
    -- the left button is SELECT, the game ignores it and Modern Field Moves
    -- asks to FLY there; the middle button is A, the closer look
    if not screen.zoomDisabled then out.buttons = { [3] = "a" } end
    key(out, 0, 144, 44, 16, "a") -- the "A ZOOM" caption
    local s = screen.rm
    if screen.zoomed then
      key(out, 40, 56, 32, 32, "select") -- the cursor stands still: on it
      return out
    end
    if not settled(screen, "full", "full_move") or screen.zoomDisabled then return out end
    return grid(out, "select", function(x, y)
      if s.cursorX == x and s.cursorY == y then return end
      s.cursorX, s.cursorY = x, y
      screen.cursorSx, screen.cursorSy = 8 * x + 4, 8 * y + 4
      screen:moveTo(x, y)
      screen.inputFn, screen.moveCounter, screen.dx, screen.dy = "full_move", 0, 0, 0
    end)
  end

  -- CONDITION: its lists of Pokemon, its graph's MARK menu; RIBBONS: the list
  -- and the shelf of ribbons
  local function monList(s, screen, out)
    local list = screen.list
    if call(s.busy, s, s.loopTask) then return out end
    local shown = math.max(0, math.min(8, #list.entries - list.top))
    return rows(out, 104, 8, 128, 16, shown, 0, function(i) list.sel = i - 1 end)
  end
  local function condition(screen, out)
    local marks = screen.marksMenu
    if screen.handler == "markings" and marks then
      -- four marks, OK, CANCEL
      return rows(out, 184, 40, 48, 16, 6, 0, function(i) marks.cursorPos = i - 1 end)
    end
    -- among search results A marks the one shown: a click on its picture
    if screen.searchMode and screen.handler == "input" then key(out, 0, 32, 80, 96, "a") end
    -- the party: a ball each beside the graph, then CANCEL below them. The
    -- graph slides one Pokemon at a time, so a ball is walked to with up /
    -- down; CANCEL is B
    local list = screen.list
    if not screen.searchMode and screen.handler == "input" and list and list.listCount then
      for i = 0, list.listCount - 2 do
        row(out, 218, i * 20, 16, 16, nil, { press = false, hover = false, walk = function()
          if screen.handler ~= "input" or list.currIndex == i then return nil end
          return i > list.currIndex and "down" or "up"
        end })
      end
      key(out, 206, 120, 32, 16, "b")
    end
    return out
  end
  local function ribbons(screen, out)
    local function shelf(pos, press)
      row(out, 88 + (pos % 9) * 16, 32 + math.floor(pos / 9) * 16, 16, 16, function()
        if screen.handler == "input" then screen.selectedPos = pos end
      end, { press = press })
    end
    local press -- on the shelf: A takes the ribbon down
    if screen.handler == "expanded" then press = "b" end -- and puts it back
    for i = 1, #(screen.normalIds or {}) do shelf(i - 1, press) end
    for i = 1, #(screen.giftIds or {}) do shelf((screen.GIFT_RIBBON_START_POS or 27) + i - 1, press) end
    return out
  end

  kit.screen("rse_pokenav", {
    regions = function(ctx)
      local s = shell(ctx)
      if not s or s.phase ~= "menu" or call(s.busy, s, s.screenTask) then return {} end
      local screen = s.screen
      if not screen then return {} end
      local out = { page = "nav/" .. tostring(s.menuId) .. "/" .. tostring(screen.handler) }
      if screen.icons and screen.cursorPos then return mainMenu(s, screen, out) end
      if screen.rm then return navMap(screen, out) end
      -- MATCH CALL's CALL / CHECK / CANCEL, which opens beside the list
      if screen.handler == "options" and screen.options then
        return rows(out, 8, 72, 80, 16, #screen.options, 0, function(i) screen.optionCursor = i - 1 end)
      end
      if screen.handler == "list" and screen.entries then
        -- MATCH CALL: eight names beside the portrait
        local shown = math.max(0, math.min(8, #screen.entries - (screen.top or 0)))
        return rows(out, 104, 8, 128, 16, shown, 0, function(i) screen.sel = i - 1 end)
      end
      if screen.handler == "call" then return end
      if screen.normalIds then return ribbons(screen, out) end
      if screen.graph and screen.list then return condition(screen, out) end
      if screen.list and screen.list.entries then return monList(s, screen, out) end
      return out
    end,
    tap = function(ctx)
      local s = shell(ctx)
      return s and s.screen and s.screen.handler == "call" or false
    end,
    scroll = function(ctx, delta)
      local s = shell(ctx)
      local screen = s and s.screen
      -- the CONDITION graph reads up / down as held keys, W / S's job
      if screen and screen.graph and screen.list and screen.handler == "input" then
        return { key = updown(delta), hold = 2 }
      end
      return updown(delta)
    end,
  })
end
