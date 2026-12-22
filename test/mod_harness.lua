-- lib/mod.lua (the fx mod effect) against the real norns paramset and the fx mod's lib/fx.lua.
-- usage: lua mod_harness.lua <norns core dir> <project dir> <fx mod checkout> [preview out dir]
local CORE, PROJ, FX, OUT = arg[1], arg[2], arg[3], arg[4]
math.pow = math.pow or function(a, b) return a ^ b end
NOW = 100
_norns = { get_time = function() return math.floor(NOW), math.floor((NOW % 1) * 1e6) end }
package.path = CORE .. '/lua/?.lua;' .. CORE .. '/lua/lib/?.lua;' .. CORE .. '/lua/core/?.lua;' .. package.path
util = require 'lib/util'
tab = require 'lib/tabutil'
controlspec = require 'core/controlspec'
_menu = { binarystates = { triggered = {}, on = {} }, rebuild_params = function() end }
norns = { state = { data = '/tmp/' }, pmap = { data = {} } }
local ParamSet = require 'core/paramset'

-- dust/code layout: <code>/longevity (this project) and <code>/fx
local CODE = os.tmpname() .. '.code/'
os.execute('mkdir -p "' .. CODE .. '" && ln -s "' .. PROJ .. '" "' .. CODE .. 'longevity" && ln -s "' .. FX .. '" "' .. CODE .. 'fx"')
_path = { code = CODE }
package.path = CODE .. '?.lua;' .. package.path

