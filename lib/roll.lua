local T = grains
local Dice, Scale, Shuffle, Sync, Morph, Voices, Source, Prog = T.dice, T.scale, T.shuffle, T.sync, T.morph, T.voices, T.source, T.prog
local V, PID, NV, LR, MD = T.V, T.PID, T.NV, T.LR, T.MD
local rnd, chance = Dice.rnd, Dice.chance
local random, abs, min, max = math.random, math.abs, math.min, math.max
local M = {amt = 1, dur = 0}
T.roll = M

local PITCH = {tuning = true, scale = true, spread = true}
for k = 1, 5 do PITCH[MD[k]] = true end
local EDGE = {}
for i = 1, NV do EDGE[PID[i].bstart], EDGE[PID[i].bwidth] = true, true end
local ids, val, grp, n = {}, {}, {}, 0
local tw

local function locked(g) return params:get("lockfx_" .. g) == 2 end
local function put(id, v, g)
  if val[id] == nil then n = n + 1 ids[n] = id end
  val[id], grp[id] = v, g
end
local function span(id, r, e) put(id, (e and Dice.rndexp or rnd)(r[1], r[2])) end

local function delay(c)
  local d = c.dly
  if Sync.dly_synced() then put("d_div", random(3, 14)) end
  span("d_time", d.time, true) span("d_fb", d.fb) span("d_lpf", d.lpf, true) span("d_hpf", d.hpf, true) span("d_stereo", d.stereo)
  span("d_duck", d.duck) span("d_wrate", d.wrate) span("d_wdepth", d.wdepth)
end
local function shimmer(c)
  local h = c.shm
  put("sh_oct", random(h.oct[1], h.oct[2]))
  span("sh_fb", h.fb) span("sh_pitchv", h.pitchv) span("sh_fbdelay", h.fbdelay) span("sh_lowpass", h.lpf, true) span("sh_hipass", h.hpf, true)
end

local function rolls(area) return params:get("lock_" .. area) == 1 end
local function echoes(c)
  if not locked("delay") then delay(c) end
  if not locked("shimmer") then shimmer(c) end
end

local PARTS = {
  {"tune", function()
    local c = Dice.fresh(Dice.TUNING)
    for i, r in ipairs(Dice.tuning_rows(c)) do
      put(MD[i], r.interval) put("weight" .. i, r.weight) put("vdb" .. i, r.db)
    end
    if Source.locked() == 0 then
      put("tuning", Dice.roll_root())
      put("scale", random(Scale.CHROMATIC - 1))
    end
    put("spread", rnd(15, 100) * c.spread)
  end},
  {"motion", function()
    local c = Dice.fresh(Dice.MOTION)
    local p = chance(35) and Dice.pick_contrast(Dice.MOTION, c) or c
    span("motionrate", c.mr, true) span("pitchrate", p.mr, true) span("rateslew", c.slew, true)
    put("reverse", rnd(c.rev[1], c.rev[2]) * 100)
    span("ampfloor", c.floor)
  end},
  {"space", function()
    local c = Dice.fresh(Dice.SPACE)
    span("panwidth", c.pan)
    put("panmode", random(3))
    span("variance", {0, 100})
    if rolls("fx") then echoes(c) end
  end},
  {"shape", function()
    local c = Dice.fresh(Dice.SHAPE)
    for i = 1, NV do
      if not (V[i].lck or V[i].frz) then
        local cc = random() < 0.35 and Dice.pick(Dice.SHAPE) or c
        local a, w = rnd(cc.start[1], cc.start[2]), rnd(cc.width[1], cc.width[2])
        if a + w > 1 then a = max(0, 1 - w) end
        put(PID[i].bstart, a * 100)
        put(PID[i].bwidth, w * 100)
      end
    end
  end},
  {"fx", function()
    if not rolls("space") then echoes(Dice.fresh(Dice.SPACE)) end
    Dice.fx_roll(put, locked)
    Dice.fx_settings(put, locked)
  end},
  {"lfo", function() Dice.lfo_roll(put, T.amt <= 0 and "plfo") end},
  {"voice", function()
    for i = 1, NV do
      if not V[i].lck then
        put(PID[i].vol, rnd(-24, 3))
        if T.amt > 0 then put(PID[i].tune, Shuffle.snap(random(Shuffle.PITCH_LO, Shuffle.PITCH_HI), val.scale)) end
      end
    end
  end}
}

