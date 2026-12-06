-- Static audit of the mod's click zones. Reads the mod's source, pulls out
-- every zone written with literal numbers, and reports the patterns that
-- caused real bugs: a zone that another, earlier one covers (first match
-- wins), and zones outside the screen.
--   lovec tests/audit <modDir>
local MODDIR
local function read(p) local f = io.open(p, "rb"); if not f then return nil end local s = f:read("*a"); f:close(); return s end

local function evalNum(expr)
  expr = expr:gsub("^%s+", ""):gsub("%s+$", "")
  if expr == "" or expr:find("[^%d%.%+%-%*/%(%)%s]") then return nil end
  local fn = loadstring("return " .. expr)
  if not fn then return nil end
  local ok, v = pcall(fn)
  return ok and type(v) == "number" and v or nil
end

-- split the argument list of a call at top-level commas
local function args(s)
  local out, depth, cur = {}, 0, ""
  for c in s:gmatch(".") do
    if c == "(" or c == "{" then depth = depth + 1 elseif c == ")" or c == "}" then depth = depth - 1 end
    if c == "," and depth == 0 then out[#out + 1] = cur; cur = "" else cur = cur .. c end
  end
  out[#out + 1] = cur
  return out
end

local files = {}
for f in (read(MODDIR and (MODDIR .. "/tests/audit_files.txt") or "") or ""):gmatch("[^\r\n]+") do files[#files + 1] = f end

local report, problems = {}, 0
local function say(s) report[#report + 1] = s end

local function audit(file, text)
  -- builders: split at function starts and kit.screen blocks
  local builders, cur = {}, { name = "(top)", line = 1, rects = {} }
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
  local lineNo = 0
  for line in (text .. "\n"):gmatch("(.-)\n") do
    lineNo = lineNo + 1
    if line:match("^%s%s?%s?%s?local function ") or line:match("^%s%s?%s?%s?function ") or line:match("kit%.screen%(") then
      builders[#builders + 1] = cur
      cur = { name = line:gsub("^%s+", ""):sub(1, 60), line = lineNo, rects = {} }
    end
    for call, rest in line:gmatch("([%w_%.]*)%(out,%s*([^%)]*)") do
      if call == "row" or call == "key" or call == "kit.row" or call == "kit.key" or call == "arrow" then
        local a = args(rest)
        local x, y, w, h = evalNum(a[1] or ""), evalNum(a[2] or ""), evalNum(a[3] or ""), evalNum(a[4] or "")
        if x and y and w and h then
          cur.rects[#cur.rects + 1] = { x = x, y = y, w = w, h = h, line = lineNo, text = line:gsub("^%s+", ""):sub(1, 70) }
        end
      end
    end
  end
  builders[#builders + 1] = cur
  local total = 0
  for _, b in ipairs(builders) do total = total + #b.rects end
  say(('%s: %d zones in %d builders'):format(file, total, #builders))
  for _, b in ipairs(builders) do
    for i = 1, #b.rects do
      local r = b.rects[i]
      if r.w <= 0 or r.h <= 0 then
        problems = problems + 1
        say(("- %s:%d EMPTY zone: `%s`"):format(file, r.line, r.text))
      end
      if r.x < 0 or r.y < 0 or r.x + r.w > 240 or r.y + r.h > 160 then
        problems = problems + 1
        say(("- %s:%d outside the 240x160 screen: `%s`"):format(file, r.line, r.text))
      end
      for j = i + 1, #b.rects do
        local s = b.rects[j]
        local ix = math.min(r.x + r.w, s.x + s.w) - math.max(r.x, s.x)
        local iy = math.min(r.y + r.h, s.y + s.h) - math.max(r.y, s.y)
        if ix > 0 and iy > 0 then
          local inter = ix * iy
          -- zones in different branches (else / elseif, or a return in between)
          -- never coexist
          local exclusive = r.text:find("elseif") or s.text:find("elseif")
          for ln = r.line + 1, s.line - 1 do
            local l = lines[ln] or ""
            local indent = #(l:match("^(%s*)") or "")
            local rIndent = #((lines[r.line] or ""):match("^(%s*)") or "")
            if indent <= rIndent and (l:find("^%s*else") or l:find("^%s*return")) then
              exclusive = true
              break
            end
          end
          local aS, aR = s.w * s.h, r.w * r.h
          -- the earlier zone wins where they overlap
          if not exclusive and aR >= aS then
            local kind = inter >= aS and "UNREACHABLE (inside the earlier one)" or "partly covered by the earlier one"
            problems = problems + 1
            say(("- %s: in `%s`\n    line %d `%s`\n    covers line %d `%s`  -> %s, %d px overlap"):format(
              file, b.name, r.line, r.text, s.line, s.text, kind, inter))
          end
        end
      end
    end
  end
end

function love.load(arg)
  MODDIR = arg[1]
  local list = {}
  for f in (read(MODDIR .. "/tests/audit_files.txt") or ""):gmatch("[^\r\n]+") do list[#list + 1] = f end
  say("# Click-zone audit (static, zones written with literal numbers)")
  say("")
  for _, f in ipairs(list) do
    local text = read(MODDIR .. "/" .. f)
    if text then audit(f, text) end
  end
  say("")
  say(problems == 0 and "Static zones: no overlaps found." or (problems .. " finding(s) to review."))

  -- Screens whose buttons mean different things in different states: the
  -- places where a caption can say "CANCEL" on a button that is A on one page
  -- and B on the next. Needs a person (or the real game): ranked by how many
  -- states answer A / B in the engine's own source.
  local engine, index = arg[2], arg[3]
  if engine and index then
    local risky = {}
    for rel in (read(index .. "/engine_files.txt") or ""):gmatch("[^\r\n]+") do
      if rel:find("^src/ui/game3/") and not rel:find("battle") then
        local text = read(engine .. "/" .. rel) or ""
        local ab, states = 0, {}
        for _ in text:gmatch('wasPressed%("[ab]"%)') do ab = ab + 1 end
        for _ in text:gmatch('new%.[ab]%f[%W]') do ab = ab + 1 end
        for v in text:gmatch('[%w_%.]+%s*==%s*"([%w_]+)"') do states[v] = true end
        local n = 0
        for _ in pairs(states) do n = n + 1 end
        if ab >= 2 and n >= 3 then risky[#risky + 1] = { rel = rel, ab = ab, states = n, score = ab * n } end
      end
    end
    table.sort(risky, function(a, b) return a.score > b.score end)
    say("")
    say("## Screens to check by hand first (A / B answered in many states)")
    say("")
    for i = 1, math.min(30, #risky) do
      local r = risky[i]
      say(("- %s  (A/B handlers %d, states %d)"):format(r.rel:gsub("^src/ui/game3/", ""), r.ab, r.states))
    end
  end
  local out = table.concat(report, "\n")
  print(out)
  local fh = io.open(MODDIR .. "/tests/audit_report.md", "wb")
  if fh then fh:write(out, "\n"); fh:close() end
  love.event.quit(0)
end
