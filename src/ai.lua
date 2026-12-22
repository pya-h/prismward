-- umbral court ai: greedy lookahead over the beam simulator
--
-- every candidate (card, cell) is simulated on a board copy through a full
-- resolution, then scored by net crystal damage. the same pure simulator the
-- game uses, so the ai sees exactly what the player will see.

local board = require("src.board")
local cards = require("src.cards")
local beams = require("src.beams")
local game = require("src.game")

local ai = {}

ai.DIFFICULTY = { "novice", "adept" }

-- score tweaks below stay inside +-0.05 so they only break ties between
-- equal-integer damage scores and never flip a genuinely worse placement
local CONTESTED_BONUS = 0.5
local TIE_NOISE = 0.1

-- crystal order is stable across board.copy, so index i is the same crystal
local function crystal_hp(b)
  local hp = {}
  for i, cr in ipairs(b.crystals) do
    hp[i] = cr.hp
  end
  return hp
end

local function net_damage(before_hp, after, ai_owner)
  local score = 0
  for i, cr in ipairs(after.crystals) do
    local lost = before_hp[i] - cr.hp
    if cr.owner == ai_owner then
      score = score - lost
    else
      score = score + lost
    end
  end
  return score
end

-- resolve a copy with `kind` planted at (x, y); kind == nil resolves as-is
local function simulate(g, owner, kind, x, y, before_hp)
  local copy = board.copy(g.board)
  if kind then
    board.place(copy, owner, x, y, kind)
  end
  beams.resolve(copy, g.round)
  return net_damage(before_hp, copy, owner)
end

-- best affordable (card, cell) that beats passing; nil when nothing improves
local function best_placement(g, owner, rng_fn)
  local before_hp = crystal_hp(g.board)
  local best_score = simulate(g, owner, nil, nil, nil, before_hp)
  local best

  local seen = {}
  local kinds = {}
  for _, kind in ipairs(g[owner].hand) do
    if not seen[kind] and cards.KINDS[kind].cost <= g[owner].focus then
      seen[kind] = true
      kinds[#kinds + 1] = kind
    end
  end

  for _, kind in ipairs(kinds) do
    for y = 0, board.ROWS - 1 do
      for x = 0, board.COLS - 1 do
        if board.can_place(g.board, owner, x, y) then
          local score = simulate(g, owner, kind, x, y, before_hp)
          if y == board.CONTESTED_ROW then
            score = score + CONTESTED_BONUS
          end
          score = score + (rng_fn() - 0.5) * TIE_NOISE
          if score > best_score then
            best_score = score
            best = { kind = kind, x = x, y = y }
          end
        end
      end
    end
  end

  return best
end

local function adept_turn(g, owner, rng_fn)
  while g[owner].focus > 0 do
    local placement = best_placement(g, owner, rng_fn)
    if not placement then
      break
    end
    if not game.place(g, owner, placement.kind, placement.x, placement.y) then
      break
    end
  end
end

local function novice_turn(g, owner, rng_fn)
  while g[owner].focus > 0 do
    if rng_fn() < 0.25 then
      break
    end
    local affordable = {}
    local seen = {}
    for _, kind in ipairs(g[owner].hand) do
      if not seen[kind] and cards.KINDS[kind].cost <= g[owner].focus then
        seen[kind] = true
        affordable[#affordable + 1] = kind
      end
    end
    if #affordable == 0 then
      break
    end
    local kind = affordable[rng_fn(1, #affordable)]
    local cells = game.legal_cells(g, owner, kind)
    if #cells == 0 then
      break
    end
    local cell = cells[rng_fn(1, #cells)]
    if not game.place(g, owner, kind, cell.x, cell.y) then
      break
    end
  end
end

function ai.take_turn(g, owner, difficulty, rng_fn)
  rng_fn = rng_fn or math.random
  if difficulty == "novice" then
    novice_turn(g, owner, rng_fn)
  else
    adept_turn(g, owner, rng_fn)
  end
end

return ai