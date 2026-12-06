-- Gen 3 Pokédexes: FireRed / LeafGreen (src/ui/game3/pokedex.lua) and the
-- Hoenn one of Emerald, Ruby and Sapphire (rse/pokedex.lua).
return function(kit)
  local try, call, row, rows, key = kit.try, kit.call, kit.row, kit.rows, kit.key

  local function updown(delta) return delta < 0 and "up" or "down" end

  -- ---- FireRed / LeafGreen ------------------------------------------------
  local Data = try("src.core.game3.pokedex_data")

  local function orderList(dex)
    local list = Data and call(Data.getOrderList, dex.currentOrder, dex._dex)
    return list or {}
  end

  -- habitat pages: where each Pokémon's picture stands, by how many share it
  local HABITAT = {
    { { 88, 24 } },
    { { 24, 24 }, { 144, 72 } },
    { { 8, 16 }, { 88, 72 }, { 168, 24 } },
    { { 0, 16 }, { 56, 80 }, { 120, 80 }, { 176, 16 } },
  }

  local function habitat(dex)
    local pages = Data and call(Data.getUnlockedCategoryPages, dex.currentCategory, dex._dex)
    if not pages then return 1, 1 end
    local page = pages[dex.categoryPage or 1]
    local mons = page and page.mons or {}
    return math.max(1, math.min(4, #mons)), math.max(1, #pages)
  end

  local function frlg(ctx)
    local dex = ctx.mod
    local screen = dex.screen
    if screen == "registration" then return end
    local out = { page = "dex/" .. tostring(screen) }
    if screen == "mode_select" then
      local scroll = dex.modeScroll or 0
      for r = 1, 9 do
        local i = r + scroll
        local mode = dex.MODES[i]
        if not mode then break end
        if not mode.isHeader and mode.unlocked ~= false then
          row(out, 8, 16 + (r - 1) * 14, 152, 14, function() dex.modeCursor = i end)
        end
      end
      return out
    elseif screen == "ordered_list" then
      local total = #orderList(dex)
      local shown = math.max(0, math.min(9, total - (dex.listScroll or 0)))
      return rows(out, 16, 16, 216, 14, shown, dex.listScroll, function(i)
        dex.listCursor, dex.cursor = i, i
      end)
    elseif screen == "category_grid" then
      local count, pages = habitat(dex)
      -- the side arrows turn the page, as left / right at its ends do. They come
      -- first: the picture of the third Pokemon reaches over the right one
      if (dex.categoryPage or 1) > 1 then
        row(out, 0, 68, 16, 28, function() dex.categorySlot = 1 end, { press = "left", hover = false })
      end
      if (dex.categoryPage or 1) < pages then
        row(out, 220, 68, 20, 28, function() dex.categorySlot = count end, { press = "right", hover = false })
      end
      for slot, spot in ipairs(HABITAT[count]) do
        row(out, spot[1], spot[2], 64, 64, function() dex.categorySlot = slot end)
      end
      return out
    elseif screen == "data" then
      key(out, 0, 144, 80, 16, "start") -- CRY
      -- the two captions swap their buttons between the pages
      if dex.dataPage == 2 then
        key(out, 120, 144, 44, 16, "a")  -- A CANCEL
        key(out, 164, 144, 76, 16, "b")  -- B PREVIOUS DATA
      else
        key(out, 140, 144, 56, 16, "a")  -- A NEXT DATA
        key(out, 196, 144, 44, 16, "b")  -- B CANCEL
      end
      return out
    end
    return out
  end

  kit.screen("pokedex", {
    regions = frlg,
    tap = function(ctx) return ctx.mod.screen == "registration" end,
    scroll = function(ctx, delta)
      local dex = ctx.mod
      local screen = dex.screen
      if screen == "mode_select" then
        return kit.scrollList(dex, "modeCursor", "modeScroll", delta, 9, #(dex.MODES or {}))
      elseif screen == "ordered_list" then
        local moved = kit.scrollList(dex, "listCursor", "listScroll", delta, 9, #orderList(dex))
        if moved then dex.cursor = dex.listCursor end
        return moved
      elseif screen == "data" then
        return updown(delta) -- the previous / next Pokémon
      elseif screen == "category_grid" then
        return delta < 0 and "left" or "right"
      end
      return false
    end,
  })

  -- ---- Hoenn --------------------------------------------------------------
  local function view(ctx) return ctx.mod._s end

  local function hoenn(ctx)
    local s = view(ctx)
    if not s then return end
    if s.pal and call(s.pal.fadeActive, s.pal) then return {} end
    local Dex = try("src.ui.game3.rse.pokedex")
    if not Dex then return end
    local PAGE, TOPBAR, SEARCH = Dex.PAGE, Dex.TOPBAR, Dex.SEARCH
    local page = s.page
    -- the page, not the step the screen is in: the step changes by itself,
    -- and each change would make the pointer "arrive" again and drop clicks
    local out = { page = "hdex/" .. tostring(page) .. (s.menuIsOpen and "/menu" or "") }
    if page == PAGE.CAUGHT then return end
    if page == PAGE.MAIN or page == PAGE.SEARCH_RESULTS then
      if s.menuIsOpen then
        if s.fn ~= "startMenu" then return out end
        local results = page == PAGE.SEARCH_RESULTS
        return rows(out, 132, results and 72 or 88, 104, 16, results and 5 or 4, 0,
          function(i) s.menuCursorPos = i - 1 end)
      end
      -- the list turns about its middle: the chosen name opens, the ones
      -- above and below step towards themselves
      key(out, 136, 72, 96, 16, "a")
      key(out, 136, 16, 96, 56, "up")
      key(out, 136, 88, 96, 56, "down")
      if kit.family() == "rs" then -- the same captions stand lower
        key(out, 0, 122, 64, 18, "start")
        key(out, 0, 140, 70, 20, "select")
      else
        key(out, 0, 112, 60, 16, "start")  -- MENU
        key(out, 0, 136, 64, 16, "select") -- SEARCH
      end
      return out
    elseif page == PAGE.INFO then
      local x, w = 12, 56
      if kit.family() == "rs" then x, w = 8, 40 end
      for i = 0, 3 do
        row(out, x + i * w, 0, w, 16, function() s.selectedScreen = i end, { hover = false })
      end
      return out
    elseif page == PAGE.AREA or page == PAGE.CRY or page == PAGE.SIZE then
      -- the tabs on top are reached with the keys the game gives them, so its
      -- own sounds play (the "no" for a SIZE the Pokemon has none of)
      if kit.family() ~= "rs" then
        local List = try("src.ui.game3.rse.pokedex_list")
        local SceneKit = try("src.ui.game3.rse.scene_kit")
        local function owned()
          local item = List and call(List.item, s.list, s.selected)
          if type(item) == "table" and item.owned ~= nil then return item.owned and true or false end
        end
        -- is the page waiting for a key (no fade, not mid-transition)?
        local function ready()
          if s.pal and call(s.pal.fadeActive, s.pal) then return false end
          if s.page == PAGE.AREA then return s.fn == "areaInput" and s.area and s.area.inputState == 1 end
          if s.page == PAGE.CRY then return s.fn == "cryInput" end
          return s.fn == "sizeInput"
        end
        for i, target in ipairs({ PAGE.AREA, PAGE.CRY, PAGE.SIZE }) do
          local pressed, from
          row(out, 12 + (i - 1) * 56, 0, 48, 16, nil, { press = false, hover = false, walk = function()
            if s.page == target then return nil end
            if target == PAGE.SIZE and not pressed and owned() == false then
              -- nothing to compare: the game's refusal, at once
              if SceneKit then call(SceneKit.playSe, "SE_FAILURE") end
              return nil
            end
            if pressed then
              -- AREA <-> SIZE goes by way of CRY in the game: while the middle
              -- page is only being loaded, load the far one instead
              if s.fn == "loadCry" and s.state == 0 and target ~= PAGE.CRY then
                s.fn = target == PAGE.SIZE and "loadSize" or "loadArea"
                return nil
              end
              if not ready() then return false, 1 end
              if s.page == from then return nil end -- it did not move: refused
              pressed = false                        -- arrived in the middle: go on
            end
            if not ready() then return false, 1 end
            pressed, from = true, s.page
            return target > s.page and "right" or "left", 1
          end })
        end
        key(out, 184, 0, 56, 16, "b") -- B CANCEL
      end
      if page == PAGE.CRY then row(out, 0, 16, 240, 144, nil) end -- A plays the cry
      return out
    elseif page == PAGE.SEARCH then
      local q = s.searchState
      if not q then return out end
      -- the search has run: the result message waits for A, anywhere
      if s.fn == "searchDone" then
        row(out, 0, 0, 240, 160, nil)
        return out
      end
      if s.fn == "startSearch" or s.fn == "waitSearch" then return out end
      -- Every click goes through the game's own keys (so its highlight, its
      -- description box and its sounds all follow) and ends with A: one click
      -- on a row picks it and opens it. The walkers press a key every few
      -- steps and give up when a key did not move anything.
      local function barWalk(target, open)
        local done
        return function()
          if done or q.phase ~= "topbar" then return nil end
          if q.topBar == target then
            done = true
            if open then return "a", 3 end
            return nil
          end
          return q.topBar < target and "right" or "left", 3
        end
      end
      local function typeRow(i) return i == SEARCH.TYPE_RIGHT and SEARCH.TYPE_LEFT or i end
      -- open = true: end with A (a click); false: only the highlight goes there
      local function itemWalk(target, open)
        local done, lastKey, lastItem
        return function()
          if done then return nil end
          if q.phase == "topbar" then
            -- the top bar first: SEARCH holds the first rows, SHIFT the last
            local want = target <= SEARCH.TYPE_RIGHT and TOPBAR.SEARCH or TOPBAR.SHIFT
            if q.topBar == want then return "a", 3 end
            return q.topBar < want and "right" or "left", 3
          elseif q.phase == "menu" then
            if q.menuItem == target then
              done = true
              if open then return "a", 3 end
              return nil
            end
            if lastKey and lastItem == q.menuItem then return nil end -- it did not move
            local cur, want = typeRow(q.menuItem), typeRow(target)
            local key
            if cur == want then key = target > q.menuItem and "right" or "left"
            else key = want > cur and "down" or "up" end
            lastKey, lastItem = key, q.menuItem
            return key, 3
          end
          return nil
        end
      end
      local function slotWalk(i, open)
        local done, last
        return function()
          if done or not q.paramBox then return nil end
          local cur = q.cursor[q.menuItem] or 0
          if cur == i then
            done = true
            if open then return "a", 3 end
            return nil
          end
          if last == cur then return nil end
          last = cur
          return i > cur and "down" or "up", 3
        end
      end
      -- a click walks and presses A; pointing alone walks the highlight there
      local function walkRow(x, y, w, h, make)
        row(out, x, y, w, h, nil, { press = false, hover = false, walk = make(true), hoverWalk = make(false) })
      end
      if q.paramBox then
        for i = 0, 5 do walkRow(142, 9 + i * 16, 98, 16, function(open) return slotWalk(i, open) end) end
        return out
      end
      if q.phase == "topbar" then
        for i, x in ipairs({ 4, 52, 100 }) do walkRow(x, 0, 32, 16, function(open) return barWalk(i - 1, open) end) end
      end
      -- the rows only answer once SEARCH / SHIFT has been opened: until then
      -- the three tabs on top are the whole menu
      if q.phase == "menu" then
        local function item(x, y, wide, id) walkRow(x, y, wide, 16, function(open) return itemWalk(id, open) end) end
        item(4, 16, 128, SEARCH.NAME)
        item(4, 32, 128, SEARCH.COLOR)
        item(4, 48, 80, SEARCH.TYPE_LEFT)
        item(92, 48, 40, SEARCH.TYPE_RIGHT)
        item(4, 64, 128, SEARCH.ORDER)
        if s.nationalEnabled then
          item(4, 80, 128, SEARCH.MODE)
          item(4, 96, 32, SEARCH.OK)
        else
          item(4, 80, 32, SEARCH.OK)
        end
      end
      return out
    end
    return out
  end

  kit.screen("rse_pokedex", {
    regions = hoenn,
    tap = function(ctx)
      local s = view(ctx)
      return s and s.caught and true or false
    end,
    scroll = function(ctx, delta)
      local s = view(ctx)
      local Dex = s and try("src.ui.game3.rse.pokedex")
      if not Dex then return false end
      if s.page == Dex.PAGE.AREA or s.page == Dex.PAGE.CRY or s.page == Dex.PAGE.SIZE then
        return delta < 0 and "left" or "right"
      end
      return updown(delta)
    end,
  })
end
