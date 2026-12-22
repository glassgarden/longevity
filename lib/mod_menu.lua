-- SYSTEM > MODS > LONGEVITY: the fx mod effect's panel (lib/mod.lua), with the script's screen:
-- the same response curve, pines, moon and knob strip (lib/longevity_ui). E2 picks a control, E3
-- changes it, K2 goes back. (E1 belongs to the system menu.) It edits the real fx_longevity_*
-- params, so PSETs and PMAP stay in step.
--
-- Live: while the page is open it switches the effect's telemetry on (menu.telemetry, set by
-- lib/mod.lua), and SuperCollider sends /fx_longevity/tele (frequency Hz, singing energy, level)
-- about 25 times a second. Each message moves the curve, pines and moon and redraws the page, so
-- there's no timer of our own (the rack's page does its meters the same way). osc.event belongs
-- to the script, so the page chains it while open and puts it back on close.
-- Still: with the slot at none, or no readings arriving, the page draws what the knobs imply.

local mods = require 'core/mods'
local L = require(mods.this_name .. '/lib/longevity_engine')
local UI = require(mods.this_name .. '/lib/longevity_ui')

-- what the effect's controls are called on the panel, in E2 order
local ITEMS = {
  { id = 'fx_longevity_slot', label = 'SLOT' },
  { id = 'fx_longevity_freq', label = 'FREQ', knob = 'freq' },
  { id = 'fx_longevity_q', label = 'Q', knob = 'q' },
  { id = 'fx_longevity_gain', label = 'GAIN', knob = 'gain' },
  { id = 'fx_longevity_tilt', label = 'TILT', knob = 'tilt' },
  { id = 'fx_longevity_vol', label = 'VOL', knob = 'vol' },
  -- the slot's dry/wet: v1 frameworks (our add_slot) and the vehka/fx rack name it differently
  { ids = { 'fx_longevity_slot_drywet', 'fx_longevity_mix' }, label = 'MIX' },
  { id = 'fx_longevity_exp', label = 'EXP' },
}
local MIX, EXP = 7, 8
local MIX_X, EXP_X = 81, 90
local STALE = 0.5 -- seconds without readings before the page falls back to the still view

