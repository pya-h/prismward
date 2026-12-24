-- deterministic beam resolution for prismward
--
-- resolve() mutates the board it is given and returns an ordered event
-- stream, so the UI can replay a resolution as an animation instead of
-- applying final state instantly. call board.copy() first when the
-- original must survive (ai lookahead, ghost previews).

local board = require("src.board")
local cards = require("src.cards")

local beams = {}

-- screen coordinates: y grows downward, dawn fires north, umbral fires south
local STEP = {
  north = { 0, -1 },
  south = { 0, 1 },
  east = { 1, 0 },
  west = { -1, 0 },
}

local OPPOSITE = {
  north = "south",
  south = "north",
  east = "west",
  west = "east",
}

-- reflection across a `/` surface and across a `\` surface
local SLASH_BEND = { north = "east", east = "north", south = "west", west = "south" }
local BACK_BEND = { north = "west", west = "north", south = "east", east = "south" }

local LENS_COLOR = {
  lens_ruby = "ruby",
  lens_sapphire = "sapphire",
  lens_emerald = "emerald",
}

beams.MAX_TICKS = 120
beams.MAX_TOKENS = 24
beams.RUBY_CLASH_BONUS = 1
beams.RUBY_DAMAGE_BONUS = 2
-- past this round the light wanes and every living crystal burns a little
beams.WANING_ROUND = 25
beams.WANING_DAMAGE = 1

local function cell_key(x, y)
  return y * board.COLS + x
end

-- ids stay unique among live tokens so the ui can follow one beam across ticks
local function fresh_id(tokens)
  local highest = 0
  for _, t in ipairs(tokens) do
    if t.id > highest then
      highest = t.id
    end
  end
  return highest + 1
end

local function clash_power(token)
  local power = token.intensity
  if token.color == "ruby" then
    power = power + beams.RUBY_CLASH_BONUS
  end
  return power
end

local function snapshot_tokens(tokens)
  local snapshot = {}
  for _, t in ipairs(tokens) do
    snapshot[#snapshot + 1] = {
      id = t.id,
      x = t.x,
      y = t.y,
      dir = t.dir,
      intensity = t.intensity,
      color = t.color,
      owner = t.owner,
    }
  end
  return snapshot
end

local function emit_fire(events, x, y, owner, intensity)
  events[#events + 1] = {
    tick = 0,
    type = "fire",
    x = x,
    y = y,
    owner = owner,
    intensity = intensity,
  }
end

local function spawn_emitters(b, tokens, events)
  local function spawn(x, y, dir, intensity, owner)
    if #tokens >= beams.MAX_TOKENS then
      events[#events + 1] = { tick = 0, type = "fizzle", x = x, y = y }
      return
    end
    local id = fresh_id(tokens)
    tokens[#tokens + 1] = {
      id = id,
      x = x,
      y = y,
      dir = dir,
      intensity = intensity,
      color = "white",
      owner = owner,
    }
  end

  for _, cr in ipairs(b.crystals) do
    if cr.hp > 0 then
      local dir = (cr.owner == "dawn") and "north" or "south"
      spawn(cr.x, cr.y, dir, 1, cr.owner)
      emit_fire(events, cr.x, cr.y, cr.owner, 1)
    end
  end

  for y = 0, board.ROWS - 1 do
    for x = 0, board.COLS - 1 do
      local gem = b.gems[y][x]
      if gem and gem.kind == "sunstone" then
        local dir = (gem.owner == "dawn") and "north" or "south"
        spawn(x, y, dir, 2, gem.owner)
        emit_fire(events, x, y, gem.owner, 2)
      end
    end
  end
end

-- every token is classified against the same start-of-tick gem state, so
-- results never depend on the order tokens happen to be stored in
local function classify_interactions(b, tokens)
  local actions = {}
  for i, t in ipairs(tokens) do
    local gem = board.gem_at(b, t.x, t.y)
    -- sapphire ghosts through everything; sunstones never alter a passing beam
    if not gem or t.color == "sapphire" or gem.kind == "sunstone" then
      actions[i] = "pass"
    else
      local def = cards.KINDS[gem.kind]
      if t.intensity > def.hardness then
        actions[i] = "shatter"
      elseif gem.kind == "mirror_slash" then
        actions[i] = "bend_slash"
      elseif gem.kind == "mirror_back" then
        actions[i] = "bend_back"
      elseif gem.kind == "amplifier" then
        actions[i] = "amp"
      elseif gem.kind == "bulwark" then
        actions[i] = "block"
      elseif gem.kind == "prism" then
        actions[i] = "split"
      else
        actions[i] = "tint"
      end
    end
  end
  return actions
end

local function apply_gem_interactions(b, tokens, events, tick)
  local actions = classify_interactions(b, tokens)
  local shatters = {}
  local survivors = {}
  local pending_spawns = {}

  for i, t in ipairs(tokens) do
    local action = actions[i]
    if action == "pass" then
      survivors[#survivors + 1] = t
    elseif action == "shatter" then
      local key = cell_key(t.x, t.y)
      if not shatters[key] then
        shatters[key] = { x = t.x, y = t.y }
        events[#events + 1] = { tick = tick, type = "shatter", x = t.x, y = t.y }
      end
      t.intensity = t.intensity - 1
      survivors[#survivors + 1] = t
    elseif action == "bend_slash" then
      t.dir = SLASH_BEND[t.dir]
      events[#events + 1] = { tick = tick, type = "bend", x = t.x, y = t.y }
      survivors[#survivors + 1] = t
    elseif action == "bend_back" then
      t.dir = BACK_BEND[t.dir]
      events[#events + 1] = { tick = tick, type = "bend", x = t.x, y = t.y }
      survivors[#survivors + 1] = t
    elseif action == "amp" then
      t.intensity = t.intensity + 1
      events[#events + 1] = { tick = tick, type = "amp", x = t.x, y = t.y }
      survivors[#survivors + 1] = t
    elseif action == "block" then
      events[#events + 1] = { tick = tick, type = "block", x = t.x, y = t.y }
    elseif action == "split" then
      events[#events + 1] = { tick = tick, type = "split", x = t.x, y = t.y }
      local half = math.ceil(t.intensity / 2)
      local sideways = (t.dir == "north" or t.dir == "south")
      local first = sideways and "west" or "north"
      local second = sideways and "east" or "south"
      pending_spawns[#pending_spawns + 1] = { t.x, t.y, first, half, t.color, t.owner }
      pending_spawns[#pending_spawns + 1] = { t.x, t.y, second, half, t.color, t.owner }
      -- the parent beam is consumed either way
    else
      t.color = LENS_COLOR[b.gems[t.y][t.x].kind]
      events[#events + 1] = { tick = tick, type = "tint", x = t.x, y = t.y, color = t.color }
      survivors[#survivors + 1] = t
    end
  end

  for _, shatter in pairs(shatters) do
    board.remove_gem(b, shatter.x, shatter.y)
  end

  local next_tokens = {}
  for _, t in ipairs(survivors) do
    next_tokens[#next_tokens + 1] = t
  end

  for _, spawn in ipairs(pending_spawns) do
    if #next_tokens < beams.MAX_TOKENS then
      next_tokens[#next_tokens + 1] = {
        id = fresh_id(next_tokens),
        x = spawn[1],
        y = spawn[2],
        dir = spawn[3],
        intensity = spawn[4],
        color = spawn[5],
        owner = spawn[6],
      }
    else
      events[#events + 1] = { tick = tick, type = "fizzle", x = spawn[1], y = spawn[2] }
    end
  end

  return next_tokens
end

local function resolve_clashes(tokens, events, tick)
  local resolving = true
  while resolving do
    resolving = false

    local cell_order = {}
    local cells_by_key = {}
    for _, t in ipairs(tokens) do
      if not t.dead then
        local key = cell_key(t.x, t.y)
        if not cells_by_key[key] then
          cells_by_key[key] = { list = {} }
          cell_order[#cell_order + 1] = cells_by_key[key]
        end
        cells_by_key[key].list[#cells_by_key[key].list + 1] = t
      end
    end

    for _, cell in ipairs(cell_order) do
      local list = cell.list
      for i = 1, #list do
        local hit = false
        for j = i + 1, #list do
          local a, other = list[i], list[j]
          -- only opposing fields clash: a side's own beams cross freely, so a
          -- mirror chain can route through itself and a prism's halves escape
          local opposed = other.owner ~= a.owner and other.dir == OPPOSITE[a.dir]
          if not a.dead and not other.dead and opposed then
            local pa, pb = clash_power(a), clash_power(other)
            if pa > pb then
              other.dead = true
              a.intensity = pa - pb
            elseif pb > pa then
              a.dead = true
              other.intensity = pb - pa
            else
              a.dead = true
              other.dead = true
            end
            events[#events + 1] = {
              tick = tick,
              type = "clash",
              x = a.x,
              y = a.y,
              -- a survivor's `dead` is nil, and `nil and true` is nil, not false
              annihilated = a.dead == true and other.dead == true,
            }
            hit = true
            break
          end
        end
        if hit then
          resolving = true
          break
        end
      end
      if resolving then
        break
      end
    end
  end

  local live = {}
  for _, t in ipairs(tokens) do
    if not t.dead then
      live[#live + 1] = t
    end
  end
  return live
end

local function resolve_crystal_hits(b, tokens, events, tick)
  local live = {}
  for _, t in ipairs(tokens) do
    if t.x < 0 or t.x >= board.COLS or t.y < 0 or t.y >= board.ROWS then
      events[#events + 1] = { tick = tick, type = "fizzle", x = t.x, y = t.y }
    else
      local cr = board.crystal_at(b, t.x, t.y)
      if cr and cr.hp > 0 then
        if t.color == "emerald" and cr.owner == t.owner then
          local healed = board.heal_crystal(cr, board.EMERALD_HEAL)
          events[#events + 1] = {
            tick = tick,
            type = "heal",
            x = t.x,
            y = t.y,
            owner = cr.owner,
            amount = healed,
          }
        else
          local damage = t.intensity
          if t.color == "ruby" then
            damage = damage + beams.RUBY_DAMAGE_BONUS
          end
          local dealt = board.damage_crystal(cr, damage)
          events[#events + 1] = {
            tick = tick,
            type = "hit",
            x = t.x,
            y = t.y,
            owner = cr.owner,
            amount = dealt,
          }
          if cr.hp <= 0 then
            events[#events + 1] = {
              tick = tick,
              type = "destroy",
              x = t.x,
              y = t.y,
              owner = cr.owner,
            }
          end
        end
      elseif t.y == 0 or t.y == board.ROWS - 1 then
        events[#events + 1] = { tick = tick, type = "fizzle", x = t.x, y = t.y }
      else
        live[#live + 1] = t
      end
    end
  end
  return live
end

local function apply_waning(b, events, tick)
  for _, cr in ipairs(b.crystals) do
    if cr.hp > 0 then
      local dealt = board.damage_crystal(cr, beams.WANING_DAMAGE)
      events[#events + 1] = {
        tick = tick,
        type = "hit",
        x = cr.x,
        y = cr.y,
        owner = cr.owner,
        amount = dealt,
        waning = true,
      }
      if cr.hp <= 0 then
        events[#events + 1] = {
          tick = tick,
          type = "destroy",
          x = cr.x,
          y = cr.y,
          owner = cr.owner,
        }
      end
    end
  end
end

function beams.resolve(b, round)
  local events = {}
  local tokens = {}
  spawn_emitters(b, tokens, events)

  local tick = 0
  while #tokens > 0 and tick < beams.MAX_TICKS do
    tick = tick + 1

    for _, t in ipairs(tokens) do
      local step = STEP[t.dir]
      t.x = t.x + step[1]
      t.y = t.y + step[2]
    end

    tokens = apply_gem_interactions(b, tokens, events, tick)
    tokens = resolve_clashes(tokens, events, tick)
    tokens = resolve_crystal_hits(b, tokens, events, tick)

    events[#events + 1] = { tick = tick, type = "step", tokens = snapshot_tokens(tokens) }
  end

  -- beams trapped in a mirror loop never land; the lattice smothers them
  if #tokens > 0 then
    for _, t in ipairs(tokens) do
      events[#events + 1] = { tick = tick + 1, type = "fizzle", x = t.x, y = t.y }
    end
  end

  if round and round >= beams.WANING_ROUND then
    apply_waning(b, events, tick + 1)
  end

  return events
end

return beams