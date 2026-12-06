-- Gen 3 PCs: the top menus (pc_menu.lua, rse/player_pc.lua), the item PC
-- (item_pc.lua, rse/item_storage.lua) and the mailboxes.
return function(kit)
  local try, call, row, rows = kit.try, kit.call, kit.row, kit.rows

  local Window = try("src.ui.game3.window")
  local Font = try("src.ui.game3.frlg_font")
  local RomText = try("src.core.game3.rom_text")
  local Profile = try("src.core.game3.profile")

  local function updown(delta) return delta < 0 and "up" or "down" end
  local function pitch() return (Window and call(Window.optionHeight)) or 15 end

  -- a list kept as a window position (scroll) plus a cursor row inside it
  local function slide(obj, delta, shown, total)
    local old = obj.scroll or 0
    local new = math.max(0, math.min(math.max(0, total - shown), old + delta))
    if new == old then return false end
    obj.scroll = new
    return true
  end
  kit.slide = slide

  -- ---- PC top menus ------------------------------------------------------
  local function hoenn(pc)
    return Profile and call(Profile.family, pc._session) == "rse"
  end

  -- rse/player_pc.lua draw_menu: a window as wide as its longest label
  local function fitted(out, labels, set)
    local widest = 0
    for _, label in ipairs(labels) do
      widest = math.max(widest, (Font and call(Font.measure, label)) or #label * 6)
    end
    return rows(out, 8, 9, math.floor((widest + 15) / 8) * 8, pitch(), #labels, 0, set)
  end

  local STORAGE = { item_storage = "gText_ItemStorage", mailbox = "gText_Mailbox",
    decoration = "gText_Decoration", turn_off = "gText_TurnOff" }

  local function pcRows(ctx)
    local pc = ctx.mod
    local mode = pc.mode
    if mode == "msg" or mode == "rse_msg" then return end
    local out = { page = "pc/" .. tostring(mode) }
    local function set(i) pc.cursor = i end
    if mode == "storage_menu" then
      local options = call(pc._storageOptions) or {}
      return rows(out, 8, 8, 128, 16, #options, 0, function(i)
        pc.cursor, pc.storageCursor = i, i
        pc._status = options[i] and options[i].desc
      end)
    end
    if hoenn(pc) then
      local Player = try("src.ui.game3.rse.player_pc")
      local labels = {}
      if mode == "root" then
        for i, e in ipairs(call(pc._rootEntries) or {}) do labels[i] = e.label end
        return fitted(out, labels, set)
      elseif mode == "player_pc" and Player then
        for i, id in ipairs(call(Player.topOrder, pc) or {}) do
          labels[i] = (RomText and call(RomText.plain, STORAGE[id])) or id
        end
        return fitted(out, labels, set)
      elseif mode == "item_storage" then
        for i, id in ipairs({ "gText_WithdrawItem", "gText_DepositItem", "gText_TossItem", "gText_Cancel" }) do
          labels[i] = (RomText and call(RomText.plain, id)) or id
        end
        return fitted(out, labels, function(i)
          pc.cursor = i
          local name = "sItemStorage_OptionDescriptions"
          local text = RomText and call(RomText.key, name, i - 1)
          if text then pc._status = call(RomText.plain, text) or pc._status end
        end)
      end
      return out
    end
    if mode == "root" then
      return rows(out, 8, 8, 112, 16, #(call(pc._rootEntries) or {}), 0, set)
    elseif mode == "player_pc" then
      return rows(out, 8, 8, 104, 16, #(pc.TOP_ACTIONS or {}), 0, set)
    elseif mode == "item_storage" then
      return rows(out, 8, 8, 112, 16, #(pc.ITEM_STORAGE_ACTIONS or {}), 0, set)
    end
    return out
  end
  kit.screen("pc_menu", { regions = pcRows, tap = kit.textBox })

  -- ---- FireRed / LeafGreen item PC (src/ui/game3/item_pc.lua) ------------
  local function pcItems(session)
    local Storage = try("src.core.game3.storage")
    local box = Storage and call(Storage.ensure, session)
    return box and box.items or {}
  end

  local function itemPcRows(ctx)
    local pc = ctx.mod
    if pc._fx then return {} end
    local mode = pc.mode
    local out = { page = "itempc/" .. tostring(mode) }
    local total = #pcItems(pc._session) + 1
    local shown = math.min(6, total)
    if mode == "list" or mode == "move" then
      for i = 0, shown - 1 do
        if (pc.scroll or 0) + i < total then
          row(out, 56, 8 + i * 16, 176, 16, function() pc.row = i end)
        end
      end
      return out
    elseif mode == "submenu" then
      return rows(out, 176, 106, 56, 16, 3, 0, function(i) pc.subCursor = i end)
    elseif mode == "qty" then
      return kit.quantity(out, 192, 120, 40, 32)
    elseif mode == "result" or mode == "msg" then
      return
    end
    return out
  end
  kit.screen("item_pc", {
    regions = itemPcRows,
    tap = kit.textBox,
    scroll = function(ctx, delta)
      local pc = ctx.mod
      if pc.mode == "qty" then return updown(delta) end
      if pc.mode ~= "list" or pc._fx then return false end
      local total = #pcItems(pc._session) + 1
      return slide(pc, delta, math.min(6, total), total)
    end,
  })

  -- ---- Hoenn item storage (src/ui/game3/rse/item_storage.lua) ------------
  local function storageHeight()
    if kit.family() == "rs" then return 16 end
    local face = Font and Font.face and call(Font.face, { font = "narrow" })
    return face and face.height or 16
  end
  local function storageRows(ctx)
    local s = ctx.mod
    local state = s.state
    local out = { page = "storage/" .. tostring(state) }
    local total = #pcItems(s._session) + 1
    local shown = math.min(8, total)
    local win = (kit.family() == "rs" and s.WIN_RS) or s.WIN
    if state == "list" or state == "swap" then
      local h = storageHeight()
      for i = 0, shown - 1 do
        row(out, 128, 16 + i * h, 104, h, function() s.row = i end)
      end
      return out
    elseif state == "quantity" then
      local q = win.quantity
      return kit.quantity(out, q.left * 8, q.top * 8, q.width * 8, q.height * 8)
    elseif state == "yesno" then
      local yn, h = win.yesno, pitch()
      return rows(out, yn.left * 8, yn.top * 8 + 1, yn.width * 8, h, 2, 0,
        function(i) s.yesCursor = i end)
    elseif state == "remove" or state == "error" then
      return
    end
    return out
  end
  kit.screen("rse_item_storage", {
    regions = storageRows,
    tap = kit.within(0, 104, 120, 56),
    scroll = function(ctx, delta)
      local s = ctx.mod
      if s.state == "quantity" then return updown(delta) end
      if s.state ~= "list" then return false end
      local total = #pcItems(s._session) + 1
      return slide(s, delta, math.min(8, total), total)
    end,
  })

  -- ---- mailboxes ---------------------------------------------------------
  local function mailTotal(mod)
    local n = mod.countFor and call(mod.countFor, mod._session) or call(mod.count)
    return (tonumber(n) or 0) + 1
  end
  local function mailRows(rse)
    return function(ctx)
      local box = ctx.mod
      if (box._fadeDir or 0) ~= 0 then return {} end
      local state = box.state
      if state == "message" or state == "confirm_msg" then return end
      local out = { page = "mail/" .. tostring(state) }
      local total = mailTotal(box)
      local shown = math.min(8, total)
      local h = rse and pitch() or 16
      if state == "list" then
        local x, y, w = 152, 17, 80
        if rse then x, y, w = 168, 16, 64 end
        for i = 0, shown - 1 do
          row(out, x, y + i * h, w, h, function() box.row = i end)
        end
      elseif state == "options" then
        rows(out, 8, rse and 9 or 10, rse and 88 or 120, h, 4, 0, function(i) box.optCursor = i end)
      elseif state == "confirm" then
        rows(out, 168, rse and 73 or 74, rse and 40 or 48, h, 2, 0, function(i) box.yesCursor = i end)
      end
      return out
    end
  end
  local function mailScroll(ctx, delta)
    local box = ctx.mod
    if box.state ~= "list" then return false end
    local total = mailTotal(box)
    return slide(box, delta, math.min(8, total), total)
  end
  kit.screen("mailbox", { regions = mailRows(false), tap = kit.textBox, scroll = mailScroll })
  kit.screen("rse_mailbox", { regions = mailRows(true), tap = kit.textBox, scroll = mailScroll })
end
