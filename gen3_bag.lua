-- Gen 3 BAG: FireRed / LeafGreen (src/ui/game3/bag_menu.lua), Emerald
-- (rse/bag_menu.lua) and Ruby / Sapphire (rs/bag_menu.lua) share the module
-- and its modes; only the drawing differs. Also the selling dialogue
-- (sell_flow.lua) that opens inside it.
return function(kit)
  local try, call, row, rows, key = kit.try, kit.call, kit.row, kit.rows, kit.key

  local function updown(delta) return delta < 0 and "up" or "down" end

  -- a quantity window: click = OK, the wheel counts
  local function quantity(out, x, y, w, h)
    row(out, x, y, w, h, nil)
    return out
  end
  kit.quantity = quantity

  -- src/ui/game3/sell_flow.lua; nil = a message waiting for a button
  function kit.sellRows(flow)
    if not flow then return end
    local out = { page = "sell/" .. tostring(flow.state) }
    if kit.family() == "rs" then
      if flow.state == "qty" then return quantity(out, 8, 88, 96, 16) end
      if flow.state == "confirm" then
        return rows(out, 64, 64, 40, 16, 2, 0, function(i) flow.yesNo = i end)
      end
      return
    end
    if flow.state == "qty" then
      if kit.family() == "emerald" then
        local Shop = try("src.ui.game3.rse.shop_menu")
        local q = Shop and Shop.WIN and Shop.WIN.qty
        return q and quantity(out, q.left * 8, q.top * 8, q.width * 8, q.height * 8) or out
      end
      return quantity(out, 136, 72, 96, 32)
    elseif flow.state == "confirm" then
      local x, y, w, pitch = 168, 74, 48, 15
      if kit.family() == "emerald" then
        local Shop = try("src.ui.game3.rse.shop_menu")
        local yn = Shop and Shop.WIN and Shop.WIN.yesno
        if yn then x, y, w = yn.left * 8, yn.top * 8 + 1, yn.width * 8 end
      end
      return rows(out, x, y, w, pitch, 2, 0, function(i) flow.yesNo = i end)
    end
    -- "cant" and "done" are messages waiting for a button
    if flow.state == "cant" or flow.state == "done" then return end
    return out
  end

  -- the list's window: x, first y, width, rows shown, and whether CLOSE ends it
  local LIST = {
    frlg = { x = 88, y = 8, w = 144 },
    emerald = { x = 112, y = 16, w = 120, shown = 8 },
    rs = { x = 112, y = 16, w = 120, shown = 8 },
  }
  local function listShape(bag)
    local family = kit.family()
    local g = LIST[family]
    local total = #(call(bag.list) or {})
    if not (family == "rs" and bag._location == "blender") then total = total + 1 end
    local shown = g.shown or 6
    return g, total, math.min(shown, total)
  end

  local function listRows(bag, out)
    local g, total, shown = listShape(bag)
    shown = math.max(0, math.min(shown, total - (bag.scroll or 0)))
    return rows(out, g.x, g.y, g.w, 16, shown, bag.scroll, function(i) bag.cursor = i end)
  end

  -- the pocket arrows are keys; the scroll arrows move the view
  local function arrows(bag, out)
    local family = kit.family()
    local g, total, shown = listShape(bag)
    local y = ({ frlg = 64, emerald = 8, rs = 80 })[family]
    if bag._location ~= "itempc" and bag._location ~= "berry_tree" and bag._location ~= "blender" then
      local x1, x2 = 0, 64
      if family ~= "frlg" then x1, x2 = 20, 92 end
      key(out, x1, y, 16, 16, "left")
      key(out, x2, y, 16, 16, "right")
    end
    local up, down = 0, 96
    local x
    if family == "frlg" then x = 152 else x, up, down = 164, 4, 144 end
    local function arrow(top, delta)
      row(out, x, top, 16, family == "frlg" and 16 or 12, nil, { press = false, hover = false,
        activate = function() kit.scrollList(bag, "cursor", "scroll", delta, shown, total) end })
    end
    if total > shown then arrow(up, -1) arrow(down, 1) end
    return out
  end

  -- ---- a click on a part of the bag picture opens that pocket -------------
  -- { pocket id, x, y, w, h }, measured on the drawn bags: the boy's and the
  -- girl's are shaped differently. Ruby / Sapphire draw Emerald's bags 10
  -- left and 26 up
  local PICTURE = {
    frlg = {
      male = { { "ITEMS", 12, 62, 14, 30 }, { "KEY_ITEMS", 23, 36, 38, 30 },
        { "POKE_BALLS", 53, 62, 14, 30 } },
      female = { { "ITEMS", 16, 70, 12, 26 }, { "KEY_ITEMS", 28, 56, 25, 34 },
        { "POKE_BALLS", 53, 70, 13, 26 } },
    },
    emerald = {
      male = { { "ITEMS", 38, 70, 16, 26 }, { "POKE_BALLS", 54, 76, 26, 20 },
        { "TM_CASE", 80, 76, 18, 20 }, { "BERRY_POUCH", 80, 62, 16, 14 },
        { "KEY_ITEMS", 52, 36, 40, 30 } },
      female = { { "TM_CASE", 38, 60, 12, 34 }, { "ITEMS", 50, 66, 18, 28 },
        { "POKE_BALLS", 68, 66, 19, 28 }, { "BERRY_POUCH", 87, 60, 11, 34 },
        { "KEY_ITEMS", 50, 48, 37, 18 } },
    },
  }
  local ItemsData = try("src.core.game3.items_data")
  local Screens = try("src.ui.game3.screens")

  local function female(bag)
    local s = bag._session
    return s and (s.gender == 1 or s.gender == "female" or s.playerGender == 1) or false
  end

  -- Straight to the pocket: the game's own left / right, handed to the bag all
  -- at once, so the pockets in between are never drawn. Each pocket keeps its
  -- remembered cursor, as when turned by hand
  local function open(bag, to)
    local order = ItemsData.BAG_POCKET_ORDER
    for _ = 1, #order do
      local at = bag.pocketIdx
      if at == to or bag.mode ~= "list" then return end
      local button = to > at and "right" or "left"
      if kit.family() ~= "frlg" then -- Hoenn's pockets go round
        button = (to - at) % #order <= #order / 2 and "right" or "left"
      end
      call(Screens and Screens.handleInput, "bag", bag, {
        wasPressed = function(_, b) return b == button end,
        isDown = function() return false end,
      }, bag._session)
    end
  end

  local function picture(bag, out)
    local family = kit.family()
    local shapes = PICTURE[family == "rs" and "emerald" or family]
    local dx, dy = 0, 0
    if family == "rs" then dx, dy = -10, -26 end
    local order = ItemsData and ItemsData.BAG_POCKET_ORDER or {}
    for _, z in ipairs(shapes[female(bag) and "female" or "male"]) do
      for i, id in ipairs(order) do
        if id == z[1] then
          row(out, z[2] + dx, z[3] + dy, z[4], z[5], nil,
            { press = false, hover = false, activate = function() open(bag, i) end })
        end
      end
    end
  end

  local function actionRows(bag, out)
    local family = kit.family()
    if family == "emerald" then
      local skin = try("src.ui.game3.rse.bag_menu")
      local st = skin and skin._st
      local g = st and st.grid
      if not g then return out end
      -- drawGrid's window
      local w
      if g.cols == 1 then
        w = #g.cells <= 1 and { 22, 17 } or { 22, 15 }
        if #g.cells > 2 then w = { 22, 19 - #g.cells * 2 } end
      else
        w = g.rows <= 2 and { 15, 15 } or { 15, 13 }
      end
      for i, c in ipairs(g.cells) do
        if c then
          local col, r = (i - 1) % g.cols, math.floor((i - 1) / g.cols)
          row(out, w[1] * 8 + col * 56, w[2] * 8 + r * 16, g.cols == 1 and 56 or 56, 16,
            function() st.gridPos, bag.actionCursor = i - 1, c.idx end)
        end
      end
      return out
    elseif family == "rs" then
      local skin = try("src.ui.game3.rs.bag_menu")
      local st = bag._rsBag
      local g = skin and call(skin.grid, bag, (call(bag.list) or {})[bag.cursor])
      if not (g and st) then return out end
      local top = g.cols == 1 and (g.rows == 1 and 9 or 7) or (g.rows == 3 and 5 or 7)
      local left = g.left or (g.cols == 1 and 6 or 0)
      for i, action in ipairs(g.cells) do
        if action then
          local col, r = math.floor((i - 1) / g.rows), (i - 1) % g.rows
          row(out, (left + 1 + col * 6) * 8, (top + 1 + r * 2) * 8,
            call(skin.cursorWidth, bag, g, i) or 48, 16, function() st.gridPos = i end)
        end
      end
      return out
    end
    local n = #(bag.ACTIONS or {})
    return rows(out, 176, (19 - n * 2) * 8, 56, 16, n, 0, function(i) bag.actionCursor = i end)
  end

  local function bagRegions(ctx)
    local bag = ctx.mod
    -- opening, closing and pocket switches take no input
    if bag._open or bag._exit or bag._pokedude or bag._statBoost then return {} end
    local mode = bag.mode
    local out = { page = "bag/" .. tostring(mode) }
    local family = kit.family()
    if mode == "list" or mode == "move" then
      -- the arrows sit over the list's edge, so they answer first
      if mode == "list" then
        arrows(bag, out)
        -- the item PC and the berry screens have no pockets to turn
        local where = bag._location
        if where ~= "itempc" and where ~= "berry_tree" and where ~= "blender" then
          picture(bag, out)
        end
      end
      return listRows(bag, out)
    elseif mode == "action" then
      return actionRows(bag, out)
    elseif mode == "toss" or mode == "deposit" then
      if family == "emerald" then return quantity(out, 192, 136, 40, 16) end
      if family == "rs" then return quantity(out, 56, 72, 56, 24) end
      return quantity(out, 192, 120, 40, 32)
    elseif mode == "toss_confirm" then
      local x, y, w = 184, 120, 48
      if family == "emerald" then x, y, w = 192, 120, 40 end
      if family == "rs" then x, y, w = 64, 64, 40 end
      return rows(out, x, y, w, 16, 2, 0, function(i) bag.yesNoCursor = i end)
    elseif mode == "sell" then
      return kit.sellRows(bag._sell)
    elseif mode == "message" or mode == "deposit_done" or mode == "toss_done" then
      return
    end
    return out
  end

  kit.screen("bag", {
    regions = bagRegions,
    tap = function(ctx, cx, cy)
      -- Ruby / Sapphire print these beside the bag, not in the bottom box
      if kit.family() ~= "frlg" and ctx.mod.mode == "toss_done" then
        return cx < 112 and cy >= 104
      end
      return kit.textBox(ctx, cx, cy)
    end,
    scroll = function(ctx, delta)
      local bag = ctx.mod
      local mode = bag.mode
      if mode == "toss" or mode == "deposit" then return updown(delta) end
      if mode == "sell" and bag._sell then
        return bag._sell.state == "qty" and updown(delta)
      end
      if mode ~= "list" then return false end
      local _, total, shown = listShape(bag)
      return kit.scrollList(bag, "cursor", "scroll", delta, shown, total)
    end,
  })
end
