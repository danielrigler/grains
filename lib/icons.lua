local F = {n = 0, ver = 0, runs = {}}
local floor, max, min, abs, log = math.floor, math.max, math.min, math.abs, math.log

local GLYPH = {
  K = {"010", "101", "010"}, F = {"111", "110", "100"}, E = {"111", "110", "111"}, B = {"110", "011", "001"},
  O = {"111", "101", "111"}, W = {"101", "111", "111"}, M = {"101", "010", "101"}, U = {"101", "101", "111"},
  c = {"11", "10", "11"}, S = {"011", "010", "110"}, G = {"110", "101", "111"}, T = {"111", "010", "010"},
  X = {"011101", "010111", "110101"}, D = {"110", "101", "110"}, R = {"111", "110", "101"},
  Z = {"01111", "01010", "11010"}, C = {"111", "100", "111"}, L = {"100", "100", "111"}, H = {"101", "111", "101"}, P = {"111", "111", "100"},
  V = {"001", "111", "111"}, J = {"1010", "0101", "1010"}, Q = {"1110", "1010", "1011"}, Y = {"010", "011", "111"}, N = {"111", "010", "111"},
  oU = {"010", "101", "000"}, oD = {"000", "101", "010"}, oB = {"010", "101", "010"}, ["+"] = {"010", "111", "010"}, _ = {"000", "111", "111"}
}

local objs = {}
local c = setmetatable({}, {__index = function(_, id)
  local p = objs[id]
  if not p then p = params:lookup_param(id) objs[id] = p end
  return p:get()
end})

local function mixmod()
  local cur, nxt, t0 = math.random(), math.random(), util.time()
  return function(now)
    while now - t0 >= 4 do cur, nxt, t0 = nxt, math.random(), t0 + 4 end
    return cur + (nxt - cur) * (now - t0) * 0.25
  end
end
local bc_lfo, sh_lfo, now_t = mixmod(), mixmod(), 0

local function top(...)
  local ids = {...}
  return function()
    local m = 0
    for k = 1, #ids do m = max(m, c[ids[k]]) end
    return m
  end
end
local function synced(on, id) return on and c[id] == 2 end
local function clocked()
  return synced(c.d_mix > 0, "d_sync") or synced(c.halo_mix > 0, "halo_sync") or synced(c.morph_auto == 2, "morph_sync") or synced(c.vlfo == 2, "vlfo_sync")
    or synced(c.plfo == 2, "plfo_sync") or synced(c.rlfo == 2, "rlfo_sync") or synced(c.prog > 1, "prog_sync")
end

