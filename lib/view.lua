-- the screen: three pages.
--   the basket   what was gleaned: each sound falls in and lies with its
--                family (a thud, a knock, a clank, a ring, a rattle, a tick)
--   the pattern  the eight voices and their sixteen steps
--   the voice    one voice: its sound's outline, what it was, and how it
--                is played

local Title = include("lib/title")

local V = {}

local FAM = { "thud", "knock", "clank", "ring", "rattle", "tick" }
local FAM_I = {}
for i, f in ipairs(FAM) do FAM_I[f] = i end
V.FAM_I = FAM_I

local function lv(x) return util.clamp(math.floor(x + 0.5), 0, 15) end

local function text(x, y, s, l, align)
  screen.level(lv(l))
  screen.move(x, y)
  if align == "r" then screen.text_right(s)
  elseif align == "c" then screen.text_center(s)
  else screen.text(s) end
end

-- a sound's glyph, its centre at x, y, k its size (1-3)
function V.glyph(fam, x, y, k, l)
  local r = 1 + k * 0.6
  screen.level(lv(l))
  if fam == "thud" then
    screen.move(x + r, y)
    screen.circle(x, y, r)
    screen.fill()
  elseif fam == "knock" then
    local w = math.floor(r * 1.6 + 0.5)
    screen.rect(math.floor(x - w / 2 + 0.5), math.floor(y - w / 2 + 0.5), w, w)
    screen.fill()
  elseif fam == "clank" then
    screen.move(x - r - 0.5, y + r * 0.8)
    screen.line(x + r + 0.5, y + r * 0.8)
    screen.line(x, y - r * 1.1)
    screen.close()
    screen.fill()
  elseif fam == "ring" then
    screen.move(x + r + 0.5, y)
    screen.circle(x, y, r + 0.5)
    screen.stroke()
  elseif fam == "rattle" then
    screen.move(x - r, y - r)
    screen.line(x + r, y + r)
    screen.move(x + r, y - r)
    screen.line(x - r, y + r)
    screen.stroke()
  else
    screen.rect(math.floor(x - 1), math.floor(y), 1, 1)
    screen.rect(math.floor(x + 1), math.floor(y - 1), 1, 1)
    screen.fill()
  end
end

-- ------------------------------------------------------------------------
-- the header

local function page_dots(page)
  for i = 1, 3 do
    screen.level((i == page) and 12 or 2)
    screen.rect(117 + (i - 1) * 4, 1, 2, 2)
    screen.fill()
  end
end

local function ear(d, now)
  if d.listening then
    local r = 1.5 + util.clamp(d.level * 2.5, 0, 1.5)
    screen.level(lv(5 + 10 * util.clamp(d.level * 3, 0, 1)))
    screen.move(3 + r, 4)
    screen.circle(3, 4, r)
    screen.fill()
    if d.heard_age and d.heard_age < 0.3 then
      local a = d.heard_age / 0.3
      screen.level(lv(8 * (1 - a)))
      screen.move(3 + 3 + a * 5, 4)
      screen.circle(3, 4, 3 + a * 5)
      screen.stroke()
    end
  else
    screen.level(4)
    screen.rect(1, 1, 2, 6)
    screen.rect(4, 1, 2, 6)
    screen.fill()
  end
end

-- ------------------------------------------------------------------------
-- the basket

local BX0, BX1, BY0, BY1 = 16, 112, 33, 63     -- its rim and its foot
local SLANT = 9

local function basket_shape(l)
  -- the weave: bands of short strokes, offset row by row
  screen.level(lv(l * 0.25))
  for row = 0, 5 do
    local y = BY0 + 4 + row * 5
    local f = (y - BY0) / (BY1 - BY0)
    local xa, xb = BX0 + SLANT * f + 3, BX1 - SLANT * f - 3
    local x = xa + ((row % 2) * 3)
    while x < xb do
      screen.move(x, y)
      screen.line(x + 3, y)
      x = x + 6
    end
  end
  screen.stroke()
  -- the sides and the foot
  screen.level(lv(l * 0.6))
  screen.move(BX0, BY0)
  screen.line(BX0 + SLANT, BY1)
  screen.line(BX1 - SLANT, BY1)
  screen.line(BX1, BY0)
  screen.stroke()
  -- the rim
  screen.level(lv(l))
  screen.move(BX0 - 2, BY0)
  screen.line(BX1 + 2, BY0)
  screen.stroke()
  screen.level(lv(l * 0.4))
  screen.move(BX0 - 1, BY0 + 2)
  screen.line(BX1 + 1, BY0 + 2)
  screen.stroke()
