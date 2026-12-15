-- glane
-- a drum machine made of
-- the sounds around you
--
-- it listens, and gleans the
-- clean sounds of the room
-- K3 build a kit and a rhythm
-- K2 play / stop
-- K1+K2 listening on / off
-- E1 page
--
-- basket: E2 tempo E3 shape
--   K1+E2 rhythm K1+E3 swing
--   K1+K3 a new rhythm only
-- pattern: E2 voice E3 step
--   K3 the step
--   K1+K3 copy to the next
--   K1+E2 pattern K1+E3 chain
-- voice: E2 field E3 value
--   K3 another sound
--   K1+K3 lock (K3 keeps it)
--
-- grid: 8 voices, 16 steps;
--   hold a step: its chance
--   (64 and 256: see README)

engine.name = "Glane"

local Bk = include("lib/basket")
local R = include("lib/rhythm")
local View = include("lib/view")
local Splash = include("lib/splash")
local splash_t0 = nil      -- the opening plays until splash_t0 + Splash.DUR, or a key

local function splashing()
  return splash_t0 ~= nil and util.time() < splash_t0 + Splash.DUR
end
local function skip_splash()
  if splashing() then splash_t0 = nil; return true end
  return false
end

local g = grid.connect()
-- the grid's keys across and down: 8 x 8, 16 x 8 or 16 x 16
local function grid_size()
  local c, r = g.cols or 0, g.rows or 0
  return c > 0 and math.min(c, 16) or 16, r > 0 and math.min(r, 16) or 8
end
local m_out

local DATA = _path.data .. "glane/"
local RING = 120          -- seconds the engine remembers
local LOOK = 0.1          -- steps are planned this long ahead
local HOLD = 0.4          -- a grid key held this long: the step's chance

-- how loud each voice comes out at full velocity (the peak of its
-- envelope): the engine measures each voice as it is set, and the script
-- brings it to this
local ROLE_LEVEL = { 0.6, 0.48, 0.42, 0.17, 0.12, 0.3, 0.2, 0.3 }
local ROLE_LEN = { 0.35, 0.25, 0.25, 0.06, 0.45, 0.4, 0.4, 0.5 }
local GM = { 36, 38, 39, 42, 46, 64, 63, 49 }
local NOTES = { "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" }

-- ------------------------------------------------------------------------
-- state

local basket = Bk.new()
local pending = {}          -- sounds heard, waiting for their tail: pending[id]
local onsets = {}           -- every sound heard lately (for the rhythm of the place)
local voices = {}           -- voices[r] = { cand = { sound, ... }, ci, locked }
for r = 1, 8 do voices[r] = { cand = {}, ci = 1, locked = false } end
local waves, slot_secs, slot_peak = {}, {}, {}
local slot_next = {}        -- the peak, as heard, of a sound from the microphone on its way to a slot
local slot_ver = {}         -- bumped each time a slot gets a new sound
local meas = {}             -- meas[r] = { key, env, pk }: the voice as last measured
local measure_due = {}      -- measure_due[r] = { t, key }
local pats = { R.empty(), R.empty(), R.empty(), R.empty() }
local pat_i = 1
local built = false

local page = 1
local k1 = false
local cursor = { v = 1, s = 1 }
local focus = 1             -- the voice page's field
local msg, msg_until = nil, 0
local build_anim = nil
local lit = {}              -- lit[v] = when it last sounded
local muted = {}
local woke = false          -- a key was touched since the start (the demo waits for it)
local loading = false

local playing = false
local T_step, cur_s, bar_n = nil, 1, 0
local shown_step, shown_bar, shown_pi, shown_fill = nil, nil, 1, false
local overlay, shown_overlay = nil, nil
local rng_seed = 1

-- the ear
local sync = { buf = {}, i = 0, off = nil }
local mic_level, heard_t, silent_since = 0, 0, nil
local ear_level = 0         -- the level as the ear hears it (a quiet microphone lifted with the room)
local ring_acc, ring_since = 0, nil      -- seconds of listening (the ring only runs then)

local function say(s, dur)
  msg = s
  msg_until = util.time() + (dur or 1.6)
end

-- a generator per seed (see tchak: the seed is mixed first)
local function rng_new(seed)
  local M = 2147483647
  local s = math.floor(math.abs(seed) * 7919 + 104729) % M
  for _ = 1, 3 do
    s = (s * 16807) % M
    local hi, lo = math.floor(s / 46341), s % 46341
    s = (hi * lo * 7 + s) % M
    if s == 0 then s = 1 end
  end
  return function()
    s = (s * 16807) % M
    return (s - 1) / (M - 1)
  end
end
local jit = rng_new(11)

local function bpm() return params:get("tempo") end
local function style() return R.STYLES[params:get("rhythm")] end
local function swing_eff()
  local st, w = style().swing, params:get("swing") / 100
  if w <= 0.5 then return st * w * 2 end
  return st + (1 - st) * (w - 0.5) * 2
end
local function slot_of(r, k) return (r - 1) * 4 + (k - 1) end
local function cur_slot(r) return slot_of(r, voices[r].ci) end
local function cur_sound(r) return voices[r].cand[voices[r].ci] end

-- ------------------------------------------------------------------------
-- the dispatcher: hits wait for their moment on the script's clock

local queue = {}

local function sched(t, f)
  local i = #queue
  while i > 0 and queue[i].t > t do i = i - 1 end
  table.insert(queue, i + 1, { t = t, f = f })
end

local function dispatcher()
  while true do
    local e = queue[1]
    if not e then
      clock.sleep(0.004)
    else
      local w = e.t - util.time()
      if w > 0.0012 then
        clock.sleep(math.min(w - 0.0008, 0.02))
      else
        table.remove(queue, 1)
        local ok, err = pcall(e.f)
        if not ok then print("glane: " .. tostring(err)) end
      end
    end
  end
