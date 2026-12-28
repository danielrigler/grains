local floor, abs, random = math.floor, math.abs, math.random
local T = {
  NV = 6, NL = 14, FPS = 60, CAPS = {14, 10, 6, 5, 4, 4}, AUDIO = "/home/we/dust/audio/", RAM = 50331648,
  RATE_OFF = 0.05, LPF_OFF = 20000, DB_FLOOR = -60, LEVEL_MAX = 6, LEVEL_REF = -12, VOL_DEF = -6, GLIDE_N = 12, GLIDE_K = 1 - 0.82 ^ 2,
  LIVE = "live", KEPT = "capture",
  V = {}, PID = {}, G = {}, n = -1, cap = -1, sel = 0, dirty = true, retune = false, redeal = true, glide = 0, sglide = 0, amt = 1, frac = 0, tick = 0
}
grains = T

local V = T.V
T.SEEDS = {"tune", "mr", "cut", "lvl", "floor"}
T.LR, T.MD, T.PQ = {}, {}, {}
for k = 1, 5 do T.LR[k], T.MD[k], T.PQ[k] = "lrate" .. k, "mididiff" .. k, "pq" .. k end
for i = 1, T.NV do T.PID[i] = {bstart = i .. "bstart", bwidth = i .. "bwidth", vol = i .. "vol", tune = i .. "tune", file = i .. "file"} end

function T.clamp(x, lo, hi) return x < lo and lo or x > hi and hi or x end
function T.amp(db) return 10 ^ (db / 20) end
function T.ratio(st) return 2 ^ (st / 12) end
function T.db(a) return 20 * math.log(a, 10) end

function T.rebuild() if _menu and _menu.rebuild_params then _menu.rebuild_params() end end
function T.keep_row(f)
  local m, P = _menu and _menu.m and _menu.m.PARAMS, params
  local g = m and m.group and type(m.groupid) == "number" and m.groupid
  local function rows()
    local t = {}
    for i = g + 1, g + P:get(g) do if P:visible(i) then t[#t + 1] = P.params[i] end end
    return t
  end
  local cur = g and rows()[m.pos + 1]
  f()
  if cur then
    local t = rows()
    m.pos = math.max(math.min(m.pos, #t - 1), 0)
    for k = 1, #t do if t[k] == cur then m.pos = k - 1 end end
  end
  T.rebuild()
end
function T.close_menu() if _menu and _menu.set_mode then _menu.set_mode(false) end end
function T.menu() return _menu ~= nil and _menu.mode == true end

function T.eng(id, v)
  local e = T.sent
  if e[id] ~= v then e[id] = v engine[id](v) end
end
T.sent = {}

local rows, queue, nq = {}, {}, 0
T.rows = rows
local function row(k)
  local x = k == "plag" and 0.03 or 0
  rows[k] = {x, x, x, x, x, x, q = true}
  nq = nq + 1
  queue[nq] = k
end
for _, k in ipairs({"pm", "plag", "rateSlew", "revprob", "panwidth", "panmode", "ampfloor", "mrate", "prate", "cutoff", "res", "hpf", "vamp", "vampLag"}) do row(k) end
for _, p in ipairs({"weight", "lrate", "lamp", "pq"}) do for k = 1, 5 do row(p .. k) end end

function T.put(i, k, x, eps)
  local r = rows[k]
  if abs(r[i] - x) < (eps or 1e-6) then return end
  r[i] = x
  if not r.q then
    r.q, nq = true, nq + 1
    queue[nq] = k
  end
end

function T.flush()
  for j = 1, nq do
    local k = queue[j]
    local r = rows[k]
    r.q = false
    engine[k](r[1], r[2], r[3], r[4], r[5], r[6])
  end
  nq = 0
end

function T.voice()
  local v = {at = 0, tries = 0, nl = 0, act = 0, lg = 0, b0 = 0, b1 = 1, lo = 0, hi = 1, rg = 1, off = 0, wide = 1, pb = 0, pd = 0, pst = 0, pitchf = 0,
    lt = {}, dg = {0, 0, 0, 0, 0}, pos = {}, pc = {}, ls = {}, le = {}, lc = {}, ts = {}, te = {}, lw = {}, seed = {}, seedT = {}, pit = T.pit.new((T.cap > 0 and T.cap or T.CAPS[1]) * 2)}
  for L = 1, T.NL do v.pos[L], v.ls[L], v.le[L], v.ts[L], v.te[L] = 0, 0, 1, 0, 1 end
  for _, f in ipairs(T.SEEDS) do
    local x = random() * 2 - 1
    v.seed[f], v.seedT[f] = x, x
  end
  return v
end

function T.files()
  local n = 0
  for i = 1, T.NV do if V[i].file then n = i end end
  return n
end

function T.free_slot() for i = 1, T.NV do if not V[i].file then return i end end end

local pop = {t = 0}
T.pop = pop
function T.say(txt, kind) pop.kind, pop.txt, pop.t, T.dirty = kind or "fx", txt, util.time(), true end

return T
