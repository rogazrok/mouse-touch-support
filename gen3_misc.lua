-- Gen 3: cutscenes and pages read past with a click, the TM CASE, the BERRY
-- POUCH and the scripts' list menus.
return function(kit)
  local try, call, row, rows = kit.try, kit.call, kit.row, kit.rows

  local function updown(delta) return delta < 0 and "up" or "down" end
  local Choice = try("src.ui.game3.choice")

  -- ---- cutscenes: a click anywhere, unless they are asking ---------------
  local function asking()
    if Choice and Choice.active then return kit.choiceRows() end
  end
  for _, id in ipairs({ "evolution_scene", "egg_hatch", "credits", "rse_credits",
    "hall_of_fame", "diploma", "rs_diploma", "trade_scene", "whiteout_rush", "frlg_mail",
    "rse_mail", "rs_mail", "rayquaza_scene", "cable_car", "minigame_records",
    "trainer_tower_records", "rse_trainer_hill_records", "rs_glass_workshop" }) do
    kit.screen(id, { regions = asking, tap = kit.anywhere })
  end
  -- the Hall of Fame on the PC pages through its Pokémon
  kit.screen("hall_of_fame_pc", { tap = kit.anywhere,
    scroll = function(_, delta) return updown(delta) end })

  -- Ruby / Sapphire draw the nickname question inside the hatching scene
  kit.screen("rs_egg_hatch", {
    regions = function(ctx)
      local scene = ctx.mod._scene
      if scene and scene.choice ~= nil then
        return rows({}, 184, 72, 40, 16, 2, 0, function(i) scene.choice = i - 1 end)
      end
      return asking()
    end,
    tap = kit.anywhere,
  })

  -- ---- TM CASE and BERRY POUCH (FireRed / LeafGreen) ---------------------
  local Bag = try("src.core.game3.bag")
  local function count(mod, pocket)
    local list = Bag and call(Bag.listPocket, mod._bag, pocket)
    return (list and #list or 0) + 1
  end

  local function case(spec)
    return {
      regions = function(ctx)
        local mod = ctx.mod
        local mode = mod.mode
        if mode == "sell" then return kit.sellRows(mod._sell) end
        if mode == "message" then return end
        local out = { page = spec.pocket .. "/" .. tostring(mode) }
        if mode == "list" then
          local shown = math.max(0, math.min(spec.shown, count(mod, spec.pocket) - (mod.scroll or 0)))
          return rows(out, spec.x, 8, 232 - spec.x, 16, shown, mod.scroll,
            function(i) mod.cursor = i end)
        elseif mode == "action" then
          return rows(out, 176, spec.actionY, 56, 16, spec.actions, 0,
            function(i) mod.actionCursor = i end)
        elseif mode == "toss_select" then
          return kit.quantity(out, 192, 120, 40, 32)
        elseif mode == "toss_confirm" then
          return rows(out, 184, 122, 48, 16, 2, 0, function(i) mod.yesNoCursor = i end)
        end
        return out
      end,
      tap = kit.textBox,
      scroll = function(ctx, delta)
        local mod = ctx.mod
        if mod.mode == "toss_select" then return updown(delta) end
        if mod.mode == "sell" and mod._sell then
          return mod._sell.state == "qty" and updown(delta)
        end
        if mod.mode ~= "list" then return false end
        return kit.scrollList(mod, "cursor", "scroll", delta, spec.shown, count(mod, spec.pocket))
      end,
    }
  end
  kit.screen("tm_case", case({ pocket = "TM_CASE", x = 80, shown = 5, actionY = 104, actions = 3 }))
  -- (Berry Crush's own pouch shares this layer name and has no mode: keys only)
  kit.screen("berry_pouch", case({ pocket = "BERRY_POUCH", x = 88, shown = 7, actionY = 88, actions = 4 }))

  -- ---- scripted list menus (scripting/natives_listmenu.lua) --------------
  kit.screen("script_list_menu", {
    regions = function(ctx)
      local menu = ctx.mod
      if not (menu.open and menu.labels) then return end
      local shown = 0
      for i = 1, menu.maxShowed do
        if menu.labels[menu.scroll + i] then shown = i end
      end
      return rows({}, menu.left * 8, menu.top * 8, menu.width * 8, 14, shown, 0,
        function(i) menu.row = i end)
    end,
    scroll = function(ctx, delta)
      local menu = ctx.mod
      return kit.slide(menu, delta, menu.maxShowed, menu.count)
    end,
  })

  -- a src/ui/game3/list_menu.lua instance, wherever a screen holds one
  function kit.listRows(list, out)
    if not (list and list.items and list.rowY) then return out end
    local tpl = list.template or {}
    local x = (tpl.left or tpl.tilemapLeft or 0) * 8
    local w = (tpl.width or tpl.w or 28) * 8
    local h = list.rowHeight or 16
    for i = 0, (call(list.shown, list) or 0) - 1 do
      local y = call(list.rowY, list, i)
      if y then row(out, x, y, w, h, function() list.row = i end) end
    end
    return out
  end
  function kit.listScroll(list, delta)
    if not (list and list.items) then return false end
    return kit.slide(list, delta, call(list.shown, list) or 0, #list.items)
  end
end
