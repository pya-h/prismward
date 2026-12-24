-- every drawn surface of prismward: backdrop, lattice, gems, crystals,
-- beams, hand fan, hud, banner and game-over overlay, plus the geometry
-- main.lua uses to route mouse input. reads game state, never mutates it.

local board = require("src.board")
local cards = require("src.cards")
local theme = require("src.theme")

local ui = {}

local C = theme.colors

-- helpers defined further down; declared here so the board and hud draws
-- above resolve them as locals — a plain `local function` declared later
-- would be invisible to them and compile as a nil global lookup
local draw_crystal, draw_gem, draw_kind_icon
local draw_side_hud, draw_focus_meter, draw_end_turn_button

local function set_col(c, a)
  love.graphics.setColor(c[1], c[2], c[3], a == nil and 1 or a)
end

local function lerp(a, b, t)
  return a + (b - a) * t
end

local function ease_out(t)
  return 1 - (1 - t) * (1 - t)
end

local function diamond(cx, cy, r)
  return cx, cy - r, cx + r, cy, cx, cy + r, cx - r, cy
end

-- backdrop: pre-rendered once at boot (gradient + soft glow behind the lattice)
function ui.make_backdrop()
  local canvas = love.graphics.newCanvas(theme.SCENE_W, theme.SCENE_H)
  love.graphics.setCanvas(canvas)

  local bands = 80
  local band_h = theme.SCENE_H / bands
  for i = 0, bands - 1 do
    local f = i / (bands - 1)
    set_col({
      lerp(C.bg_top[1], C.bg_bottom[1], f),
      lerp(C.bg_top[2], C.bg_bottom[2], f),
      lerp(C.bg_top[3], C.bg_bottom[3], f),
    })
    love.graphics.rectangle("fill", 0, i * band_h, theme.SCENE_W, band_h + 1)
  end

  local glow_x = theme.BOARD_X + board.COLS * theme.CELL / 2
  local glow_y = theme.BOARD_Y + board.ROWS * theme.CELL / 2
  love.graphics.setBlendMode("add")
  for r = 300, 48, -26 do
    set_col({ 0.32, 0.26, 0.62 }, 0.014)
    love.graphics.circle("fill", glow_x, glow_y, r)
  end
  love.graphics.setBlendMode("alpha")
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.setCanvas()
  return canvas
end

function ui.draw_backdrop(canvas)
  love.graphics.setColor(1, 1, 1, 1)
  love.graphics.draw(canvas, 0, 0)
end

