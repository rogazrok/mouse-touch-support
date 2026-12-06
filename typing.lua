-- Typing on the real keyboard wherever the game shows an on-screen one:
-- names (player, rival, Pokémon, boxes), mail, the cable club's address and
-- the bank's amount. Through the official input.key hook; the screen's own
-- methods or fields take the characters, with its own length limits.
--
-- On those screens letter keys type instead of acting as buttons. Backspace
-- deletes, Enter finishes, Shift (or Caps Lock) gives capitals, and the
-- on-screen keyboard shows that case while it is held. Arrows, Escape and the
-- F keys keep doing what they did.
return function(mod, generation, topOf, namingPages)
  local function try(name)
    local ok, value = pcall(require, name)
    return ok and type(value) == "table" and value or nil
  end
  -- Gen 1 / 2 keep a stack on the game; the Gen 3 adapter says what is on top
  local function top(game)
    if topOf then return topOf(game) end
    return game and game.stack and game.stack:top()
  end
  local function isA(obj, class)
    -- a Gen 3 screen is a module, not a class: its handler brings a test
    if type(class) == "function" then return class(obj) end
    if not class or type(obj) ~= "table" then return false end
    local mt, depth = getmetatable(obj), 0
    while type(mt) == "table" and depth < 8 do
      if mt == class or mt.__index == class then return true end
      mt, depth = getmetatable(mt), depth + 1
    end
    return false
  end

  -- key -> character, plain and with Shift (US positions)
  local SHIFTED = { ["9"] = "(", ["0"] = ")", [";"] = ":", ["/"] = "?", ["1"] = "!" }
  local PLAIN = { space = " ", ["-"] = "-", [","] = ",", ["."] = ".", ["/"] = "/",
    [";"] = ";", ["["] = "[", ["]"] = "]", ["kp."] = ".", ["kp-"] = "-", ["kp/"] = "/" }
  -- a Russian layout reports Cyrillic keys: read them by their place
  local CYRILLIC = {}
  do
    local ru = "йцукенгшщзфывапролдячсмить"
    local en = "qwertyuiopasdfghjklzxcvbnm"
    local i = 0
    for letter in ru:gmatch("[\208-\209][\128-\191]") do
      i = i + 1
      CYRILLIC[letter] = en:sub(i, i)
    end
  end

  local held, caps = {}, false

  local function character(key)
    key = CYRILLIC[key] or key
    local shift = (held.lshift or held.rshift) and true or false
    if key:match("^%a$") then
      if shift ~= caps then return key:upper() end
      return key:lower()
    end
    if shift and SHIFTED[key] then return SHIFTED[key] end
    return key:match("^%d$") or key:match("^kp(%d)$") or PLAIN[key]
  end

  local function isEnter(key) return key == "return" or key == "kpenter" end

  -- a key this module owns on a typing screen, character or not
  local function typingKey(key)
    return key == "backspace" or isEnter(key) or character(key) ~= nil
      or key == "'" or key == "=" or key == "`" or key == "\\"
  end

  -- is `ch` a cell of the board? "." is spelt <DOT> in Gen 1
  local function onBoard(board, ch)
    for _, line in ipairs(board or {}) do
      for _, cell in pairs(line) do
        if cell == ch then return cell end
        if ch == "." and cell == "<DOT>" then return cell end
      end
    end
  end
  -- either case page may hold it
  local function cellFor(state, method, ch)
    local lower = state.lower
    local found
    for _, page in ipairs({ false, true }) do
      state.lower = page
      local ok, board = pcall(state[method], state)
      found = ok and onBoard(board, ch) or nil
      if found then break end
    end
    state.lower = lower
    return found
  end

  local handlers = {}
  local function screen(name, handler, casePages)
    local class = try(name)
    if class then handlers[#handlers + 1] = { class, handler, casePages } end
  end

  if generation == 1 then
    -- src/ui/NamingScreen.lua: typed glyphs live in state.glyphs
    screen("src.ui.NamingScreen", function(state, key)
      if state.choosing or (state.whiteout or 0) > 0 or not state.glyphs then return false end
      if not typingKey(key) then return false end
      if key == "backspace" then
        table.remove(state.glyphs)
      elseif isEnter(key) then
        state:confirm()
      else
        local ch = character(key)
        local cell = ch and cellFor(state, "grid", ch)
        if cell and #state.glyphs < state.maxLen then
          state.glyphs[#state.glyphs + 1] = cell
          if #state.glyphs >= state.maxLen then state:jumpToEnd() end
        end
      end
      return true
    end, true)

    -- src/link/LinkState.lua: the host's address, slot by slot
    screen("src.link.LinkState", function(state, key, game)
      if state.stage ~= "addrEntry" or not (state.addr and typingKey(key)) then return false end
      local addr = state.addr
      local function put(ch)
        local at = addr.charset and addr.charset:find(ch, 1, true)
        if at then addr.chars[addr.pos] = at end
        return at ~= nil
      end
      if key == "backspace" then
        -- a slot just filled at the very end is erased in place first
        if addr.pos < addr.length or not put(" ") or addr.erased then
          addr.pos = math.max(1, addr.pos - 1)
          put(" ")
          addr.erased = nil
        else
          addr.erased = true
        end
      elseif isEnter(key) then
        mod.input:tap(game, "a")
      else
        local ch = character(key)
        if ch and ch ~= " " and put(ch) then
          addr.pos = math.min(addr.length, addr.pos + 1)
          addr.erased = nil
        end
      end
      return true
    end)
  elseif generation == 3 then
    -- src/ui/game3/naming.lua: the keyboard is a module with its state in
    -- _state; the typed name lives there as text
    local Naming = try("src.ui.game3.naming")
    local function state(token)
      if not (token and token.id == "@naming" and Naming) then return nil end
      local st = Naming._state
      return st and not st.finished and st or nil
    end
    local function chars(text)
      local out = {}
      for ch in tostring(text or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        out[#out + 1] = ch
      end
      return out
    end
    -- the keyboard draws curly quotes where a real one types straight ones
    local TYPED = { ["'"] = "\226\128\153", ['"'] = "\226\128\157" }
    local function cell(st, ch)
      for _, page in ipairs(namingPages(st)) do
        for _, line in ipairs(page.rows) do
          for _, c in ipairs(line) do
            if c == ch or (TYPED[ch] and c == TYPED[ch]) then return c end
          end
        end
      end
    end
    if Naming then
      local spec = { function(token) return state(token) ~= nil end,
        function(token, key, game)
          local st = state(token)
          if not typingKey(key) then return false end
          -- "sent to the PC" pages after a catch: only Enter means anything
          if st.pcPages then
            if isEnter(key) then mod.input:tap(game, "a") end
            return true
          end
          local typed = chars(st.name)
          if key == "backspace" then
            table.remove(typed)
            st.name, st.fullNameWait = table.concat(typed), nil
          elseif isEnter(key) then
            -- OK, then A: the screen finishes the name its own way
            local page = namingPages(st)[st.page]
            local line = page and page.rows[4]
            if line then st.col, st.row, st.btn = #line + 1, 4, 3 end
            mod.input:tap(game, "a")
          else
            local ch = character(key)
            local found = ch and (ch == " " and " " or cell(st, ch))
            if found and #typed < (st.maxLen or 7) then st.name = st.name .. found end
          end
          return true
        end,
        function(token, capital)
          local st = state(token)
          for i, page in ipairs(st and namingPages(st) or {}) do
            if page.id == (capital and "UPPER" or "LOWER") then
              st.page, st.swapT, st.swapTo = i, nil, nil
              if st.col > #(page.rows[st.row] or {}) then st.col = #(page.rows[st.row] or {}) + 1 end
            end
          end
        end }
      handlers[#handlers + 1] = spec
    end
    -- the Union Room chat (core/game3/link/chat.lua): a message is a list of
    -- characters its own keyboard can write
    local Chat = try("src.core.game3.link.chat")
    local function writing(token)
      return Chat and token and token.id == "union_chat" and Chat.state == "on"
        and Chat.routine == "input" and not Chat.slide
    end
    local function written(ch)
      if ch == " " then return ch end
      for page = 0, 1 do
        for line = 0, (Chat.KB_ROWS or 10) - 1 do
          local ok, keys = pcall(Chat.keyboardRow, page, line)
          for _, key in ipairs(ok and keys or {}) do
            if key == ch or (ch == "'" and key == "’") then return key end
          end
        end
      end
    end
    if Chat then
      handlers[#handlers + 1] = { writing,
        function(token, key, game)
          if not (writing(token) and typingKey(key)) then return false end
          if key == "backspace" then
            -- an empty line stays: leaving the chat is B (right click)
            if #(Chat.buffer or {}) > 0 then pcall(Chat.deleteLast) end
          elseif isEnter(key) then
            if #(Chat.buffer or {}) > 0 then mod.input:tap(game, "start") end
          else
            local ch = character(key)
            local found = ch and written(ch)
            if found and #Chat.buffer < (Chat.MAX_LENGTH or 15) then
              Chat.lastPos = #Chat.buffer
              Chat.buffer[#Chat.buffer + 1] = found
            end
          end
          return true
        end,
        function(token, capital)
          if writing(token) and Chat.page < 2 then Chat.page = capital and 0 or 1 end
        end }
    end
  else
    -- src/ui/gen2/NamingScreen.lua and MailCompose.lua share the methods
    local function compose(method)
      return function(state, key)
        if not typingKey(key) then return false end
        if key == "backspace" then
          state:deleteCharacter()
        elseif isEnter(key) then
          state:accept()
        else
          local ch = character(key)
          if ch == " " then
            state:addCharacter(ch)
          elseif ch then
            state:addCharacter(cellFor(state, method, ch))
          end
        end
        return true
      end
    end
    screen("src.ui.gen2.NamingScreen", compose("rows"), true)
    screen("src.ui.gen2.MailCompose", compose("rows"), true)

    -- src/ui/gen2/BankOfMom.lua: six digits, left to right
    screen("src.ui.gen2.BankOfMom", function(state, key, game)
      local digit = tonumber(character(key) or "")
      if isEnter(key) then
        mod.input:tap(game, "a")
        return true
      end
      if not digit or state.done then return false end
      local place = 10 ^ (5 - state.position)
      local old = math.floor(state.amount / place) % 10
      state.amount = math.min(999999, state.amount + (digit - old) * place)
      state.position = math.min(5, state.position + 1)
      return true
    end)
  end

  -- The on-screen keyboard follows the real one: small letters, capitals
  -- while Shift is held (or with Caps Lock). It is set when a keyboard screen
  -- opens and when that case changes, so its own case key keeps working with
  -- the mouse in between. Phones start out as the game has it until a real
  -- key is typed.
  local mobile = false
  local Orientation = try("src.core.Orientation")
  if Orientation then
    local okA, android = pcall(Orientation.isAndroid)
    local okI, ios = pcall(Orientation.isIOS)
    mobile = ((okA and android) or (okI and ios)) and true or false
  end
  local hasKeyboard = not mobile
  local shownOn, shownCapital

  -- the screen on top, if it is a keyboard with two case pages
  local function caseScreen(game)
    local state = top(game)
    if not state or state.choosing then return end
    for _, entry in ipairs(handlers) do
      if entry[3] and isA(state, entry[1]) then return state, entry[3] end
    end
  end

  local function followCase(game)
    if not hasKeyboard or mod.options:get("keyboard_typing") == "off" then return end
    local state, pages = caseScreen(game)
    if not state then return end
    local capital = ((held.lshift or held.rshift) and true or false) ~= caps
    if state ~= shownOn or capital ~= shownCapital then
      shownOn, shownCapital = state, capital
      if type(pages) == "function" then pages(state, capital)
      else state.lower = not capital end
    end
  end

  mod.hooks:wrap("input.step", function(next, game, dt)
    followCase(game)
    return next(game, dt)
  end)

  local swallowed = {}
  local function isShift(key) return key == "lshift" or key == "rshift" end

  mod.hooks:wrap("input.key", function(next, game, ev)
    if type(ev) ~= "table" or type(ev.key) ~= "string" then return next(game, ev) end
    local key = ev.key
    local down = ev.phase == "pressed"
    if key == "lshift" or key == "rshift" or key == "lctrl" or key == "rctrl"
        or key == "lalt" or key == "ralt" then
      held[key] = down or nil
      if isShift(key) then
        -- the game binds Shift to SELECT, and SELECT flips the case page:
        -- on a keyboard screen Shift is only Shift
        if down and caseScreen(game)
            and mod.options:get("keyboard_typing") ~= "off" then
          hasKeyboard = true
          swallowed[key] = true
          followCase(game)
          return
        elseif not down and swallowed[key] then
          swallowed[key] = nil
          followCase(game)
          return
        end
      end
      followCase(game)
      return next(game, ev)
    end
    if key == "capslock" then
      if down then caps = not caps end
      followCase(game)
      return next(game, ev)
    end
    if not down then
      -- the release of a typed key must not reach the buttons either
      if swallowed[key] then swallowed[key] = nil; return end
      return next(game, ev)
    end
    if mod.options:get("keyboard_typing") == "off"
        or held.lctrl or held.rctrl or held.lalt or held.ralt then
      return next(game, ev)
    end
    local state = top(game)
    if state then
      for _, entry in ipairs(handlers) do
        if isA(state, entry[1]) then
          if entry[2](state, key, game) then
            hasKeyboard = true
            followCase(game)
            swallowed[key] = true
            return
          end
          break
        end
      end
    end
    return next(game, ev)
  end)
end
