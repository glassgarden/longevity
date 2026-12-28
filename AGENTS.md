# AGENTS.md: longevity

A norns script with a custom SuperCollider engine: a **one-band parametric EQ with tilt** around a
2nd-order state-variable core, after the Fairfield Circuitry _Long Life_ pedal (EQ0001). True
stereo, it self-oscillates past 3 o'clock (playable as a VCO from crow or MIDI at 1 V/oct), and it
has an animated response-curve screen. The same folder is also an fx mod effect (insert / send a /
send b), live on the SYSTEM > MODS page.

The name is deliberately not "Long Life": it's an homage, not the product. Keep Fairfield's name
only in the README credit. Siblings with the same structure and conventions: `../shallows`,
`../wilco` (the closest: shared UI module, live MODS page, engine units = param units) and
`../householder`. When in doubt, do what wilco does.

## Status (2026-12-17)

- v1.0.0. Runs on the user's device: a norns shield (stable firmware) with vehka/fx (the rack,
  branch `rack-param-layout`). The fx mod was checked live in the rack's insert (the unit runs,
  params reach it, telemetry flows). Audio inputs reach the rack only with its `fx_input_level`
  raised (default 0): that isn't a longevity bug.
- Verified offline (`test/run_tests.sh`, all green): the engine compiles; the measured NRT responses
  match the knob laws within 0.1 dB (0.5 dB at the sharpest peak) at the spec sheet's six example
  settings and more; self-oscillation starts from silence, holds a steady level and tracks
  1 V/oct exactly; the Lua harness, both fx mod harnesses (v1 fork/original, rack) and the screen
  previews pass.
- **Unmeasured:** CPU on the Pi. Desktop NRT puts it at about 40 % of householder's cost.
  Also unheard: whether the hiss, input stage and the singing's loudness feel right by ear.
- `longevity.png` is the user's device screenshot (singing): don't overwrite it with a render.
- Git repo on `main` (no remote yet); commit only when asked.

## Files

```
longevity.lua             entry: UI, enc/key, polls, animation clock, cleanup
lib/longevity_engine.lua  params (specs, formatters, actions → engine), the knob laws (Lua copy) and
                          response_db (for the screen), crow/MIDI CV, monitor helpers
lib/longevity_ui.lua      the curve, pines, moon, status and knob strip: shared by the script and the MODS page
lib/Engine_Longevity.sc   Engine_Longevity : CroneEngine; the knob laws; *core (one side), *eq (the pedal,
                          shared); SynthDef \longevity_eq; commands + polls
lib/FxLongevity.sc        the fx mod effect (\fxLongevity v1 plugin, duck-typed; native \longevity rack unit; telemetry relay)
lib/mod.lua               the fx mod effect's Lua side: the "fx longevity" group (DECL table shared by v1 and rack)
lib/mod_menu.lua          SYSTEM > MODS > LONGEVITY page (the script's screen, live from telemetry)
test/run_tests.sh         offline suite (see Testing)
```

Install on the device: copy the folder to `dust/code/longevity/`. **SYSTEM > RESTART** only when a
`.sc` changes.

## Source of truth for the design

The spec sheet: <https://cdn.shopify.com/s/files/1/0234/8231/files/EQ-specifications.pdf>
(`pdftotext -layout` for the text; page 2's "possible responses" are drawings: render with
`pdftoppm -r 300` and crop the right half to read them). No schematic. The PCB photo the user
supplied shows a 16-pin DIP (likely an LM13700 dual OTA: an OTA SVF), an expo converter with a
tempco resistor, a "v/octave tracking" trimmer, and zener/signal diodes. The spec's numbers:
FREQ 8 Hz–6 kHz without CV, hiss "past 2 kHz (~2 o'clock)"; Q softer before noon, aggressive past
it, self-oscillates past 3 o'clock; TILT LP at one end, HP at the other, flat at noon; VOL unity at
about 2 o'clock "for a flat response"; CV F with V/oct, CV Q; EXP on FREQ.

**The response curves** (6 dB/div, 20 Hz–20 kHz; all six drawn at FREQ ≈ 1 kHz) fix the model:
one SVF, output = a(TILT)·LP + b(TILT)·HP + w(GAIN)·BP_raw.

