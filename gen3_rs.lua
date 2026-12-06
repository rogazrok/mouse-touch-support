-- Gen 3: the screens only Ruby / Sapphire have: the word editors (profile and
-- other phrases, mail, the trendy phrase), their PokeNav, their Berry Blender.
return function(kit)
  local try, call, row, rows, key = kit.try, kit.call, kit.row, kit.rows, kit.key

  local function updown(delta) return delta < 0 and "up" or "down" end
  local function wheel(_, delta) return updown(delta) end
  local function arrow(out, x, y, w, h, move)
    row(out, x, y, w, h, nil, { press = false, hover = false, activate = move })
  end

  -- ---- the three word editors: one machine, three layouts ------------------
  local function lines(C, list) return math.ceil(#list / 2) end
  local function slide(C, state, list, delta)
    local top = math.max(0, math.min(lines(C, list) - 4, state.top + delta))
    if top == state.top then return false end
    state.top = top
    state.row = math.max(top, math.min(top + 3, state.row))
    return true
  end
  local function picker(C, out, state, list, x, w, set)
    local total = lines(C, list)
    local at = x == 16 and 84 or 104 -- the groups' arrows stand further left
    if state.top > 0 then arrow(out, at, 78, 32, 10, function() slide(C, state, list, -1) end) end
    if state.top < total - 4 then
      arrow(out, at, 150, 32, 10, function() slide(C, state, list, 1) end)
    end
    for r = state.top, math.min(total - 1, state.top + 3) do
      for c = 0, 1 do
        if list[r * 2 + c + 1] then
          row(out, x + c * 88, 88 + (r - state.top) * 16, w, 16, function() set(r, c) end)
        end
      end
    end
    return out
  end
  -- layout(C) -> word slots { x, y, w, row, col }, the footer's row and rects
  local function editor(layout)
    return {
      regions = function(ctx)
        local C = ctx.mod
        if C._state ~= "input" or C._transition or C._scroll then return {} end
        local ask = C._confirm
        if ask then
          local k = ask.kind
          if k ~= "save" and k ~= "cancel" and k ~= "delete" and k ~= "discard" then return end
          return rows({ page = "words/ask/" .. k }, 192, 72, 40, 16, 2, 0,
            function(i) ask.cursor = i - 1 end)
        end
        local view = C._view
        local out = { page = "words/" .. tostring(view) }
        if view == "phrase" then
          local slots, footer, buttons = layout(C)
          local function at(line, col)
            return function() C.row, C.col = line, col end
          end
          for _, s in ipairs(slots) do row(out, s.x, s.y, s.w, 16, at(s.row, s.col)) end
          for i, b in ipairs(buttons) do row(out, b.x, b.y, b.w, 16, at(footer, i - 1)) end
        elseif view == "groups" then
          local g = C._group
          local function side(i) -- the column of switches on the right
            return function() g.sidebar, g.row = true, i end
          end
          for i = 0, 2 do row(out, 200, 88 + i * 16, 40, 16, side(i)) end
          if not g.alpha then
            picker(C, out, g, C.groups, 16, 88, function(r, c) g.sidebar, g.row, g.col = false, r, c end)
          else
            for r, xs in ipairs((C._man or {}).alphabetCursorX or {}) do
              for i, tx in ipairs(xs) do
                local x, w = tx * 8 + 25, 12
                if r == 1 and i == 7 then x, w = 135, 56 end
                row(out, x, 88 + (r - 1) * 16, w, 16,
                  function() g.sidebar, g.row, g.col = false, r - 1, i - 1 end)
              end
            end
          end
        elseif view == "words" then
          local w = C._word
          picker(C, out, w, C._list, 40, 88, function(r, c) w.row, w.col = r, c end)
        end
        return out
      end,
      tap = kit.textBox,
      scroll = function(ctx, delta)
        local C = ctx.mod
        if C._state ~= "input" or C._transition or C._scroll then return false end
        if C._confirm then return updown(delta) end
        if C._view == "words" then return slide(C, C._word, C._list, delta) end
        if C._view == "groups" and not C._group.alpha then
          return slide(C, C._group, C.groups, delta)
        end
        return false
      end,
    }
  end
  -- slots from the pens the editor prints its words at
  local function penned(C, count, columns, lineCount)
    local man = C._man or {}
    local slots, pens = {}, man.wordPens or {}
    for i = 1, count do
      local pen = pens[i]
      if pen then
        local col, line = (i - 1) % columns, math.floor((i - 1) / columns)
        local nxt = col < columns - 1 and pens[i + 1]
        local w = nxt and (nxt.x - pen.x) or math.min(104, 232 - pen.x)
        slots[#slots + 1] = { x = pen.x - 8, y = pen.y, w = w, row = line, col = col }
      end
    end
    local f, buttons = man.footer, {}
    if f then
      for i = 0, 2 do
        buttons[#buttons + 1] = { x = f.x + i * f.stride - 4, y = f.y - 8, w = math.min(f.stride, 64) }
      end
    end
    return slots, lineCount, buttons
  end
  kit.screen("rs_easy_chat_editor", editor(function(C)
    local man = C._man or {}
    return penned(C, man.wordCount or 0, man.columns or 2, man.rows or 2)
  end))
  kit.screen("rs_trendy_phrase", editor(function(C) return penned(C, 2, 2, 1) end))
  kit.screen("rs_mail_composer", editor(function()
    local slots = {}
    for i = 1, 9 do
      local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
      slots[i] = { x = 32 + col * 88, y = line * 16, w = 88, row = line, col = col }
    end
    return slots, 5, { { x = 24, y = 88, w = 56 }, { x = 80, y = 88, w = 56 }, { x = 136, y = 88, w = 56 } }
  end))

  -- ---- the PokeNav ----------------------------------------------------------
  local Nav = try("src.ui.game3.rs.pokenav.init")
  local function state() return Nav and call(Nav.active) end
  local function held(button)
    return { new = {}, rep = {}, held = { [button] = true } }
  end
  local function listRows(out, f, total)
    return rows(out, 96, 8, 144, 16, math.max(0, math.min(8, total - f.top + 1)), 0,
      function(i) f.index = f.top + i - 1 end)
  end
  local function slideList(f, total, delta)
    local top = math.max(1, math.min(total - 7, f.top + delta))
    if total <= 8 or top == f.top then return false end
    f.top = top
    f.index = math.max(top, math.min(top + 7, f.index))
    return true
  end

  local function menu(s, out)
    local layout = s.nav and s.nav.menus[s.menu]
    if not layout then return out end
    for i = 0, layout.count - 1 do
      if s.rows[i + 1] then
        row(out, layout.optionX - 16, layout.top + i * layout.spacing - 8, 144, 16,
          function()
            if s.cursor ~= i then s.cursor, s.helpOverride = i, nil end
          end)
      end
    end
    return out
  end

  -- the map: its cursor follows the mouse; the middle button looks closer
  local function map(f, out)
    out.buttons = { [3] = "a" }
    key(out, 0, 144, 44, 16, "a") -- the "A ZOOM" caption
    if f.zoomFrame or (f.moveFrames or 0) > 0 then return out end
    if f.zoomed then -- a click beside the cross walks the map that way
      local function walk(x, y, w, h, button)
        arrow(out, x, y, w, h, function() f:frame(held(button)) end)
      end
      walk(40, 24, 32, 32, "up")
      walk(40, 88, 32, 32, "down")
      walk(8, 56, 32, 32, "left")
      walk(72, 56, 32, 32, "right")
      return out
    end
    for y = 2, 16 do
      for x = 1, 28 do
        row(out, x * 8, y * 8, 8, 8, function()
          if f.x == x and f.y == y then return end
          f.x, f.y, f.cursorX, f.cursorY = x, y, 8 * x + 4, 8 * y + 4
          call(f.setSection, f)
        end, { press = false })
      end
    end
    return out
  end

  -- CONDITION's graph: the party's balls down the right, MARK among results
  local function graph(f, out)
    if f.markings then
      return rows(out, 184, 40, 48, 16, 6, 0, function(i) f.markings.cursor = i - 1 end)
    end
    if f.searchMode then
      key(out, 0, 48, 80, 96, "a") -- its picture: MARK
      return out
    end
    local total = #f.rows -- the last row is CANCEL
    local function go(i)
      return function() if f.index ~= i and f.busy == 0 then f:change(i - f.index) end end
    end
    for i = 1, math.min(6, total - 1) do arrow(out, 216, (i - 1) * 20, 24, 18, go(i)) end
    key(out, 206, 119, 34, 20, "b")
    return out
  end

  local function shelf(f, out)
    local function put(x, y, line, col)
      row(out, x, y, 16, 16, function()
        if f.row == line and f.column == col then return end
        f.row, f.column = line, col
        if f.selecting then f.scale = 256 end
      end, { press = f.selecting and false or nil })
    end
    for i = 1, #f.normal do
      put(88 + (i - 1) % 9 * 16, 32 + math.floor((i - 1) / 9) * 16, math.floor((i - 1) / 9), (i - 1) % 9)
    end
    for i = 1, #f.gift do put(88 + (i - 1) * 16, 80, 3, i - 1) end
    return out
  end

  kit.screen("rs_pokenav", {
    regions = function()
      local s = state()
      if not s or s.phase ~= "active" or (s.busy or 0) > 0 then return {} end
      local f, where = s.feature, tostring(s.menu)
      local out = { page = "rsnav/" .. where }
      if not f then return menu(s, out) end
      if (f.busy or 0) > 0 then return out end
      if where == "map" then return map(f, out) end
      if where == "eyes" then
        if f.detail then return out end
        return listRows(out, f, #f.entries)
      end
      if where == "condition_results" or where == "ribbons_list" then
        return listRows(out, f, #f.rows)
      end
      if where == "ribbons_detail" then return shelf(f, out) end
      if where == "graph_party" or where == "graph_search" then return graph(f, out) end
      return out
    end,
    scroll = function(_, delta)
      local s = state()
      local f = s and s.feature
      if not f then return updown(delta) end
      local where = tostring(s.menu)
      if where == "eyes" and not f.detail then return slideList(f, #f.entries, delta) end
      if where == "condition_results" or where == "ribbons_list" then
        return slideList(f, #f.rows, delta)
      end
      -- these two walk only while a direction is held down
      if (where == "eyes" or (where:find("^graph") and not f.markings)) and (f.busy or 0) == 0 then
        f:frame(held(updown(delta)))
        return true
      end
      return updown(delta)
    end,
  })

  -- ---- the Berry Blender ----------------------------------------------------
  local Blender = try("src.ui.game3.rs.berry_blender")
  kit.screen("rs_berry_blender", {
    regions = function()
      local screen = Blender and call(Blender.active)
      local box = screen and screen.yesNo
      if box then
        -- its YES / NO keeps the choice to itself: A tells which it is
        local function choose(want)
          local at = call(box.input, box, { new = { a = true } })
          if at and at ~= want then call(box.input, box, { new = { up = true } }) end
        end
        return rows({ page = "yesno" }, 192, 72, 32, 16, 2, 0, function(i) choose(i - 1) end)
      end
      local out = { page = "blender" }
      if screen then key(out, 0, 0, 240, 160, "a") end
      return out
    end,
    scroll = wheel,
  })
end
