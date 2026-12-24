-- card kinds and deck composition for prismward

local cards = {}

-- hardness is the intensity a beam must exceed to shatter the gem
cards.KINDS = {
  mirror_slash = {
    name = "Slash Mirror",
    cost = 1,
    hardness = 1,
    text = "Bends light 90 degrees.",
  },
  mirror_back = {
    name = "Cleft Mirror",
    cost = 1,
    hardness = 1,
    text = "Bends light the other way.",
  },
  prism = {
    name = "Prism",
    cost = 3,
    hardness = 2,
    text = "Splits a beam into two.",
  },
  amplifier = {
    name = "Amplifier",
    cost = 2,
    hardness = 2,
    text = "Gives a beam +1 intensity.",
  },
  bulwark = {
    name = "Bulwark",
    cost = 1,
    hardness = 3,
    text = "Stops any beam it touches.",
  },
  lens_ruby = {
    name = "Ruby Lens",
    cost = 2,
    hardness = 1,
    text = "Red beam: +1 clash, +2 damage.",
  },
  lens_sapphire = {
    name = "Sapphire Lens",
    cost = 2,
    hardness = 1,
    text = "Blue beam passes through gems.",
  },
  lens_emerald = {
    name = "Emerald Lens",
    cost = 2,
    hardness = 1,
    text = "Green beam heals friendly crystals.",
  },
  sunstone = {
    name = "Sunstone",
    cost = 4,
    hardness = 2,
    text = "Fires its own intensity-2 beam.",
  },
}

-- 26 cards, weighted toward cheap routing so early turns stay playable.
-- listed as an array because pairs() order over string keys varies between
-- runs, and a seeded game must rebuild the same deck every time
local DECK_RECIPE = {
  { kind = "mirror_slash", count = 4 },
  { kind = "mirror_back", count = 4 },
  { kind = "bulwark", count = 3 },
  { kind = "lens_ruby", count = 3 },
  { kind = "lens_sapphire", count = 2 },
  { kind = "lens_emerald", count = 2 },
  { kind = "amplifier", count = 3 },
  { kind = "prism", count = 3 },
  { kind = "sunstone", count = 2 },
}

function cards.new_deck(rng)
  rng = rng or math.random
  local deck = {}
  for _, entry in ipairs(DECK_RECIPE) do
    for _ = 1, entry.count do
      deck[#deck + 1] = entry.kind
    end
  end
  for i = #deck, 2, -1 do
    local j = rng(1, i)
    deck[i], deck[j] = deck[j], deck[i]
  end
  return deck
end

function cards.deck_size()
  local total = 0
  for _, entry in ipairs(DECK_RECIPE) do
    total = total + entry.count
  end
  return total
end

return cards