-- palette, layout geometry and fonts shared by the whole love layer
--
-- fonts are bundled under assets/fonts (lato under ofl-1.1, dejavu serif
-- under the bitstream vera license, both in assets/fonts/LICENSE-*.txt);
-- this love build cannot open absolute system font paths, and the fallback
-- keeps the game bootable if a bundled file ever goes missing.

local theme = {}

theme.SCENE_W = 1280
theme.SCENE_H = 800

-- board: 7x5 cells of 96px, centred with room for hud above and hand below
theme.CELL = 96
theme.BOARD_X = 304
theme.BOARD_Y = 108

-- hand fan and controls
theme.CARD_W = 108
theme.CARD_H = 148
theme.HAND_CX = 640
theme.HAND_CY = 674
-- widest the fan may stretch: keeps cards clear of the left hud text and
-- the right control column at any hand size
theme.HAND_MAX_SPREAD = 104
theme.HAND_SPAN = 890
theme.END_TURN_RECT = { x = 1056, y = 620, w = 176, h = 52 }

-- mirrors game.MAX_FOCUS; the focus meter draws one pip per focus point
theme.MAX_FOCUS_PIPS = 8

theme.colors = {
  bg_top = { 0.055, 0.05, 0.13 },
  bg_bottom = { 0.028, 0.026, 0.078 },
  panel = { 0.09, 0.085, 0.18 },
  panel_lit = { 0.13, 0.12, 0.24 },
  lattice = { 0.17, 0.16, 0.29 },
  dawn = { 1.0, 0.72, 0.3 },
  dawn_bright = { 1.0, 0.87, 0.6 },
  umbral = { 0.64, 0.44, 0.98 },
  umbral_bright = { 0.82, 0.68, 1.0 },
  text = { 0.93, 0.92, 0.97 },
  text_dim = { 0.6, 0.59, 0.74 },
  hp = { 0.45, 0.9, 0.55 },
  hp_low = { 0.95, 0.4, 0.3 },
}

theme.beam_colors = {
  white = { 0.82, 0.88, 1.0 },
  ruby = { 1.0, 0.28, 0.34 },
  sapphire = { 0.36, 0.6, 1.0 },
  emerald = { 0.35, 0.95, 0.55 },
}

theme.gem_colors = {
  mirror_slash = { 0.78, 0.84, 0.95 },
  mirror_back = { 0.78, 0.84, 0.95 },
  prism = { 0.9, 0.78, 1.0 },
  amplifier = { 1.0, 0.8, 0.42 },
  bulwark = { 0.55, 0.6, 0.76 },
  lens_ruby = { 1.0, 0.3, 0.36 },
  lens_sapphire = { 0.4, 0.62, 1.0 },
  lens_emerald = { 0.4, 0.95, 0.6 },
  sunstone = { 1.0, 0.85, 0.45 },
}

function theme.cell_to_px(x, y)
  return theme.BOARD_X + (x + 0.5) * theme.CELL, theme.BOARD_Y + (y + 0.5) * theme.CELL
end

function theme.cell_rect(x, y)
  return theme.BOARD_X + x * theme.CELL, theme.BOARD_Y + y * theme.CELL, theme.CELL, theme.CELL
end

function theme.in_rect(mx, my, rect)
  return mx >= rect.x and mx <= rect.x + rect.w and my >= rect.y and my <= rect.y + rect.h
end

-- font cache: family + weight + size -> font, built on first use
local SOURCES = {
  ui = { regular = "assets/fonts/Lato-Regular.ttf", bold = "assets/fonts/Lato-Bold.ttf" },
  display = { regular = "assets/fonts/DejaVuSerif.ttf", bold = "assets/fonts/DejaVuSerif-Bold.ttf" },
}

local font_cache = {}

local function font_for(family, bold, size)
  local key = family .. (bold and "b" or "r") .. size
  local cached = font_cache[key]
  if not cached then
    local ok, font = pcall(love.graphics.newFont, SOURCES[family][bold and "bold" or "regular"], size)
    cached = ok and font or love.graphics.newFont(size)
    font_cache[key] = cached
  end
  return cached
end

function theme.ui(size)
  return font_for("ui", false, size)
end

function theme.ui_bold(size)
  return font_for("ui", true, size)
end

function theme.display(size)
  return font_for("display", false, size)
end

function theme.display_bold(size)
  return font_for("display", true, size)
end

-- greedy word wrap. font:getWrap returns an inconsistent shape in this love
-- build, and card text is short, so measuring words directly stays portable.
-- results cache per text+width+size because card faces redraw every frame.
local wrap_cache = {}

function theme.wrap_text(text, font, max_width)
  -- font:getSize is missing in this love build, and font_for caches exactly
  -- one object per family+weight+size, so the object identity is the size key
  local key = tostring(font) .. "|" .. max_width .. "|" .. text
  local lines = wrap_cache[key]
  if lines then
    return lines
  end
  lines = {}
  local current = ""
  for word in text:gmatch("%S+") do
    local candidate = current == "" and word or (current .. " " .. word)
    if font:getWidth(candidate) <= max_width then
      current = candidate
    else
      if current ~= "" then
        lines[#lines + 1] = current
      end
      current = word
    end
  end
  if current ~= "" then
    lines[#lines + 1] = current
  end
  wrap_cache[key] = lines
  return lines
end

return theme