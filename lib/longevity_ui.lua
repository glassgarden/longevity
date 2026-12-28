-- the screen pieces shared by the script (longevity.lua) and the SYSTEM > MODS page
-- (lib/mod_menu.lua): the response curve on the spec sheet's axes (20 Hz..20 kHz, 6 dB a
-- division, markers at 100 Hz, 1 kHz and 10 kHz), the pines that stand on it, the moon that
-- rises when the core sings, the status (the frequency, or the note it sings), and the knob strip.
--
-- The caller keeps one UI object, feeds it the engine's readings (ui.vis: freq in Hz, osc energy,
-- output level) and describes the pedal on each frame:
--   view = { freq, q, gain, tilt, vol, exp = knob values (q may carry its CV),
--            off = bool (bypassed, or no slot), off_word = 'bypass' }

local UI = {}
UI.__index = UI

local X0, X1 = 2, 125          -- 20 Hz .. 20 kHz
local DBPP = 1.5               -- dB per pixel: 6 dB a division is 4 px
local ZERO = 21              -- 0 dB, in px under the graph's top: the pines of a flat curve clear two rows of values
UI.KNOB_Y = 57
UI.STRIP = { freq = 8, q = 25, gain = 39, tilt = 53, vol = 67 }

-- the pines: where they stand (Hz) and how tall they are; a fixed little forest across the band
local PINES = { { 26, 6 }, { 42, 4 }, { 68, 7 }, { 150, 5 }, { 330, 6 }, { 2600, 5 }, { 4400, 7 }, { 9000, 4 }, { 15000, 6 } }

-- cairo's arc joins the pen's last position (e.g. the end of some text) to the
-- circle with a straight line; start the pen on the circle so nothing stray is drawn
function UI.circle(x, y, r)
  screen.move(x + r, y)
  screen.circle(x, y, r)
end

-- L: the lib/longevity_engine module. top: the graph's top row (0 dB sits ZERO px below it)
function UI.new(L, top)
  return setmetatable({
    L = L,
    top = top or 8,
    bottom = 47,
    vis = { freq = L.freq_hz(L.specs.freq.default), osc = 0, level = 0 },
    wind = 0,     -- smoothed output level, for the pines
    moon = 0,     -- smoothed singing energy
    phase = 0,
  }, UI)
end

function UI.x_of(hz)
  local k = math.log(math.max(hz, 20) / 20, 10) / 3
  return X0 + util.clamp(k, 0, 1) * (X1 - X0)
end

function UI:y_of(db)
  return util.clamp(self.top + ZERO - db / DBPP, self.top, self.bottom)
end

-- what the knobs imply with nothing playing: FREQ with the expression, and how hard Q makes it sing
function UI:settle(view)
  local L = self.L
  self.vis.freq = L.freq_hz(view.freq) * 2 ^ ((view.exp or 0) * (view.exp_range or 0))
  local x = (view.q - L.SINGS) / (1 - L.SINGS)
  self.vis.osc = x > 0 and 0.5 * math.sqrt(x) or 0
  self.vis.level = 0
end

-- one frame of motion (the script runs it at 30 fps). snap: jump to the targets, for a still page
function UI:tick(view, snap)
  local k = snap and 1 or nil
  local lvl = 0
  if not view.off and self.vis.level > 0 then
    lvl = util.clamp((20 * math.log(self.vis.level, 10) + 54) / 48, 0, 1)
  end
  self.wind = self.wind + (lvl - self.wind) * (k or 0.2)
  local osc = view.off and 0 or self.vis.osc
  self.moon = self.moon + (osc - self.moon) * (k or 0.3)
  self.phase = self.phase + 0.15 + self.wind * 0.25
end

function UI:singing() return self.moon > 0.03 end

-- top right: the note it sings (a tuner, for playing it as a VCO), else the core's frequency
function UI:draw_status(view)
  local word, lvl
  if view.off then
    word, lvl = view.off_word or 'bypass', 4
  elseif self:singing() then
    word, lvl = self.L.note(self.vis.freq), 15
  else
    word, lvl = self.L.fmt_hz(self.vis.freq), 6
  end
  screen.level(lvl)
  screen.move(127, 6)
  screen.text_right(word)
end

local function pine(x, base, h, sway, lvl)
  x = math.floor(x)
  screen.level(lvl)
  -- trunk, then the boughs: wider towards the ground, the top leaning with the wind
  screen.move(x + 0.5, base)
  screen.line(x + 0.5, base - 2)
  screen.stroke()
  for i = 1, h - 1 do
    local y = base - 1 - i
    local hw = math.floor((h - i) / 2)
    local dx = math.floor(sway * i / h + 0.5)
    screen.move(x - hw + dx, y + 0.5)
    screen.line(x + hw + 1 + dx, y + 0.5)
  end
  screen.stroke()
end

