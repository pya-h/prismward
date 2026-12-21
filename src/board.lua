-- the prismward lattice: a 7x5 grid of deploy cells and six crystals

local board = {}

board.COLS = 7
board.ROWS = 5
board.UMBRAL_ROW = 1
board.CONTESTED_ROW = 2
board.DAWN_ROW = 3
board.MAX_CRYSTAL_HP = 12
board.EMERALD_HEAL = 3
board.LANE_COLUMNS = { [1] = true, [3] = true, [5] = true }

local CRYSTAL_SITES = {
  { x = 1, y = 0, owner = "umbral" },
  { x = 3, y = 0, owner = "umbral" },
  { x = 5, y = 0, owner = "umbral" },
  { x = 1, y = 4, owner = "dawn" },
  { x = 3, y = 4, owner = "dawn" },
  { x = 5, y = 4, owner = "dawn" },
}

function board.new()
  local b = { gems = {}, crystals = {} }
  for y = 0, board.ROWS - 1 do
    b.gems[y] = {}
  end
  for _, site in ipairs(CRYSTAL_SITES) do
    b.crystals[#b.crystals + 1] = {
      x = site.x,
      y = site.y,
      owner = site.owner,
      hp = board.MAX_CRYSTAL_HP,
    }
  end
  return b
end

-- gems are immutable once placed, so a copy can share gem references
function board.copy(b)
  local c = { gems = {}, crystals = {} }
  for y = 0, board.ROWS - 1 do
    c.gems[y] = {}
    for x = 0, board.COLS - 1 do
      c.gems[y][x] = b.gems[y][x]
    end
  end
  for i, cr in ipairs(b.crystals) do
    c.crystals[i] = { x = cr.x, y = cr.y, owner = cr.owner, hp = cr.hp }
  end
  return c
end

function board.gem_at(b, x, y)
  return b.gems[y][x]
end

function board.crystal_at(b, x, y)
  for _, cr in ipairs(b.crystals) do
    if cr.x == x and cr.y == y then
      return cr
    end
  end
  return nil
end

function board.opponent(owner)
  if owner == "dawn" then
    return "umbral"
  end
  return "dawn"
end

function board.can_place(b, owner, x, y)
  if x < 0 or x >= board.COLS or y < 0 or y >= board.ROWS then
    return false
  end
  if y == 0 or y == board.ROWS - 1 then
    return false
  end
  if b.gems[y][x] then
    return false
  end
  if owner == "dawn" then
    return y == board.DAWN_ROW or y == board.CONTESTED_ROW
  end
  return y == board.UMBRAL_ROW or y == board.CONTESTED_ROW
end

function board.place(b, owner, x, y, kind)
  b.gems[y][x] = { kind = kind, owner = owner }
end

function board.remove_gem(b, x, y)
  b.gems[y][x] = nil
end

function board.damage_crystal(cr, amount)
  local dealt = math.min(cr.hp, amount)
  cr.hp = cr.hp - dealt
  return dealt
end

function board.heal_crystal(cr, amount)
  local healed = math.min(board.MAX_CRYSTAL_HP - cr.hp, amount)
  cr.hp = cr.hp + healed
  return healed
end

function board.alive_crystals(b, owner)
  local alive = 0
  for _, cr in ipairs(b.crystals) do
    if cr.owner == owner and cr.hp > 0 then
      alive = alive + 1
    end
  end
  return alive
end

return board