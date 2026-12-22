-- longevity.lua against the real norns paramset/controlspec (no norns needed).
-- usage: lua harness.lua <norns core dir> <project dir> [fresh data dir]
local CORE, PROJ = arg[1], arg[2]
math.pow = math.pow or function(a, b) return a ^ b end
math.log10 = math.log10 or function(x) return math.log(x, 10) end
NOW = 100
_norns = { get_time = function() return math.floor(NOW), math.floor((NOW % 1) * 1e6) end }
audio = { level_monitor = function(l) MON = l end }
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'
tab = require 'lib/tabutil'
controlspec = require 'core/controlspec'
_menu = { binarystates = { triggered = {}, on = {} }, rebuild_params = function() end }
-- a fresh data dir per run (arg[3], from run_tests.sh), so no old session file leaks in
local DATA = arg[3] or (os.tmpname() .. '.d/')
os.execute('rm -rf "' .. DATA .. '" && mkdir -p "' .. DATA .. '"')
norns = { state = { data = DATA, mix = { monitor = -6 } }, pmap = { data = {} } }
local ParamSet = require 'core/paramset'
params = ParamSet.new()
local sent = {}
engine = setmetatable({}, { __index = function(_, k) return function(...) sent[k] = { ... } end end })
-- crow: inputs 1 (F, v/oct) and 2 (Q) in stream mode
local crow_mode = {}
crow = { input = {} }
for i = 1, 2 do crow.input[i] = { mode = function(m) crow_mode[i] = m end } end
-- midi: one fake device
local midi_dev = {}
midi = {
  vports = { { name = 'keys' } },
  connect = function(n) midi_dev.port = n; return midi_dev end,
  to_msg = function(d) return { type = d[1], note = d[2], vel = d[3], ch = d[4] or 1 } end,
}
local nprim = 0
screen = setmetatable({
  level = function(l) assert(math.type(l) == 'integer' and l >= 0 and l <= 15, 'bad level ' .. tostring(l)) end,
}, { __index = function(_, k) return function(...) nprim = nprim + 1
  for _, v in ipairs({ ... }) do if type(v) == 'number' then assert(v == v, 'NaN to screen.' .. k) end end end end })
