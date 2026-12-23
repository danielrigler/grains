local T = grains
local Voices, Source, View = T.voices, T.source, T.view
local V, PID, NV, LIVE, KEPT, AUDIO, amp = T.V, T.PID, T.NV, T.LIVE, T.KEPT, T.AUDIO, T.amp
local floor, max, min = math.floor, math.max, math.min
local DIR = AUDIO .. "grains/"
local M = {bend = 0}
local L = {t = 0}
T.live = L

local function level(id) local v = params:get(id) return v <= T.DB_FLOOR and 0 or amp(v) end
local function norm(id) return params:get(id) == 2 and amp(-6) or 0 end
local function stamp(p) return p .. os.date("%y%m%d_%H%M%S") end

local function finish(txt)
  M.state, M.txt, M.wait, T.dirty = txt and "msg", txt, txt and util.time() + 1 or 0, true
end
local function refuse() if not M.state then finish("no free voices") end end

function M.start(fresh)
  if M.state then return end
  if params:get("rec_mode") == 2 then return L.go(fresh) end
  local to = max(T.sel, 1)
  if fresh then to = T.free_slot() end
  if not to then return finish("no free voices") end
  local name = stamp("in_")
  M.target, M.fresh, M.path, M.t0, M.state = to, fresh, DIR .. name .. ".wav", util.time(), "rec"
  M.l, M.r, M.peak, M.tick, M.heard, T.dirty = 0, 0, 0, -1, false, true
  engine.rec_start(name, params:get("rec_max"), amp(params:get("rec_gain")), norm("rec_norm"), params:get("rec_src") - 1, level("rec_mon"))
end

function M.stop()
  if M.state ~= "rec" then return end
  local quiet = M.heard and M.peak < 0.0005
  local bad = quiet or util.time() - M.t0 < 0.3
  engine.rec_stop(bad and 0 or 1)
  if bad then return finish(quiet and "no input" or "too short") end
  M.state, M.wait, T.dirty = "save", util.time() + 10, true
end

function M.meter(l, r) M.l, M.r, M.heard, M.peak, T.dirty = l, r, true, max(M.peak or 0, l, r), true end

local function scan(dir, f)
  local ok, l = pcall(util.scandir, dir)
  if ok and l then for _, e in ipairs(l) do f(e) end end
end