-- unavailable: nil when the effect can run, else the reason, shown instead of the panel
return function(unavailable)
  local sel = 2 -- start on FREQ: the slot is a deliberate choice
  local ui = UI.new(L, 10)
  local open = false
  local last_tele = nil -- util.time() of the last reading

  local menu = {}
  menu.telemetry = function() end -- replaced by lib/mod.lua once the fx framework is known

  -- the param id of an item, for items whose id depends on the fx framework
  local function pid(item)
    if item.id then return item.id end
    for _, id in ipairs(item.ids) do
      if params.lookup[id] then return id end
    end
    return item.ids[1]
  end

  local function ready()
    return unavailable == nil and params.lookup['fx_longevity_slot'] ~= nil and params.lookup[pid(ITEMS[MIX])] ~= nil
  end
  local function is_insert() return params:get('fx_longevity_slot') == 4 end
  local function slot_on() return params:get('fx_longevity_slot') ~= 1 end
  local function live() return last_tele ~= nil and (util.time() - last_tele) < STALE end
  local function p(key) return params:get('fx_longevity_' .. key) end

  local function view()
    return {
      freq = p('freq'), q = p('q'), gain = p('gain'), tilt = p('tilt'), vol = p('vol'),
      exp = p('exp'), exp_range = p('exp_range'),
      off = not slot_on(), off_word = 'no slot',
    }
  end

  -- the still view: what the knobs imply, with nothing playing
  local function settle()
    local v = view()
    ui:settle(v)
    ui:tick(v, true)
  end

  -- readings from SC, via osc.event while the page is open
  local function on_reading(args)
    if open and ready() then
      ui.vis.freq = tonumber(args[1]) or ui.vis.freq
      ui.vis.osc = tonumber(args[2]) or 0
      ui.vis.level = tonumber(args[3]) or 0
      last_tele = util.time()
      ui:tick(view())
      mods.menu.redraw()
    end
  end
  -- osc.event is one slot that belongs to the script: chain what is there, and look again on
  -- every input in case a script was started meanwhile. Each time we chain, it's a new handler
  -- with its own link to the one before: if something hooks in on top of ours, the old one stays
  -- in the chain and still passes the script's messages on.
  local handler, previous
  local function listen()
    if handler and osc.event == handler then return end
    local below = osc.event
    handler = function(path, args, from)
      if path == '/fx_longevity/tele' then
        on_reading(args)
      elseif below then
        below(path, args, from)
      end
    end
    previous = below
    osc.event = handler
  end
  local function unlisten()
    if handler and osc.event == handler then osc.event = previous end
    handler, previous = nil, nil
  end

  local function message(lines)
    screen.level(15)
    screen.move(64, 12)
    screen.text_center('LONGEVITY')
    screen.level(5)
    for i, l in ipairs(lines) do
      screen.move(64, 26 + i * 10)
      screen.text_center(l)
    end
  end

  local function draw_header(v)
    local item = ITEMS[sel]
    local value = params:string(pid(item))
    if sel == MIX and not is_insert() then value = 'insert only' end
    screen.level(6)
    screen.move(1, 7)
    screen.text(item.label)
    screen.level(15)
    screen.move(28, 7)
    screen.text(value)
    ui:draw_status(v)
  end

  local function draw_strip(v)
    local lit, raw = {}, {}
    for key in pairs(UI.STRIP) do raw[key] = params:get_raw('fx_longevity_' .. key) end
    if ITEMS[sel].knob then lit[ITEMS[sel].knob] = true end
    UI.draw_panel(raw, lit, v.off)
    local dim = not is_insert()
    local on = sel == MIX
    UI.knob(MIX_X, params:get_raw(pid(ITEMS[MIX])), 3, on and 12 or (dim and 1 or 3), on and 15 or (dim and 2 or 5))
    UI.treadle(EXP_X, v.exp, sel == EXP and 15 or (v.exp > 0 and 8 or 4))
    UI.led(not v.off)
    -- marker under the selected control
    local x0, x1
    if ITEMS[sel].knob then x0, x1 = UI.STRIP[ITEMS[sel].knob] - 4, UI.STRIP[ITEMS[sel].knob] + 4
    elseif sel == MIX then x0, x1 = MIX_X - 3, MIX_X + 3
    elseif sel == EXP then x0, x1 = EXP_X - 1, EXP_X + 16 end
    if x0 then
      screen.level(6)
      screen.move(x0, 63.5)
      screen.line(x1, 63.5)
      screen.stroke()
    end
  end

  function menu.init()
    open = true
    last_tele = nil
    listen()
    menu.telemetry(true)
    if ready() then settle() end
  end

  function menu.deinit()
    open = false
    menu.telemetry(false)
    unlisten()
  end

  function menu.key(n, z)
    if n == 2 and z == 1 then mods.menu.exit() end
  end

  function menu.enc(n, d)
    if not ready() then return end
    listen()
    if n == 2 then
      sel = util.clamp(sel + d, 1, #ITEMS)
    elseif n == 3 then
      local was_off = not slot_on()
      params:delta(pid(ITEMS[sel]), d)
      -- a slot that just came on needs telemetry again (it's a new synth on v1 frameworks)
      if sel == 1 and was_off and slot_on() then menu.telemetry(true) end
    end
    if not live() then settle() end
    mods.menu.redraw()
  end

  function menu.redraw()
    screen.clear()
    screen.aa(0)
    screen.line_width(1)
    if unavailable then
      message(unavailable)
    elseif not ready() then
      message({ 'no script running:', 'load one to use the effect' })
    else
      local v = view()
      draw_header(v)
      ui:draw_graph(v)
      draw_strip(v)
    end
    screen.update()
  end

  return menu
end