local osc_out = {}
osc = { send = function(to, path, args) osc_out[#osc_out + 1] = { path, args[1], args[2] } end }
-- the script's own osc handler, which the page must chain and give back
local script_osc = {}
local function script_event(path) script_osc[#script_osc + 1] = path end
local hooks = {}
local enabled = { fx = true }
local menu, exited, redraws = nil, 0, 0
package.loaded['core/mods'] = {
  this_name = 'longevity',
  is_enabled = function(n) return enabled[n] == true end,
  hook = { register = function(which, name, fn) hooks[which .. ':' .. name] = fn end },
  menu = {
    register = function(name, m) assert(name == 'longevity'); menu = m end,
    redraw = function() redraws = redraws + 1; menu.redraw() end,
    exit = function() exited = exited + 1 end,
  },
}

-- screen: valid levels, no NaNs; logs the draw calls for raster.py when a preview is wanted
local log, texts = nil, {}
screen = setmetatable({
  text_extents = function(t) return #tostring(t) * 4, 6 end,
}, { __index = function(_, k) return function(...)
  local a = { ... }
  if k == 'level' then assert(math.type(a[1]) == 'integer' and a[1] >= 0 and a[1] <= 15, 'bad level ' .. tostring(a[1])) end
  for _, v in ipairs(a) do if type(v) == 'number' then assert(v == v, 'NaN to screen.' .. k) end end
  if k:find('^text') then texts[#texts + 1] = a[1] end
  if log then local t = { k }; for _, v in ipairs(a) do t[#t + 1] = tostring(v) end; log:write(table.concat(t, '\t'), '\n') end
end end })
local function draw(name)
  texts = {}
  if OUT and name then log = io.open(OUT .. '/' .. name .. '.txt', 'w') end
  menu.redraw()
  if log then log:close(); log = nil end
  return table.concat(texts, ' | ')
end

local function load_mod()
  for k in pairs(package.loaded) do if k:find('^longevity/') then package.loaded[k] = nil end end
  hooks = {}
  return require 'longevity/lib/mod'
end

-- fx mod not enabled: the mod loads, registers nothing
enabled.fx = false
load_mod()
assert(next(hooks) == nil, 'hooks registered without the fx mod')
assert(menu, 'menu page not registered without the fx mod')
assert(draw('menu_nofx'):find('enable fx'), 'menu should say fx is off')
menu.enc(3, 1); menu.key(3, 1); menu.key(2, 1); assert(exited == 1, 'K2 should exit')
print('OK quiet without the fx mod enabled; menu says why')

enabled.fx = true
load_mod()
params = ParamSet.new() -- no script running yet
assert(draw('menu_noscript'):find('no script'), 'menu should ask for a script')
menu.enc(2, 1); menu.enc(3, 1); menu.key(3, 1)
local post = hooks['script_post_init:fx longevity post init']
assert(post, 'post init hook missing')
assert('fx longevity post init' > '_fx mod post init', 'must run after the fx mod builds its groups')

local KEYS = { 'freq', 'q', 'gain', 'tilt', 'vol', 'exp', 'exp_range', 'mod_src', 'mod_depth', 'mod_rate',
  'input', 'noise', 'field', 'spread', 'drywet' }
-- two script loads in a row, each with a fresh param set (as norns does)
for run = 1, 2 do
  params = ParamSet.new()
  osc_out = {}
  post()
  local slot, last_slot_msg
  local set = {}
  for i, m in ipairs(osc_out) do
    if m[1] == '/fx_longevity/slot' then slot = i; last_slot_msg = m[2]
    else assert(m[1] == '/fx_longevity/set', 'bad path ' .. m[1]); set[m[2]] = m[3] end
  end
  assert(last_slot_msg == 'none', 'slot not reset to none')
  assert(slot == #osc_out, 'slot must be sent after the values')
  for _, k in ipairs(KEYS) do assert(set[k] ~= nil, k .. ' not sent on load') end
  assert(set.freq == 0.532 and set.vol == 0.7 and set.field == 2 and set.mod_src == 1 and set.exp_range == 4, 'raw defaults wrong')
  local g = params:lookup_param('fx_longevity')
  local gi = params.lookup['fx_longevity']
  assert(gi + g.n == params.count, 'group count ' .. g.n .. ' vs ' .. (params.count - gi) .. ' params')
  print('OK run ' .. run .. ': ' .. g.n .. ' params, defaults sent, slot none')
end
assert(#params:lookup_param('fx_longevity_mod_src').options == 3, 'no crow or midi source in the effect')

osc_out = {}
params:set('fx_longevity_slot', 4)
params:set('fx_longevity_vol', 0.5)
params:set('fx_longevity_field', 3)
params:set('fx_longevity_mod_src', 2)
local got = {}
for _, m in ipairs(osc_out) do got[m[2]] = m[3] end
assert(osc_out[1][2] == 'insert', 'slot insert not sent')
assert(got.vol == 0.5 and got.field == 3 and got.mod_src == 2, 'raw values not sent as they are')
for _, id in ipairs { 'fx_longevity_freq', 'fx_longevity_q', 'fx_longevity_gain', 'fx_longevity_tilt', 'fx_longevity_vol',
  'fx_longevity_exp', 'fx_longevity_exp_range', 'fx_longevity_mod_depth', 'fx_longevity_mod_rate', 'fx_longevity_noise',
  'fx_longevity_spread' } do
  for d = 1, 300 do params:delta(id, 1) end
  for d = 1, 1200 do params:delta(id, -1) end
  assert(type(params:string(id)) == 'string')
end
params:set('fx_longevity_q', 0.5); params:set('fx_longevity_tilt', 0.5); params:set('fx_longevity_gain', 0.5)
assert(params:string('fx_longevity_gain') == '+0.0 dB', 'gain formatter reads the effect\'s Q and tilt: ' .. params:string('fx_longevity_gain'))
params:set('fx_longevity_freq', 0.532); params:set('fx_longevity_vol', 0.7)
print('OK actions', params:string('fx_longevity_freq'), params:string('fx_longevity_gain'), params:string('fx_longevity_field'))

-- the SYSTEM > MODS page edits the same params
params:set('fx_longevity_slot', 1)
osc_out = {}
local shown = draw()
assert(shown:find('FREQ') and shown:find('no slot'), 'panel: ' .. shown)
menu.enc(2, -10) -- to SLOT
for i = 1, 3 do menu.enc(3, 1) end
assert(params:string('fx_longevity_slot') == 'insert', 'E3 on SLOT should reach insert')
assert(osc_out[#osc_out][2] == 'insert')
draw('menu_slot')
menu.enc(2, 1) -- FREQ
local before = params:get('fx_longevity_freq')
menu.enc(3, 5); assert(params:get('fx_longevity_freq') > before, 'E3 should raise freq')
menu.enc(2, 5) -- MIX
menu.enc(3, -10); assert(draw():find('MIX'))
draw('menu_mix')
menu.enc(2, 10); assert(draw():find('EXP'), 'E2 should stop at the last control')
for i = 1, 8 do
  menu.enc(2, -10); menu.enc(2, i - 1)
  for d = 1, 200 do menu.enc(3, 1) end
  for d = 1, 400 do menu.enc(3, -1) end
end
params:set('fx_longevity_slot', 2)
menu.enc(2, -10); menu.enc(2, 6) -- MIX
assert(draw():find('insert only'), 'MIX outside insert should say so')
osc_out = {}
menu.key(3, 1); menu.key(3, 0)
assert(#osc_out == 0, 'K3 does nothing here')
params:set('fx_longevity_slot', 4); params:set('fx_longevity_freq', 0.45); params:set('fx_longevity_q', 0.65)
params:set('fx_longevity_gain', 0.85); params:set('fx_longevity_tilt', 0.5); params:set('fx_longevity_vol', 0.7)
params:set('fx_longevity_exp', 0)
menu.enc(2, -10); menu.enc(2, 1)
draw('menu_freq')

-- live: opening the page turns telemetry on and chains osc.event; readings redraw the page
osc.event = script_event
osc_out = {}
menu.init()
assert(osc_out[1][1] == '/fx_longevity/set' and osc_out[1][2] == 'tele' and osc_out[1][3] == 1, 'telemetry not switched on')
assert(osc.event ~= script_event, 'osc.event not chained')
osc.event('/some/script/path', {}); assert(script_osc[1] == '/some/script/path', 'script osc not passed on')
local r0 = redraws
for i = 1, 40 do
  NOW = NOW + 0.04
  osc.event('/fx_longevity/tele', { 400 * 2 ^ math.sin(i * 0.2), 0, 0.2 + 0.1 * math.sin(i * 0.7) })
end
assert(redraws - r0 == 40, 'each reading should redraw')
assert(#script_osc == 1, 'telemetry leaked to the script')
local live = draw('menu_live')
assert(live:find('Hz'), 'live readings show the frequency: ' .. live)
params:set('fx_longevity_q', 0.95)
for i = 1, 40 do NOW = NOW + 0.04; osc.event('/fx_longevity/tele', { 440, 0.45, 0.3 }) end
assert(draw('menu_sings'):find('A4'), 'singing shows the note')
-- the still view: no readings for a while, then an input settles the page on what the knobs imply
NOW = NOW + 2
params:set('fx_longevity_q', 0.5)
menu.enc(3, 0)
assert(not draw():find('A4'), 'still view at Q noon does not sing')
params:set('fx_longevity_slot', 1); menu.enc(2, 0)
assert(draw('menu_off'):find('no slot'), 'slot none says so')
osc_out = {}
menu.deinit()
assert(osc_out[1][2] == 'tele' and osc_out[1][3] == 0, 'telemetry not switched off')
assert(osc.event == script_event, 'osc.event not given back')
local n = redraws
osc.event('/fx_longevity/tele', { 1000, 0, 0 }); assert(redraws == n, 'closed page redrew')
print('OK live page: telemetry on/off, osc.event chained and restored, still view')
-- something else hooks osc.event on top of the page's handler while it's open: another input chains
-- again without a loop, and after the page closes the script still gets its messages, once each
do
  local got = 0
  osc.event = function() got = got + 1 end
  menu.init()
  local ours = osc.event
  local hook = function(...) ours(...) end
  osc.event = hook
  menu.enc(2, 0)
  osc.event('/some/script/path', {}); assert(got == 1, 'hooked on top: script osc came ' .. got .. ' times')
  menu.deinit()
  assert(osc.event == hook, 'deinit should leave the hook on top')
  osc.event('/some/script/path', {}); assert(got == 2, 'after close the script lost its osc')
  -- closed while hooked, with no input in between; then opened and closed again
  osc.event = function() got = got + 1 end
  menu.init(); ours = osc.event; osc.event = hook; menu.deinit()
  osc.event('/some/script/path', {}); assert(got == 3, 'closed under a hook: the script lost its osc')
  menu.init(); osc.event('/some/script/path', {}); assert(got == 4, 'opened again: ' .. got)
  menu.deinit(); osc.event('/some/script/path', {}); assert(got == 5 and osc.event == hook, 'closed again: ' .. got)
  print('OK a hook on top of the page: the script keeps its osc')
end
print('OK mods menu: ' .. redraws .. ' redraws, ' .. draw())
os.execute('rm -rf "' .. CODE .. '"')
print('OK mod harness')