-- lattice, zones, gems and crystals. opts:
--   hidden_gems  set of "x,y" keys not yet revealed (ai placement animation)
--   reveal_gem   { x, y, frac } pop-in animation target
--   legal        set of "x,y" cells a selected card may fill
--   hover_cell   { x, y } cell under the cursor while a card is selected
--   time         animation clock
function ui.draw_board(b, opts)
  local time = opts.time
  love.graphics.setLineStyle("smooth")

  for y = 0, board.ROWS - 1 do
    for x = 0, board.COLS - 1 do
      local rx, ry, rw, rh = theme.cell_rect(x, y)
      local crystal = board.crystal_at(b, x, y)
      local edge_row = y == 0 or y == board.ROWS - 1

      set_col(C.panel, 0.5)
      love.graphics.rectangle("fill", rx + 3, ry + 3, rw - 6, rh - 6, 8, 8)
      set_col(C.lattice, 0.8)
      love.graphics.setLineWidth(1)
      love.graphics.rectangle("line", rx + 3, ry + 3, rw - 6, rh - 6, 8, 8)

      if edge_row and not crystal then
        -- spill cells: light that reaches them fizzles, mark them quietly
        set_col(C.text_dim, 0.25)
        love.graphics.line(rx + 10, ry + 10, rx + 18, ry + 18)
        love.graphics.line(rx + rw - 10, ry + rh - 10, rx + rw - 18, ry + rh - 18)
      elseif y == board.UMBRAL_ROW then
        set_col(C.umbral, 0.05)
        love.graphics.rectangle("fill", rx + 3, ry + 3, rw - 6, rh - 6, 8, 8)
      elseif y == board.CONTESTED_ROW then
        set_col(C.text, 0.035)
        love.graphics.rectangle("fill", rx + 3, ry + 3, rw - 6, rh - 6, 8, 8)
      elseif y == board.DAWN_ROW then
        set_col(C.dawn, 0.05)
        love.graphics.rectangle("fill", rx + 3, ry + 3, rw - 6, rh - 6, 8, 8)
      end

      if opts.legal and opts.legal[x .. "," .. y] then
        local hovered = opts.hover_cell and opts.hover_cell.x == x and opts.hover_cell.y == y
        if hovered then
          set_col(C.dawn, 0.14)
          love.graphics.rectangle("fill", rx + 5, ry + 5, rw - 10, rh - 10, 7, 7)
        end
        set_col(C.dawn_bright, 0.3 + 0.18 * math.sin(time * 4.2))
        love.graphics.setLineWidth(2)
        love.graphics.rectangle("line", rx + 6, ry + 6, rw - 12, rh - 12, 7, 7)
      end
    end
  end

  for _, cr in ipairs(b.crystals) do
    draw_crystal(cr, time)
  end

  for y = 0, board.ROWS - 1 do
    for x = 0, board.COLS - 1 do
      local gem = b.gems[y][x]
      if gem and not (opts.hidden_gems and opts.hidden_gems[x .. "," .. y]) then
        local scale, alpha = 1, 1
        if opts.reveal_gem and opts.reveal_gem.x == x and opts.reveal_gem.y == y then
          local frac = math.min(opts.reveal_gem.frac, 1)
          scale = lerp(0.3, 1, ease_out(frac))
          alpha = frac
        end
        draw_gem(gem, x, y, scale, alpha, time)
      end
    end
  end
end

draw_crystal = function(cr, time)
  local cx, cy = theme.cell_to_px(cr.x, cr.y)
  local owner_col = cr.owner == "dawn" and C.dawn or C.umbral
  local bright = cr.owner == "dawn" and C.dawn_bright or C.umbral_bright

  if cr.hp <= 0 then
    set_col({ 0.16, 0.15, 0.24 }, 0.9)
    love.graphics.polygon("fill", diamond(cx, cy + 4, 16))
    set_col({ 0.3, 0.29, 0.42 }, 0.8)
    love.graphics.setLineWidth(1.5)
    love.graphics.polygon("line", diamond(cx, cy + 4, 16))
    love.graphics.line(cx - 8, cy - 2, cx + 3, cy + 10)
    love.graphics.line(cx + 6, cy - 4, cx - 2, cy + 6)
    return
  end

  local pulse = 0.1 + 0.03 * math.sin(time * 2.2 + cr.x * 1.7)
  love.graphics.setBlendMode("add")
  set_col(owner_col, pulse)
  love.graphics.circle("fill", cx, cy, 32)
  love.graphics.setBlendMode("alpha")

  local pts = { cx, cy - 24, cx + 15, cy - 7, cx + 11, cy + 19, cx, cy + 26, cx - 11, cy + 19, cx - 15, cy - 7 }
  set_col({ owner_col[1] * 0.28, owner_col[2] * 0.28, owner_col[3] * 0.34 }, 1)
  love.graphics.polygon("fill", pts)
  set_col(bright, 0.95)
  love.graphics.setLineWidth(2)
  love.graphics.polygon("line", pts)
  set_col(bright, 0.3)
  love.graphics.setLineWidth(1)
  love.graphics.line(cx, cy - 24, cx + 11, cy + 19)
  love.graphics.line(cx, cy - 24, cx - 11, cy + 19)
  love.graphics.line(cx - 15, cy - 7, cx + 15, cy - 7)
  set_col(C.text, 0.75)
  love.graphics.circle("fill", cx - 4, cy - 11, 2.2)

  local frac = cr.hp / board.MAX_CRYSTAL_HP
  local bar_w, bar_h = 56, 5
  local bx, by = cx - bar_w / 2, cy + 34
  set_col({ 0, 0, 0 }, 0.45)
  love.graphics.rectangle("fill", bx - 1, by - 1, bar_w + 2, bar_h + 2, 3, 3)
  set_col({ lerp(C.hp_low[1], C.hp[1], frac), lerp(C.hp_low[2], C.hp[2], frac), lerp(C.hp_low[3], C.hp[3], frac) })
  love.graphics.rectangle("fill", bx, by, bar_w * frac, bar_h, 2, 2)
