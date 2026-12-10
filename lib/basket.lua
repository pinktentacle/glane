-- the basket: the sounds gleaned, what each one is like, and which role
-- in a drum kit it could hold.
--
-- A sound comes from the engine as an onset (its place in the ring, its
-- time, the peaks of three bands and of the whole, its centroid and
-- flatness, the level before it), and 360 ms later as a tail (what is left
-- of it at 50, 150 and 350 ms, whether it had a pitch). From these:
--
--   c      where its energy lies: log2(centroid / 1 kHz)
--   lsh    its lows against the rest: ln(low / (mid + high))
--   dur    how long until it falls 20 dB under its peak (s)
--   clean  its peak over the level before it
--   tonal  how much of it had a pitch, or nothing of a noise (0-1)
--
-- Left out of the basket: what sounds like a voice (tonal syllables one
-- after the other, or a voice's pitch that lasts), what does not stand out
-- of what was before it, what swells after its onset, and what comes with
-- a crowd of onsets (a jingle, a chair dragged).

local B = {}

B.MAX = 48
B.NAMES = { "kick", "snare", "clap", "hat", "open hat", "perc", "perc 2", "accident" }
B.SHORT = { "kik", "snr", "clp", "hat", "opn", "pc1", "pc2", "odd" }

local function log2(x) return math.log(x) / math.log(2) end

function B.new()
  return { sounds = {}, pending = {}, onsets = {}, n_heard = 0, n_left = 0 }
end

function B.sound(a)
  local id, pos, t, peak, low, mid, high, cen, flat, before = a[1], a[2], a[3], a[4], a[5], a[6], a[7], a[8], a[9], a[10]
  local s = {
    id = id, pos = pos, t = t, peak = peak or 0, low = low or 0, mid = mid or 0, high = high or 0,
    cen = cen or 1000, flat = flat or 0.3, before = before or 0,
  }
  s.c = log2(math.max(s.cen, 40) / 1000)
  s.lsh = util.clamp(math.log((s.low + 1e-4) / (s.mid + s.high + 1e-4)), -4, 4)
  s.clean = s.peak / math.max(s.before, 1e-4)
  s.dur = 0.15
  s.tonal = 0
  return s
end

-- how long until the sound has fallen 20 dB, from what was left of it
local function fall_time(l50, l150, l350)
  local function seg(t0, t1, a, b)
    -- exponential between (t0, a) and (t1, b): when it reaches 0.1
    if a <= 0.1 then return t0 end
    if b >= a then return nil end
    return t0 + (t1 - t0) * math.log(0.1 / a) / math.log(math.max(b, 1e-4) / a)
  end
  l50, l150, l350 = math.max(l50 or 0, 1e-4), math.max(l150 or 0, 1e-4), math.max(l350 or 0, 1e-4)
  if l50 < 0.1 then
    return util.clamp(0.05 * math.log(0.1) / math.log(math.min(l50, 0.099)), 0.012, 0.05)
  end
  if l150 < 0.1 then return seg(0.05, 0.15, l50, l150) end
  if l350 < 0.1 then return seg(0.15, 0.35, l150, l350) end
  local t = seg(0.15, 0.35, l150, l350)
  if not t then return 1 end
  return util.clamp(t, 0.35, 1)
end

-- the tail completes the sound; returns true if it is worth keeping
function B.complete(s, a)
  s.l50, s.l150, s.l350 = a[2] or 0, a[3] or 0, a[4] or 0
  s.pitched = util.clamp(a[5] or 0, 0, 1)
  s.freq = a[6] or 0
  s.others = a[7] or 0
  s.dur = fall_time(s.l50, s.l150, s.l350)
  -- tonal: a pitch heard, or a spectrum with nothing of a noise
  s.tonal = math.max(s.pitched, util.clamp(1 - s.flat / 0.03, 0, 1) * ((s.dur > 0.1) and 1 or 0.5))
  -- a voice: syllables, one after the other, of a tonal sound in the
  -- voice's range; or a pitch of a voice that goes on
  local speechy = s.flat < 0.02 and s.cen > 250 and s.cen < 3000
  s.voice = (speechy and s.others >= 1)
    or (s.pitched > 0.5 and s.freq > 70 and s.freq < 450 and s.l150 > 0.25)
  s.family = B.family(s)
  -- kept: a clean hit (out of silence, not swelling after its start, not
  -- one of a crowd of onsets)
  return not s.voice and s.clean >= 3 and s.l50 <= 1.2 and s.others < 2
end

-- what it looks like in the basket
function B.family(s)
  if s.c < -0.8 then return "thud" end
  if s.c > 2.2 and s.dur < 0.12 then return "tick" end
  if s.c > 1.8 and s.flat > 0.08 then return "rattle" end
  if s.flat < 0.03 and s.dur > 0.1 then return "ring" end
  if s.dur < 0.12 then return "knock" end
  return "clank"
end

-- ------------------------------------------------------------------------
-- the roles: where a sound for each sits (c, lsh, log2(dur / 0.1), flat,
-- tonal) and how much each counts

local ROLE = {
  { t = { -1.6, 1.5, 1.0, 0, 0 }, w = { 1, 0.6, 0.25, 0, 0 } },          -- kick
  { t = { 1.2, -1, 0.6, 0.35, 0 }, w = { 1, 0.2, 0.3, 1.5, 0.6 } },        -- snare
  { t = { 1.5, -1.5, -0.3, 0.4, 0 }, w = { 1, 0, 0.3, 1.2, 0.6 } },       -- clap
  { t = { 3.0, -3, -1.3, 0.35, 0 }, w = { 1.2, 0, 0.5, 0.3, 0.3 } },      -- hat
  { t = { 2.7, -3, 2.0, 0.35, 0 }, w = { 1.2, 0, 0.5, 0.3, 0.3 } },       -- open hat
  { t = { 0.4, -1, 1.0, 0.1, 1 }, w = { 0.6, 0, 0.2, 0.3, 1.2 } },        -- perc
  { t = { 1.6, -2, 1.3, 0.1, 1 }, w = { 0.6, 0, 0.2, 0.3, 1.2 } },        -- perc 2
}

local function feat(s)
  return { s.c, s.lsh, log2(math.max(s.dur, 0.01) / 0.1), s.flat, s.tonal }
end

-- how well sound s holds role r (higher is better)
function B.fit(s, r, ctx)
  local q = 0
  if r <= 7 then
    local f, R = feat(s), ROLE[r]
    for i = 1, 5 do q = q - R.w[i] * (f[i] - R.t[i]) ^ 2 end
  else
    -- the accident: the sound least like the others
    q = (ctx and ctx.odd and ctx.odd[s]) or 0
  end
  q = q + 0.6 * util.clamp(math.log(s.clean / 3), 0, 2)
  if ctx and ctx.med then q = q + 0.3 * util.clamp(math.log(s.peak / ctx.med), -1.5, 1.5) end
  return q
end

-- the role an onset is nearest to, for the rhythm of the place (kick,
-- snare, hat or perc)
function B.nearest(s)
  local best, bq = 1, -math.huge
  for _, r in ipairs({ 1, 2, 4, 6 }) do
    local q = B.fit(s, r)
    if q > bq then best, bq = r, q end
  end
  return best
end

-- the kit: for each of the 8 roles, the best sound and up to 3 others.
-- locked: roles not to touch. Returns picks[r] = { sound, ... } or nil.
function B.pick(basket, locked)
  local list = basket.sounds
  if #list == 0 then return nil end
  local ctx = { odd = {} }
  local peaks = {}
  for i, s in ipairs(list) do peaks[i] = s.peak end
  table.sort(peaks)
  ctx.med = math.max(peaks[math.max(1, math.floor(#peaks / 2 + 0.5))], 1e-4)
  -- how unlike the others each one is (mean distance in feature space)
  for _, s in ipairs(list) do
    local f, d = feat(s), 0
    for _, o in ipairs(list) do
      if o ~= s then
        local g = feat(o)
        for i = 1, 5 do d = d + (f[i] - g[i]) ^ 2 end
      end
    end
    ctx.odd[s] = math.sqrt(d / math.max(1, #list - 1))
  end
  local picks, used = {}, {}
  local order = { 1, 4, 2, 5, 3, 6, 7, 8 }
  for _, r in ipairs(order) do
    if not (locked and locked[r]) then
      local ranked = {}
      for _, s in ipairs(list) do ranked[#ranked + 1] = { s = s, q = B.fit(s, r, ctx) - (used[s] and 3 or 0) } end
      table.sort(ranked, function(a, b) return a.q > b.q end)
      picks[r] = {}
      for k = 1, math.min(4, #ranked) do picks[r][k] = ranked[k].s end
      if picks[r][1] then used[picks[r][1]] = true end
    end
  end
  return picks
end

-- keep a sound: newest last, the oldest dropped
function B.add(basket, s)
  local list = basket.sounds
  list[#list + 1] = s
  while #list > B.MAX do table.remove(list, 1) end
end

-- forget the sounds the ring has written over: rt is where the ring was
-- (in seconds of listening) when each was heard
function B.expire(basket, ring_now, ring_secs)
  local list, i = basket.sounds, 1
  while i <= #list do
    if ring_now - (list[i].rt or 0) > (ring_secs or 120) - 3 then table.remove(list, i) else i = i + 1 end
  end
end

return B
