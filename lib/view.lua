local M = {RAW = 128}
local floor, exp, abs, log, sqrt, min, max = math.floor, math.exp, math.abs, math.log, math.sqrt, math.min, math.max
local clamp = grains.clamp
local level, rect, fill, move, center, region = screen.level, screen.rect, screen.fill, screen.move, screen.text_center, screen.display_image_region

local LAYOUTS = {
  {128, 62, {0}, {0}},
  {62, 62, {0, 65}, {0, 0}},
  {62, 30, {0, 65, 0}, {0, 0, 32}},
  {62, 30, {0, 65, 0, 65}, {0, 0, 32, 32}},
  {40, 30, {0, 43, 86, 0, 43}, {0, 0, 0, 32, 32}},
  {40, 30, {0, 43, 86, 0, 43, 86}, {0, 0, 0, 32, 32, 32}}
}
local N, GEN = -1, 0
local CW, CH, CX, CY, BOT, MID, WH, RAILS

local function ramp(nl, lo, hi, base)
  local step = nl > 1 and min((hi - lo) / (nl - 1), 2) or 2
  local t = {[0] = base}
  for c = 1, 16 do t[c] = min(floor(lo + step * (min(c, nl) - 1) + 0.5), 15) end
  return t
end
local DIM, SEL, FULL = {}, {}, {}
for nl = 1, 16 do DIM[nl], SEL[nl], FULL[nl] = ramp(nl, 3, 10, 1), ramp(nl, 8, 15, 6), ramp(nl, 3, 15, 1) end

local Q, QN = {}, {}
for l = 1, 15 do Q[l], QN[l] = {}, 0 end

local function R(l, x, y, w, h)
  if w <= 0 or h <= 0 then return end
  local n, q = QN[l], Q[l]
  q[n + 1], q[n + 2], q[n + 3], q[n + 4] = x, y, w, h
  QN[l] = n + 4
end

local function flush()
  for l = 1, 15 do
    local n = QN[l]
    if n > 0 then
      local q = Q[l]
      level(l)
      for k = 1, n, 4 do rect(q[k], q[k + 1], q[k + 2], q[k + 3]) end
      fill()
      QN[l] = 0
    end
  end
end

local DOT = {}
function M.init()
  for _, l in ipairs({15, 7}) do
    DOT[l] = screen.create_image(1, 64)
    screen.draw_to(DOT[l], function()
      level(l)
      for y = 0, 63, 2 do rect(0, y, 1, 1) end
      fill()
    end)
  end
end

local function rails(nl)
  local t = RAILS[nl]
  if t then return t end
  t = {}
  local s, gap = BOT - 6, 99
  if nl < 2 then t[1] = floor(BOT / 2)
  elseif nl == 2 then t[1], t[2] = clamp(2 + floor(s / 3 + 0.5), 2, BOT - 2), clamp(4 + floor(s * 2 / 3 + 0.5), 2, BOT - 2)
  else for L = 1, nl do t[L] = 3 + floor((L - 1) * s / (nl - 1) + 0.5) end end
  for L = 2, nl do gap = min(gap, t[L] - t[L - 1]) end
  t.half = clamp(floor((gap - 2) / 2), 1, 2)
  RAILS[nl] = t
  return t
end

function M.set_count(n)
  if n == N then return end
  local L = LAYOUTS[max(n, 1)]
  N, GEN, RAILS = n, GEN + 1, {}
  CW, CH, CX, CY = L[1], L[2], L[3], L[4]
  BOT = CH - 4
  MID = floor(BOT / 2)
  WH = MID - 1
  M.CW, M.CH, M.ROWS, M.PHALF = CW, CH, BOT + 1, min(MID, BOT - MID)
end
M.set_count(6)

local function wave(raw)
  local out, step = {}, M.RAW / CW
  for c = 0, CW - 1 do
    local a, mx = floor(c * step), 0
    for k = a, max(floor((c + 1) * step) - 1, a) do mx = max(mx, raw[k] or 0) end
    out[c] = floor(mx * WH + 0.5)
  end
  return out
end

local function image(v, l)
  local im, ver = v.img[l], v.iver
  if ver[l] == v.wver then return im end
  local w, old = v.wf, im
  im = im or screen.create_image(CW, WH * 2 + 1)
  screen.draw_to(im, function()
    if old then screen.clear() end
    level(l)
    local c = 0
    while c < CW do
      local h, e = w[c], c
      while e + 1 < CW and w[e + 1] == h do e = e + 1 end
      rect(c, WH - h, e - c + 1, h * 2 + 1)
      c = e + 1
    end
    fill()
  end)
  v.img[l], ver[l] = im, v.wver
  return im
end

local K0, K1, RUN, KEY, cov, open = {}, {}, {}, {}, {}, {}
for i = 1, 6 do K0[i], K1[i], RUN[i], KEY[i] = {}, {}, {n = 0}, {} end

