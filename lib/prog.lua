local T = grains
local Sync, Scale = T.sync, T.scale
local floor, random, clamp = math.floor, math.random, T.clamp
local M = {deg = 1, i = 0, t = 0, hold = 0,
  names = {"OFF", "I-IV", "I-V", "I-VI-IV-V", "I-V-VI-IV", "VI-IV-I-V", "I-VI-III-VII", "I-IV-V", "II-V-I", "I-VII", "I-VI-VII", "random walk", "custom"}}

local MIN, MAJ = {0, 2, 3, 5, 7, 8, 10}, {0, 2, 4, 5, 7, 9, 10}
local LIST = {{1, 4}, {1, 5}, {1, 6, 4, 5}, {1, 5, 6, 4}, {6, 4, 1, 5}, {1, 6, 3, 7}, {1, 4, 5}, {2, 5, 1}, {1, 7}, {1, 6, 7}}
local WALK, N = {1, 1, 2, 3, 4, 4, 5, 5, 6, 6, 7}, #M.names

function M.shift(d, sc)
  if d <= 1 then return 0, 0 end
  if Scale.size(sc) == 7 then return d > 4 and d - 8 or d - 1, 0 end
  local st = (Scale.has(3, sc) and not Scale.has(4, sc) and MIN or MAJ)[d]
  return 0, st > 6 and st - 12 or st
end

local CHORD = {{0, 7, 12, 19, 24}, {0, 7, 14, 21, 28}, {0, 4, 7, 12, 16}, {0, 3, 7, 12, 15}, {0, 4, 7, 11, 14}, {0, 3, 7, 10, 14}, {0, 12, 19.0196, 24, 27.8631}, {0, 12, 24, 36, 48}}
local tones, f0, freq = {}, nil, {}

function M.root() return clamp(params:get("reso_root") + params:get("tuning"), 24, 128) end

function M.reso()
  if params:get("reso_mix") <= 0 then return end
  local sc, pg, diff = params:get("scale"), T.roll.glide, false
  local d, base = CHORD[params:get("reso_voicing")] or Scale.chord(sc, tones), M.root() - 69
  local cd, cs = M.shift(M.deg, sc)
  local cr = cs + Scale.pitch(cd, sc)
  for i = 1, 5 do
    local st = d[i] + cr
    if cd ~= 0 and st == floor(st) then st = Scale.snap(st, sc) end
    local f = 440 * 2 ^ ((base + st) / 12)
    if pg and f0 then f = f0[i] * (f / f0[i]) ^ pg.e end
    if freq[i] ~= f then freq[i], diff = f, true end
  end
  if diff then engine.reso_freqs(table.unpack(freq, 1, 5)) end
end

function M.glide(on) f0 = on and freq[5] and {table.unpack(freq, 1, 5)} or nil end
function M.gliding() return f0 ~= nil end

local SPIRAL = {{0.5, "oct down", -12}, {2 / 3, "5th down", -7}, {0.75, "4th down", -5}, {1, "unison", 0}, {4 / 3, "4th up", 5}, {1.5, "5th up", 7}, {2, "oct up", 12}}
function M.spiral()
  local k, sc = floor((params:get("spiral_rise") + 100) * 0.03 + 0.5) + 1, params:get("scale")
  while not Scale.has(SPIRAL[k][3], sc) do k = k + (k > 4 and -1 or 1) end
  return SPIRAL[k]
end

function M.send_spiral()
  local r = M.spiral()[1]
  T.eng("spiral_rise", r >= 1 and r * 0.5 or r - 0.5)
end

local fifth
function M.rekey()
  M.reso()
  M.send_spiral()
  local f = Scale.fifth(params:get("scale"))
  if f == fifth then return end
  fifth = f
  engine.gl_ratios(0.5, f and 0.7491535 or 0.5, f and 1.4983071 or 2, 2)
end

local function steps()
  if M.p < N then return LIST[M.p - 1] end
  local t = {}
  for k = 1, 4 do
    local x = params:get("prog_c" .. k)
    if x > 1 then t[#t + 1] = x - 1 end
  end
  return #t > 0 and t or {1}
end

local function set(d)
  if d == M.deg then return end
  M.deg, T.retune = d, true
  M.reso()
end

local function due(k, fresh)
  local ch = params:get("prog_chance")
  if not fresh and ch < 100 and M.hold < 3 and random() * 100 >= ch then M.hold = M.hold + 1 return end
  M.hold = 0
  if M.p == N - 1 then
    local d
    repeat d = WALK[random(#WALK)] until d ~= M.deg
    return set(d)
  end
  local t = steps()
  M.i = (ch >= 100 and k or M.i) % #t + 1
  set(t[M.i])
end

function M.reset(restart)
  M.p, M.sync, M.k, M.hold = params:get("prog"), params:get("prog_sync") == 2, nil, 0
  if M.p <= 1 then return set(1) end
  if M.sync then return end
  if restart then M.i, M.t = 0, 0 return end
  if M.p == N - 1 then return end
  local t = steps()
  M.i = clamp(M.i, 1, #t)
  set(t[M.i])
end

function M.retime() M.k, M.t = nil, math.min(M.t, util.time() + params:get("prog_time")) end

function M.tick(now)
  if (M.p or 1) <= 1 then return end
  if M.sync then
    local k = Sync.count(params:get("prog_div"))
    if k ~= M.k then
      local fresh = M.k == nil
      M.k = k
      due(k, fresh)
    end
  elseif now >= M.t then
    local fresh = M.t == 0
    M.t = now + params:get("prog_time")
    due(nil, fresh)
  end
end

return M