local SPECS = {
  {"K", nil, clocked},
  {"L", nil, function()
    local v, r, p = c.vlfo == 2 and c.vlfo_depth / 36 or 0, c.rlfo == 2 and c.rlfo_depth * 0.01 or 0, c.plfo == 2
    return (v > 0 or r > 0 or p) and max(v, r, p and (c.plfo_mode == 1 and log(c.plfo_depth * 100) / log(1200) or c.plfo_steps / 7) or 0, 1e-6) * 100
  end},
  {"F", "tone", function()
    local l, h = c.cutoff, c.vhpf
    return (l < 19999 or h > 20.1) and max(1 - log(min(max(l, 20), 20000) / 20) / log(1000), log(min(max(h, 20), 800) / 20) / log(40)) * 100
  end, {cutoff = 20000, vhpf = 20}},
  {"E", "eq", function()
    local d = max(max(abs(c.eq_low), abs(c.eq_mid), abs(c.eq_high)) / 20, abs(c.tilt))
    return d > 0.01 and d * 100
  end, {eq_low = 0, eq_mid = 0, eq_high = 0, tilt = 0}},
  {"B", "bitcrush", function() return c.bc_mix > 0 and c.bc_mix * (c.bc_mod == 2 and bc_lfo(now_t) or 1) end, {bc_mix = 0}},
  {"O", "reso", top("reso_mix"), {reso_mix = 0}},
  {"W", "wavefold", top("wf_mix"), {wf_mix = 0}},
  {"M", "ringmod", top("ringmod_mix"), {ringmod_mix = 0}},
  {"V", "drive", top("dr_mix"), {dr_mix = 0}},
  {"J", "fuzz", top("fz_mix"), {fz_mix = 0}},
  {"U", "sub", top("sub_mix", "super_mix"), {sub_mix = 0, super_mix = 0}, function() return c.sub_mix <= 0 and "oU" or c.super_mix <= 0 and "oD" or "oB" end},
  {"c", "ott", top("ott_mix"), {ott_mix = 0}},
  {"S", "spiral", top("spiral_mix"), {spiral_mix = 0}},
  {"G", "glitch", function() return c.gl_mix > 0 and c.gl_ratio end, {gl_ratio = 0}},
  {"Q", "ws", top("ws_mix"), {ws_mix = 0}},
  {"Y", "spec", function() return c.spec_freeze == 1 and 100 or c.spec_mix end, {spec_mix = 0, spec_freeze = 0}},
  {"N", "remap", top("remap_mix"), {remap_mix = 0}},
  {"T", "tape", function() return max(c.tape_mix == 2 and 25 or 0, c.shaper_mix, c.wobble_mix, c.reel_mix, c.genloss_mix) end, {tape_mix = 1, shaper_mix = 0, wobble_mix = 0, reel_mix = 0, genloss_mix = 0}},
  {"P", "prism", top("prism_mix"), {prism_mix = 0}},
  {"X", "shimmer", function() return c.sh_mix > 0 and c.sh_mix * (c.sh_mod == 2 and sh_lfo(now_t) or 1) end, {sh_mix = 0}},
  {"H", "halo", top("halo_mix"), {halo_mix = 0}},
  {"D", "delay", top("d_mix"), {d_mix = 0}},
  {"R", "reverb", function() return c.reverb_mix > -40 and (c.rev_freeze == 1 and 100 or (c.reverb_mix + 40) / 58 * 100) end, {reverb_mix = -40, rev_freeze = 0}},
  {"+", "max", top("max_high", "max_low"), {max_high = 0, max_low = 0}},
  {"_", "bass", top("bass_mix"), {bass_mix = 0}},
  {"Z", "dimension", function() return max(abs(c.m_width - 100), c.haas == 2 and 25 or 0, c.rspeed * 100) end, {m_width = 100, haas = 1, rspeed = 0}},
  {"C", "chorus", top("dimension_mix", "stchorus_mix", "vibe_mix"), {dimension_mix = 0, stchorus_mix = 0, vibe_mix = 0}}
}
for _, s in ipairs(SPECS) do s.lock = s[1] == "L" and "lockfx_lfo" or s[2] and "lockfx_" .. s[2] end
local MODULATED = {B = "bc_mix", X = "sh_mix"}
local function lit(s)
  local x = s[3]()
  if x == true then return true end
  return x and (x > 0 or MODULATED[s[1]]) and x or false
end

local AT = {{1, 2}, {2, 3}, {3, 2}, {2, 1}}
local last, clk, beat, buf, held, phase = -1, false, -1, {}, false, false

function F.tick(now)
  local blink = now * 2 % 1 < 0.5
  if now - last >= 0.2 or held and blink ~= phase then last, now_t, clk = now, now, clocked()
  elseif not clk or floor(clock.get_beats()) % 4 == beat then return false end
  beat = clk and floor(clock.get_beats()) % 4 or -1
  local width, n, at, show = -1, 0, AT[beat + 1] or AT[1], {}
  held, phase = false, blink
  for _, s in ipairs(SPECS) do
    local x = lit(s)
    if x then
      local g = GLYPH[s[5] and s[5]() or s[1]]
      local lv = x ~= true and 1 + floor(min(x, 100) * 0.14)
      if s.lock and c[s.lock] == 2 then
        held = true
        if blink then lv = lv > 13 and lv - 2 or lv + 2 end
      end
      show[#show + 1] = {g, lv}
      width = width + #g[1] + 1
    end
  end
  local x = max(128 - width, 0)
  for _, s in ipairs(show) do
    local g, lv = s[1], s[2]
    for row = 1, 3 do
      local r, col = g[row], 1
      while col <= #r do
        if r:byte(col) == 49 then
          local e = col
          while lv and r:byte(e + 1) == 49 do e = e + 1 end
          buf[n + 1], buf[n + 2], buf[n + 3], buf[n + 4] = lv or (row == at[1] and col == at[2] and 15 or 3), x + col - 1, 60 + row, e - col + 1
          n, col = n + 4, e
        end
        col = col + 1
      end
    end
    x = x + #g[1] + 1
  end
  local r, same = F.runs, n == F.n
  for k = 1, n do if r[k] ~= buf[k] then same = false break end end
  if same then return false end
  F.runs, buf, F.n, F.ver = buf, r, n, F.ver + 1
  return true
end

function F.groups(on) for _, s in ipairs(SPECS) do if s[2] then on["grains_" .. s[2]] = lit(s) ~= false end end end

function F.clear()
  for _, s in ipairs(SPECS) do if s[4] and lit(s) then for id, v in pairs(s[4]) do params:set(id, v) end end end
end

return F
