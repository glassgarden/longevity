-- lib/mod.lua and the mods menu page against the vehka/fx rack (v2 branch): the rack's own
-- core builds the params from our declaration, like its script_post_init does.
-- usage: lua mod_rack_harness.lua <norns core dir> <project dir> <vehka fx checkout>
local CORE, PROJ, FX = arg[1], arg[2], arg[3]
math.pow = math.pow or function(a, b) return a ^ b end
_norns = { get_time = function() return 100, 0 end }
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'
tab = require 'lib/tabutil'
controlspec = require 'core/controlspec'
_menu = { binarystates = { triggered = {}, on = {} }, rebuild_params = function() end }
local CODE = os.tmpname() .. '.code/'
local DATA = os.tmpname() .. '.data/'
os.execute('mkdir -p "' .. CODE .. '" "' .. DATA .. '" && ln -s "' .. PROJ .. '" "' .. CODE .. 'longevity" && ln -s "' .. FX .. '" "' .. CODE .. 'fx"')
_path = { code = CODE, data = DATA, dust = DATA }
norns = { state = { data = DATA, name = 'test' }, pmap = { data = {} } }
package.path = CODE .. '?.lua;' .. package.path
local ParamSet = require 'core/paramset'
params = ParamSet.new()

local osc_out = {}
osc = { send = function(to, path, args) osc_out[#osc_out + 1] = { path, table.unpack(args or {}) } end }
clock = { run = function() return 1 end, cancel = function() end, get_tempo = function() return 120 end }
audio = setmetatable({}, { __index = function() return function() end end })
softcut = setmetatable({}, { __index = function() return function() end end })
screen = setmetatable({ text_extents = function(t) return #tostring(t) * 4, 6 end },
  { __index = function() return function() end end })
local menu
package.loaded['core/mods'] = {
  this_name = 'longevity',
  is_enabled = function(n) return n == 'fx' end,
  is_loaded = function(n) return n == 'fx' end,
  hook = { register = function() end },
  menu = { register = function(name, m) if name == 'longevity' then menu = m end end,
    redraw = function() menu.redraw() end, exit = function() end },
}

local unit = require 'longevity/lib/mod'
local core = require 'fx/lib/core'
assert(core.units.longevity == unit and not unit.legacy, 'not a native rack unit')
assert(core.units.fx_longevity == nil, 'v1 unit registered too')
print('OK native rack unit: ' .. #unit.params .. ' params declared')

core.enabled = true
core.add_params()
for _, id in ipairs { 'fx_longevity_slot', 'fx_longevity_mix', 'fx_longevity_bypass', 'fx_longevity_freq', 'fx_longevity_q',
  'fx_longevity_gain', 'fx_longevity_tilt', 'fx_longevity_vol', 'fx_longevity_exp', 'fx_longevity_exp_range',
  'fx_longevity_mod_src', 'fx_longevity_mod_depth', 'fx_longevity_mod_rate', 'fx_longevity_input', 'fx_longevity_noise',
  'fx_longevity_field', 'fx_longevity_spread' } do
  assert(params.lookup[id], 'missing param ' .. id)
end
print('OK rack params', params:string('fx_longevity_freq'), params:string('fx_longevity_gain'), params:string('fx_longevity_field'))

local function last_set(key)
  for i = #osc_out, 1, -1 do
    local m = osc_out[i]
    if m[1] == '/fx/set' and m[2] == 'longevity' and m[3] == key then return m[4] end
  end
end
osc_out = {}
params:set('fx_longevity_vol', 0.35)
params:set('fx_longevity_field', 3)
params:set('fx_longevity_freq', 0.25)
assert(math.abs(last_set('vol') - 0.35) < 1e-6 and last_set('field') == 3, 'raw values under the engine keys')
assert(math.abs(last_set('freq') - 0.25) < 1e-6)
print('OK /fx/set keys are the engine controls, values raw')

assert(menu, 'menu not registered')
menu.redraw()
osc_out = {}
menu.enc(2, -10)
for i = 1, 3 do menu.enc(3, 1) end
assert(params:get('fx_longevity_slot') == 4, 'slot not insert')
local placed = false
for _, m in ipairs(osc_out) do if m[1] == '/fx/slot' and m[4] == 'longevity' then placed = true end end
assert(placed, 'insert did not place the unit in the rack')
menu.enc(2, 6) -- MIX
local before = params:get('fx_longevity_mix')
menu.enc(3, -10)
assert(params:get('fx_longevity_mix') < before, 'MIX should edit fx_longevity_mix')
for i = 1, 8 do
  menu.enc(2, -10); menu.enc(2, i - 1)
  for d = 1, 100 do menu.enc(3, 1) end
  for d = 1, 200 do menu.enc(3, -1) end
end
osc_out = {}
menu.init(); assert(last_set('tele') == 1, 'rack telemetry not switched on')
menu.deinit(); assert(last_set('tele') == 0, 'rack telemetry not switched off')
print('OK mods menu on the rack: slot places the unit, MIX is fx_longevity_mix')
os.execute('rm -rf "' .. CODE .. '" "' .. DATA .. '"')
print('OK rack harness')
