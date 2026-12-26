--
--
--
--          grains v0.73
--           @dddstudio
--
--
--
-- K1+E1 Density
-- E1 Master Volume
-- K2/K3 Navigate Voices
-- E2/E3 Set Boundaries
-- K1+K2 Load Random
-- K1+K3 Randomize
-- K2+K3 Lock Selected Voice
-- K2+K3 hold: Undo
-- K1+K2+K3 hold: Redo
-- K2+E1 Shuffle Volumes
-- K2+E2 Selected Volume
-- K2+E3 Other Volumes
-- K3+E1 Shuffle Pitches
-- K3+E2 Selected Pitch
-- K3+E3 Other Pitches
-- K1+E2 Add/Remove Layers
-- K1+E3 Add/Remove Voices
-- K1+K3+E1 Tuning
-- K1+K3+E2 Energy
-- K1+K3+E3 Pitch Change
-- K1+K2+K3+E1 Scale
-- K1+K2+K3+E2 Voice Spread
-- K1+K2+K3+E3 Layer Spread
-- K1+K2+K3 Reseed Voices
-- K2+K3+E1/E2/E3 Effect Mix
-- K1+K2+E1 Tilt EQ
-- K1+K2+E2 HPF
-- K1+K2+E3 LPF
-- K1 hold: Morph Toggle
-- K2 hold: Record to Voice
-- K3 hold: Record to New Voice
-- K1+K2 hold: Freeze Voice
-- K1+K3 hold: Freeze All
--
-- GRID rows 1-6: voices
-- press: move section
-- hold+press: set section
-- hold: grab moving section
-- rows 7-8: up/down
-- 1-11: reverb delay shimmer
-- dimension chorus vibe wobble
-- crush spiral sub glitch
-- 12: region lfo depth
-- 13: volume lfo depth
-- 14: reseed/randomize
-- 15: volume, 16: density
-- both keys: reset/off
-- reverb both keys: freeze
-- hold row +15: vol +16: lock/frz
--
-- Based on Graintopia by
-- @infinitedigits

engine.name = nil
local T = include "lib/core"
for _, m in ipairs({"installer", "pit", "scale", "shuffle", "morph", "sync", "view", "icons", "keys", "undo", "tape", "dice", {"grid", "gridui"}, "prog", "voices", "source", "rec", "roll", "store", "fxmenu", "params", "control"}) do
  local name, file = m, m
  if type(m) == "table" then name, file = m[1], m[2] end
  T[name] = include("lib/" .. file)
end
if T.installer.ok then engine.name = "grains" end

local V, NV, pop, Installer, View, Voices, Source, Rec, Live, Roll, Sync, Icons = T.V, T.NV, T.pop, T.installer, T.view, T.voices, T.source, T.rec, T.live, T.roll, T.sync, T.icons
local floor, POP = math.floor, 0.5
local vol, timer, menu, over, restore = {t = 0}, nil, false, true, {}

function T.volume(f) vol.f, vol.t = f, util.time() end

function redraw(now)
  if Installer.busy() then return Installer.draw() end
  now = now or util.time()
  screen.clear()
  if View.draw(V, T.sel, T.blink, now) then T.dirty = true end
  if T.n < 1 then View.notice("no audio loaded", "K1+K2 or load from the MENU", "or hold K3 to record input") end
  local loud, none, show = vol.f and now - vol.t < POP, T.n >= 1 and T.dens:get() < 1 and not Rec.state and Rec.bend <= 0, pop.kind and now - pop.t < POP
  over = T.n < 1 or none or show or T.stale or Rec.state or Rec.bend > 0
  if loud then View.volume(vol.f) elseif T.morphing then View.morph(T.morph.pos) end
  if loud or not T.morphing then View.icons(Icons) end
  if none then View.box("no layers", nil, nil, "turn K1+E1 up") end
  if show then
    if pop.kind == "fx" then View.popup(pop.txt)
    elseif pop.kind == "tilt" then View.tilt(params:get("tilt"))
    elseif pop.kind == "hpf" then View.highpass(params:get("vhpf"))
    else View.lowpass(params:get("cutoff"), params:get("res") * 0.01) end
  end
  Rec.draw(now)
  if T.stale then View.box("engine updated", nil, nil, "SYSTEM > RESTART") end
  screen.update()
end

