-- prismward front end: scene canvas, phase machine, replay, input
--
-- the love layer owns no rules: match state comes from src/game, resolution
-- from src.beams, and every drawn surface lives in src/ui. turns advance as
-- player -> replay -> ai_think -> ai_place -> replay -> ... -> gameover.
-- `love . --verify [seed]` plays a whole match headlessly under xvfb and
-- saves screenshots along the way.

local board = require("src.board")
local cards = require("src.cards")
local beams = require("src.beams")
local game = require("src.game")
local ai = require("src.ai")
local rng = require("src.rng")
local theme = require("src.theme")
local ui = require("src.ui")

-- pacing constants, seconds
local REPLAY_TICK = 0.26 -- one beam step of the resolution replay
local REPLAY_HIT_AT = 0.78 -- fraction of a tick when impacts land
local REPLAY_TAIL = 0.55 -- pause after the last tick before the turn flips
local AI_THINK = 0.9 -- banner pause while the ai computes
local AI_REVEAL = 0.34 -- gap between revealed ai gems
local AI_BEAT = 0.35 -- short pause after the last ai gem
local GEM_POP = 0.24 -- gem pop-in animation
local BANNER_DUR = 1.7
local GHOST_TICKS = 12 -- ghost preview paths stop after this many ticks
local FX_LIFE = 0.5

local PHASE = {
  PLAYER = "player",
  REPLAY = "replay",
  AI_THINK = "ai_think",
  AI_PLACE = "ai_place",
  GAMEOVER = "gameover",
}

local S = {}
local scene, backdrop
local verify = nil

-- mutually recursive turn-flow functions; declared here so the replay and ai
-- sections can call them before their definitions further down
local end_turn_now, enter_ai_think, enter_player_turn

local function cellkey(x, y)
  return x .. "," .. y
end

-- ---------------------------------------------------------------- session

local function set_banner(text, sub)
  S.banner = { text = text, sub = sub, t = 0, dur = BANNER_DUR }
end

