-- Gen 3: the field (a click on what the player faces) and everything before
-- it -- intro, title, main menu and the new game speech.
return function(kit)
  local try, call, row, rows = kit.try, kit.call, kit.row, kit.rows

  -- ---- the field ---------------------------------------------------------
  local Renderer = try("src.render.Renderer")
  local Zoom = try("src.render.Zoom")
  local Pipelines = try("src.render.Pipelines")
  local Player = try("src.core.game3.player")
  local View = try("src.core.game3.field_view")
  local Collision = try("src.core.game3.collision")
  local Counter = try("src.core.game3.scripting.collision_std")

  local STEP = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }

  -- the cell the player faces, and the one behind a shop counter, where the
  -- world pass puts them (Renderer:endFrame's world offset and zoom)
  local function facingHit(x, y)
    -- a 3D render pipeline projects the world its own way, which cannot be
    -- known from here: any click on the world is A there
    if Pipelines and Pipelines.worldPipeline and Pipelines.worldPipeline() then return true end
    local canvas = Renderer and Renderer.worldCanvas
    if not (canvas and Player and Zoom and kit.shared) then return false end
    local R = call(Renderer.frameRects, Renderer)
    local step = STEP[Player.facing or "down"]
    if not (R and step) then return false end
    local sp = Zoom.scale(R.Sp)
    local vw, vh = canvas:getWidth(), canvas:getHeight()
    local ox = (R.vx + math.floor((R.pw - vw * sp) / 2)) / R.dpiX
    local oy = (R.vy + math.floor((R.ph - vh * sp) / 2) - (R.lift or 0)) / R.dpiY
    local px, py = Player.px or 0, Player.py or 0
    -- FieldView.draw's camera: the player in the middle of the canvas
    local camX = math.floor(px + 8 - vw / 2) + ((View and View.cameraPanX) or 0)
    local camY = math.floor(py + 8 - vh / 2) + ((View and View.cameraPanY) or 0)
    local reach = 1
    if Collision and Collision.cell and Counter and Counter.isCounter then
      local coll = call(Collision.cell, (Player.cellX or 0) + step[1], (Player.cellY or 0) + step[2])
      if call(Counter.isCounter, coll) then reach = 2 end
    end
    local cells = {}
    for n = 1, reach do cells[n] = { px + step[1] * n * 16, py + step[2] * n * 16 } end
    return call(kit.shared.cellHit, (x - ox) * R.dpiX / sp, (y - oy) * R.dpiY / sp, 1,
      camX, camY, cells, vw, vh)
  end

  kit.screen("@field", {
    tap = function(_, _, _, x, y) return facingHit(x, y) end,
  })

  -- ---- before the field: game.boot ---------------------------------------
  local function updown(delta) return delta < 0 and "up" or "down" end

  -- FireRed / LeafGreen main menu (src/ui/game3/boot.lua)
  local function frlgMenu(state)
    if state.menuFade and call(state.menuFade.fadeActive, state.menuFade) then return {} end
    if state.saveError then return end
    local out = { page = "menu" }
    local function set(i)
      state.menuIndex = i
      if i == 1 then state.menuScroll = 0 elseif i == 4 then state.menuScroll = 4 end
    end
    if not state.hasContinue then
      row(out, 24, 8, 192, 16, function() set(1) end)
      row(out, 24, 40, 192, 16, function() set(2) end)
      return out
    end
    local dy = state.menuIndex ~= 1 and (state.menuScroll or 0) * 8 or 0
    for i, spot in ipairs({ { 8, 80 }, { 104, 16 }, { 136, 16 }, { 168, 16 } }) do
      local y = spot[1] - dy
      if y >= 0 and y + spot[2] <= 160 then
        row(out, 24, y, 192, spot[2], function() set(i) end)
      end
    end
    return out
  end

  -- FireRed / LeafGreen new game (src/ui/game3/new_game_scene.lua): its
  -- questions are one little window; everything else is read past
  local function speech(scene)
    local menu = scene.win and scene.win.menu
    if not menu then return end
    local out = { page = "speech/" .. tostring(menu.kind) }
    return rows(out, menu.left * 8, menu.top * 8 + menu.cursorY - 1, menu.width * 8, menu.pitch,
      #menu.items, 0, function(i) menu.cursor = i - 1 end)
  end

  -- Ruby / Sapphire MYSTERY EVENT (rs/mystery_events.lua), opened from the main
  -- menu: the event list (4 rows in the frame at (1, 1)), the news page, and
  -- messages that wait for A. nil = a click is A; {} = busy, keys only
  local function mysteryEvents(ev)
    local s = ev.state
    if s == "list" and ev.rows then
      local shown = math.min(ev.VISIBLE or 4, #ev.rows)
      return rows({ page = "events/list" }, 8, 8, 224, 16, shown, ev.scroll or 0,
        function(i) ev.cursor = i end)
    end
    if s == "ready" or s == "result" or s == "news_view" then return end
    return {}
  end

  -- Emerald / Ruby / Sapphire main menu: one framed window per entry
  local function hoennMenu(menu)
    local st = menu.state
    if st == "events" and menu.events then return mysteryEvents(menu.events) end
    if st == "save_error" or st == "rtc_error" or st == "check_battery"
        or st == "battery_error" or st == "invalid_action" then
      return
    end
    if st ~= "input" or not menu.items then return {} end
    local out = { page = "menu" }
    local skin = try(kit.family() == "rs" and "src.ui.game3.rs.main_menu"
      or "src.ui.game3.rse.main_menu_rse")
    for i = 1, #menu.items do
      local w
      if kit.family() == "rs" then
        w = skin and call(skin.windowFor, menu.menuType, i)
      else
        -- pokeemerald/src/main_menu.c window templates (MainMenu.windowFor
        -- is private there): CONTINUE is six tiles tall, the rest two
        local continue = menu.items[1] == "CONTINUE"
        if continue then
          w = { top = i == 1 and 1 or 9 + (i - 2) * 4, height = i == 1 and 6 or 2 }
        else
          w = { top = 1 + (i - 1) * 4, height = 2 }
        end
      end
      if w then
        local y = (w.top - 1) * 8 - (menu.scroll or 0)
        local h = (w.height + 2) * 8
        if y + h > 0 and y < 160 then
          row(out, 8, y, 224, h, function()
            menu.cursor = i
            call(menu._fixScroll, menu)
          end)
        end
      end
    end
    return out
  end

  -- the Hoenn professor's questions (rse/birch_speech.lua, rs/birch_speech.lua)
  local function birch(scene)
    if scene.yesNo then
      local box = scene.yesNo
      return rows({ page = "yesno" }, box.tx * 8, box.ty * 8, 48, 16, 2, 0,
        function(i) box.cursor = i - 1 end)
    end
    if scene.genderMenu then
      local menu = scene.genderMenu
      local w = kit.family() == "rs" and 40 or 48
      return rows({ page = "gender" }, 24, 40, w, 16, 2, 0, function(i) menu.cursor = i - 1 end)
    end
    if scene.nameMenu then
      local menu = scene.nameMenu
      return rows({ page = "names" }, 24, 16, 72, 16, 5, 0, function(i) menu.cursor = i - 1 end)
    end
  end

  local function bootRows(ctx)
    local state = ctx.game.boot
    if not state then return end
    local custom = state.custom
    -- Mystery Gift opened from the main menu
    local gift = state.gift or (custom and custom.menu and custom.menu.gift)
    if gift then return kit.giftRows(gift) end
    if custom then
      if custom.menu and custom.menu.items then return hoennMenu(custom.menu) end
      if custom.newGame then return birch(custom.newGame) end
      if custom.combo then return {} end -- clearing a save: keys only
      return
    end
    if state.phase == "menu" then return frlgMenu(state) end
    if state.newGame then return speech(state.newGame) end
  end

  kit.screen("@boot", {
    regions = bootRows,
    -- the last entries of the main menu sit below the screen
    scroll = function(ctx, delta)
      local state = ctx.game.boot
      local custom = state and state.custom
      local gift = state and (state.gift or (custom and custom.menu and custom.menu.gift))
      if gift then return kit.giftScroll(gift, delta) end
      local ev = custom and custom.menu and custom.menu.events
      if ev and custom.menu.state == "events" then
        return (ev.state == "list" or ev.state == "news_view") and updown(delta) or false
      end
      local menu = (custom and custom.menu and custom.menu.items)
        or (state and not custom and state.phase == "menu")
      return menu and updown(delta) or false
    end,
    tap = function(ctx, cx, cy)
      local state = ctx.game.boot
      if not state then return false end
      if state.saveError then return kit.textBox(ctx, cx, cy) end
      local custom = state.custom
      if custom and custom.combo then return false end
      return true -- movies, the title screen and the professor's talk
    end,
  })
end
