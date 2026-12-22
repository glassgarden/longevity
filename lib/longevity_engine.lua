-- params for Engine_Longevity
-- actions drive the engine; the host script decides when to bang / load PSETs.
-- Every engine control takes the param's own value (knobs 0..1, options 1-based, octaves,
-- semitones), so the same values work for the script, the v1 fx mod and the fx rack.
-- The knob laws below mirror Engine_Longevity's (*freqHz, *gainW, *tiltA/B, *volAmp, *damping):
-- keep the two in step. The screen draws the response from them.

local Longevity = {}

Longevity.specs = {
  freq      = controlspec.new(0, 1, 'lin', 0, 0.532, '', 0.001), -- 1000 detents: the big knob
  q         = controlspec.new(0, 1, 'lin', 0, 0.5, '', 0.005),
  gain      = controlspec.new(0, 1, 'lin', 0, 0.65, '', 0.005),
  tilt      = controlspec.new(0, 1, 'lin', 0, 0.5, '', 0.005),
  vol       = controlspec.new(0, 1, 'lin', 0, 0.7, '', 0.005),
  exp       = controlspec.new(0, 1, 'lin', 0, 0, '', 0.01),
  exp_range = controlspec.new(-8, 8, 'lin', 0, 4, 'oct', 0.25 / 16),
  mod_depth = controlspec.new(-8, 8, 'lin', 0, 2, 'oct', 0.25 / 16),
  mod_rate  = controlspec.new(0.02, 20, 'exp', 0, 0.5, 'Hz'),
  noise     = controlspec.new(0, 1, 'lin', 0, 0.25, ''),
  spread    = controlspec.new(0, 12, 'lin', 0, 0, 'st', 0.1 / 12),
  send      = controlspec.new(0, 1, 'lin', 0, 0, ''),
}

-- the five front-panel knobs, in panel order (FREQ is the big one)
Longevity.panel = {
  { key = 'freq', label = 'FREQ' },
  { key = 'q',    label = 'Q' },
  { key = 'gain', label = 'GAIN' },
  { key = 'tilt', label = 'TILT' },
  { key = 'vol',  label = 'VOL' },
}

-- option order is PSET-stable: append new choices, never reorder.
-- The fx mod effect offers the first three sources only (the host script owns crow and MIDI).
Longevity.mod_options = { 'off', 'lfo', 'envelope', 'crow in 1 (v/oct)', 'midi note (v/oct)' }
Longevity.mod_tags = { nil, 'lfo', 'env', 'cv', 'midi' }
Longevity.input_options = { 'pad -6dB', 'normal', 'boost +6dB', 'hot +12dB' }
Longevity.field_options = { 'mono', 'stereo', 'mono > stereo' }
Longevity.q_cv_options = { 'off', 'crow in 2' }

-------------------------------------------------------------------------------
-- the knob laws (as Engine_Longevity)

Longevity.SR = 48000

-- FREQ: 8 Hz .. 6 kHz, 2 kHz at 2 o'clock (0.7)
function Longevity.freq_hz(k) return 8 * 750 ^ math.sqrt(util.clamp(k, 0, 1)) end

-- GAIN: the raw band pass weight; 0.4 at noon cancels Q noon's damping (flat)
function Longevity.gain_w(k)
  k = util.clamp(k, 0, 1)
  if k < 0.5 then return 0.4 * (2 * k) ^ 2 end
  return 0.4 * 10 ^ ((k - 0.5) * 36 / 20)
end

-- TILT: the low and high pass weights, both 1 at noon
function Longevity.tilt_ab(k)
  k = util.clamp(k, 0, 1)
  return math.min(1, 2 * (1 - k)) ^ 2, math.min(1, 2 * k) ^ 2
end

function Longevity.vol_amp(k) return (util.clamp(k, 0, 1) / 0.7) ^ 2 end

