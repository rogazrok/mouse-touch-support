-- Gen 1 screen geometry for mouse.lua. Every rect is in the classic 160x144
-- pixel space the screen draws in; the offset returned with it is the shift
-- Game:draw applies to classic states over a widescreen battle.
-- Engine fields are read defensively: a screen whose shape changed in a new
-- engine build just falls back to the plain A/B mouse buttons.
return function(gameClass)
  local function try(name)
    local ok, value = pcall(require, name)
    return ok and type(value) == "table" and value or nil
  end
  local Menu = try("src.ui.Menu")
  local ChoiceBox = try("src.ui.ChoiceBox")
  local ListMenu = try("src.ui.ListMenu")
  local MoveSelectMenu = try("src.ui.MoveSelectMenu")
  local BattleState = try("src.battle.BattleState")
  local WIDTH = 160

  local function isA(obj, class)
    if not class or type(obj) ~= "table" then return false end
    local mt, depth = getmetatable(obj), 0
    while type(mt) == "table" and depth < 8 do
      if mt == class or mt.__index == class then return true end
      mt, depth = getmetatable(mt), depth + 1
    end
    return false
  end

  local function classicOffset(game, state)
    if state.isWideBattleLayout and state:isWideBattleLayout() then return 0 end
    local wide = gameClass.wideBattleInStack and gameClass.wideBattleInStack(game.stack)
    if not wide then return 0 end
    local w = game.renderer and game.renderer.uiSize and game.renderer:uiSize()
    return math.floor(((w or WIDTH) - WIDTH) / 2)
  end

  local function row(out, x, y, w, h, select, hover)
    out[#out + 1] = { x = x, y = y, w = w, h = h, select = select, hover = hover }
  end

  -- src/ui/Menu.lua: rows count up from the bottom interior row unless
  -- itemY pins them from the top (Menu:draw rowY)
  local function menu(state)
    if state.frozen or type(state.items) ~= "table" then return end
    local step = state.rowStep or 2
    local n = #state.items
    local visible = state.maxVisible and math.min(state.maxVisible, n) or n
    local scroll = state.scroll or 0
    local out = {}
    for r = 1, visible do
      local index = scroll + r
      if state.items[index] then
        local ty
        if state.itemY then ty = state.ty + state.itemY + (r - 1) * step
        else ty = state.ty + state.th - 2 - (visible - r) * step end
        row(out, (state.tx + 1) * 8, ty * 8 - (step - 1) * 4, (state.tw - 2) * 8, step * 8,
          function()
            state.index = index
            if state.clampScroll then state:clampScroll() end
          end)
      end
    end
    return out
  end

  -- src/ui/ChoiceBox.lua: YES on firstItem, NO two tiles below
  local function choice(state)
    if state.pending ~= nil or not (state.tx and state.ty and state.tw) then return end
    local first = state.firstItem or 1
    local out = {}
    for i = 1, 2 do
      row(out, (state.tx + 1) * 8, (state.ty + first + (i - 1) * 2) * 8 - 4,
        (state.tw - 2) * 8, 16, function() state.index = i end)
    end
    return out
  end

  -- src/ui/ListMenu.lua: the bag-style item box (4 printed rows, the 4th a
  -- look-ahead) or the full-screen list (rows from y = 24, 16 px apart)
  local function list(state)
    if state.script or type(state.items) ~= "table" or #state.items == 0 then return end
    -- the PC's "WITHDREW / STORED ..." line (src/ui/PlayerPC.lua pcList): A or
    -- B dismisses it, the rows behind it wait; a click on the text is A
    if state.pcCompletion then return { advance = true } end
    -- Useful Bag draws this list itself over the whole window (its own rows,
    -- fonts and scale), so the engine's row positions do not apply: a click
    -- would pick the wrong row. Known screen, no rows: keys, the wheel and
    -- right = B still work. See COMPATIBILITY.md.
    if state.__usefulBagKind then return {} end
    local scroll = state.scroll or 0
    local out = {}
    for r = 1, state.rows or 0 do
      local index = scroll + r
      if not state.items[index] then break end
      local select = function() state.index = index end
      if state.itemBox then
        row(out, 40, 32 + (r - 1) * 16 - 4, 112, 16, select, r <= (state.cursorRows or state.rows))
      else
        row(out, 8, 8 + r * 16 - 4, 144, 16, select)
      end
    end
    return out
  end

  -- src/ui/MoveSelectMenu.lua (learn / relearn): names at (6, 7 + i)
  local function moveSelect(state)
    if not state.ready or not (state.mon and state.mon.moves) then return end
    local out = {}
    for i = 1, #state.mon.moves do
      row(out, 40, (7 + i) * 8, 120, 8, function() state.index = i end)
    end
    return out
  end

  -- src/battle/BattleState.lua drawClassic: command menu, move list, Mimic
  -- src/battle/WideBattle.lua: 304 px wide, the bottom 40 rows docked to
  -- the window's bottom edge (an anchor toCanvas already resolves). Commands
  -- 2x2 at x 168/232, moves and Mimic 2x2 at x 8/112, rows 16 px from 112.
  local function wideBattle(state)
    local out = {}
    local function grid(count, xs, ws, set)
      for n = 1, count do
        local col, r = (n - 1) % 2, math.floor((n - 1) / 2)
        row(out, xs[col + 1], 108 + r * 16, ws[col + 1], 16, function() set(n) end)
      end
    end
    if state.phase == "menu" and not state.demo then
      if state.safari then
        grid(4, { 8, 160 }, { 152, 144 }, function(n) state.menuIndex = n end)
      else
        grid(4, { 168, 232 }, { 64, 72 }, function(n) state.menuIndex = n end)
      end
      return out
    elseif state.phase == "moveSelect" and state.player and state.player.curMoves then
      grid(#state.player.curMoves, { 8, 112 }, { 104, 112 }, function(n) state.moveIndex = n end)
      return out
    elseif state.phase == "mimicSelect" and state.mimicMoves then
      grid(#state.mimicMoves, { 8, 112 }, { 104, 112 }, function(n) state.mimicIndex = n end)
      return out
    end
  end

  local function battle(state)
    if state.wideLayout and state:wideLayout() then return wideBattle(state) end
    local out = {}
    if state.phase == "menu" and not state.demo then
      local x0, x1, x2 = 72, 120, 160
      if state.safari then x0, x1 = 8, 104 end
      for n = 1, 4 do
        local col, r = (n - 1) % 2, math.floor((n - 1) / 2)
        local x = col == 0 and x0 or x1
        local w = (col == 0 and x1 or x2) - x
        row(out, x, 108 + r * 16, w, 16, function() state.menuIndex = n end)
      end
      return out
    elseif state.phase == "moveSelect" and state.player and state.player.curMoves then
      for i = 1, #state.player.curMoves do
        row(out, 40, 96 + i * 8, 120, 8, function() state.moveIndex = i end)
      end
      return out
    elseif state.phase == "mimicSelect" and state.mimicMoves then
      for i = 1, #state.mimicMoves do
        row(out, 8, (7 + i) * 8, 120, 8, function() state.mimicIndex = i end)
      end
      return out
    end
  end

  -- src/ui/PartyMenu.lua: slot i fills tile rows 2(i-1)..2i-1; the submenu
  -- (STATS / SWITCH / field moves) sits bottom-right, rows 16 px apart
  -- ending on tile row 16. A field party list (not a battle or item
  -- picker) lets a slot be dragged onto another: the game's own SWITCH.
  local function party(state)
    if state.heal or state.swapAnim or state.chosenHollow then return {} end
    local game = state.game
    local list = state.party or (game and game.save and game.save.party) or {}
    local out = {}
    if state.submenu then
      local items = state.subItems or {}
      local y0 = (18 - #items * 2) * 8
      for i = 1, #items do
        row(out, 72, y0 + (i - 1) * 16 - 4, 88, 16, function() state.subIndex = i end)
      end
      return out
    end
    local canDrag = not state.battle and not state.onSwitch and not state.pickOnly
      and not state.softboiledFrom and not state.swapFrom and #list > 1
    for i = 1, math.min(#list, 6) do
      row(out, 0, (i - 1) * 16, 160, 16, function()
        state.index = i
        if game then game.partyMenuSavedIndex = i end
        state.blink = 0
      end)
      if canDrag then
        local r = out[#out]
        r.dragKey = i
        r.dragStart = function() state.swapFrom = i end
        r.dragCancel = function()
          state.swapFrom = nil
          state.index = i
          if game then game.partyMenuSavedIndex = i end
        end
      end
    end
    return out
  end

  -- src/ui/QuantityBox.lua: one box at tile row 9; click = OK, wheel = +/-
  local function quantity(state)
    local tw = state.unitPrice and 13 or 5
    local tx = state.unitPrice and 7 or 15
    local out = {}
    row(out, tx * 8, 72, tw * 8, 24, nil)
    return out
  end

  -- src/ui/OptionRows.lua: four 4-tile boxes, then BACK on y = 136 when the
  -- screen has a fixed bottom row. Click = A, which cycles a setting.
  local function optionRows(rows, scroll, set, bottomRow)
    local out = {}
    for slot = 1, 4 do
      local i = scroll + slot
      if not rows[i] then break end
      row(out, 0, (slot - 1) * 32, 160, 32, function() set(i) end)
    end
    if bottomRow then
      row(out, 0, 132, 160, 12, function() set(bottomRow) end)
    end
    return out
  end

  local function options(state)
    local rows = state.view or state.rows or {}
    return optionRows(rows, state.scroll or 0, function(i) state.index = i end, #rows + 1)
  end

  -- src/mods/ManagerState.lua (START > MODS). Every page is one-tile rows:
  -- list / permissions / errors from tile row 3 (scroll = first index),
  -- a mod's detail page from tile row 11 (4 rows), the apply page from
  -- tile row 12; the per-mod options page reuses OptionRows. Overlays are
  -- centred boxes whose YES/NO rows follow the wrapped message.
  local function wrapCount(text, width)
    local n = 0
    for paragraph in tostring(text or ""):gmatch("[^\n]+") do
      local line = ""
      for word in paragraph:gmatch("%S+") do
        while #word > width do
          if line ~= "" then n = n + 1; line = "" end
          n = n + 1
          word = word:sub(width + 1)
        end
        if word ~= "" then
          local candidate = line == "" and word or line .. " " .. word
          if #candidate > width and line ~= "" then n = n + 1; line = word
          else line = candidate end
        end
      end
      if line ~= "" then n = n + 1 end
    end
    if n == 0 then n = 1 end
    return n
  end

  local function manager(state)
    local out = {}
    local overlay = state.overlay
    if overlay then
      local n = 0
      for _, raw in ipairs(overlay.lines or {}) do n = n + wrapCount(raw, 14) end
      local th = math.max(6, n + (overlay.kind == "confirm" and 5 or 3))
      local ty = math.max(1, math.floor((18 - th) / 2))
      if overlay.kind == "confirm" then
        local yesY = ty + n + 1
        row(out, 24, yesY * 8, 112, 8, function() overlay.index = 1 end)
        row(out, 24, (yesY + 1) * 8, 112, 8, function() overlay.index = 2 end)
      else
        row(out, 16, ty * 8, 128, th * 8, nil)
      end
      return out
    end
    if state.screen == "options" then
      return optionRows(state.optionRows or {}, state.scroll or 0,
        function(i) state.cursor = i end, nil)
    end
    if not state.rowsForScreen then return end
    local ok, rows = pcall(state.rowsForScreen, state)
    if not ok or type(rows) ~= "table" then return end
    local function set(i) return function() state.cursor = i end end
    if state.screen == "detail" then
      -- ManagerState:drawDetail's window
      local first = math.max(1, math.min(state.scroll or 1, #rows - 4 + 1))
      if (state.cursor or 0) >= 1 and state.cursor < first then first = state.cursor end
      for i = first, math.min(#rows, first + 3) do
        row(out, 24, (11 + i - first) * 8, 128, 8, set(i))
      end
    elseif state.screen == "apply" then
      for i = 1, #rows do row(out, 24, (12 + i - 1) * 8, 128, 8, set(i)) end
    else
      local first = state.scroll or 1
      for i = first, math.min(#rows, first + 10) do
        if not rows[i].header then
          row(out, 8, (3 + i - first) * 8, 144, 8, set(i))
        end
      end
    end
    return out
  end

  -- src/ui/NamingScreen.lua: 9 columns, 16 px apart, from y = 40
  local function naming(state)
    if (state.whiteout or 0) > 0 or not state.grid then return {} end
    local ok, grid = pcall(state.grid, state)
    if not ok or type(grid) ~= "table" then return end
    local out = {}
    for r, cells in ipairs(grid) do
      local y = 24 + r * 16 - 4
      if #cells == 1 then
        row(out, 8, y, 144, 16, function() state.row, state.col = r, 1 end)
      else
        for c = 1, #cells do
          row(out, c * 16 - 8, y, 16, 16, function() state.row, state.col = r, c end)
        end
      end
    end
    return out
  end

  -- src/ui/PokedexMenu.lua: number line above each name, 16 px per entry
  local function pokedex(state)
    if type(state.items) ~= "table" or #state.items == 0 then return end
    local out = {}
    local scroll = state.scroll or 0
    for r = 1, math.min(7, #state.items) do
      local index = scroll + r
      if not state.items[index] then break end
      row(out, 0, 24 + (r - 1) * 16 - 8, 120, 16, function() state.index = index end)
    end
    return out
  end

  -- src/ui/PrizeCounter.lua: three prizes and NO THANKS, 16 px apart
  local function prizes(state)
    local out = {}
    for i = 1, 4 do
      row(out, 8, 32 + (i - 1) * 16 - 4, 136, 16, function() state.index = i end)
    end
    return out
  end

  -- src/ui/TownMap.lua: on the real Kanto map (mode "grid") the 16x16
  -- cursor frame for cell (x, y) is drawn at markerXY - (4, 3) =
  -- (x*8 + 12, y*8 + 5), so the cell's centre is (x*8 + 20, y*8 + 13); the
  -- plain list fallback boxes cell (x, y) at (x*8, y*8), centre +4.
  -- Free-cursor cells are 6x6 around that centre: the 1 px gutters between
  -- them hit nothing, so a pointer resting on a border never flips the
  -- frame back and forth between two cells.
  -- With Modern Field Moves' FREE cursor every cell is a target; otherwise
  -- each listed place (the FLY list, the viewer's list) is one.
  local function townMap(state)
    if state.nestSpecies then return end
    local cx, cy = 4, 4
    if state.mode == "grid" then cx, cy = 20, 13 end
    -- The frame blinks natively (visible while blink < 25 of 50). Restarting
    -- the cycle on every mouse move keeps it lit under the hand; it resumes
    -- the original blink about half a second after the mouse stops.
    local function wake() state.blink = 0 end
    local out = { onMove = wake }
    -- Modern Field Moves' FREE cursor (map_cursor.lua) lives in
    -- state.freeCursor, sits at locs[0] and names the place under it in
    -- state.hoverLocation. Use its setter when it has one; otherwise place
    -- it the same way its own resolve() does: only an engine anchor on that
    -- exact cell names a place, never the nearest town.
    local function setCell(x, y)
      if state.setFreeCursor then return state:setFreeCursor(x, y) end
      local cur = state.freeCursor
      cur.x, cur.y = math.max(0, math.min(15, x)), math.max(0, math.min(15, y))
      state.hoverLocation = nil
      for _, loc in ipairs(state.allLocs or state.locs or {}) do
        if type(loc) == "table" and loc ~= cur and loc.x == cur.x and loc.y == cur.y then
          state.hoverLocation = loc
          break
        end
      end
      cur.name = state.hoverLocation and state.hoverLocation.name or ""
      cur.index = state.hoverLocation and state.hoverLocation.index or -1
    end
    if type(state.freeCursor) == "table" then
      for y = 0, 15 do
        for x = 0, 15 do
          row(out, x * 8 + cx - 3, y * 8 + cy - 3, 6, 6, function() setCell(x, y) end)
          out[#out].onMove = wake
        end
      end
      return out
    end
    if type(state.locs) ~= "table" then return end
    for i, loc in ipairs(state.locs) do
      if type(loc) == "table" and type(loc.x) == "number" and type(loc.y) == "number" then
        row(out, loc.x * 8 + cx - 6, loc.y * 8 + cy - 6, 12, 12, function() state.sel = i end)
        out[#out].onMove = wake
      end
    end
    return out
  end

  -- src/ui/MoveLearnMenu.lua: the four moves to forget, names at (6, 7 + i)
  local function moveLearn(state)
    if not (state.selecting and state.mon and state.mon.moves) then return end
    local out = {}
    for i = 1, #state.mon.moves do
      row(out, 40, (7 + i) * 8, 112, 8, function() state.index = i end)
    end
    return out
  end

  -- src/ui/SlotMachine.lua: x3 / x2 / x1 from tile row 12, "one more go?"
  -- YES / NO on rows 13 and 15; stopping the wheels stays a click anywhere
  local function slots(state)
    local out = {}
    if state.stage == "bet" then
      for i = 0, 2 do
        row(out, 112, (12 + i * 2) * 8 - 4, 48, 16, function()
          state.betIndex = i
          state.bet = 3 - i
        end)
      end
      return out
    elseif state.stage == "onemore" then
      for i = 1, 2 do
        row(out, 112, (11 + i * 2) * 8 - 4, 48, 16, function() state.yesno = i end)
      end
      return out
    end
  end

  -- src/ui/SummaryMenu.lua: two pages and nothing to point at. A and B both
  -- turn the page and then close the card (WaitForTextScrollButtonPress), so
  -- the left button is A anywhere (adapter.tap) and the wheel turns pages
  -- without closing it
  local function summary() return { advance = true } end

  -- src/ui/PaletteScreen.lua: the back arrow top left, a 12-row list or a
  -- 5 x 4 grid of swatches, CANCEL on the bottom line
  local function palettes(state)
    local ok, items = pcall(state.items, state)
    if not ok or type(items) ~= "table" then return end
    local function set(i) return function() state.index = i end end
    local out = {}
    row(out, 0, 0, 12, 10, set(0))
    local scroll = state.scroll or 0
    local okG, grid = pcall(state.isGrid, state)
    if okG and grid then
      for slot = 1, 20 do
        if scroll + slot > #items then break end
        local col, r = (slot - 1) % 5, math.floor((slot - 1) / 5)
        row(out, 2 + col * 32, 14 + r * 24, 28, 20, set(scroll + slot))
      end
    else
      for slot = 1, 12 do
        if scroll + slot > #items then break end
        row(out, 8, 16 + (slot - 1) * 8, 144, 8, set(scroll + slot))
      end
    end
    row(out, 0, 136, 40, 8, set(#items + 1))
    return out
  end

  -- ---- LINK ------------------------------------------------------------
  -- src/link/LinkState.lua, the cable club: HOST / JOIN, the address, the
  -- mode and level rules, and the trade's two party lists
  local function linkState(state)
    local trade = state.stage == "trade" and state.trade or nil
    local out = {}
    out.page = table.concat({ tostring(state.stage), tostring(trade and trade.stage),
      tostring(state.pickChoice ~= nil),
      tostring(trade and state.willText and state.willText.done and state.confirmed == nil) }, ":")
    local function line(y, press)
      out[#out + 1] = { x = 0, y = y - 4, w = 160, h = 16, press = press, hover = false }
    end
    local stage = state.stage
    if stage == "menu" or stage == "modeSelect" then
      for i = 1, 2 do row(out, 16, 44 + (i - 1) * 20, 128, 16, function() state.index = i end) end
    elseif stage == "battleOptions" then
      out[#out + 1] = { x = 16, y = 52, w = 128, h = 16, press = "up", hover = false }
      line(128, "a")
    elseif stage == "addrEntry" and state.addr then
      -- a click picks the character, the wheel (or the line below) acts
      for i = 1, state.addr.length or 15 do
        out[#out + 1] = { x = i * 8, y = 60, w = 8, h = 24, press = false,
          select = function() state.addr.pos = i end }
      end
      out[#out + 1] = { x = 8, y = 124, w = 88, h = 16, press = "a", hover = false }
      out[#out + 1] = { x = 96, y = 124, w = 56, h = 16, press = "b", hover = false }
    elseif stage == "notice" then
      line(128, "a")
    elseif trade then
      if trade.stage == "confirming" then
        local text = state.willText
        if text and not text.done then
          if text.arrow then out[#out + 1] = { x = 0, y = 96, w = 160, h = 48, hover = false } end
        elseif text and state.confirmed == nil then
          for i = 1, 2 do
            row(out, 88, 44 + i * 16, 64, 16, function() state.confirmChoice = i end)
          end
        end
      elseif trade.stage == "picking" then
        if state.pickChoice then
          for i = 1, 2 do
            row(out, (i - 1) * 80, 124, 80, 16, function() state.pickChoice = i end)
          end
        else
          local party = (state.game and state.game.save and state.game.save.party) or {}
          for i = 1, #party do
            row(out, 8, i * 8, 144, 8, function() state.side, state.index = "mine", i end)
          end
          for i = 1, #(trade.theirParty or {}) do
            row(out, 8, 64 + i * 8, 144, 8, function() state.side, state.theirIndex = "theirs", i end)
          end
          row(out, 8, 128, 80, 8, function() state.side = "cancel" end)
        end
      end
    end
    return out
  end

  -- src/ui/union/prep/*: the online rooms' battle and trade preparation, one
  -- renderer layout for both generations. The model keeps the cursor
  local BattlePrep = try("src.ui.union.prep.Gen1BattlePrep")
  local TradePrep = try("src.ui.union.prep.Gen1TradePrep")
  local function prep(state)
    local source, renderer = state.model, BattlePrep
    if not source then source, renderer = state.ctl, TradePrep end
    if not (source and renderer) then return end
    local ok, L, page = pcall(function()
      local pg = source:page()
      return renderer.layout(pg, source), pg
    end)
    if not ok then return end
    local out = {}
    out.page = tostring(page.step) .. ":" .. tostring(page.title) .. ":" .. #(L.items or {})
    for r = 1, L.visible or 0 do
      local i = (L.scroll or 0) + r
      row(out, 8, (L.infoH + r) * 8, 144, 8, function() source.cursor = i end)
    end
    -- the text window: A closes a reading page or turns to the next one
    if page.pager or (state.ctl and L.more) or (L.menuH or 0) == 0 then
      out[#out + 1] = { x = 0, y = 0, w = 160, h = L.infoH * 8, hover = false }
    end
    return out
  end
  local function prepScroll(state, delta)
    local source = state.model or state.ctl
    local ok, page = pcall(source.page, source)
    if not ok then return false end
    -- the trade window scrolls its text with left / right
    if state.ctl and #(page.items or {}) <= 4 then return delta < 0 and "left" or "right" end
    return delta < 0 and "up" or "down"
  end

  local PREPS = {}
  for _, name in ipairs({ "Gen1BattlePrep", "Gen1TradePrep", "Gen2BattlePrep", "Gen2TradePrep" }) do
    PREPS[#PREPS + 1] = try("src.ui.union.prep." .. name)
  end
  local LinkState = try("src.link.LinkState")

  local PaletteScreen = try("src.ui.PaletteScreen")
  local SummaryMenu = try("src.ui.SummaryMenu")
  local MoveLearnMenu = try("src.ui.MoveLearnMenu")
  local SlotMachine = try("src.ui.SlotMachine")
  local PartyMenu = try("src.ui.PartyMenu")
  local QuantityBox = try("src.ui.QuantityBox")
  local OptionsMenu = try("src.ui.OptionsMenu")
  local ManagerState = try("src.mods.ManagerState")
  local NamingScreen = try("src.ui.NamingScreen")
  local PokedexMenu = try("src.ui.PokedexMenu")
  local PrizeCounter = try("src.ui.PrizeCounter")
  local TownMap = try("src.ui.TownMap")

  -- specific screens first, the generic Menu / ListMenu last, so a screen
  -- built on top of one of them still gets its own geometry
  local adapters = {
    { ChoiceBox, choice }, { MoveSelectMenu, moveSelect },
    { MoveLearnMenu, moveLearn }, { SlotMachine, slots }, { SummaryMenu, summary },
    { PaletteScreen, palettes }, { LinkState, linkState },
    { PartyMenu, party }, { QuantityBox, quantity }, { OptionsMenu, options },
    { ManagerState, manager }, { NamingScreen, naming },
    { PokedexMenu, pokedex }, { PrizeCounter, prizes }, { BattleState, battle },
    { TownMap, townMap },
    { ListMenu, list }, { Menu, menu },
  }

  -- Scroll a list's view by delta rows without the native up/down path;
  -- the cursor is only clamped back into the visible window (both screens
  -- re-clamp scroll to the cursor every frame, so it must stay inside).
  local function scrollView(state, delta, window)
    local n = type(state.items) == "table" and #state.items or 0
    if not window or n <= window then return false end
    local old = state.scroll or 0
    local new = math.max(0, math.min(n - window, old + delta))
    if new == old then return false end
    state.scroll = new
    if state.index < new + 1 then state.index = new + 1 end
    if state.index > new + window then state.index = new + window end
    return true
  end

  -- ---- the left button away from rows ----------------------------------
  local TextBox = try("src.render.TextBox")
  local Zoom = try("src.render.Zoom")
  local Tilt = try("src.render.Tilt")
  local CUTSCENES = {}
  for _, name in ipairs({ "TitleState", "IntroMovie", "YellowIntro", "OakSpeech",
    "EvolutionState", "TradeAnim", "Credits", "HallOfFame", "Diploma",
    "DexEntryMenu", "TrainerCard", "LeaguePC", "PicBox",
    "QuarantineReport", "SurfHiScore", "SurfingMinigame", "ArenaState" }) do
    CUTSCENES[#CUTSCENES + 1] = try("src.ui." .. name)
  end
  -- known screens that, away from their rows, are a picture to click past
  local ANYWHERE = { SlotMachine, TownMap, ManagerState }
  -- two windows that only wait for A: the level-up stats, which
  -- BattleState exposes, and the title's CONTINUE info, a class private to
  -- src/ui/TitleState.lua and so recognised by its fields
  if BattleState and BattleState.StatBox then ANYWHERE[#ANYWHERE + 1] = BattleState.StatBox end
  local function continueInfo(state)
    local mt = getmetatable(state)
    return state.titleUiBox ~= nil and state.save ~= nil
      and type(mt) == "table" and mt.HOLD_FRAMES ~= nil
  end

  local function isAny(state, classes)
    for _, class in pairs(classes) do
      if isA(state, class) then return true end
    end
    return false
  end

  -- Is canvas point (px, py) on one of the `reach` cells in front of the
  -- player? The canvas is the world pass, `s` canvas units per world pixel,
  -- vw x vh units in size. With the TILT camera the ground is warped by
  -- Tilt.groundPoint (undone here) while sprites stand upright at their
  -- projected feet. Shared with Gen 2.
  local function cellHit(px, py, s, camX, camY, cells, vw, vh)
    local gx, gy, tilted = px, py, false
    if Tilt and Tilt.active and Tilt.active() and (Tilt.angle or 0) > 0 then
      tilted = true
      local a, d = Tilt.angle, Tilt.FOCAL * vh
      local rise = py - vh * 0.5
      local w = rise * d / (d * math.cos(a) + rise * math.sin(a))
      local scale = d / (d - w * math.sin(a))
      gx, gy = vw * 0.5 + (px - vw * 0.5) / scale, vh * 0.5 + w
    end
    local wx, wy = gx / s + camX, gy / s + camY
    for _, c in ipairs(cells) do
      local left, top = c[1], c[2]
      -- sprites stand a few pixels above their cell
      local above = tilted and 0 or 8
      if wx >= left and wx < left + 16 and wy >= top - above and wy < top + 16 then return true end
      if tilted then
        local sx, sy = Tilt.groundPoint((left + 8 - camX) * s, (top + 12 - camY) * s, vw, vh)
        if math.abs(px - sx) <= 8 * s and py >= sy - 20 * s and py <= sy + 4 * s then return true end
      end
    end
    return false
  end

  -- the cell the player faces (and the one behind a shop counter), as the
  -- world pass blits it: Renderer:endFrame's world offset and zoom
  local function facingHit(game, state, x, y)
    local renderer, p, cam = game.renderer, state.player, state.camera
    if not (renderer and renderer.frameRects and p and cam and p.px and Zoom) then return false end
    -- a 3D render pipeline projects the world its own way, which cannot be
    -- known from here: any click on the world is A there
    if renderer.worldOverride then return true end
    local ok, hit = pcall(function()
      local R = renderer:frameRects()
      local sp = Zoom.scale(R.Sp)
      local vw, vh
      if renderer.worldCanvas then
        vw, vh = renderer.worldCanvas:getWidth(), renderer.worldCanvas:getHeight()
      else
        vw, vh = renderer:worldViewSize()
      end
      local ox = (R.vx + math.floor((R.pw - vw * sp) / 2)) / R.dpiX
      local oy = (R.vy + math.floor((R.ph - vh * sp) / 2) - (R.lift or 0)) / R.dpiY
      local fx, fy = p:facingCell()
      local dx, dy = fx - p.cellX, fy - p.cellY
      local reach = (state.map and state.map.isCounterCell and state.map:isCounterCell(fx, fy)) and 2 or 1
      local cells = {}
      for n = 1, reach do cells[n] = { p.px + dx * n * 16, p.py + dy * n * 16 } end
      -- in canvas pixels: one world pixel is one canvas pixel
      return cellHit((x - ox) * R.dpiX / sp, (y - oy) * R.dpiY / sp, 1,
        cam.x, cam.y, cells, vw, vh)
    end)
    return ok and hit
  end

  for _, screen in ipairs(PREPS) do adapters[#adapters + 1] = { screen, prep } end

  local adapter = { manager = manager, cellHit = cellHit, prep = prep, preps = PREPS,
    prepScroll = prepScroll }

  -- the plain widgets other mods build their menus from (mod.ui.Menu,
  -- ListMenu, QuantityBox), which Gen 2 sessions show too
  function adapter.widget(state)
    if isA(state, QuantityBox) then return quantity(state) end
    if isA(state, ListMenu) then return list(state) end
    if isA(state, Menu) then return menu(state) end
  end

  -- The town map's square cursor stands still, as it does in Gen 2: the
  -- blink cycle is restarted before every logic step. The AREA view's
  -- blinking nests are left alone, and so is everything with the mod off.
  function adapter.install(mod)
    mod.hooks:wrap("input.step", function(next, game, dt)
      local state = game and game.stack and game.stack:top()
      if state and isA(state, TownMap) and not state.nestSpecies
          and mod.options:get("mouse_control") ~= "off"
          and mod.options:get("touch_menus") ~= "off" then
        state.blink = 0
      end
      return next(game, dt)
    end)
  end

  function adapter.tap(game, state, x, y)
    if not state then return false end
    if state.isOverworld then return facingHit(game, state, x, y) end
    if isAny(state, CUTSCENES) or isAny(state, ANYWHERE) or continueInfo(state) then
      return true
    end
    if isA(state, SummaryMenu) then return not state.closing end
    local toCanvas = adapter.pointer
    local cx, cy
    if toCanvas then cx, cy = toCanvas(game, x, y) end
    if not cx then return false end
    cx = cx - classicOffset(game, state)
    if TextBox and isA(state, TextBox) then
      local bx, by = (state.boxTx or 0) * 8, (state.boxTy or 12) * 8
      return cx >= bx and cy >= by and cx < bx + (state.boxTw or 20) * 8
        and cy < by + (state.boxTh or 6) * 8
    end
    -- a message inside a screen the adapter knows: its box at the bottom
    for _, entry in ipairs(adapters) do
      if isA(state, entry[1]) then
        local wide = state.isWideBattleLayout and state:isWideBattleLayout()
        return cy >= 96 and cy < 144 and cx >= 0 and cx < (wide and 304 or WIDTH)
      end
    end
    return false
  end
  local function scrollField(state, field, delta, window, total)
    local n = total or 0
    if n <= window then return false end
    local old = state.scroll or 0
    local new = math.max(0, math.min(n - window, old + delta))
    if new == old then return false end
    state.scroll = new
    local i = state[field] or 1
    if i <= n then
      if i < new + 1 then state[field] = new + 1 end
      if i > new + window then state[field] = new + window end
    end
    return true
  end

  function adapter.scroll(state, delta)
    for _, screen in ipairs(PREPS) do
      if isA(state, screen) then return prepScroll(state, delta) end
    end
    if isA(state, LinkState) then
      if state.stage == "addrEntry" or state.stage == "battleOptions" then
        return delta < 0 and "up" or "down"
      end
      return false
    end
    if isA(state, PaletteScreen) then
      local ok, items = pcall(state.items, state)
      if not ok then return false end
      local okG, grid = pcall(state.isGrid, state)
      if not (okG and grid) then return scrollField(state, "index", delta, 12, #items) end
      -- the grid moves one row of five at a time
      local old = state.scroll or 0
      local new = math.max(0, math.min(math.max(0, math.ceil(#items / 5) - 4) * 5, old + delta * 5))
      if new == old then return false end
      state.scroll = new
      state.index = math.max(new + 1, math.min(new + 20, state.index or 1))
      return true
    elseif isA(state, SummaryMenu) then
      -- down = page 2, up = page 1; the wheel never closes the card
      if not state.closing then state.page = delta > 0 and 2 or 1 end
      return false
    elseif isA(state, PokedexMenu) then
      return scrollView(state, delta, 7)
    elseif isA(state, QuantityBox) then
      return delta < 0 and "up" or "down"
    elseif isA(state, OptionsMenu) then
      local rows = state.view or state.rows or {}
      return scrollField(state, "index", delta, 4, #rows)
    elseif isA(state, ManagerState) and state.screen == "options" and not state.overlay then
      return scrollField(state, "cursor", delta, 4, #(state.optionRows or {}))
    elseif isA(state, ListMenu) then
      if state.script then return false end
      return scrollView(state, delta, state.cursorRows or state.rows)
    elseif isA(state, Menu) then
      return scrollView(state, delta, state.maxVisible)
    end
    return false
  end
  function adapter.regions(game, state)
    for _, entry in ipairs(adapters) do
      if isA(state, entry[1]) then
        local regions = entry[2](state)
        if regions then return regions, classicOffset(game, state) end
        return
      end
    end
  end
  return adapter
end
