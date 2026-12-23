local T = grains
local Icons = T.icons
local M = {}
local blocks, mid, at, on, seq, hid, list, mask, next_t, first, all, clear = {}, {}, {}, {}, {}, {}, {}, -1, 0, nil, nil, nil

function M.open() first = #params.params + 1 end

function M.close(split)
  local P, last = params.params, #params.params
  all, clear = P[first], P[first + 1]
  for k = first + 2, split - 1 do mid[#mid + 1] = P[k] end
  local i = split
  while i <= last do
    local b = {id = P[i].id}
    for k = 0, P[i]:get() do b[k + 1] = P[i + k] end
    blocks[#blocks + 1] = b
    i = i + #b
  end
  for k = first, last do at[P[k]] = k end
end

local function visible()
  local P, H, n, i = params.params, params.hidden, 0, 1
  while i <= params.count do
    local p = P[i]
    if not H[i] then n = n + 1 list[n] = p end
    i = i + (p.t == params.tGROUP and p:get() + 1 or 1)
  end
  for k = n + 1, #list do list[k] = nil end
  return n
end

local function order()
  local P, H, L = params.params, params.hidden, params.lookup
  local m = _menu and _menu.m and _menu.m.PARAMS
  local key = m and (m.group and "oldpos" or "pos")
  if key and type(m[key]) ~= "number" then key = nil end
  if key then visible() end
  local cur, grp, n = key and list[m[key] + 1], m and m.group and P[m.groupid], 0
  local function put(p) n = n + 1 seq[n], hid[n] = p, H[at[p]] end
  put(all)
  for pass = 1, 2 do
    for k, b in ipairs(blocks) do
      if (mask >> (k - 1) & 1 == 1) == (pass == 1) then for _, p in ipairs(b) do put(p) end end
    end
    if pass == 1 then
      put(clear)
      for _, p in ipairs(mid) do put(p) end
    end
  end
  for k = 1, n do
    local p, i = seq[k], first + k - 1
    P[i], H[i], at[p] = p, hid[k], i
    if p.id then L[p.id] = i end
  end
  H[at[all]], H[at[clear]] = mask == 0, mask == 0
  if grp then m.groupid = at[grp] or m.groupid end
  if cur and H[at[cur] or 0] then
    local i = at[cur]
    repeat i = i + (P[i].t == params.tGROUP and P[i]:get() + 1 or 1) until P[i] == nil or not H[i] and P[i].t ~= params.tSEPARATOR
    cur = P[i]
  end
  if key then
    local c = visible()
    local pos = math.min(math.max(c - 1, 0), m[key])
    for k = 1, c do if list[k] == cur then pos = k - 1 break end end
    m[key] = pos
  end
  T.rebuild()
end

function M.refresh() next_t = 0 end

function M.tick(now)
  if now < next_t then return end
  next_t = now + 0.2
  local m = _menu and _menu.m and _menu.m.PARAMS
  if T.menu() and (not m or m.mode == 5) then return end
  Icons.groups(on)
  local x = 0
  for k, b in ipairs(blocks) do if on[b.id] then x = x | 1 << (k - 1) end end
  if x ~= mask then mask = x order() end
end

return M
