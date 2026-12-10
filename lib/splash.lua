-- the opening: sounds fall on the ground, each with its ripple; they are
-- gleaned one by one and fly up to build the title; then a row of steps
-- starts to run under it, and the title thumps on its beats, a drum
-- machine made of what was picked up. Silent; any key skips it.

local Title = include("lib/title")

local S = {}

S.DUR = 3.3
local WORD = "glane"
local SC = 3
local TY = 5                    -- the title's ascender line
local GROUND = 59
local PICK0, PICK_LETTER, PICK_CELL = 0.35, 0.2, 0.011
local FLY = 0.32
local SEQ0, STEP = 1.75, 0.055
local KICKS = { [0] = 3, [4] = 2, [8] = 3, [11] = 1, [12] = 2 }

local function ease(x) x = util.clamp(x, 0, 1); return 1 - (1 - x) ^ 3 end
local function lv(x) return util.clamp(math.floor(x + 0.5), 0, 15) end

-- the same scatter every time
local function hash(i, k)
  local h = math.sin(i * 12.9898 + k * 78.233) * 43758.5453
  return h - math.floor(h)
end

local cells, x0
local function layout()
  if cells then return end
  cells = Title.cell_list(WORD, SC)
  x0 = math.floor(64 - Title.cells(WORD) * SC / 2)
  for n, c in ipairs(cells) do
    c.gx = 6 + math.floor(hash(n, 1) * 114)
    c.gy = GROUND + math.floor(hash(n, 2) * 3)
    c.t_on = hash(n, 3) * 0.3
    c.t_pick = PICK0 + (c[3] - 1) * PICK_LETTER + (n % 9) * PICK_CELL
  end
end

-- how hard the title is struck now, by the running steps
local function thump(t)
  if t < SEQ0 then return 0 end
  local k = math.floor((t - SEQ0) / STEP)
  local a = (t - SEQ0) - k * STEP
  local w = KICKS[k % 16]
  if not w then return 0 end
  return w / 3 * math.exp(-a / 0.05)
end

function S.draw(t)
  layout()
  screen.clear()
  local fade = 1
  if t > S.DUR - 0.4 then fade = util.clamp((S.DUR - t) / 0.4, 0, 1) end
  local th = thump(t)
  local dy = (th > 0.5) and 1 or 0
  for n, c in ipairs(cells) do
    local tx, ty = x0 + c[1], TY + c[2] + dy
    if t >= c.t_on then
      if t < c.t_pick then
        -- on the ground, where it was heard, its ripple spreading
        local a = t - c.t_on
        if a < 0.18 then
          screen.level(lv(6 * (1 - a / 0.18) * fade))
          screen.move(c.gx + 2 + a * 30, c.gy + 1)
          screen.circle(c.gx + 1, c.gy + 1, 1 + a * 30)
          screen.stroke()
        end
        screen.level(lv(5 * fade))
        screen.rect(c.gx, c.gy, 2, 2)
        screen.fill()
      else
        local a = t - c.t_pick
        if a < FLY then
          -- picked up, flying to its place in an arc
          local e = ease(a / FLY)
          local x = c.gx + (tx - c.gx) * e
          local y = c.gy + (ty - c.gy) * e - math.sin(e * math.pi) * 12
          screen.level(lv(3 * fade))
          screen.move(x + 1, y + 3)
          screen.line(x + 1, y + 6)
          screen.stroke()
          screen.level(lv(9 * fade))
          screen.rect(math.floor(x + 0.5), math.floor(y + 0.5), 2, 2)
          screen.fill()
        else
          -- in its place: a flash as it lands, then lit with the beat
          local land = math.exp(-(a - FLY) / 0.12)
          screen.level(lv((11 + 4 * land + 4 * th) * fade))
          screen.rect(tx, ty, SC, SC)
          screen.fill()
        end
      end
    end
  end
  -- the steps, running under the title
  if t > SEQ0 - 0.25 then
    local appear = util.clamp((t - SEQ0 + 0.25) / 0.25, 0, 1)
    local head = math.floor((t - SEQ0) / STEP)
    for k = 0, 15 do
      local x = 10 + k * 7
      local l = KICKS[k] and 7 or 2
      if t >= SEQ0 then
        local since = ((head - k) % 16) * STEP + ((t - SEQ0) - head * STEP)
        if head >= k then l = l + 8 * math.exp(-since / 0.09) end
      end
      screen.level(lv(l * appear * fade))
      screen.rect(x, 42, 4, 4)
      screen.fill()
    end
  end
  -- the line under it
  if t > SEQ0 + 0.2 then
    local a = util.clamp((t - SEQ0 - 0.2) / 0.4, 0, 1)
    screen.font_face(1)
    screen.font_size(8)
    screen.level(lv(6 * a * fade))
    screen.move(64, 60)
    screen.text_center("the room is your drum kit")
  end
  screen.update()
end

return S
