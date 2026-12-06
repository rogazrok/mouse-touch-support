-- Gen 3: what every game shows all the time -- messages, YES/NO and list
-- choices, the START menu, battle, the party, the naming keyboard.
return function(kit)
  local try, call, row, rows = kit.try, kit.call, kit.row, kit.rows

  local Window = try("src.ui.game3.window")
  local Choice = try("src.ui.game3.choice")

  local function optionHeight()
    return (Window and call(Window.optionHeight)) or 15
  end

  -- ---- choices (src/ui/game3/choice.lua), drawn exactly as there --------
  local function choiceRows()
    if not (Choice and Choice.active and Choice.options) then return end
    local out = {}
    local options, kind = Choice.options, Choice.kind
    local cols = Choice.cols or 1
    local function add(i, x, y, w, h)
      row(out, x, y, w, h, function() Choice.cursor = i end)
    end
    if Choice.style == "battle" and kind == "yesno" then
      local Chrome = try("src.ui.game3.battle_chrome")
      local layout = (Chrome and call(Chrome.layout)) or "frlg"
      local g = Choice.battleYesNoGeometry(layout, Choice.left, Choice.top)
      for i = 1, #options do
        add(i, g.frame.left * 8, g.rowY(i), (g.frame.width + 1) * 8, 16)
      end
      return out
    end
    local rs = call(Choice.fieldLayout) == "rs"
    local L, T = Choice.left or 0, Choice.top or 5
    if kind == "yesno" then
      for i = 1, 2 do
        if rs then
          add(i, (L + 1) * 8, (T + 1) * 8 + (i - 1) * 16, 40, 16)
        else
          add(i, L * 8, T * 8 + 2 + (i - 1) * 14, (call(Choice.yesNoWidth) or 6) * 8, 14)
        end
      end
      return out
    end
    if rs then
      local g = Choice.rsMultiGeometry(options, Choice.left or 20, T, cols)
      for i = 1, #options do add(i, g.cells[i].x, g.cells[i].y, g.barWidth, 16) end
      return out
    end
    local n, pitch = #options, optionHeight()
    local function need(lab) return math.floor(#tostring(lab or "") * 0.7) + 2 end
    if cols <= 1 then
      local tw = 8
      for _, lab in ipairs(options) do tw = math.max(tw, math.min(18, math.max(6, need(lab)))) end
      local tx = Choice.left or (30 - tw - 2)
      if kind == "multi" and Choice.maxRight and tx + tw > Choice.maxRight then
        tx = Choice.maxRight - tw
      end
      for i = 1, n do add(i, tx * 8, T * 8 + (i - 1) * pitch, tw * 8, pitch) end
      return out
    end
    local lines = math.ceil(n / cols)
    local widths, total = {}, 0
    for c = 1, cols do
      local w = 4
      for r = 1, lines do
        local i = (r - 1) * cols + c
        if i <= n then w = math.max(w, need(options[i])) end
      end
      widths[c], total = w, total + w
    end
    local tx = Choice.left or 2
    if Choice.maxRight and tx + total > Choice.maxRight then tx = Choice.maxRight - total end
    tx = math.max(0, tx)
    for i = 1, n do
      local c, r = (i - 1) % cols + 1, math.floor((i - 1) / cols)
      local left = tx
      for prev = 1, c - 1 do left = left + widths[prev] end
      add(i, left * 8, T * 8 + r * pitch, widths[c] * 8, pitch)
    end
    return out
  end
  kit.choiceRows = choiceRows

  kit.screen("@choice", choiceRows)
  -- the dialogue box turns pages; a signpost uses the same place
  kit.screen("@message", { tap = kit.textBox })
  -- a script holding a picture or a window up until a button
  kit.screen("@anywhere", { tap = kit.anywhere })

  -- ---- START menu (src/ui/game3/start_menu.lua) --------------------------
  local function startRows(ctx)
    local menu = ctx.mod
    local out = {}
    if menu._confirmExit then
      out.page = "confirm"
      -- still printing the question: a click on the box hurries it along
      if call(menu.promptTyping) then out.advance = true return out end
      local rs = menu._data and menu._data.drawCursor
      for i = 1, 2 do
        row(out, 168, (rs and 72 or 74) + (i - 1) * 16, rs and 40 or 48, 16,
          function() menu._confirmCursor = i end)
      end
      return out
    end
    local d = menu._data
    local tpl = menu.contentTemplate()
    local shown = math.min(#menu.ENTRIES, (d and d.maxVisible) or menu.MAX_VISIBLE or 8)
    local scroll = menu._scrollOffset or 0
    local pitch = (d and d.rowPitch) or optionHeight()
    local y = tpl.top * 8 + ((d and d.rowPitch) and d.textY or 0)
    return rows(out, tpl.left * 8, y, tpl.width * 8, pitch, shown, scroll,
      function(i) menu.cursor = i end)
  end
  kit.screen("start", {
    regions = startRows,
    tap = kit.textBox,
    scroll = function(ctx, delta)
      local menu = ctx.mod
      if menu._confirmExit then return false end
      local window = (menu._data and menu._data.maxVisible) or menu.MAX_VISIBLE or 8
      return kit.scrollList(menu, "cursor", "_scrollOffset", delta, window, #menu.ENTRIES)
    end,
  })

  -- ---- naming keyboard (src/ui/game3/naming.lua) -------------------------
  local Naming = try("src.ui.game3.naming")
  -- FireRed / LeafGreen keep their board private (sKeyboardChars and its
  -- column positions); the other games read it into state.pages
  local function line(text)
    local out = {}
    for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
      out[#out + 1] = ch == "_" and " " or ch
    end
    return out
  end
  local function page(id, colX, a, b, c, d)
    return { id = id, colX = colX, rows = { line(a), line(b), line(c), line(d) } }
  end
  local LETTERS = { 0, 12, 24, 56, 68, 80, 92, 123 }
  local FRLG_PAGES = {
    page("UPPER", LETTERS, "ABCDEF_.", "GHIJKL_,", "MNOPQRS", "TUVWXYZ"),
    page("LOWER", LETTERS, "abcdef_.", "ghijkl_,", "mnopqrs", "tuvwxyz"),
    page("OTHERS", { 0, 22, 44, 66, 88, 110 }, "01234", "56789", "!?♂♀/-", "…“”‘'"),
  }
  function kit.namingPages(st) return st.pages or FRLG_PAGES end
  local function namingRows()
    local st = Naming and Naming._state
    if not st then return end
    local out = {}
    if st.pcPages then out.advance = true return out end
    local L = st.layout or Naming.L
    local page = kit.namingPages(st)[st.page]
    if not page then return out end
    for r, line in ipairs(page.rows) do
      for c = 1, #line do
        -- the cursor frame is 16 wide, but letters can sit 12 apart
        local x = page.colX[c] or 0
        local w = math.min(16, (page.colX[c + 1] or x + 16) - x)
        row(out, L.cursorBaseX + x + (16 - w) / 2, L.cursorBaseY + (r - 1) * 16, w, 16,
          function() st.row, st.col = r, c end)
      end
    end
    -- PAGE, BACK, OK: the column past the letters
    local spots = {
      { L.pageFrameX or 184, L.pageFrameY or 72, 1 },
      { L.backX or 184, L.backY or 104, 2 },
      { L.okX or 184, L.okY or 128, 4 },
    }
    for b, s in ipairs(spots) do
      row(out, s[1], s[2], 40, 24, function()
        st.btn, st.row = b, s[3]
        st.col = #(page.rows[s[3]] or {}) + 1
      end)
    end
    return out
  end
  kit.screen("@naming", { regions = namingRows, tap = kit.textBox })

  -- ---- battle (src/core/game3/battle) ------------------------------------
  local Ui = try("src.core.game3.battle.ui")
  local Battle = try("src.core.game3.battle")
  local BattleChrome = try("src.ui.game3.battle_chrome")
  local AnimCoords = try("src.core.game3.battle.anim_coords")
  local Moves = try("src.core.game3.battle.moves")

  local function activeBattler()
    local st = Ui._st
    if not st then return end
    local id = Ui._active or 0
    if not st.double or id == 0 then return st.player end
    return st.battlers and st.battlers[id]
  end

  local function remember(field, i)
    local st = Ui._st
    if st and st.double and type(Ui[field]) == "table" then Ui[field][Ui._active or 0] = i end
  end

  local ACTIONS = {
    frlg = { x = 128, y = 120, w = 56 }, emerald = { x = 128, y = 120, w = 56 },
    rs = { x = 144, y = 120, w = 46 },
  }

  -- a double battle's target is picked by clicking the Pokémon itself
  local function targetRows(out)
    local t, st = Ui._target, Ui._st
    local coords = AnimCoords and AnimCoords.DOUBLES
    if not (t and st and coords) then return out end
    local mon = t.battler == 0 and st.player or (st.battlers and st.battlers[t.battler])
    local move = mon and mon.mon and mon.mon.moves and mon.mon.moves[t.slot]
    local def = move and Moves and call(Moves.get, move)
    local selfToo = def and math.floor((tonumber(def.target) or 0) / 2) % 2 == 1
    for id = 0, 3 do
      local gone = st.absent and st.absent[id]
      if coords[id] and not gone and (id % 2 == 1 or id ~= t.battler or selfToo) then
        row(out, coords[id].x - 24, coords[id].y - 24, 48, 48, function() t.cursor = id end)
      end
    end
    return out
  end

  local function battleRows()
    if Choice and Choice.active then return choiceRows() end
    if not Ui then return end
    local StatGrowth = try("src.ui.game3.stat_growth")
    if StatGrowth and call(StatGrowth.isOpen) then return end
    local mode = Ui._mode
    local out = { page = tostring(mode) }
    if (mode == "menu" or mode == "moves" or mode == "target")
        and ((Ui._st and Ui._st.oldManTutorial) or Ui._wally) then
      return out -- a tutorial plays itself
    end
    local layout = (BattleChrome and call(BattleChrome.layout)) or "frlg"
    if mode == "menu" then
      local g = ACTIONS[layout] or ACTIONS.frlg
      for i = 1, 4 do
        local c, r = (i - 1) % 2, math.floor((i - 1) / 2)
        row(out, g.x + c * g.w, g.y + r * 16, g.w, 16, function()
          Ui._menuIndex = i
          remember("_actionCursor", i)
        end)
      end
      return out
    elseif mode == "moves" then
      local b = activeBattler()
      local moves = b and b.mon and b.mon.moves or {}
      local x, w = 8, layout == "rs" and 80 or 72
      for i = 1, 4 do
        if moves[i] and moves[i] ~= 0 and moves[i] ~= "" then
          local c, r = (i - 1) % 2, math.floor((i - 1) / 2)
          row(out, x + c * w, 120 + r * 16, w, 16, function()
            if Ui._swap then Ui._swap.cursor = i - 1 return end
            Ui._moveIndex = i
            remember("_moveCursor", i)
          end)
        end
      end
      return out
    elseif mode == "target" then
      return targetRows(out)
    end
  end

  kit.screen("@battle", {
    regions = battleRows,
    tap = function(ctx, cx, cy)
      if Battle and Battle._phase == "pokedex_reg" then return true end
      local StatGrowth = try("src.ui.game3.stat_growth")
      if StatGrowth and call(StatGrowth.isOpen) and cx >= 144 then return true end
      return kit.textBox(ctx, cx, cy)
    end,
  })

  -- ---- party (src/ui/game3/party_menu.lua) -------------------------------
  -- slot windows in tiles: left, top, width, height
  local SINGLE = { { 1, 3, 10, 7 }, { 12, 1, 18, 3 }, { 12, 4, 18, 3 }, { 12, 7, 18, 3 },
    { 12, 10, 18, 3 }, { 12, 13, 18, 3 } }
  local DOUBLE = { { 1, 1, 10, 7 }, { 1, 8, 10, 7 }, { 12, 1, 18, 3 }, { 12, 5, 18, 3 },
    { 12, 9, 18, 3 }, { 12, 13, 18, 3 } }

  local function partyRows(ctx)
    local p = ctx.mod
    local Summary = try("src.ui.game3.summary_menu")
    local mode = p.mode
    if mode == "summary" or (Summary and call(Summary.isOpen)) then
      local s = kit.screens.summary
      if not (s and s.regions and Summary) then return end
      return s.regions({ game = ctx.game, token = ctx.token, mod = Summary })
    end
    local out = { page = "party/" .. tostring(mode) }
    local rs = kit.family() == "rs"
    if mode == "message" or mode == "oak" or mode == "stat_growth" or p._hpAnim then return end
    if mode == "yesno" then
      local x, w = rs and 192 or 168, rs and 40 or 48
      return rows(out, x, 72, w, 16, 2, 0, function(i) p._yesNoCursor = i end)
    end
    if mode == "forget" then
      local n = #(p._forgetMoves or {})
      local top = 19 - math.max(4, n * 2)
      return rows(out, 144, top * 8, 88, 16, n, 0, function(i) p._forgetCursor = i end)
    end
    if mode == "action" or mode == "item_action" then
      local item = mode == "item_action"
      local n = #((item and p.ITEM_ACTIONS or p.ACTIONS) or {})
      local x, w = 152, 80
      if item then
        local mail = p._submenuKind == "MAIL"
        if rs then
          local width = mail and 9 or 6
          x, w = (31 - (width + 1)) * 8, (width - 1) * 8
        else
          local emerald = kit.family() == "emerald"
          local left = mail and (emerald and 21 or 19) or 22
          x, w = left * 8, (mail and (emerald and 8 or 10) or 7) * 8
        end
      end
      return rows(out, x, (19 - n * 2) * 8, w, 16, n, 0, function(i)
        if item then p.itemActionCursor = i else p.actionCursor = i end
      end)
    end
    local list = p._party or {}
    local double = p._layout == "double"
    local canDrag = mode == "list" and not p._battle and #list > 1
    for i = 1, 6 do
      local win = (double and DOUBLE or SINGLE)[i]
      if list[i] then
        local r = row(out, win[1] * 8, win[2] * 8, win[3] * 8, win[4] * 8,
          function() p.cursor = i end)
        if canDrag then
          r.dragKey = i
          -- the game's own SWITCH: hollow source, cursor on the target
          r.dragStart = function() p.switchFrom, p.mode, p.cursor = i, "switch", i end
          r.dragCancel = function() p.switchFrom, p.mode, p.cursor = nil, "list", i end
        end
      end
    end
    if mode == "choose_multi" then
      row(out, 184, 128, 56, 16, function() p.cursor = 7 end)
      row(out, 184, 144, 56, 16, function() p.cursor = 8 end)
    else
      row(out, 184, 134, 56, 24, function() p.cursor = 7 end)
    end
    return out
  end

  kit.screen("party", {
    regions = partyRows,
    tap = function(ctx, cx, cy)
      local p = ctx.mod
      -- the six stat gains sit in a window of their own above the message
      if p.mode == "stat_growth" and cx >= 144 then return true end
      return kit.textBox(ctx, cx, cy)
    end,
  })
end