local function add_fx(kind, x, y, color)
  S.fx[#S.fx + 1] = { kind = kind, x = x, y = y, t = 0, color = color }
end

local function start_game(seed)
  S.rng_fn = rng.new(seed or os.time())
  S.g = game.new(S.rng_fn)
  S.difficulty = "adept"
  S.time = 0
  S.time_scale = verify and 2.5 or 1
  S.phase = nil
  S.phase_t = 0
  S.gameover_t = 0
  S.pending_winner = nil
  S.selected_index = nil
  S.legal_set = nil
  S.preview_cache = {}
  S.preview = nil
  S.hover_index = nil
  S.hover_cell = nil
  S.hover_end_turn = false
  S.mouse = { x = -1, y = -1 }
  S.fx = {}
  S.banner = nil
  S.replay = nil
  S.replay_from = nil
  S.hidden_gems = nil
  S.reveal_gem = nil
  S.ai_queue = {}
  S.reveal_i = 0
  S.reveal_t = 0
  S.place_beat = 0

  game.upkeep(S.g) -- the first turn always belongs to dawn
  S.phase = PHASE.PLAYER
  set_banner("ROUND 1", "your move, warden")
end

local function restart_game()
  start_game(nil)
end

-- ------------------------------------------------------------ player turn

local function select_kind(kind)
  S.legal_set = {}
  for _, cell in ipairs(game.legal_cells(S.g, "dawn", kind)) do
    S.legal_set[cellkey(cell.x, cell.y)] = true
  end
  S.preview = nil
end

local function clear_selection()
  S.selected_index = nil
  S.legal_set = nil
  S.preview = nil
  S.hover_cell = nil
end

local function try_place(x, y)
  if not S.selected_index then
    return
  end
  local kind = S.g.dawn.hand[S.selected_index]
  if not game.place(S.g, "dawn", kind, x, y) then
    return
  end
  S.preview_cache = {}
  S.reveal_gem = { x = x, y = y, frac = 0 }
  add_fx("ring", x, y, theme.colors.dawn)
  clear_selection()
end

-- faint predicted beam paths for the card + cell under the cursor, resolved
-- on a board copy so the real state is untouched. cached per placement.
local function build_preview(kind, x, y)
  local copy = board.copy(S.g.board)
  board.place(copy, "dawn", kind, x, y)
  local events = beams.resolve(copy, S.g.round)

  local by_id = {}
  local order = {}

  -- ids follow spawn order, so the k-th fire event is token id k
  local n_fires = 0
  for _, e in ipairs(events) do
    if e.type == "fire" then
      n_fires = n_fires + 1
      local path = { color = "white", points = { { x = e.x, y = e.y } } }
      by_id[n_fires] = path
      order[#order + 1] = path
    end
  end

  for _, e in ipairs(events) do
    if e.type == "step" and e.tick <= GHOST_TICKS then
      for _, t in ipairs(e.tokens) do
        local path = by_id[t.id]
        if not path then
          -- prism children and other mid-tick spawns join here
          path = { color = t.color, points = { { x = t.x, y = t.y } } }
          by_id[t.id] = path
          order[#order + 1] = path
        else
          path.color = t.color
          local pts = path.points
          local last = pts[#pts]
          if not last or last.x ~= t.x or last.y ~= t.y then
            pts[#pts + 1] = { x = t.x, y = t.y }
          end
        end
      end
    end
  end
  return order
end

local function update_preview()
  if not S.selected_index or not S.hover_cell then
    S.preview = nil
    return
  end
  local kind = S.g.dawn.hand[S.selected_index]
  local ck = kind .. "|" .. S.hover_cell.x .. "|" .. S.hover_cell.y
  local cached = S.preview_cache[ck]
  if not cached then
    cached = build_preview(kind, S.hover_cell.x, S.hover_cell.y)
    S.preview_cache[ck] = cached
  end
  S.preview = cached
end

-- ------------------------------------------------------------- replay

local function replay_fx_for(e)
  local B = theme.beam_colors
  local G = theme.gem_colors
  if e.type == "shatter" then return "burst", B.white end
  if e.type == "bend" then return "ring", B.white end
  if e.type == "amp" then return "ring", G.amplifier end
  if e.type == "block" then return "ring", G.bulwark end
  if e.type == "split" then return "star", G.prism end
  if e.type == "tint" then return "ring", B[e.color] or B.white end
  if e.type == "clash" then return "star", B.white end
  if e.type == "heal" then return "heal", B.emerald end
  if e.type == "hit" then return "flash", { 1, 0.72, 0.4 } end
  if e.type == "destroy" then return "burst", { 1, 0.45, 0.35 } end
  if e.type == "fizzle" then return "poof", nil end
  return nil
end

local function enter_replay_tick(tick)
  local r = S.replay
  local events = r.by_tick[tick] or {}
  r.tick_events = events
  r.hit_done = false
  r.segs = {}

  local step
  for _, e in ipairs(events) do
    if e.type == "step" then
      step = e
    end
  end
  if not step then
    return
  end

  for _, t in ipairs(step.tokens) do
    local from = r.prev[t.id]
    if from then
      r.segs[#r.segs + 1] = {
        x1 = from.x, y1 = from.y, x2 = t.x, y2 = t.y,
        color = t.color, intensity = t.intensity,
      }
    end
    -- new ids (prism children) have no previous cell; the split fx marks them
  end

  local next_prev = {}
  for _, t in ipairs(step.tokens) do
    next_prev[t.id] = { x = t.x, y = t.y }
  end
  r.prev = next_prev
end

local function start_replay()
  local events = S.g.events
  local by_tick = {}
  local max_tick = 0
  for _, e in ipairs(events) do
    if e.tick > max_tick then
      max_tick = e.tick
    end
    local list = by_tick[e.tick]
    if not list then
      list = {}
      by_tick[e.tick] = list
    end
    list[#list + 1] = e
  end

  -- seed beam starts from the fire events, in spawn (= id) order
  local prev = {}
  local n = 0
  for _, e in ipairs(by_tick[0] or {}) do
    if e.type == "fire" then
      n = n + 1
      prev[n] = { x = e.x, y = e.y }
      add_fx("flash", e.x, e.y,
        e.owner == "dawn" and theme.colors.dawn or theme.colors.umbral)
    end
  end

  S.replay = {
    b = S.replay_from,
    by_tick = by_tick,
    max_tick = max_tick,
    tick = 1,
    t = 0,
    prev = prev,
    segs = {},
    tick_events = {},
    hit_done = false,
  }
  enter_replay_tick(1)
end

-- replay mutations land on the board copy, mid-tick, so gems shatter and
-- crystals crack exactly when the beams reach them
local function apply_replay_events(r)
  for _, e in ipairs(r.tick_events) do
    local kind, color = replay_fx_for(e)
    if kind then
      add_fx(kind, e.x, e.y, color)
    end
    if e.type == "shatter" then
      board.remove_gem(r.b, e.x, e.y)
    elseif e.type == "hit" or e.type == "heal" then
      local cr = board.crystal_at(r.b, e.x, e.y)
      if cr then
        if e.type == "hit" then
          cr.hp = math.max(0, cr.hp - e.amount)
        else
          cr.hp = math.min(board.MAX_CRYSTAL_HP, cr.hp + e.amount)
        end
      end
    end
  end
end

local function update_replay(sdt)
  local r = S.replay
  r.t = r.t + sdt

  if r.t >= r.max_tick * REPLAY_TICK + REPLAY_TAIL then
    S.replay = nil
    S.replay_from = nil
    if S.pending_winner then
      S.phase = PHASE.GAMEOVER
      S.gameover_t = 0
      S.banner = nil
    elseif S.g.turn == "umbral" then
      enter_ai_think()
    else
      enter_player_turn()
    end
    return
  end

  local tick = math.floor(r.t / REPLAY_TICK) + 1
  if tick > r.max_tick then
    return -- last tick still animating, then the tail
  end
  if tick ~= r.tick then
    r.tick = tick
    enter_replay_tick(tick)
  end

  local frac = (r.t - (r.tick - 1) * REPLAY_TICK) / REPLAY_TICK
  if not r.hit_done and frac >= REPLAY_HIT_AT then
    r.hit_done = true
    apply_replay_events(r)
  end
end

-- beam segments for the current tick, with heads advanced by replay time
local function replay_segments()
  local r = S.replay
  if not r then
    return nil
  end
  local tick_start = (r.tick - 1) * REPLAY_TICK
  local head = math.min(1, (r.t - tick_start) / (REPLAY_HIT_AT * REPLAY_TICK))
  local segs = {}
  for _, seg in ipairs(r.segs) do
    segs[#segs + 1] = {
      x1 = seg.x1, y1 = seg.y1, x2 = seg.x2, y2 = seg.y2,
      color = seg.color, intensity = seg.intensity, head = head,
    }
  end
  return segs
end

-- -------------------------------------------------------------- ai turn

local function gem_map(b)
  local map = {}
  for y = 0, board.ROWS - 1 do
    for x = 0, board.COLS - 1 do
      local gem = board.gem_at(b, x, y)
      if gem then
        map[cellkey(x, y)] = { x = x, y = y, kind = gem.kind }
      end
    end
  end
  return map
end

function enter_ai_think()
  game.upkeep(S.g)
  S.phase = PHASE.AI_THINK
  S.phase_t = 0
  set_banner("UMBRAL COURT", "the shadows weave light")
end

-- the ai runs synchronously; its placements are diffed out of the board and
-- revealed one by one so the player sees what the court did
local function run_ai_turn()
  local before = gem_map(S.g.board)
  ai.take_turn(S.g, "umbral", S.difficulty, S.rng_fn)
  S.preview_cache = {}

  local after = gem_map(S.g.board)
  local queue = {}
  for k, gem in pairs(after) do
    if not before[k] then
      queue[#queue + 1] = gem
    end
  end
  table.sort(queue, function(a, b)
    if a.y ~= b.y then
      return a.y < b.y
    end
    return a.x < b.x
  end)

  S.ai_queue = queue
  S.reveal_i = 0
  S.reveal_t = 0
  S.place_beat = 0
  S.reveal_gem = nil
  S.hidden_gems = {}
  for _, gem in ipairs(queue) do
    S.hidden_gems[cellkey(gem.x, gem.y)] = true
  end
  S.phase = PHASE.AI_PLACE
end

local function update_ai_place(sdt)
  if S.reveal_i < #S.ai_queue then
    S.reveal_t = S.reveal_t + sdt
    while S.reveal_t >= AI_REVEAL and S.reveal_i < #S.ai_queue do
      S.reveal_t = S.reveal_t - AI_REVEAL
      S.reveal_i = S.reveal_i + 1
      local gem = S.ai_queue[S.reveal_i]
      S.hidden_gems[cellkey(gem.x, gem.y)] = nil
      S.reveal_gem = { x = gem.x, y = gem.y, frac = 0 }
      add_fx("ring", gem.x, gem.y, theme.colors.umbral)
    end
    return
  end
  if S.reveal_gem then
    return -- let the last pop finish
  end
  S.place_beat = S.place_beat + sdt
  if S.place_beat >= AI_BEAT then
    end_turn_now()
  end
end

-- ------------------------------------------------------------ turn flow

function end_turn_now()
  S.replay_from = board.copy(S.g.board)
  S.pending_winner = game.end_turn(S.g)
  S.hidden_gems = nil
  S.reveal_gem = nil
  clear_selection()
  start_replay()
  S.phase = PHASE.REPLAY
end

function enter_player_turn()
  game.upkeep(S.g)
  S.preview_cache = {}
  S.phase = PHASE.PLAYER
  set_banner("ROUND " .. S.g.round, "your move, warden")
end

-- ---------------------------------------------------------------- photos

local function save_photo(name)
  local ok, err = pcall(function()
    scene:newImageData():encode("png", "prismward_photo.png")
    local data = love.filesystem.read("prismward_photo.png")
    if not data then
      error("encode produced no readable file")
    end
    -- the verify harness reads shots back from /tmp/opencode; an interactive
    -- f12 falls back to the love save directory when that path is absent
    local path = "/tmp/opencode/" .. name
    local f = io.open(path, "wb")
    if f then
      f:write(data)
      f:close()
      return
    end
    if verify then
      error("cannot open " .. path)
    end
    love.filesystem.write(name, data)
    print("photo saved to " .. love.filesystem.getSaveDirectory() .. name)
  end)
  if ok then
    if verify then
      verify.shots = verify.shots + 1
    end
  else
    print("photo failed:", err)
  end
end

-- ---------------------------------------------------------------- verify

-- stages: 0 fresh first turn -> 1 preview held -> 2 gem placed ->
-- 3 resolution watched -> 4 self-play (dawn handed to the same ai)
local function verify_update(dt)
  local v = verify
  v.t = v.t + dt

  if v.t > 300 then
    print("VERIFY TIMEOUT after " .. math.floor(v.t) .. "s")
    love.event.quit(1)
    return
  end
  if S.g.round > 120 then
    print("VERIFY: game did not finish within 120 rounds")
    love.event.quit(1)
    return
  end

  if S.phase == PHASE.GAMEOVER then
    -- the overlay fades in over gameover_t; shoot after it settles so the
    -- photo shows the result screen, not the bare board
    if S.gameover_t >= 0.8 and not v.gameover_shot then
      v.gameover_shot = true
      save_photo("prismward_verify_gameover.png")
      print(string.format("VERIFY OK: winner=%s rounds=%d seed=%d shots=%d",
        tostring(S.g.winner), S.g.round, v.seed, v.shots))
      love.event.quit(0)
    end
    return
  end

  if S.phase ~= PHASE.PLAYER then
    -- wait until the beam heads are actually visible, not tick zero where
    -- every segment still has zero length
    if v.stage == 3 and S.replay and not v.resolution_shot
        and #S.replay.segs > 0 and S.replay.t >= REPLAY_TICK * 0.5 then
      v.resolution_shot = true
      save_photo("prismward_verify_resolution.png")
    end
    return
  end

  if v.stage == 4 then
    if S.g.round >= 3 and not v.midgame_shot then
      v.midgame_shot = true
      save_photo("prismward_verify_midgame.png")
    end
    if not v.auto_wait then
      ai.take_turn(S.g, "dawn", "adept", S.rng_fn)
      v.auto_wait = 0.3
    else
      v.auto_wait = v.auto_wait - dt
      if v.auto_wait <= 0 then
        v.auto_wait = nil
        end_turn_now()
      end
    end
    return
  end

  -- stage 0 waits for one completed frame so the first screenshot captures
  -- a drawn board, not the blank scene canvas
  if v.stage == 0 then
    if (S.draw_n or 0) < 1 then
      return
    end
    save_photo("prismward_verify_start.png")
    v.pick = nil
    for i, kind in ipairs(S.g.dawn.hand) do
      if cards.KINDS[kind].cost <= S.g.dawn.focus then
        v.pick = i
        break
      end
    end
    if v.pick then
      S.selected_index = v.pick
      select_kind(S.g.dawn.hand[v.pick])
      local cells = game.legal_cells(S.g, "dawn", S.g.dawn.hand[v.pick])
      if #cells > 0 then
        S.hover_cell = { x = cells[1].x, y = cells[1].y }
      end
    end
    v.stage = 1
    v.wait = 0.6
    return
  end

  if v.stage == 1 then
    v.wait = v.wait - dt
    if v.wait <= 0 then
      save_photo("prismward_verify_preview.png")
      if S.hover_cell then
        try_place(S.hover_cell.x, S.hover_cell.y)
      end
      v.stage = 2
      v.wait = 0.45
    end
    return
  end

  if v.stage == 2 then
    v.wait = v.wait - dt
    if v.wait <= 0 then
      save_photo("prismward_verify_placed.png")
      v.stage = 3
      end_turn_now()
    end
    return
  end

  -- stage 3 ended with the replay; stage 4 hands the match to the ai and
  -- grabs the mid-game screenshot once rounds pile up
  v.stage = 4
end

-- ----------------------------------------------------------------- input

local function to_scene(x, y)
  return (x - S.view_ox) / S.view_s, (y - S.view_oy) / S.view_s
end

local function update_hover()
  S.hover_index = nil
  S.hover_cell = nil
  S.hover_end_turn = false
  if S.phase ~= PHASE.PLAYER then
    return
  end
  local mx, my = S.mouse.x, S.mouse.y
  S.hover_end_turn = theme.in_rect(mx, my, theme.END_TURN_RECT)
  S.hover_index = ui.card_index_at(mx, my, S.g)
  if S.selected_index then
    local cx, cy = ui.cell_at(mx, my)
    if cx and S.legal_set and S.legal_set[cellkey(cx, cy)] then
      S.hover_cell = { x = cx, y = cy }
    end
  end
end

function love.mousemoved(x, y)
  S.mouse.x, S.mouse.y = to_scene(x, y)
  update_hover()
end

function love.mousepressed(x, y, button)
  local sx, sy = to_scene(x, y)
  S.mouse.x, S.mouse.y = sx, sy

  if button == 2 then
    clear_selection()
    return
  end

  if S.phase == PHASE.PLAYER then
    if theme.in_rect(sx, sy, theme.END_TURN_RECT) then
      end_turn_now()
      return
    end
    local idx = ui.card_index_at(sx, sy, S.g)
    if idx then
      local kind = S.g.dawn.hand[idx]
      if cards.KINDS[kind].cost <= S.g.dawn.focus then
        if S.selected_index == idx then
          clear_selection()
        else
          S.selected_index = idx
          select_kind(kind)
        end
      end
      return
    end
    if S.selected_index and S.hover_cell
        and S.legal_set[cellkey(S.hover_cell.x, S.hover_cell.y)] then
      try_place(S.hover_cell.x, S.hover_cell.y)
    end
  elseif S.phase == PHASE.GAMEOVER then
    if theme.in_rect(sx, sy, ui.gameover_button_rect()) then
      restart_game()
    end
  end
end

function love.keypressed(key)
  if key == "f12" then
    save_photo("prismward_photo.png")
    return
  end
  if S.phase == PHASE.PLAYER then
    if key == "e" then
      end_turn_now()
    elseif key == "escape" then
      clear_selection()
    end
  elseif S.phase == PHASE.GAMEOVER and key == "r" then
    restart_game()
  end
end

-- ----------------------------------------------------------------- loop

function love.load()
  for i = 1, #arg do
    if arg[i] == "--verify" then
      verify = {
        seed = tonumber(arg[i + 1]) or 7,
        t = 0,
        stage = 0,
        shots = 0,
      }
      break
    end
  end
  if verify then
    love.errorhandler = function(err)
      print("VERIFY ERROR:", err)
      love.event.quit(1)
      return function() end
    end
  end

  scene = love.graphics.newCanvas(theme.SCENE_W, theme.SCENE_H)
  backdrop = ui.make_backdrop()

  local w, h = love.graphics.getDimensions()
  S.view_s = math.min(w / theme.SCENE_W, h / theme.SCENE_H)
  S.view_ox = (w - theme.SCENE_W * S.view_s) / 2
  S.view_oy = (h - theme.SCENE_H * S.view_s) / 2

  start_game(verify and verify.seed or nil)
end

function love.update(dt)
  dt = math.min(dt, 0.05)
  local sdt = dt * S.time_scale
  S.time = S.time + dt

  if S.banner then
    S.banner.t = S.banner.t + sdt
    if S.banner.t >= S.banner.dur then
      S.banner = nil
    end
  end

  for i = #S.fx, 1, -1 do
    local fx = S.fx[i]
    fx.t = fx.t + sdt / FX_LIFE
    if fx.t >= 1 then
      table.remove(S.fx, i)
    end
  end

  if S.reveal_gem then
    S.reveal_gem.frac = math.min(1, S.reveal_gem.frac + sdt / GEM_POP)
    if S.reveal_gem.frac >= 1 then
      S.reveal_gem = nil
    end
  end

  if verify then
    verify_update(dt)
  end

  if S.phase == PHASE.REPLAY then
    update_replay(sdt)
  elseif S.phase == PHASE.AI_THINK then
    S.phase_t = S.phase_t + sdt
    if S.phase_t >= AI_THINK then
      run_ai_turn()
    end
  elseif S.phase == PHASE.AI_PLACE then
    update_ai_place(sdt)
  elseif S.phase == PHASE.PLAYER then
    update_preview()
  elseif S.phase == PHASE.GAMEOVER then
    S.gameover_t = S.gameover_t + dt
  end
end

local function render_scene()
  local view = {
    time = S.time,
    focus = S.g.dawn.focus,
    interactive = S.phase == PHASE.PLAYER,
    hover_index = S.hover_index,
    selected_index = S.selected_index,
    hover_end_turn = S.hover_end_turn,
    waning = S.g.round >= beams.WANING_ROUND,
    board = S.replay and S.replay.b or nil,
  }

  ui.draw_backdrop(backdrop)

  local board_opts = {
    time = S.time,
    legal = S.legal_set,
    hover_cell = S.hover_cell,
    reveal_gem = S.reveal_gem,
    hidden_gems = S.hidden_gems,
  }
  ui.draw_board(S.replay and S.replay.b or S.g.board, board_opts)

  if S.preview then
    ui.draw_ghost_paths(S.preview, S.time)
  end
  if S.replay then
    ui.draw_beam_segments(replay_segments())
  end

  ui.draw_fx(S.fx)
  ui.draw_hand(S.g, view)
  ui.draw_hud(S.g, view)
  ui.draw_banner(S.banner)

  if S.phase == PHASE.GAMEOVER then
    local hover = theme.in_rect(S.mouse.x, S.mouse.y, ui.gameover_button_rect())
    ui.draw_gameover(S.g.winner, S.g.round, S.gameover_t, hover)
  end
end

function love.draw()
  S.draw_n = (S.draw_n or 0) + 1
  local w, h = love.graphics.getDimensions()
  local s = math.min(w / theme.SCENE_W, h / theme.SCENE_H)
  S.view_s = s
  S.view_ox = (w - theme.SCENE_W * s) / 2
  S.view_oy = (h - theme.SCENE_H * s) / 2

  love.graphics.setCanvas(scene)
  love.graphics.clear(0, 0, 0, 1)

  -- this love build freezes the whole loop on a draw error, so verify mode
  -- catches it and exits with the message instead of hanging silently
  local ok, err = pcall(render_scene)
  if not ok then
    if verify then
      print("VERIFY DRAW ERROR: " .. tostring(err))
      love.event.quit(1)
    else
      error(err)
    end
  end

  love.graphics.setCanvas()
  love.graphics.clear(0.02, 0.02, 0.05, 1)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(scene, S.view_ox, S.view_oy, 0, s, s)
end