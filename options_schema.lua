-- START > MODS > Mouse & Touch Support, and the launcher's settings panel.
-- Desktop gets MOUSE SUPPORT, phones and tablets TOUCH MENUS (tapping menu
-- rows next to the engine's touch overlay). love.system is blocked in the
-- mod sandbox, so the engine's own helper answers which one this is.
local function mobile()
  local ok, Orientation = pcall(require, "src.core.Orientation")
  if not ok or type(Orientation) ~= "table" then return false end
  local okA, android = pcall(Orientation.isAndroid)
  local okI, ios = pcall(Orientation.isIOS)
  return (okA and android) or (okI and ios) or false
end

if mobile() then
  return {
    { key = "touch_menus", type = "choice", label = "TOUCH MENUS",
      default = "on", choices = { { "ON", "on" }, { "OFF", "off" } } },
  }
end
return {
  { key = "mouse_control", type = "choice", label = "MOUSE SUPPORT",
    default = "on", choices = { { "ON", "on" }, { "OFF", "off" } } },
  { key = "keyboard_typing", type = "choice", label = "TYPE NAMES",
    default = "on", choices = { { "ON", "on" }, { "OFF", "off" } } },
}