local function cap_fx(amt)
  local OFF, full, keep, c = Dice.FXOFF, {}, {}, 0
  for k = 1, n do
    local id = ids[k]
    local o = OFF[id]
    if o then
      local x = params:get(id)
      local was, want = x > o, val[id] > o
      if was ~= want then
        if random() < amt then full[id] = true
        else
          val[id] = x
          if was then keep[#keep + 1] = id end
        end
      end
      if full[id] and want or not full[id] and was then c = c + 1 end
    end
  end
  while c > Dice.FX_MAX and #keep > 0 do
    local id = table.remove(keep, random(#keep))
    val[id], full[id], c = OFF[id], true, c - 1
  end
  return full
end

local function build(amt, glide)
  local P, OFF, LEVEL, mode, gon, A0, A1, c = params, Dice.OFF, Dice.LEVEL, {}, {}, {}, {}, {n = 0}
  local full = amt < 1 and cap_fx(amt)
  local function lit(id, x) local o = OFF[id] return abs(x - o) > 1e-4 * max(1, abs(o)) end
  local function audible(g)
    if A0[g] == nil then
      local a, b = false, false
      for _, id in ipairs(Dice.GATE[g]) do
        local x = P:get(id)
        a, b = a or lit(id, x), b or lit(id, mode[id] and val[id] or x)
      end
      A0[g], A1[g] = a, b
    end
    return A0[g], A1[g]
  end
  local function add(q) c.n = c.n + 1 c[c.n] = q end
  for k = 1, n do
    local id = ids[k]
    local p, g = P:lookup_param(id), grp[id]
    local m = (amt >= 1 or full[id]) and 1
    if not m then
      if g then
        if gon[g] == nil then gon[g] = random() < amt end
        m = gon[g] and 1
      elseif p.t == P.tCONTROL or p.t == P.tTAPER or id:find("^%dtune") then m = 2
      else m = random() < amt and 1 end
    end
    mode[id] = m
  end
  local kind, mix = P:get("reso_type"), P:get("reso_mix")
  if (val.reso_mix or mix) > 0 then
    local to = mode.reso_type and not (glide and mix > 0) and val.reso_type or kind
    if to ~= kind or mode.reso_mix then put("reso_mix", Dice.reso(to)) end
    if to ~= kind then mode.reso_mix = 1 end
  end
  for k = 1, n do
    local id = ids[k]
    local m = mode[id]
    if m then
      local p, v, vi = P:lookup_param(id), val[id], tonumber(id:match("^%d"))
      local pit, cont = PITCH[id] or id:find("^%dtune"), p.t == P.tCONTROL or p.t == P.tTAPER
      if pit and m == 2 then
        if vi then v = Shuffle.snap(p:get() + (v - p:get()) * amt, mode.scale and val.scale or P:get("scale"))
        else
          local a = p:get_raw()
          p:set(v, true)
          p:set_raw(a + (p:get_raw() - a) * amt, true)
          v = p:get()
          p:set_raw(a, true)
        end
      end
      local x, disc, h = p:get(), pit or not cont, nil
      local sg, lv = glide and Dice.group(id), glide and LEVEL[id]
      if sg then
        local a0, a1 = audible(sg)
        h = not a0 and 4 or not a1 and 3 or not disc and 0
      elseif lv then
        local a0, a1 = audible(lv)
        h = a0 and (a1 and 0 or 3) or a1 and 2 or 4
      elseif OFF[id] and glide then
        local was, want = lit(id, x), lit(id, v)
        h = disc and (LEVEL[id .. "_depth"] and was ~= want and (want and 4 or 3) or 3) or was and (want and 0 or 1) or 2
      else
        h = disc and (glide and pit and 4 or 3) or 0
      end
      if h and disc then
        if v ~= x then
          local q = {p, nil, v, x, nil, vi, h, true}
          local d = glide and h == 3 and LEVEL[id .. "_depth"] and P:lookup_param(id .. "_depth")
          if d and lit(id, x) then
            local r = d:get_raw()
            add({d, r, 0, r, Morph.eps(d), nil, 1})
            q[9] = {d, r}
          end
          add(q)
        end
      elseif h then
        local a = p:get_raw()
        p:set(v, true)
        local b = p:get_raw()
        p:set_raw(a, true)
        if m == 2 then b = a + (b - a) * amt end
        local s = lv and h == 2 and 0 or a
        if abs(b - s) > 1e-9 or s ~= a then
          local q, at = {p, s, b, a, id:find("^%db") and 0 or Morph.eps(p), vi, h}, c.n + 1
          if b < a and id:find("^%dbwidth") and c[at - 1] and c[at - 1][1].id == vi .. "bstart" then c[at], at = c[at - 1], at - 1 end
          c[at], c.n = q, c.n + 1
        end
      end
    end
  end
  return c
end

local function apply(c) for k = 1, c.n do local q = c[k] if q[8] then q[1]:set(q[3]) else q[1]:set_raw(q[3]) end end end

local function reseed(dur) if M.amt >= 1 then Voices.reseed(true, dur) else Voices.reroll(false, M.amt, dur) end end

local function start_glide(d)
  local r = T.rows
  for i = 1, NV do
    local v = V[i]
    v.lf, v.pb0 = v.lf or {}, v.pbt and v.pb
    for k = 1, 5 do v.lf[k] = 12 * math.log(math.max(r[LR[k]][i], 1e-6), 2) end
    if not v.pbt then v.lf = nil end
  end
  Prog.glide(true)
  M.glide = {t0 = util.time(), d = d, e = 0}
end

function M.dice()
  local dur, c = M.dur, nil
  tw, ids, val, grp, n = nil, {}, {}, {}, 0
  T.glide = T.GLIDE_N
  Morph.gesture(function()
    Voices.hold_locked()
    T.dicing = true
    for _, x in ipairs(PARTS) do
      local id = x[1]
      if id == "lfo" and not locked("lfo") or id ~= "lfo" and rolls(id) and not (id == "tune" and T.amt <= 0) then x[2]() end
    end
    c = build(M.amt, dur > 0)
    if dur <= 0 then apply(c) end
    T.dicing = false
    if dur <= 0 then reseed() end
  end)
  if dur > 0 then
    c.t0, c.d, tw = util.time(), dur, c
    start_glide(dur)
    reseed(dur)
  end
end

local function shown(c)
  for k = 1, c.n do if params:visible(params.lookup[c[k][1].id]) then return true end end
  return false
end

function M.one(g)
  local dur, c = tw and 0 or M.dur, nil
  Morph.gesture(function()
    if g == "tone" then Voices.hold_locked() end
    T.dicing = true
    for _ = 1, 8 do
      ids, val, grp, n = {}, {}, {}, 0
      if g == "lfo" then Dice.lfo_roll(put, T.amt <= 0 and "plfo", true)
      else
        if g == "delay" then delay(Dice.pick(Dice.SPACE)) elseif g == "shimmer" then shimmer(Dice.pick(Dice.SPACE)) end
        Dice.one(g, put)
      end
      c = build(M.amt, dur > 0)
      if shown(c) then break end
    end
    if dur <= 0 then apply(c) end
    T.dicing = false
  end)
  if dur > 0 then c.t0, c.d, tw = util.time(), dur, c end
end

function M.soft()
  if M.dur > 0 then start_glide(M.dur) end
  Voices.reseed(nil, M.dur)
end

function M.cancel() tw = nil end

function M.step(now)
  local c = tw
  if not c then return end
  local x, j = min((now - c.t0) / c.d, 1), 0
  Voices.hold_locked()
  T.dicing = true
  for k = 1, c.n do
    local q = c[k]
    local p, vi, h, on = q[1], q[6], q[7], false
    local y = h == 1 and min(x * 2, 1) or h == 2 and max(x * 2 - 1, 0) or h == 3 and (x >= 0.5 and 1 or 0) or h == 4 and 1 or x
    if vi and (V[vi].lck or V[vi].frz and EDGE[p.id]) then
    elseif q[8] then
      if p:get() == q[4] then
        on = y < 1
        if not on then
          p:set(q[3])
          local d = q[9]
          if d and d[1]:get_raw() == 0 then d[1]:set_raw(d[2]) end
        end
      end
    else
      local cur = p:get_raw()
      if abs(cur - q[4]) <= 1e-9 then
        local r = y >= 1 and q[3] or q[2] + (q[3] - q[2]) * y * y * (3 - 2 * y)
        if r ~= cur and (y >= 1 or abs(r - cur) >= q[5]) then p:set_raw(r) q[4] = p:get_raw() end
        on = y < 1
      end
    end
    if on then j = j + 1 c[j] = q end
  end
  for k = j + 1, c.n do c[k] = nil end
  c.n = j
  T.dicing = false
  if x >= 1 then tw = nil Morph.gesture(function() end) end
end

function M.pitch(now)
  local g = M.glide
  if not g then return end
  local x = min((now - g.t0) / g.d, 1)
  local e, rows = x * x * (3 - 2 * x), T.rows
  g.e = e
  for i = 1, T.n do
    local v = V[i]
    local lf, lt = v.lf, v.lt
    if lf and (v.on or x >= 1) then
      for k = 1, 5 do T.put(i, LR[k], T.ratio(lf[k] + (lt[k] - lf[k]) * e), x < 1 and rows[LR[k]][i] * 6e-4) end
    end
    if v.pb0 then
      v.pb = v.pb0 + (v.pbt - v.pb0) * e
      Voices.pitch_mark(v, T.clamp((v.pb + v.pst) / Shuffle.PITCH_HI, -1, 1))
    end
  end
  if Prog.gliding() then Prog.reso() end
  if x >= 1 then
    M.glide = nil
    Prog.glide(false)
    for i = 1, NV do V[i].lf, V[i].pb0 = nil, nil end
  end
end

return M
