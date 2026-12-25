-- btm draws a unit under water only for its owner and for a player with sonar there, and a player who is out has no sonar. Such a unit is
-- still a contact, a dot on the minimap. So while the player is out, each one gets a ring in its owner's colour on the battle view.

local RADIUS = 14
local had, out, checked = false, false, -30

local function has_units()
  local units = View.units({"own"})
  for i = 1, units.n do
    if units.own[i] then return true end
  end
  return false
end

Client.on("drawworld", function()
  local tick = Client.tick()
  if tick - checked >= 30 then
    checked = tick
    local has = has_units()
    had = had or has
    out = had and not has
  end
  if not out then return end
  local contacts = View.contacts({"owner", "x", "y", "z"})
  for i = 1, contacts.n do
    local x, y = UI.toScreen(contacts.x[i], contacts.y[i], contacts.z[i])
    Draw.circle(x, y, RADIUS, Draw.color(contacts.owner[i]))
  end
end)
