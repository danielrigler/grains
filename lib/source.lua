local T = grains
local Undo, Tape, Voices, View, Morph = T.undo, T.tape, T.voices, T.view, T.morph
local V, PID, NV, AUDIO = T.V, T.PID, T.NV, T.AUDIO
local clamp, floor, random, min, max = T.clamp, math.floor, math.random, math.min, math.max
local M = {pending = {}}
local list, scanned, scanning, waiting, serial = {}, nil, false, nil, 0

function M.ticket(v) serial = serial + 1 v.req = serial return serial end
local function owner(id) for i = 1, NV do if V[i].req == id then return i end end end

function M.unload(v)
  v.xf, v.raw, v.pk, v.lhead, v.nf, v.pw, v.ndb, T.dirty = nil, nil, nil, nil, nil, nil, 0, true
  for L = 1, T.NL do v.pos[L] = 0 end
end

function M.load(i, path, len, at, retry)
  if path == T.LIVE then return T.live.start(i) elseif path == T.KEPT then return end
  local v = V[i]
  if T.live.slot == i then T.live.slot = nil end
  if not retry then v.tries = 0 end
  v.file, v.len, v.at = path, len or params:get("chunk"), at or 0
  M.unload(v)
  params:set(PID[i].file, path, true)
  Voices.layout()
  engine.read(i - 1, path, v.len, at and 0 or 1, at or 0, M.ticket(v))
end

local function clear(i)
  local v = V[i]
  if T.live.slot == i then T.live.slot = nil end
  M.pending[i], v.file, v.len, v.at, v.pin, v.tries, v.mute, v.req = nil, nil, nil, 0, nil, 0, nil, nil
  M.unload(v)
  params:set(PID[i].file, AUDIO, true)
  engine.clear(i - 1)
end

local function batch(f)
  T.busy = true
  local r = f()
  T.busy = false
  Voices.layout()
  return r
end

local function count()
  local n = 0
  for i = 1, NV do if V[i].file then n = n + 1 end end
  return n
end

function M.fit()
  local share = T.RAM // max(count(), 1)
  for j = 1, NV do
    local v, p = V[j], PID[j]
    local cap = share // (v.ch or 2)
    if v.nf and v.nf > cap * 1.01 and v.file ~= T.LIVE and v.file ~= T.KEPT then
      local s = v.at + params:get(p.bstart) * v.dur / 100
      local e, d = s + params:get(p.bwidth) * v.dur / 100, v.dur * cap / v.nf
      M.load(j, v.file, d, clamp((s + e - d) / 2, v.at, v.at + v.dur - d))
      v.pw = {s, e}
    end
  end
end

function M.length(v)
  local s, m = v < 60 and string.format("%.1f s", v) or M.mmss(v), T.RAM / 48000 / max(count(), 1)
  return v < 1 and string.format("%d ms", floor(v * 1000 + 0.5)) or v > m / 2 and s .. " (" .. M.mmss(m / 2) .. "/" .. M.mmss(min(v, m)) .. ")" or s
end
function M.mmss(v) v = floor(v + 0.5) return string.format("%d:%02d", floor(v / 60), v % 60) end

function M.flush()
  batch(function()
    for i, path in pairs(M.pending) do
      M.pending[i] = nil
      if path:sub(-1) == "/" then
        if V[i].file then clear(i) end
      elseif path ~= V[i].file then
        M.load(i, path)
      end
    end
  end)
end

function M.restore(vs)
  batch(function()
    for i = 1, NV do
      local s, v = vs[i], V[i]
      M.pending[i] = nil
      if not s.f then
        if v.file then clear(i) end
      elseif s.f ~= v.file or s.len ~= v.len or math.abs(s.at - v.at) > 1e-3 then
        M.load(i, s.f, s.len, s.at)
      end
    end
  end)
end