| Drawing (Q / GAIN / TILT)                  | What it shows                                                     | Here                                   |
| ------------------------------------------ | ----------------------------------------------------------------- | -------------------------------------- |
| 1: min / min / min                         | gentle 2nd-order low pass                                         | GAIN CCW = BP weight 0; TILT CCW = LP only; Q min 0.5 |
| 2: noon / min / 3 o'clock                  | lows ~15 dB down, a deep notch at ~460 Hz, a bump at 1 kHz, flat highs | a·LP + b·HP has its zero at fc·√(a/b); TILT law (2k)² gives a = 0.16 at 0.8: −16 dB |
| 3: noon / min / min                        | low pass with a mild peak, 12 dB/oct                              | Q noon = 2.5                           |
| 4: min / min / noon                        | a notch at FREQ                                                    | LP + HP                                |
| 5: ~2:30 / noon / min                      | ~+27 dB peak, then only **~6 dB/oct**                             | LP + w·BP_raw with w fixed (0.4): the BP term dominates above FREQ. A Q-normalised BP (w = d) gave 12 dB/oct and was rejected |
| 6: ~1 / 9 / 11 o'clock                     | a small peak at FREQ, a dip just above, highs a little lower      | matches                                |

Because w doesn't follow Q (a plain resistor mixer), **flat needs w = d**: GAIN noon (w = 0.4) is
flat only at Q noon (d = 0.4, exact by the Q law's exponent). Below noon GAIN noon is a broad dip,
above a peak; Q sets how strong the EQ is ("softer" / "aggressive"), and self-oscillation is heard
at any GAIN but fully CCW (there LP + HP notches exactly at the singing frequency: silent).

| Pedal                                   | Here                                                                                                     |
| --------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| FREQ 8 Hz–6 kHz, 2 kHz at ~2 o'clock    | `8 · 750^√k`: 2.03 kHz at 0.7. (A plain exponential would put 2 kHz at 3:20)                             |
| Q                                       | damping d = 2·(1 − k/0.8)^p, p = log 0.2 / log 0.375 (so d(0.5) = 0.4 exactly); past 0.8, d = −g·(k − 0.8)/0.2, g = min(0.15, 800/ω) |
| GAIN                                    | w = 0.4·(2k)² below noon, 0.4·(+36 dB per knob) above (+18 dB at Q noon)                                 |
| TILT                                    | a = min(1, 2(1−k))², b = min(1, 2k)²                                                                     |
| VOL, unity at 2 o'clock                 | (k/0.7)²: +6 dB at 1                                                                                     |
| self-oscillation, amplitude-limited     | energy loop: d_eff = d + 4g·e², e = √(LP² + BP_raw²) of the previous block (LocalIn.kr). Settles at e = ½√x (x = how far past 3 o'clock); a loud input raises e and compresses resonances / pushes the singing aside |
| "soft clip zener"                       | `(y·0.8).softclip·1.25` after the mix (linear to 0.625, ceiling 1.25), then VOL                          |
| OTA input                               | input stage pad / normal / boost / hot into `tanh(x·g·0.5)·2`                                            |
| hiss and clicks past 2 kHz              | pink noise + sparse Dust into the core, scaled by log2(f/2 kHz)/2 and `noise`; plus a −100 dB white floor always (a linear core at exact zero never starts singing) |
| EXP on FREQ                             | `exp` param × `exp_range` octaves (PMAP-able; E2 on page 3)                                              |
| CV F (v/oct), CV Q                      | `cv_f` volts (1 V/oct) from crow in 1 or MIDI notes (60 = 0 V, notes hold); `cv_q` from crow in 2, 1 V = 0.1 knob |
| (extra)                                 | `mod_src` lfo / envelope (auto-wah) with `mod_depth` octaves; `field` mono / stereo / mono > stereo; `spread` (semitones, L down R up); `bypass` (true bypass, routed like the field); fx sends |

### The core (`*core`)

SuperCollider can't close a one-sample nonlinear loop, so each side is three `SOS` biquads sharing
one pair of poles (RBJ/bilinear SVF coefficients computed at control rate; SOS interpolates them
over the block): the output (the mixed numerator), LP and BP_raw (for the energy). Coefficients
are float32 on the way in, which costs pole precision at very low frequencies (singing at 40 Hz
measured exact; below that unchecked).
The regulation loop is block-delayed, so the knob law limits the growth rate (g·ω/2 ≤ 400/s);
don't make negative damping larger without re-checking `sings*` steadiness.

**Engine units = param units** (as wilco): knobs 0..1, options 1-based, octaves, semitones, volts.
The script, the v1 fx mod and the rack all send values unconverted; the rack's param IDs are its
default `fx_longevity_<id>` with `id` = the engine control.

**Control names:** never `x_name` with a one-letter prefix. SynthDesc strips it when building its
msgFunc (`f_cv` and `q_cv` both became `cv`: "argument already declared"). Hence `mod_src`,
`cv_f`, `cv_q`.

Polls (Lua polls them at 30 Hz): `longevity_freq` (left core Hz, with modulation), `longevity_osc`
(left energy e), `longevity_level` (left output level). Telemetry for the MODS page: both effect
defs carry `FxLongevity.tele` → `/longevity_tele` [freq, osc, level] → relayed to matron as
`/fx_longevity/tele` (wilco's mechanism: `menu.telemetry`, chained `osc.event`, still view after
0.5 s without readings).

## fx mod effect

As wilco (read `../wilco/AGENTS.md` and `../shallows/AGENTS.md` "fx mod effect" for the reasons): no
FxBase subclass, `\FxSetup.asClass`/`\FxUnit.asClass` only, v1 fork-vs-original slot handling,
`script_post_init` hook `fx longevity post init`, rack via `Fx.register` (native `\longevity`, tail
0.3). One LocalIn per SynthDef: call `*eq` once per def. The group has 16 params (slot, slot dry/wet,
14 controls); `mod_src` offers off/lfo/envelope only (the host owns crow and MIDI; `cv_f`/`cv_q` stay
0). MODS page: E2 SLOT, FREQ, Q, GAIN, TILT, VOL, MIX, EXP; E3 changes; K2 back; K3 nothing.

## Params (stable IDs: keep them for PSET/PMAP compatibility)

Panel: `longevity_freq`, `_q`, `_gain`, `_tilt`, `_vol`. EXP & CV: `_exp`, `_exp_range`, `_mod_src`,
`_mod_depth`, `_mod_rate`, `_midi_device`, `_midi_channel`, `_q_cv`. INSIDE: `_input`, `_noise`,
`_field`, `_spread`, `_monitor`, `_bypass`. FX SENDS (only with the fx mod loaded): `_send_a`, `_send_b`.
Separators: `longevity_panel`, `_jacks`, `_inside`, `_fx`. Option orders are PSET-stable (append only):
mod_src off/lfo/envelope/crow/midi, input pad/normal/boost/hot, field mono/stereo/mono > stereo,
q_cv off/crow in 2. Startup policy as the siblings: `session.pset` in `norns.state.data`, written in
`cleanup()` after a complete init, read silently in `init()`, bypass forced off, one `params:bang()`.
`lib/session.lua` saves and restores only the script's own params (those `add_params` adds), never the system's in the
same paramset, which `params:write` would include (reverb, compressor, softcut inputs). The same file is in harold,
householder, longevity, shallows, wilco, pollen and terrarium.
The GAIN formatter shows the level at FREQ (it reads Q and TILT: `fmt.gain(prefix)`).

## UI

- E1 = FREQ (quantum 0.001). E2/E3 = the lit pair; K2 pages Q·GAIN / TILT·VOL / EXP·RANGE; K3 = bypass.
  Values show for 2.5 s over a black box at the top left; FREQ joins them while E1 turns.
  Never more than two rows (FREQ + the last turned of the pair): a third would cover a flat curve.
- `lib/longevity_ui.lua` draws, for both the script (graph top 8) and the MODS page (top 10): the
  response from `L.response(v)` (once per frame; bilinear: the analogue prototype at the prewarped frequency, so it's
  exact) at the live frequency (poll / telemetry, or `settle` from the knobs); 0 dB 21 px under the
  top (`ZERO`: a flat curve's pines clear two rows of values), 1.5 dB/px; baseline with 100/1k/10k ticks, 0 dB dotted, 6 dB ticks at x 0; a faint hatched
  hillside under the curve; nine pines at fixed frequencies standing on the curve, swaying with the
  output level; FREQ pointer under the baseline; a moon beside the peak while the energy (smoothed)
  is over 0.03, with a pulsing ring; status top right: note + cents while singing (a tuner), else Hz.
  Strip: FREQ (big) / Q / GAIN / TILT / VOL at x 8/25/39/53/67, the expression treadle (heel left, toe
  comes down as it's pressed), the modulation tag, LED at 124. MODS adds a small MIX knob at 81.
- Rendering: `clock.run` at 30 fps → `tick()` + global `redraw()`.
- User-rejected designs: none yet.

## Lessons (don't regress)

1. From the siblings: mute the input monitor from the `_monitor` action, restore it in `cleanup()`;
   start the pen on a circle (`UI.circle`); never ship a `.sc` stub (the test stub is `.sc.stub`);
   never name an optional class in a `.sc`; no engine commands from `cleanup()` (`release_cv` only
   touches crow and MIDI); `controlspec` quantum is a fraction of the range.
2. The zener is the last stage before VOL: a LeakDC after it overshot its ceiling (1.33 > 1.25).
3. sclang's getopt eats negative values on its command line: run renders with `POSIXLY_CORRECT=1`.
4. `include` gives the harness its own copy of a module: assert on engine calls, not module state.

## Testing

```bash
FX_RACK=../fx-vehka-v2 test/run_tests.sh [path/to/norns-checkout] ["tag ..."]   # defaults: ../norns, "v2.9.4 origin/main"
```

The Lua stages (core export, script harness, fx v1 and rack harnesses) run once per core: stable v2.9.4 and master (`origin/main`, 3.x) by default, each with a fresh data folder; the previews and SuperCollider stages use the first. A ref missing from the checkout is skipped (`git fetch` in ../norns). The owner's norns follows master (2026-12-21).

1. `luac -p`; `harness.lua` against the real paramset: bangs and raw engine values, the knob laws
   (spec numbers, flat at noon, notch/boost/LP/HP), E1 fine step and sweeps, pages, formatters, crow F/Q
   streams and release, MIDI notes as v/oct (channel filter, hold), 600 clock frames, session round
   trip with bypass forced off, monitor mute/restore.
2. `mod_harness.lua` (`../fx`, sixolet-style, with remote `upstream`) and `mod_rack_harness.lua`
   (`FX_RACK`): group counts, raw values on the wire, the MODS page (still and live, osc.event chain).
3. `frame.lua` + `raster.py` → `start default spec1 spec2 spec4 spec5 spec6 sings wah turning exp bypass`
   and the `menu_*` previews.
4. NRT renders (`render.scd`: noise / quiet / pluck / left / loud sources, `key@t` scheduled sets;
   third channel = the left input), checked by `check_renders.py`: measured |H| (cross-spectrum)
   against the knob laws (a third copy, in Python) at the spec's settings; flat at noon; the spec's
   numbers; GAIN CW +18 dB; pad −6 dB; singing from silence at FREQ, steady; v/oct doubles; the notch
   swallows the singing; the zener ceiling under a loud input; mono/stereo/mono > stereo routing;
   true bypass equals the input; hiss only past 2 kHz.
5. `fx.scd` against both v1 frameworks and `fx_rack.scd` (native unit, telemetry SendReply, flat
   render, VOL 0.7 → 0.4955 halves the RMS).

Environment: local Lua is 5.5 (harnesses shim `math.pow`); Python deps through `uv run --with`;
`../norns` is on a 3.x branch, the suite reads v2.9.4 and `origin/main` with `git archive`. Target stable 260102 /
v2.9.4 and master (3.x), which the owner's norns follows. The noseda skill (`.claude/skills/noseda`) holds the norns conventions.
