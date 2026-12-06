-- Gen 2 (Gold / Silver / Crystal) screen geometry for mouse.lua.
--
-- Gen 2 does not draw through Gen 1's Renderer: Game2 fits a 160x144 panel
-- into the playfield itself (Chrome.fitScale / fitOrigin), and a battle
-- fits its own panel (BattleState:battlePanelScale) that every screen
-- pushed over it shares (Game2 panelBlit). The window -> panel mapping is
-- taken from the engine: the official render.hud viewport (gameX/gameY and
-- scale of the classic panel, in the pointer's own window units) and the
-- same Chrome helpers Game2 uses for the battle panel.
--
-- Rects are in GB pixels of the 160x144 panel. Engine fields are read
-- defensively; an unknown or changed screen falls back to plain A/B.
return function(game2Class, shared)
  local function try(name)
    local ok, value = pcall(require, name)
    return ok and type(value) == "table" and value or nil
  end
  local Chrome = try("src.ui.gen2.Chrome")
  local ChoiceBox = try("src.ui.ChoiceBox")
  local ScriptMenu = try("src.ui.gen2.ScriptMenu")
  local BattleState = try("src.ui.gen2.BattleState")
  local List = Chrome and Chrome.List
  local PartyMenu2 = try("src.ui.gen2.PartyMenu")

  local function isA(obj, class)
    if not class or type(obj) ~= "table" then return false end
    local mt, depth = getmetatable(obj), 0
    while type(mt) == "table" and depth < 8 do
      if mt == class or mt.__index == class then return true end
      mt, depth = getmetatable(mt), depth + 1
    end
    return false
  end

  local function row(out, x, y, w, h, select, hover)
    out[#out + 1] = { x = x, y = y, w = w, h = h, select = select, hover = hover }
  end

  local PackMenu = try("src.ui.gen2.PackMenu")

  local function call(obj, name, ...)
    local fn = obj and obj[name]
    if type(fn) ~= "function" then return nil end
    local ok, a = pcall(fn, obj, ...)
    if ok then return a end
  end

  local adapter = {}

  -- last render.hud viewport: { width, height, gameX, gameY, scale }
  local viewport
  function adapter.install(mod)
    mod.hooks:wrap("render.hud", function(next, game, vp)
      if type(vp) == "table" then viewport = vp end
      return next(game, vp)
    end)
  end

  -- the battle (or other panel owner) the top screens are drawn into
  local function panelOwner(game)
    local states = game.stack and game.stack.states or {}
    for i = #states, 1, -1 do
      local s = states[i]
      if s and s.battlePanelScale then return s end
      if s and s.drawsWidescreen and s:drawsWidescreen() then return nil end
    end
  end

  local WideBattle = try("src.ui.gen2.WideBattle")

  function adapter.toCanvas(game, x, y)
    local vp = viewport
    if not (vp and vp.scale and vp.scale > 0 and Chrome) then return end
    local scale, ox, oy = vp.scale, vp.gameX, vp.gameY
    local owner = panelOwner(game)
    if owner then
      local ok, s = pcall(owner.battlePanelScale, owner, vp.width, vp.height)
      if ok and s and s > 0 then
        scale = s
        ox, oy = Chrome.fitOrigin(vp.width, vp.height, s)
        -- the wide battle itself is 304 px wide; screens pushed over it
        -- keep the 160 px origin above, as Game2's panelBlit does
        local top = game.stack:top()
        if WideBattle and top == owner and call(owner, "wideLayout") then
          ox, oy = Chrome.fitOriginFor(vp.width, vp.height, s,
            WideBattle.TILES_W, WideBattle.TILES_H)
          local cx, cy = (x - ox) / s, (y - oy) / s
          if WideBattle.docked(owner) then
            -- EXTENDED HUD slides the bottom panel to the window's edge
            local ok2, _, py, _, ph = pcall(Chrome.playfieldRect, vp.width, vp.height)
            if ok2 and py then
              local _, shift = WideBattle.dockOffsets(s, oy, py, ph)
              if cy - shift >= WideBattle.BOTTOM.y then cy = cy - shift end
            end
          end
          return cx, cy
        end
      end
    end
    return (x - ox) / scale, (y - oy) / scale
  end

  -- src/ui/ChoiceBox.lua (Gen 2 TextBox YES/NO uses it too)
  local function choice(state)
    if state.pending ~= nil then return end
    local first = state.firstItem or 1
    local out = {}
    for i = 1, 2 do
      row(out, (state.tx + 1) * 8, (state.ty + first + (i - 1) * 2) * 8 - 4,
        (state.tw - 2) * 8, 16, function() state.index = i end)
    end
    return out
  end

  -- src/ui/gen2/Chrome.lua List: labels at tile (x, y + (row-1)*spacing),
  -- cursor one column left. Held as state.list by START menu, main menu.
  local function chromeList(list)
    local out = {}
    local spacing = list.spacing or 2
    for r = 1, list.rows or #list.items do
      local i = r + (list.scroll or 0)
      local item = list.items[i]
      if not item then break end
      local ty = list.y + (r - 1) * spacing
      row(out, (list.x - 1) * 8, ty * 8 - (spacing - 1) * 4, (21 - list.x) * 8, spacing * 8,
        function()
          if list.index == i then return end
          list.index = i
          if list.ensureVisible then list:ensureVisible() end
          -- the START menu's description box follows the cursor natively
          if list.onMove then pcall(list.onMove, item.value, i) end
        end)
    end
    return out
  end

  -- src/ui/gen2/ScriptMenu.lua: itemPosition(i) is the label's tile
  local function scriptMenu(state)
    if state.done or not state.showCursor or type(state.items) ~= "table" then return end
    local cols = state.cols or 1
    local h = state.header or {}
    local out = {}
    for i = 1, #state.items do
      local ok, tx, ty = pcall(state.itemPosition, state, i)
      if ok and tx then
        local w = cols > 1 and (state.spacing or 6) * 8 or ((h.right or 19) - tx + 2) * 8
        row(out, (tx - 1) * 8, ty * 8 - 4, w, 16, function()
          state.row = math.floor((i - 1) / cols) + 1
          state.col = (i - 1) % cols + 1
        end)
      end
    end
    return out
  end

  -- src/ui/gen2/BattleState.lua drawScene (classic layout): 2x2 commands
  -- from tile (boxX + 2, 14), moves at (6, 13 + i - 1), YES/NO boxes at
  -- (14 or 1, 7) with YES on row 8 and NO on row 10.
  local ASK_FIELD = {
    ["ask-nickname"] = "nicknameIndex", ["ask-shift"] = "shiftIndex",
    ["ask-next-mon"] = "nextMonIndex", ["ask-forget"] = "forgetChoice",
    ["stop-learning"] = "forgetChoice",
  }
  -- The wide layout draws the same bottom panel 18 tiles wider: the command
  -- menu and the right-hand YES/NO move with it, move lists stay left
  local function battle(state)
    local field = ASK_FIELD[state.phase]
    local waiting = (state.messageTimer or 0) > 0
    local ox = call(state, "wideLayout") and 144 or 0
    local out = {}
    if state.phase == "menu" then
      local boxX = state.contest and 2 or 8
      local spacing = state.contest and 12 or 6
      for i = 1, 4 do
        local col, r = (i - 1) % 2, math.floor((i - 1) / 2)
        local tx, ty = boxX + 2 + col * spacing, 14 + r * 2
        row(out, (tx - 1) * 8 + ox, ty * 8 - 4, spacing * 8, 16, function() state.menuIndex = i end)
      end
      return out
    elseif state.phase == "moves" and state.playerMoves then
      local ok, moves = pcall(state.playerMoves, state)
      if not ok or type(moves) ~= "table" then return end
      for i = 1, #moves do
        row(out, 40, (13 + i - 1) * 8, 120 + ox, 8, function() state.moveIndex = i end)
      end
      return out
    elseif state.phase == "choose-forget" then
      if waiting then return end
      -- src/ui/gen2/ForgetMoveList.lua: slot i on tile row 4 + (i-1)*2
      local learn = state.pendingLearn
      local mon = learn and state.battle and state.battle.party[learn.index]
      for i = 1, #((mon and mon.moves) or {}) do
        row(out, 48, (4 + (i - 1) * 2) * 8 - 4, 104, 16, function() state.forgetIndex = i end)
      end
      return out
    end
    if field and not waiting then
      local left = (state.phase == "ask-shift" or state.phase == "ask-next-mon") and 1
        or 14 + ox / 8
      row(out, (left + 1) * 8, 8 * 8 - 4, 40, 16, function() state[field] = 1 end)
      row(out, (left + 1) * 8, 10 * 8 - 4, 40, 16, function() state[field] = 2 end)
      return out
    end
  end

  -- ---- shared Gen 2 pieces -------------------------------------------

  -- YesNoBox: a 6x5 box at (boxX, 7), YES on row 8, NO on row 10
  local function yesNo(out, boxX, set)
    row(out, (boxX + 1) * 8, 8 * 8 - 4, 40, 16, function() set(1) end)
    row(out, (boxX + 1) * 8, 10 * 8 - 4, 40, 16, function() set(2) end)
    return out
  end

  -- which window edge DYNAMIC layout moves these rows to (see docked)
  local function edged(edge, regions)
    for _, r in ipairs(regions or {}) do r.edge = edge end
    return regions
  end

  -- a quantity box: click = OK (A); the wheel counts (adapter.scroll)
  local function quantityBox(out, tx, ty, tw, th)
    row(out, tx * 8, ty * 8, tw * 8, th * 8, nil)
    return out
  end

  -- one entry per two tile rows, labels at column `labelX`
  local function rowsEvery2(out, count, firstY, labelX, width, set, scroll)
    for r = 1, count do
      local i = r + (scroll or 0)
      row(out, (labelX - 1) * 8, (firstY + (r - 1) * 2) * 8 - 4, width * 8, 16,
        function() set(i) end)
    end
    return out
  end

  -- ---- SAVE and other confirmations -----------------------------------
  -- A screen asking YES/NO never takes a click elsewhere for A. Text with
  -- pages left keeps the plain fallback (click = next page); while the last
  -- page is still typing, clicks are swallowed.
  local function savePrompt(visible, page, pages, boxX, set)
    if visible then return yesNo({}, boxX, set) end
    if (page or 1) < #(pages or {}) then return end
    return {}
  end

  -- src/ui/gen2/SaveMenu.lua: YES/NO box at (0, 7)
  local function saveMenu(state)
    if state.phase ~= "confirm" and state.phase ~= "overwrite" then return end
    return edged("bottom", savePrompt(call(state, "yesNoVisible"), state.page, state.pages, 0,
      function(c) state.choice = c end))
  end

  -- src/ui/gen2/StartMenu.lua: QUIT asks at (0, 7), ending the bug contest
  -- at (14, 7)
  local function asking(state)
    return state.phase == "confirm" or state.phase == "confirmContest"
  end
  local function startMenu(state)
    if not asking(state) then return state.list and edged("topright", chromeList(state.list)) end
    if call(state, "promptTyping") ~= false then return {} end
    local quitting = state.phase == "confirm"
    return edged(quitting and "bottom" or "topright", yesNo({}, quitting and 0 or 14,
      function(c) state.confirmChoice = c end))
  end

  -- src/ui/gen2/MainMenu.lua: CONTINUE shows the save panel and waits for
  -- A or B, with no rows left to point at
  local function mainMenu(state)
    if state.phase == "confirm" then return end
    return state.list and chromeList(state.list)
  end

  -- ---- PACK ------------------------------------------------------------
  -- src/ui/gen2/PackMenu.lua: the header strip on row 0 starts with the two
  -- pocket arrows (left, right), items from tile (8, 2) two rows apart
  -- (5 visible), submenu box at the edition's column, quantity box (15, 9),
  -- YES/NO at 14.
  -- scroll a list view by one row, keeping its cursor inside the window
  local function scrollField(state, field, delta, window, total)
    if not total or total <= window then return false end
    local old = state.scroll or 0
    local new = math.max(0, math.min(total - window, old + delta))
    if new == old then return false end
    state.scroll = new
    local i = state[field] or 1
    if i < new + 1 then state[field] = new + 1 end
    if i > new + window then state[field] = new + window end
    return true
  end

  -- the bag picture (5x3 tiles at tile (0, 3)): the part PackGFX lights up
  -- for a pocket opens that pocket
  local BAG = {
    { "ITEM", 0, 24, 11, 24 },      -- left side pouch
    { "KEY_ITEM", 11, 24, 18, 12 }, -- top of the bag
    { "BALL", 11, 36, 18, 12 },     -- front pocket
    { "TM_HM", 29, 24, 11, 24 },    -- right side pouch
  }
  local function bagRegions(out, p)
    local pockets = PackMenu and PackMenu.POCKETS
    if not pockets then return end
    for _, part in ipairs(BAG) do
      for index, pocket in ipairs(pockets) do
        if pocket.id == part[1] then
          out[#out + 1] = { x = part[2], y = part[3], w = part[4], h = part[5],
            hover = false, press = false,
            -- the game's own switch: same sound, each pocket keeps its cursor
            select = function()
              if p.pocketIndex and p.pocketIndex ~= index then
                call(p, "switchPocket", index - p.pocketIndex)
              end
            end }
        end
      end
    end
  end

  local function pack(p)
    local out = {}
    local total = call(p, "total") or 0
    local function listRows(set)
      for r = 1, 5 do
        local i = r + (p.scroll or 0)
        if i > total then break end
        row(out, 56, (2 + (r - 1) * 2) * 8, 104, 16, function() set(i) end)
      end
    end
    if p.switching then
      listRows(function(i) p.index = i end)
      return out
    end
    if p.qtyState then return quantityBox(out, 15, 9, 5, 3) end
    if p.message then return end
    if p.confirm then return yesNo(out, 14, function(c) p.confirm.choice = c end) end
    if p.submenu then
      local menu = p.submenu
      local count = #(menu.rows or {})
      local x = call(p, "submenuColumn") or 0
      local bottom = (count >= 5 and x == 0) and 12 or 11
      local top = bottom - count * 2
      for i = 1, count do
        row(out, (x + 1) * 8, (top + 1 + (i - 1) * 2) * 8 - 4, 48, 16,
          function() menu.index = i end)
      end
      return out
    end
    listRows(function(i) p.index = i end)
    -- the header's pocket arrows switch pockets, exactly as left / right do
    out[#out + 1] = { x = 0, y = 0, w = 8, h = 10, press = "left", hover = false }
    out[#out + 1] = { x = 8, y = 0, w = 8, h = 10, press = "right", hover = false }
    bagRegions(out, p)
    -- the header's item arrows (down, up): a list longer than the screen
    -- scrolls by a row, as under the wheel; a shorter one moves the cursor
    for _, arrow in ipairs({ { 80, "down", 1 }, { 91, "up", -1 } }) do
      local region = { x = arrow[1], y = 0, w = 11, h = 10, hover = false, press = arrow[2] }
      if total > 5 then
        region.press = false
        region.activate = function() scrollField(p, "index", arrow[3], 5, total) end
      end
      out[#out + 1] = region
    end
    return out
  end

  -- ---- PARTY -----------------------------------------------------------
  -- src/ui/gen2/PartyMenu.lua: mon i on tile rows 1 + (i-1)*2 (two rows),
  -- CANCEL after the last; field submenu labels via submenuLabelCoord,
  -- the battle submenu from (12, 12). A field list lets a mon be dragged
  -- onto another: the game's own SWITCH (beginSwitch / finishSwitch).
  local function party(state)
    if state.itemResult then return end
    local list = state.party or {}
    local out = {}
    local menu = state.submenu
    if menu then
      local items = menu.items or {}
      for r = 1, #items do
        local tx, ty
        if menu.battle then
          tx, ty = 12, 12 + (r - 1) * 2
        elseif PartyMenu2 and PartyMenu2.submenuLabelCoord then
          tx, ty = PartyMenu2.submenuLabelCoord(#items, r)
        end
        if tx then
          row(out, (tx - 1) * 8, ty * 8 - 4, (21 - tx) * 8, 16, function() menu.index = r end)
        end
      end
      return out
    end
    local canDrag = (state.wantsSubmenu and not state.wantsBattleSubmenu and not state.battle
      and not state.switchFrom and not state.softboiledFrom and #list > 1) and true or false
    for i = 1, math.min(#list, 6) do
      row(out, 0, (1 + (i - 1) * 2) * 8, 160, 16, function()
        state.index = i
        call(state, "storeCursor")
      end)
      if canDrag then
        local r = out[#out]
        r.dragKey = i
        r.dragStart = function() call(state, "beginSwitch", i) end
        r.dragCancel = function() state.switchFrom = nil; state.index = i end
      end
    end
    if not state.switchFrom and not state.softboiledFrom then
      row(out, 0, (1 + #list * 2) * 8, 80, 16, function() state.index = #list + 1 end)
    end
    return out
  end

  -- ---- MART ------------------------------------------------------------
  -- src/ui/gen2/MartMenu.lua: BUY/SELL/QUIT from (2, 2); the buy list from
  -- (2, 4), 4 visible; quantity box (7, 15); selling is an embedded PACK.
  local function mart(state)
    local out = {}
    if state.message then return end
    if state.confirm then
      if not call(state, "yesNoVisible") then return {} end
      return yesNo(out, 14, function(c) state.confirm.choice = c end)
    end
    local phase = state.phase
    if phase == "top" then
      return rowsEvery2(out, 3, 2, 2, 10, function(i) state.topIndex = i end)
    elseif phase == "buy" then
      local total = call(state, "total") or 0
      local shown = math.max(0, math.min(4, total - (state.scroll or 0)))
      return rowsEvery2(out, shown, 4, 2, 18, function(i) state.index = i end, state.scroll)
    elseif phase == "buyQuantity" or phase == "sellQuantity" then
      return quantityBox(out, 7, 15, 13, 3)
    elseif phase == "sell" and state.pack then
      return pack(state.pack)
    end
  end

  -- ---- PCs -------------------------------------------------------------
  -- Center PC, Bill's / player's PC top menus: entry i on tile row 2i, label
  -- column 2; YES/NO at 14. PcMenu's CHANGE BOX list: 6 boxes from row 1.
  local Boxes = try("src.core.gen2.Boxes")
  local function entries(state, field)
    local out = {}
    if state.message then return end
    if state.confirm then return yesNo(out, 14, function(c) state.confirm.choice = c end) end
    return rowsEvery2(out, #(state.entries or {}), 2, 2, 14,
      function(i) state[field or "index"] = i end)
  end

  local function pcMenu(state)
    if state.picking then
      -- CHANGE BOX saves first: YES/NO at (14, 7)
      if state.savePhase == "confirm" or state.savePhase == "overwrite" then
        local pages = call(state, "savePages")
        return savePrompt(call(state, "saveYesNoVisible", pages), state.savePage, pages, 14,
          function(c) state.saveChoice = c end)
      end
      if state.savePhase or state.message then return end
      local boxes = (Boxes and Boxes.NUM_BOXES) or 14
      local scroll = math.max(0, math.min((state.pickIndex or 1) - 6, boxes - 6))
      local out = {}
      for r = 1, 6 do
        local i = r + scroll
        row(out, 8, (r * 2 - 1) * 8 - 4, 144, 16, function() state.pickIndex = i end)
      end
      return out
    end
    return entries(state)
  end

  local function itemPc(state)
    local out = {}
    if state.phase == "deposit" and state.pack then return pack(state.pack) end
    if state.qtyState then return quantityBox(out, 15, 9, 5, 3) end
    if state.message then return end
    if state.confirm then return yesNo(out, 14, function(c) state.confirm.choice = c end) end
    if state.phase == "withdraw" or state.phase == "toss" then
      local total = call(state, "listTotal") or 0
      local shown = math.max(0, math.min(4, total - (state.scroll or 0)))
      for r = 1, shown do
        local i = r + (state.scroll or 0)
        row(out, 32, (r * 2) * 8, 128, 16, function() state.listIndex = i end)
      end
      return out
    end
    return entries(state)
  end

  local MartMenu = try("src.ui.gen2.MartMenu")
  local CenterPcMenu = try("src.ui.gen2.CenterPcMenu")
  local PcMenu = try("src.ui.gen2.PcMenu")
  local ItemPcMenu = try("src.ui.gen2.ItemPcMenu")

  -- ---- OPTIONS, names, new game ---------------------------------------
  -- src/ui/gen2/OptionsMenu.lua: layout() gives each row's label / value
  -- tile rows; A cycles the value, as on the cart
  local function options(state)
    local ok, shown = pcall(state.layout, state)
    if not ok or type(shown) ~= "table" then return {} end
    local out = {}
    for _, e in ipairs(shown) do
      row(out, 8, e.labelY * 8, 144, e.valueY and 16 or 8, function() state.index = e.index end)
    end
    return out
  end

  -- src/ui/gen2/NamingScreen.lua: 9 columns two tiles apart from column 2,
  -- rows two apart from keyboardTop; the bottom row is three wide targets
  local function naming(state)
    local okB, bottom = pcall(state.bottomRow, state)
    local okT, top = pcall(state.keyboardTop, state)
    if not (okB and okT) then return {} end
    local out = {}
    for r = 0, bottom - 1 do
      for c = 0, 8 do
        row(out, (2 + c * 2) * 8 - 4, (top + r * 2) * 8 - 4, 16, 16,
          function() state.row, state.col = r, c end)
      end
    end
    for t = 0, 2 do
      row(out, 8 + t * 48, (top + bottom * 2) * 8 - 4, 48, 16,
        function() state.row, state.col = bottom, t * 3 end)
    end
    return out
  end

  -- src/ui/gen2/NamePick.lua: the preset names from tile (2, 2)
  local function namePick(state)
    if state.slide then return {} end
    return rowsEvery2({}, #(state.items or {}), 2, 2, 9, function(i) state.cursor = i end)
  end

  -- src/ui/gen2/GenderSelect.lua: two options from tile (8, 6)
  local function gender(state)
    if not call(state, "menuOpen") then return end
    return rowsEvery2({}, 2, 6, 8, 8, function(i) state.cursor = i end)
  end

  -- ---- POKEDEX ---------------------------------------------------------
  -- src/ui/gen2/PokedexMenu.lua: seven names in the window right of the
  -- picture, SELECT / START captions on the bottom row; the entry page has
  -- four actions there; option and search pages are plain rows
  local function pokedex(state)
    if state.closeFade then return {} end
    local out = {}
    local view = state.view
    if view == "entry" then
      if state.newEntry then return end
      -- the little "P.1" tab under the picture turns the page, as PAGE does
      row(out, 8, 72, 16, 16, function() state.entryAction = 1 end)
      -- ... and so does the description itself (rows 11..15), without the arrow
      -- following the pointer over the text
      row(out, 8, 88, 144, 40, function() state.entryAction = 1 end, false)
      local xs = { 3, 43, 83, 115, 155 }
      for i = 1, 4 do
        row(out, xs[i], 134, xs[i + 1] - xs[i], 10, function() state.entryAction = i end)
      end
    elseif view == "option" then
      local rows = call(state, "optionRows") or {}
      for i = 1, #rows do
        row(out, 8, (2 + i * 2) * 8 - 4, 144, 16, function() state.optionIndex = i end)
      end
    elseif view == "search" then
      for i, ty in ipairs({ 4, 6, 13, 15 }) do
        row(out, 8, ty * 8 - 4, 144, 16, function() state.searchIndex = i end)
      end
    elseif view == "area" or view == "unown" then
      return -- click = back; the wheel pages
    else
      local x = state.mode and call(state, "mode") == "OLD" and 67 or 64
      for r = 1, 7 do
        local i = r + (state.scroll or 0)
        if i > #(state.rows or {}) then break end
        row(out, x, r * 16 - 4, 88, 16, function() state.index = i end)
      end
      out[#out + 1] = { x = 0, y = 134, w = 64, h = 10, press = "select", hover = false }
      out[#out + 1] = { x = 64, y = 134, w = 96, h = 10, press = "start", hover = false }
    end
    return out
  end

  -- ---- SUMMARY ---------------------------------------------------------
  -- src/ui/gen2/SummaryMenu.lua: the page squares at tiles 13 / 15 / 17 of
  -- row 5 open their page, the arrows beside them page left / right; the
  -- green page's moves open the move screen (SELECT), whose four moves are
  -- rows from tile row 3. Elsewhere the left button does nothing.
  local function summary(state)
    local out = {}
    if state.moveDetail then
      local moves = call(state, "moveList") or {}
      for i = 1, #moves do
        row(out, 8, (3 + (i - 1) * 2) * 8, 144, 16, function() state.moveIndex = i end)
      end
      return out
    end
    -- an egg's card has no pages or arrows: A and B both leave it
    -- (EggStats_JoypadLoop), so a click on it is A (see adapter.tap)
    if state.mon and state.mon.isEgg then return { advance = true } end
    for i = 1, 3 do
      out[#out + 1] = { x = (11 + i * 2) * 8, y = 40, w = 16, h = 16,
        hover = false, press = false,
        activate = function()
          if state.page and state.page ~= i then call(state, "turnPage", i - state.page) end
        end }
    end
    out[#out + 1] = { x = 96, y = 40, w = 8, h = 16, press = "left", hover = false }
    out[#out + 1] = { x = 152, y = 40, w = 8, h = 16, press = "right", hover = false }
    if state.page == 2 then
      out[#out + 1] = { x = 56, y = 80, w = 104, h = 64, press = "select", hover = false }
    end
    return out
  end

  -- ---- BILL'S PC boxes -------------------------------------------------
  -- src/ui/gen2/BoxMenu.lua: five names from tile (9, 4); submenu labels
  -- from (11, 6); MOVE PKMN shows box arrows on tile row 1
  local function boxList(state)
    if state.cryWait or state.messageFrames or state.message then return end
    local out = {}
    if state.phase == "submenu" then
      return rowsEvery2(out, #(call(state, "submenuRows") or {}), 6, 11, 9,
        function(i) state.submenuIndex = i end)
    end
    local inserting = state.phase == "insert"
    local total = call(state, inserting and "insertPositions" or "total") or 0
    local shown = math.max(0, math.min(5, total - (state.scroll or 0)))
    rowsEvery2(out, shown, 4, 10, 10, function(i) state.index = i end, state.scroll)
    if inserting or state.mode == "move" then
      out[#out + 1] = { x = 60, y = 4, w = 16, h = 16, press = "left", hover = false }
      out[#out + 1] = { x = 148, y = 4, w = 12, h = 16, press = "right", hover = false }
    end
    return out
  end

  -- ---- POKEGEAR --------------------------------------------------------
  -- src/ui/gen2/Pokegear.lua: card icons (16x16) on the top strip, four
  -- contacts from tile row 4, the contact submenu, landmarks on the maps
  local SUBMENU = { callDeleteCancel = { 11, 6, 3 }, callCancel = { 11, 8, 2 } }
  local function landmarkRow(out, mark, select, press)
    if mark and mark.x and mark.y then
      out[#out + 1] = { x = mark.x - 4, y = mark.y - 4, w = 8, h = 8,
        select = select, press = press }
    end
  end
  local function landmarkByIndex(state, index)
    for _, mark in pairs((state.landmarks or {}).landmarks or {}) do
      if mark.index == index then return mark end
    end
  end
  -- Every landmark of the region on screen, then the empty map in 4 px cells:
  -- put(x, y, mark) moves a cursor that goes wherever the mouse does
  local function wholeMap(out, state, put, activate, press)
    local kanto = call(state, "region") == "kanto"
    local function add(x, y, w, mark, mx, my)
      out[#out + 1] = { x = x, y = y, w = w, h = w, activate = activate, press = press,
        select = function() put(mx, my, mark) end }
    end
    for _, mark in pairs((state.landmarks or {}).landmarks or {}) do
      -- pokecrystal: Johto is 1..45, Kanto PALLET TOWN (46) .. ROUTE 28 (93)
      if mark.x and mark.y and mark.index and mark.index > 0 and mark.index <= 93
          and (mark.index >= 46) == kanto then
        add(mark.x - 4, mark.y - 4, 8, mark, mark.x, mark.y)
      end
    end
    for y = 24, 136, 4 do
      for x = 8, 152, 4 do add(x - 2, y - 2, 4, nil, x, y) end
    end
    return out
  end
  -- Modern Field Moves' FREE cursor (map_cursor.lua): state.freeCursor names
  -- the landmark under it and A there asks to FLY. Placed the way its own
  -- resolve() does.
  local function fieldMovesMap(out, state)
    local cursor = state.freeCursor
    return wholeMap(out, state, function(x, y, mark)
      cursor.x, cursor.y = x, y
      state.hoverLocation = mark
      cursor.name = mark and mark.name or ""
      cursor.index = mark and mark.index or -1
    end, function()
      -- the card must be open for A to reach the map
      if not state.townMap then state.mode = "card" end
    end)
  end
  -- The game alone: the same free cursor for looking around, nothing to pick.
  -- Only what this map shows changes (drawMap asks mapLandmark); the game's
  -- own cursor position stays, and moving it with the keys takes over again.
  local function lookAround(out, state)
    return wholeMap(out, state, function(x, y, mark)
      if not rawget(state, "mouseLandmark") then
        local native = state.mapLandmark
        if type(native) ~= "function" then return end
        state.mouseLandmark = true
        state.mapLandmark = function(self)
          local spot = self.mouseSpot
          if spot and spot.at == self.mapCursor then return spot.mark end
          return native(self)
        end
      end
      state.mouseSpot = { at = state.mapCursor, mark = mark or { x = x, y = y, name = "" } }
    end, nil, false)
  end
  local function mapSpots(out, state)
    if type(state.freeCursor) == "table" then return fieldMovesMap(out, state) end
    return lookAround(out, state)
  end
  local function pokegear(state)
    local out = {}
    if state.fly then
      if type(state.freeCursor) == "table" then return fieldMovesMap(out, state) end
      for i, entry in ipairs(state.fly) do
        landmarkRow(out, landmarkByIndex(state, entry.index), function() state.flyIndex = i end)
      end
      return out
    end
    if state.townMap then return mapSpots(out, state) end
    local card = call(state, "card")
    local id = card and card.id
    local strip = state.mode == "strip" and id ~= "phone"
    if id == "phone" then
      if state.call then return end -- click = hang up
      local sub = SUBMENU[state.phoneSubmenu or ""]
      if sub then
        return rowsEvery2(out, sub[3], sub[2], sub[1], 8,
          function(i) state.phoneSubmenuCursor = i - 1 end)
      end
      rowsEvery2(out, 4, 4, 2, 19, function(i) state.phoneCursor = i - 1 end)
    end
    -- a tab opens on click, never on hover
    for i, c in ipairs(state.cards or {}) do
      out[#out + 1] = { x = c.iconX * 8, y = 0, w = 16, h = 16, hover = false, press = false,
        activate = function()
          if state.cardIndex ~= i then
            call(state, "stopRadio")
            call(state, "switchCard", c.id)
          end
          state.mode = "card" -- after switchCard: MFM's drops back to the strip
        end }
    end
    if id == "map" then mapSpots(out, state) end
    return out
  end
  local function pokegearScroll(state, delta)
    local id = (call(state, "card") or {}).id
    if state.fly or state.townMap then return delta < 0 and "up" or "down" end
    if state.mode == "strip" and id ~= "phone" then return false end
    if id == "radio" or id == "map" then return delta < 0 and "up" or "down" end
    if id == "phone" and not state.call and not state.phoneSubmenu then
      local old = state.phoneScroll or 0
      local total = math.max(4, #(call(state, "phoneList") or {}))
      state.phoneScroll = math.max(0, math.min(total - 4, old + delta))
      return state.phoneScroll ~= old
    end
    return false
  end

  local Pokegear = try("src.ui.gen2.Pokegear")
  -- ---- text screens that ask or list -----------------------------------
  -- HeldItemMenu, MailMenu, MailboxMenu, DayCareMenu and TradeMenu share one
  -- shape: message pages (click = next), a YES/NO at (14, 7) after the last
  -- page, and for some a menu of their own
  local Typer = try("src.ui.gen2.Typer")
  local function talking(menuRows)
    return function(state)
      if state.picking or state.animating or state.reading or state.busy then return end
      if state.message then return end
      local confirm = state.confirm
      if confirm then
        -- the box is drawn only once the last page has finished typing: until
        -- then there is nothing to click (the screen's own yesNoVisible, or
        -- the Typer the others draw with)
        local visible = (confirm.page or 1) >= #(confirm.pages or {})
        local own = call(state, "yesNoVisible")
        if own ~= nil then
          visible = own and true or false
        elseif Typer and Typer.typing then
          local okT, typing = pcall(Typer.typing, state)
          if okT and typing then visible = false end
        end
        return savePrompt(visible, confirm.page, confirm.pages, 14,
          function(c) confirm.choice = c end)
      end
      if menuRows then return menuRows(state) end
    end
  end
  local heldItem = talking(function(state)
    return rowsEvery2({}, 2, 14, 14, 7, function(i) state.index = i end)
  end)
  local mail = talking(function(state)
    return rowsEvery2({}, 3, 12, 11, 9, function(i) state.index = i end)
  end)
  local mailbox = talking(function(state)
    local sub = state.submenu
    if sub then return rowsEvery2({}, 4, 2, 2, 13, function(i) sub.index = i end) end
    local total = call(state, "count") or 0
    local shown = math.max(0, math.min(4, total - (state.scroll or 0)))
    return rowsEvery2({}, shown, 3, 10, 9, function(i) state.index = i end, state.scroll)
  end)
  local dayCare = talking()

  -- src/ui/gen2/MoveDeleter.lua: the forget list, or the move screen's four
  local function moveDeleter(state)
    local n = #(state.list or {})
    if n == 0 then return end
    local out = {}
    for i = 1, n do
      local y = state.forget and ((4 + (i - 1) * 2) * 8 - 4) or ((3 + (i - 1) * 2) * 8)
      row(out, state.forget and 48 or 8, y, state.forget and 104 or 144, 16,
        function() state.row = i end)
    end
    return out
  end

  -- src/ui/gen2/MoveTutor.lua wraps a party list of its own
  local function moveTutor(state)
    if state.done or type(state.list) ~= "table" then return end
    return party(state.list)
  end

  -- src/ui/gen2/BankOfMom.lua: six digits from column 13 on tile row 6; the
  -- wheel counts the picked digit, a click on the amount's label is OK
  local function bank(state)
    local out = {}
    for p = 0, 5 do
      out[#out + 1] = { x = (13 + p) * 8, y = 44, w = 8, h = 16, press = false,
        select = function() state.position = p end }
    end
    row(out, 8, 44, 88, 16, nil)
    return out
  end

  -- src/ui/gen2/BattleTowerMenu.lua: a one-line picker with arrows; quitting
  -- asks YES/NO
  local function tower(state)
    if state.phase == "message" then return end
    if state.phase == "quit" then
      return yesNo({}, 14, function(c) state.yes = c == 1 end)
    end
    return {
      { x = 128, y = 60, w = 16, h = 12, press = "up", hover = false },
      { x = 104, y = 72, w = 48, h = 8 },
      { x = 128, y = 80, w = 16, h = 12, press = "down", hover = false },
    }
  end

  -- src/ui/gen2/BuenaPassword.lua: three words, or four visible prizes
  local function buena(state)
    local total = call(state, "count") or 0
    if total <= 0 then return end
    local prize = state.mode == "prize"
    local scroll = prize and (state.scroll or 0) or 0
    local shown = math.min(prize and 4 or total, total - scroll)
    return rowsEvery2({}, shown, 2, 2, 16, function(i) state.index = i end, scroll)
  end

  local function contest(state)
    return yesNo({}, 14, function(c) state.choice = c end)
  end

  -- src/ui/gen2/ElevatorMenu.lua: four floors from tile (14, 2)
  local function elevator(state)
    if state.done then return end
    local shown = math.max(0, math.min(4, #(state.floors or {}) - (state.scroll or 0)))
    return rowsEvery2({}, shown, 2, 14, 7, function(i) state.index = i end, state.scroll)
  end

  -- src/ui/gen2/DecorationMenu.lua: categories, items (8 visible), sides
  local function decorations(state)
    if state.pages or state.done then return end
    if state.mode == "side" then
      return rowsEvery2({}, 3, 2, 2, 12, function(i) state.sideIndex = i end)
    elseif state.mode == "items" then
      local shown = math.max(0, math.min(8, #(state.rows or {}) - (state.scroll or 0)))
      return rowsEvery2({}, shown, 2, 2, 18, function(i) state.index = i end, state.scroll)
    end
    return rowsEvery2({}, #(state.categories or {}) + 1, 2, 7, 13,
      function(i) state.index = i end)
  end

  -- src/ui/gen2/InitClock.lua: the picker's two arrows and value, then YES/NO
  local function clock(state)
    if state.blank then return end
    if call(state, "confirming") then
      if call(state, "morePages") then return end
      return yesNo({}, 14, function(c) state.yesNo = c end)
    end
    local ok, bx, by, bw, bh = pcall(state.pickerBox, state)
    if not (ok and bx) then return end
    local x, w = bx * 8, (bw + 2) * 8
    return {
      { x = x, y = by * 8 - 4, w = w, h = 12, press = "up", hover = false },
      { x = x, y = by * 8 + 8, w = w, h = bh * 8 },
      { x = x, y = (by + bh + 1) * 8, w = w, h = 12, press = "down", hover = false },
    }
  end

  -- src/ui/gen2/MailCompose.lua: 10 columns two tiles apart from column 1,
  -- five rows from tile row 7, then case / DEL / END
  local function mailCompose(state)
    local out = {}
    for r = 0, 4 do
      for c = 0, 9 do
        row(out, (1 + c * 2) * 8 - 4, (7 + r * 2) * 8 - 4, 16, 16,
          function() state.row, state.col = r, c end)
      end
    end
    for t, span in ipairs({ { 0, 56 }, { 56, 48 }, { 104, 56 } }) do
      row(out, span[1], 132, span[2], 12, function() state.row, state.col = 5, (t - 1) * 3 end)
    end
    return out
  end

  -- ---- GAME CORNER and the ruins ---------------------------------------
  -- src/ui/gen2/SlotMachine.lua: three bets, later "play again"; stopping
  -- the reels stays a click anywhere
  local function slots(state)
    if state.message then return end
    if state.phase == "bet" then
      return rowsEvery2({}, 3, 12, 16, 5, function(i) state.betIndex = i end)
    elseif state.phase == "again" then
      local out = {}
      row(out, 120, 100, 40, 16, function() state.againChoice = 1 end)
      row(out, 120, 116, 40, 16, function() state.againChoice = 2 end)
      return out
    end
  end

  -- src/ui/gen2/CardFlip.lua: YES/NO, then the betting board, whose cells
  -- the game's own cursorBounds measures
  local function cardFlip(state)
    if state.phase == "ask" or state.phase == "again" then
      return yesNo({}, 14, function(c) state.choice = c end)
    end
    if state.phase ~= "bet" then return end
    local out = {}
    local oldX, oldY = state.cursorX, state.cursorY
    for y = 0, 7 do
      for x = 0, 5 do
        if not (x < 2 and y < 2) then
          state.cursorX, state.cursorY = x, y
          local ok, px, py, w, h = pcall(state.cursorBounds, state)
          if ok and px then
            row(out, px, py, w, h, function() state.cursorX, state.cursorY = x, y end)
          end
        end
      end
    end
    state.cursorX, state.cursorY = oldX, oldY
    return out
  end

  -- src/ui/gen2/UnownPuzzle.lua: 36 cells of 3x3 tiles from column 1; the
  -- strip under them quits (START)
  local function puzzle(state)
    if state.waiting or state.solved then return end
    local out = { { x = 32, y = 120, w = 96, h = 24, press = "start", hover = false } }
    for cell = 0, 35 do
      local r, c = math.floor(cell / 6), cell % 6
      if r < 5 or c == 0 or c == 5 then
        row(out, (1 + c * 3) * 8, r * 24, 24, 24, function() state.cursor = cell end)
      end
    end
    return out
  end

  -- the ruins' stamp viewer: the left half pages back, the right forward
  local function printer()
    return {
      { x = 0, y = 0, w = 80, h = 144, press = "left", hover = false },
      { x = 80, y = 0, w = 80, h = 144, press = "right", hover = false },
    }
  end

  -- src/mods/ManagerState.lua (START > MODS) is one screen for both
  -- generations; its rows come from the Gen 1 adapter
  local function manager(state)
    return shared and shared.manager(state)
  end

  -- src/ui/gen2/union/List.lua (online rooms): four entries from tile (2, 3)
  local function unionList(state)
    local shown = math.max(0, math.min(4, #(state.items or {}) - (state.scroll or 0)))
    return rowsEvery2({}, shown, 3, 2, 18, function(i) state.index = i end, state.scroll)
  end

  -- menus other mods build from the shared widgets
  local function widget(state)
    return shared and shared.widget(state)
  end

  -- online battle / trade preparation: the Gen 1 adapter reads the layout
  local function linkPrep(state)
    return shared and shared.prep(state)
  end

  local Prep1 = try("src.ui.union.prep.Gen2BattlePrep")
  local Prep2 = try("src.ui.union.prep.Gen2TradePrep")
  local Prep3 = try("src.ui.union.prep.Gen1BattlePrep")
  local Prep4 = try("src.ui.union.prep.Gen1TradePrep")
  local UnionList = try("src.ui.gen2.union.List")
  local Menu1 = try("src.ui.Menu")
  local ListMenu1 = try("src.ui.ListMenu")
  local QuantityBox1 = try("src.ui.QuantityBox")
  local ManagerState = try("src.mods.ManagerState")
  local HeldItemMenu = try("src.ui.gen2.HeldItemMenu")
  local MailMenu = try("src.ui.gen2.MailMenu")
  local MailboxMenu = try("src.ui.gen2.MailboxMenu")
  local MailCompose = try("src.ui.gen2.MailCompose")
  local DayCareMenu = try("src.ui.gen2.DayCareMenu")
  local TradeMenu = try("src.ui.gen2.TradeMenu")
  local MoveDeleter = try("src.ui.gen2.MoveDeleter")
  local MoveTutor = try("src.ui.gen2.MoveTutor")
  local BankOfMom = try("src.ui.gen2.BankOfMom")
  local BattleTowerMenu = try("src.ui.gen2.BattleTowerMenu")
  local BuenaPassword = try("src.ui.gen2.BuenaPassword")
  local ContestMenu = try("src.ui.gen2.ContestMenu")
  local ElevatorMenu = try("src.ui.gen2.ElevatorMenu")
  local DecorationMenu = try("src.ui.gen2.DecorationMenu")
  local InitClock = try("src.ui.gen2.InitClock")
  local SlotMachine = try("src.ui.gen2.SlotMachine")
  local CardFlip = try("src.ui.gen2.CardFlip")
  local UnownPuzzle = try("src.ui.gen2.UnownPuzzle")
  local UnownPrinter = try("src.ui.gen2.UnownPrinter")

  local OptionsMenu = try("src.ui.gen2.OptionsMenu")
  local NamingScreen = try("src.ui.gen2.NamingScreen")
  local NamePick = try("src.ui.gen2.NamePick")
  local GenderSelect = try("src.ui.gen2.GenderSelect")
  local PokedexMenu = try("src.ui.gen2.PokedexMenu")
  local SummaryMenu = try("src.ui.gen2.SummaryMenu")
  local BoxMenu = try("src.ui.gen2.BoxMenu")

  local SaveMenu = try("src.ui.gen2.SaveMenu")
  local StartMenu = try("src.ui.gen2.StartMenu")
  local MainMenu = try("src.ui.gen2.MainMenu")

  local adapters = {
    { OptionsMenu, options }, { NamingScreen, naming }, { NamePick, namePick },
    { GenderSelect, gender }, { PokedexMenu, pokedex }, { SummaryMenu, summary },
    { BoxMenu, boxList }, { Pokegear, pokegear },
    { ManagerState, manager }, { HeldItemMenu, heldItem }, { MailMenu, mail },
    { MailboxMenu, mailbox }, { MailCompose, mailCompose }, { DayCareMenu, dayCare },
    { TradeMenu, dayCare }, { MoveDeleter, moveDeleter }, { MoveTutor, moveTutor },
    { BankOfMom, bank }, { BattleTowerMenu, tower }, { BuenaPassword, buena },
    { ContestMenu, contest }, { ElevatorMenu, elevator }, { DecorationMenu, decorations },
    { InitClock, clock }, { SlotMachine, slots }, { CardFlip, cardFlip },
    { UnownPuzzle, puzzle }, { UnownPrinter, printer },
    { UnionList, unionList }, { Prep1, linkPrep }, { Prep2, linkPrep },
    { Prep3, linkPrep }, { Prep4, linkPrep }, { QuantityBox1, widget }, { ListMenu1, widget },
    { Menu1, widget },
    { SaveMenu, saveMenu }, { StartMenu, startMenu }, { MainMenu, mainMenu },
    { ChoiceBox, choice }, { ScriptMenu, scriptMenu }, { BattleState, battle },
    { PartyMenu2, party }, { PackMenu, pack }, { MartMenu, mart },
    { CenterPcMenu, entries }, { PcMenu, pcMenu }, { ItemPcMenu, itemPc },
  }

  -- UI LAYOUT: DYNAMIC (Game2:drawScene): menus over the live overworld move
  -- out to the window's edges, by the offsets Game2:uiDock computes. States
  -- go to the bottom edge; those with dockSelf place their parts themselves.
  local function dockFor(game)
    local vp, stack = viewport, game.stack
    if not (vp and game.uiDock and Chrome and stack and stack.states) then return end
    if panelOwner(game) then return end
    local okB, base = pcall(function() return stack:visibleBase() end)
    base = stack.states[okB and base or 1]
    if not base or base.isOpaque then return end
    for _, s in ipairs(stack.states) do
      if s.drawsWidescreen and s:drawsWidescreen() then return end
    end
    local ok, dock = pcall(game.uiDock, game, vp.width, vp.height, vp.scale, vp.gameX, vp.gameY)
    if ok then return dock end
  end

  local function known(state)
    for _, entry in ipairs(adapters) do
      if isA(state, entry[1]) then return true end
    end
    return false
  end

  -- ---- the left button away from rows ----------------------------------
  local TextBox = try("src.render.TextBox")
  local Playfield = try("src.render.Playfield")
  local Tilt = try("src.render.Tilt")
  local Pipelines = try("src.render.Pipelines")
  local CUTSCENES = {}
  for _, name in ipairs({ "TitleState", "CopyrightSplash", "GameFreakPresents",
    "CrystalSplash", "CrystalIntro", "GoldSilverIntro", "Credits", "HallOfFame",
    "Diploma", "EvolutionAnim", "EggHatchAnim", "TradeAnim", "MagnetTrainRide",
    "MailRead", "TrainerCard", "MapRadio", "PhotoStudio", "OakSpeech", "ArenaState" }) do
    CUTSCENES[#CUTSCENES + 1] = try("src.ui.gen2." .. name)
  end
  -- the Unown wall words in the Ruins of Alph
  CUTSCENES[#CUTSCENES + 1] = try("src.world.gen2.UnownWords")
  -- known screens that, away from their rows, are a picture to click past
  local ANYWHERE = { MainMenu, PokedexMenu, SlotMachine, CardFlip,
    UnownPuzzle, Pokegear, ManagerState, MoveDeleter }

  local function isAny(state, classes)
    for _, class in pairs(classes) do
      if isA(state, class) then return true end
    end
    return false
  end

  -- the cell the player faces (and the one behind a shop counter):
  -- World:draw puts world pixel (camera.x, camera.y) at the window's origin
  local function facingHit(game, x, y)
    local world = game.world
    -- a script holding a picture up until A (World:waitForButton)
    if game.phase == "play" and world and world.waitButton then return true end
    if game.phase ~= "play" or not (world and world.player and world.camera) then return false end
    -- a 3D render pipeline projects the world its own way, which cannot be
    -- known from here: any click on the world is A there
    if Pipelines and Pipelines.worldPipeline and Pipelines.worldPipeline() then return true end
    local ok, hit = pcall(function()
      local p, cam = world.player, world.camera
      -- World:draw works in framebuffer pixels
      local d = (Playfield and Playfield.ratio()) or 1
      local sp = world:pixelZoomScale()
      local px, py = x * d, y * d
      local vw, vh = 0, 0
      if Tilt and Tilt.active and Tilt.active() and Playfield then
        -- the tilted ground canvas is larger than the screen and centred
        local w, h = Playfield.dimensions()
        local pw, ph = math.floor(w * d + 0.5), math.floor(h * d + 0.5)
        local grow = Tilt.viewGrowth()
        vw, vh = math.ceil(pw * grow), math.ceil(ph * grow)
        px, py = px - (pw - vw) / 2, py - (ph - vh) / 2
      end
      local step = ({ up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } })[p.facing]
      local fx, fy = world:facingObjectCell()
      local reach = (fx and math.abs(fx - p.cellX) + math.abs(fy - p.cellY) == 2) and 2 or 1
      local cells = {}
      for n = 1, reach do cells[n] = { p.px + step[1] * n * 16, p.py + step[2] * n * 16 } end
      return shared.cellHit(px, py, sp, cam.x, cam.y, cells, vw, vh)
    end)
    return ok and hit
  end

  function adapter.tap(game, state, x, y)
    if not state then return facingHit(game, x, y) end
    if isAny(state, CUTSCENES) or isAny(state, ANYWHERE) then return true end
    if isA(state, SummaryMenu) and not state.moveDetail then
      return state.mon ~= nil and state.mon.isEgg == true
    end
    local cx, cy = adapter.toCanvas(game, x, y)
    if not cx then return false end
    local dock = dockFor(game)
    if dock then cy = cy - (dock.dy or 0) end
    if TextBox and isA(state, TextBox) then
      local bx, by = (state.boxTx or 0) * 8, (state.boxTy or 12) * 8
      return cx >= bx and cy >= by and cx < bx + (state.boxTw or 20) * 8
        and cy < by + (state.boxTh or 6) * 8
    end
    -- a message inside a screen the adapter knows: its box at the bottom
    if isAny(state, { ChoiceBox, ScriptMenu, BattleState, PartyMenu2 }) or known(state) then
      local wide = isA(state, BattleState) and call(state, "wideLayout")
      return cy >= 96 and cy < 144 and cx >= 0 and cx < (wide and 304 or 160)
    end
    return false
  end

  local function docked(game, state, regions)
    local dock = dockFor(game)
    if not dock then return regions end
    for _, r in ipairs(regions) do
      local edge = r.edge
      if not edge and not state.dockSelf then edge = "bottom" end
      if edge == "bottom" then
        r.y = r.y + (dock.dy or 0)
      elseif edge == "topright" then
        r.x, r.y = r.x + (dock.dx or 0), r.y + (dock.dt or 0)
      end
    end
    return regions
  end

  function adapter.regions(game, state)
    for _, entry in ipairs(adapters) do
      if isA(state, entry[1]) then
        local regions = entry[2](state)
        if regions then return docked(game, state, regions), 0 end
        return
      end
    end
    -- any screen built around a Chrome.List (START menu, main menu)
    if List and type(state) == "table" and isA(state.list, List) then
      return docked(game, state, chromeList(state.list)), 0
    end
  end

  local function packScroll(p, delta)
    if p.qtyState then return delta < 0 and "up" or "down" end
    if p.submenu or p.confirm or p.message then return false end
    return scrollField(p, "index", delta, 5, call(p, "total"))
  end

  -- OPTIONS rows have two heights, so the view moves one row at a time
  local function optionsScroll(state, delta)
    local ok, shown, more = pcall(state.layout, state)
    if not ok or (delta > 0 and not more) or (delta < 0 and (state.scroll or 0) <= 0) then
      return false
    end
    state.scroll = (state.scroll or 0) + delta
    local after = state:layout()
    local first, last = after[1], after[#after]
    if first and state.index < first.index then state.index = first.index end
    if last and state.index > last.index then state.index = last.index end
    return true
  end

  function adapter.scroll(state, delta)
    if isA(state, OptionsMenu) then return optionsScroll(state, delta) end
    if isA(state, Pokegear) then return pokegearScroll(state, delta) end
    if isA(state, ManagerState) or isA(state, Menu1) or isA(state, ListMenu1)
        or isA(state, QuantityBox1) then
      return shared and shared.scroll(state, delta) or false
    end
    if isA(state, Prep1) or isA(state, Prep2) or isA(state, Prep3) or isA(state, Prep4) then
      return shared and shared.prepScroll(state, delta) or false
    end
    if isA(state, UnionList) then
      return scrollField(state, "index", delta, 4, #(state.items or {}))
    end
    if isA(state, BankOfMom) or isA(state, InitClock) then return delta < 0 and "up" or "down" end
    if isA(state, BattleTowerMenu) then
      -- its list counts upward on "up"
      return state.phase == "pick" and (delta < 0 and "up" or "down")
    end
    if isA(state, ElevatorMenu) then
      return scrollField(state, "index", delta, 4, #(state.floors or {}))
    end
    if isA(state, DecorationMenu) then
      return state.mode == "items" and scrollField(state, "index", delta, 8, #(state.rows or {}))
    end
    if isA(state, MailboxMenu) then
      if state.submenu or state.confirm or state.message then return false end
      return scrollField(state, "index", delta, 4, call(state, "count"))
    end
    if isA(state, BuenaPassword) then
      return state.mode == "prize" and scrollField(state, "index", delta, 4, call(state, "count"))
    end
    if isA(state, PokedexMenu) then
      if state.view == "area" or state.view == "unown" then
        return delta < 0 and "left" or "right"
      end
      if state.view == "entry" or state.view == "option" or state.view == "search" then
        return false
      end
      return scrollField(state, "index", delta, 7, #(state.rows or {}))
    end
    if isA(state, BoxMenu) then
      if state.phase == "submenu" or state.message then return false end
      return scrollField(state, "index", delta, 5,
        call(state, state.phase == "insert" and "insertPositions" or "total"))
    end
    if isA(state, PackMenu) then return packScroll(state, delta) end
    if isA(state, MartMenu) then
      if state.phase == "buyQuantity" or state.phase == "sellQuantity" then
        return delta < 0 and "up" or "down"
      elseif state.phase == "buy" and not state.message and not state.confirm then
        return scrollField(state, "index", delta, 4, call(state, "total"))
      elseif state.phase == "sell" and state.pack then
        return packScroll(state.pack, delta)
      end
      return false
    end
    if isA(state, ItemPcMenu) then
      if state.phase == "deposit" and state.pack then return packScroll(state.pack, delta) end
      if state.qtyState then return delta < 0 and "up" or "down" end
      if state.phase == "withdraw" or state.phase == "toss" then
        return scrollField(state, "listIndex", delta, 4, call(state, "listTotal"))
      end
      return false
    end
    if (isA(state, StartMenu) or isA(state, MainMenu)) and asking(state) then return false end
    local list = type(state) == "table" and state.list
    if List and isA(list, List) and (list.rows or 0) < #list.items then
      local n, window = #list.items, list.rows
      local new = math.max(0, math.min(n - window, (list.scroll or 0) + delta))
      if new == list.scroll then return false end
      list.scroll = new
      if list.index < new + 1 then list.index = new + 1 end
      if list.index > new + window then list.index = new + window end
      return true
    end
    return false
  end

  return adapter
end
