local T = grains
local Sync, Scale, Shuffle, Morph, View, Grid, Prog = T.sync, T.scale, T.shuffle, T.morph, T.view, T.grid, T.prog
local V, PID, G, NV, NL = T.V, T.PID, T.G, T.NV, T.NL
local LR, MD, PQ, SEEDS, SPAN = T.LR, T.MD, T.PQ, T.SEEDS, T.pit.SPAN
local put, flush, rows, amp, ratio, clamp = T.put, T.flush, T.rows, T.amp, T.ratio, T.clamp
local floor, abs, random, min, max = math.floor, math.abs, math.random, math.min, math.max
local LPF_OFF, DB_FLOOR, REF, RATE_OFF, K = T.LPF_OFF, T.DB_FLOOR, T.LEVEL_REF, T.RATE_OFF, T.GLIDE_K
local XF_EASE, TOUCH = 0.49, 1.5
local M = {}
local lm, le

M.VP = {
  {"revprob", "reverse", function(v) return v * 0.01 * T.amt end},
  {"rateSlew", "rateslew"},
  {"panwidth", "panwidth", function(v) return v * 0.01 end},
  {"panmode", "panmode", function(v) return v - 1 end},
  {"res", "res", function(v, own) return T.late and not own and 0.7 or (100 - v) * 0.007 end},
  {"hpf", "vhpf", function(v, own) return T.late and not own and 20 or v end}
}
M.SCALARS = {"tuning", "scale", "spread", "variance", "motionrate", "pitchrate", "cutoff", "ampfloor"}
for k = 1, 5 do
  M.VP[#M.VP + 1] = {"weight" .. k, "weight" .. k}
  M.VP[#M.VP + 1] = {"lamp" .. k, "vdb" .. k, amp}
  M.SCALARS[#M.SCALARS + 1] = MD[k]
end
M.IDS = {table.unpack(M.SCALARS)}
for _, p in ipairs(M.VP) do M.IDS[#M.IDS + 1] = p[2] end

local TRIM, THR = {}, {}
for n = 1, NL do TRIM[n] = -10 * math.log(n, 10) end
for i = 1, NV do
  THR[i] = {}
  for k = 1, 5 do THR[i][k] = (k * 0.6 + (i - 1) * 0.618034 % 1 * 0.2) % 1 end
end

function M.push(p)
  local id, f, g = p[2], p[3], params:get(p[2])
  for i = 1, NV do
    local h = V[i].ovr
    local x = h and h[id]
    local own = x ~= nil and x ~= g
    if x == nil then x = g end
    put(i, p[1], f and f(x, own) or x)
  end
end

function M.lag()
  local lag = Sync.vlag()
  for i = 1, NV do put(i, "vampLag", lag) end
end

function M.push_all()
  for _, p in ipairs(M.VP) do M.push(p) end
  M.lag()
end

function M.release(id)
  for i = 1, NV do
    local h = V[i].ovr
    if h and h[id] ~= nil then
      h[id] = nil
      if next(h) == nil then V[i].ovr = nil end
    end
  end
end

function M.hold_locked()
  for i = 1, NV do
    local v = V[i]
    if v.lck then
      v.ovr = v.ovr or {}
      for _, id in ipairs(M.IDS) do if v.ovr[id] == nil then v.ovr[id] = params:get(id) end end
    end
  end
end

local function anchor(v)
  local w = v.hi - v.lo
  v.off, v.wide = (v.rlo + v.rhi - v.lo - v.hi) * 0.5, w > 1e-4 and (v.rhi - v.rlo) / w or 1
end

function M.freezes()
  local all, any = params:get("freeze_all") == 1, false
  for i = 1, NV do
    local f, v = all or params:get("freeze" .. i) == 1, V[i]
    if f and v.p2 then v.pit:bake(v.p2, le or 0) v.p2 = nil end
    if f and not v.frz and v.rlo then anchor(v) end
    v.frz, any = f, any or f
  end
  T.frozen = any
  T.live.freeze()
  if not any then T.blink, T.blink_n = false, 0 end
  T.retune, T.dirty = true, true
end

function M.locks()
  for i = 1, NV do
    local v = V[i]
    v.lck = params:get("lock_v" .. i) == 1
    if not v.lck then v.ovr = nil end
  end
  M.push_all()
  T.retune, T.dirty = true, true
end

local function ov(h, id)
  local x = h and h[id]
  if x == nil then x = G[id] end
  return x
end

local function volumes()
  local nva = T.n
  if Sync.vdirty then
    Sync.vdirty = false
    local n, c = 0, 0
    for i = 1, nva do if V[i].on then n = n + 1 end end
    for i = 1, NV do
      local v = V[i]
      if i <= nva and v.on then v.vph, c = c / max(n, 1), c + 1 else v.vph = 0 end
    end
  end
  if Sync.vlagdirty then Sync.vlagdirty = false M.lag() end
  local n, sa, sg = 0, 0, 0
  for i = 1, nva do
    local v = V[i]
    local b = v.vbase
    if b and b > -99 then
      local d = v.frz and v.vd or Sync.vdb(i, v.vph or 0)
      local a = amp(b)
      v.va, v.vg, v.vd = a, amp(d), d
      if not v.frz then n, sa, sg = n + 1, sa + a, sg + a * v.vg end
    else
      v.va = nil
    end
  end
  local k = n > 1 and sg > 1e-12 and sa / sg or 1
  local show = Sync.vshow
  local kdb, wr, sc = show and k ~= 1 and T.db(k) or 0, View.ROWS, 1 / (Shuffle.VOL_MAX_DB - DB_FLOOR)
  Sync.vshow = false
  for i = 1, nva do
    local v = V[i]
    if v.va then
      local a = min(v.va * v.vg * (v.frz and 1 or k), 1.9953)
      put(i, "vamp", a, a * 0.004 + 1e-6)
      if show then
        local f = clamp((v.volb or 0) + (v.vd + (v.frz and 0 or kdb)) * sc, 0, 1)
        if not v.volf or floor(f * wr + 0.5) ~= floor(v.volf * wr + 0.5) then v.dirty = true end
        v.volf = f
      end
    elseif v.vbase then
      put(i, "vamp", 0)
    end
  end
end
Sync.vpush = volumes

function M.steps(i)
  local v = V[i]
  local d, dg, sc = v.pd, v.dg, v.psc
  for k = 1, 5 do put(i, PQ[k], d == 0 and 1 or ratio(clamp(Scale.pitch(dg[k] + d, sc) - Scale.pitch(dg[k], sc), -24, 24))) end
end

function M.pitch_mark(v, pf)
  local P = View.PHALF
  if floor(pf * P + 0.5) ~= floor(v.pitchf * P + 0.5) then v.dirty = true end
  v.pitchf = pf
end
local function show_pitch(v, st)
  v.pst = st
  M.pitch_mark(v, clamp((v.pb + st) / Shuffle.PITCH_HI, -1, 1))
end

function Sync.ppush()
  if Sync.plagdirty then
    Sync.plagdirty = false
    local lag = Sync.plag()
    for i = 1, NV do put(i, "plag", lag) end
  end
  for i = 1, T.n do
    local v = V[i]
    if v.on and not v.frz then
      local x = Sync.pval(i, T.n)
      if Sync.psm then
        put(i, "pm", ratio(x), 5e-5)
        show_pitch(v, x)
      elseif x ~= v.pd then
        v.pd = x
        M.steps(i)
        show_pitch(v, Scale.pitch(v.dg[1] + x, v.psc) - Scale.pitch(v.dg[1], v.psc))
      end
    end
  end
end

local function ladder(t, tun, fifth, thr)
  local n, q = abs(t), t < 0 and 5 or 7
  local x = n * T.amt
  if x >= n then return t end
  local b = (t < 0 and -tun or tun) % 12
  local o = (x - b) // 12 * 12 + b
  local lo, hi = o, o + 12
  if fifth then
    if x - o >= q then lo = o + q else hi = o + q end
  end
  lo, hi = max(lo, 0), min(hi, n)
  local r = x - lo > thr * (hi - lo) and hi or lo
  return t < 0 and -r or r
end

local function retune()
  T.retune, T.dirty = false, true
  local lsp, vrange, pg, late = G.lspread * 0.01, Shuffle.VOL_MAX_DB - DB_FLOOR, T.roll.glide, T.late
  for i = 1, T.n do
    local v, pid = V[i], PID[i]
    local s, h, frz = v.seed, v.ovr, v.frz
    local ivol, itune = pid.volp:get(), pid.tunep:get()
    v.volb = clamp((ivol - DB_FLOOR) / vrange, 0, 1)
    if not Sync.von or not v.volf then v.volf = v.volb end
    v.pbt = itune * T.amt
    v.pb = pg and v.pb0 and v.pb0 + (v.pbt - v.pb0) * pg.e or v.pbt
    local var, sc = ov(h, "variance") * 0.01, ov(h, "scale")
    if not frz then v.cdeg = Prog.deg end
    local cd, cs = Prog.shift(v.cdeg or 1, sc)
    local fifth = Scale.fifth(sc)
    local deg = Scale.round(s.tune * ov(h, "spread") * 0.02 * Scale.size(sc)) + Scale.near(itune, sc) + cd
    local tun, th, dg, lt, lf = ov(h, "tuning") + cs, THR[i], v.dg, v.lt, pg and v.lf
    local root = cd == 0 and tun or tun + Scale.pitch(cd, sc)
    for k = 1, 5 do
      dg[k] = deg + Scale.round(Scale.steps(ov(h, MD[k]), sc) * lsp)
      local st = ladder(tun + Scale.pitch(dg[k], sc), root, fifth, th[k])
      lt[k] = st
      put(i, LR[k], ratio(lf and lf[k] + (st - lf[k]) * pg.e or st))
    end
    v.psc = sc
    if v.pd ~= 0 then
      M.steps(i)
      v.pst = Scale.pitch(dg[1] + v.pd, sc) - Scale.pitch(dg[1], sc)
    end
    v.pitchf = clamp((v.pb + v.pst) / Shuffle.PITCH_HI, -1, 1)
    local emod, mr, pr, cut = 2 ^ (s.mr * var * 1.3), ov(h, "motionrate"), ov(h, "pitchrate"), ov(h, "cutoff")
    v.mr = (frz or mr <= RATE_OFF) and 0 or clamp(mr * emod, 0.02, 12)
    put(i, "mrate", v.mr)
    put(i, "prate", (frz or pr <= RATE_OFF) and 0 or clamp(pr * emod, 0.02, 12))
    local c = cut >= LPF_OFF - 1 and LPF_OFF or clamp(cut * 2 ^ (s.cut * var * 2.6), 90, LPF_OFF)
    put(i, "cutoff", late and c >= G.cutoff and LPF_OFF or c)
    v.vbase = ivol <= -59.5 and -100 or clamp(REF + ivol + (TRIM[v.act] or 0) + s.lvl * var * 7 + (G.src_norm == 2 and v.ndb or 0), -100, REF + 26)
    if not Sync.von then put(i, "vamp", amp(v.vbase)) end
    v.mute = ivol <= -59.5
    put(i, "ampfloor", clamp(ov(h, "ampfloor") * 0.01 + s.floor * var * 0.35, 0, 1))
  end
  if Sync.von then volumes() end
end
M.retune = retune

local lord, ln, lkey, tmpa, tmpb = {}, 0, nil, {}, {}

local function order_key() return (floor(params:get("lseed")) * 8 + T.n) * 16 + T.cap end

local function build_order()
  local key = order_key()
  if lkey == key then return end
  lkey = key
  local nva, s, v, n = T.n, (floor(params:get("lseed")) * 1103515245 + 12345) % 2147483648, {}, 0
  for i = 1, nva do v[i] = i end
  for _ = 1, T.cap do
    for k = nva, 2, -1 do
      s = (s * 1103515245 + 12345) % 2147483648
      local j = floor(s / 65536) % k + 1
      v[k], v[j] = v[j], v[k]
    end
    for k = 1, nva do n = n + 1 lord[n] = v[k] end
  end
  ln = n
end

function M.get_order()
  build_order()
  return {table.unpack(lord, 1, ln)}
end

function M.set_order(t)
  if #t ~= T.n * T.cap then return end
  for k = 1, #t do lord[k] = t[k] end
  ln, lkey = #t, order_key()
end

local function deal()
  build_order()
  local cap, d0 = T.cap, floor(T.dens:get())
  local d = min(d0, ln)
  local need, pin, free = nil, 0, 0
  for i = 1, T.n do
    local v = V[i]
    if v.lck and v.file then
      if not v.pin then
        v.pin = 0
        for k = 1, d do if lord[k] == i then v.pin = v.pin + 1 end end
      end
      need = need or {}
      need[i] = min(v.pin, cap)
      pin = pin + need[i]
    else
      free = free + cap
    end
  end
  if need then
    d = clamp(d, pin, min(pin + free, ln))
    if d ~= d0 then params:set("density", d, true) end
    local room, nf, nb = d - pin, 0, 0
    for k = 1, ln do
      local x = lord[k]
      local take
      if need[x] then
        take = need[x] > 0
        if take then need[x] = need[x] - 1 end
      else
        take = room > 0
        if take then room = room - 1 end
      end
      if take then nf = nf + 1 tmpa[nf] = x else nb = nb + 1 tmpb[nb] = x end
    end
    for k = 1, nf do lord[k] = tmpa[k] end
    for k = 1, nb do lord[nf + k] = tmpb[k] end
  end
  for i = 1, NV do V[i].act = 0 end
  for k = 1, d do local v = V[lord[k]] v.act = v.act + 1 end
end

function M.nudge_layers(i, step)
  build_order()
  local d, v = min(floor(T.dens:get()), ln), V[i]
  if v.lck and v.file then
    local p0 = min(v.pin or v.act, T.cap)
    local p = clamp(p0 + step, 0, T.cap)
    if p ~= p0 then
      v.pin = p
      params:set("density", d + p - p0)
    end
    return
  end
  local n, dir = 0, step > 0 and 1 or -1
  for _ = 1, abs(step) do
    local edge, at = dir > 0 and d + n + 1 or d - n, nil
    for k = edge, dir > 0 and ln or 1, dir do if lord[k] == i then at = k break end end
    if not at then break end
    local s = at < edge and 1 or -1
    for k = at, edge - s, s do lord[k] = lord[k + s] end
    lord[edge] = i
    n = n + 1
  end
  if n > 0 then params:set("density", d + n * dir) end
end

local tog = {}
function M.populate()
  if not T.redeal then return end
  deal()
  local k, wake = 0, false
  for i = 1, NV do
    local v = V[i]
    local n = v.act
    if v.nl ~= n then
      for L = v.nl + 1, n do
        local a, b = v.pit:window(L)
        v.ts[L], v.te[L], v.ls[L], v.le[L] = a, b, a, b
      end
      v.nl, v.lg = n, v.lg + 1
      if n > 0 then engine.layers(i - 1, n) end
      T.retune, T.dirty = true, true
    end
    local on = n > 0
    if v.on ~= on then
      v.on, Sync.vdirty, T.dirty, k, wake = on, true, true, k + 1, wake or on
      tog[k] = i
    end
  end
  if wake and T.retune then retune() end
  if k > 0 then flush() end
  for j = 1, k do
    local i = tog[j]
    local on = V[i].on
    engine.active(i - 1, on and 1 or 0)
    if on then V[i].lw = {} end
  end
  T.redeal = false
  T.sel = T.n < 1 and 0 or clamp(T.sel, 1, T.n)
end

local trimming
function M.trim(i)
  if trimming then return end
  trimming = true
  local p, v = PID[i], V[i]
  local a, w = p.startp:get(), p.widthp:get()
  if a + w > 100 then
    w = 100 - a
    params:set(p.bwidth, w)
  end
  v.lo, v.hi = a / 100, (a + w) / 100
  local x, y = v.lo, v.hi
  if v.frz and v.rlo then
    local n = min((y - x) * v.wide, 1)
    x = clamp((x + y - n) * 0.5 + v.off, 0, 1 - n)
    y = x + n
    v.pit:carry(v.rlo * SPAN, v.rhi * SPAN, x * SPAN, y * SPAN)
    v.rlo, v.rhi, v.lw = x, y, {}
  end
  if T.glide <= 0 then v.b0, v.b1 = x, y end
  T.dirty, trimming = true, false
end

function M.grab(i)
  local v = V[i]
  v.rt = util.time()
  if not v.rlo or not v.frz and (not Sync.ron or v.rg < 0.001) then return end
  local a, b = v.rlo, v.rhi
  v.rg, trimming = 0, true
  params:set(PID[i].bstart, a * 100)
  params:set(PID[i].bwidth, (b - a) * 100)
  v.lo, v.hi, v.off, v.wide, trimming = a, b, 0, 1, false
  if T.glide <= 0 then v.b0, v.b1 = a, b end
  T.dirty = true
end

local win, wn, wbuf = nil, 0, {}
local function send_win(i) win(i - 1, table.unpack(wbuf, 1, wn)) end

function M.layout()
  if T.busy then return end
  local n = T.files()
  local shown = min(n + 1, NV)
  if M.shown ~= shown then
    M.shown = shown
    for i = 1, NV do params[i <= shown and "show" or "hide"](params, PID[i].file) end
    T.rebuild()
  end
  local cap = T.CAPS[n] or (T.cap > 0 and T.cap) or T.CAPS[1]
  if n == T.n and cap == T.cap then return end
  T.busy = true
  local changed, nm = cap ~= T.cap, max(n, 1) * cap
  T.n, T.cap = n, cap
  win, wn = engine["win" .. cap], cap * 2
  if T.sel > n then T.sel = n end
  Morph.hold(function()
    T.dens.max = nm
    params:set("density", clamp(floor(T.frac * nm + 0.5), 0, nm))
  end)
  for i = 1, NV do
    local v = V[i]
    v.pit:resize(cap * 2, v.lo * SPAN, v.hi * SPAN)
    if v.p2 then v.p2:resize(cap * 2, v.lo * SPAN, v.hi * SPAN) end
    if changed then v.lw = {} end
    v.lc, v.pc, v.nl = {}, {}, 0
  end
  View.set_count(n)
  T.busy, Sync.vdirty = false, true
  engine.geom(cap)
  T.redeal, T.retune, T.dirty = true, true, true
end

local function snap_windows(i, send)
  local v = V[i]
  local lw = v.lw
  for L = 1, T.cap do
    local a, b = v.pit:window(L)
    v.ts[L], v.te[L], lw[L * 2 - 1], lw[L * 2], wbuf[L * 2 - 1], wbuf[L * 2] = a, b, a, b, a, b
  end
  if send then send_win(i) end
end

local sk = 0
function M.slide_in(v)
  local d = random(4)
  v.xx = d == 1 and -View.CW or d == 2 and View.CW or 0
  v.xy = d == 3 and -View.CH or d == 4 and View.CH or 0
  v.xf, M.xf, T.dirty = true, true, true
end

function M.step(now, full)
  if full and Morph.dirty then Morph.apply() end
  if full and lm then
    local x = min((now - lm.t0) / lm.d, 1)
    le = x * x * (3 - 2 * x)
    if x >= 1 then
      lm = nil
      for i = 1, NV do local v = V[i] if v.p2 then v.pit, v.p2 = v.p2, nil end end
    end
  end
  M.populate()
  if T.sglide > 0 and (sk == K or full and T.tick % 8 == 0) then
    T.sglide = T.sglide - 1
    for i = 1, NV do
      local c, t = V[i].seed, V[i].seedT
      for _, f in ipairs(SEEDS) do c[f] = T.sglide == 0 and t[f] or c[f] + (t[f] - c[f]) * sk end
    end
    T.retune = true
  end
  if T.retune then retune() end
  if M.xf then
    M.xf = false
    for i = 1, NV do
      local v = V[i]
      if v.xf then
        local x, y = v.xx * XF_EASE, v.xy * XF_EASE
        v.dirty = true
        if abs(x) < 0.5 and abs(y) < 0.5 then v.xf = nil else v.xx, v.xy, M.xf = x, y, true end
      end
    end
  end
  local gliding, stop = T.glide > 0, T.glide == 1
  if gliding then T.glide, T.dirty = T.glide - 1, true end
  for i = 1, NV do
    local v = V[i]
    if not (v.frz and v.rlo) then
      local a, b, g = v.lo, v.hi, v.rg
      g = (Grid.held(i) or v.rt and now - v.rt < TOUCH) and g * 0.6 or g + (1 - g) * 0.05
      v.rg = g
      if Sync.ron and g > 0.001 and i <= T.n then
        local ma, mb = Sync.region(i, a, b, T.n)
        a, b = a + (ma - a) * g, b + (mb - b) * g
      end
      v.rlo, v.rhi = a, b
    end
    if gliding and not stop then v.b0, v.b1 = v.b0 + (v.rlo - v.b0) * K, v.b1 + (v.rhi - v.b1) * K
    elseif stop or abs(v.b0 - v.rlo) > 0.002 or abs(v.b1 - v.rhi) > 0.002 then v.b0, v.b1, v.dirty = v.rlo, v.rhi, true end
  end
  gliding = T.glide > 0
  if not gliding and not full and not stop then return end
  local CW = View.CW
  for i = 1, T.n do
    local v = V[i]
    if v.on then
      local ts, te, nl, frz = v.ts, v.te, v.act, v.frz
      if full and (not frz or not v.lw[2]) then
        local pit, lw, changed, p2 = v.pit, v.lw, false, v.p2
        if not frz then
          pit:update(v.rlo * SPAN, v.rhi * SPAN, v.mr or 1)
          if p2 then p2:update(v.rlo * SPAN, v.rhi * SPAN, v.mr or 1) end
        end
        for L = 1, nl do
          local a, b = pit:mix(p2, le, L)
          local k = L * 2
          ts[L], te[L], wbuf[k - 1], wbuf[k] = a, b, a, b
          if not lw[k] or abs(a - lw[k - 1]) > 2e-4 or abs(b - lw[k]) > 2e-4 then changed = true end
        end
        if changed then
          for k = 1, nl * 2 do lw[k] = wbuf[k] end
          for L = nl + 1, T.cap do wbuf[L * 2 - 1], wbuf[L * 2] = pit:mix(p2, le, L) end
          send_win(i)
        end
      end
      local ls, le_, lc, moved = v.ls, v.le, v.lc, false
      for L = 1, nl do
        local x0, x1 = ts[L], te[L]
        if gliding then x0, x1 = ls[L] + (x0 - ls[L]) * K, le_[L] + (x1 - le_[L]) * K end
        if ls[L] ~= x0 or le_[L] ~= x1 then ls[L], le_[L], moved = x0, x1, true end
        local c0, c1 = floor(x0 * CW), floor(x1 * CW + 0.999)
        if lc[L * 2 - 1] ~= c0 or lc[L * 2] ~= c1 then lc[L * 2 - 1], lc[L * 2], v.dirty = c0, c1, true end
      end
      if moved then v.lg = v.lg + 1 end
    end
  end
end

local function stratified(n)
  local t = {}
  for i = 1, n do t[i] = clamp(-1 + (i - 0.5) / n * 2 + (random() - 0.5) * (1.8 / n), -1, 1) end
  for i = n, 2, -1 do
    local j = random(i)
    t[i], t[j] = t[j], t[i]
  end
  return t
end

function M.reroll(snap, amt, dur)
  for _, f in ipairs(SEEDS) do
    local vals = stratified(NV)
    for i = 1, NV do
      local v = V[i]
      if not v.lck then
        local x = amt and v.seedT[f] + (vals[i] - v.seedT[f]) * amt or vals[i]
        v.seedT[f] = x
        if snap then v.seed[f] = x end
      end
    end
  end
  T.sglide, sk = snap and 0 or T.GLIDE_N, K
  if dur and dur > 0 and not snap then
    T.sglide = max(floor(dur * 7.5 + 0.5), 1)
    sk = 1 - 0.001 ^ (1 / T.sglide)
    for i = 1, NV do local v = V[i] v.seed.tune = v.seedT.tune end
  end
end

function M.reseed(reorder, dur)
  T.glide = T.GLIDE_N
  local morph = dur and dur > 0
  for i = 1, NV do
    local v = V[i]
    if v.p2 then v.pit:bake(v.p2, le or 0) v.p2 = nil end
  end
  lm, le = morph and {t0 = util.time(), d = dur} or nil, 0
  local held, any = {}, false
  for i = 1, NV do
    held[i] = V[i].frz or V[i].lck
    any = any or held[i]
  end
  if reorder then
    local prev = any and M.get_order()
    params:set("lseed", random(9999))
    build_order()
    if any and #prev == ln and ln > 0 then
      local j, out = 0, {}
      for k = 1, ln do
        if held[prev[k]] then
          out[k] = prev[k]
        else
          repeat j = j + 1 until j > ln or not held[lord[j]]
          out[k] = j <= ln and lord[j] or prev[k]
        end
      end
      for k = 1, ln do lord[k] = out[k] end
    end
  end
  M.populate()
  any = false
  for i = 1, T.n do
    local v = V[i]
    if held[i] then
      any = true
    elseif morph then
      v.p2 = T.pit.new(v.pit.n)
      v.p2:reroll(v.lo * SPAN, v.hi * SPAN)
    else
      v.pit:reroll(v.lo * SPAN, v.hi * SPAN)
      snap_windows(i, v.on)
    end
  end
  M.reroll(false, nil, dur)
  retune()
  if not any then return engine.reseed(-1) end
  for i = 1, T.n do if not held[i] then engine.reseed(i - 1) end end
end

function M.restore(vs)
  M.freezes()
  lm = nil
  for i = 1, NV do
    local v, s = V[i], vs[i]
    local p, sd = v.pit, s.sd
    v.p2 = nil
    v.lck = params:get("lock_v" .. i) == 1
    v.ovr, v.pin = v.lck and s.o or nil, v.lck and s.pin or nil
    for _, f in ipairs(SEEDS) do v.seed[f], v.seedT[f] = sd[f], sd[f] end
    if v.frz and s.r then v.rlo, v.rhi, v.vd = s.r[1], s.r[2], s.r[3] anchor(v) end
    if p.n * 3 == #s.p then
      p:load(s.p)
      snap_windows(i, v.file)
    end
  end
end

function M.move(src, dst)
  for k = 1, ln do lord[k] = lord[k] == src and dst or lord[k] == dst and src or lord[k] end
  for _, r in pairs(rows) do r[src], r[dst] = r[dst], r[src] end
end

return M
