-- Pointer control for the game's own menus. A generation adapter describes
-- the rows of the screen on top of the stack; this file maps the pointer onto
-- them through official hooks only (input.pointer, input.wheel, mod.input).
--
-- Desktop (mouse): hover follows the pointer once it is aimed, a click picks
-- the row (A), the wheel scrolls long lists. The left button only ever acts
-- on what it points at: a row, the text box, the thing in front of the player
-- (the adapter's tap()), or anywhere on a cutscene. On a screen the adapter
-- does not know it does nothing. Right = B, middle = START.
--
-- Phones and tablets (touch): the engine's touch overlay keeps first refusal
-- (a touch that starts on a virtual button never reaches mods). A finger is
-- the left button: a tap on a menu row selects it on touch-down and picks it
-- on lift if the finger is still on that row; a tap on the text box, the
-- thing in front of the player or a cutscene is A. A swipe up or down is the
-- wheel; dragging a party mon onto another runs SWITCH. Everything else
-- passes through untouched: no hover, no B or START, the overlay has those.
return function(mod, adapter)
  -- love.system is blocked inside the mod sandbox; the engine's own
  -- Orientation helpers read it on our behalf.
  local mobile = false
  local okO, Orientation = pcall(require, "src.core.Orientation")
  if okO and type(Orientation) == "table" then
    local okA, android = pcall(Orientation.isAndroid)
    local okI, ios = pcall(Orientation.isIOS)
    mobile = ((okA and android) or (okI and ios)) and true or false
  end

  -- a generation adapter may need hooks of its own (Gen 2 reads the
  -- render.hud viewport to place its panel)
  if adapter.install then adapter.install(mod) end

  local function enabled()
    return mod.options:get(mobile and "touch_menus" or "mouse_control") ~= "off"
  end

  -- LOVE window units -> UI canvas pixels, the inverse of Renderer:endFrame's
  -- blit. Anchored elements (START menu, docked dialogue) are tested first
  -- with last frame's anchor list, the same list endFrame placed them from.
  local function toCanvas(game, x, y)
    local renderer = game.renderer
    if not (renderer and renderer.frameRects) then return end
    local R = renderer:frameRects()
    if not (R and R.Ux and R.Ux > 0 and R.Uy > 0) then return end
    local anchors = renderer.uiAnchors
    if anchors and renderer.placeUIAnchor then
      for i = #anchors, 1, -1 do
        local a = anchors[i]
        local dx, dy, dw, dh = renderer.placeUIAnchor(R, a)
        if x >= dx and y >= dy and x < dx + dw and y < dy + dh then
          return a.x + (x - dx) / R.Ux, a.y + (y - dy) / R.Uy
        end
      end
    end
    local cy = (y - R.uoy) / R.Uy
    local uox = R.uox
    if R.splitRow and (not anchors or #anchors == 0) and cy < R.splitRow * 8 then
      uox = R.splitUox
    end
    return (x - uox) / R.Ux, cy
  end

  -- Gen 1 places its pixels with the Renderer mapping above
  adapter.pointer = adapter.toCanvas or toCanvas

  -- the screen that has the input: Gen 1 / 2 keep a stack on the game, the
  -- Gen 3 adapter picks it out itself
  local function topOf(game)
    if adapter.top then return adapter.top(game) end
    local stack = game and game.stack
    return stack and stack:top()
  end

  -- regions: nil = no rows here (see adapter.tap);
  -- a table (maybe empty) = known screen, only its rows react
  local function regionsAt(game, x, y)
    local state = topOf(game)
    if not state then return end
    local regions, offset = adapter.regions(game, state)
    if not regions then return end
    if mod.audit then mod.audit(regions, state, function() return adapter.regions(game, state) end) end -- the test suite's audits
    local cx, cy = (adapter.toCanvas or toCanvas)(game, x, y)
    if not cx then return regions, nil, state end
    cx = cx - (offset or 0)
    for _, r in ipairs(regions) do
      if cx >= r.x and cy >= r.y and cx < r.x + r.w and cy < r.y + r.h then
        return regions, r, state
      end
    end
    return regions, nil, state
  end

  -- Hover moves the cursor only when the pointer ENTERS another row slot
  -- (a screen position, not an item): jitter inside one row, or the list
  -- scrolling under a resting pointer after a wheel notch, never fights the
  -- wheel or the keyboard.
  local hovered = { state = nil, key = nil }
  local pointerX, pointerY -- last mouse position seen, for the wheel

  -- A screen that opens under a resting pointer is not "aimed at" yet: its
  -- cursor stays where the game put it until the mouse really moves
  -- (ARM_DISTANCE window units from where it was when the screen appeared).
  -- Until then a click only moves the cursor, it never confirms.
  -- A battle keeps one state object across its menus, so its phase is part
  -- of what counts as "the same screen"; so is a PC's save question.
  local ARM_DISTANCE = 16
  local walking -- a walk to a row by the game's own keys (see the step hook)
  local armed = { state = nil, phase = nil, x = 0, y = 0, ok = false }
  local function arm(state, x, y, hit, page)
    local phase = tostring(state.phase) .. "/" .. tostring(state.savePhase) .. "/" .. tostring(page)
    if state == armed.state and phase == armed.phase then
      if not armed.ok and ((x - armed.x) ^ 2 + (y - armed.y) ^ 2) >= ARM_DISTANCE ^ 2 then
        armed.ok = true
      end
      return armed.ok
    end
    armed.state, armed.phase, armed.x, armed.y, armed.ok = state, phase, x, y, false
    -- the row already under the pointer counts as visited, not entered
    hovered.state, hovered.key = state, hit and (hit.x .. ":" .. hit.y) or nil
    return false
  end

  local function hoverTo(state, hit)
    local key = hit and (hit.x .. ":" .. hit.y) or nil
    if state == hovered.state and key == hovered.key then return end
    hovered.state, hovered.key = state, key
    if hit and hit.hover ~= false and hit.select then hit.select() end
    -- a row that can only be reached by the game's own keys (hoverWalk): the
    -- pointer walks the highlight there without choosing anything
    if hit and hit.hoverWalk then walking = { fn = hit.hoverWalk, state = state, wait = 0 } end
  end

  local FALLBACK = { [1] = "a", [2] = "b", [3] = "start" }

  -- Drag (party SWITCH): a press on a draggable row is held back until the
  -- release. Leaving the row while held starts the game's own SWITCH
  -- (hollow arrow on the source, cursor follows the pointer); releasing on
  -- another row confirms it with A, anywhere else cancels it. A release on
  -- the same row without leaving it is an ordinary click.
  local drag = nil
  local function sameRow(a, b) return a and b and a.x == b.x and a.y == b.y end

  -- the wheel's work, also done by a finger's swipe: delta 1 = down the list.
  -- Returns whether anything happened. A screen may answer with a button (a
  -- quantity counts); a finger moving up then counts up
  -- tap a key, or hold it for a few input steps (released by the step hook)
  -- A one-frame tap is only an edge ("was pressed"); screens that read the
  -- key as HELD (Pokedex lists, the R/S word editors, the CONDITION graph)
  -- never see it, so every key goes down for two input steps, like a short
  -- keystroke.
  local held = {}
  local keptDown = {} -- mouse buttons whose A / B is kept down (dialogue)
  local function pressKey(game, key, frames)
    if not mod.input.press then return mod.input:tap(game, key) end
    held[#held + 1] = { token = mod.input:press(game, key), left = frames or 2 }
  end
  -- if the mod switches itself off (guard.lua), nothing may stay pressed
  if mod.guardCleanup then
    mod:guardCleanup(function()
      for i = #held, 1, -1 do
        pcall(mod.input.release, mod.input, held[i].token)
        held[i] = nil
      end
      for button, token in pairs(keptDown) do
        pcall(mod.input.release, mod.input, token)
        keptDown[button] = nil
      end
    end)
  end
  mod.hooks:wrap("input.step", function(next, game, dt)
    for i = #held, 1, -1 do
      held[i].left = held[i].left - 1
      if held[i].left <= 0 then
        pcall(mod.input.release, mod.input, held[i].token)
        table.remove(held, i)
      end
    end
    return next(game, dt)
  end)

  -- A target the screen can only reach one step at a time (the CONDITION
  -- graph's party balls): the row's walk() names the next key, or nil when
  -- there. One step every few frames while the screen is still the same.
  mod.hooks:wrap("input.step", function(next, game, dt)
    if walking then
      if topOf(game) ~= walking.state then
        walking = nil
      else
        walking.wait = walking.wait - 1
        if walking.wait <= 0 then
          local ok, key, delay = pcall(walking.fn)
          walking.age = (walking.age or 0) + 1
          if ok and key == false and walking.age < 400 then
            walking.wait = delay or 4 -- the screen is busy (a fade): look again soon
          elseif ok and key then
            pressKey(game, key)
            walking.wait = delay or 12
          else
            walking = nil
          end
        end
      end
    end
    return next(game, dt)
  end)

  local function scrollBy(game, state, delta, touch)
    if not (state and adapter.regions(game, state)) then return false, false end
    local result = adapter.scroll and adapter.scroll(state, delta)
    -- a screen that reads the d-pad as HELD (the CONDITION graph) wants the
    -- key kept down a few frames: { key = "up", hold = 2 }
    local hold
    if type(result) == "table" then result, hold = result.key, result.hold end
    if type(result) == "string" then
      -- a finger drags like a browser: the content follows it, so a swipe up is
      -- the wheel turned down and a swipe down is the wheel turned up
      pressKey(game, result, hold)
      return true, true, true
    end
    return result and true or false, true
  end

  if mobile then
    local SWIPE, SLOP = 28, 16
    local finger = nil
    mod.hooks:wrap("input.pointer", function(next, game, ev)
      if not enabled() or type(ev) ~= "table" or ev.source ~= "touch"
          or not (game and game.input) then
        return next(game, ev)
      end
      local px, py = ev.gameX or ev.x, ev.gameY or ev.y
      local top = topOf(game)
      if finger and finger.state ~= top then finger = nil end
      if ev.phase == "pressed" then
        if finger then return next(game, ev) end -- a second finger
        local regions, hit, state = regionsAt(game, px, py)
        local kind
        if hit then
          kind = "row"
          if hit.select then hit.select() end
          if hit.hoverWalk then walking = { fn = hit.hoverWalk, state = top, wait = 0 } end
        elseif (not regions or regions.advance) and adapter.tap
            and adapter.tap(game, top, px, py) then
          kind = "tap"
        elseif regions then
          kind = "pass" -- only watched, in case it turns into a swipe
        else
          return next(game, ev)
        end
        finger = { kind = kind, id = ev.id, state = top, hit = hit, started = false,
          x = px, y = py, last = py }
        if kind == "pass" then return next(game, ev) end
        return true
      end
      if not finger or ev.id ~= finger.id then return next(game, ev) end
      local f = finger
      local function done()
        if f.kind == "pass" then return next(game, ev) end
        return true
      end
      if ev.phase == "moved" then
        if math.abs(px - f.x) > SLOP or math.abs(py - f.y) > SLOP then f.moved = true end
        local draggable = f.hit and f.hit.dragKey
        if not draggable and (f.swiping or (math.abs(py - f.y) >= SWIPE
            and math.abs(py - f.y) > math.abs(px - f.x))) then
          while math.abs(py - f.last) >= SWIPE do
            local delta = py < f.last and 1 or -1
            f.last = f.last - delta * SWIPE
            if scrollBy(game, top, delta, true) then f.swiping = true end
          end
          if f.swiping then return done() end
        end
        if f.kind ~= "row" then return done() end
        local _, hit = regionsAt(game, px, py)
        if draggable and not f.started and hit and not sameRow(hit, f.hit) then
          f.started = true
          if f.hit.dragStart then f.hit.dragStart() end
        end
        if f.started and hit and hit.select then hit.select() end
        return true
      end
      if ev.phase == "cancelled" then
        if f.started and f.hit.dragCancel then f.hit.dragCancel() end
        finger = nil
        return next(game, ev)
      end
      if ev.phase == "released" then
        finger = nil
        if f.swiping then return done() end
        if f.kind == "tap" then
          if not f.moved then pressKey(game, "a") end
          return true
        end
        if f.kind == "pass" then return next(game, ev) end
        local _, hit = regionsAt(game, px, py)
        if f.started and f.hit.drop then
          f.hit.drop(hit)
        elseif not f.started then
          -- lifted off the row: nothing is picked, as on any touch UI
          if sameRow(hit, f.hit) then
            if f.hit.activate then f.hit.activate() end
            if f.hit.walk then walking = { fn = f.hit.walk, state = top, wait = 0 } end
            if f.hit.press ~= false then pressKey(game, f.hit.press or "a") end
          end
        elseif hit and not sameRow(hit, f.hit) then
          if hit.select then hit.select() end
          pressKey(game, "a")
        elseif f.hit.dragCancel then
          f.hit.dragCancel()
        end
        return true
      end
      return next(game, ev)
    end)
    return
  end

  local function click(game, state, hit, aimed)
    if hit.select then hit.select() end
    hovered.state, hovered.key = state, hit.x .. ":" .. hit.y
    -- a walk is an explicit click on a row of its own: it never waits to be aimed
    if hit.walk then walking = { fn = hit.walk, state = state, wait = 0 } end
    if aimed then
      -- activate: something only a click does, never hover
      if hit.activate then hit.activate() end
      -- press = false: selecting is the whole action (a tab, a map spot)
      if hit.press ~= false then pressKey(game, hit.press or "a") end
    else
      armed.ok = true -- this click aimed it; the next one confirms
    end
  end

  -- a game that captures the mouse (a first-person camera) has no cursor
  -- to click with, and uses the buttons itself: stay out of it
  local function captured()
    local ok, relative = pcall(function() return love.mouse.getRelativeMode() end)
    return ok and relative == true
  end

  -- Dialogue speeds up while A or B is kept down: a left click on the text
  -- box, the cutscene or the thing in front of the player, and the right
  -- button, are kept down as long as the mouse button is.
  local function letGo(button)
    local token = keptDown[button]
    keptDown[button] = nil
    if token then pcall(mod.input.release, mod.input, token) end
  end

  local function handlePointer(next, game, ev)
    if not enabled() or type(ev) ~= "table" or ev.source ~= "mouse"
        or not (game and game.input) or captured() then
      return next(game, ev)
    end
    -- gameX/gameY: the pointer in the game viewport's own space, the space
    -- both Renderer (Gen 1) and the render.hud viewport (Gen 2) lay out in;
    -- equal to x/y unless a companion view shares the window
    local px, py = ev.gameX or ev.x, ev.gameY or ev.y
    pointerX, pointerY = px, py
    local top = topOf(game)
    if drag and drag.state ~= top then drag = nil end

    if ev.phase == "moved" then
      local regions, hit, state = regionsAt(game, px, py)
      if drag then
        if not drag.started and hit and not sameRow(hit, drag.hit) then
          drag.started = true
          if drag.hit.dragStart then drag.hit.dragStart() end
        end
        if drag.started and hit and hit.select then
          hit.select()
          hovered.state, hovered.key = state, hit.x .. ":" .. hit.y
        end
      elseif regions and arm(state, px, py, hit, regions.page) then
        hoverTo(state, hit)
        -- a screen may want every move (the map frame stays lit), gutters too
        local onMove = (hit and hit.onMove) or regions.onMove
        if onMove then onMove() end
      end
      return next(game, ev)
    end

    -- focus loss: the release will never come
    if ev.phase == "cancelled" then
      if drag and drag.started and drag.hit.dragCancel then drag.hit.dragCancel() end
      drag = nil
      for button in pairs(keptDown) do letGo(button) end
      return next(game, ev)
    end

    if ev.phase == "released" then
      if keptDown[ev.button or 1] then letGo(ev.button or 1) return true end
      if not drag or (ev.button or 1) ~= 1 then return next(game, ev) end
      local d = drag
      drag = nil
      local _, hit, state = regionsAt(game, px, py)
      if d.started and d.hit.drop then
        d.hit.drop(hit)
      elseif not d.started then
        if sameRow(hit, d.hit) then click(game, state, hit, d.aimed) end
      elseif hit and not sameRow(hit, d.hit) then
        if hit.select then hit.select() end
        pressKey(game, "a")
      elseif d.hit.dragCancel then
        d.hit.dragCancel()
      end
      return true
    end

    if ev.phase ~= "pressed" then return next(game, ev) end
    local button = ev.button or 1
    -- GBA shoulders on the side buttons (back = L, forward = R); the keys
    -- Q / E keep working. mod.input only knows the d-pad, A, B, START and
    -- SELECT, so this presses the engine's own L / R with a source of ours.
    if adapter.shoulders and (button == 4 or button == 5) and ev.source == "mouse" then
      local input = game and game.input
      if input and input.sourcePress then
        local src = "mod:mouse_touch_support:side"
        local lr = button == 4 and "l" or "r"
        pcall(input.sourcePress, input, lr, src)
        pcall(input.sourceRelease, input, lr, src)
      end
      return true
    end
    if button == 1 then
      local regions, hit, state = regionsAt(game, px, py)
      local aimed = regions and arm(state, px, py, hit, regions.page)
      if hit and hit.dragKey then
        if hit.select then hit.select() end
        drag = { state = state, hit = hit, aimed = aimed, started = false }
        return true
      end
      if hit then
        click(game, state, hit, aimed)
        return true
      end
      -- a known menu ignores clicks between its rows
      -- (unless it is a reading page that also has a few targets)
      if regions and not regions.advance then return true end
      -- no row here: A only if the click is on something that takes it
      local current = topOf(game)
      if not (adapter.tap and adapter.tap(game, current, px, py)) then
        return next(game, ev)
      end
    end
    local btn = FALLBACK[button]
    local own = false
    -- a screen may give the other buttons a job of its own (a map's info on
    -- the middle one), at the spot they point at
    if button ~= 1 then
      local regions, hit = regionsAt(game, px, py)
      local named = regions and regions.buttons and regions.buttons[button]
      if named then
        if hit and hit.select then hit.select() end
        btn, own = named, true
      end
    end
    if not btn then return next(game, ev) end
    if (button == 1 or button == 2) and not own and mod.input.press then
      letGo(button)
      keptDown[button] = mod.input:press(game, btn)
      return true
    end
    pressKey(game, btn)
    return true
  end

  -- A click we answered on press is ours to the end: its release must not
  -- reach another mod that would read it as a tap of its own (Gen 3 Boxes
  -- answers mouse taps on the PC screen on release, which made every click
  -- a double A). The release still runs our own drag logic first.
  local swallow = {}
  mod.hooks:wrap("input.pointer", function(next, game, ev)
    local mouse = type(ev) == "table" and ev.source == "mouse"
    local button = mouse and (ev.button or 1)
    if mouse and ev.phase == "cancelled" then swallow = {} end
    if mouse and ev.phase == "released" and swallow[button] then
      swallow[button] = nil
      handlePointer(function() return true end, game, ev)
      return true
    end
    -- only a click WE answered is swallowed; a press another mod consumed
    -- down the chain is theirs, and its release must reach them too
    local passedOn = false
    local result = handlePointer(function(...) passedOn = true return next(...) end, game, ev)
    if mouse and ev.phase == "pressed" and result == true and not passedOn then swallow[button] = true end
    return result
  end, adapter.hookPriority)

  -- The wheel never moves a menu cursor itself: in a list longer than its
  -- box it scrolls the view and the cursor lands on whatever row is now
  -- under the pointer; in a short menu it does nothing (and does not zoom).
  -- A screen may instead name a button for it (a quantity box counts up
  -- and down, exactly like the d-pad).
  mod.hooks:wrap("input.wheel", function(next, game, dy)
    if not enabled() or not (game and game.input) or not dy or dy == 0 then
      return next(game, dy)
    end
    local state = topOf(game)
    local changed, known, tapped = scrollBy(game, state, dy > 0 and -1 or 1)
    if not known then return next(game, dy) end
    -- after a button the screen moves its own cursor on its next step
    if tapped or not changed or type(adapter.regions(game, state)) ~= "table" then return end
    if pointerX then
      local _, hit = regionsAt(game, pointerX, pointerY)
      hovered.state, hovered.key = state, hit and (hit.x .. ":" .. hit.y) or nil
      if hit and hit.hover ~= false and hit.select then hit.select() end
    end
  end, adapter.hookPriority)
end