local function unused(prefix)
  local used, gone, dir = {}, {}, norns.state.data
  for i = 1, NV do local f = V[i].file if f then used[f:match("[^/]+$") or f] = true end end
  if M.path then used[M.path:match("[^/]+$")] = true end
  scan(dir, function(e)
    local f = e:sub(-5):lower() == ".pset" and io.open(dir .. e, "r")
    if not f then return end
    for line in f:lines() do for name in line:gmatch("([^/\"%s]+%.[Ww][Aa][Vv])") do used[name] = true end end
    f:close()
  end)
  scan(DIR, function(e) if e:sub(1, #prefix) == prefix and e:sub(-4):lower() == ".wav" and not used[e] then gone[#gone + 1] = e end end)
  return gone
end

function M.clean(prefix, what)
  if M.state or M.bend > 0 then return end
  T.close_menu()
  local n = #unused(prefix)
  if n < 1 then return finish("nothing unused") end
  M.prefix, M.what, M.txt, M.state, M.wait, T.dirty = prefix, what, string.format("delete %d?", n), "confirm", util.time() + 10, true
end

local function place(i, path, fresh)
  if fresh then Source.fresh(i) end
  Source.load(i, path, 3600, 0)
  T.sel = i
end

function M.done(ok)
  if M.state ~= "save" then return end
  if not ok then return finish("write failed") end
  place(M.target, M.path, M.fresh)
  finish()
end

function M.bounced()
  local i = M.to
  M.bend, M.to = 0, nil
  if not i then return end
  if M.new and V[i].file then i = T.free_slot() end
  if not i then return refuse() end
  place(i, M.loop, M.new)
end

function M.bounce(mode)
  if M.bend > 0 then return end
  local to = mode and max(T.sel, 1)
  if mode == "new" then to = T.free_slot() end
  if mode and not to then return refuse() end
  local d, xf, name, now = params:get("bounce_len"), params:get("bounce_xf"), stamp("grains_"), util.time()
  M.bend, M.to, M.new, M.loop, M.b0, M.blen, M.bq, T.dirty = now + d + xf + 10, to, mode == "new", DIR .. name .. ".wav", now, d + xf, 0, true
  engine.bounce(d, name, xf, norm("rec_lnorm"))
end

function M.key(n)
  local s = M.state
  if s == "rec" then M.stop()
  elseif s == "msg" then finish()
  elseif s == "confirm" then
    if n ~= 3 then return finish() end
    local k, gone = 0, unused(M.prefix)
    for _, name in ipairs(gone) do
      if os.remove(DIR .. name) then
        k = k + 1
        print("grains: deleted " .. name)
      end
    end
    Source.forget()
    finish(k .. " deleted")
  end
end

function M.step(now)
  if M.bend > 0 then
    if now >= M.bend then M.bend, M.to, T.dirty = 0, nil, true else
      local q = floor(T.clamp((now - M.b0) / M.blen, 0, 1) * 64)
      if q ~= M.bq then M.bq, T.dirty = q, true end
    end
  end
  local s = M.state
  if s == "rec" then
    if now - M.t0 >= params:get("rec_max") then return M.stop() end
    local t = floor((now - M.t0) * 10)
    if t ~= M.tick then M.tick, T.dirty = t, true end
  elseif s and now >= M.wait then
    finish(s == "save" and "failed" or nil)
  end
end

local function bar(v) return (T.db(max(v, 1e-5)) + 48) / 48 end

function M.draw(now)
  if M.bend > 0 then View.popup(M.bq >= 64 and "saving..." or "recording...", M.bq / 64) end
  local s = M.state
  if s == "rec" then
    View.box(max(M.l, M.r) >= 0.99 and "REC  clip" or "REC", string.format("S%d  %.1fs", M.target, max(M.tick, 0) * 0.1), {bar(M.l), bar(M.r)}, nil, (now - M.t0) / params:get("rec_max"))
  elseif s == "confirm" then
    View.box(M.txt, M.what, nil, "K3 ok    K2 no")
  elseif s then
    View.box(s == "save" and "saving..." or M.txt)
  end
end

function L.input()
  if not L.slot then return end
  for k, v in pairs({gain = amp(params:get("rec_gain")), src = params:get("rec_src") - 1, mon = level("rec_lmon"), pre = params:get("rec_lpre") * 0.01, norm = norm("rec_norm"), rs = params:get("rec_lsrc") - 1}) do T.eng("live_" .. k, v) end
end

function L.freeze()
  if L.slot then T.eng("live_run", V[L.slot].frz and 0 or 1) end
end

local function keep(j)
  V[j].file, V[j].lhead = KEPT, nil
  params:set(PID[j].file, AUDIO, true)
end

function L.start(i)
  local v, j = V[i], L.slot
  local had = v.file ~= nil and v.raw ~= nil and v.pk ~= nil
  if j and j ~= i then keep(j) end
  L.slot = i
  v.file, v.len, v.at, v.tries, v.ndb, T.retune = LIVE, nil, 0, 0, 0, true
  if had then
    L.wf = true
  else
    local raw, pk = {}, {}
    Source.unload(v)
    for c = 0, View.RAW - 1 do raw[c], pk[c] = 0, 0 end
    v.raw, v.pk, v.wgen = raw, pk, nil
    Voices.slide_in(v)
  end
  params:set(PID[i].file, LIVE, true)
  Voices.layout()
  L.input()
  L.freeze()
  engine.live_start(i - 1, params:get("rec_llen"), had and 1 or 0, (v.lo + v.hi) * 0.5, Source.ticket(v))
end

function L.go(fresh)
  local i = max(T.sel, 1)
  if fresh then i = T.free_slot() end
  if not i then return finish("no free voices") end
  if i == L.slot then
    keep(i)
    L.slot = nil
    engine.live_stop()
    return T.say("live off")
  end
  if fresh then Source.fresh(i) end
  L.start(i)
  T.sel = i
  T.say((params:get("rec_lsrc") == 2 and "resample: S" or "live: S") .. i)
end

function L.save()
  local i = T.sel >= 1 and V[T.sel].file == KEPT and T.sel or L.slot
  if not i then return T.say("nothing live") end
  local name = stamp("in_live_")
  L.path = DIR .. name .. ".wav"
  engine.live_save(i - 1, name)
  T.say("saving...")
end

function L.saved(i, ok)
  T.say(ok and "saved" or "save failed")
  local v = V[i]
  if ok and v.file == KEPT then
    v.file, v.len, v.at = L.path, 3600, 0
    params:set(PID[i].file, L.path, true)
  end
end

function L.column(i, c, pk)
  local v = V[i]
  if i == L.slot and v.pk then v.pk[c], v.lhead, L.wf, v.dirty = max(pk, 0), (c + 1) % View.RAW, true, true end
end

function L.tick(now)
  if not (L.wf and L.slot and now - L.t >= 0.25) then return end
  local v, mx = V[L.slot], 0.002
  local pk, raw = v.pk, v.raw
  if pk and raw then
    for c = 0, View.RAW - 1 do mx = max(mx, pk[c]) end
    for c = 0, View.RAW - 1 do raw[c] = math.sqrt(pk[c] / mx) end
  end
  L.wf, L.t, v.wgen, v.dirty = false, now, nil, true
end

return M
