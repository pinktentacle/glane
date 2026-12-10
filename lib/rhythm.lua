-- the rhythms: a style's patterns, or the rhythm of the place (the sounds
-- heard lately, folded onto a bar at your tempo).
--
-- A pattern is pat[v][s], v the 8 voices (kick snare clap hat open perc
-- perc2 accident), s the 16 steps: 0 off, 1 soft, 2 normal, 3 accent; and
-- chance[v][s] (1, 0.5 or 0.25).

local R = {}

R.STEPS = 16
R.VOICES = 8
R.VEL = { 0.42, 0.72, 1.0 }

-- each style: a tempo, a swing, and for each voice a few lines, of which
-- one is drawn. X accent, x normal, - soft, ? a chance of half, . nothing
R.STYLES = {
  { id = "place", name = "the place", bpm = nil, swing = 0 },
  {
    id = "house", name = "house", bpm = 122, swing = 0.1,
    lines = {
      { "X...x...X...x...", "X...x...X...x..x" },
      { "................", "............-..." },
      { "....X.......X...", "....X.......X..-" },
      { "x-x-x-x-x-x-x-x-", "--x---x---x---x-", "x.x.x.x.x.x.x.x." },
      { "..x...x...x...x.", "..x...x...x...X." },
      { "......x.....x..x", "...x..x....x..x.", "......-.x.....x." },
      { "...x.......x....", "..........x..?..", "...-...x........" },
      { "................", "..............?.", "...........x...." },
    },
  },
  {
    id = "hiphop", name = "hip-hop", bpm = 90, swing = 0.55,
    lines = {
      { "X.....x...x.....", "X..x......x..x..", "X......x..x....." },
      { "....X.......X...", "....X.......X..-", "....X..-....X..." },
      { "................", "............x...", "....-..........." },
      { "x.x.x.x.x.x.x.x.", "x.xxx.x.x.xxx.x.", "x.x.x.x.x.x.x.?." },
      { "................", "..............x.", "......x........." },
      { ".......x........", "...........x....", "..?........x...." },
      { "...........x....", "..x.............", "..............x." },
      { "................", ".............x..", "........?......." },
    },
  },
  {
    id = "breakbeat", name = "breakbeat", bpm = 128, swing = 0.15,
    lines = {
      { "X.x.......x.....", "X.x.......xx....", "X.........x..x.." },
      { "....X..-.x..X..-", "....X....-..X...", "....X..x.-..X..x" },
      { "................", "............-...", "................" },
      { "x.x.x.x.x.x.x.x.", "x-x-x-x-x-x-x-x-", "x.x.x.xxx.x.x.x." },
      { "..........x.....", "..............x.", "......x........." },
      { "..........-..x..", "......x.........", "..x.........-..." },
      { "...x............", ".............x..", "..........x....." },
      { "................", "...............x", "........?......." },
    },
  },
  {
    id = "afro", name = "afro", bpm = 108, swing = 0.25,
    lines = {
      { "X......x..x.....", "X.....x...x..x..", "X......xX......." },
      { "....-.......X...", "....x..-....X..-", "............X..." },
      { "................", "....-.......-...", "................" },
      { "x.xxx.xxx.xxx.xx", "x.x.x.xxx.x.x.xx", "xxx.xxx.xxx.xxx." },
      { "..x.............", "..x.......x.....", "..............x." },
      { "x..x..x...x.x...", "x..x...x..x.x...", "..x..x...x..x..." },
      { "..x...x.x...x..x", "x.x.x.xx.x.x.x.x", "..x.x...x.x.x..." },
      { "................", "...............x", ".......?........" },
    },
  },
  {
    id = "bossa", name = "bossa", bpm = 116, swing = 0.05,
    lines = {
      { "X..xX..xX..xX..x", "X..xx..xX..xx..x" },
      { "................", "................", "............-..." },
      { "................", "................" },
      { "X-x-X-x-X-x-X-x-", "x-xxx-xxx-xxx-xx", "X.x.X.x.X.x.X.x." },
      { "................", "..............-." },
      { "x..x..x...x..x..", "x..x...x..x..x..", "..x..x...x..x..." },
      { "........x.....x.", "..-...-...-...-.", "......x.......x." },
      { "................", "...............?", "..........?....." },
    },
  },
  {
    id = "techno", name = "techno", bpm = 130, swing = 0,
    lines = {
      { "X...X...X...X...", "X...X...X...X..x", "X...X...X..xX..." },
      { "................", "............-...", "................" },
      { "....X.......X...", "....x.......X...", "................" },
      { "-x-x-x-x-x-x-x-x", "--x---x---x---x-", "xxxxxxxxxxxxxxxx" },
      { "..x...x...x...x.", "..X...x...X...x.", "......x.......x." },
      { "x..x..x..x..x.x.", "..x..x..x..x..x.", "...x...x...x...x" },
      { ".......x.......x", "...x.......x....", "..........x....." },
      { "...........x....", "................", "......?........?" },
    },
  },
}
R.BY = {}
for i, s in ipairs(R.STYLES) do s.index = i; R.BY[s.id] = s end

