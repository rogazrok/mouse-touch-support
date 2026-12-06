-- Gen 3 network screens: the cable club and wireless corner (link_menu.lua),
-- the Union Room and its chat, the minigame lobby and minigames, the trade
-- menu, Mystery Gift, the Ruby / Sapphire cable lobby and the PIN pad.
return function(kit)
  local try, call, row, rows, key = kit.try, kit.call, kit.row, kit.rows, kit.key

  local function updown(delta) return delta < 0 and "up" or "down" end
  local Choice = try("src.ui.game3.choice")
  local function asking()
    if Choice and Choice.active then return kit.choiceRows() end
  end
  kit.asking = asking

  -- ---- wireless status, Direct Corner ------------------------------------
  kit.screen("wireless_status", { tap = kit.anywhere })

  local function directList(menu)
    if menu.notice or menu.frozen then return end
    if menu.view == "modes" then return menu.modes end
    if menu.view == "choose" then return menu.list end
  end
  kit.screen("direct_corner", {
    regions = function(ctx)
      local menu = ctx.mod
      if Choice and Choice.active then return kit.choiceRows() end
      if menu.notice then return end
      return kit.listRows(directList(menu), { page = "direct/" .. tostring(menu.view) })
    end,
    tap = kit.textBox,
    scroll = function(ctx, delta) return kit.listScroll(directList(ctx.mod), delta) end,
  })

  -- ---- Union Room ---------------------------------------------------------
  kit.screen("union_room", {
    regions = function(ctx)
      local room = ctx.mod
      if Choice and Choice.active then return kit.choiceRows() end
      local out = { page = "union/" .. tostring(room.mode) }
      local list = room.list
      if list then
        kit.listRows(list, out)
        for i, r in ipairs(out) do
          local select = r.select
          r.select = function()
            select()
            room.cursor = (list.scroll or 0) + i
          end
        end
        return out
      end
      -- the players of a group being gathered
      local n = math.min(5, #(room.players or {}))
      return rows(out, 8, 24, 112, 16, n, 0, function(i) room.cursor = i end)
    end,
    tap = kit.textBox,
    scroll = function(ctx, delta)
      local room = ctx.mod
      local list = room.list
      if not kit.listScroll(list, delta) then return false end
      room.cursor = (list.scroll or 0) + (list.row or 0) + 1
      return true
    end,
  })

  -- ---- Union Room chat ----------------------------------------------------
  local Chat = try("src.core.game3.link.chat")

  local function chatRows(ctx)
    if not Chat then return end
    local r = Chat.routine
    local out = { page = "chat/" .. tostring(r) .. "/" .. tostring(Chat.page) }
    if Chat.slide then return out end
    if Chat.yesNo then
      local box = Chat.yesNo
      return rows(out, box.left * 8, box.top * 8 + 1, 48, 14, 2, 0, function(i) box.cursor = i - 1 end)
    end
    if r == "switch" and Chat.swap then
      local menu = Chat.swap
      return rows(out, 8, 16, 56, 14, (Chat.SWAP_EXIT or 4) + 1, 0, function(i) menu.cursor = i - 1 end)
    end
    if r == "input_text" then return end
    if r ~= "input" and r ~= "register" then return out end
    if Chat.page == Chat.PAGE.REGISTER then
      rows(out, 0, 16, 56, 12, Chat.KB_ROWS, 0, function(i) Chat.row, Chat.col = i - 1, 0 end)
    else
      local left = Chat.page == Chat.PAGE.EMOJI and 6 or 8
      for line = 0, Chat.KB_ROWS - 1 do
        local keys = call(Chat.keyboardRow, Chat.page, line) or {}
        for col = 0, Chat.KB_COLS - 1 do
          if keys[col + 1] then
            row(out, left + col * 8, 16 + line * 12, 8, 12, function() Chat.row, Chat.col = line, col end)
          end
        end
      end
    end
    if r == "input" then
      key(out, 0, 0, 64, 16, "select") -- the keyboard's pages
      row(out, 0, 144, 40, 16, nil, { press = false, hover = false,
        activate = function() call(Chat.toggleCase) end }) -- R: A / a
      key(out, 72, 144, 128, 16, "start") -- the typed line sends it
    end
    return out
  end
  kit.screen("union_chat", {
    regions = chatRows,
    tap = function() return true end,
    scroll = function() return false end,
  })

  -- ---- minigame lobby -----------------------------------------------------
  kit.screen("minigame_lobby", {
    regions = function(ctx)
      local lobby = ctx.mod
      local out = { page = "lobby/" .. tostring(lobby.mode) }
      key(out, 0, 0, 240, 16, "b") -- the CANCEL bar
      if lobby.mode == "leader" then
        key(out, 0, 112, 240, 48, "start") -- "press START"
        return out
      end
      local top = lobby.top or 1
      local shown = math.max(0, math.min(lobby.MAX_SHOWED or 5, #(lobby.players or {}) - top + 1))
      return rows(out, 8, 24, 136, lobby.ROW_H or 16, shown, top - 1, function(i) lobby.cursor = i end)
    end,
    scroll = function(ctx, delta)
      local lobby = ctx.mod
      if lobby.mode == "leader" then return false end
      local window, total = lobby.MAX_SHOWED or 5, #(lobby.players or {})
      if total <= window then return false end
      local old = lobby.top or 1
      lobby.top = math.max(1, math.min(total - window + 1, old + delta))
      lobby.cursor = math.max(lobby.top, math.min(lobby.top + window - 1, lobby.cursor or 1))
      return lobby.top ~= old
    end,
  })

  -- ---- the minigames themselves (core/game3/minigames) --------------------
  local MG = try("src.core.game3.minigames.common")
  local function sim()
    local run = MG and MG._run
    local match = run and run.match
    return match and match.sim, run
  end
  kit.screen("minigame", {
    regions = function()
      local game, run = sim()
      if game and game.yesNo ~= nil then
        -- Berry Crush's "play again?"
        local out = { page = "again" }
        return rows(out, 168, 72, 56, 16, 2, 0, function(i) game.yesNo = i - 1 end)
      end
      if not run or run.stage == "message" then return end
      -- Dodrio Berry Picking: the three heads
      if game and game.flow == "game" and game.view then
        local out = { page = "dodrio" }
        key(out, 0, 0, 80, 160, "left")
        key(out, 80, 0, 80, 160, "up")
        key(out, 160, 0, 80, 160, "right")
        return out
      end
    end,
    tap = kit.anywhere, -- jumping and crushing are A
  })

  -- ---- trade menu (link_trade_menu.lua) -----------------------------------
  local function tradeRows(ctx)
    local menu = ctx.mod
    if (menu.fadeDir or 0) ~= 0 then return {} end
    local cb = menu.cb
    local out = { page = "trade/" .. tostring(cb) }
    local art = menu._art
    local native = art and art.native and art.manifest and art.manifest.geometry
    if cb == "main" then
      for pos = 0, 11 do
        local spot = menu.BOX_COORDS and menu.BOX_COORDS[pos]
        if spot then
          row(out, spot[1] * 8, spot[2] * 8, 56, 40, function() menu.pos = pos end)
        end
      end
      row(out, 184, 144, 56, 16, function() menu.pos = 12 end) -- CANCEL
      return out
    elseif cb == "selected" then
      local function set(i) menu.subCursor = i end
      if native then
        local p = native.actionOrigin
        return rows(out, p[1] * 8, p[2] * 8, native.actionCursorWidth * 8, 16, 2, 0, set)
      end
      return rows(out, 136, 120, 96, 16, 2, 0, set)
    elseif cb == "cancel_prompt" or cb == "confirm_prompt" then
      local function set(i) menu.yesNoCursor = i end
      if native then
        local p = native.yesNoOrigin
        return rows(out, p[1] * 8, p[2] * 8, native.yesNoCursorWidth * 8, 16, 2, 0, set)
      end
      return rows(out, 168, 106, 48, 14, 2, 0, set)
    elseif cb == "trade_canceled" then
      return
    end
    return out
  end
  kit.screen("link_trade", { regions = tradeRows, tap = kit.anywhere })

  -- ---- Mystery Gift (mystery_gift.lua), opened from the main menu ---------
  local Gift = try("src.ui.game3.mystery_gift")
  function kit.giftRows(st)
    local out = { page = "gift/" .. tostring(st.state) }
    if st.msg then return end
    if st.yesno then
      local box = st.yesno
      return rows(out, 184, 120, 48, 14, 2, 0, function(i) box.cursor = i end)
    end
    local S = Gift and Gift.STATE
    if not S then return out end
    if st.state == S.MAIN_MENU or st.state == S.GIFT_MENU then
      local x, y, w
      if st.state == S.MAIN_MENU then
        local tpl = call(Gift.threeOptionTemplate, st.rows)
        if not tpl then return out end
        x, y, w = tpl.left * 8, tpl.top * 8, tpl.width * 8
      else
        -- GIFT_SELECT_OPTIONS: a window right of the question
        x, w = 168, 64
        y = (19 - #(st.rows or {}) * 2) * 8
      end
      local visible = math.min(st.visible or #(st.rows or {}), #(st.rows or {}))
      return rows(out, x, y, w, 14, visible, st.scroll, function(i) st.cursor = i end)
    elseif st.state == S.OFFER_LIST then
      return kit.listRows(st.list, out)
    elseif st.state == S.NEWS_VIEW or st.state == S.SAVED_VIEW or st.state == S.GIFT_INPUT then
      return -- a click reads on (A)
    end
    return out
  end
  function kit.giftScroll(st, delta)
    local S = Gift and Gift.STATE
    if S and st.state == S.OFFER_LIST then return kit.listScroll(st.list, delta) end
    return updown(delta)
  end

  -- ---- Ruby / Sapphire cable lobby ---------------------------------------
  kit.screen("rs_cable_lobby", {
    regions = function(ctx)
      local lobby = ctx.mod
      local list = lobby.opts and call(lobby.rows) or {}
      local out = {}
      rows(out, 16, 64, 208, 16, math.min(6, #list), 0, function(i) lobby.cursor = i end)
      key(out, 0, 144, 120, 16, "b")
      return out
    end,
  })

  -- ---- PIN pad (pin_entry.lua) --------------------------------------------
  kit.screen("pin_entry", {
    regions = function(ctx)
      local pad = ctx.mod
      local out = {}
      for i = 1, pad.LENGTH or 4 do
        local x = (pad.CELL_X or 96) + (i - 1) * (pad.CELL_W or 16)
        local function at() pad.cursor, pad.visited[i] = i, true end
        row(out, x, (pad.ARROW_UP_Y or 48) - 4, 16, 12, at, { press = "up", hover = false })
        row(out, x, 56, 16, 28, at, { press = false })
        row(out, x, (pad.ARROW_DOWN_Y or 88) - 4, 16, 12, at, { press = "down", hover = false })
      end
      key(out, 168, 56, 24, 28, "start") -- beside the digits: done
      return out
    end,
    scroll = function(_, delta) return updown(delta) end,
  })
end