end

draw_gem = function(gem, x, y, scale, alpha, time)
  local cx, cy = theme.cell_to_px(x, y)
  local owner_col = gem.owner == "dawn" and C.dawn or C.umbral

  love.graphics.push()
  love.graphics.translate(cx, cy)
  love.graphics.scale(scale)

  love.graphics.setBlendMode("add")
  set_col(owner_col, (0.05 + 0.02 * math.sin(time * 2 + x * 7.3 + y * 13.1)) * alpha)
  love.graphics.circle("fill", 0, 0, 27)
  love.graphics.setBlendMode("alpha")

  set_col(C.panel_lit, 0.95 * alpha)
  love.graphics.rectangle("fill", -24, -24, 48, 48, 9, 9)
  set_col(owner_col, 0.85 * alpha)
  love.graphics.setLineWidth(2)
  love.graphics.rectangle("line", -24, -24, 48, 48, 9, 9)

  draw_kind_icon(gem.kind, alpha, time)
  love.graphics.pop()
end

draw_kind_icon = function(kind, alpha, time)
  local col = theme.gem_colors[kind]
  love.graphics.setLineStyle("smooth")
  love.graphics.setLineWidth(3)

  if kind == "mirror_slash" or kind == "mirror_back" then
    set_col(col, alpha)
    if kind == "mirror_slash" then
      love.graphics.line(-11, 11, 11, -11)
      love.graphics.line(-11, 5, -11, 11)
      love.graphics.line(-11, 11, -5, 11)
      love.graphics.line(5, -11, 11, -11)
      love.graphics.line(11, -11, 11, -5)
    else
      love.graphics.line(-11, -11, 11, 11)
      love.graphics.line(-11, -11, -5, -11)
      love.graphics.line(-11, -11, -11, -5)
      love.graphics.line(11, 5, 11, 11)
      love.graphics.line(11, 11, 5, 11)
    end
  elseif kind == "prism" then
    set_col(col, alpha)
    love.graphics.polygon("line", 0, -13, -12, 9, 12, 9)
    set_col(col, 0.6 * alpha)
    love.graphics.setLineWidth(2)
    love.graphics.line(3, -2, 15, -8)
    love.graphics.line(3, 1, 15, 5)
  elseif kind == "amplifier" then
    set_col(col, alpha)
    love.graphics.line(-10, 1, 0, -7, 10, 1)
    love.graphics.line(-10, 11, 0, 3, 10, 11)
  elseif kind == "bulwark" then
    set_col(col, alpha)
    love.graphics.line(-10, -11, 10, -11)
    love.graphics.line(-10, -11, -10, 1)
    love.graphics.line(-10, 1, 0, 12)
    love.graphics.line(0, 12, 10, 1)
    love.graphics.line(10, 1, 10, -11)
    set_col(col, 0.55 * alpha)
    love.graphics.setLineWidth(2)
    love.graphics.line(-10, -4, 10, -4)
  elseif kind == "lens_ruby" or kind == "lens_sapphire" or kind == "lens_emerald" then
    set_col(col, 0.9 * alpha)
    love.graphics.circle("fill", 0, 0, 9.5)
    set_col({ 1, 1, 1 }, 0.55 * alpha)
    love.graphics.setLineWidth(1.5)
    love.graphics.circle("line", 0, 0, 9.5)
    set_col({ 1, 1, 1 }, 0.8 * alpha)
    love.graphics.circle("fill", -3, -3.5, 2.4)
  elseif kind == "sunstone" then
    set_col(col, 0.95 * alpha)
    love.graphics.circle("fill", 0, 0, 6.5)
    set_col(col, 0.8 * alpha)
    love.graphics.setLineWidth(2.4)
    for k = 0, 7 do
      local a = k * math.pi / 4
      local shimmer = 1 + 0.12 * math.sin(time * 3 + k)
      love.graphics.line(math.cos(a) * 9, math.sin(a) * 9, math.cos(a) * 14 * shimmer, math.sin(a) * 14 * shimmer)
    end
  end
