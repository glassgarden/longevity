-- longevity as an effect for the norns fx mod (vehka/fx, sixolet/fx or the sonocircuit fork):
-- puts the EQ on any script's output (insert) or on its send a / send b.
-- Enable both "fx" and "longevity" in SYSTEM > MODS, then restart. The SuperCollider side is
-- lib/FxLongevity.sc. The effect's params appear in every script, in the "fx longevity" group, and
-- on the SYSTEM > MODS > LONGEVITY page (lib/mod_menu.lua).

local mods = require 'core/mods'

local NAME = mods.this_name -- the folder name, normally "longevity"
local SUBPATH = '/fx_longevity' -- must match FxLongevity.subPath

-- without the fx framework there's nothing to plug into: stay quiet rather than fail the mod load.
-- The SYSTEM > MODS page (lib/mod_menu.lua) is registered either way, so it can say why.
local unavailable
if not util.file_exists(_path.code .. 'fx/lib/fx.lua') then
  unavailable = { 'needs the fx mod:', 'install it in dust/code/fx' }
elseif not mods.is_enabled('fx') then
  unavailable = { 'needs the fx mod:', 'enable fx, then restart' }
end
local page = require(NAME .. '/lib/mod_menu')(unavailable)
mods.menu.register(NAME, page)
if unavailable then
  print(NAME .. ': ' .. table.concat(unavailable, ' ') .. '; the longevity effect is off')
  return {}
end

local Fx = require 'fx/lib/fx'
local L = require(NAME .. '/lib/longevity_engine')
local specs, fmt = L.specs, L.fmt

-- FREQ modulation: crow and MIDI need the script's own, so the effect offers the others only
-- (same order, so the values match the engine's)
local MOD_SRC = { L.mod_options[1], L.mod_options[2], L.mod_options[3] }

-- the effect's params: id = the engine control (values go to SC unconverted)
local DECL = {
  { id = 'freq', name = 'freq', spec = specs.freq, formatter = fmt.freq },
  { id = 'q', name = 'q', spec = specs.q, formatter = fmt.q },
  { id = 'gain', name = 'gain', spec = specs.gain, formatter = fmt.gain('fx_longevity_') },
  { id = 'tilt', name = 'tilt', spec = specs.tilt, formatter = fmt.tilt },
  { id = 'vol', name = 'vol', spec = specs.vol, formatter = fmt.vol },
  { id = 'exp', name = 'expression', spec = specs.exp, formatter = fmt.pct },
  { id = 'exp_range', name = 'exp range', spec = specs.exp_range, formatter = fmt.oct },
  { id = 'mod_src', name = 'freq mod', type = 'option', options = MOD_SRC, default = 1 },
  { id = 'mod_depth', name = 'mod depth', spec = specs.mod_depth, formatter = fmt.oct },
  { id = 'mod_rate', name = 'lfo rate', spec = specs.mod_rate, formatter = fmt.rate },
  { id = 'input', name = 'input stage', type = 'option', options = L.input_options, default = 2 },
  { id = 'noise', name = 'hiss', spec = specs.noise, formatter = fmt.pct },
  { id = 'field', name = 'field', type = 'option', options = L.field_options, default = 2 },
  { id = 'spread', name = 'spread', spec = specs.spread, formatter = fmt.spread },
}

-- vehka/fx (the rack) has a declarative API: it makes the group, slot, dry/wet ("fx_longevity_mix")
-- and bypass itself, adds the params after the script's init, restores them and places the unit.
-- SC side: the native unit \longevity (FxLongevity.rackField). Param IDs are fx_longevity_<id>.
if Fx.register then
  local unit = Fx.register { name = 'longevity', title = 'fx longevity', params = DECL }
  -- the mods page's live readings: tele is a control of the unit's synth, not a param
  local core = require 'fx/lib/core'
  page.telemetry = function(on) core.set('longevity', 'tele', on and 1 or 0) end
  print(NAME .. ': registered with the fx rack')
  return unit
end

-- sixolet/fx and the sonocircuit fork (v1): our own params, added after the script's init
local FxLongevity = Fx:new { subpath = SUBPATH }

local function send(key, val)
  osc.send({ 'localhost', 57120 }, SUBPATH .. '/set', { key, val })
end

page.telemetry = function(on) send('tele', on and 1 or 0) end

-- every param here except the slot's own pair, so they can be banged after the script's init
local ids = {}

-- param IDs are stable (PSET/PMAP): keep them. 16 params in the group.
function FxLongevity:add_params()
  ids = {}
  params:add_group('fx_longevity', 'fx longevity', 2 + #DECL)
  -- slot ("fx_longevity_slot") and its dry/wet ("fx_longevity_slot_drywet", shown for insert only)
  self:add_slot('fx_longevity_slot', 'slot')
  for _, p in ipairs(DECL) do
    local id = 'fx_longevity_' .. p.id
    if p.type == 'option' then
      params:add_option(id, p.name, p.options, p.default)
    else
      params:add_control(id, p.name, p.spec, p.formatter)
    end
    params:set_action(id, function(v) send(p.id, v) end)
    table.insert(ids, id)
  end
end

-- After the script's init (its PSET loading and bang are done), so our values are sent here.
-- The name sorts after the fx mod's own "_fx mod post init", which builds the groups and adds the
-- "fx" separator. The slot is banged too: a new script starts at "none", which also clears a slot
-- left over from the previous script (its synth went with the old fx groups).
mods.hook.register('script_post_init', 'fx longevity post init', function()
  FxLongevity:add_params()
  for _, id in ipairs(ids) do params:lookup_param(id):bang() end
  params:lookup_param('fx_longevity_slot_drywet'):bang()
  params:lookup_param('fx_longevity_slot'):bang()
end)

return FxLongevity
