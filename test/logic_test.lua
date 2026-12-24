-- headless test suite for the prismward rules engine
--
-- run from the project root:  lua test/logic_test.lua
--
-- pure modules only (no love.*), so the real rules are exercised directly.
-- deterministic: every random choice goes through a seeded prng.

package.path = "./?.lua;" .. package.path

local board = require("src.board")
local cards = require("src.cards")
local beams = require("src.beams")
local game = require("src.game")
local ai = require("src.ai")
local rng = require("src.rng")

local passed, failed = 0, 0
local failures = {}

local function check(name, ok, detail)
  if ok then
    passed = passed + 1
  else
    failed = failed + 1
    failures[#failures + 1] = name .. (detail and (" — " .. detail) or "")
  end
end

-- a board with only the listed crystals alive, so a single beam is isolated
local function board_with(active)
  local b = board.new()
  for _, cr in ipairs(b.crystals) do
    cr.hp = 0
  end
  for _, spec in ipairs(active or {}) do
    for _, cr in ipairs(b.crystals) do
      if cr.x == spec.x and cr.y == spec.y then
        cr.hp = board.MAX_CRYSTAL_HP
      end
    end
  end
  return b
end

local function set_hp(b, x, y, hp)
  for _, cr in ipairs(b.crystals) do
    if cr.x == x and cr.y == y then
      cr.hp = hp
    end
  end
end

local function crystal(b, x, y)
  return board.crystal_at(b, x, y)
end

local function find(events, pred)
  for _, ev in ipairs(events) do
    if pred(ev) then
      return ev
    end
  end
  return nil
end

local function count(events, pred)
  local n = 0
  for _, ev in ipairs(events) do
    if pred(ev) then
      n = n + 1
    end
  end
  return n
end

local function is(type_name)
  return function(ev)
    return ev.type == type_name
  end
end

--------------------------------------------------------------------------
-- beam mechanics
--------------------------------------------------------------------------

do -- a living crystal emits one intensity-1 beam; an empty edge row fizzles it
  local b = board_with({ { x = 3, y = 4 } })
  local far = crystal(b, 3, 0)
  local far_hp = far.hp
  local events = beams.resolve(b, 1)
  local fire = find(events, function(ev)
    return ev.type == "fire"
  end)
  check("crystal fires a beam", fire ~= nil and fire.intensity == 1)
  check("beam fizzles at the far edge", find(events, is("fizzle")) ~= nil)
  check("no crystal was damaged", far.hp == far_hp)
end

do -- slash mirror bends north -> east
  local b = board_with({ { x = 3, y = 4 } })
  board.place(b, "dawn", 3, 2, "mirror_slash")
  local events = beams.resolve(b, 1)
  local bend = find(events, function(ev)
    return ev.type == "bend" and ev.x == 3 and ev.y == 2
  end)
  check("slash mirror bends the beam", bend ~= nil)
end

do -- cleft mirror bends north -> west (opposite of slash)
  local b = board_with({ { x = 3, y = 4 } })
  board.place(b, "dawn", 3, 2, "mirror_back")
  local events = beams.resolve(b, 1)
  check(
    "cleft mirror bends the beam",
    find(events, function(ev)
      return ev.type == "bend" and ev.x == 3 and ev.y == 2
    end) ~= nil
  )
end

do -- amplifier raises intensity; an intensity-2 beam shatters a hardness-1 mirror
  local b = board_with({ { x = 3, y = 4 } })
  board.place(b, "dawn", 3, 3, "amplifier")
  board.place(b, "dawn", 3, 1, "mirror_slash")
  local events = beams.resolve(b, 1)
  check("amplifier applies", find(events, is("amp")) ~= nil)
  check("amplified beam shatters the mirror", find(events, is("shatter")) ~= nil)
  check("shattered mirror is removed", board.gem_at(b, 3, 1) == nil)
end

do -- prism splits one beam into two perpendicular halves
  local b = board_with({ { x = 3, y = 4 } })
  board.place(b, "dawn", 3, 2, "prism")
  local events = beams.resolve(b, 1)
  check("prism splits the beam", find(events, is("split")) ~= nil)
  check("split halves travel apart", find(events, function(ev)
    return ev.type == "step" and #ev.tokens >= 2
  end) ~= nil)
  check("split consumes the beam, nothing hits a crystal", count(events, is("hit")) == 0)
end

do -- beam ids stay unique within a tick even when a token died earlier
  -- a blocked beam shrinks the token list, so split halves must not reuse ids
  local b = board_with({ { x = 1, y = 4 }, { x = 3, y = 4 } })
  board.place(b, "dawn", 1, 2, "bulwark")
  board.place(b, "dawn", 3, 2, "prism")
  local events = beams.resolve(b, 1)
  local unique = true
  for _, ev in ipairs(events) do
    if ev.type == "step" then
      local seen = {}
      for _, t in ipairs(ev.tokens) do
        if seen[t.id] then
          unique = false
        end
        seen[t.id] = true
      end
    end
  end
  check("beam ids stay unique within a tick", unique)
end

do -- bulwark stops any beam that enters it
  local b = board_with({ { x = 3, y = 4 } })
  board.place(b, "dawn", 3, 2, "bulwark")
  local events = beams.resolve(b, 1)
  check("bulwark blocks the beam", find(events, function(ev)
    return ev.type == "block" and ev.x == 3 and ev.y == 2
  end) ~= nil)
  check("blocked beam never reaches the far edge", find(events, is("fizzle")) == nil)
end

do -- sapphire tints a beam, and the blue beam then ignores every gem
  local b = board_with({ { x = 3, y = 4 } })
  board.place(b, "dawn", 3, 2, "lens_sapphire")
  board.place(b, "dawn", 3, 1, "mirror_slash")
  local events = beams.resolve(b, 1)
  local tint = find(events, function(ev)
    return ev.type == "tint" and ev.color == "sapphire"
  end)
  check("sapphire lens tints the beam blue", tint ~= nil)
  check("blue beam passes through the mirror untouched", find(events, is("bend")) == nil)
end

do -- ruby tints a beam; the red beam wins a clash and lands +2 damage
  -- lens sits one cell above the dawn crystal so only the dawn beam is red
  -- before they meet; the red beam (+1 clash power) survives and hits for 3
  local b = board_with({ { x = 3, y = 4 }, { x = 3, y = 0 } })
  board.place(b, "dawn", 3, 3, "lens_ruby")
  local events = beams.resolve(b, 1)
  check("ruby lens tints the beam", find(events, function(ev)
    return ev.type == "tint" and ev.color == "ruby"
  end) ~= nil)
  check("red beam wins the clash", find(events, function(ev)
    return ev.type == "clash" and ev.annihilated == false
  end) ~= nil)
  check("red beam lands +2 damage (3 total)", find(events, function(ev)
    return ev.type == "hit" and ev.x == 3 and ev.y == 0 and ev.amount == 3
  end) ~= nil)
end

do -- emerald bends a beam back onto a friendly crystal and heals it
  -- slash (3,2) sends the beam east, emerald (4,2) tints it, cleft (5,2)
  -- drops it south onto the second dawn crystal
  local b = board_with({ { x = 3, y = 4 }, { x = 5, y = 4 } })
  set_hp(b, 5, 4, 5)
  board.place(b, "dawn", 3, 2, "mirror_slash")
  board.place(b, "dawn", 4, 2, "lens_emerald")
  board.place(b, "dawn", 5, 2, "mirror_back")
  local events = beams.resolve(b, 1)
  local heal = find(events, function(ev)
    return ev.type == "heal" and ev.amount == board.EMERALD_HEAL
  end)
  check("emerald beam heals a friendly crystal", heal ~= nil)
  check("healed crystal gained hp", crystal(b, 5, 4).hp > 5)
end

do -- waning burns every living crystal once past the waning round
  local b = board_with({ { x = 3, y = 4 } })
  local before = crystal(b, 3, 4).hp
  beams.resolve(b, beams.WANING_ROUND)
  check("waning damages a crystal with no beams nearby", crystal(b, 3, 4).hp == before - beams.WANING_DAMAGE)
  check("no waning before the waning round", (function()
    local b2 = board_with({ { x = 3, y = 4 } })
    beams.resolve(b2, beams.WANING_ROUND - 1)
    return crystal(b2, 3, 4).hp == board.MAX_CRYSTAL_HP
  end)())
end

--------------------------------------------------------------------------
-- match state
--------------------------------------------------------------------------

do -- upkeep grows and refills focus, and draws a card
  local g = game.new(rng.new(7))
  check("fresh game starts at zero focus", g.dawn.focus == 0 and g.dawn.max_focus == 0)
  local hand_before = #g.dawn.hand
  game.upkeep(g)
  check("first upkeep sets focus to 1", g.dawn.focus == 1 and g.dawn.max_focus == 1)
  check("upkeep draws a card", #g.dawn.hand == hand_before + 1)
  game.upkeep(g)
  check("focus is refilled, not stacked, mid-turn", g.dawn.focus == g.dawn.max_focus)
end

do -- focus caps at the maximum
  local g = game.new(rng.new(7))
  for _ = 1, 20 do
    g.dawn.max_focus = game.MAX_FOCUS
    game.upkeep(g)
  end
  check("focus never exceeds the cap", g.dawn.max_focus == game.MAX_FOCUS)
end

do -- placement obeys focus, hand and zone rules
  local g = game.new(rng.new(7))
  g.dawn.focus = 8
  g.dawn.hand = { "mirror_slash" }
  check("can place in the dawn row", game.can_place(g, "dawn", "mirror_slash", 3, 3))
  check("can place in the contested row", game.can_place(g, "dawn", "mirror_slash", 3, 2))
  check("cannot place in the enemy row", not game.can_place(g, "dawn", "mirror_slash", 3, 1))
  check("cannot place on a crystal row", not game.can_place(g, "dawn", "mirror_slash", 3, 4))
  check("cannot place without focus", not (function()
    g.dawn.focus = 0
    return game.can_place(g, "dawn", "mirror_slash", 3, 3)
  end)())
  g.dawn.focus = 8
  check("cannot place a card not in hand", not game.can_place(g, "dawn", "prism", 3, 3))
  check("place succeeds and pays focus", game.place(g, "dawn", "mirror_slash", 3, 3))
  check("focus was spent", g.dawn.focus == 7)
  check("card left the hand", #g.dawn.hand == 0)
  check("occupied cell rejects a second gem", not game.can_place(g, "dawn", "mirror_slash", 3, 3))
end

do -- wiping every crystal of one side ends the match
  local g = game.new(rng.new(7))
  for _, cr in ipairs(g.board.crystals) do
    if cr.owner == "umbral" then
      cr.hp = 0
    end
  end
  game.end_turn(g)
  check("destroying all enemy crystals wins", g.winner == "dawn")
end

--------------------------------------------------------------------------
-- ai vs ai balance simulation
--------------------------------------------------------------------------

local function simulate_game(seed, difficulty)
  local rng_fn = rng.new(seed)
  local g = game.new(rng_fn)
  local guard = 0
  while not g.winner and guard < 200 do
    guard = guard + 1
    game.play_turn(g, function(match, owner)
      ai.take_turn(match, owner, difficulty, rng_fn)
    end)
  end
  return g, guard
end

do
  local difficulty = "adept"
  local games = 8
  local wins = { dawn = 0, umbral = 0, draw = 0, timeout = 0 }
  local rounds = {}
  for i = 1, games do
    local g, guard = simulate_game(1000 + i * 37, difficulty)
    if guard >= 200 or not g.winner then
      wins.timeout = wins.timeout + 1
    elseif g.winner == "draw" then
      wins.draw = wins.draw + 1
    else
      wins[g.winner] = wins[g.winner] + 1
    end
    rounds[#rounds + 1] = g.round
  end

  local min_r, max_r, sum_r = math.huge, 0, 0
  for _, r in ipairs(rounds) do
    min_r = math.min(min_r, r)
    max_r = math.max(max_r, r)
    sum_r = sum_r + r
  end
  local avg_r = sum_r / #rounds

  print(string.format(
    "[sim] %s vs %s: %d games | dawn %d, umbral %d, draw %d, timeout %d | rounds %d-%d (avg %.1f)",
    difficulty, difficulty, games, wins.dawn, wins.umbral, wins.draw, wins.timeout, min_r, max_r, avg_r
  ))

  check("simulated games all terminate", wins.timeout == 0,
    string.format("%d timed out", wins.timeout))
  check("games last a sane number of rounds (<= 60)", max_r <= 60,
    string.format("longest game ran %d rounds", max_r))
  check("games are not over instantly (>= 4 rounds)", min_r >= 4,
    string.format("shortest game ran %d rounds", min_r))
end

do -- a novice still plays a complete, terminating game
  local g, guard = simulate_game(424242, "novice")
  check("novice game terminates", g.winner ~= nil and guard < 200)
end

--------------------------------------------------------------------------

print(string.format("\n%d passed, %d failed", passed, failed))
if #failures > 0 then
  print("failures:")
  for _, f in ipairs(failures) do
    print("  - " .. f)
  end
  os.exit(1)
end