end

-- live beam trails during a resolution replay. segments:
-- { x1, y1, x2, y2, head (0..1), intensity, color } in cell coordinates
function ui.draw_beam_segments(segments)
  love.graphics.setLineStyle("smooth")
  love.graphics.setBlendMode("add")
  for _, seg in ipairs(segments) do
    local x1, y1 = theme.cell_to_px(seg.x1, seg.y1)
    local x2, y2 = theme.cell_to_px(seg.x2, seg.y2)
    local hx = lerp(x1, x2, seg.head)
    local hy = lerp(y1, y2, seg.head)
    local col = theme.beam_colors[seg.color] or theme.beam_colors.white

    set_col(col, 0.14)
    love.graphics.setLineWidth(7 + seg.intensity * 2.4)
    love.graphics.line(x1, y1, hx, hy)
    set_col(col, 0.3)
    love.graphics.setLineWidth(3.6 + seg.intensity * 1.2)
    love.graphics.line(x1, y1, hx, hy)
    set_col({ lerp(col[1], 1, 0.6), lerp(col[2], 1, 0.6), lerp(col[3], 1, 0.6) }, 0.9)
    love.graphics.setLineWidth(1.6 + seg.intensity * 0.8)
    love.graphics.line(x1, y1, hx, hy)
    set_col(col, 0.25)
    love.graphics.circle("fill", hx, hy, 6 + seg.intensity)
    set_col({ 1, 1, 1 }, 0.9)
    love.graphics.circle("fill", hx, hy, 2.2 + seg.intensity * 0.7)
  end
  love.graphics.setBlendMode("alpha")
  love.graphics.setColor(1, 1, 1, 1)
end

-- faint predicted paths while a card is selected over a legal cell.
-- paths: { { color = "ruby", points = { {x, y}, ... } } }
function ui.draw_ghost_paths(paths, time)
  love.graphics.setLineStyle("smooth")
  love.graphics.setBlendMode("add")
  local alpha = 0.16 + 0.04 * math.sin(time * 3)
  for _, path in ipairs(paths) do
    local col = theme.beam_colors[path.color] or theme.beam_colors.white
    set_col(col, alpha)
    love.graphics.setLineWidth(2.5)
    local pts = path.points
    for i = 1, #pts - 1 do
      local x1, y1 = theme.cell_to_px(pts[i].x, pts[i].y)
      local x2, y2 = theme.cell_to_px(pts[i + 1].x, pts[i + 1].y)
      love.graphics.line(x1, y1, x2, y2)
    end
    set_col(col, alpha * 1.5)
    for _, p in ipairs(pts) do
      local px, py = theme.cell_to_px(p.x, p.y)
      love.graphics.circle("fill", px, py, 2.4)
    end
  end
  love.graphics.setBlendMode("alpha")
  love.graphics.setColor(1, 1, 1, 1)
end

