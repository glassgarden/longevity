# longevity

A one-band parametric EQ with tilt for norns, built around a 2nd-order (−12 dB/octave) state-variable filter. Notch or boost one frequency, and tilt the whole response from a low pass to a high pass with every shelf in between. It goes from careful tone shaping to wah. Its Q goes well past 3 o'clock into self-oscillation. There it is a VCO that you can play from crow or a MIDI keyboard. It is true stereo.

![longevity screen](longevity.png)

It's an homage to the Fairfield Circuitry _Long Life_ pedal, rebuilt in SuperCollider from its published description and response curves. It isn't a circuit model, and it has no affiliation with Fairfield.

```txt
                                        ┌─ LP ── TILT ──┐
in ─ input stage ─ SVF core (FREQ, Q) ──┼─ BP ── GAIN ──┼─ zener soft clip ─ VOL ─ out
        ^ EXP, CV F (v/oct), CV Q       └─ HP ── TILT ──┘
```

## Install

In [maiden](https://monome.org/docs/norns/maiden/), type this in the REPL:

```text
;install https://github.com/glassgarden/longevity
```

Or copy this folder to `dust/code/longevity/` yourself. Then:

1. Run **SYSTEM > RESTART** once, so SuperCollider compiles `lib/Engine_Longevity.sc`.
2. Select `longevity` from the script list.

To update later, run `git pull` in `~/dust/code/longevity` over SSH, then **SYSTEM > RESTART** if a `.sc` file changed.

longevity mutes the system **monitor** level while it runs, because the engine supplies the dry signal itself (for bypass). Your previous monitor level comes back when you leave the script.

## Controls

|         |                                                       |
| ------- | ----------------------------------------------------- |
| E1      | FREQ, the big knob, in fine steps (spin it for speed) |
| E2 / E3 | the two lit knobs                                     |
| K2      | next page: Q·GAIN / TILT·VOL / EXP·RANGE              |
| K3      | footswitch: bypass                                    |

On the third page, E2 is the expression pedal: rock it for wah.

## The screen

- **The curve:** the EQ's frequency response, drawn like the pedal's spec sheet. It covers 20 Hz–20 kHz across, with markers under 100 Hz, 1 kHz and 10 kHz. The left side is marked at 6 dB a division. The dotted line is 0 dB. The pointer under the baseline is the core's frequency. It follows the expression pedal and any modulation, so a wah sweeps the curve live.
- **The pines:** they stand on the curve, so they rise and sink with your EQ, and they sway when you play. (The pedal's manual quotes Ikkyu: _long life / the wild pines want it too_.)
- **The moon:** it rises beside the peak when the core sings. The harder the core sings, the fuller the moon. The top right then shows the note, with cents, so you can tune the core as a VCO. Otherwise the top right shows the frequency.
- **The strip:** FREQ (big), Q, GAIN, TILT and VOL come first. Then come the expression pedal (seen from the side), the modulation source (_lfo_, _env_, _cv_ or _midi_), and the LED.

## Params

**LONGEVITY**: these mirror the panel.

- **freq:** the core's frequency, 8 Hz to 6 kHz. 2 kHz is at about 2 o'clock, where the pedal starts to hiss. The expression pedal, the modulation and the CV inputs add to it, in octaves.
- **q:** resonance, from Q 0.5 to Q 2.5 at noon and towards infinity at 3 o'clock. Below noon the EQ is gentle and broad. Past noon it's aggressive. Past 3 o'clock it self-oscillates: the screen says _sings_, and the core rings on its own at FREQ. A loud input pushes the singing aside. **Careful: strong oscillations will occur.**
- **gain:** the band pass level. Fully counter-clockwise is a notch at FREQ. Noon is flat when Q is at noon. Clockwise boosts, up to +18 dB at Q noon and much more at high Q. Q and GAIN work together: the screen shows the resulting level at FREQ. The singing can be heard at every GAIN setting except fully counter-clockwise, where the core sings straight into its own notch.
- **tilt:** tilts the response around FREQ. Fully counter-clockwise is a low pass (12 dB/octave), fully clockwise a high pass, and noon is flat. In between are shelves, with a dip that moves off FREQ as you tilt.
- **vol:** output level. Unity is at about 2 o'clock (0.7), with +6 dB at the top.

**EXP & CV**: the pedal's EXP, F and Q jacks.

- **expression:** an expression pedal on FREQ. Map it to a MIDI controller with PMAP, or ride it with E2 on the third page.
- **exp range:** how far the expression moves FREQ at full travel, ±8 octaves (default +4).
- **freq mod:** the source that moves FREQ.
  - _off_
  - _lfo_: a sine.
  - _envelope_: your playing level, for auto-wah.
  - _crow in 1 (v/oct)_
  - _midi note (v/oct)_

  The last two track at 1 V/octave: 1 V up is an octave up. MIDI note 60 is 0 V, so set FREQ to tune it. Notes hold until the next one, like a sample and hold.
- **mod depth:** how far the lfo or envelope moves FREQ, ±8 octaves.
- **lfo rate**
- **midi device** / **midi channel:** where the notes come from.
- **q cv:** _off_ or _crow in 2_. Each volt adds a tenth of the Q knob, so ±5 V spans half of it.

**INSIDE**: the trims you'd find in the box, plus norns extras.

- **input stage:** pad −6 dB, normal, boost +6 dB or hot +12 dB, into a gentle saturation. It's clean at playing levels. Push it, with a high Q and GAIN, to find the grit.
- **hiss:** the pedal's own noise, with the odd click, which rises once FREQ passes 2 kHz.
- **field:** _mono_ sums L+R and gives the same result on both outputs. _Stereo_ (the default) runs a core for each side with identical settings: true stereo. _Mono > stereo_ sums L+R into both cores, which only differ with **spread**.
- **spread:** detunes the two cores by up to 12 semitones (left down, right up), for a wider EQ or two singing notes.
- **dry monitor:** _muted_ (default) or _system level_. The norns input monitor sends dry input straight to the outputs, beside the engine. With the monitor up, you would hear the dry signal under the EQ. longevity mutes it while running and restores your setting on exit.
- **bypass:** true bypass, as on the pedal: the input passes untouched and any singing stops.

**FX SENDS**: these appear only when the [fx mod](https://splines.cc/guides/fx/) is installed and enabled.

- **send a** / **send b:** how much of longevity's output goes to the fx mod's _send a_ and _send b_ effects (post-volume).

longevity saves your settings when you leave the script (or put norns to sleep). It restores them the next time you load the script. Bypass always starts off. It keeps only the script's own settings: norns' reverb, compressor and mix stay as you left them. This session file is separate from your presets: save and load PSETs from PARAMS as usual. Every param can be MIDI-mapped with PMAP.

## As an effect in other scripts

longevity is also an effect for the [fx mod](https://splines.cc/guides/fx/). You can put the EQ on any script that uses a SuperCollider engine (or nb voices).

1. Install the fx mod in `dust/code/fx`: sixolet's original, the sonocircuit fork, or vehka's rack (`v2` branch). On the rack, longevity is a native unit: place it from the rack page or with its **slot**, like any other effect.
2. In **SYSTEM > MODS**, enable **fx** and **longevity**, then **SYSTEM > RESTART**.
3. Load any script. In PARAMS, open the **fx longevity** group and set **slot**:
   - **insert**: processes the script's whole output. **dry/wet** appears.
   - **send a** / **send b**: processes only what the script sends to that bus. The return is added to the dry sound.

For quick access, open **SYSTEM > MODS > LONGEVITY** (K3 on the mod's name) while a script runs. **E2** picks a control (SLOT, FREQ, Q, GAIN, TILT, VOL, MIX, EXP), **E3** changes it, and **K2** goes back. The page shows the same screen as the script: the curve, the pines, the moon and the knobs. It's live while the effect runs, so you can watch a wah sweep or tune the singing core. It edits the same params as the PARAMS group, so PSETs and MIDI mapping still work.

The effect has everything but bypass and the CV inputs. crow and MIDI belong to the host script, so **freq mod** offers _off_, _lfo_ and _envelope_ only. The effect's settings are saved in the host script's PSETs, but they aren't restored when a script starts. Each script load starts with the defaults and the slot at _none_.

Without the fx mod, nothing changes: the longevity script works as before and the mod stays off.

## Credits

The design follows Fairfield Circuitry's published description and response curves for the _Long Life_ (EQ0001). This script is an independent reimplementation.
