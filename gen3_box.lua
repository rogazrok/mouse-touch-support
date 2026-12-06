-- Gen 3: the Pokémon Storage System (src/ui/game3/box_storage_ui.lua) and the
-- release question in it (release_seq.lua).
return function(kit)
  local try, call, row, rows, key = kit.try, kit.call, kit.row, kit.rows, kit.key

  local Release = try("src.ui.game3.release_seq")
  local Storage = try("src.core.game3.storage")

  local function updown(delta) return delta < 0 and "up" or "down" end
  local function rs() return kit.family() == "rs" end

  -- Ruby / Sapphire menus hug the right edge, above a one-line message
  local function nativeRows(out, count, set)
    return rows(out, 144, (15 - count * 2) * 8, 88, 16, count, 0, set)
  end

  -- ---- dragging a Pokémon (MOVE POKéMON) ----------------------------------
  -- The drag is the game's own pick up and put down (Storage.pickUpMon /
  -- placeHeldMon), so the hand shows what it carries; dropping onto another
  -- Pokémon swaps the two, dropping nowhere puts it back.
  local Policy = try("src.ui.game3.rs.storage_policy")
  local drag -- { ui, origin }

  local function refuse(ui, name)
    ui._status = (Policy and call(Policy.text, name)) or ""
    ui.mode = "message"
  end

  local function putDown(ui)
    ui.holdingMon, ui.holdingSource, ui._holdingOrigin = nil, nil, nil
  end

  local function cancelDrag()
    local d = drag
    drag = nil
    if not (d and Storage and d.ui.holdingMon) then return end
    -- if it cannot go back, it stays in the hand, as with the keys
    if call(Storage.restoreHeldMon, d.ui._session, d.ui.holdingMon, d.origin) then putDown(d.ui) end
  end

  local function startDrag(ui, loc, slot)
    if not Storage or ui.holdingMon then return end
    local session = ui._session
    local boxId = loc == "box" and (call(Storage.ensure, session) or {}).currentBox or nil
    if loc == "party" and rs() and Policy and not call(Policy.canRemoveParty, session, slot) then
      return refuse(ui, "LastPoke")
    end
    local mon = call(Storage.pickUpMon, session, loc, slot, boxId)
    if not mon then return end
    local origin = { loc = loc, boxId = boxId, slot = slot }
    ui.holdingMon, ui.holdingSource, ui._holdingOrigin = mon, origin, origin
    drag = { ui = ui, origin = origin }
  end

  local function dropOn(target)
    local d = drag
    if not d then return end
    local ui, held = d.ui, d.ui.holdingMon
    local ref = target and target.ref
    if not (ref and held) or ui.mode == "message" then return cancelDrag() end
    local session = ui._session
    local boxId = ref.loc == "box" and (call(Storage.ensure, session) or {}).currentBox or nil
    local there
    if ref.loc == "party" then
      there = session.party and session.party[ref.slot]
    else
      local box = (call(Storage.ensure, session) or {}).boxes
      there = box and box[boxId] and box[boxId].mons[ref.slot]
    end
    -- Ruby / Sapphire's own refusals, for both Pokémon of a swap
    if rs() and Policy then
      local why
      if ref.loc == "box" and call(Policy.hasMail, held) then why = "PleaseRemoveMail"
      elseif ref.loc == "party" and not call(Policy.canReplaceParty, session, ref.slot, held) then why = "LastPoke"
      elseif there and d.origin.loc == "box" and call(Policy.hasMail, there) then why = "PleaseRemoveMail" end
      if why then cancelDrag() return refuse(ui, why) end
    end
    local ok, back = call(Storage.placeHeldMon, session, held, ref.loc, ref.slot, boxId, d.origin)
    if not ok then return cancelDrag() end
    drag = nil
    putDown(ui)
    if not back then return end
    local returned
    if d.origin.loc == "box" then
      returned = call(Storage.placeHeldMon, session, back, "box", d.origin.slot, d.origin.boxId,
        { loc = ref.loc, boxId = boxId, slot = ref.slot })
    else
      returned = call(Storage.restoreHeldMon, session, back, d.origin)
    end
    if not returned then ui.holdingMon, ui.holdingSource, ui._holdingOrigin = back, d.origin, d.origin end
  end

  -- `loc, slot`: where a drag can end, and begin if a Pokémon is there
  local function dragRow(ui, r, loc, slot)
    if ui.subMode ~= "move" then return r end
    r.ref = { loc = loc, slot = slot }
    local mon
    if loc == "party" then
      mon = ui._session and ui._session.party and ui._session.party[slot]
    else
      local store = Storage and call(Storage.ensure, ui._session)
      local box = store and store.boxes[store.currentBox or 1]
      mon = box and box.mons[slot]
    end
    if drag or (mon and not ui.holdingMon) then
      r.dragKey = loc .. slot
      r.dragStart = function() startDrag(ui, loc, slot) end
      r.drop, r.dragCancel = dropOn, cancelDrag
    end
    return r
  end

  local over -- the arrow a dragged Pokémon is resting on: one page per visit
  local function page(ui, delta)
    local store = Storage and call(Storage.ensure, ui._session)
    local total = Storage and Storage.TOTAL_BOXES_COUNT or 14
    if store then store.currentBox = ((store.currentBox or 1) - 1 + delta) % total + 1 end
  end

  local function boxRows(ctx)
    local ui = ctx.mod
    if Release and call(Release.isActive) then
      local out = { page = "release/" .. tostring(Release.state) }
      if Release.state ~= "confirm" then return end
      local function set(i) Release.yesNoCursor = i end
      if rs() then return rows(out, 192, 88, 40, 16, 2, 0, set) end
      return rows(out, 168, 66, 48, 16, 2, 0, set)
    end
    local presentation = ui._presentation
    if presentation and call(presentation.busy, presentation) then return {} end
    local mode = ui.mode
    if mode == "message" or mode == "deposit_box_full" then return end
    local out = { page = "box/" .. tostring(mode) }
    if mode == "markings" then
      -- Ruby / Sapphire MARK menu (rs/storage_markings.lua): four marks, OK, CANCEL
      local m = ui._markings
      if not m then return out end
      return rows(out, 184, 24, 48, 16, 6, 0, function(i) m.cursor = i - 1 end)
    end
    if drag and (drag.ui ~= ui or not ui.holdingMon) then drag = nil end
    if mode == "browse" then
      local function at(slot) return function() ui.cursorSlot, over = slot, nil end end
      -- PARTY POKéMON: a carried Pokémon resting on it opens the party
      row(out, 80, 0, 88, 16, function()
        if drag then ui.mode, ui.drawerOpen, ui.partyCursor = "party_drawer", true, 1
        else ui.cursorSlot = -10 end
      end)
      row(out, 168, 0, 72, 16, at(-20)) -- CLOSE BOX
      -- the box's own arrows page the boxes; its name opens the box menu
      for _, arrow in ipairs({ { 84, -1, "left" }, { 220, 1, "right" } }) do
        row(out, arrow[1], 16, 16, 20, function()
          if not drag then ui.cursorSlot = 0
          elseif over ~= arrow[2] then over = arrow[2] page(ui, arrow[2]) end
        end, { press = arrow[3] })
      end
      row(out, 100, 16, 120, 20, at(0))
      for slot = 1, 30 do
        local c, r = (slot - 1) % 6, math.floor((slot - 1) / 6)
        dragRow(ui, row(out, 84 + c * 24, 36 + r * 24, 24, 24, at(slot)), "box", slot)
      end
      return out
    elseif mode == "party_drawer" then
      local function at(i) return function() ui.partyCursor, ui.drawerOpen = i, true end end
      dragRow(ui, row(out, 84, 44, 44, 40, at(1)), "party", 1)
      for i = 2, 6 do dragRow(ui, row(out, 132, 6 + (i - 2) * 24, 44, 24, at(i)), "party", i) end
      row(out, 132, 130, 56, 22, at(7))
      -- carried out to the right, the party closes over the box again
      -- (the strip is there all along, so that leaving the party starts the
      -- drag; without one it does nothing)
      if ui.subMode == "move" then
        row(out, 188, 0, 52, 160, function()
          if drag then ui.mode, ui.drawerOpen, ui.cursorSlot, over = "browse", false, 1, nil end
        end, { hover = false, press = false })
      end
      return out
    elseif mode == "action_menu" then
      local n = #(ui._activeActions or {})
      local function set(i) ui.actionCursor = i end
      if rs() then return nativeRows(out, n, set) end
      local party = ui._actionSource == "party" or ui.drawerOpen
      return rows(out, party and 88 or 104, party and 32 or 40, 80, 16, n, 0, set)
    elseif mode == "box_menu" then
      local function set(i) ui.boxMenuCursor = i end
      if rs() then
        local Policy = try("src.ui.game3.rs.storage_policy")
        local list = Policy and call(Policy.boxActions) or {}
        return nativeRows(out, #list, set)
      end
      return rows(out, 40, 24, 96, 16, 3, 0, set)
    elseif mode == "pick_wallpaper_group" then
      return nativeRows(out, 4, function(i) ui._wallpaperGroup = i end)
    elseif mode == "pick_wallpaper" then
      if rs() then
        local base = ((ui._wallpaperGroup or 1) - 1) * 4
        return nativeRows(out, 4, function(i) ui.wallpaperCursor = base + i end)
      end
      -- four names from the cursor on: hovering would spin the list, so a
      -- click picks the one it is on
      local first = ui.wallpaperCursor or 1
      local Chrome = try("src.ui.game3.pc_chrome")
      local count = #((Chrome and call(Chrome.wallpaperNames)) or {})
      if count < 1 then count = 16 end
      for i = 1, 4 do
        row(out, 40, 32 + (i - 1) * 14, 112, 14, nil, { hover = false,
          activate = function() ui.wallpaperCursor = (first + i - 2) % count + 1 end })
      end
      return out
    elseif mode == "pick_box" then
      if rs() then
        key(out, 80, 40, 32, 64, "left")
        key(out, 208, 40, 32, 64, "right")
        row(out, 112, 40, 96, 64, nil)
        return out
      end
      key(out, 96, 64, 32, 48, "left")
      key(out, 192, 64, 32, 48, "right")
      row(out, 128, 64, 64, 48, nil)
      return out
    end
    return out
  end

  kit.screen("box_storage", {
    regions = boxRows,
    tap = kit.textBox,
    scroll = function(ctx, delta)
      local ui = ctx.mod
      if Release and call(Release.isActive) then return false end
      if ui.mode == "browse" then
        if drag then page(ui, delta) return true end
        ui.cursorSlot = 0 -- on the box name, left / right page the boxes
        return delta < 0 and "left" or "right"
      elseif ui.mode == "pick_box" then
        return delta < 0 and "left" or "right"
      elseif ui.mode == "pick_wallpaper" then
        return updown(delta)
      end
      return false
    end,
  })
end