-- Q: damping (1/Q). 2 at 0, 0.4 at noon, 0 at 0.8 (3 o'clock), negative past it (it sings)
function Longevity.damping(k, hz)
  k = util.clamp(k, 0, 1)
  local g = math.min(800 / (2 * math.pi * (hz or 1000)), 0.15)
  -- the exponent puts noon at exactly 0.4 (Q 2.5), the GAIN noon weight: flat
  return 2 * math.max(0, 1 - k / 0.8) ^ (math.log(0.2) / math.log(0.375)) - g * math.max(0, (k - 0.8) / 0.2)
end

Longevity.SINGS = 0.8 -- the Q knob where self-oscillation starts

-- the response in dB, for a core at fc: the bilinear transform maps the analogue prototype
-- exactly, at the prewarped frequency. v = { fc, q, gain, tilt, vol }, knob values (q may carry
-- CV). Returns a function of f in Hz: the knob laws are worked out once, for a whole curve
function Longevity.response(v)
  local nyq = Longevity.SR / 2
  local tfc = math.tan(math.pi * math.min(v.fc, nyq * 0.45) / Longevity.SR)
  local a, b = Longevity.tilt_ab(v.tilt)
  local w = Longevity.gain_w(v.gain)
  local d = math.max(Longevity.damping(v.q, v.fc), 0.004) -- singing: the peak is off the scale anyway
  local vol_db = 20 * math.log(math.max(Longevity.vol_amp(v.vol), 1e-6), 10)
  return function(f)
    local om = math.tan(math.pi * math.min(f, nyq * 0.999) / Longevity.SR) / tfc
    local o2 = om * om
    local nr, ni = a - b * o2, w * om
    local dr, di = 1 - o2, d * om
    local h2 = (nr * nr + ni * ni) / math.max(dr * dr + di * di, 1e-12)
    return 10 * math.log(math.max(h2, 1e-12), 10) + vol_db
  end
end

function Longevity.response_db(f, v) return Longevity.response(v)(f) end

-------------------------------------------------------------------------------
-- formatters

local NOTES = { 'C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B' }
-- a frequency as a note and cents: 'A4 +3'
function Longevity.note(hz)
  if not (hz and hz > 0) then return '--' end
  local m = 69 + 12 * math.log(hz / 440, 2)
  local n = math.floor(m + 0.5)
  local cents = math.floor((m - n) * 100 + 0.5)
  return string.format('%s%d %+d', NOTES[n % 12 + 1], n // 12 - 1, cents)
end

local function fmt_hz(hz)
  if hz >= 1000 then return string.format('%.2f kHz', hz / 1000) end
  if hz >= 100 then return string.format('%d Hz', math.floor(hz + 0.5)) end
  return string.format('%.1f Hz', hz)
end
Longevity.fmt_hz = fmt_hz

local function pct(p) return string.format('%d%%', math.floor(p:get() * 100 + 0.5)) end
local function oct(p) return string.format('%+.2f oct', p:get()) end

-- the level at FREQ, from GAIN with this Q and TILT: sqrt(w^2 + (a - b)^2) / d
local function gain_at(prefix)
  return function(p)
    local k = p:get()
    local q = params.lookup[prefix .. 'q'] and params:get(prefix .. 'q') or 0.5
    local t = params.lookup[prefix .. 'tilt'] and params:get(prefix .. 'tilt') or 0.5
    local d = Longevity.damping(q)
    if d <= 0.002 then return k <= 0.005 and t == 0.5 and 'notch' or 'sings' end
    local a, b = Longevity.tilt_ab(t)
    local w = Longevity.gain_w(k)
    local h = math.sqrt(w * w + (a - b) ^ 2) / d
    if h < 0.001 then return 'notch' end
    return string.format('%+.1f dB', 20 * math.log(h, 10))
  end
end

Longevity.fmt = {
  pct = pct,
  oct = oct,
  freq = function(p) return fmt_hz(Longevity.freq_hz(p:get())) end,
  q = function(p)
    local k = p:get()
    if k >= Longevity.SINGS then
      return string.format('sings %d%%', math.floor((k - Longevity.SINGS) / (1 - Longevity.SINGS) * 100 + 0.5))
    end
    local d = Longevity.damping(k)
    if d < 0.001 then return 'Q 1000+' end
    local q = 1 / d
    return q < 10 and string.format('Q %.1f', q) or string.format('Q %d', math.floor(q + 0.5))
  end,
  gain = gain_at, -- takes the param id prefix ('longevity_' or 'fx_longevity_')
  tilt = function(p)
    local k = p:get()
    if math.abs(k - 0.5) < 0.003 then return 'flat' end
    if k <= 0.003 then return 'low pass' end
    if k >= 0.997 then return 'high pass' end
    local a, b = Longevity.tilt_ab(k)
    if k < 0.5 then return string.format('highs %.1f dB', 20 * math.log(b, 10)) end
    return string.format('lows %.1f dB', 20 * math.log(a, 10))
  end,
  vol = function(p)
    local amp = Longevity.vol_amp(p:get())
    if amp < 0.001 then return 'off' end
    return string.format('%+.1f dB', 20 * math.log(amp, 10))
  end,
  rate = function(p) return string.format('%.2f Hz', p:get()) end,
  spread = function(p) return string.format('%.1f st', p:get()) end,
}
local fmt = Longevity.fmt

-------------------------------------------------------------------------------
-- system bits

-- put the input monitor back to the user's system MIX setting
function Longevity.restore_monitor()
  local db = params.lookup['monitor_level'] and params:get('monitor_level') or norns.state.mix.monitor
  audio.level_monitor(util.dbamp(db))
end

-- the fx mod is installed in dust/code/fx; mods load at boot, so is_loaded() is true only when
-- it's enabled and norns has restarted since
function Longevity.fx_mod_loaded()
  local ok, mods = pcall(require, 'core/mods')
  return ok and type(mods) == 'table' and mods.is_loaded ~= nil and mods.is_loaded('fx') or false
end

-- the CV inputs, as the pedal's F and Q jacks: crow input 1 (1 V/octave on FREQ) and input 2
-- (1 V = 0.1 of the Q knob), and MIDI notes as F (note 60 = 0 V). The latest volts are kept for
-- the screen.
Longevity.cv = { f = 0, q = 0 }
local crow_on = { false, false }
local function crow_input(i, on, fn)
  if crow == nil or crow.input == nil or crow.input[i] == nil then return end
  if on then
    crow.input[i].stream = fn
    crow.input[i].mode('stream', 0.01)
    crow_on[i] = true
  elseif crow_on[i] then
    crow.input[i].mode('none')
    crow_on[i] = false
  end
end

function Longevity.crow_f(on)
  local was_on = crow_on[1]
  crow_input(1, on, function(v) Longevity.cv.f = v; engine.cv_f(v) end)
  -- let go of the last voltage, or it stays as an offset until the first MIDI note
  if was_on and not on then Longevity.cv.f = 0; engine.cv_f(0) end
end

function Longevity.crow_q(on)
  crow_input(2, on, function(v) Longevity.cv.q = v; engine.cv_q(v) end)
  if not on then Longevity.cv.q = 0; engine.cv_q(0) end
end

local midi_dev
local function midi_event(data)
  local msg = midi.to_msg(data)
  if msg.type ~= 'note_on' or msg.vel == 0 then return end -- notes hold (like a sample and hold)
  local ch = params:get('longevity_midi_channel')
  if ch > 1 and msg.ch ~= ch - 1 then return end
  Longevity.cv.f = (msg.note - 60) / 12
  engine.cv_f(Longevity.cv.f)
end

function Longevity.midi_f(on)
  if midi_dev then midi_dev.event = nil; midi_dev = nil end
  if on and midi ~= nil then
    midi_dev = midi.connect(params:get('longevity_midi_device'))
    midi_dev.event = midi_event
  end
end

-- release crow and MIDI (cleanup)
function Longevity.release_cv()
  crow_input(1, false)
  crow_input(2, false)
  if midi_dev then midi_dev.event = nil; midi_dev = nil end
end

-------------------------------------------------------------------------------
-- params

function Longevity.add_params(on_change)
  local function changed() if on_change then on_change() end end
  local function ctl(id, name, spec, key, formatter)
    params:add_control(id, name, spec, formatter)
    params:set_action(id, function(v) engine[key](v); changed() end)
  end
  local function opt(id, name, options, default, key, extra)
    params:add_option(id, name, options, default)
    params:set_action(id, function(i) if key then engine[key](i) end; if extra then extra(i) end; changed() end)
  end
  local S = Longevity.specs

  params:add_separator('longevity_panel', 'LONGEVITY')
  ctl('longevity_freq', 'freq', S.freq, 'freq', fmt.freq)
  ctl('longevity_q', 'q', S.q, 'q', fmt.q)
  ctl('longevity_gain', 'gain', S.gain, 'gain', fmt.gain('longevity_'))
  ctl('longevity_tilt', 'tilt', S.tilt, 'tilt', fmt.tilt)
  ctl('longevity_vol', 'vol', S.vol, 'vol', fmt.vol)

  params:add_separator('longevity_jacks', 'EXP & CV')
  ctl('longevity_exp', 'expression', S.exp, 'exp', pct)
  ctl('longevity_exp_range', 'exp range', S.exp_range, 'exp_range', oct)
  opt('longevity_mod_src', 'freq mod', Longevity.mod_options, 1, 'mod_src', function(i)
    Longevity.crow_f(i == 4)
    Longevity.midi_f(i == 5)
    if i < 4 then Longevity.cv.f = 0; engine.cv_f(0) end
  end)
  ctl('longevity_mod_depth', 'mod depth', S.mod_depth, 'mod_depth', oct)
  ctl('longevity_mod_rate', 'lfo rate', S.mod_rate, 'mod_rate', fmt.rate)
  local ports = {}
  for i = 1, 16 do
    local v = midi ~= nil and midi.vports ~= nil and midi.vports[i] or nil
    ports[i] = i .. ': ' .. (v and v.name or 'none')
  end
  opt('longevity_midi_device', 'midi device', ports, 1, nil, function()
    if params:get('longevity_mod_src') == 5 then Longevity.midi_f(true) end
  end)
  local chans = { 'all' }
  for i = 1, 16 do chans[i + 1] = tostring(i) end
  opt('longevity_midi_channel', 'midi channel', chans, 1)
  opt('longevity_q_cv', 'q cv', Longevity.q_cv_options, 1, nil, function(i) Longevity.crow_q(i == 2) end)

  params:add_separator('longevity_inside', 'INSIDE')
  opt('longevity_input', 'input stage', Longevity.input_options, 2, 'input')
  ctl('longevity_noise', 'hiss', S.noise, 'noise', pct)
  opt('longevity_field', 'field', Longevity.field_options, 2, 'field')
  ctl('longevity_spread', 'spread', S.spread, 'spread', fmt.spread)
  -- the system input monitor sends dry input straight to the outputs, beside the engine;
  -- muting it here never writes the saved system mix level (see Longevity.restore_monitor)
  params:add_option('longevity_monitor', 'dry monitor', { 'muted', 'system level' }, 1)
  params:set_action('longevity_monitor', function(i)
    if i == 1 then audio.level_monitor(0) else Longevity.restore_monitor() end
    changed()
  end)
  params:add_binary('longevity_bypass', 'bypass', 'toggle', 0)
  params:set_action('longevity_bypass', function(v) engine.bypass(v); changed() end)

  -- sends to the fx mod's "send a" / "send b" effects; inserts need nothing from us
  if Longevity.fx_mod_loaded() then
    params:add_separator('longevity_fx', 'FX SENDS')
    ctl('longevity_send_a', 'send a', S.send, 'send_a', pct)
    ctl('longevity_send_b', 'send b', S.send, 'send_b', pct)
  end
end

return Longevity