end

-- ------------------------------------------------------------------------
-- the voices

local function root() return params:get("key") - 1 end
local function voice_f(r, rate)
  local kick = 440 * 2 ^ ((28 + ((root() - 4) % 12) - 69) / 12)
  local perc = 440 * 2 ^ ((57 + ((root() - 9) % 12) - 69) / 12)
  if r == 1 then return kick * rate end
  if r == 6 then return perc * rate end
  if r == 7 then return perc * 1.5 * rate end
  if r == 8 then return perc * 2 ^ (15 / 12) * rate end
  if r == 3 then return 1 end
  return rate
end

local function voice_key(r)
  local p = "v" .. r .. "_"
  local slot = cur_slot(r)
  return table.concat({ slot, slot_ver[slot] or 0, params:get(p .. "pitch"), params:get(p .. "len"),
    params:get(p .. "shape"), params:get("key") }, ":")
end

local function send_voice(r)
  local p = "v" .. r .. "_"
  local slot = cur_slot(r)
  local rate = 2 ^ (params:get(p .. "pitch") / 12)
  local len = params:get(p .. "len") / 1000
  if slot_secs[slot] then len = math.min(len, slot_secs[slot] / rate) end
  local db = params:get(p .. "level")
  local gain = (db <= -40) and 0 or 10 ^ (db / 20)
  -- each voice brought to its level, as measured; until it is, from the
  -- sound's peak
  local key = voice_key(r)
  local m = meas[r]
  if m and m.key == key and m.env > 1e-4 then
    gain = gain * math.min(ROLE_LEVEL[r] / m.env, 0.9 / math.max(m.pk, 1e-4))
  else
    gain = gain * ROLE_LEVEL[r] * 1.6 * util.clamp(0.5 / math.max(slot_peak[slot] or 0.25, 1e-4), 0.3, 24)
    if not (measure_due[r] and measure_due[r].key == key) then
      measure_due[r] = { t = util.time() + 0.25, key = key }
    end
  end
  gain = util.clamp(gain, 0, 60)
  local w = params:get("width") / 100
  engine.voice(r - 1, slot, rate, math.max(len, 0.01), params:get(p .. "shape") / 100, gain,
    util.clamp(params:get(p .. "pan") / 100 * w, -1, 1), params:get(p .. "echo") / 100, voice_f(r, rate))
end

-- the measures that are due: each voice, a moment after it last changed
local function measure_now()
  local now = util.time()
  for r = 1, 8 do
    local d = measure_due[r]
    if d and now >= d.t then
      measure_due[r] = nil
      if d.key == voice_key(r) and #voices[r].cand > 0 then
        d.sent = true
        meas[r] = { key = d.key, pending = true, env = 0, pk = 0 }
        engine.measure(r - 1)
      end
    end
  end
end

local function on_level(a)
  local r = math.floor(a[1] or -1) + 1
  if r < 1 or r > 8 or not meas[r] then return end
  meas[r].env, meas[r].pk, meas[r].pending = a[3] or 0, a[2] or 0, nil
  send_voice(r)
end

local function send_all() for r = 1, 8 do send_voice(r) end end

local function hit_now(v, vel)
  if muted[v] then return end
  engine.hit(v - 1, util.clamp(vel, 0, 1.4))
  lit[v] = util.time()
  if params:get("midi_out") == 2 and m_out then
    local ch = params:get("midi_ch")
    local n = math.floor(util.clamp(vel, 0.05, 1) * 115 + 0.5)
    m_out:note_on(GM[v], n, ch)
    sched(util.time() + 0.05, function() m_out:note_off(GM[v], 0, ch) end)
  end
end

local function delay_time()
  engine.fx("dtime", ({ 1, 2, 3, 4, 6 })[params:get("echo_time")] * 60 / bpm() / 4)
end

-- ------------------------------------------------------------------------
-- listening

local function input_demo() return params:get("input") == 2 end
local function gleaning()
  return params:get("listening") == 2 and not (playing and params:get("monitor") == 1)
end

local function ring_now()
  return ring_acc + (ring_since and (util.time() - ring_since) or 0)
end

local function update_listening()
  local on = gleaning()
  if on and not ring_since then ring_since = util.time()
  elseif not on and ring_since then ring_acc = ring_acc + (util.time() - ring_since); ring_since = nil end
  engine.listen(on and 1 or 0)
  engine.mic((on and not input_demo()) and 1 or 0)
end

local function srv_to_lua(t)
  if sync.off then return t + sync.off end
  return util.time() - 0.05
end

local function on_lv(t, level, lift)
  local o = util.time() - t
  sync.i = sync.i % 40 + 1
  sync.buf[sync.i] = o
  local m = math.huge
  for _, x in pairs(sync.buf) do if x < m then m = x end end
  if sync.off and o < sync.off - 1 then sync.buf = { o }; sync.i = 1; m = o end
  sync.off = m
  mic_level = level or 0
  ear_level = mic_level * (lift or 1)
end

local function sensitivity() return params:get("sens") / 100 end

local function on_hit(a)
  local id, peak = a[1], a[4]
  if not (id and peak) then return end
  if not gleaning() then return end
  -- the gate is on the sound as the ear heard it: from a quiet microphone,
  -- lifted with the room (a[11]), so that the gate asks how far it stands
  -- out of the room rather than how loud the microphone is
  local gate = 0.02 * 10 ^ (-1.5 * sensitivity())
  if peak * (a[11] or 1) < gate then return end
  local s = Bk.sound(a)
  s.mic = (a[12] or 0) > 0
  s.t = srv_to_lua(a[3] or 0)
  s.rt = ring_now() - 0.03
  s.wall = util.time()
  pending[id] = s
  heard_t = util.time()
