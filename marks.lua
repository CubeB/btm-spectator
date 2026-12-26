-- What a player who is out sees beside the units: rings on the units that btm doesn't draw, chevrons for ranks, a mark in the colour of what
-- Factory roulette rolled, and all about the unit under the pointer. Nothing is drawn for a player who still plays.
--
-- btm tells a player who is out where every unit is, but doesn't draw a cloaked one or one on ground that nobody has explored. Such a unit is
-- a contact, a dot on the minimap, so it gets a ring in its owner's colour, and the pointer finds it by that.

if not Store then
  Client.log("this needs btm 0.4.0 or later: nothing is drawn")
  return
end

local floor, max, min = math.floor, math.max, math.min

-- ---- the store (spectator.c has the same layout)

local HEAD, ROW, EVERY = 16, 12, 10 -- EVERY: the ticks between two readings
local rows, readAt, out, roulette = "", nil, false, false

local function read_store()
  local tick = Client.tick()
  if readAt and tick >= readAt and tick - readAt < EVERY then return end
  readAt = tick
  local head = Store.read(0, HEAD)
  if not head then return end
  local _, _, dead, rolls = string.unpack("<I4I4I4I4", head)
  out, roulette = dead >> View.player() & 1 == 1, rolls == 1
  rows = out and Store.read(HEAD, Store.size() - HEAD) or ""
end

-- A unit's roll (0 for none), its kills or for a rolled builder what it has built, its health and its type.
local function row(id)
  local at = ROW * id + 1
  if at + ROW - 1 > #rows then return 0, 0, 0, 0 end
  return string.unpack("<I4I2i2I2", rows, at)
end

-- ---- colours and letters

local function nearest(r, g, b)
  local best, found = math.huge, 255
  for i = 1, 255 do
    local r1, g1, b1 = Draw.rgb(i)
    local d = (r1 * 255 - r) ^ 2 + (g1 * 255 - g) ^ 2 + (b1 * 255 - b) ^ 2
    if d < best then best, found = d, i end
  end
  return found
end
local BLACK, DARK, GREY, WHITE = nearest(0, 0, 0), nearest(24, 26, 22), nearest(150, 150, 150), nearest(255, 255, 255)
local GOOD, FAIR, BAD, GOLD = nearest(83, 223, 79), nearest(235, 200, 40), nearest(255, 71, 0), nearest(255, 214, 60)

local font = Client.file("fonts/console.fnt") -- the one Draw.text writes in
local function width(text)
  if not font then return 7 * #text end
  local w = 0
  for i = 1, #text do
    local at = string.unpack("<I2", font, 5 + 2 * text:byte(i))
    if at > 0 then w = w + font:byte(at + 1) end
  end
  return w
end

-- ---- Factory roulette's rolls, in its own words and numbers

local TIERS = {
  [0] = {name = "Scrap", color = nearest(216, 116, 60), low = 20, high = 40},
  {name = "Standard", color = nearest(246, 245, 236), low = 0, high = 0},
  {name = "Refined", color = nearest(98, 216, 76), low = 8, high = 20},
  {name = "Advanced", color = nearest(60, 215, 255), low = 15, high = 32},
  {name = "Prototype", color = nearest(196, 108, 255), low = 28, high = 50},
  {name = "Legendary", color = nearest(255, 190, 30), low = 45, high = 80},
}
local SCRAP, STANDARD, LEGENDARY, BUILDER = 0, 1, 5, 15
local RATE, REPAIR = 3, 5
local MODS = {
  {what = "damage", words = {[0] = "Feeble", "", "Keen", "Vicious", "Brutal", "Merciless"}},
  {what = "armour", words = {[0] = "Flimsy", "", "Sturdy", "Armoured", "Ironclad", "Unbreakable"}},
  {what = "fire rate", words = {[0] = "Jammed", "", "Snappy", "Rapid", "Relentless", "Unceasing"}},
  {what = "speed", words = {[0] = "Limping", "", "Brisk", "Swift", "Blistering", "Lightning"}},
  {what = "repair", words = {[0] = "", "", "Mending", "Healing", "Undying", "Immortal"}},
  {what = "build speed", words = {[0] = "Clumsy", "", "Handy", "Skilled", "Masterful", "Tireless"}},
}