local function frame()
  if T.dead then return end
  local now, up = util.time(), T.menu()
  if next(Source.pending) then Source.flush() end
  T.tick = T.tick + 1
  local n = T.tick
  if n % T.FPS == 0 then T.store.settings() end
  if n == T.FPS * 10 and params:get("auto_update") == 2 then Installer.check() end
  Sync.ptick(now)
  if n % 2 == 0 then
    Sync.tick(now)
    T.prog.tick(now)
    if n % 4 == 2 then Roll.step(now) end
    Voices.step(now, n % 4 == 0)
    Roll.pitch(now)
    T.grid.tick(now)
  end
  T.flush()
  T.keys.tick(now)
  if Icons.tick(now) then T.dirty = true end
  T.fxmenu.tick(now)
  Live.tick(now)
  if T.frozen then
    T.blink_n = T.blink_n + 1
    if T.blink_n >= 24 then T.blink_n, T.blink, T.dirty = 0, not T.blink, true end
  end
  if pop.kind and now - pop.t >= POP then pop.kind, T.dirty = nil, true end
  if vol.f and now - vol.t >= POP then vol.f, T.dirty = nil, true end
  Rec.step(now)
  if T.stale and now >= T.stale then T.stale, T.dirty = nil, true end
  if Installer.busy() then T.dirty = true end
  if up ~= menu then
    menu, T.dirty = up, true
    engine.report_rate(up and 2 or 30)
  end
  if up then return end
  local part = false
  for i = 1, T.n do
    local v = V[i]
    if v.moved and n % 2 == 0 then v.moved, v.dirty = false, true end
    part = part or v.dirty
  end
  if T.dirty or part and over then
    T.dirty = false
    redraw(now)
  elseif part then
    View.draw(V, T.sel, T.blink, now, true)
    screen.update()
  end
end

local handlers = {
  ["/grains/state"] = function(a)
    local st, CW = a[1], View.CW
    for i = 1, T.n do
      local v = V[i]
      local pos, pc, base, on = v.pos, v.pc, (i - 1) * st + 1, v.on
      for L = 1, v.nl do
        local p = a[base + L] or 0
        pos[L] = p
        if on then
          local k = floor(p * CW)
          if pc[L] ~= k then pc[L], v.moved = k, true end
        end
      end
    end
  end,
  ["/grains/live"] = function(a) Live.column(a[1] + 1, a[2], a[3]) end,
  ["/grains/waveform"] = function(a) Source.loaded(a) end,
  ["/grains/fail"] = function(a) Source.failed(a[1]) end,
  ["/grains/bounce"] = Rec.bounced,
  ["/grains/rec_level"] = function(a) Rec.meter(a[1], a[2]) end,
  ["/grains/rec_done"] = function(a) Rec.done(a[1] > 0) end,
  ["/grains/live_saved"] = function(a) Live.saved(a[1] + 1, a[2] > 0) end,
  ["/grains/hello"] = function(a)
    if a[1] <= 0 then return end
    T.stale = util.time() + 12
    print("grains: engine changed since norns started, use SYSTEM > RESTART")
  end}

function key(n, z)
  T.dirty = true
  if Installer.busy() then Installer.key(n, z) return redraw() end
  if z == 1 then T.stale = nil end
  T.control.key(n, z)
end

function enc(n, d) if not Installer.busy() then T.control.enc(n, d) end end

local function idle()
  timer = metro.init(function() redraw() end, 0.1)
  timer:start()
end

function init()
  if Installer.ok and not engine.geom then Installer.restart() Installer.ok = false end
  if not Installer.ok then return idle() end
  for _, id in ipairs({"rev_eng_input", "reverb", "monitor_level"}) do if params.lookup[id] then restore[id] = params:get(id) end end
  T.sysrev = restore.reverb
  params:set("monitor_level", -math.huge)
  if T.sysrev then params:set("reverb", 1) end
  math.randomseed(floor(util.time() * 1000) % 1000000)
  for i = 1, NV do V[i] = T.voice() end
  View.init()
  Voices.reroll(true)
  local first, last = T.params.setup()
  osc.event = function(path, args) local h = handlers[path] if h then h(args) T.dirty = T.dirty or path ~= "/grains/state" and path ~= "/grains/live" end end
  Sync.set_rate(T.FPS / 2, T.FPS)
  params:set("lseed", math.random(9999))
  params:set("morph_seed", math.random(9999))
  params:bang()
  T.store.init(first, last)
  T.fxmenu.tick(util.time())
  Voices.layout()
  T.control.init(first, last)
  Voices.push_all()
  Voices.retune()
  T.flush()
  T.redeal = true
  engine.report_rate(30)
  engine.hello()
  timer = metro.init(frame, 1 / T.FPS)
  timer:start()
end

function cleanup()
  T.dead = true
  if timer then timer:stop() end
  clock.tempo_change_handler, osc.event = nil, nil
  if not Installer.ok then return end
  T.grid.cleanup()
  for id, v in pairs(restore) do params:set(id, v) end
  T.store.settings()
end