end

-- the onsets inside another's tail never get one: after a while they
-- count for the rhythm, not for the basket
local function expire_pending()
  local now = util.time()
  for id, s in pairs(pending) do
    if now - s.wall > 0.8 then
      pending[id] = nil
      if not s.voice_burst then onsets[#onsets + 1] = { t = s.t, role = Bk.nearest(s), peak = s.peak } end
    end
  end
  while #onsets > 256 do table.remove(onsets, 1) end
end

local function on_tail(a)
  local id = a[1]
  local s = pending[id]
  if not s then return end
  pending[id] = nil
  local keep = Bk.complete(s, a)
  if s.voice then
    basket.n_left = basket.n_left + 1
    -- and the syllables after it
    for _, o in pairs(pending) do
      if o.t > s.t and o.t < s.t + 0.4 then o.voice_burst = true end
    end
    return
  end
  onsets[#onsets + 1] = { t = s.t, role = Bk.nearest(s), peak = s.peak }
  while #onsets > 256 do table.remove(onsets, 1) end
  if keep then
    s.shown = util.time()
    Bk.add(basket, s)
    basket.n_heard = basket.n_heard + 1
  end
end

-- ------------------------------------------------------------------------
-- the kit: sounds from the ring into the slots

local function take(slot, s)
  -- not past what the ring has written since the sound
  local avail = ring_now() - (s.rt or 0) - 0.05
  local dur = util.clamp(math.min(s.dur * 1.25 + 0.04, avail), 0.03, 1)
  engine.take(slot, s.pos, dur, s.mic and 1 or 0)
  slot_secs[slot] = dur
  -- a sound from the microphone is raised by the engine as it is copied,
  -- one take at a time: until /glane/took says to what, the slot keeps
  -- its sound and its level (the sound's peak as heard would have the
  -- raised take played that much louder)
  if s.mic then
    slot_next[slot] = s.peak
  else
    slot_peak[slot], slot_next[slot] = s.peak, nil
  end
  waves[slot] = nil
end

local function on_took(a)
  local slot, secs = math.floor(a[1] or -1), a[3]
  if slot < 0 then return end
  -- the peak of a raised take as it is now in the slot (a[4] the gain it
  -- was raised by), or as it was heard if the engine could not read it
  local pk = a[5] or 0
  if pk > 0 then
    slot_peak[slot] = pk
  elseif slot_next[slot] then
    slot_peak[slot] = slot_next[slot]
  end
  slot_next[slot] = nil
  slot_ver[slot] = (slot_ver[slot] or 0) + 1
  if secs and not slot_secs[slot] then slot_secs[slot] = secs end
  engine.scan(slot, slot_secs[slot] or secs or 1)
  for r = 1, 8 do if cur_slot(r) == slot then send_voice(r) end end
end

local function on_wave(a)
  local slot, i, pk = math.floor(a[1] or -1), math.floor(a[2] or 0), a[3] or 0
  if slot < 0 or i < 2 or i > 49 then return end
  waves[slot] = waves[slot] or {}
  waves[slot][i - 1] = pk
  if i == 49 then
    -- the outline's highest point: the sound's true peak, to bring it
    -- to the others' height
    local m = 0
    for j = 1, 48 do m = math.max(m, waves[slot][j] or 0) end
    if m > 1e-4 then
      slot_peak[slot] = m
      for r = 1, 8 do if cur_slot(r) == slot then send_voice(r) end end
    end
  end
end

local function osc_in(path, args)
  if path == "/glane/lv" then on_lv(args[1], args[2], args[3])
  elseif path == "/glane/hit" then on_hit(args)
  elseif path == "/glane/tail" then on_tail(args)
  elseif path == "/glane/took" then on_took(args)
  elseif path == "/glane/wave" then on_wave(args)
  elseif path == "/glane/level" then on_level(args) end
end

-- ------------------------------------------------------------------------
-- the rhythm

local function new_rhythm()
  rng_seed = rng_seed + 1
  local rnd = rng_new(rng_seed * 97 + 13)
  local st = style()
  local busy = params:get("busy") / 100
  local first
  if st.id == "place" then
    local p, n = R.place(onsets, bpm(), util.time(), 8 * 240 / bpm())
    if n < 3 then
      p = R.style("house", rnd, busy)
      say("few sounds heard: house", 2)
    end
    first = p
  else
    first = R.style(st.id, rnd, busy)
  end
  local fresh = { first, R.vary(first, rnd, 0.5), R.vary(first, rnd, 0.9), R.vary(R.fill(first, rnd, 0.3), rnd, 0.3) }
  for i = 1, 4 do
    for r = 1, 8 do
      if voices[r].locked then fresh[i].pat[r], fresh[i].chance[r] = pats[i].pat[r], pats[i].chance[r] end
    end
    pats[i] = fresh[i]
  end
end

local function start()
  if playing then return end
  playing = true
  queue = {}
  T_step, cur_s, bar_n = util.time() + 0.06, 1, 0
  update_listening()
end

local function stop()
  if not playing then return end
  playing = false
  queue = {}
  shown_step = nil
  update_listening()
end

-- the kit and the rhythm, from what is in the basket
local function build(sounds_too)
  if sounds_too then
    Bk.expire(basket, ring_now(), RING)
    if #basket.sounds == 0 then
      say(gleaning() and "the basket is empty" or "not listening: K1+K2", 2)
      return
    end
    local locked = {}
    for r = 1, 8 do locked[r] = voices[r].locked end
    local picks = Bk.pick(basket, locked)
    local place = View.pile(basket.sounds)
    local from = {}
    for r = 1, 8 do
      if picks[r] then
        voices[r].cand, voices[r].ci = picks[r], 1
        if picks[r][1] then take(slot_of(r, 1), picks[r][1]) end
        local p = place[picks[r][1]]
        if p then from[r] = { x = p.x, y = p.y, family = picks[r][1].family } end
        params:set("v" .. r .. "_pitch", 0)
        params:set("v" .. r .. "_len", ROLE_LEN[r] * 1000)
        params:set("v" .. r .. "_shape", params:get("shape"))
      end
    end
    -- the other candidates after every voice's first (sounds from the
    -- microphone are raised one at a time: the ones played at once are
    -- ready first)
    for r = 1, 8 do
      if picks[r] then
        for k = 2, #picks[r] do take(slot_of(r, k), picks[r][k]) end
      end
    end
    build_anim = { t0 = util.time(), from = from, sounds = basket.sounds }
    built = true
  end
  new_rhythm()
  send_all()
  if not playing then
    if sounds_too then
      local t0 = build_anim.t0
      clock.run(function()
        clock.sleep(0.8)
        if build_anim and build_anim.t0 == t0 then start() end
      end)
    else
      start()
    end
  end
  if not sounds_too then say("a new rhythm", 1) end
end

-- ------------------------------------------------------------------------
-- the conductor: plans each step a little ahead

local function begin_bar()
  local chain = params:get("chain")
  local pi = (chain == 1) and pat_i or ((bar_n % chain) + 1)
  local base = pats[pi]
  local rnd = rng_new(rng_seed * 31 + bar_n * 7 + 3)
  local p = base
  local vary = params:get("vary") / 100
  if vary > 0 then p = R.vary(base, rnd, vary * 0.5) end
  local fills = params:get("fills")
  local fill = (fills == 2 and bar_n % 4 == 3) or (fills == 3 and bar_n % 8 == 7)
  if fill then p = R.fill(p, rnd, params:get("busy") / 100) end
  -- what this bar plays apart from the pattern (edits to it are heard at once)
  local ov = {}
  for v = 1, 8 do
    ov[v] = {}
    for s = 1, 16 do
      if p.pat[v][s] ~= base.pat[v][s] then ov[v][s] = p.pat[v][s] end
    end
  end
  overlay = { pi = pi, cells = ov, fill = fill, bar = bar_n }
end

local function plan(s, t)
  local ov = overlay
  local base = pats[ov.pi]
  for v = 1, 8 do
    local val = ov.cells[v][s] or base.pat[v][s]
    local ch = base.chance[v][s] or 1
    if val > 0 and jit() < ch then
      local vel = R.VEL[val] * (1 + (jit() - 0.5) * 0.12 * params:get("human") / 50)
      local tt = t + (jit() - 0.5) * 0.006 * params:get("human") / 50
      sched(tt, function() hit_now(v, vel) end)
    end
  end
  local bar_in = (ov.bar % 4) + 1
  sched(t, function()
    shown_step, shown_bar, shown_pi, shown_fill = s, bar_in, ov.pi, ov.fill
    shown_overlay = ov
  end)
end

local function conductor()
  while true do
    if playing and T_step then
      local now = util.time()
      while T_step < now + LOOK do
        if cur_s == 1 then begin_bar() end
        local sd = 60 / bpm() / 4
        local off = (((cur_s - 1) % 2) == 1) and swing_eff() * sd / 3 or 0
        if T_step + off > now - 0.02 then plan(cur_s, T_step + off) end
        T_step = T_step + sd
        cur_s = cur_s % 16 + 1
        if cur_s == 1 then bar_n = bar_n + 1 end
      end
    end
    clock.sleep(0.01)
  end
end

-- ------------------------------------------------------------------------
-- the demo kitchen: someone busy in the next room

local function kitchen()
  local rnd = rng_new(5)
  -- 1 door 2 lid 3 keys 4 glass 5 chop 6 drip 7 cup 8 chair 9 voices:
  -- each round of the room plays this bag, shuffled
  local BAG = { 1, 1, 2, 3, 3, 4, 5, 5, 6, 7, 7, 8, 9 }
  local bag, at = {}, 1
  while true do
    if woke and input_demo() and gleaning() and not playing then
      if at > #bag then
        bag = {}
        for i, k in ipairs(BAG) do bag[i] = k end
        for i = #bag, 2, -1 do
          local j = math.floor(rnd() * i) + 1
          bag[i], bag[j] = bag[j], bag[i]
        end
        at = 1
      end
      local k = bag[at]
      at = at + 1
      -- chopping comes in runs
      local reps = (k == 5) and (2 + math.floor(rnd() * 3)) or 1
      for i = 1, reps do
        engine.demo(k, 0.6 + 0.4 * rnd(), rnd() * 2 - 1)
        if i < reps then clock.sleep(0.22 + 0.04 * rnd()) end
      end
      clock.sleep(0.4 + rnd() * 1.0 + ((at > #bag) and 2.5 or 0))
    else
      clock.sleep(0.2)
    end
  end
end

-- ------------------------------------------------------------------------
-- the kits on disk: only the sounds chosen and the patterns, on request

local function ser(v, ind)
  ind = ind or ""
  local t = type(v)
  if t == "number" then return string.format("%.6g", v) end
  if t == "boolean" then return tostring(v) end
  if t == "string" then return string.format("%q", v) end
  if t ~= "table" then return "nil" end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local out = { "{" }
  for _, k in ipairs(keys) do
    local ks = (type(k) == "string" and k:match("^[%a_][%w_]*$")) and k or ("[" .. ser(k) .. "]")
    out[#out + 1] = ind .. "  " .. ks .. " = " .. ser(v[k], ind .. "  ") .. ","
  end
  out[#out + 1] = ind .. "}"
  return table.concat(out, "\n")
end

local VPARAMS = { "pitch", "len", "shape", "level", "pan", "echo" }

local function kit_dir(n) return DATA .. "kit" .. n .. "/" end

local function save_kit(n)
  if not built then say("nothing to keep yet", 1.5); return end
  local dir = kit_dir(n)
  util.make_dir(dir)
  local kit = { version = 1, tempo = bpm(), swing = params:get("swing"), chain = params:get("chain"),
    rhythm = style().id, key = params:get("key"), pats = pats, voices = {} }
  for r = 1, 8 do
    local s = cur_sound(r)
    local v = { locked = voices[r].locked, params = {} }
    for _, k in ipairs(VPARAMS) do v.params[k] = params:get("v" .. r .. "_" .. k) end
    if s then
      v.family, v.peak, v.dur = s.family, s.peak, s.dur
      -- the slot's own peak, as the file keeps it (a sound from the
      -- microphone was raised)
      v.level = slot_peak[cur_slot(r)]
      v.secs = slot_secs[cur_slot(r)]
      engine.keep(cur_slot(r), dir .. "voice" .. r .. ".wav")
    end
    kit.voices[r] = v
  end
  local f = io.open(dir .. "kit.lua", "w")
  if f then
    f:write("return " .. ser(kit) .. "\n")
    f:close()
    say("kept in kit " .. n, 1.5)
  end
end

local function load_kit(n)
  local dir = kit_dir(n)
  local f = io.open(dir .. "kit.lua", "r")
  if not f then say("kit " .. n .. " is empty", 1.5); return end
  local src = f:read("*a")
  f:close()
  local ok, kit = pcall(function() return load(src, "kit", "t", {})() end)
  if not (ok and type(kit) == "table" and kit.version == 1) then say("kit " .. n .. ": unreadable", 1.5); return end
  if tonumber(kit.tempo) then params:set("tempo", kit.tempo) end
  if tonumber(kit.swing) then params:set("swing", kit.swing) end
  if tonumber(kit.chain) then params:set("chain", kit.chain) end
  if tonumber(kit.key) then params:set("key", kit.key) end
  if R.BY[kit.rhythm] then params:set("rhythm", R.BY[kit.rhythm].index) end
  if type(kit.pats) == "table" then
    for i = 1, 4 do
      local p = kit.pats[i]
      if type(p) == "table" and type(p.pat) == "table" then
        local q = R.empty()
        for v = 1, 8 do
          for s = 1, 16 do
            q.pat[v][s] = util.clamp(math.floor(tonumber(p.pat[v] and p.pat[v][s]) or 0), 0, 3)
            q.chance[v][s] = util.clamp(tonumber(p.chance and p.chance[v] and p.chance[v][s]) or 1, 0.25, 1)
          end
        end
        pats[i] = q
      end
    end
  end
  for r = 1, 8 do
    local v = type(kit.voices) == "table" and kit.voices[r]
    if type(v) == "table" then
      voices[r].locked = v.locked == true
      if type(v.params) == "table" then
        for _, k in ipairs(VPARAMS) do
          if tonumber(v.params[k]) then params:set("v" .. r .. "_" .. k, v.params[k]) end
        end
      end
      if v.family and util.file_exists(dir .. "voice" .. r .. ".wav") then
        local s = { family = v.family, peak = tonumber(v.peak) or 0.25, dur = tonumber(v.dur) or 0.3, c = 0 }
        voices[r].cand, voices[r].ci = { s }, 1
        local slot = slot_of(r, 1)
        slot_secs[slot] = tonumber(v.secs) or 1
        slot_peak[slot] = tonumber(v.level) or s.peak
        slot_next[slot] = nil
        waves[slot] = nil
        engine.recall(slot, dir .. "voice" .. r .. ".wav")
      else
        voices[r].cand, voices[r].ci = {}, 1
      end
    end
  end
  built = true
  send_all()
  say("kit " .. n, 1.2)
end

-- ------------------------------------------------------------------------
-- the screen

local FIELDS = {
  { id = "pitch", label = "pitch", fmt = function(v) return string.format("%+d", v) end },
  { id = "len", label = "len", fmt = function(v) return string.format("%d", v) end },
  { id = "echo", label = "echo", fmt = function(v) return string.format("%d", v) end },
  { id = "shape", label = "shape", fmt = function(v) return string.format("%d", v) end },
  { id = "level", label = "lvl", fmt = function(v) return (v <= -40) and "off" or string.format("%+d", v) end },
  { id = "pan", label = "pan", fmt = function(v)
    if math.abs(v) < 3 then return "C" end
    return ((v < 0) and "L" or "R") .. math.floor(math.abs(v) + 0.5)
  end },
}

local function age_str(s)
  if not s.wall then return nil end
  local a = math.floor(util.time() - s.wall)
  if a < 60 then return a .. "s ago" end
  return string.format("%d:%02d ago", a // 60, a % 60)
end

local function median_peak()
  local ps = {}
  for i, s in ipairs(basket.sounds) do ps[i] = s.peak end
  if #ps == 0 then return 0.05 end
  table.sort(ps)
  return ps[math.max(1, math.floor(#ps / 2 + 0.5))]
end

local function voice_view(r)
  local p = "v" .. r .. "_"
  local slot = cur_slot(r)
  local s = cur_sound(r)
  local wave = waves[slot]
  local mx = 0
  if wave then for i = 1, 48 do mx = math.max(mx, wave[i] or 0) end end
  if mx <= 0 then wave = nil end
  local fields = {}
  for i, f in ipairs(FIELDS) do fields[i] = { label = f.label, value = f.fmt(params:get(p .. f.id)) } end
  local rate = 2 ^ (params:get(p .. "pitch") / 12)
  return {
    name = Bk.NAMES[r], n_cand = #voices[r].cand, cand = voices[r].ci, locked = voices[r].locked,
    wave = wave and (function() local w = {} for i = 1, 48 do w[i] = wave[i] or 0 end return w end)() or nil,
    gainview = (mx > 0) and (1 / mx) or 1,
    secs = slot_secs[slot] or 1, len = math.min(params:get(p .. "len") / 1000 * rate, slot_secs[slot] or 1),
    rate = rate, play_age = lit[r] and (util.time() - lit[r]) or nil,
    family = s and s.family, age = s and age_str(s), fields = fields,
    empty_msg = (#voices[r].cand == 0) and "K3 on the basket" or nil,
  }
end

function redraw()
  if splashing() then
    Splash.draw(util.time() - splash_t0)
    return
  end
  local now = util.time()
  if msg and now > msg_until then msg = nil end
  local d = {
    page = page, msg = msg, bpm = bpm(), playing = playing,
    step = shown_step, bar = shown_bar,
    listening = gleaning(), level = ear_level, heard_age = now - heard_t,
    paused = params:get("listening") == 2 and not gleaning(),
    source = style().name, shape = params:get("shape"),
    sounds = basket.sounds, med = median_peak(),
  }
  -- the kit's sounds, in the basket, jump as they play
  if playing then
    d.pick_glow = {}
    for r = 1, 8 do
      local s = cur_sound(r)
      if s and lit[r] and now - lit[r] < 0.1 then d.pick_glow[s] = true end
    end
  end
  if build_anim then
    local t = now - build_anim.t0
    if t < 0.75 then
      d.build = { t = t, from = build_anim.from }
      d.sounds = build_anim.sounds
    else
      if page == 1 then page = 2; d.page = 2 end
      if t < 1.25 then d.reveal = (t - 0.75) / 0.45 else build_anim = nil end
    end
  end
  if d.page == 2 then
    local p = pats[pat_i]
    d.pat, d.chance, d.pat_i, d.chain = p.pat, p.chance, pat_i, params:get("chain")
    d.cursor = cursor
    d.lit, d.muted = lit, muted
    d.locked = {}
    for r = 1, 8 do d.locked[r] = voices[r].locked end
    d.fill = playing and shown_fill
    if playing and shown_overlay and shown_overlay.pi == pat_i then d.extra = shown_overlay.cells end
    if playing and shown_pi ~= pat_i then d.step = nil end
  elseif d.page == 3 then
    d.voice = voice_view(cursor.v)
    d.focus = focus
  end
  View.draw(d, now)
end

-- ------------------------------------------------------------------------
-- the grid: a row a voice, a column a step. On 64 keys, eight steps: those
-- of the cursor; K1 held, a key of the left half shows 1 to 8, one of the
-- right half 9 to 16. On 256, the pattern shown and, under it, the next.

local held = {}

-- the pattern, the voice and the step of a key
local function grid_cell(x, y)
  if grid_size() < 16 and cursor.s > 8 then x = x + 8 end
  if y > 8 then return pat_i % 4 + 1, y - 8, x end
  return pat_i, y, x
end

local function grid_redraw()
  if not g then return end
  g:all(0)
  local now = util.time()
  local cols, rows = grid_size()
  if splashing() then
    -- the opening: grains rising from the bottom row, then the steps run
    local t = now - splash_t0
    for x = 1, cols do
      local a = t - 0.35 - ((x - 0.5) * 16 / cols + 0.5) * 0.07
      if a > 0 and a < 0.5 then
        local y = math.floor(rows - a * 2 * rows + 0.5)
        if y >= 1 and y <= rows then g:led(x, y, 10) end
      end
    end
    if t > 1.75 then
      local k = math.floor((t - 1.75) / 0.055 * cols / 16) % cols + 1
      for y = 1, rows do g:led(k, y, 4) end
    end
    g:refresh()
    return
  end
  local blink = (math.floor(now * 4) % 2) == 0
  for y = 1, rows do
    for x = 1, cols do
      local pi, v, s = grid_cell(x, y)
      local p = pats[pi]
      local step = (playing and shown_pi == pi) and shown_step or nil
      local val = p.pat[v][s]
      local l = 0
      if val > 0 then
        l = ({ 4, 9, 15 })[val]
        if (p.chance[v][s] or 1) < 1 and blink then l = math.max(2, l // 3) end
        if muted[v] then l = math.max(1, l // 4) end
      end
      if step == s then
        l = math.max(l, 3)
        if val > 0 and lit[v] and now - lit[v] < 0.1 then l = 15 end
      end
      -- K1 held: which half is shown
      if cols < 16 and k1 and (x > 4) == (cursor.s > 8) then l = math.max(l, 2) end
      if l > 0 then g:led(x, y, l) end
    end
  end
  g:refresh()
end

local function cycle_step(v, s, pi)
  local p = pats[pi or pat_i]
  local val = p.pat[v][s]
  p.pat[v][s] = (val == 0) and 2 or ((val == 2) and 3 or 0)
  if p.pat[v][s] == 0 then p.chance[v][s] = 1 end
  if p.pat[v][s] > 0 and not playing then hit_now(v, R.VEL[p.pat[v][s]]) end
end

local function cycle_chance(v, s, pi)
  local p = pats[pi or pat_i]
  if p.pat[v][s] == 0 then p.pat[v][s] = 2 end
  local c = p.chance[v][s] or 1
  p.chance[v][s] = (c >= 1) and 0.5 or ((c >= 0.5) and 0.25 or 1)
  say("chance " .. math.floor(p.chance[v][s] * 100) .. "%", 0.8)
end

local function grid_key(x, y, z)
  if z == 1 and skip_splash() then return end
  if z == 1 then woke = true end
  if z == 1 and k1 and grid_size() < 16 then
    cursor.s = (cursor.s - 1) % 8 + (x > 4 and 9 or 1)
    return
  end
  local key = x .. "," .. y
  if z == 1 then
    local pi, v, s = grid_cell(x, y)
    held[key] = { pi = pi, v = v, s = s }
    clock.run(function()
      clock.sleep(HOLD)
      if held[key] then
        held[key] = nil
        cycle_chance(v, s, pi)
      end
    end)
  else
    local h = held[key]
    if h then
      held[key] = nil
      cycle_step(h.v, h.s, h.pi)
      cursor.v, cursor.s = h.v, h.s
    end
  end
end

-- ------------------------------------------------------------------------
-- keys and encoders

local last_audition = 0
local function audition(r)
  if playing then return end
  local now = util.time()
  if now - last_audition < 0.12 then return end
  last_audition = now
  hit_now(r, 0.85)
end

local function another_sound(r)
  local v = voices[r]
  if #v.cand < 2 then say((#v.cand == 0) and "no sound yet" or "only this one", 1); return end
  v.ci = v.ci % #v.cand + 1
  send_voice(r)
  audition(r)
end

local function copy_pattern()
  local to = pat_i % 4 + 1
  pats[to] = R.copy(pats[pat_i])
  pat_i = to
  say("copied to " .. ("ABCD"):sub(to, to), 1)
end

function key(n, z)
  if z == 1 and n > 1 and skip_splash() then return end
  if z == 1 then woke = true end
  if n == 1 then
    k1 = (z == 1)
    return
  end
  if z ~= 1 then return end
  if n == 2 then
    if k1 then
      params:set("listening", (params:get("listening") == 2) and 1 or 2)
      say(gleaning() and "listening" or "not listening", 1.2)
    elseif playing then stop()
    else start() end
    return
  end
  -- K3: the page's action
  if page == 1 then
    build(not k1)
  elseif page == 2 then
    if k1 then copy_pattern() else cycle_step(cursor.v, cursor.s) end
  else
    local r = cursor.v
    if k1 then
      voices[r].locked = not voices[r].locked
      say(voices[r].locked and (Bk.NAMES[r] .. ": kept") or (Bk.NAMES[r] .. ": free"), 1)
    else
      another_sound(r)
    end
  end
end

function enc(n, d)
  if skip_splash() then return end
  woke = true
  if n == 1 then
    page = util.clamp(page + d, 1, 3)
    build_anim = nil
    return
  end
  if page == 1 then
    if k1 then
      if n == 2 then
        params:delta("rhythm", d)
        if built then say(style().name .. ": K1+K3", 1) end
      else
        params:delta("swing", d)
      end
    else
      if n == 2 then params:delta("tempo", d) else params:delta("shape", d) end
    end
  elseif page == 2 then
    if k1 then
      if n == 2 then pat_i = util.clamp(pat_i + d, 1, 4) else params:delta("chain", d) end
    else
      if n == 2 then cursor.v = util.clamp(cursor.v + d, 1, 8)
      else cursor.s = (cursor.s - 1 + d) % 16 + 1 end
    end
  else
    if n == 2 then
      focus = util.clamp(focus + d, 1, 7)
    else
      if focus == 1 then
        cursor.v = util.clamp(cursor.v + d, 1, 8)
      else
        local f = FIELDS[focus - 1]
        params:delta("v" .. cursor.v .. "_" .. f.id, d)
      end
      audition(cursor.v)
    end
  end
end

-- ------------------------------------------------------------------------
-- parameters

local STYLE_NAMES = {}
for i, s in ipairs(R.STYLES) do STYLE_NAMES[i] = s.name end

local function add_params()
  params:add_separator("glane", "glane")
  params:add_number("tempo", "tempo", 50, 200, 110)
  params:set_action("tempo", function() delay_time() end)
  params:add_option("rhythm", "rhythm", STYLE_NAMES, 1)
  params:add_control("shape", "shape (all voices)", controlspec.new(0, 100, "lin", 1, 65, "%"))
  params:set_action("shape", function(v)
    -- (not while the saved values are read: each voice keeps its own)
    if loading then return end
    for r = 1, 8 do params:set("v" .. r .. "_shape", v) end
  end)
  params:add_control("busy", "busy", controlspec.new(0, 100, "lin", 1, 50, "%"))
  params:add_control("swing", "swing (50: the rhythm's)", controlspec.new(0, 100, "lin", 1, 50, "%"))
  params:add_control("vary", "variation", controlspec.new(0, 100, "lin", 1, 25, "%"))
  params:add_option("fills", "fills", { "no", "every 4 bars", "every 8 bars" }, 2)
  params:add_option("chain", "chain", { "A", "A B", "A B C", "A B C D" }, 1)
  params:add_control("human", "human", controlspec.new(0, 100, "lin", 1, 40, "%"))
  params:add_option("key", "key", NOTES, 10)
  params:set_action("key", function() send_all() end)

  params:add_separator("glane_ear", "listening")
  params:add_option("listening", "listening", { "off", "on" }, 2)
  params:set_action("listening", function() update_listening() end)
  params:add_option("input", "listen to", { "the microphone", "the demo kitchen" }, 1)
  params:set_action("input", function() update_listening() end)
  params:add_option("monitor", "you listen on", { "speakers", "headphones" }, 1)
  params:set_action("monitor", function() update_listening() end)
  params:add_control("micgain", "mic gain", controlspec.new(0.25, 8, "exp", 0, 1, "x"))
  params:set_action("micgain", function(v) engine.micgain(v) end)
  params:add_control("sens", "sensitivity", controlspec.new(0, 100, "lin", 1, 60, "%"))
  params:set_action("sens", function(v) engine.thresh(0.6 - 0.45 * v / 100) end)
  params:add_control("demo_level", "demo kitchen level", controlspec.new(0, 1.5, "lin", 0.01, 0.6))
  params:set_action("demo_level", function(v) engine.demo_level(v) end)

  for r = 1, 8 do
    local p = "v" .. r .. "_"
    params:add_separator("glane_v" .. r, Bk.NAMES[r])
    params:add_number(p .. "pitch", "pitch (st)", -24, 24, 0)
    params:add_control(p .. "len", "length (ms)", controlspec.new(10, 1000, "exp", 1, ROLE_LEN[r] * 1000, "ms"))
    params:add_control(p .. "shape", "shape", controlspec.new(0, 100, "lin", 1, 65, "%"))
    params:add_control(p .. "level", "level (dB)", controlspec.new(-40, 6, "lin", 1, 0, "dB"))
    params:add_control(p .. "pan", "pan", controlspec.new(-100, 100, "lin", 1, ({ 0, 0, -15, 25, 30, -40, 40, -20 })[r], ""))
    params:add_control(p .. "echo", "echo", controlspec.new(0, 100, "lin", 1, 0, "%"))
    for _, k in ipairs(VPARAMS) do params:set_action(p .. k, function() send_voice(r) end) end
  end

  params:add_separator("glane_kits", "kits")
  params:add_number("kit_slot", "kit", 1, 8, 1)
  params:add_trigger("kit_save", "keep this kit")
  params:set_action("kit_save", function() save_kit(params:get("kit_slot")) end)
  params:add_trigger("kit_load", "load the kit")
  params:set_action("kit_load", function() load_kit(params:get("kit_slot")) end)

  params:add_separator("glane_fx", "effects")
  params:add_control("space", "reverb", controlspec.new(0, 1, "lin", 0.01, 0.1))
  params:set_action("space", function(v) engine.space(v) end)
  params:add_control("reverb_size", "reverb size", controlspec.new(0, 100, "lin", 1, 45, "%"))
  params:set_action("reverb_size", function(v) engine.fx("room", 0.05 + 0.9 * v / 100) end)
  params:add_option("echo_time", "echo time", { "1 step", "2 steps", "3 steps", "4 steps", "6 steps" }, 3)
  params:set_action("echo_time", function() delay_time() end)
  params:add_control("echo_fb", "echo repeats", controlspec.new(0, 90, "lin", 1, 35, "%"))
  params:set_action("echo_fb", function(v) engine.fx("dfb", v / 100) end)
  params:add_control("echo_tone", "echo brightness", controlspec.new(0, 100, "lin", 1, 50, "%"))
  params:set_action("echo_tone", function(v) engine.fx("dtone", util.clamp(600 * 2 ^ (5 * v / 100), 300, 18000)) end)
  params:add_control("comp", "compression", controlspec.new(0, 100, "lin", 1, 35, "%"))
  params:set_action("comp", function(v) engine.fx("comp", v / 100) end)
  params:add_control("drive", "saturation", controlspec.new(0, 100, "lin", 1, 0, "%"))
  params:set_action("drive", function(v) engine.fx("drive", v / 100) end)
  params:add_control("bass_eq", "bass", controlspec.new(-12, 12, "lin", 0.5, 0, "dB"))
  params:set_action("bass_eq", function(v) engine.fx("bass", v) end)
  params:add_control("treble", "treble", controlspec.new(-12, 12, "lin", 0.5, 0, "dB"))
  params:set_action("treble", function(v) engine.fx("treble", v) end)
  params:add_control("width", "stereo width", controlspec.new(0, 150, "lin", 1, 100, "%"))
  params:set_action("width", function() send_all() end)
  params:add_control("level", "level", controlspec.new(0, 1.5, "lin", 0.01, 1))
  params:set_action("level", function(v) engine.level(v) end)

  params:add_separator("glane_midi", "midi")
  params:add_option("midi_out", "midi out", { "off", "notes (GM drums)" }, 1)
  params:add_number("midi_dev", "out device", 1, 16, 1)
  params:set_action("midi_dev", function(v) m_out = midi.connect(v) end)
  params:add_number("midi_ch", "out channel", 1, 16, 10)
end

-- ------------------------------------------------------------------------

function init()
  splash_t0 = util.time()
  add_params()
  loading = true
  if util.file_exists(DATA .. "params.pset") then params:read(DATA .. "params.pset") end
  params:bang()
  loading = false
  update_listening()
  g.key = grid_key
  osc.event = osc_in
  clock.run(conductor)
  clock.run(dispatcher)
  clock.run(kitchen)
  clock.run(function()
    while true do
      clock.sleep(1 / 30)
      local ok, err = pcall(function()
        redraw()
        grid_redraw()
        expire_pending()
        measure_now()
        -- no sound for a while: say where the demo is
        if gleaning() and not input_demo() and #basket.sounds == 0 then
          if mic_level > 0.003 then silent_since = nil
          elseif not silent_since then silent_since = util.time()
          elseif util.time() - silent_since > 20 then
            silent_since = util.time() + 40
            say("silence? try the demo kitchen", 3)
          end
        end
      end)
      if not ok then print("glane: " .. tostring(err)) end
    end
  end)
  msg, msg_until = "listening... K3: build", util.time() + Splash.DUR + 3
end

function cleanup()
  util.make_dir(DATA)
  params:write(DATA .. "params.pset")
  osc.event = nil
end
