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

-- 26 cards, weighted toward cheap routing so early turns stay playable
local DECK_RECIPE = {
  mirror_slash = 4,
  mirror_back = 4,
  bulwark = 3,
  lens_ruby = 3,
  lens_sapphire = 2,
  lens_emerald = 2,
  amplifier = 3,
  prism = 3,
  sunstone = 2,
}

function cards.new_deck(rng)
  rng = rng or math.random
  local deck = {}
  for kind, count in pairs(DECK_RECIPE) do
    for _ = 1, count do
      deck[#deck + 1] = kind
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
  for _, count in pairs(DECK_RECIPE) do
    total = total + count
  end
  return total
end

return cards