-- transient event flashes. entries: { kind, x, y, t (0..1), color }
-- kinds: ring, burst, flash, heal, poof, star
function ui.draw_fx(entries)
  love.graphics.setLineStyle("smooth")
  for _, fx in ipairs(entries) do
    local cx, cy = theme.cell_to_px(fx.x, fx.y)
    local col = fx.color or theme.beam_colors.white
    local fade = 1 - fx.t

    if fx.kind == "ring" then
      love.graphics.setBlendMode("add")
      set_col(col, 0.7 * fade)
      love.graphics.setLineWidth(3.2 * fade + 0.6)
      love.graphics.circle("line", cx, cy, 6 + 26 * fx.t)
    elseif fx.kind == "burst" then
      love.graphics.setBlendMode("add")
      set_col(col, 0.8 * fade)
      love.graphics.setLineWidth(2.4 * fade + 0.5)
      for k = 0, 6 do
        local a = k * math.pi * 2 / 7 + 0.35
        local r0 = 4 + 16 * fx.t
        love.graphics.line(cx + math.cos(a) * r0, cy + math.sin(a) * r0,
          cx + math.cos(a) * (r0 + 8 * fade + 3), cy + math.sin(a) * (r0 + 8 * fade + 3))
      end
    elseif fx.kind == "flash" then
      love.graphics.setBlendMode("add")
      set_col(col, 0.4 * fade)
      love.graphics.circle("fill", cx, cy, 7 + 22 * fx.t)
      set_col({ 1, 1, 1 }, 0.5 * fade)
      love.graphics.circle("fill", cx, cy, 4 * fade)
    elseif fx.kind == "heal" then
      love.graphics.setBlendMode("add")
      set_col(col, 0.8 * fade)
      for k = 0, 2 do
        local ox = math.sin(k * 2.1 + fx.t * 6) * 5
        love.graphics.circle("fill", cx + ox, cy - 18 * fx.t - k * 5, 2.6)
      end
    elseif fx.kind == "poof" then
      set_col({ 0.6, 0.6, 0.72 }, 0.35 * fade)
      love.graphics.circle("fill", cx, cy, 3 + 9 * fx.t)
    elseif fx.kind == "star" then
      love.graphics.setBlendMode("add")
      set_col(col, 0.85 * fade)
      love.graphics.setLineWidth(2.2 * fade + 0.5)
      local len = 9 + 15 * fx.t
      love.graphics.line(cx - len, cy, cx + len, cy)
      love.graphics.line(cx, cy - len, cx, cy + len)
      love.graphics.circle("fill", cx, cy, 3 * fade + 1)
    end
    love.graphics.setBlendMode("alpha")
  end
  love.graphics.setColor(1, 1, 1, 1)
end

-- fan geometry shared by drawing and hit testing
function ui.hand_layout(g)
  local hand = g.dawn.hand
  local n = #hand
  local layout = {}
  if n == 0 then
    return layout
  end
  local spread = math.min(theme.HAND_MAX_SPREAD, theme.HAND_SPAN / math.max(n - 1, 1))
  for i = 1, n do
    local offset = i - (n + 1) / 2
    layout[i] = {
      cx = theme.HAND_CX + offset * spread,
      cy = theme.HAND_CY + math.abs(offset) * 5,
      angle = offset * 0.05,
    }
  end
  return layout
end