function R.empty()
  local pat, ch = {}, {}
  for v = 1, R.VOICES do
    pat[v], ch[v] = {}, {}
    for s = 1, R.STEPS do pat[v][s], ch[v][s] = 0, 1 end
  end
  return { pat = pat, chance = ch }
end

function R.copy(p)
  local q = R.empty()
  for v = 1, R.VOICES do
    for s = 1, R.STEPS do q.pat[v][s], q.chance[v][s] = p.pat[v][s], p.chance[v][s] end
  end
  return q
end

local function put_line(p, v, line)
  for s = 1, R.STEPS do
    local c = line:sub(s, s)
    if c == "X" then p.pat[v][s] = 3
    elseif c == "x" then p.pat[v][s] = 2
    elseif c == "-" then p.pat[v][s] = 1
    elseif c == "?" then p.pat[v][s] = 2; p.chance[v][s] = 0.5 end
  end
end

-- a pattern of the style; busy 0-1 adds or takes away notes
function R.style(id, rnd, busy)
  local st = R.BY[id]
  local p = R.empty()
  if not (st and st.lines) then return p end
  for v = 1, R.VOICES do
    local ls = st.lines[v]
    put_line(p, v, ls[math.floor(rnd() * #ls) + 1])
  end
  busy = busy or 0.5
  -- busier: ghost notes on the hats and the percussion; calmer: fewer
  for _, v in ipairs({ 4, 6, 7 }) do
    for s = 1, R.STEPS do
      if p.pat[v][s] == 0 and rnd() < (busy - 0.5) * 0.35 then p.pat[v][s] = 1
      elseif p.pat[v][s] > 0 and p.pat[v][s] < 3 and rnd() < (0.5 - busy) * 0.6 then p.pat[v][s] = 0 end
    end
  end
  return p
end

-- the second pattern: the first, varied (the kick and the backbeat kept)
function R.vary(p, rnd, amount)
  local q = R.copy(p)
  amount = amount or 0.4
  for v = 1, R.VOICES do
    local keep = (v == 2 or v == 3)
    for s = 1, R.STEPS do
      if v == 1 then
        if s > 8 and q.pat[v][s] == 0 and rnd() < amount * 0.12 then q.pat[v][s] = 2
        elseif s > 8 and q.pat[v][s] == 2 and (s - 1) % 4 ~= 0 and rnd() < amount * 0.4 then q.pat[v][s] = 0 end
      elseif not keep then
        if q.pat[v][s] == 0 and rnd() < amount * 0.1 then q.pat[v][s] = 1
        elseif q.pat[v][s] > 0 and q.pat[v][s] < 3 and rnd() < amount * 0.25 then q.pat[v][s] = 0 end
      end
    end
  end
  return q
end

-- a fill for the end of a phrase: the last beat (or two) rolls
function R.fill(p, rnd, energy)
  local q = R.copy(p)
  local from = (energy > 0.6) and 9 or 13
  local who = (rnd() < 0.6) and 2 or 6
  if who == 2 and q.pat[2][5] == 0 and q.pat[2][13] == 0 then who = 3 end
  for s = from, 16 do
    local on = (s >= 13) or ((s % 2) == 1)
    if on and rnd() < 0.85 then q.pat[who][s] = (s == 16 or s == 13) and 3 or ((s % 2 == 0) and 1 or 2) end
  end
  if rnd() < 0.5 then
    for s = 13, 16 do if rnd() < 0.5 then q.pat[7][s] = math.max(q.pat[7][s], 1) end end
  end
  -- the hats give way
  for s = from, 16 do if rnd() < 0.5 then q.pat[4][s] = 0 end end
  q.pat[8][16] = math.max(q.pat[8][16], rnd() < 0.5 and 2 or 0)
  return q
end

-- ------------------------------------------------------------------------
-- the rhythm of the place: onsets { t, role, peak } (role 1 kick, 2 snare,
-- 4 hat, 6 perc) folded onto one bar at the tempo. The bar's one is put
-- where the folded sounds fit a drum part best: the low sounds on the
-- beats, the sharp ones on the backbeat, the high ones between.

local FIT = {
  [1] = function(s) return (s == 0 or s == 8) and 2 or (((s % 4) == 0) and 1 or 0) end,
  [2] = function(s) return (s == 4 or s == 12) and 2 or 0 end,
  [4] = function(s) return ((s % 2) == 0) and 0.5 or 0.2 end,
  [6] = function(s) return ((s % 2) == 1) and 0.4 or 0.2 end,
}
local CAP = { [1] = 5, [2] = 3, [4] = 8, [6] = 4 }

function R.place(onsets, bpm, now, win)
  local sd = 60 / bpm / 4
  local bar = 16 * sd
  win = win or 8 * bar
  local list = {}
  for _, o in ipairs(onsets) do
    if now - o.t <= win then list[#list + 1] = o end
  end
  local p = R.empty()
  if #list < 3 then return p, #list end
  local anchor = list[#list].t
  local q = {}
  for i, o in ipairs(list) do q[i] = math.floor((o.t - anchor) / sd + 0.5) end
  local best, bphi = -1, 0
  for phi = 0, 15 do
    local sc = 0
    for i, o in ipairs(list) do
      local f = FIT[o.role] or FIT[6]
      sc = sc + f((q[i] + phi) % 16) * (o.peak ^ 0.5)
    end
    if sc > best then best, bphi = sc, phi end
  end
  local count = { [1] = {}, [2] = {}, [4] = {}, [6] = {} }
  local loud = {}
  for i, o in ipairs(list) do
    local r = count[o.role] and o.role or 6
    local s = (q[i] + bphi) % 16
    count[r][s] = (count[r][s] or 0) + o.peak
    loud[r] = math.max(loud[r] or 0, count[r][s])
  end
  for r, steps in pairs(count) do
    local ranked = {}
    for s, w in pairs(steps) do ranked[#ranked + 1] = { s = s, w = w } end
    table.sort(ranked, function(a, b) return a.w > b.w end)
    for k = 1, math.min(CAP[r], #ranked) do
      local e = ranked[k]
      local lvl = (e.w >= 0.75 * loud[r]) and 3 or ((e.w >= 0.3 * loud[r]) and 2 or 1)
      p.pat[r][e.s + 1] = lvl
    end
  end
  -- a kick on the one, always
  if p.pat[1][1] == 0 then p.pat[1][1] = 3 end
  -- the open hat closes the bar, the clap doubles the strongest backbeat
  if p.pat[4][15] > 0 then p.pat[5][15], p.pat[4][15] = 2, 0 end
  if p.pat[2][13] > 0 then p.pat[3][13] = 1 elseif p.pat[2][5] > 0 then p.pat[3][5] = 1 end
  return p, #list
end

return R
