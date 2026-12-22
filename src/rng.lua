-- deterministic prng shared by decks, ai and tests
--
-- park-miller Lehmer generator (multiplier 48271, modulus 2^31-1). pure
-- arithmetic only: stays inside double precision on both lua 5.4 and
-- luajit, which has no 5.4 bitwise operators.

local rng = {}

local MODULUS = 2147483647
local MULTIPLIER = 48271

function rng.new(seed)
  local state = math.floor((seed or 1)) % MODULUS
  if state <= 0 then
    state = state + MODULUS - 1
  end

  local function next_float()
    state = (state * MULTIPLIER) % MODULUS
    return (state - 1) / (MODULUS - 1)
  end

  -- mimics math.random: rng() -> [0,1), rng(n) -> [1,n], rng(lo, hi) -> [lo,hi]
  return function(lo, hi)
    if lo == nil then
      return next_float()
    elseif hi == nil then
      return math.floor(next_float() * lo) + 1
    end
    return lo + math.floor(next_float() * (hi - lo + 1))
  end
end

return rng