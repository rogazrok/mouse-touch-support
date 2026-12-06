-- Gen 3, Emerald's own screens: the MATCH CALL popup, the Battle Pyramid bag,
-- the Battle Factory, the slot machine and the Berry Blender.
return function(kit)
  local try, row, rows, key = kit.try, kit.row, kit.rows, kit.key

  local function updown(delta) return delta < 0 and "up" or "down" end
  local function wheel(_, delta) return updown(delta) end

  -- ---- a call over the field: its box (rows 14..19) reads on --------------
  kit.screen("rse_match_call_window", { tap = kit.textBox })

  -- ---- the Battle Pyramid's bag ------------------------------------------
  local Pyramid = try("src.core.game3.rse.frontier.pyramid")
  local Items = try("src.core.game3.items_data")
  local function pyramidScroll(st, delta)
    local c = Pyramid and Pyramid.bagCursor
    if not c then return false end
    local new = math.max(0, math.min((st.count or 0) - (st.maxShown or 0), c.scroll + delta))
    if new == c.scroll then return false end
    c.scroll = new
    return true
  end
  kit.screen("rse_pyramid_bag", {
    regions = function(ctx)
      local st = ctx.mod._st
      local c = Pyramid and Pyramid.bagCursor
      if not (st and c) or (st.fade or 0) > 0 then return {} end
      local mode = st.mode
      if mode == "message" or mode == "toss_done" then return end
      local out = { page = "pyramid/" .. tostring(mode) }
      if mode == "list" or mode == "swap" then
        local function arrow(y, delta)
          row(out, 168, y, 24, 8, nil, { press = false, hover = false,
            activate = function() pyramidScroll(st, delta) end })
        end
        if c.scroll > 0 then arrow(8, -1) end
        if c.scroll + st.maxShown < st.count then arrow(145, 1) end
        return rows(out, 112, 17, 120, 16, math.min(st.maxShown, st.count - c.scroll), 0,
          function(i) c.cursor = i - 1 end)
      elseif mode == "action" then
        -- one column, or two by two: the engine's own window templates
        local Bag = ctx.mod
        local loc, item = st.location, kit.call(Bag.selectedItem)
        local acts
        if loc == "battle" then
          local info = item and Items and kit.call(Items.info, item)
          acts = (info and (tonumber(info.battleUsage) or 0) ~= 0) and #Bag.ACTIONS.battle
            or #Bag.ACTIONS.battle_cannot
        else
          acts = #(Bag.ACTIONS[loc] or Bag.ACTIONS.field)
        end
        local tpl = Bag.MENU_WIN[acts == 4 and 3 or acts]
        if not tpl then return out end
        for i = 1, acts do
          local col = acts == 4 and (i - 1) % 2 or 0
          local line = acts == 4 and math.floor((i - 1) / 2) or i - 1
          row(out, tpl[1] * 8 + col * 56, tpl[2] * 8 + 1 + line * 16, 56, 16,
            function() st.menuCursor = i end)
        end
      elseif mode == "toss" then
        row(out, 192, 136, 40, 16, nil)
      elseif mode == "toss_confirm" then
        return rows(out, 192, 120, 40, 16, 2, 0, function(i) st.yesNo = i end)
      end
      return out
    end,
    tap = kit.textBox,
    scroll = function(ctx, delta)
      local st = ctx.mod._st
      if st.mode == "toss" then return updown(delta) end
      if st.mode == "list" or st.mode == "swap" then return pyramidScroll(st, delta) end
      return false
    end,
  })

  -- ---- the Battle Factory: renting and swapping --------------------------
  local function menuRows(out, st, count, field)
    return rows(out, 176, 112, 64, 16, count, 0, function(i) st[field] = i - 1 end)
  end
  local function ball(out, x, select) row(out, x - 16, 48, 32, 40, select) end
  local function factory(extra)
    return {
      regions = function(ctx)
        local st = ctx.mod._st
        if not st then return {} end
        local out = { page = "factory/" .. tostring(st.phase) }
        if st.yesNoShown then return menuRows(out, st, 2, "yesNoCursor") end
        if st.menuShown and st.phase == "menu" then return menuRows(out, st, 3, "menuCursor") end
        if st.phase == "invalid" or st.phase == "same_species" then return end
        if st.phase == "choose" then extra(out, st) end
        return out
      end,
      tap = kit.textBox,
      scroll = function(ctx, delta)
        local st = ctx.mod._st
        if st.yesNoShown or st.menuShown then return updown(delta) end
        return false
      end,
    }
  end
  kit.screen("rse_factory_select", factory(function(out, st)
    for i, b in ipairs(st.balls or {}) do ball(out, b.x, function() st.cursor = i end) end
  end))
  kit.screen("rse_factory_swap", factory(function(out, st)
    for i = 1, math.min(3, #(st.balls or {})) do
      ball(out, st.balls[i].x, function() st.cursor = i - 1 end)
    end
    local n = #(st.actions or {})
    if st.inEnemyScreen then -- "PKMN FOR SWAP" above "CANCEL"
      row(out, 160, 120, 80, 16, function() st.cursor = 3 end)
    end
    row(out, 192, 144, 48, 16, function() st.cursor = n - 1 end)
  end))

  -- ---- the Game Corner's slot machine ------------------------------------
  local Slots = try("src.ui.game3.rse.slot_machine")
  kit.screen("rse_slot_machine", {
    regions = function()
      local screen = Slots and kit.call(Slots.active)
      if not screen then return {} end
      if screen.yesNo then
        local box = screen.yesNo
        if kit.family() ~= "rs" then return kit.sceneYesNo(box) end
        -- Ruby / Sapphire draw the box one tile down and right
        return rows({ page = "yesno" }, (box.tx + 1) * 8, (box.ty + 1) * 8, 48, 16, 2, 0,
          function(i) box.cursor = i - 1 end)
      end
      local out = { page = "slots/" .. tostring(screen.infoWindow ~= nil) }
      if screen.infoWindow then
        key(out, 0, 0, 240, 160, "b")
      else
        key(out, 0, 0, 240, 112, "a")     -- the reels: spin and stop
        key(out, 0, 112, 240, 48, "down") -- below them: bet a coin
      end
      return out
    end,
    scroll = wheel,
  })

  -- ---- the Berry Blender: A in time with the arrow, anywhere --------------
  local Blender = try("src.ui.game3.rse.berry_blender")
  kit.screen("rse_berry_blender", {
    regions = function()
      local screen = Blender and kit.call(Blender.active)
      if screen and screen.yesNo then return kit.sceneYesNo(screen.yesNo) end
      local out = { page = "blender" }
      if screen then key(out, 0, 0, 240, 160, "a") end
      return out
    end,
    scroll = wheel,
  })
end