local function draw_hand_card(kind, pos, view, index)
  local def = cards.KINDS[kind]
  local affordable = def.cost <= view.focus
  local is_selected = view.selected_index == index
  local is_hovered = view.interactive and view.hover_index == index

  local lift = is_hovered and 20 or 0
  local scale = is_hovered and 1.07 or (is_selected and 1.03 or 1)

  love.graphics.push()
  love.graphics.translate(pos.cx, pos.cy - lift)
  love.graphics.rotate(pos.angle)
  love.graphics.scale(scale)

  local w, h = theme.CARD_W, theme.CARD_H
  local base_alpha = affordable and 1 or 0.55

  set_col({ 0, 0, 0 }, 0.32 * base_alpha)
  love.graphics.rectangle("fill", -w / 2 + 2, -h / 2 + 4, w, h, 10, 10)

  set_col(is_hovered and C.panel_lit or C.panel, 0.97 * base_alpha)
  love.graphics.rectangle("fill", -w / 2, -h / 2, w, h, 10, 10)

  if is_selected then
    love.graphics.setBlendMode("add")
    set_col(C.dawn_bright, 0.2 + 0.1 * math.sin(view.time * 5))
    love.graphics.rectangle("fill", -w / 2 - 4, -h / 2 - 4, w + 8, h + 8, 12, 12)
    love.graphics.setBlendMode("alpha")
  end
  set_col(is_selected and C.dawn_bright or (is_hovered and C.dawn or C.lattice), (is_selected or is_hovered) and 1 or 0.9)
  love.graphics.setLineWidth(is_selected and 2.5 or 2)
  love.graphics.rectangle("line", -w / 2, -h / 2, w, h, 10, 10)

  -- cost gem
  set_col(C.dawn, 0.9 * base_alpha)
  love.graphics.circle("fill", -w / 2 + 17, -h / 2 + 17, 12)
  set_col(C.dawn_bright, base_alpha)
  love.graphics.setLineWidth(1.5)
  love.graphics.circle("line", -w / 2 + 17, -h / 2 + 17, 12)
  love.graphics.setFont(theme.ui_bold(13))
  set_col({ 0.12, 0.08, 0.02 }, base_alpha)
  love.graphics.printf(tostring(def.cost), -w / 2 + 11, -h / 2 + 10, 12, "center")

  -- icon
  love.graphics.push()
  love.graphics.translate(0, -h / 2 + 58)
  love.graphics.scale(0.92)
  draw_kind_icon(kind, base_alpha, view.time)
  love.graphics.pop()

  -- name
  love.graphics.setFont(theme.ui_bold(12))
  set_col(C.text, base_alpha)
  love.graphics.printf(def.name, -w / 2 + 4, -h / 2 + 86, w - 8, "center")

  -- rules text
  love.graphics.setFont(theme.ui(10))
  set_col(C.text_dim, base_alpha)
  local lines = theme.wrap_text(def.text, theme.ui(10), w - 18)
  local y = -h / 2 + 103
  for _, line in ipairs(lines) do
    love.graphics.printf(line, -w / 2 + 9, y, w - 18, "center")
    y = y + 12
  end

  -- hardness pips
  for k = 1, def.hardness do
    local px = w / 2 - 12 - (k - 1) * 9
    set_col(C.text_dim, 0.9 * base_alpha)
    love.graphics.polygon("fill", diamond(px, h / 2 - 12, 3.4))
  end

  love.graphics.pop()
  love.graphics.setColor(1, 1, 1, 1)
end

-- hovered card draws last so its lift sits on top of the fan
function ui.draw_hand(g, view)
  local hand = g.dawn.hand
  local layout = ui.hand_layout(g)

  for i = 1, #layout do
    if i ~= view.hover_index then
      draw_hand_card(hand[i], layout[i], view, i)
    end
  end
  local hi = view.hover_index
  if hi and hand[hi] then
    draw_hand_card(hand[hi], layout[hi], view, hi)
  end
end

function ui.draw_hud(g, view)
  -- during a replay the hud follows the animated board copy, so crystal
  -- pips drop when the beams land instead of when the turn ended
  local b = view.board or g.board
  draw_side_hud(g, "umbral", 32, 26, view.time, b)
  draw_side_hud(g, "dawn", 32, 606, view.time, b)

  love.graphics.setFont(theme.ui_bold(17))
  set_col(C.text, 0.9)
  love.graphics.printf("ROUND " .. g.round, 0, 30, theme.SCENE_W, "center")
  if view.waning then
    love.graphics.setFont(theme.ui(11))
    set_col(C.hp_low, 0.75 + 0.2 * math.sin(view.time * 3))
    love.graphics.printf("the light wanes", 0, 54, theme.SCENE_W, "center")
  end

  draw_focus_meter(g)
  draw_end_turn_button(view)
end