end

local function col_x(fi) return 28 + (fi - 1) * 14.4 end

-- where each sound lies: in its family's heap, the newest fifteen (rows
-- of four, three, three, two, two, one: a mound)
local ROWS = { 4, 3, 3, 2, 2, 1 }
local ROW_X = { [1] = { 0 }, [2] = { -1.8, 1.8 }, [3] = { -3.6, 0, 3.6 }, [4] = { -5.4, -1.8, 1.8, 5.4 } }
function V.pile(sounds)
  local byf, place = {}, {}
  for _, s in ipairs(sounds) do
    local fi = FAM_I[s.family] or 2
    byf[fi] = byf[fi] or {}
    table.insert(byf[fi], s)
  end
  for fi, list in pairs(byf) do
    local first = math.max(1, #list - 14)
    local row, k = 1, 0
    for i = first, #list do
      k = k + 1
      if k > ROWS[row] then row, k = row + 1, 1 end
      local xs = ROW_X[ROWS[row]]
      place[list[i]] = { x = col_x(fi) + xs[k], y = BY1 - 5 - (row - 1) * 3.6 }
    end
  end
  return place
end

local function size_of(s, med)
  local q = s.peak / math.max(med or 0.05, 1e-4)
  return (q > 1.6) and 3 or ((q > 0.6) and 2 or 1)
end

local function draw_basket(d, now, fade)
  fade = fade or 1
  basket_shape(9 * fade)
  local place = V.pile(d.sounds)
  for _, s in ipairs(d.sounds) do
    local p = place[s]
    if p then
      local age = now - (s.shown or 0)
      local k = size_of(s, d.med)
      local hl = d.pick_glow and d.pick_glow[s]
      if age < 0.55 then
        -- falling in: from where it sits in the spectrum
        local fx = 8 + util.clamp((s.c + 2) / 6, 0, 1) * 112
        local e = util.clamp(age / 0.45, 0, 1)
        local x = fx + (p.x - fx) * e
        local y = 10 + (p.y - 10) * (e * e)
        if age > 0.45 then y = p.y - math.sin((age - 0.45) / 0.1 * math.pi) * 2 end
        V.glyph(s.family, x, y, k, 15 * fade)
      else
        -- a sound of the kit jumps when its voice plays; each one edged
        -- in black, so that a heap still shows its sounds
        local y = p.y - (hl and 1 or 0)
        if s.family == "thud" or s.family == "knock" or s.family == "clank" then V.glyph(s.family, p.x, y, k + 1, 0) end
        V.glyph(s.family, p.x, y, k, ((hl and 15) or (5 + 2 * k)) * fade)
      end
    end
  end
end

function V.basket(d, now)
  ear(d, now)
  text(10, 7, d.source, 10)
  text(113, 7, d.bpm .. " bpm", 6, "r")
  page_dots(1)
  local n = (#d.sounds == 1) and "1 sound" or (#d.sounds .. " sounds")
  text(10, 17, (d.listening or d.paused) and n or "not listening", 3)
  text(113, 17, "shape " .. d.shape .. "%", 3, "r")
  draw_basket(d, now)
  if #d.sounds == 0 then
    local w = math.sin(now * 3) * 0.5 + 0.5
    text(64, 52, d.listening and "make some noise" or "K1+K2: listen", 4 + 3 * w, "c")
  elseif d.playing and d.step then
    -- the steps, small, along the rim
    for s = 1, 16 do
      screen.level((s == d.step) and 12 or (((s - 1) % 4 == 0) and 3 or 1))
      screen.rect(BX0 + 2 + (s - 1) * 6, BY0 - 4, 4, 1)
      screen.fill()
    end
  end
end

-- the kit being built: the chosen sounds leave the basket for their rows
function V.build(d, now)
  local t = d.build.t
  local fade = util.clamp(1 - t / 0.5, 0, 1)
  if fade > 0 then draw_basket(d, now, fade) end
  for r = 1, 8 do
    local b = d.build.from[r]
    if b then
      local a = util.clamp((t - (r - 1) * 0.04) / 0.5, 0, 1)
      local e = 1 - (1 - a) ^ 3
      local tx, ty = 7, 11 + (r - 1) * 7
      local x = b.x + (tx - b.x) * e
      local y = b.y + (ty - b.y) * e - math.sin(e * math.pi) * 10
      V.glyph(b.family, x, y, 2, 15)
      if a >= 1 then text(12, ty + 3, V.SHORT[r], 6 * util.clamp((t - 0.55) / 0.2, 0, 1)) end
    end
  end
end

-- ------------------------------------------------------------------------
-- the pattern

V.SHORT = { "kik", "snr", "clp", "hat", "opn", "pc1", "pc2", "odd" }
local CELL_L = { 4, 9, 15 }

function V.pattern(d, now)
  local reveal = d.reveal
  -- the pattern letters and where the phrase is
  for i = 1, 4 do
    local on = (i == d.pat_i)
    local inchain = i <= d.chain
    screen.level(on and 15 or (inchain and 5 or 1))
    screen.move(1 + (i - 1) * 7, 6)
    screen.text(("ABCD"):sub(i, i))
  end
  if d.playing and d.bar then
    for b = 1, 4 do
      screen.level((b == d.bar) and 12 or 2)
      screen.rect(32 + (b - 1) * 4, 3, 3, 2)
      screen.fill()
    end
  end
  if d.fill then text(52, 6, "fill", 8) end
  text(113, 6, d.bpm .. " bpm", 6, "r")
  page_dots(2)
  -- the playhead
  if d.playing and d.step then
    screen.level(2)
    screen.rect(16 + (d.step - 1) * 7 - 1, 8, 8, 56)
    screen.fill()
  end
  for v = 1, 8 do
    local y = 8 + (v - 1) * 7
    local hit = d.lit[v] and (now - d.lit[v]) or 9
    local lab = 4
    if d.muted[v] then lab = 1 end
    if hit < 0.15 then lab = 15 - hit * 40 end
    text(0, y + 6, V.SHORT[v], lab)
    if d.locked[v] then
      screen.level(6)
      screen.rect(13, y + 1, 1, 1)
      screen.fill()
    end
    for s = 1, 16 do
      local x = 16 + (s - 1) * 7
      local vis = (not reveal) or (s - 1) / 16 <= reveal
      local val = d.pat[v][s]
      local extra = d.extra and d.extra[v] and d.extra[v][s]
      if vis then
        if val > 0 then
          local l = CELL_L[val]
          if d.muted[v] then l = math.max(1, l // 3) end
          local struck = (d.playing and s == d.step and hit < 0.12)
          if struck then l = 15 end
          screen.level(l)
          if (d.chance[v][s] or 1) < 1 then
            screen.rect(x + 0.5, y + 1.5, 5, 4)
            screen.stroke()
            if d.chance[v][s] < 0.5 then
              screen.rect(x + 2, y + 3, 2, 1)
              screen.fill()
            end
          else
            screen.rect(x, y + 1, 6, 5)
            screen.fill()
          end
        elseif extra and extra > 0 then
          screen.level(5)
          screen.rect(x + 0.5, y + 1.5, 5, 4)
          screen.stroke()
        else
          screen.level(((s - 1) % 4 == 0) and 3 or 1)
          screen.rect(x + 2, y + 3, 2, 1)
          screen.fill()
        end
      end
    end
  end
  -- the cursor
  if d.cursor then
    local x, y = 16 + (d.cursor.s - 1) * 7, 8 + (d.cursor.v - 1) * 7
    local b = 0.5 + 0.5 * math.cos(now * 8)
    screen.level(lv(6 + 9 * b))
    screen.rect(x - 0.5, y + 0.5, 7, 6)
    screen.stroke()
  end
end

-- ------------------------------------------------------------------------
-- the voice

local function lock_glyph(x, y, l)
  screen.level(l)
  screen.rect(x, y + 3, 6, 4)
  screen.fill()
  screen.move(x + 4.5, y + 3)
  screen.line(x + 4.5, y + 1)
  screen.curve(x + 4.5, y - 0.5, x + 1.5, y - 0.5, x + 1.5, y + 1)
  screen.line(x + 1.5, y + 3)
  screen.stroke()
end

function V.voice(d, now)
  local vd = d.voice
  local tl = (d.focus == 1) and 15 or 10
  Title.draw(vd.name, 1, 1, 2, function() return 0, 0, tl end, false)
  page_dots(3)
  -- the candidates, and the lock
  for k = 1, vd.n_cand do
    local x = 104 + (k - 1) * 6
    screen.level((k == vd.cand) and 15 or 3)
    if k == vd.cand then
      screen.rect(x, 8, 4, 4)
      screen.fill()
    else
      screen.rect(x + 0.5, 8.5, 3, 3)
      screen.stroke()
    end
  end
  if vd.locked then lock_glyph(120, 14, 12) end
  -- the sound's outline: as played (bright) and the rest of it (dim)
  local cy = 33
  if vd.wave then
    local n = #vd.wave
    local cut = vd.len / math.max(vd.secs, 0.01)
    for i = 1, n do
      local a = util.clamp(vd.wave[i] * vd.gainview, 0, 1) * 9
      local x = 2 + (i - 1) * 2
      local inside = (i - 1) / n < cut
      screen.level(inside and 9 or 2)
      screen.move(x + 0.5, cy - a - 0.5)
      screen.line(x + 0.5, cy + a + 0.5)
      screen.stroke()
    end
    -- where the sound is now, as it plays
    if vd.play_age and vd.play_age < vd.len then
      local px = 2 + util.clamp(vd.play_age * vd.rate / math.max(vd.secs, 0.01), 0, 1) * n * 2
      screen.level(15)
      screen.move(px + 0.5, cy - 11)
      screen.line(px + 0.5, cy + 11)
      screen.stroke()
    end
  else
    screen.level(2)
    screen.move(2, cy)
    screen.line(97, cy)
    screen.stroke()
    text(50, cy - 3, vd.empty_msg or "no sound yet", 4, "c")
  end
  -- what it was
  if vd.family then
    V.glyph(vd.family, 112, 28, 3, 10)
    text(112, 40, vd.family, 4, "c")
    if vd.age then text(112, 47, vd.age, 3, "c") end
  end
  -- how it plays
  local F = vd.fields
  local function field(i, x, y)
    local f = F[i]
    text(x, y, f.label .. " " .. f.value, (d.focus == i + 1) and 15 or 4)
  end
  field(1, 1, 54)
  field(2, 46, 54)
  field(3, 92, 54)
  field(4, 1, 63)
  field(5, 46, 63)
  field(6, 92, 63)
end

-- ------------------------------------------------------------------------

function V.message(s)
  local a, b = s, nil
  if screen.text_extents(s) > 112 then
    -- two lines, parted at the space nearest the middle
    local at
    for i in s:gmatch("() ") do
      if not at or math.abs(i - #s / 2) < math.abs(at - #s / 2) then at = i end
    end
    if at then a, b = s:sub(1, at - 1), s:sub(at + 1) end
  end
  local w = math.min(124, math.max(screen.text_extents(a), b and screen.text_extents(b) or 0) + 12)
  local h = b and 24 or 15
  local x = math.floor(64 - w / 2)
  screen.level(0)
  screen.rect(x, 23, w, h)
  screen.fill()
  screen.level(8)
  screen.rect(x + 0.5, 23.5, w - 1, h - 1)
  screen.stroke()
  text(64, 33, a, 15, "c")
  if b then text(64, 42, b, 15, "c") end
end

function V.draw(d, now)
  screen.clear()
  screen.font_face(1)
  screen.font_size(8)
  screen.line_width(1)
  if d.build then V.build(d, now)
  elseif d.page == 1 then V.basket(d, now)
  elseif d.page == 2 then V.pattern(d, now)
  else V.voice(d, now) end
  if d.msg then V.message(d.msg) end
  screen.update()
end

return V
