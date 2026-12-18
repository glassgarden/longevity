-- renders longevity's screen in a few states, as draw-call logs for raster.py
-- usage: lua frame.lua <norns core dir> <project dir> <out dir>
local CORE, PROJ, OUT = arg[1], arg[2], arg[3]
math.pow = math.pow or function(a, b) return a ^ b end
local NOW = 100
_norns = { get_time = function() return math.floor(NOW), math.floor((NOW % 1) * 1e6) end }
audio = { level_monitor = function() end }
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'; tab = require 'lib/tabutil'; controlspec = require 'core/controlspec'
norns = { state = { data = OUT .. '/framedata/' }, pmap = { data = {} } }
_menu = { binarystates = { triggered = {}, on = {} } }
params = require('core/paramset').new()
engine = setmetatable({}, { __index = function() return function() end end })
local log
screen = setmetatable({}, { __index = function(_, k) return function(...)
  if log then local t = { k }; for _, v in ipairs({ ... }) do t[#t + 1] = tostring(v) end; log:write(table.concat(t, '\t'), '\n') end end end })
local polls = {}
poll = { set = function(name, cb) local p = { cb = cb, start = function() end, stop = function() end }; polls[name] = p; return p end }
local clocks = {}
clock = { run = function(f) clocks[#clocks + 1] = f; return 1 end, cancel = function() end, sleep = coroutine.yield }
function include(p) return dofile(PROJ .. '/' .. p .. '.lua') end
math.randomseed(7)
dofile(PROJ .. '/longevity.lua')
init()
local co = coroutine.wrap(clocks[1])
local L = dofile(PROJ .. '/lib/longevity_engine.lua')
-- run n frames: the core at FREQ (times a sweep, for modulation), singing energy, a playing level
local t = 0
local function run(n, osc, sweep)
  for i = 1, n do
    t = t + 1
    local f = L.freq_hz(params:get('longevity_freq')) * 2 ^ (params:get('longevity_exp') * params:get('longevity_exp_range'))
    polls.longevity_freq.cb(f * 2 ^ ((sweep or 0) * math.sin(t * 0.08)))
    polls.longevity_osc.cb(osc or 0)
    polls.longevity_level.cb(0.25 * (0.6 + 0.4 * math.abs(math.sin(t * 0.3))))
    NOW = NOW + 1 / 30
    co()
  end
end
local function shot(name) log = io.open(OUT .. '/' .. name .. '.txt', 'w'); redraw(); log:close(); log = nil end
run(30); shot('start')                                            -- defaults, values showing
NOW = NOW + 10; run(30); shot('default')                          -- a +5 dB bump at 1 kHz
params:set('longevity_q', 0); params:set('longevity_gain', 0); params:set('longevity_tilt', 0)
NOW = NOW + 10; run(30); shot('spec1')                            -- the spec sheet's curves
params:set('longevity_q', 0.5); params:set('longevity_tilt', 0.8); run(30); shot('spec2')
params:set('longevity_q', 0); params:set('longevity_tilt', 0.5); run(30); shot('spec4')
params:set('longevity_q', 0.72); params:set('longevity_gain', 0.5); params:set('longevity_tilt', 0); run(30); shot('spec5')
params:set('longevity_q', 0.58); params:set('longevity_gain', 0.2); params:set('longevity_tilt', 0.4); run(30); shot('spec6')
params:set('longevity_q', 0.95); params:set('longevity_gain', 0.7); params:set('longevity_tilt', 0.3)
params:set('longevity_freq', 0.38); run(40, 0.45); shot('sings')
params:set('longevity_q', 0.6); params:set('longevity_gain', 0.85); params:set('longevity_tilt', 0.5)
params:set('longevity_freq', 0.3); params:set('longevity_mod_src', 3); run(17, 0, 2); shot('wah')
enc(1, 3); run(3, 0, 2); shot('turning')
key(2, 1); key(2, 1); params:set('longevity_exp', 0.6); run(3); shot('exp')
params:set('longevity_bypass', 1); NOW = NOW + 10; run(20); shot('bypass')
