-- Gen 3: SUMMARY, OPTION, SAVE and the trainer card, in each game's layout.
return function(kit)
  local try, call, row, rows, key = kit.try, kit.call, kit.row, kit.rows, kit.key

  local function updown(delta) return delta < 0 and "up" or "down" end

  -- the three or four page dots in the title bar: a click on one beside the
  -- open page turns towards it, as left / right do
  local function dots(out, x, w, count, open)
    for i = 0, count - 1 do
      if i ~= open then key(out, x + i * w, 0, w, 16, i > open and "right" or "left") end
    end
  end

  -- ---- SUMMARY -----------------------------------------------------------
  local function moveFilled(mon, i)
    local mv = mon and mon.moves and mon.moves[i]
    return mv ~= nil and mv ~= 0 and mv ~= ""
  end

  -- Ruby / Sapphire (rs/summary_menu.lua) keep their own state
  local function rsSummary(s)
    if s._fade or s._pageTask or s._reload or s._selectSetup ~= nil then return {} end
    local state = s._state
    local out = { page = "summary/" .. tostring(state) .. tostring(s._page) }
    local mon = s._party and s._party[s._cursor]
    if state == "notice" then
      row(out, 0, 0, 240, 160, nil) -- any button reads past it
      return out
    end
    if state == "normal" then
      dots(out, 88, 16, 4, s._page)
      if s._page == 0 then key(out, 184, 0, 56, 16, "a")
      elseif s._page >= 2 then row(out, 80, 32, 160, 64, nil) end
      return out
    end
    -- swapping: the cursor that moves is the target (_switch), the move being
    -- carried (_selected) stays; there is no 5th row to put it on
    local swapping = state == "swap"
    for i = 0, swapping and 3 or 4 do
      if i == 4 or moveFilled(mon, i + 1) then
        row(out, 80, 32 + i * 16, 160, 16, function()
          if swapping then s._switch = i else s._selected = i end
        end)
      end
    end
    return out
  end

  local function summaryRows(ctx)
    local s = ctx.mod
    if s._nativeDelegate then s = s._nativeDelegate end
    local family = kit.family()
    if family == "rs" and s._state then return rsSummary(s) end
    if s._slide and s._slide.active then return {} end
    local mon = s._party and s._party[s._cursor]
    if not mon then return end
    if s._page == s.PAGE_EGG then
      local out = { page = "egg" }
      key(out, 184, 0, 56, 16, "a")
      return out
    end
    local detail = s._page == s.PAGE_MOVES_INFO or s._mode == "select_move"
    local out = { page = "summary/" .. tostring(s._page) }
    local emerald = family == "emerald"
    if detail then
      local top, pitch, x = 18, 28, 120
      if emerald then top, pitch, x = 32, 16, 80 end
      for i = 1, 5 do
        if i == 5 or moveFilled(mon, i) then
          row(out, x, top + (i - 1) * pitch, 240 - x, pitch, function() s._moveCursor = i end)
        end
      end
      return out
    end
    if emerald then
      local skin = try("src.ui.game3.rse.summary_menu")
      dots(out, 88, 16, 4, (skin and call(skin.page, s)) or s._page)
    else
      dots(out, 100, 16, 3, s._page - s.PAGE_INFO)
    end
    if s._page == s.PAGE_INFO then
      key(out, 184, 0, 56, 16, "a") -- the CANCEL caption
    elseif s._page == s.PAGE_MOVES then
      -- A (or a click on the moves) opens them one by one
      if emerald then row(out, 80, 32, 160, 64, nil)
      else row(out, 120, 16, 120, 144, nil) end
    end
    return out
  end

  kit.screen("summary", {
    regions = summaryRows,
    scroll = function(ctx, delta)
      local s = ctx.mod
      if s._nativeDelegate then s = s._nativeDelegate end
      if kit.family() == "rs" and s._state then
        return s._state == "normal" and updown(delta)
      end
      if s._mode == "select_move" or s._page == s.PAGE_MOVES_INFO then return false end
      return updown(delta) -- the previous / next Pokémon
    end,
  })

  -- ---- OPTION ------------------------------------------------------------
  -- three modules: option_menu.lua, rse/option_menu.lua, rs/option_menu.lua
  local function optionShape(mod)
    local family = kit.family()
    if family == "emerald" then
      local st = mod._st
      local pages = st and st.pages
      return pages and pages[#pages], 40 + 1, 16, mod.VISIBLE or 7
    elseif family == "rs" then
      if mod._state ~= "input" then return end
      local d = mod._data
      local pages = mod._pages
      return pages and pages[#pages], d and d.rows[1].y or 41, 16, mod.VISIBLE or 7
    end
    local pages = mod._pages
    return pages and pages[#pages], 58, 13, 7
  end

  local function optionRows(ctx)
    local mod = ctx.mod
    local Shaders = try("src.ui.game3.shaderfx_menu")
    if Shaders and call(Shaders.isOpen) then return {} end
    local p, y, pitch, visible = optionShape(mod)
    if not p then return {} end
    local out = { page = "option/" .. tostring(p.title) }
    for slot = 1, visible do
      local i = (p.scroll or 0) + slot
      if i > #p.rows + 1 then break end
      local r = row(out, 16, y + (slot - 1) * pitch, 208, pitch, function()
        p.index, mod.cursor = i, i
      end)
      -- cartridge choices only answer left / right
      local entry = p.rows[i]
      if entry and (entry.cart or entry.native) then r.press = "right" end
    end
    return out
  end

  kit.screen("option", {
    regions = optionRows,
    scroll = function(ctx, delta)
      local p, _, _, visible = optionShape(ctx.mod)
      if not p then return false end
      return kit.scrollList(p, "index", "scroll", delta, visible, #p.rows + 1)
    end,
  })

  -- ---- SAVE (src/ui/game3/save_menu.lua) ---------------------------------
  kit.screen("save", {
    regions = function(ctx)
      local menu = ctx.mod
      local phase = menu._phase
      if phase == "saved" or phase == "save_failed" then return end
      local out = { page = "save/" .. tostring(phase) }
      if phase ~= "confirm" and phase ~= "overwrite" then return out end
      local layout = menu._layout
      local x, y, w = 168, 74, 48
      if layout == "rs" then y, w = 72, 40
      elseif layout == "rse" then y, w = 72, 40 end
      return rows(out, x, y, w, 16, 2, 0, function(i) menu.cursor = i end)
    end,
    tap = kit.textBox,
  })

  -- a card to look at: a click turns it over / puts it away
  kit.screen("trainer", { tap = kit.anywhere })
end
