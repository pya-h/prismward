-- prismward match state: turns, focus, draw, placement, win check
--
-- pure module: no love.* anywhere, so `lua test/logic_test.lua` can run the
-- real rules headlessly. the love layer only reads this state and draws it.

local board = require("src.board")
local cards = require("src.cards")
local beams = require("src.beams")
local rng = require("src.rng")

local game = {}

game.MAX_FOCUS = 8
game.HAND_CAP = 8
game.STARTING_HAND = 5

-- `owner` is "dawn" (player) or "umbral" (ai); g[owner] holds that side's
-- focus, deck and hand, so state lookups never branch on side names
local function new_side(rng_fn)
  return {
    focus = 0,
    max_focus = 0,
    deck = cards.new_deck(rng_fn),
    hand = {},
  }
end

local function draw(g, owner)
  local side = g[owner]
  if #side.deck == 0 or #side.hand >= game.HAND_CAP then
    return nil
  end
  local kind = table.remove(side.deck)
  side.hand[#side.hand + 1] = kind
  return kind
end

function game.new(rng_fn)
  rng_fn = rng_fn or rng.new(os.time())
  local g = {
    board = board.new(),
    dawn = new_side(rng_fn),
    umbral = new_side(rng_fn),
    turn = "dawn",
    round = 1,
    -- "dawn" | "umbral" | "draw" once a side is wiped; nil while playing
    winner = nil,
    -- ordered events of the latest resolution, for the ui to replay
    events = {},
  }
  for _ = 1, game.STARTING_HAND do
    draw(g, "dawn")
    draw(g, "umbral")
  end
  return g
end

-- start of a side's turn: focus grows, refills, one card drawn
function game.upkeep(g)
  local side = g[g.turn]
  side.max_focus = math.min(game.MAX_FOCUS, side.max_focus + 1)
  side.focus = side.max_focus
  return draw(g, g.turn)
end

function game.hand_index(g, owner, kind)
  local hand = g[owner].hand
  for i, k in ipairs(hand) do
    if k == kind then
      return i
    end
  end
  return nil
end

function game.can_place(g, owner, kind, x, y)
  local def = cards.KINDS[kind]
  if not def or def.cost > g[owner].focus then
    return false
  end
  if game.hand_index(g, owner, kind) == nil then
    return false
  end
  return board.can_place(g.board, owner, x, y)
end

-- legal cells for a kind, for previews and ai enumeration
function game.legal_cells(g, owner, kind)
  local cells = {}
  if game.hand_index(g, owner, kind) == nil then
    return cells
  end
  for y = 0, board.ROWS - 1 do
    for x = 0, board.COLS - 1 do
      if board.can_place(g.board, owner, x, y) then
        cells[#cells + 1] = { x = x, y = y }
      end
    end
  end
  return cells
end

function game.place(g, owner, kind, x, y)
  if not game.can_place(g, owner, kind, x, y) then
    return false
  end
  local side = g[owner]
  side.focus = side.focus - cards.KINDS[kind].cost
  table.remove(side.hand, game.hand_index(g, owner, kind))
  board.place(g.board, owner, x, y, kind)
  return true
end

function game.alive(g, owner)
  return board.alive_crystals(g.board, owner)
end

local function check_winner(g)
  local dawn_alive = game.alive(g, "dawn")
  local umbral_alive = game.alive(g, "umbral")
  if dawn_alive == 0 and umbral_alive == 0 then
    g.winner = "draw"
  elseif dawn_alive == 0 then
    g.winner = "umbral"
  elseif umbral_alive == 0 then
    g.winner = "dawn"
  end
  return g.winner
end

-- resolves light for both sides, checks victory, then hands the turn over.
-- the round advances only when umbral finishes, so a round = both turns.
function game.end_turn(g)
  if g.winner then
    return g.winner
  end
  g.events = beams.resolve(g.board, g.round)
  local winner = check_winner(g)
  if winner then
    return winner
  end
  if g.turn == "umbral" then
    g.round = g.round + 1
  end
  g.turn = board.opponent(g.turn)
  return nil
end

-- convenience for headless runs: full turn for whoever is active
function game.play_turn(g, actor)
  game.upkeep(g)
  if actor then
    actor(g, g.turn)
  end
  return game.end_turn(g)
end

return game