-- Gen 3: the starter bag, the wall clock, START > MODS, CONTROLS, the move
-- relearner, the day care, the prize corner, FireRed's slot machine.
return function(kit)
  local try, call, row, rows, key = kit.try, kit.call, kit.row, kit.rows, kit.key

  local function updown(delta) return delta < 0 and "up" or "down" end
  local function wheel(_, delta) return updown(delta) end
  local Window = try("src.ui.game3.window")
  local function pitch() return (Window and call(Window.optionHeight)) or 15 end

  -- a Hoenn YES/NO box (rse/scene_kit.lua): tx, ty, cursor 0 / 1
  function kit.sceneYesNo(box)
    if not (box and box.tx) then return {} end
    return rows({ page = "yesno" }, box.tx * 8, box.ty * 8, 48, 16, 2, 0,
      function(i) box.cursor = i - 1 end)
  end

  -- ---- Modern Field Moves' "FLY TO ...?" over a map (its own layer) -------
  local Choice = try("src.ui.game3.choice")
  kit.screen("mfm_fly_prompt", {
    regions = function()
      if Choice and Choice.active then return kit.choiceRows() end
    end,
    tap = kit.textBox,
  })

  -- ---- the three balls (rse/starter_choose.lua) --------------------------
  kit.screen("starter_choose", {
    regions = function(ctx)
      local s = ctx.mod._screen
      if not s then return end
      if s.state == "confirm" then
        local box = s.confirm
        -- Ruby / Sapphire (rs/starter_choose_policy.lua): its own box, no tx / ty;
        -- YES and NO printed at (176, 64) and (176, 80)
        if box and not box.tx then
          return rows({ page = "yesno" }, 176, 64, 40, 16, 2, 0, function(i) box.cursor = i - 1 end)
        end
        return kit.sceneYesNo(box)
      end
      local out = { page = "starter" }
      if s.state ~= "input" then return out end
      for i, c in ipairs(s.man and s.man.pokeballCoords or {}) do
        row(out, c[1] - 20, c[2] - 20, 40, 40, function()
          if s.selection == i - 1 then return end
          s.selection = i - 1
          -- the label under the hand follows, as after left / right
          s:_clearLabel()
          if s.policy then s:_createLabel() else s.state = "create_label" end
        end)
      end
      return out
    end,
  })

  -- ---- the wall clock (rse/wall_clock.lua) -------------------------------
  kit.screen("wall_clock", {
    regions = function(ctx)
      local clock = ctx.mod._clock
      if not clock then return end
      if clock.state == "confirm_input" then return kit.sceneYesNo(clock.confirm) end
      if clock.state == "view_input" then return end
      local out = { page = "clock/" .. tostring(clock.state) }
      if clock.state == "set_input" then key(out, 0, 136, 240, 24, "a") end -- "A: confirm"
      return out
    end,
    tap = kit.anywhere,
    scroll = function(_, delta) return delta < 0 and "right" or "left" end,
  })

  -- ---- START > MODS (src/ui/game3/mod_manager.lua) -----------------------
  local function manager(ctx)
    return ctx.mod._mgr, ctx.mod
  end
  local function managerRows(ctx)
    local m, view = manager(ctx)
    if not m then return end
    local prompt = view._prompt
    if prompt and prompt.kind == "qty" then
      local box = prompt._box
      if not box then return {} end
      return kit.quantity({ page = "qty" }, 168, (box.top - 4) * 8, 48, 16)
    end
    local overlay = m.overlay
    if overlay then
      if overlay.kind ~= "confirm" then return end
      local box = overlay._box
      if not (box and box.ynTop) then return {} end
      -- Ruby / Sapphire (Choice.drawYesNo): the box sits one tile down and right,
      -- rows 16 px apart
      if kit.family() == "rs" then
        return rows({ page = "confirm" }, 176, (box.ynTop + 1) * 8, 40, 16, 2, 0,
          function(i) overlay.index = i end)
      end
      return rows({ page = "confirm" }, 168, box.ynTop * 8 + 2, 56, 14, 2, 0,
        function(i) overlay.index = i end)
    end
    local out = { page = "mods/" .. tostring(m.screen) .. "/" .. tostring(m.tab) }
    local list, first, count, y
    if m.screen == "options" then
      list = m.optionRows or {}
      first, count, y = (m.scroll or 0) + 1, 4, 58
    else
      list = call(m.rowsForScreen, m) or {}
      first = view._viewFirst or 1
      count, y = m.screen == "detail" and 4 or 7, m.screen == "detail" and 99 or 58
    end
    first = math.max(1, math.min(first, math.max(1, #list - count + 1)))
    for r = 0, count - 1 do
      local i = first + r
      local entry = list[i]
      if entry and not entry.header then
        row(out, 16, y + r * 13, 208, 13, function() m.cursor = i end)
      end
    end
    return out
  end
  kit.screen("mod_manager", { regions = managerRows, tap = kit.anywhere, scroll = wheel })

  -- ---- CONTROLS (src/ui/game3/controls_menu.lua) -------------------------
  kit.screen("controls", {
    regions = function(ctx)
      local menu = ctx.mod
      local bm = menu._bm
      if not bm then return end
      local confirm = menu._confirm
      if confirm then
        return rows({ page = "confirm" }, 152, 82, 48, 15, 2, 0, function(i) confirm.index = i end)
      end
      if bm.capture then return {} end -- waiting for the key itself
      local out = { page = "controls" }
      local scroll = bm.scroll or 0
      return rows(out, 16, 58, 208, 13, math.max(0, math.min(7, #(bm.items or {}) - scroll)), scroll,
        function(i) bm.index = i end)
    end,
    scroll = wheel,
  })

  -- ---- move relearner ----------------------------------------------------
  kit.screen("move_relearner", {
    regions = function(ctx)
      local mod = ctx.mod
      local hoenn = mod.WIN ~= nil
      if mod.state == "message" then return end
      if mod.state == "yesno" then
        local x, y, w = 168, 66, 48
        if hoenn then x, y, w = mod.WIN.yesno.left * 8, mod.WIN.yesno.top * 8 + 1, mod.WIN.yesno.width * 8 end
        return rows({ page = "yesno" }, x, y, w, 16, 2, 0, function(i) mod.yesNoCursor = i end)
      end
      if mod.state ~= "list" then return {} end
      local out = { page = "list" }
      local total = #(call(mod.moves) or {}) + 1
      local scroll = mod.scroll or 0
      local x, y, h, window = 152, 8, 14, 7
      if hoenn then x, y, h, window = 152, 9, pitch(), 6 end
      return rows(out, x, y, 80, h, math.max(0, math.min(window, total - scroll)), scroll,
        function(i) mod.cursor = i end)
    end,
    tap = kit.textBox,
    scroll = wheel,
  })

  -- ---- day care ----------------------------------------------------------
  kit.screen("daycare_level_menu", {
    regions = function(ctx)
      local menu = ctx.mod
      local L = call(menu.layout)
      if not L then return {} end
      return rows({}, L.left * 8, L.top * 8 + L.textY, L.width * 8, L.rowPitch,
        menu.ROW_COUNT or 3, 0, function(i) menu.cursor = i end)
    end,
  })
  kit.screen("rs_daycare_level", {
    regions = function(ctx)
      local menu = ctx.mod
      return rows({}, 128, 56, 104, 16, 3, 0, function(i) menu.cursor = i - 1 end)
    end,
  })
  kit.screen("rs_daycare_party", {
    regions = function(ctx)
      local menu = ctx.mod
      local n = #(menu.actions or {})
      return rows({}, 168, (19 - n * 2) * 8, 64, 16, n, 0, function(i) menu.cursor = i end)
    end,
  })

  -- ---- the Game Corner's prize window ------------------------------------
  kit.screen("prize_corner", {
    regions = function(ctx)
      local shop = ctx.mod
      local g = shop.geom
      if not (g and shop.rows) then return {} end
      local out = {}
      for i = 1, #shop.rows do
        local x, y = shop.rowPx(i)
        row(out, x, y, g.width * 8, shop.ROW_PITCH or 14, function() shop.cursor = i end)
      end
      return out
    end,
    scroll = wheel,
  })

  -- ---- FireRed's slot machine (src/ui/game3/slot_machine.lua) ------------
  kit.screen("slot_machine", {
    regions = function(ctx)
      local task = ctx.mod.task
      local out = { page = "slots/" .. tostring(task) }
      if task == "bet" then
        key(out, 0, 0, 240, 112, "a")       -- the reels: spin
        key(out, 0, 112, 240, 48, "down")   -- below them: bet a coin
      elseif task == "stopping" then key(out, 0, 0, 240, 160, "a")
      elseif task == "win" then key(out, 0, 0, 240, 160, "start")
      elseif task == "help" then key(out, 0, 0, 240, 160, "left")
      elseif task == "quit" then
        -- "Quit playing?": YES / NO in the 6x4 window at (19, 9), 14 px apart
        local m = ctx.mod
        return rows(out, (m.YESNO_LEFT or 19) * 8, (m.YESNO_TOP or 9) * 8 + 1, 48, 15, 2, 0,
          function(i) m._yesNo = i end)
      elseif task == "nocoins" then return
      end
      return out
    end,
    tap = kit.textBox,
    scroll = wheel,
  })

  -- ---- FAME CHECKER (FireRed / LeafGreen) ---------------------------------
  -- names on the left, six pictures on the right. The game's own keys, handed
  -- straight to it, walk between its modes
  local function send(mod, button)
    call(mod.handleInput, { wasPressed = function(_, b) return b == button end,
      isDown = function() return false end })
  end
  local function toSlot(mod, slot)
    if mod.mode ~= "flavor" then return end
    if math.floor(mod.iconCursor / 3) ~= math.floor(slot / 3) then send(mod, "down") end
    for _ = 1, 2 do
      if mod.iconCursor ~= slot then send(mod, "right") end
    end
  end
  local function names(mod)
    local _, list = call(mod.selectedRow)
    return #(list or {})
  end
  local function pickName(mod, i)
    if mod.cursor ~= i then mod.cursor, mod.iconCursor = i, 0 end
  end
  kit.screen("fame_checker", {
    regions = function(ctx)
      local mod = ctx.mod
      local reading, pick = mod.mode == "flavor", mod.pickMode
      -- one page for the list and the reading: a second click on a picture
      -- must flip its text at once
      local out = { page = "fame/" .. tostring(pick) }
      local total = names(mod)
      local shown = math.min(5, total)
      local scroll = mod.scroll or 0
      -- the scroll arrows lie over the first and last name
      local function arrow(y, delta)
        row(out, 24, y, 32, 10, nil, { press = false, hover = false,
          activate = function() kit.scrollList(mod, "cursor", "scroll", delta, shown, total) end })
      end
      if not reading and scroll > 0 then arrow(18, -1) end
      if not reading and scroll < total - shown then arrow(99, 1) end
      for r = 1, shown do
        local i = scroll + r
        if reading then -- another name: out of this one and into that
          row(out, 8, 28 + (r - 1) * 14, 64, 14, nil, { press = false, hover = false,
            activate = function() send(mod, "b") pickName(mod, i) send(mod, "a") end })
        else
          row(out, 8, 28 + (r - 1) * 14, 64, 14, function() pickName(mod, i) end,
            pick and { press = false } or nil)
        end
      end
      if not pick and call(mod.selectedPerson) then
        for slot = 0, 5 do
          local x, y = 98 + 47 * (slot % 3), slot < 3 and 20 or 49
          if reading then
            -- another picture: show it; the one being read: the next lines (A).
            -- Not on hover, so that a click and a finger do the same
            row(out, x, y, 32, 28, nil, { press = false, hover = false, activate = function()
              if mod.iconCursor == slot then send(mod, "a") else toSlot(mod, slot) end
            end })
          else
            row(out, x, y, 32, 28, nil, { press = false, hover = false,
              activate = function() send(mod, "a") toSlot(mod, slot) end })
          end
        end
      end
      -- the captions in the title bar: three different sets
      if reading then -- "PICK  A READ  B CANCEL"
        key(out, 164, 0, 32, 16, "a")
        key(out, 196, 0, 44, 16, "b")
      elseif pick or not call(mod.personHasUnlockedPanels, call(mod.selectedPerson)) then
        key(out, 108, 0, 44, 16, "start") -- "START PICK  SELECT  B CANCEL"
        key(out, 196, 0, 44, 16, "b")
      else
        key(out, 128, 0, 44, 16, "start") -- "START PICK  SELECT  A OK"
        key(out, 216, 0, 24, 16, "a")
      end
      return out
    end,
    tap = kit.textBox,
    scroll = function(ctx, delta)
      local mod = ctx.mod
      if mod.mode == "flavor" then return false end
      local total = names(mod)
      return kit.scrollList(mod, "cursor", "scroll", delta, math.min(5, total), total)
    end,
  })

  -- a scroll arrow: only a click moves the view
  local function arrow(out, x, y, w, h, move)
    row(out, x, y, w, h, nil, { press = false, hover = false, activate = move })
  end

  -- ---- TEACHY TV (FireRed / LeafGreen) ------------------------------------
  local Teachy = try("src.core.game3.teachy_tv")
  local function lessons(mod)
    local total = #(call(mod.rows) or {})
    local shown = Teachy and call(Teachy.maxShowed, mod._session, mod._bag) or total
    return total, math.min(shown, total)
  end
  local function remember(mod) -- the set keeps its place, as after up / down
    local res = Teachy and call(Teachy.resources, mod._session)
    if res then res.scrollOffset, res.selectedRow = mod.scroll, mod.cursor - 1 - mod.scroll end
  end
  local function turn(mod, delta)
    local total, shown = lessons(mod)
    local moved = kit.scrollList(mod, "cursor", "scroll", delta, shown, total)
    if moved then remember(mod) end
    return moved
  end
  kit.screen("teachy_tv", {
    regions = function(ctx)
      local mod = ctx.mod
      if mod.state ~= "list" then return end
      local out = { page = "tv/list" }
      local total, shown = lessons(mod)
      local scroll = mod.scroll or 0
      local more = Teachy and call(Teachy.hasTmCase, mod._session, mod._bag)
      if scroll > 0 then arrow(out, 104, 2, 32, 12, function() turn(mod, -1) end) end
      if scroll < total - shown then
        arrow(out, 104, 94, 32, 14, function() turn(mod, 1) end)
      end
      return rows(out, 32, more and 14 or 22, 176, 16, shown, scroll, function(i)
        mod.cursor = i
        remember(mod)
      end)
    end,
    tap = kit.anywhere, -- a lesson plays like a cutscene
    scroll = function(ctx, delta)
      return ctx.mod.state == "list" and turn(ctx.mod, delta) or false
    end,
  })
  -- its two lessons over the bag: they run by themselves (right = B leaves)
  kit.screen("teachy_pokedude_bag", { regions = function() return {} end })
  kit.screen("teachy_pokedude_tm_case", { tap = kit.anywhere })

  -- ---- FireRed's L / R help -----------------------------------------------
  local Help = try("src.ui.game3.help_system")
  kit.screen("@help", {
    regions = function()
      if not Help or Help.level == "welcome" or Help.level == "article" then return end
      local main = Help.level == "main"
      local out = { page = "help/" .. tostring(Help.level) .. "/" .. tostring(Help.topic) }
      -- the B caption at the top right: "B END" is shorter than "B CANCEL"
      local x = main and 206 or 194
      key(out, x, 0, 240 - x, 16, "b")
      local total, scroll = #(Help.rows or {}), Help.scroll or 0
      if main then
        return rows(out, 16, 28, 200, 15, total, 0, function(i) Help.cursor = i end)
      end
      if scroll > 0 then
        arrow(out, 216, 20, 24, 16, function() kit.scrollList(Help, "cursor", "scroll", -1, 7, total) end)
      end
      if scroll + 7 < total then
        arrow(out, 216, 140, 24, 16, function() kit.scrollList(Help, "cursor", "scroll", 1, 7, total) end)
      end
      return rows(out, 16, 45, 200, 15, math.min(7, total - scroll), scroll,
        function(i) Help.cursor = i end)
    end,
    tap = kit.anywhere, -- the greeting and an answer are read past
    scroll = function(_, delta)
      if not Help then return false end
      if Help.level == "article" then return updown(delta) end
      if Help.level ~= "submenu" then return false end
      return kit.scrollList(Help, "cursor", "scroll", delta, 7, #(Help.rows or {}))
    end,
  })

  -- ---- EASY CHAT: phrases out of words (FireRed / LeafGreen / Emerald) ----
  -- the groups show three rows around the cursor, the words eight a page
  local function groupView(st, cursor)
    local lines = math.ceil(#st.groups / 2)
    local start = math.max(0, math.floor((cursor - 1) / 2) - 1)
    return math.max(0, math.min(start, lines - 3)), lines
  end
  local function turnGroups(st, delta)
    local start, lines = groupView(st, st.groupCursor)
    local new = math.max(0, math.min(lines - 3, start + delta))
    if new == start then return false end
    st.groupCursor = math.min(#st.groups, (new + 1) * 2 + (st.groupCursor - 1) % 2 + 1)
    return true
  end
  local function words(st)
    local group = st.groups[st.groupCursor]
    return #(group and group.words or {})
  end
  local function turnWords(st, delta)
    local page = math.max(0, math.min(math.ceil(words(st) / 8) - 1, st.wordPage + delta))
    if page == st.wordPage then return false end
    st.wordPage = page
    st.wordCursor = math.max(1, math.min(st.wordCursor, words(st) - page * 8))
    return true
  end
  kit.screen("easy_chat", {
    regions = function(ctx)
      local st = ctx.mod._state
      if not st then return {} end
      local mode = st.mode
      if mode == "SLOT" or mode == "FOOTER" then
        local out = { page = "chat/edit" }
        for i = 1, st.count do
          local c, r = (i - 1) % st.cols, math.floor((i - 1) / st.cols)
          local x, y, w = 31 + c * 95, 34 + r * 16, 94
          if st.frame then
            x, y, w = st.frame.left * 8 + 7 + c * 104, st.frame.top * 8 + 1 + r * 16, 104
          end
          row(out, x, y, w, 16, function() st.mode, st.selectedSlot = "SLOT", i end)
        end
        for i, b in ipairs(ctx.mod.FOOTER_BTNS or {}) do -- DEL. ALL, CANCEL, OK
          row(out, b.cursorX, 85, ({ 84, 72, 40 })[i], 18,
            function() st.mode, st.footerIdx = "FOOTER", i end)
        end
        return out
      elseif mode == "GROUP" then
        local out = { page = "chat/group" }
        local start, lines = groupView(st, st.groupCursor)
        if start > 0 then arrow(out, 104, 76, 32, 14, function() turnGroups(st, -1) end) end
        if start + 3 < lines then
          arrow(out, 104, 142, 32, 12, function() turnGroups(st, 1) end)
        end
        for r = 0, 2 do
          for c = 0, 1 do
            local i = (start + r) * 2 + c + 1
            if i <= #st.groups then
              -- a row whose choice would slide the list waits for the click
              row(out, 14 + c * 102, 93 + r * 16, 92, 16, function() st.groupCursor = i end,
                { hover = groupView(st, i) == start })
            end
          end
        end
        return out
      elseif mode == "WORD" then
        local out = { page = "chat/word" }
        local total = words(st)
        if st.wordPage > 0 then arrow(out, 106, 78, 28, 13, function() turnWords(st, -1) end) end
        if (st.wordPage + 1) * 8 < total then
          arrow(out, 110, 143, 16, 12, function() turnWords(st, 1) end)
        end
        for i = 1, math.min(8, total - st.wordPage * 8) do
          local c, r = (i - 1) % 2, math.floor((i - 1) / 2)
          row(out, 14 + c * 102, 91 + r * 16, 92, 16, function() st.wordCursor = i end)
        end
        return out
      end
      -- the three questions: only YES / NO answer them
      return rows({ page = "chat/" .. tostring(mode) }, 184, 68, 48, 14, 2, 0,
        function(i) st.confirmChoice = i end)
    end,
    scroll = function(ctx, delta)
      local st = ctx.mod._state
      if st and st.mode == "GROUP" then return turnGroups(st, delta) end
      if st and st.mode == "WORD" then return turnWords(st, delta) end
      return false
    end,
  })

  -- ---- pictures and cards read past --------------------------------------
  for _, id in ipairs({ "rse_berry_tag", "rs_berry_tag" }) do
    kit.screen(id, { tap = kit.anywhere, scroll = wheel })
  end

  -- mail, the Hall of Fame wait, cutscenes and credits: nothing to point at,
  -- so the left button is A (a letter closes, the Hall of Fame goes on)
  for _, id in ipairs({ "frlg_mail", "rs_mail", "rse_mail", "hall_of_fame",
    "trade_scene", "cable_car", "rayquaza_scene", "rse_credits" }) do
    kit.screen(id, { tap = kit.anywhere })
  end

  -- the evolution scene asks "stop evolving?" in a Choice box of its own
  kit.screen("evolution_scene", {
    regions = function()
      local Choice = kit.try("src.ui.game3.choice")
      if Choice and Choice.active then return kit.choiceRows() end
    end,
    tap = kit.anywhere,
  })

  -- Ruby / Sapphire glass workshop: its cursor is private, so the wheel
  -- moves it and a click on the list picks what it stands on
  kit.screen("rs_glass_workshop", {
    tap = kit.within(8, 8, 80, 80),
    scroll = wheel,
  })
end