-- What a roll says: its tier and its modifiers, the largest first. nil for no roll, and for the crates that a factory builds for one.
local rolls = {}
local function rolled(v)
  if v == 0 then return nil end
  local r = rolls[v]
  if r == nil then
    local t = v >> 4 & 7
    local tier = TIERS[t]
    r = tier and {tier = t, builder = v & 15 == BUILDER, mods = {}} or false
    for i = 0, tier and 2 or -1 do
      local m = v >> (7 + 8 * i) & 255
      local kind = m & 7
      if MODS[kind] then
        local p = tier.low + (tier.high - tier.low) * (m >> 3) // 31
        r.mods[#r.mods + 1] = {kind = kind, percent = t == SCRAP and -p or p}
      end
    end
    if r then
      table.sort(r.mods, function(a, b)
        if a.percent ~= b.percent then return math.abs(a.percent) > math.abs(b.percent) end
        return a.kind < b.kind
      end)
    end
    rolls[v] = r
  end
  return r or nil
end

local function mod_line(m, def)
  if m.kind == REPAIR then return ("+%d repair a second"):format(max(m.percent * def.health // 4500, 1)) end
  local p = m.percent
  -- the game shortens a reload by steps of 6%
  if m.kind == RATE and p > 0 then p = 10000 // (100 - 6 * ((103 - 10000 // (100 + p)) // 6)) - 100 end
  return ("%+d%% %s"):format(p, MODS[m.kind].what)
end

-- ---- ranks: Factory roulette's while it is played, else the game's own levels, one for each 5 kills up to 5

local RANKS, KILLS_FOR, BUILT_FOR = {"Veteran", "Elite", "Heroic"}, {3, 8, 15}, {5, 12, 25}
local RANK_DAMAGE, RANK_ARMOUR, RANK_RATE, RANK_REPAIR = {12, 24, 36}, {8, 16, 24}, {0, 14, 32}, {0, 0, 30}

local function rank_of(roll, count)
  if not roulette then return min(count // 5, 5) end
  local need, rank = roll and roll.builder and BUILT_FOR or KILLS_FOR, 0
  if roll and roll.tier == LEGENDARY then count = count * 2 end
  while need[rank + 1] and count >= need[rank + 1] do rank = rank + 1 end
  return rank
end

local function rank_name(rank)
  if rank == 0 then return nil end
  return roulette and RANKS[rank] or "Veteran " .. rank
end

-- What a rank does, as the lines of the panel.
local function rank_lines(rank, roll, def)
  if rank == 0 then return {} end
  if not roulette then
    return {("%+d%% damage"):format(6 * rank), ("%d%% less damage taken"):format(4 * rank), ("%+d%% fire rate"):format(10000 // (100 - 6 * rank) - 100)}
  end
  local out = {}
  if roll and roll.builder then
    out[1] = ("%+d%% build speed"):format(RANK_DAMAGE[rank])
  else
    out[1] = ("%+d%% damage"):format(RANK_DAMAGE[rank])
  end
  out[#out + 1] = ("%+d%% armour"):format(RANK_ARMOUR[rank])
  if not (roll and roll.builder) and RANK_RATE[rank] > 0 then out[#out + 1] = ("%+d%% fire rate"):format(RANK_RATE[rank]) end
  if RANK_REPAIR[rank] > 0 then out[#out + 1] = ("+%d repair a second"):format(max(RANK_REPAIR[rank] * def.health // 4500, 1)) end
  return out
end

-- ---- on the battle view

local RING = 14

Client.on("drawworld", function()
  read_store()
  if not out then return end
  local contacts = View.contacts({"owner", "x", "y", "z"})
  for i = 1, contacts.n do
    local x, y = UI.toScreen(contacts.x[i], contacts.y[i], contacts.z[i])
    Draw.circle(x, y, RING, Draw.color(contacts.owner[i]))
  end
end)

local function chevrons(x, y, rank)
  for pass, color in ipairs({BLACK, GOLD}) do
    for r = 0, rank - 1 do
      local top, edge = y - r * 5, 2 - pass
      for thick = -edge, 1 + edge do
        Draw.line(x - 4 - edge, top + 4 + edge + thick, x, top + thick, color)
        Draw.line(x, top + thick, x + 5 + edge, top + 5 + edge + thick, color)
      end
    end
  end
end

local function gem(x, y, color)
  Draw.fill(x - 3, y - 3, x + 4, y + 4, BLACK)
  Draw.fill(x - 2, y - 2, x + 3, y + 3, color)
end

-- At the corner of the ground a unit stands on: its rank, and under that the colour of its tier when it isn't a Standard one.
local function mark(ui, id, x, y, z, type)
  local v, count, _, stored = row(id)
  if v == 0 and count < 3 then return end
  local def = UnitDefs[type or stored]
  if not def then return end
  local roll = rolled(v)
  local rank = rank_of(roll, count)
  local special = roll and roll.tier ~= STANDARD
  if rank == 0 and not special then return end
  local sx = floor(x - ui.scrollX + ui.viewX) + 8 * def.footprintX
  local sy = floor(z - floor(y / 2) - ui.scrollZ + ui.viewY) - 8 * def.footprintZ
  if sx < ui.viewX - 16 or sy < ui.viewY - 32 or sx > ui.viewX + ui.viewW + 16 or sy > ui.viewY + ui.viewH + 32 then return end
  if special then gem(sx, sy + 12, TIERS[roll.tier].color) end
  if rank > 0 then chevrons(sx, sy, rank) end
end

Client.on("draw", function()
  if not out then return end
  local ui = UI.state()
  if ui.covered then return end
  local u = View.units({"id", "type", "x", "y", "z", "building"})
  for i = 1, u.n do
    if not u.building[i] then mark(ui, u.id[i], u.x[i], u.y[i], u.z[i], u.type[i]) end
  end
  local c = View.contacts({"id", "x", "y", "z"})
  for i = 1, c.n do mark(ui, c.id[i], c.x[i], c.y[i], c.z[i]) end
end)

-- ---- the unit under the pointer

-- Its number, type, owner, health and how far it is built (0 to 1000). Of a contact the view tells the owner only: the rest is the store's.
local function pointed(ui)
  if ui.hover then
    local u = View.units({"id", "type", "owner", "health", "built"})
    for i = 1, u.n do
      if u.id[i] == ui.hover then return u.id[i], u.type[i], u.owner[i], u.health[i], u.built[i] end
    end
  end
  if ui.covered then return end
  local c, best, found = View.contacts({"id", "owner", "x", "y", "z"}), (RING + 2) ^ 2, nil
  for i = 1, c.n do
    local x, y = UI.toScreen(c.x[i], c.y[i], c.z[i])
    local d = (x - ui.pointerX) ^ 2 + (y - ui.pointerY) ^ 2
    if d <= best then best, found = d, i end
  end
  if not found then return end
  local _, _, _, type = row(c.id[found])
  return c.id[found], type, c.owner[found], -1, 1000
end

local LINE, PAD, BAR = 13, 6, 5

local function panel(ui, px, py, id, type, owner, health, built)
  local def = UnitDefs[type]
  if not def then return end -- a unit made since the store was last written
  local v, count, stored = row(id)
  local roll = rolled(v)
  if health < 0 then health = stored end -- btm keeps back a commander's
  local rank = built >= 1000 and rank_of(roll, count) or 0

  local lines = {}
  local function add(text, color) lines[#lines + 1] = {text = text, color = color} end
  local word = roll and roll.mods[1] and MODS[roll.mods[1].kind].words[roll.tier] or ""
  add((word ~= "" and word .. " " or "") .. def.name, roll and TIERS[roll.tier].color or WHITE)
  local whole = max(def.health, 1)
  local part = max(0, min(1, health / whole))
  local shade = part > 2 / 3 and GOOD or part > 1 / 3 and FAIR or BAD
  add(("%d / %d"):format(max(health, 0), whole), shade)
  if built < 1000 then add(("%d%% built"):format(built // 10), GREY) end
  if roll then
    add(TIERS[roll.tier].name .. (roll.tier == LEGENDARY and ", ranks up fast" or ""), TIERS[roll.tier].color)
    for _, m in ipairs(roll.mods) do add("  " .. mod_line(m, def), m.percent > 0 and GOOD or BAD) end
  end
  if built >= 1000 then
    local what = roll and roll.builder and "built" or count == 1 and "kill" or "kills"
    local name = rank_name(rank)
    if name or count > 0 then add((name and name .. ", " or "") .. count .. " " .. what, name and GOLD or GREY) end
    for _, l in ipairs(rank_lines(rank, roll, def)) do add("  " .. l, GOOD) end
  end

  local w = 90
  for _, l in ipairs(lines) do w = max(w, width(l.text)) end
  w = w + 2 * PAD + 4
  local h = #lines * LINE + 2 * PAD + BAR + 3
  -- beside the pointer, and on its other side where the screen ends
  local x, y = px + 18, py + 14
  if x + w > ui.screenW then x = px - 10 - w end
  if y + h > ui.screenH - 34 then y = ui.screenH - 34 - h end
  x, y = max(x, 0), max(y, 0)

  Draw.fill(x, y, x + w, y + h, BLACK)
  Draw.rect(x, y, x + w, y + h, GREY)
  Draw.fill(x + 1, y + 1, x + 4, y + h - 1, Draw.color(owner))
  local at = y + PAD
  for i, l in ipairs(lines) do
    Draw.text(x + PAD + 4, at, l.text, l.color)
    at = at + LINE
    if i == 2 then
      local left, right = x + PAD + 4, x + w - PAD
      Draw.fill(left, at, right, at + BAR, DARK)
      Draw.fill(left, at, left + floor((right - left) * part + 0.5), at + BAR, shade)
      at = at + BAR + 3
    end
  end
end

Client.on("drawscreen", function()
  if not out then return end
  local ui = UI.state()
  if ui.dialog then return end
  local px, py = ui.screenX or ui.pointerX, ui.screenY or ui.pointerY
  if px < 128 or py < 32 or py >= ui.screenH - 32 then return end -- over the game's panels
  local id, type, owner, health, built = pointed(ui)
  if id then panel(ui, px, py, id, type, owner, health, built) end
end)
