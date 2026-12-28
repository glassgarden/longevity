-- longevity
-- a one-band parametric EQ
-- with tilt, around a
-- state-variable core that
-- sings past 3 o'clock
--
-- v1.0.0
--
-- E1: FREQ (the big knob)
-- E2/E3: the two lit knobs
-- K2: next page
-- K3: footswitch (bypass)
--
-- EXP & CV in PARAMS
--
-- long life:
-- the wild pines want it too.

engine.name = 'Longevity'

local L = include('lib/longevity_engine')
local session = include('lib/session')
local UI = include('lib/longevity_ui')

local FPS = 30
local HOT = 2.5 -- seconds the values stay up after a turn

-- E2/E3 pages, by param key (longevity_<key>)
local PAGES = { { 'q', 'gain' }, { 'tilt', 'vol' }, { 'exp', 'exp_range' } }
local LABELS = { freq = 'FREQ', q = 'Q', gain = 'GAIN', tilt = 'TILT', vol = 'VOL', exp = 'EXP', exp_range = 'RANGE' }
local page = 1
local touched = {} -- util.time() of the last turn, per key

-- the curve, pines, moon and strip, fed by the engine polls
local ui = UI.new(L, 8)

local ui_clock
local polls = {}

-- session: every setting of the script is saved on exit and restored on the next start, in its own
-- file; norns' own params (reverb, compressor...) aren't (lib/session.lua)
-- (not a numbered PSET, and it doesn't touch the PSET menu's "last" pointer)
local function session_file() return norns.state.data .. 'session.pset' end
local session_ready = false -- only save after a complete init

-------------------------------------------------------------------------------
-- helpers

local function p(key) return params:get('longevity_' .. key) end
local function bypassed() return p('bypass') == 1 end
local function hot(key) return (util.time() - (touched[key] or 0)) < HOT end

-- this frame's view of the pedal, for lib/longevity_ui
local function view()
  return {
    freq = p('freq'),
    q = util.clamp(p('q') + L.cv.q * 0.1, 0, 1),
    gain = p('gain'), tilt = p('tilt'), vol = p('vol'),
    exp = p('exp'), exp_range = p('exp_range'),
    off = bypassed(),
  }
end

-------------------------------------------------------------------------------
-- drawing

-- the values just turned, for a moment, over a black box. Two rows at most, so they stay clear of
-- a flat curve: with FREQ up, only the last turned of the lit pair joins it
local function draw_values()
  local keys = {}
  if hot('freq') then keys[1] = 'freq' end
  for _, k in ipairs(PAGES[page]) do if hot(k) then keys[#keys + 1] = k end end
  if #keys == 0 then return end
  if #keys > 2 then table.remove(keys, touched[keys[3]] > touched[keys[2]] and 2 or 3) end
  screen.level(0)
  screen.rect(0, 0, 84, 1 + #keys * 9)
  screen.fill()
  for row, k in ipairs(keys) do
    local y = 7 + (row - 1) * 9
    screen.level(6)
    screen.move(1, y)
    screen.text(LABELS[k])
    screen.level(15)
    screen.move(30, y)
    screen.text(params:string('longevity_' .. k))
  end
end

local function draw_strip(v)
  local lit = {}
  for _, k in ipairs(PAGES[page]) do lit[k] = true end
  lit.freq = hot('freq')
  local raw = {}
  for k in pairs(UI.STRIP) do raw[k] = params:get_raw('longevity_' .. k) end
  UI.draw_panel(raw, lit, v.off)
  UI.treadle(80, v.exp, (lit.exp and 15) or (v.exp > 0 and 8 or 4))
  -- the modulation source, if any
  local tag = L.mod_tags[p('mod_src')]
  if tag then
    screen.level(v.off and 2 or 6)
    screen.move(118, UI.KNOB_Y + 3)
    screen.text_right(tag)
  end
  UI.led(not v.off)
  -- page marker under the lit pair
  local x0, x1
  if page == 3 then x0, x1 = 78, 97
  else x0, x1 = UI.STRIP[PAGES[page][1]] - 4, UI.STRIP[PAGES[page][2]] + 4 end
  screen.level(v.off and 3 or 6)
  screen.move(x0, 63.5)
  screen.line(x1, 63.5)
  screen.stroke()
end

function redraw()
  local v = view()
  screen.clear()
  screen.aa(0)
  screen.line_width(1)
  ui:draw_graph(v)
  ui:draw_status(v)
  draw_values()
  draw_strip(v)
  screen.update()
end

-------------------------------------------------------------------------------
-- input

function enc(n, d)
  local k = n == 1 and 'freq' or PAGES[page][n - 1]
  params:delta('longevity_' .. k, d)
  touched[k] = util.time()
end

function key(n, z)
  if z ~= 1 then return end
  if n == 2 then
    page = page % #PAGES + 1
    local now = util.time()
    touched.freq = nil -- the new pair takes both rows
    for _, k in ipairs(PAGES[page]) do touched[k] = now end
  elseif n == 3 then
    params:set('longevity_bypass', bypassed() and 0 or 1)
  end
end

-------------------------------------------------------------------------------
-- lifecycle

local function start_polls()
  local sinks = {
    longevity_freq = function(v) ui.vis.freq = v end,
    longevity_osc = function(v) ui.vis.osc = v end,
    longevity_level = function(v) ui.vis.level = v end,
  }
  for name, fn in pairs(sinks) do
    local pl = poll.set(name, fn)
    if pl then
      pl.time = 1 / FPS
      pl:start()
      table.insert(polls, pl)
    else
      print('longevity: missing poll ' .. name)
    end
  end
end

function init()
  session.track(L.add_params)
  -- startup policy: restore the last session if there is one, else defaults; then apply once.
  -- bypass always starts off, so the script never loads silently bypassed
  session.read(session_file())
  params:set('longevity_bypass', 0, true)
  params:bang()
  session_ready = true
  -- show the first page's values for a moment
  local now = util.time()
  for _, k in ipairs(PAGES[page]) do touched[k] = now end
  ui:settle(view())

  start_polls()
  ui_clock = clock.run(function()
    while true do
      clock.sleep(1 / FPS)
      ui:tick(view())
      redraw()
    end
  end)
end

function cleanup()
  -- params still exist here (core resets them after cleanup); SLEEP runs this too
  if session_ready then session.write(session_file()) end
  if ui_clock then clock.cancel(ui_clock); ui_clock = nil end
  for _, pl in ipairs(polls) do pl:stop() end
  polls = {}
  L.release_cv()
  -- core doesn't reset the input monitor between scripts: hand it back
  L.restore_monitor()
end