local function prep(v, i, nl)
  local key = KEY[i]
  local same = key.nl == nl and key.gen == GEN
  if same and key.v == v and key.lg == v.lg then return end
  key.v, key.lg = v, v.lg
  local k0, k1, ls, le, top = K0[i], K1[i], v.ls, v.le, CW - 1
  for L = 1, nl do
    local a = clamp(floor(ls[L] * CW), 0, top)
    local b = clamp(floor(le[L] * CW + 0.999) - 1, a, top)
    if same and (k0[L] ~= a or k1[L] ~= b) then same = false end
    k0[L], k1[L] = a, b
  end
  if same then return end
  key.nl, key.gen = nl, GEN
  for c = 0, CW do cov[c] = 0 end
  for L = 1, nl do
    local a, b = k0[L], k1[L] + 1
    cov[a], cov[b] = cov[a] + 1, cov[b] - 1
  end
  local r, n, d = RUN[i], 0, 0
  for c = 0, CW do
    local x = cov[c]
    if x > 0 then for q = d + 1, d + x do open[q] = c end
    elseif x < 0 then for q = d, d + x + 1, -1 do r[n + 1], r[n + 2], r[n + 3], n = open[q], c - 1, q, n + 3 end end
    d = d + x
  end
  r.n = n
end

local function cell_wave(v, i, lvl)
  local sx, sy = 0, 0
  if v.xf then sx, sy = floor(v.xx + 0.5), floor(v.xy + 0.5) end
  local top = CY[i] + MID - WH + sy
  local r0, r1 = max(0, CY[i] - top), min(WH * 2, CY[i] + BOT - top)
  local i0, i1, h, x, y, r = max(0, -sx), min(CW - 1, CW - 1 - sx), r1 - r0 + 1, CX[i] + sx, top + r0, RUN[i]
  if h < 1 or i1 < i0 then return end
  region(image(v, lvl[0]), i0, r0, i1 - i0 + 1, h, x + i0, y)
  for k = r.n - 2, 1, -3 do
    local a, b, l = max(r[k], i0), min(r[k + 1], i1), lvl[r[k + 2]]
    if a <= b then region(image(v, l), a, r0, b - a + 1, h, x + a, y) end
  end
end

local function cell_over(v, i, nl, sel, blink)
  local x, y, wl = CX[i], CY[i], sel and 15 or 7
  if not v.xf then
    if v.lhead then R(sel and 15 or 5, x + floor(v.lhead * CW / M.RAW), y, 1, BOT + 1) end
    if nl > 0 then
      local k0, k1, pos, rd, frz = K0[i], K1[i], v.pos, rails(nl), v.frz
      local half, rl = rd.half, sel and 15 or 9
      local ch, caps = half * 2 + 1, not frz or blink
      for L = 1, nl do
        local a, b = k0[L], k1[L]
        local ry, xa, xb = y + rd[L], x + a, x + b
        if caps then
          R(rl, xa + 1, ry, b - a - 1, 1)
          R(13, xa, ry - half, 1, ch)
          R(13, xb, ry - half, 1, ch)
          if frz and b - a >= 2 then for _, u in ipairs({xa + 1, xb - 1}) do R(13, u, ry - half, 1, 1) R(13, u, ry + half, 1, 1) end end
        else
          R(rl, xa, ry, b - a + 1, 1)
        end
        if not v.mute then R(15, x + clamp(floor(pos[L] * CW), a, b), ry - half, 1, ch) end
      end
    end
  end
  if v.lck then
    local x1, yb = x + CW - 3, y + BOT
    for _, u in ipairs({x, x1}) do R(wl, u, y, 3, 1) R(wl, u, yb, 3, 1) end
    for _, u in ipairs({x, x1 + 2}) do R(wl, u, y, 1, 3) R(wl, u, yb - 2, 1, 3) end
  end
end

local function cell_walls(v, i, sel)
  local x, y, wl, hi = CX[i], CY[i], sel and 15 or 7, sel and 15 or 9
  local a = clamp(floor(v.b0 * CW + 0.5), 0, CW - 2)
  local xa, xb, rows, yc = x + a, x + clamp(floor(v.b1 * CW + 0.5) - 1, a + 1, CW - 1), BOT + 1, y + MID
  region(DOT[wl], 0, 0, 1, rows, xa, y)
  region(DOT[wl], 0, 0, 1, rows, xb, y)
  local hv, hp = floor((v.volf or 0) * rows + 0.5), floor(abs(v.pitchf) * M.PHALF + 0.5)
  R(hi, xa, y + rows - hv, 1, hv)
  R(wl, xb, yc, 1, 1)
  if hp > 0 then R(hi, xb, v.pitchf > 0 and yc - hp or yc, 1, hp + 1) end
end

local function cell_load(i, t)
  local w = floor(CW * 0.75)
  local x, y, p = CX[i] + floor((CW - w) / 2), CY[i] + MID, floor(t % 1 * (w + 8)) - 8
  R(2, x, y + 3, w, 1)
  R(15, x + max(p, 0), y + 3, min(p + 8, w) - max(p, 0), 1)
  level(8) move(CX[i] + floor(CW / 2), y) center("loading")
end

