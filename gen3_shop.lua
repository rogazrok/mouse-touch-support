-- Gen 3 marts: shop_menu.lua (FireRed / LeafGreen), rse/shop_menu.lua
-- (Emerald) and rs/shop_menu.lua (Ruby / Sapphire). Selling inside the bag
-- is gen3_bag.lua's.
return function(kit)
  local try, call, row, rows = kit.try, kit.call, kit.row, kit.rows

  local function updown(delta) return delta < 0 and "up" or "down" end
  local Window = try("src.ui.game3.window")
  local Font = try("src.ui.game3.frlg_font")
  local RomText = try("src.core.game3.rom_text")

  -- ---- FireRed / LeafGreen -----------------------------------------------
  local function stock(shop)
    return #(shop._items or {}) + 1 -- CANCEL
  end

  local function frlg(shop)
    local mode = shop.mode
    if mode == "buy_msg" then return end
    local out = { page = "shop/" .. tostring(mode) }
    if mode == "root" then
      return rows(out, 16, 8, 96, 16, #(shop.ROOT or {}), 0, function(i) shop.cursor = i end)
    elseif mode == "buy" then
      local shown = math.max(0, math.min(6, stock(shop) - (shop.scroll or 0)))
      return rows(out, 88, 8, 144, 16, shown, shop.scroll, function(i) shop.cursor = i end)
    elseif mode == "buy_qty" then
      return kit.quantity(out, 136, 72, 96, 32)
    elseif mode == "buy_confirm" then
      return rows(out, 168, 74, 48, 16, 2, 0, function(i) shop.yesNoCursor = i end)
    end
    return out
  end

  -- ---- Hoenn: one set of states, two drawings ----------------------------
  local function menuCount(shop)
    return (shop.mode == "decor" or shop._decor) and 2 or 3
  end

  local function hoennRows(shop)
    local state = shop.state
    if state == "msg" then return end
    local rs = kit.family() == "rs"
    local out = { page = "shop/" .. tostring(state) }
    local skin = try("src.ui.game3.rse.shop_menu")
    if state == "root" then
      local ids = { "gText_ShopBuy", "gText_ShopSell", "gText_ShopQuit" }
      local count = menuCount(shop)
      local pitch, y, x, w = 16, 8, 8, 72
      if not rs then
        local widest = 0
        for _, id in ipairs(ids) do
          local label = (RomText and call(RomText.plain, id)) or "QUIT"
          widest = math.max(widest, (Font and call(Font.measure, label)) or 32)
        end
        pitch = (Window and call(Window.optionHeight)) or 16
        x, y, w = 16, 9, math.floor((widest + 15) / 8) * 8
      end
      return rows(out, x, y, w, pitch, count, 0, function(i) shop.cursor = i end)
    elseif state == "list" then
      local shown = math.max(0, math.min(8, stock(shop) - (shop.scroll or 0)))
      local h, y = 16, 16
      if not rs then
        local face = Font and Font.face and call(Font.face, { font = "narrow" })
        h, y = face and face.height or 16, 17
      end
      for r = 0, shown - 1 do
        row(out, 112, y + r * h, 120, h, function() shop.row = r end)
      end
      return out
    elseif state == "qty" then
      if rs then return kit.quantity(out, 8, 88, 96, 16) end
      local q = skin and skin.WIN and skin.WIN.qty
      return q and kit.quantity(out, q.left * 8, q.top * 8, q.width * 8, q.height * 8) or out
    elseif state == "confirm" then
      local x, y, w, pitch = 64, 72, 40, 16
      if not rs then
        local yn = skin and skin.WIN and skin.WIN.yesno
        if not yn then return out end
        pitch = (Window and call(Window.optionHeight)) or 16
        x, y, w = yn.left * 8, yn.top * 8 + 1, yn.width * 8
      end
      return rows(out, x, y, w, pitch, 2, 0, function(i) shop.yesCursor = i end)
    end
    return out
  end

  kit.screen("shop", {
    regions = function(ctx)
      local shop = ctx.mod
      if shop._fading then return {} end
      if shop._rse then return hoennRows(shop) end
      return frlg(shop)
    end,
    tap = kit.textBox,
    scroll = function(ctx, delta)
      local shop = ctx.mod
      if shop._fading then return false end
      if shop._rse then
        if shop.state == "qty" then return updown(delta) end
        if shop.state ~= "list" then return false end
        return kit.slide(shop, delta, math.min(8, stock(shop)), stock(shop))
      end
      if shop.mode == "buy_qty" then return updown(delta) end
      if shop.mode ~= "buy" then return false end
      return kit.scrollList(shop, "cursor", "scroll", delta, 6, stock(shop))
    end,
  })
end