function M.failed(id)
  local i = owner(id)
  if not i then return end
  local v = V[i]
  v.tries = v.tries + 1
  if v.tries > 8 or #list == 0 then v.xf, v.raw = nil, false return end
  local pool = {}
  for _, f in ipairs(list) do if f ~= v.file then pool[#pool + 1] = f end end
  if #pool == 0 then pool = list end
  M.load(i, pool[random(#pool)], nil, nil, true)
end

function M.loaded(a)
  local i = owner(a[1])
  if not i then return end
  local raw, pk, mx, N, v = {}, {}, 0, View.RAW, V[i]
  for c = 0, N - 1 do
    pk[c] = a[c + 2] or 0
    mx = max(mx, pk[c])
  end
  for c = 0, N - 1 do raw[c] = mx > 0 and math.sqrt(pk[c] / mx) or 0 end
  v.pk, v.ndb, T.retune = pk, v.file ~= T.LIVE and clamp(-T.db(max(mx, 1e-4)), -12, 15) or 0, true
  v.at = max(a[N + 2] or 0, 0)
  v.raw, v.wgen, v.nf, v.dur, v.ch = raw, nil, a[N + 3], a[N + 4], a[N + 5]
  if v.file then Voices.slide_in(v) end
  if v.pw and v.nf then
    local w = min((v.pw[2] - v.pw[1]) / v.dur, 1)
    params:set(PID[i].bstart, clamp((v.pw[1] - v.at) / v.dur, 0, 1 - w) * 100)
    params:set(PID[i].bwidth, w * 100)
    v.pw = nil
  end
  M.fit()
end

function M.fresh(i)
  local p = PID[i]
  params:set(p.vol, T.VOL_DEF) params:set(p.tune, 0) params:set(p.bstart, 0) params:set(p.bwidth, 100)
end

local MOVE = {"file", "bstart", "bwidth", "vol", "tune"}

local function move(src, dst)
  local ps, pd = PID[src], PID[dst]
  V[dst], V[src] = V[src], T.voice()
  engine.move(src - 1, dst - 1)
  if T.live.slot == src then T.live.slot = dst end
  local blank = {file = AUDIO, bstart = 0, bwidth = 100, vol = T.VOL_DEF, tune = 0}
  for _, k in ipairs(MOVE) do
    params:set(pd[k], params:get(ps[k]), true)
    params:set(ps[k], blank[k], true)
  end
  for _, k in ipairs({"freeze", "lock_v"}) do
    params:set(k .. dst, params:get(k .. src), true)
    params:set(k .. src, 0, true)
  end
  Voices.move(src, dst)
  Voices.freezes()
  Voices.locks()
  for _, k in ipairs(MOVE) do if k ~= "file" then Morph.move(ps[k], pd[k]) end end
  if T.sel == src then T.sel = dst end
  if V[dst].raw then Voices.slide_in(V[dst]) end
  T.redeal = true
end

local function locked(i) return V[i].file ~= nil and (V[i].lck or T.live.slot == i) end

function M.locked()
  local n = 0
  for i = 1, NV do if locked(i) then n = n + 1 end end
  return n
end

local function keep_for(n)
  local nlk, keep = M.locked(), {}
  n = max(n, nlk)
  local room = n - nlk
  for i = 1, NV do
    if locked(i) then keep[#keep + 1] = i elseif V[i].file and room > 0 then keep[#keep + 1], room = i, room - 1 end
  end
  return keep, n
end

local function compact(keep)
  local survive = {}
  for _, i in ipairs(keep) do survive[i] = true end
  for i = 1, NV do if V[i].file and not survive[i] then clear(i) end end
  for k, i in ipairs(keep) do if i ~= k then move(i, k) end end
end

function M.clear_all()
  for i = 1, NV do
    clear(i)
    params:set(PID[i].vol, T.VOL_DEF)
    params:set("lock_v" .. i, 0, true)
    params:set("freeze" .. i, 0, true)
  end
  Voices.locks()
  Voices.freezes()
  Voices.layout()
end

local function pool(roll)
  local used, out = {}, {}
  for i = 1, NV do
    local f = V[i].file
    if f and not (roll and roll[i]) then used[f] = true end
  end
  for _, f in ipairs(list) do if not used[f] then out[#out + 1] = f end end
  return #out > 0 and out or list
end

local function folder()
  local d = params:get("source")
  if not d or d == "" or d == "-" then return AUDIO end
  return d:sub(-1) == "/" and d or d:match("^(.*/)") or AUDIO
end

function M.browse(dir)
  local D = _path.dust
  dir = dir or folder()
  if dir:sub(1, #D) ~= D then dir = AUDIO end
  local rel = dir == D and "dust/" or dir:sub(#D + 1)
  local items = {"> use " .. (#rel > 20 and ".." .. rel:sub(-18) or rel)}
  if dir ~= D then items[2] = "../" end
  for _, e in ipairs(util.scandir(dir)) do
    if e:sub(-1) ~= "/" then break end
    items[#items + 1] = e
  end
  require("listselect").enter(items, function(s)
    if s == items[1] then params:set("source", dir)
    elseif s == "../" then M.browse(dir:match("^(.*/)[^/]+/$"))
    elseif s ~= "cancel" then M.browse(dir .. s) end
  end)
end

function M.forget() scanned = nil end

function M.scan(after)
  local dir = folder()
  if dir == scanned then return #list > 0 end
  waiting = after or waiting
  if scanning then return nil end
  scanning = true
  Tape.scan(dir, 2000, 6, function(l, capped, deep)
    scanning = false
    if T.dead then return end
    list = l
    print(string.format("grains: %d sample%s in %s%s", #l, #l == 1 and "" or "s", dir,
      capped and " (capped at 2000 -- point SOURCE at a subfolder to reach the rest)" or deep and " (stopped at 6 folders deep)" or ""))
    scanned = #l > 0 and dir or nil
    local f = waiting
    waiting = nil
    if f then f(#l > 0) end
  end)
end

function M.load_n(n, keep_vol)
  local keep, want = keep_for(clamp(floor(n), 1, NV))
  T.busy = true
  compact(keep)
  T.busy = false
  local slots, target = {}, {}
  for i = 1, want do if not locked(i) then slots[#slots + 1], target[i] = i, true end end
  if not keep_vol then for _, i in ipairs(slots) do params:set(PID[i].vol, T.VOL_DEF) end end
  if #slots < 1 then return Voices.layout() end
  for _, i in ipairs(slots) do M.unload(V[i]) end
  redraw()
  local function go(ok)
    batch(function()
      local pick = ok and Tape.pick(pool(target), #slots)
      for k, i in ipairs(slots) do if not ok then clear(i) elseif pick[k] then M.load(i, pick[k]) end end
    end)
  end
  local ok = M.scan(go)
  if ok ~= nil then go(ok) end
end

function M.reload()
  Undo.mark()
  M.load_n(T.n < 1 and 4 or T.n, true)
end

function M.reslice()
  batch(function() for i = 1, NV do if V[i].file and not locked(i) then M.load(i, V[i].file) end end end)
end

local function set_count(n)
  n = max(clamp(floor(n), 1, NV), M.locked())
  local cur = T.files()
  if n == cur then return end
  if n < cur then return batch(function() compact((keep_for(n))) end) end
  local slots = {}
  for i = 1, n do if not V[i].file then slots[#slots + 1] = i end end
  if #slots > 0 and not M.scan(function(ok) if ok then set_count(n) end end) then return end
  batch(function()
    local pick = Tape.pick(pool(), #slots)
    for k, i in ipairs(slots) do
      if pick[k] then
        params:set(PID[i].vol, T.VOL_DEF)
        params:set(PID[i].tune, 0)
        M.load(i, pick[k])
      end
    end
  end)
end

function M.nudge(step)
  local cur = T.files()
  if cur < 1 and step < 0 then return end
  local want = clamp(cur + step, 1, NV)
  if want == cur then return end
  Undo.mark("voices")
  set_count(want)
end

return M