function UI:draw_graph(view)
  local L, top, bottom = self.L, self.top, self.bottom
  local off = view.off
  local v = { fc = self.vis.freq, q = view.q, gain = view.gain, tilt = view.tilt, vol = view.vol }
  local y0 = top + ZERO

  -- the frame: baseline with decade markers, 0 dB dotted, 6 dB ticks up the left edge
  screen.level(2)
  screen.move(X0, bottom + 0.5)
  screen.line(X1 + 1, bottom + 0.5)
  screen.stroke()
  screen.level(4)
  for _, hz in ipairs({ 100, 1000, 10000 }) do
    local x = math.floor(UI.x_of(hz)) + 0.5
    screen.move(x, bottom + 1)
    screen.line(x, bottom + 3)
  end
  screen.stroke()
  screen.level(1)
  for x = X0, X1, 3 do screen.pixel(x, y0) end
  for y = y0 % 4, bottom, 4 do if y >= top then screen.pixel(0, y) end end
  screen.fill()

  -- the curve (flat when bypassed: that's the true bypass)
  local ys = {}
  local db = L.response(v)
  for x = X0, X1 do
    ys[x] = off and y0 or self:y_of(db(20 * 1000 ^ ((x - X0) / (X1 - X0))))
  end
  -- the hillside under it, faintly hatched
  screen.level(1)
  for x = X0 + 2, X1, 4 do
    if ys[x] < bottom - 2 then
      screen.move(x + 0.5, ys[x] + 2)
      screen.line(x + 0.5, bottom)
    end
  end
  screen.stroke()
  screen.level(off and 3 or math.floor(9 + self.wind * 6 + 0.5))
  screen.move(X0, ys[X0])
  for x = X0 + 1, X1 do screen.line(x, ys[x]) end
  screen.stroke()

  -- the pines stand on it, and lean in the wind (the output level)
  for i, p in ipairs(PINES) do
    local x = UI.x_of(p[1])
    local base = math.floor(ys[math.floor(x)] or bottom) - 1
    local sway = off and 0 or math.sin(self.phase + i * 1.7) * self.wind * 1.6
    if base - p[2] >= top - 2 then pine(x, base, p[2], sway, off and 2 or 5) end
  end

  -- FREQ: the big knob's pointer under the baseline
  local xf = math.floor(UI.x_of(self.vis.freq))
  screen.level(off and 4 or 15)
  screen.move(xf + 0.5, bottom + 1)
  screen.line(xf + 0.5, bottom + 4)
  screen.stroke()
  screen.pixel(xf - 1, bottom + 3)
  screen.pixel(xf + 1, bottom + 3)
  screen.fill()

  -- the moon: rises beside the peak while the core sings, fuller the harder it sings
  if not off and self:singing() then
    local r = util.clamp(math.floor(1 + self.moon * 6 + 0.5), 1, 4)
    local mx = xf + r + 4
    if mx + r > X1 then mx = xf - r - 4 end
    local my = top + r + 1
    screen.level(15)
    UI.circle(mx, my, r)
    screen.fill()
    local ring = r + 2 + (self.phase * 0.5) % 3
    screen.level(3)
    UI.circle(mx, my, ring)
    screen.stroke()
  end
end

-- a knob of the strip. raw 0..1, r radius; lvl: ring brightness, ptr: pointer brightness
function UI.knob(x, raw, r, lvl, ptr)
  local a = math.pi * 0.75 + raw * math.pi * 1.5
  screen.level(lvl)
  UI.circle(x, UI.KNOB_Y, r)
  screen.stroke()
  screen.level(ptr)
  screen.move(x, UI.KNOB_Y)
  screen.line(x + math.cos(a) * r, UI.KNOB_Y + math.sin(a) * r)
  screen.stroke()
end

-- the expression pedal, seen from the side: heel at x, the toe comes down as it's pressed
function UI.treadle(x, exp, lvl)
  local y = UI.KNOB_Y + 4
  screen.level(math.max(lvl - 4, 1))
  screen.move(x, y + 0.5)
  screen.line(x + 15, y + 0.5)
  screen.stroke()
  screen.level(lvl)
  screen.move(x, y - 1)
  screen.line(x + 15, y - 1 - (1 - exp) * 7)
  screen.stroke()
end

-- the footswitch LED: lit when the effect is on
function UI.led(on)
  UI.circle(124, UI.KNOB_Y, 2)
  if on then
    screen.level(15)
    screen.fill()
  else
    screen.level(3)
    screen.stroke()
  end
end

-- the five panel knobs, FREQ the big one. raw: key -> 0..1; lit: key -> bool; off: dimmed
function UI.draw_panel(raw, lit, off)
  for key, x in pairs(UI.STRIP) do
    local on = lit[key]
    UI.knob(x, raw[key], key == 'freq' and 5 or 4, on and (off and 8 or 12) or 3, on and 15 or 5)
  end
end

return UI