local todo = {}
function M.draw(V, sel, blink, t, part)
  local busy = false
  if part then level(0) end
  for i = 1, N do
    local v = V[i]
    todo[i] = v.raw and (v.dirty or not part)
    v.dirty = false
    if part and todo[i] then rect(CX[i], CY[i], CW, BOT + 1) end
  end
  if part then fill() end
  for i = 1, N do
    local v = V[i]
    if todo[i] then
      if v.wgen ~= GEN then
        if v.igen ~= GEN then v.igen, v.img, v.iver = GEN, {}, {} end
        v.wgen, v.wf, v.wver = GEN, wave(v.raw), (v.wver or 0) + 1
      end
      local nl = v.on and v.nl or 0
      prep(v, i, nl)
      cell_wave(v, i, (N <= 1 and FULL or sel == i and SEL or DIM)[max(nl, 1)])
    elseif v.raw == nil and v.file then
      cell_load(i, t)
      busy = true
    end
  end
  for i = 1, N do local v = V[i] if todo[i] then cell_over(v, i, v.on and v.nl or 0, sel == i, blink) end end
  flush()
  for i = 1, N do local v = V[i] if todo[i] and v.on then cell_walls(v, i, sel == i) end end
  flush()
  return busy
end

local icon, ver, left = nil, -1, 0
function M.icons(F)
  if F.n == 0 then return end
  if ver ~= F.ver then
    local r, old = F.runs, icon
    ver, left = F.ver, 128
    icon = icon or screen.create_image(128, 3)
    screen.draw_to(icon, function()
      if old then screen.clear() end
      for k = 1, F.n, 4 do
        left = min(left, r[k + 1])
        R(r[k], r[k + 1], r[k + 2] - 61, r[k + 3], 1)
      end
      flush()
    end)
  end
  region(icon, left, 0, 128 - left, 3, left, 61)
end

local function box(l, x, y, w, h) if w > 0 then level(l) rect(x, y, w, h) fill() end end
local function bar(x, y, w, f) box(4, x, y, w, 1) box(15, x, y, floor(clamp(f, 0, 1) * w + 0.5), 1) end
local function say(l, y, s) level(l) move(64, y) center(s) end

function M.volume(f) box(15, 0, 62, floor(f * 128 + 0.5), 1) end
function M.morph(f) box(1, 0, 62, 128, 1) box(15, floor(f * 121 + 0.5), 62, 7, 1) end
function M.notice(a, b, c) say(15, 24, a) say(3, 36, b) say(3, 46, c) end

function M.popup(txt, f)
  local w = #txt * 5 + 8
  local x = 64 - floor(w * 0.5)
  box(1, x, 26, w, f and 12 or 10)
  say(15, 34, txt)
  if f then bar(x, 37, w, f) end
end

function M.box(title, sub, meters, note, prog)
  local plain = not (sub or note or meters)
  local h = plain and 16 or 27
  box(0, 18, 20, 92, h)
  level(4) screen.line_width(1) rect(18.5, 20.5, 91, h - 1) screen.stroke()
  if plain then say(15, 31, title) else level(15) move(23, 31) screen.text(title) end
  if sub then level(6) move(105, 31) screen.text_right(sub) end
  if note then
    level(5) move(23, 41) screen.text(note)
  elseif meters then
    for k = 1, 2 do box(2, 23, 32 + k * 4, 82, 3) box(15, 23, 32 + k * 4, floor(clamp(meters[k], 0, 1) * 82 + 0.5), 3) end
  end
  if prog then bar(18, 19 + h, 92, prog) end
end

local function curve(b)
  level(15) screen.line_width(1) move(0, b[0])
  for c = 1, 127 do screen.line(c, b[c]) end
  screen.stroke()
end

local buf = {}
local TILT = {}
for c = 0, 127 do local e = exp(2 * (c / 127 - 0.53) / 0.3) TILT[c] = (e - 1) / (e + 1) end
local TAMP = 58 / (TILT[127] - TILT[0])

function M.tilt(t)
  for c = 0, 127 do buf[c] = clamp(floor(TILT[127] * TAMP - clamp(t * TILT[c] * TAMP, -TAMP, TAMP) + 0.5), 0, 63) end
  curve(buf)
end

local LN = log(1000)
local FMAX = 1 / (1 + 0.35 * sqrt((1 - 0.25 / 16) / 16))
local function shape(cut, q, up)
  local knee, iq = floor(clamp(log(cut / 20) / LN, 0, 1) * 127 + 0.5), 1 / (q * q)
  for c = 0, 127 do
    local r2 = exp(2 * LN / 127 * up * (c - knee))
    local m = 1 - r2
    buf[c] = 58 - floor(min(1 / (1 + 0.35 * sqrt(m * m + r2 * iq)) / FMAX, 1) * 58 + 0.5)
  end
  curve(buf)
end
function M.lowpass(cut, res) shape(cut, 0.707 + clamp(res, 0, 1) ^ 1.3 * (4 - 0.707), 1) end
function M.highpass(cut) shape(cut, 0.707, -1) end

return M