function draw_side_hud(g, owner, x, y, time, b)
  local is_dawn = owner == "dawn"
  local col = is_dawn and C.dawn or C.umbral
  local bright = is_dawn and C.dawn_bright or C.umbral_bright

  love.graphics.setFont(theme.ui_bold(14))
  set_col(bright, 0.95)
  love.graphics.print(is_dawn and "DAWN WARDENS" or "UMBRAL COURT", x, y)

  local side = g[owner]
  love.graphics.setFont(theme.ui(11))
  set_col(C.text_dim, 0.85)
  love.graphics.printf("deck " .. #side.deck .. "   hand " .. #side.hand, x, y + 44, 200, "left")

  local index = 0
  for _, cr in ipairs(b.crystals) do
    if cr.owner == owner then
      index = index + 1
      local cx = x + 12 + (index - 1) * 26
      local cy = y + 24
      set_col(col, 0.35)
      love.graphics.setLineWidth(1.5)
      love.graphics.polygon("line", diamond(cx, cy, 9))
      if cr.hp > 0 then
        local frac = cr.hp / board.MAX_CRYSTAL_HP
        set_col(col, 0.5 + 0.4 * frac)
        love.graphics.polygon("fill", diamond(cx, cy, 9 * (0.35 + 0.65 * frac)))
      end
    end
  end
end

function draw_focus_meter(g)
  local side = g.dawn
  local rect = theme.END_TURN_RECT
  local x, y = rect.x, rect.y + rect.h + 14

  love.graphics.setFont(theme.ui(11))
  set_col(C.text_dim, 0.9)
  love.graphics.print("FOCUS", x, y)
  love.graphics.setFont(theme.ui_bold(12))
  set_col(C.text, 0.9)
  love.graphics.print(side.focus .. "/" .. side.max_focus, x + 46, y - 1)

  for k = 1, theme.MAX_FOCUS_PIPS do
    local cx = x + 8 + (k - 1) * 20
    local filled = k <= side.focus
    local within_max = k <= side.max_focus
    if filled then
      set_col(C.dawn, 0.95)
      love.graphics.polygon("fill", diamond(cx, y + 22, 7))
    elseif within_max then
      set_col(C.dawn, 0.35)
      love.graphics.setLineWidth(1.5)
      love.graphics.polygon("line", diamond(cx, y + 22, 7))
    else
      set_col(C.lattice, 0.6)
      love.graphics.setLineWidth(1)
      love.graphics.polygon("line", diamond(cx, y + 22, 7))
    end
  end
end

function draw_end_turn_button(view)
  local rect = theme.END_TURN_RECT
  local hovered = view.interactive and view.hover_end_turn
  local enabled = view.interactive

  if hovered and enabled then
    love.graphics.setBlendMode("add")
    set_col(C.dawn, 0.12)
    love.graphics.rectangle("fill", rect.x - 4, rect.y - 4, rect.w + 8, rect.h + 8, 12, 12)
    love.graphics.setBlendMode("alpha")
  end

  set_col(enabled and C.panel_lit or C.panel, enabled and 0.97 or 0.6)
  love.graphics.rectangle("fill", rect.x, rect.y, rect.w, rect.h, 9, 9)
  set_col(enabled and C.dawn or C.lattice, enabled and (hovered and 1 or 0.8) or 0.6)
  love.graphics.setLineWidth(2)
  love.graphics.rectangle("line", rect.x, rect.y, rect.w, rect.h, 9, 9)

  love.graphics.setFont(theme.ui_bold(15))
  set_col(enabled and C.dawn_bright or C.text_dim, enabled and 1 or 0.55)
  love.graphics.printf("END TURN", rect.x, rect.y + rect.h / 2 - 9, rect.w, "center")
  love.graphics.setFont(theme.ui(10))
  set_col(C.text_dim, enabled and 0.7 or 0.4)
  love.graphics.printf("or press E", rect.x, rect.y + rect.h - 16, rect.w, "center")
end

function ui.draw_banner(banner)
  if not banner then
    return
  end
  local alpha = math.min(banner.t / 0.22, 1, math.max((banner.dur - banner.t) / 0.45, 0))
  if alpha <= 0 then
    return
  end
  local slide = (1 - ease_out(math.min(banner.t / 0.25, 1))) * -14
  local cx, cy = theme.SCENE_W / 2, 250 + slide

  set_col({ 0.02, 0.02, 0.06 }, 0.55 * alpha)
  love.graphics.rectangle("fill", cx - 330, cy - 42, 660, 92, 14, 14)

  love.graphics.setFont(theme.display(30))
  set_col(C.text, 0.95 * alpha)
  love.graphics.printf(banner.text, cx - 320, cy - 32, 640, "center")
  if banner.sub then
    love.graphics.setFont(theme.ui(13))
    set_col(C.text_dim, 0.9 * alpha)
    love.graphics.printf(banner.sub, cx - 320, cy + 12, 640, "center")
  end
  love.graphics.setColor(1, 1, 1, 1)
end

function ui.gameover_button_rect()
  return { x = theme.SCENE_W / 2 - 110, y = 486, w = 220, h = 50 }
end

function ui.draw_gameover(winner, rounds, time, hover_button)
  local fade = math.min(time * 1.4, 1)
  set_col({ 0, 0, 0 }, 0.62 * fade)
  love.graphics.rectangle("fill", 0, 0, theme.SCENE_W, theme.SCENE_H)

  local titles = {
    dawn = { "VICTORY", "the dawn wardens hold the lattice", C.dawn_bright },
    umbral = { "DEFEAT", "the umbral court claims the light", C.umbral_bright },
    draw = { "MUTUAL RUIN", "both wards fall together", C.text },
  }
  local title, sub, col = titles[winner][1], titles[winner][2], titles[winner][3]

  set_col(C.panel, 0.92 * fade)
  love.graphics.rectangle("fill", theme.SCENE_W / 2 - 280, 300, 560, 270, 16, 16)
  set_col(col, 0.7 * fade)
  love.graphics.setLineWidth(2)
  love.graphics.rectangle("line", theme.SCENE_W / 2 - 280, 300, 560, 270, 16, 16)

  love.graphics.setFont(theme.display_bold(46))
  set_col(col, fade)
  love.graphics.printf(title, theme.SCENE_W / 2 - 270, 330, 540, "center")
  love.graphics.setFont(theme.ui(14))
  set_col(C.text_dim, fade)
  love.graphics.printf(sub, theme.SCENE_W / 2 - 270, 396, 540, "center")
  love.graphics.setFont(theme.ui(12))
  set_col(C.text_dim, 0.75 * fade)
  love.graphics.printf("the duel lasted " .. rounds .. " rounds", theme.SCENE_W / 2 - 270, 420, 540, "center")

  local rect = ui.gameover_button_rect()
  set_col(hover_button and C.panel_lit or C.panel, fade)
  love.graphics.rectangle("fill", rect.x, rect.y, rect.w, rect.h, 9, 9)
  set_col(C.dawn, fade)
  love.graphics.setLineWidth(2)
  love.graphics.rectangle("line", rect.x, rect.y, rect.w, rect.h, 9, 9)
  love.graphics.setFont(theme.ui_bold(15))
  set_col(C.dawn_bright, fade)
  love.graphics.printf("PLAY AGAIN  (R)", rect.x, rect.y + rect.h / 2 - 9, rect.w, "center")
  love.graphics.setColor(1, 1, 1, 1)
end

-- hit tests ----------------------------------------------------------------

function ui.cell_at(mx, my)
  local x = math.floor((mx - theme.BOARD_X) / theme.CELL)
  local y = math.floor((my - theme.BOARD_Y) / theme.CELL)
  if x >= 0 and x < board.COLS and y >= 0 and y < board.ROWS then
    return x, y
  end
  return nil
end

function ui.card_index_at(mx, my, g)
  local layout = ui.hand_layout(g)
  local half_w, half_h = theme.CARD_W / 2, theme.CARD_H / 2
  for i = #layout, 1, -1 do
    local pos = layout[i]
    local dx, dy = mx - pos.cx, my - pos.cy
    local cos_a, sin_a = math.cos(pos.angle), math.sin(pos.angle)
    local lx = dx * cos_a + dy * sin_a
    local ly = -dx * sin_a + dy * cos_a
    if math.abs(lx) <= half_w and math.abs(ly) <= half_h then
      return i
    end
  end
  return nil
end

return ui