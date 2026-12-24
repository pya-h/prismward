# Prismward

A trading-card duel of light and refraction, for [LÖVE](https://love2d.org) 11.5.

You command the **Dawn Wardens**; the **Umbral Court** is played by a greedy
lookahead AI. There is no dice and no hidden information beyond the AI's hand:
every beam, shatter and clash is a deterministic consequence of the gems on the
board, so a loss is always explainable and a win is always earned.

## Running

Requires [LÖVE](https://love2d.org) (developed and verified on 11.5):

```
love .
```

The rules engine is pure Lua, so its test suite runs without LÖVE:

```
lua test/logic_test.lua
```

A full self-play match with screenshots, used to verify the front end
headlessly under xvfb (exits non-zero on any stall, draw error or
unfinished game):

```
love . --verify [seed]
```

## The game

A 7×5 lattice. Each side keeps three 12 HP crystals on its home edge; destroy
all three enemy crystals to win — if both wards fall in the same resolution,
the duel is a mutual ruin.

On your turn you spend **focus** (max +1 per round, cap 8, refills every turn)
to place gems on empty cells in your deployment row and the contested middle
row. You hold up to 8 cards from a 26-card deck and draw one each turn; decks
never reshuffle.

When you end your turn, *every* living crystal on the board fires a beam and
the resolution plays out tick by tick. Beams of **opposite** owners that meet
on the same cell clash — the stronger survives with the difference in power,
equals annihilate. Gems shatter when a beam's intensity exceeds their
hardness, and each gem transforms a beam that enters it:

| gem | effect on a beam |
|---|---|
| Mirror `/` or `\` | bends 90° |
| Prism | splits into two perpendicular beams of half intensity |
| Amplifier | +1 intensity |
| Bulwark | stops the beam (blocks your own too) |
| Ruby lens | beam turns red: +1 clash power, +2 crystal damage |
| Sapphire lens | beam passes through everything, unchanged |
| Emerald lens | beam turns green: heals your crystal 3 instead of damaging |
| Sunstone | fires its own intensity-2 beam every resolution |

Both sides resolve at the end of *every* turn, so the lattice accumulates into
a machine you rewire under pressure. From round 25 the light wanes: each
resolution also burns 1 HP from every living crystal, so stalling always ends.

## Controls

| input | action |
|---|---|
| left click | select a card, then place it on a highlighted cell |
| right click, `Esc` | cancel selection |
| `E` | end turn |
| `R` | play again (game-over screen) |
| `F12` | save a screenshot |

While a card is selected, hovering a legal cell draws a faint **ghost of the
beam paths** that placement would produce — the preview is the real resolver
run on a board copy, so it is exact.

## Layout

| path | role |
|---|---|
| `conf.lua` | window setup |
| `main.lua` | phase machine, replay pacing, input routing, `--verify` harness |
| `src/theme.lua` | palette, fonts, layout constants |
| `src/ui.lua` | all rendering and hit-test geometry |
| `src/cards.lua` | card definitions, deck factory *(pure)* |
| `src/board.lua` | lattice model, placement legality, snapshots *(pure)* |
| `src/beams.lua` | resolution simulator, ordered event stream *(pure)* |
| `src/game.lua` | match state: turns, focus, draw, win *(pure)* |
| `src/ai.lua` | greedy lookahead opponent *(pure)* |
| `src/rng.lua` | deterministic portable PRNG *(pure)* |
| `assets/fonts/` | bundled Lato + DejaVu Serif, licenses included |
| `test/logic_test.lua` | headless rules tests + AI-vs-AI sim |

Pure modules never touch `love.*`, so the rules are testable headlessly and
the AI plays against the same simulator the game renders.

## Fonts

Lato (UI) and DejaVu Serif (display), bundled under `assets/fonts/` with their
licenses (SIL OFL 1.1 and Bitstream Vera). The game boots on LÖVE's default
font if a bundled file ever goes missing.

## Known gaps

- **No sound yet.** Procedural synth sfx are the next milestone.
- **No title screen or in-game codex.** The game boots straight into a match
  on `adept` difficulty; a `novice` difficulty exists in the AI module but is
  not exposed in the UI yet.
- **Balance is untuned.** Early AI-vs-AI sims (8 games, adept vs adept) ended
  2 dawn / 5 umbral / 1 draw, averaging ~25 rounds — the umbral side currently
  overperforms and a balance pass is planned.
- Impact effects are simple flashes and rings; particles, screen shake and
  richer fx are planned.