local polls = {}
poll = { set = function(name, cb) local p = { cb = cb, start = function() end, stop = function() end }; polls[name] = p; return p end }
local clocks = {}
clock = { run = function(f) clocks[#clocks + 1] = f; return #clocks end, cancel = function() end, sleep = function() end }
function include(p) return dofile(PROJ .. '/' .. p .. '.lua') end
-- pretend the fx mod is enabled so the FX SENDS params get created
package.loaded['core/mods'] = { is_loaded = function(n) return n == 'fx' end }

local ENGINE = { 'freq', 'q', 'gain', 'tilt', 'vol', 'exp', 'exp_range', 'mod_src', 'mod_depth', 'mod_rate',
  'cv_f', 'cv_q', 'input', 'noise', 'field', 'spread', 'bypass', 'send_a', 'send_b' }

dofile(PROJ .. '/longevity.lua')
params = ParamSet.new() -- a fresh param set per script load, like norns
init(); assert(MON == 0, 'monitor not muted')
for _, n in ipairs(ENGINE) do assert(sent[n], 'engine.' .. n .. ' not banged') end
assert(crow_mode[1] == nil and crow_mode[2] == nil and midi_dev.event == nil, 'crow/midi touched with the CV off')
assert(sent.mod_src[1] == 1 and sent.field[1] == 2 and sent.input[1] == 2 and sent.vol[1] == 0.7, 'engine gets raw param values')
assert(sent.cv_f[1] == 0 and sent.cv_q[1] == 0, 'CV starts at 0 V')
print('OK bang', params:string('longevity_freq'), params:string('longevity_q'), params:string('longevity_gain'),
  params:string('longevity_tilt'), params:string('longevity_vol'))
assert(params:string('longevity_freq') == '1.00 kHz', 'freq default 1 kHz')
assert(params:string('longevity_vol') == '+0.0 dB', 'vol unity at 0.7')
assert(params:string('longevity_tilt') == 'flat', 'tilt flat at noon')

-- the knob laws: the spec sheet's numbers, and a flat pedal at noon
local L = include('lib/longevity_engine')
local function near(a, b, tol) return math.abs(a - b) <= tol end
assert(near(L.freq_hz(0), 8, 1e-9) and near(L.freq_hz(1), 6000, 1e-6), 'FREQ spans 8 Hz .. 6 kHz')
assert(near(L.freq_hz(0.7), 2000, 60), "2 kHz at 2 o'clock: " .. L.freq_hz(0.7))
assert(near(L.damping(0.5), L.gain_w(0.5), 0.002), 'GAIN noon cancels Q noon (flat)')
assert(near(L.damping(L.SINGS), 0, 1e-9) and L.damping(0.9) < 0, "sings past 3 o'clock")
local flat = { fc = 1000, q = 0.5, gain = 0.5, tilt = 0.5, vol = 0.7 }
for _, f in ipairs({ 20, 200, 1000, 5000, 20000 }) do
  assert(near(L.response_db(f, flat), 0, 0.05), 'not flat at noon: ' .. f .. ' Hz ' .. L.response_db(f, flat))
end
assert(L.response_db(1000, { fc = 1000, q = 0, gain = 0, tilt = 0.5, vol = 0.7 }) < -60, 'GAIN CCW: a notch')
assert(L.response_db(1000, { fc = 1000, q = 0.5, gain = 1, tilt = 0.5, vol = 0.7 }) > 17.9, 'GAIN CW: +18 dB')
assert(L.response_db(20000, { fc = 1000, q = 0.5, gain = 0, tilt = 0, vol = 0.7 }) < -50, 'TILT CCW: a low pass')
assert(L.response_db(20, { fc = 1000, q = 0.5, gain = 0, tilt = 1, vol = 0.7 }) < -60, 'TILT CW: a high pass')
assert(L.note(440) == 'A4 +0' and L.note(261.63) == 'C4 +0', 'note names: ' .. L.note(440) .. ' ' .. L.note(261.63))
print('OK knob laws: 2 kHz at', string.format('%.0f', L.freq_hz(0.7)), 'Hz; flat at noon; notch, boost, LP, HP')

local t = 0
local function frames(n, osc)
  for i = 1, n do
    t = t + 1
    NOW = NOW + 1 / 30
    polls.longevity_freq.cb(1000 * 2 ^ math.sin(t * 0.05))
    polls.longevity_osc.cb(osc or 0)
    polls.longevity_level.cb(math.abs(math.sin(t * 0.1)) * 0.4)
    redraw()
  end
end
frames(50)
-- E1 is FREQ, in fine steps (1000 detents)
local f0 = params:get('longevity_freq')
enc(1, 1); assert(near(params:get('longevity_freq') - f0, 0.001, 1e-9), 'E1 fine step')
for i = 1, 1200 do enc(1, 1); redraw() end
assert(params:string('longevity_freq') == '6.00 kHz')
for i = 1, 1200 do enc(1, -1); if i % 10 == 0 then redraw() end end
assert(params:string('longevity_freq') == '8.0 Hz')
-- every page, both knobs, full sweeps both ways
for pg = 1, 3 do
  for i = 1, 220 do enc(2, 1); enc(3, 1); redraw() end
  for i = 1, 440 do enc(2, -1); enc(3, -1); redraw() end
  key(2, 1); key(2, 0)
end
print('OK pages and sweeps', params:string('longevity_q'), params:string('longevity_gain'), params:string('longevity_exp_range'))
params:set('longevity_q', 0.9); assert(params:string('longevity_q') == 'sings 50%', params:string('longevity_q'))
params:set('longevity_gain', 0); params:set('longevity_q', 0); params:set('longevity_tilt', 0.5)
assert(params:string('longevity_gain') == 'notch', 'gain CCW at tilt noon is a notch: ' .. params:string('longevity_gain'))
params:set('longevity_q', 0.5); params:set('longevity_gain', 0.5); assert(params:string('longevity_gain') == '+0.0 dB')
params:set('longevity_tilt', 0); assert(params:string('longevity_tilt') == 'low pass')
params:set('longevity_tilt', 0.25); assert(params:string('longevity_tilt') == 'highs -12.0 dB', params:string('longevity_tilt'))
params:set('longevity_tilt', 0.5)
frames(30, 0.4) -- singing: the moon, and the tuner
-- K3 is the footswitch
key(3, 1); key(3, 0); assert(params:get('longevity_bypass') == 1 and sent.bypass[1] == 1); frames(10)
key(3, 1); assert(params:get('longevity_bypass') == 0)
for i = 1, 3 do params:set('longevity_field', i); frames(3) end
assert(sent.field[1] == 3 and params:string('longevity_field') == 'mono > stereo')

-- F and Q CV: crow input 1 streams volts to cv_f (1 V/oct), input 2 to cv_q; MIDI notes to cv_f
params:set('longevity_mod_src', 4)
assert(crow_mode[1] == 'stream' and sent.mod_src[1] == 4, 'crow in 1 not streaming')
crow.input[1].stream(1.5); assert(sent.cv_f[1] == 1.5, 'crow volts not sent')
frames(5)
params:set('longevity_q_cv', 2)
assert(crow_mode[2] == 'stream', 'crow in 2 not streaming')
crow.input[2].stream(-2); assert(sent.cv_q[1] == -2, 'crow in 2 volts not sent'); frames(5)
params:set('longevity_q_cv', 1); assert(crow_mode[2] == 'none' and sent.cv_q[1] == 0, 'q cv not released')
crow.input[1].stream(1.5)
params:set('longevity_mod_src', 5)
assert(sent.cv_f[1] == 0, 'crow to midi: the last crow voltage stayed: ' .. sent.cv_f[1])
assert(crow_mode[1] == 'none', 'crow in 1 not released')
assert(midi_dev.event and midi_dev.port == 1, 'midi not connected')
midi_dev.event({ 'note_on', 72, 100 }); assert(sent.cv_f[1] == 1, 'note 72 should be +1 V')
midi_dev.event({ 'note_off', 72, 0 }); assert(sent.cv_f[1] == 1, 'notes hold')
params:set('longevity_midi_channel', 3)
midi_dev.event({ 'note_on', 48, 100, 1 }); assert(sent.cv_f[1] == 1, 'other channels ignored')
midi_dev.event({ 'note_on', 48, 100, 2 }); assert(sent.cv_f[1] == -1, 'note 48 on channel 2 should be -1 V')
frames(5)
params:set('longevity_mod_src', 2); assert(midi_dev.event == nil and sent.cv_f[1] == 0, 'midi not released / cv not reset')
print('OK crow F/Q streams, midi notes as v/oct, released')
for _, id in ipairs { 'longevity_freq', 'longevity_q', 'longevity_gain', 'longevity_tilt', 'longevity_vol',
  'longevity_exp', 'longevity_exp_range', 'longevity_mod_depth', 'longevity_mod_rate', 'longevity_noise', 'longevity_spread' } do
  for d = 1, 300 do params:delta(id, 1) end
  for d = 1, 600 do params:delta(id, -1) end
  print(id, params:string(id))
end
cleanup()
print('OK prims', nprim)

-- the animation clock: 600 frames with bypass in the middle, the knobs moving
clock.sleep = coroutine.yield
params = ParamSet.new()
init(); assert(MON == 0, 'monitor not muted')
local co = coroutine.wrap(clocks[#clocks])
for i = 1, 600 do
  t = t + 1
  NOW = NOW + 1 / 30
  polls.longevity_freq.cb(L.freq_hz(params:get('longevity_freq')))
  polls.longevity_osc.cb(i > 200 and i < 300 and 0.3 or 0)
  polls.longevity_level.cb((i % 40) / 80)
  if i == 300 then key(3, 1) end
  if i == 400 then key(3, 1) end
  if i % 50 == 0 then
    params:set('longevity_q', (i % 7) / 6)
    params:set('longevity_gain', (i % 5) / 4)
    params:set('longevity_tilt', (i % 3) / 2)
    params:set('longevity_freq', (i % 11) / 10)
    params:set('longevity_exp', (i % 4) / 3)
  end
  co()
end
print('OK clock frames, monitor muted while running', MON)
params:set('longevity_freq', 0.25); params:set('longevity_field', 3); params:set('longevity_bypass', 1)
params:set('longevity_input', 4); params:set('longevity_mod_src', 4)
cleanup()
assert(MON and MON > 0, 'monitor not restored'); print('OK monitor restored', MON)
assert(crow_mode[1] == 'none', 'cleanup should release crow')

-- session: a fresh script instance restores the settings, with bypass forced off
assert(util.file_exists(DATA .. 'session.pset'), 'session not written')
params = ParamSet.new(); sent = {}
dofile(PROJ .. '/longevity.lua')
init()
assert(near(params:get('longevity_freq'), 0.25, 0.001), 'freq not restored: ' .. params:get('longevity_freq'))
assert(params:get('longevity_field') == 3 and params:get('longevity_input') == 4, 'options not restored')
assert(params:get('longevity_bypass') == 0 and sent.bypass[1] == 0, 'bypass should start off')
assert(sent.field[1] == 3 and sent.input[1] == 4 and sent.mod_src[1] == 4, 'restored values should reach the engine')
assert(crow_mode[1] == 'stream', 'restored crow source should stream')
print('OK session restored', params:string('longevity_freq'), params:string('longevity_field'))
cleanup()

-- norns' own params are in the same paramset: the session neither saves nor restores them, not even
-- from a session file written before lib/session.lua, which has them
do
  local function launch(rev)
    params = ParamSet.new()
    params:add_control('rev_return_level', 'rev', controlspec.new(-math.huge, 18, 'db', 0, 0, 'dB'))
    params:add_number('system_number', 'system', 0, 10, 0)
    params:set('rev_return_level', rev); params:set('system_number', 3)
    dofile(PROJ .. '/longevity.lua')
    init()
  end
  local FILE = DATA .. 'session.pset'
  launch(-6)
  params:set('longevity_vol', 0.4)
  local vol = params:get('longevity_vol')
  cleanup()
  local text = io.open(FILE):read('a')
  assert(text:find('"longevity_vol"', 1, true), 'the script\'s own params should be saved')
  assert(not text:find('rev_return_level', 1, true) and not text:find('system_number', 1, true), 'system params saved')
  local fd = io.open(FILE, 'a'); fd:write('"rev_return_level": -6\n"system_number": 9\n"gone": 1\n'); fd:close()
  launch(-20)
  assert(math.abs(params:get('rev_return_level') + 20) < 0.01, 'the session moved the reverb: ' .. params:get('rev_return_level'))
  assert(params:get('system_number') == 3, 'the session moved a system param')
  assert(math.abs(params:get('longevity_vol') - vol) < 0.01, 'volume not restored')
  cleanup()
  print('OK session leaves the system params alone')
end
