-- Original 128x64 script by PlatyFPV: https://github.com/platy4/platys-long-range-luas
-- (this widget port for color radios / RadioMaster TX15 lives in a fork of it).
-- QFlght for color EdgeTX radios: the QFlght in-flight screen (quadcopters) as a widget,
-- laid out for the RadioMaster TX15 (480x320). Full screen, or a one-zone layout with or
-- without the top bar (480x275); any zone down to 300x200 keeps the full layout, smaller
-- ones get a two-line summary.
-- Attitude with the ground edge on a -30 deg cruise line, speed / altitude pointers,
-- vertical speed, pack voltage / current / capacity used, home arrow + distance, heading
-- tape with home, flight mode. Telemetry: ExpressLRS (CRSF), Betaflight or INAV (sensors
-- RQly, Ptch, Roll, GSpd, Alt or GAlt, VSpd, Hdg or Yaw, GPS, Sats, FM, Curr, RxBt, Capa).
-- Every value is the last packet received: "LQ 96" while the link is up, "LOST <age>"
-- (inverted) once it drops, "NO DATA" (inverted) before the first.
-- Install: /WIDGETS/QFLGHT/main.lua. EdgeTX 2.11+ (TX15: 2.12+).

-- ======================= settings =======================
local SAMPLE_T  = 20     -- shown: telemetry read every 20 x 10 ms (ELRS sends a few Hz)
local BG_T      = 50     -- hidden: link, GPS and arming only (home), every 500 ms
local HOME_SATS = 5      -- satellites needed before a position may become home
local REHOME_M  = 30     -- arming within this of home = new home; farther (turtle) keeps it
local PITCH_DIR = 1      -- -1 if the screen pitches the wrong way (BF and INAV: 1)
local ROLL_DIR  = 1      -- -1 if the screen rolls the wrong way
local SKY = lcd.RGB(20, 70, 140)   -- attitude colors; lcd.RGB(0, 0, 0) and
local GND = lcd.RGB(110, 70, 30)   -- lcd.RGB(255, 255, 255) give the B&W look
-- ========================================================

local getValue, getTime, getFieldInfo, getDateTime = getValue, getTime, getFieldInfo, getDateTime
local fmt, byte, sub, floor = string.format, string.byte, string.sub, math.floor
local sqrt, sin, cos, abs = math.sqrt, math.sin, math.cos, math.abs
local atan2 = math.atan2 or math.atan            -- 5.3 without compat: atan(y, x)
local text, fill, line, tri, size = lcd.drawText, lcd.drawFilledRectangle, lcd.drawLine,
  lcd.drawFilledTriangle, lcd.sizeText
local SML, MID, DBL, BLD = SMLSIZE, MIDSIZE, DBLSIZE, BOLD
local INV, RGT, CTR, DOT, SOL = INVERS, RIGHT, CENTER, DOTTED, SOLID
local FG, BG = lcd.RGB(255, 255, 255), lcd.RGB(0, 0, 0)

-- ---------------------------------------------------------------- telemetry
local idQ, idP, idR, idY, idV, idA, idE, idZ, idH, idG, idS, idF, idC, idB, idM
local tRes, tS, tLive, live, seen = -1000, -1000, 0, false, false
local LQ, P, RL, HDG, VN, REL            -- shown values (rounded); nil = not sent
local sLQ, sSPD, sALT, uALT, sAMP, sVLT, sDST, uDST = "--", "--", "--", "M", "--", "--", "--", ""
local sCAP, sFM, FM = "--", "--"
local SPD, ALT, AMP, VLT, CAP
local LA, LO, HLA, HLO, HA, COSH, CLA, CLO, armed

local function fid(n) local f = getFieldInfo(n) return f and f.id end

-- 850 M, 1.25 KM, 12.6 KM (rounded with integers: no %f edge cases at 9.995 km)
local function km(m)
  local s = ""
  if m < 0 then s = "-"; m = -m end
  if m < 999.5 then
    m = floor(m + 0.5)
    return fmt("%s%d", m > 0 and s or "", m), "M"
  end
  if m < 9995 then
    m = floor(m / 10 + 0.5)
    return fmt("%s%d.%02d", s, floor(m / 100), m % 100), "KM"
  end
  m = floor(m / 100 + 0.5)
  return fmt("%s%d.%d", s, floor(m / 10), m % 10), "KM"
end

local function setHome(la, lo)
  HLA, HLO, COSH = la, lo, cos(la * 0.01745329)
  HA = idE and getValue(idE) or nil   -- GPS altitude at home (only used without "Alt")
end

-- GPS fix and home: the last 5+ sat fix before arming (FM sensor), else the first one
local function gps(f)
  local g = idG and getValue(idG)
  if type(g) ~= "table" then return end
  local la, lo = g.lat, g.lon
  if not (la and lo) or (la == 0 and lo == 0) or la > 90 or la < -90 or lo > 180 or lo < -180 then return end
  LA, LO = la, lo
  local s = idS and getValue(idS) or 0
  if idF then
    -- Disarmed: Betaflight appends '*', '!' or '?'; INAV sends "OK", "WAIT" or "!ERR".
    -- "!FS!" is sent armed or not: failsafe keeps the previous state.
    local arm = armed
    if f ~= "!FS!" then
      local c = type(f) == "string" and byte(f, -1)
      arm = c and c ~= 42 and c ~= 33 and c ~= 63 and f ~= "OK" and f ~= "WAIT" and f ~= "!ERR" or false
    end
    if arm and armed == false then            -- arming seen (never guessed mid-air)
      local cla, clo, r = CLA or la, CLO or lo, REHOME_M / 111195
      if not HLA or (abs(cla - HLA) < r and abs(clo - HLO) * COSH < r) then setHome(cla, clo) end
    end
    if not arm and s >= HOME_SATS then CLA, CLO = la, lo end
    armed = arm
  elseif not HLA and s >= HOME_SATS then
    setHome(la, lo)
  end
end

local function sample(t, full)
  if not (idQ and idP and idR and idY and idV and idA and idE and idZ and idH and idG and idS
      and idF and idC and idB and idM) and t - tRes > 200 then
    tRes = t                                  -- sensors appear once discovered: look again
    idQ = idQ or fid("RQly"); idP = idP or fid("Ptch"); idR = idR or fid("Roll")
    idY = idY or fid("Yaw"); idV = idV or fid("GSpd"); idA = idA or fid("Alt")
    idE = idE or fid("GAlt"); idZ = idZ or fid("VSpd"); idH = idH or fid("Hdg")
    idG = idG or fid("GPS"); idS = idS or fid("Sats"); idF = idF or fid("FM")
    idC = idC or fid("Curr"); idB = idB or fid("RxBt"); idM = idM or fid("Capa")
  end
  local q = idQ and getValue(idQ) or 0
  if type(q) ~= "number" or q <= 0 then       -- link gone (sensors read 0): hold the last packet
    live = false
    return
  end
  if not live then                            -- link up: show only what this quad sends
    live, seen = true, true
    P, RL, HDG, VN, REL, SPD, ALT, AMP, VLT, CAP, LA, LO, FM = nil
    sSPD, sALT, uALT, sAMP, sVLT, sDST, uDST, sCAP, sFM = "--", "--", "M", "--", "--", "--", "", "--", "--"
    if armed == false then HLA, HLO, CLA = nil end   -- lost while disarmed: new flight
  end                                         -- (lost while armed: same flight, home kept)
  tLive = t
  q = floor(q)
  if q ~= LQ then LQ, sLQ = q, fmt("LQ %d", q) end
  local f = idF and getValue(idF)             -- flight mode: shown as sent, at most 9 chars
  if f ~= FM then
    FM = f
    sFM = type(f) == "string" and f ~= "" and (#f > 9 and sub(f, 1, 9) or f) or "--"
  end
  gps(f)
  if not full then return end
  local v
  if idP then                                 -- attitude: radians -> whole degrees
    P = floor(getValue(idP) * -57.29578 * PITCH_DIR + 0.5)   -- BF, INAV send + = nose down
    RL = floor(getValue(idR) * 57.29578 * ROLL_DIR + 0.5)
  end
  if idV then
    v = floor(getValue(idV) + 0.5)
    if v ~= SPD then SPD, sSPD = v, fmt("%d", v) end
  end
  v = idA and getValue(idA) or (idE and HA and getValue(idE) - HA)
  if v then
    v = floor(v + 0.5)
    if v ~= ALT then ALT = v; sALT, uALT = km(v) end
  end
  if idZ then                                 -- vertical speed -> chevron length, sqrt scale
    v = floor(getValue(idZ) * 10 + 0.5)       -- 0.1 m/s; 20 units at 10 m/s, at least 4
    local n = 0
    if v >= 1 or v <= -1 then
      n = v < 0 and -v or v
      n = n < 100 and floor(20 * sqrt(n / 100) + 0.5) or 20
      if n < 4 then n = 4 end
      if v < 0 then n = -n end
    end
    VN = n
  end
  if idC then
    v = floor(getValue(idC) * 10 + 0.5)
    if v ~= AMP then AMP, sAMP = v, fmt("%.1f", v / 10) end
  end
  if idB then
    v = floor(getValue(idB) * 10 + 0.5)
    if v ~= VLT then VLT, sVLT = v, fmt("%.1f", v / 10) end
  end
  if idM then                                 -- capacity used: mAh -> Ah, 2 decimals
    v = floor(getValue(idM) / 10 + 0.5)
    if v > 999999 then v = 999999 elseif v < -999999 then v = -999999 end
    if v ~= CAP then
      CAP = v
      local a = v < 0 and -v or v
      sCAP = fmt("%s%d.%02d", v < 0 and "-" or "", floor(a / 100), a % 100)
    end
  end
  v = idH and getValue(idH) or (idY and getValue(idY) * 57.29578)
  if v then HDG = floor(v + 0.5) % 360 end
  if LA and HLA then                          -- home: distance, and direction off the nose
    local dy = (HLA - LA) * 111195
    local dl = HLO - LO
    if dl > 180 then dl = dl - 360 elseif dl < -180 then dl = dl + 360 end
    local dx = dl * 111195 * COSH
    local d = sqrt(dx * dx + dy * dy)
    sDST, uDST = km(d)
    v = nil                                   -- under 10 m the direction is GPS noise
    if HDG and d >= 10 then v = floor((atan2(dx, dy) * 57.29578 - HDG + 540.5) % 360) - 180 end
    REL = v
  end
end

-- ---------------------------------------------------------------- layout
local function layout(w, h)
  local L = { w = w, h = h, small = w < 300 or h < 200 }
  if L.small then return L end
  local big = h >= 260
  L.th = big and 46 or 40                     -- heading tape: y ty..h-1
  L.ty = h - L.th
  L.vw = w >= 400 and 22 or 16                -- vertical speed bar right of the window
  L.x1 = w - L.vw - 3                         -- attitude window x 0..x1, y y0..y1
  L.y0, L.y1 = 35, L.ty - 1
  L.cx, L.cy = L.x1 / 2, (L.y0 + L.y1) / 2
  L.cxi, L.cyi = floor(L.cx + 0.5), floor(L.cy + 0.5)
  L.k = (L.y1 - L.y0 + 1) / 90                -- px per degree of pitch (+-45 deg in view)
  L.hk = w / 128                              -- tape: px per degree of heading
  L.s = w >= 400 and 3 or 2                   -- aircraft symbol scale
  L.pf = big and DBL or MID                   -- speed / altitude pointer font
  L.vmax = floor((L.y1 - L.y0) * 0.45)        -- vertical speed: px at 10 m/s
  return L
end

-- ---------------------------------------------------------------- drawing
local function fage(s)
  if s < 60 then return fmt("%ds", s) end
  local m = floor(s / 60)
  if s < 600 then return fmt("%dm%02ds", m, s % 60) end
  if s < 3600 then return fmt("%dm", m) end
  local h = floor(s / 3600)
  if s < 36000 then return fmt("%dh%02dm", h, m % 60) end
  return fmt("%dh", h < 9999 and h or 9999)
end

-- ground: the window rectangle cut by the half-plane (x-cx)*sa + (y-cy)*ca >= v0, as a fan
-- of triangles; the fan's inner edges are drawn again so no seam can show between them
local GX, GY = { 0, 0, 0, 0, 0, 0 }, { 0, 0, 0, 0, 0, 0 }
local CXS, CYS = { 0, 1, 1, 0 }, { 0, 0, 1, 1 }    -- corners TL TR BR BL (0: low, 1: high)
local function ground(L, sa, ca, v0)
  local x0, y0, x1, y1, cx, cy = 0, L.y0, L.x1, L.y1, L.cx, L.cy
  local n, ax, ay = 0, x0, y1                 -- walk the edges from the bottom left corner
  local fa = (ax - cx) * sa + (ay - cy) * ca - v0
  for i = 1, 4 do
    local bx, by = CXS[i] == 0 and x0 or x1, CYS[i] == 0 and y0 or y1
    local fb = (bx - cx) * sa + (by - cy) * ca - v0
    if (fa >= 0) ~= (fb >= 0) then            -- the edge crosses the ground line
      local k = fa / (fa - fb)
      n = n + 1; GX[n], GY[n] = floor(ax + (bx - ax) * k + 0.5), floor(ay + (by - ay) * k + 0.5)
    end
    if fb >= 0 then n = n + 1; GX[n], GY[n] = bx, by end
    ax, ay, fa = bx, by, fb
  end
  for i = 2, n - 1 do tri(GX[1], GY[1], GX[i], GY[i], GX[i + 1], GY[i + 1], GND) end
  for i = 3, n - 1 do line(GX[1], GY[1], GX[i], GY[i], SOL, GND) end
end

-- the line through (hx, hy) along (ca, -sa), clipped to the window's pixels
local function clip(L, hx, hy, sa, ca)
  local u0, u1 = -2000, 2000
  if ca ~= 0 then
    local p, q = (-0.49 - hx) / ca, (L.x1 + 0.49 - hx) / ca
    if p > q then p, q = q, p end
    if p > u0 then u0 = p end
    if q < u1 then u1 = q end
  elseif hx < -0.49 or hx > L.x1 + 0.49 then return end
  if sa ~= 0 then
    local p, q = (hy - L.y1 - 0.49) / sa, (hy - L.y0 + 0.49) / sa
    if p > q then p, q = q, p end
    if p > u0 then u0 = p end
    if q < u1 then u1 = q end
  elseif hy < L.y0 - 0.49 or hy > L.y1 + 0.49 then return end
  if u0 > u1 then return end
  return floor(hx + u0 * ca + 0.5), floor(hy - u0 * sa + 0.5), floor(hx + u1 * ca + 0.5),
    floor(hy - u1 * sa + 0.5)
end

local function house(x, y)                    -- 15x15 home glyph, top left at x, y
  tri(x + 7, y, x, y + 7, x + 14, y + 7, FG)
  fill(x + 2, y + 7, 11, 8, FG); fill(x + 6, y + 10, 3, 5, BG)
end

local function chev(x, y, d)                  -- 8x15 < or >
  if d < 0 then tri(x, y + 7, x + 7, y, x + 7, y + 14, FG) else tri(x + 7, y + 7, x, y, x, y + 14, FG) end
end

local function arrow(x, y, r, ang)            -- home arrow, pointing ang deg right of the nose
  local a = ang * 0.017453293
  local c, s = cos(a) * r, sin(a) * r
  local tx, ty = floor(x + s + 0.5), floor(y - c + 0.5)                    -- tip (0, -r)
  local lx, ly = floor(x - 0.72 * c - 0.8 * s + 0.5), floor(y - 0.72 * s + 0.8 * c + 0.5)
  local rx, ry = floor(x + 0.72 * c - 0.8 * s + 0.5), floor(y + 0.72 * s + 0.8 * c + 0.5)
  local nx, ny = floor(x - 0.3 * s + 0.5), floor(y + 0.3 * c + 0.5)        -- notch (0, 0.3r)
  tri(tx, ty, lx, ly, nx, ny, FG); tri(tx, ty, nx, ny, rx, ry, FG)
  line(tx, ty, nx, ny, SOL, FG)
end

-- speed / altitude: big number + small unit on a black patch ending in a point at the aircraft
local function pointer(L, x, num, unit, right)
  local f, cy = L.pf, L.cyi
  local nw = size(num, f)
  local w = nw + 4 + size(unit, SML)
  local bx = right and x - w - 1 or x
  local x0, x1 = bx - 3, bx + w + 2
  fill(x0, cy - 17, x1 - x0 + 1, 34, BG)
  if right then tri(x0 - 1, cy - 17, x0 - 1, cy + 16, x0 - 17, cy, BG)
  else tri(x1 + 1, cy - 17, x1 + 1, cy + 16, x1 + 17, cy, BG) end
  local top, bot = 20, 11                     -- DBLSIZE digits: y+9..+31, MIDSIZE: y+6..+23
  if f ~= DBL then top, bot = 15, 8 end
  text(bx, cy - top, num, f + FG)
  text(bx + nw + 4, cy + bot - 13, unit, SML + FG)   -- unit on the number's baseline
end

local function small(yc, num, unit)           -- MIDSIZE number + SMLSIZE unit on a black patch
  local nw = size(num, MID)
  fill(0, yc - 13, nw + size(unit, SML) + 12, 27, BG)
  text(3, yc - 14, num, MID + FG)
  text(nw + 7, yc - 4, unit, SML + FG)
end

-- aircraft symbol: the B&W one (centre square at 59..63, 29..33) scaled s times
local function sym(L)
  local s, ox, oy = L.s, L.cxi - 61 * L.s, L.cyi - 31 * L.s
  fill(ox + 44 * s, oy + 29 * s, 14 * s, 4 * s, BG); fill(ox + 55 * s, oy + 29 * s, 3 * s, 6 * s, BG)
  fill(ox + 45 * s, oy + 30 * s, 12 * s, 2 * s, FG); fill(ox + 56 * s, oy + 32 * s, s, 2 * s, FG)
  fill(ox + 65 * s, oy + 29 * s, 14 * s, 4 * s, BG); fill(ox + 65 * s, oy + 29 * s, 3 * s, 6 * s, BG)
  fill(ox + 66 * s, oy + 30 * s, 12 * s, 2 * s, FG); fill(ox + 66 * s, oy + 32 * s, s, 2 * s, FG)
  fill(ox + 59 * s, oy + 29 * s, 5 * s, 5 * s, BG); fill(ox + 60 * s, oy + 30 * s, 3 * s, 3 * s, FG)
end

local LBL = { [-90] = "-90", [-60] = "-60", [30] = "30", [60] = "60", [90] = "90" }
local CMP = { [0] = "N", "3", "6", "E", "12", "15", "S", "21", "24", "W", "30", "33" }

local function flag(t, x, y, f)
  if live then text(x, y, sLQ, f + FG)
  elseif seen then text(x, y, "LOST " .. fage(floor((t - tLive) / 100)), f + INV + FG)
  else text(x, y, "NO DATA", f + INV + FG) end
end

local function draw(L, t)
  local w, h = L.w, L.h
  fill(0, 0, w, h, BG)
  if L.small then                             -- zone too small for the screen: two lines
    flag(t, 2, 2, MID)
    text(2, 36, fmt("%s KMH  %s %s  HOME %s %s", sSPD, sALT, uALT, sDST, uDST), SML + FG)
    text(2, 56, fmt("%s V  %s A  %s AH", sVLT, sAMP, sCAP), SML + FG)
    return
  end
  -- status strip: link quality (or how long lost), radio clock, flight mode
  flag(t, 2, 3, MID)
  local d = getDateTime()
  text(floor(w / 2), 3, fmt("%02d:%02d", d.hour, d.min), MID + CTR + FG)
  text(w - 2, 3, sFM, MID + RGT + FG)

  local x1, y0, y1, cx, cy, k = L.x1, L.y0, L.y1, L.cx, L.cy, L.k
  -- attitude: ground edge = -30 deg cruise line, k px/deg. In aircraft axes (u right,
  -- v down) ground is v >= v0.
  if P then
    local a = RL * 0.017453293
    local ca, sa = cos(a), sin(a)
    local v0 = (P + 30) * k
    fill(0, y0, x1 + 1, y1 - y0 + 1, SKY)
    ground(L, sa, ca, v0)
    -- true horizon (dotted, 30 deg above the cruise line)
    local v = P * k
    local ax, ay, bx, by = clip(L, cx + v * sa, cy + v * ca, sa, ca)
    if ax then line(ax, ay, bx, by, DOT, FG); line(ax, ay + 1, bx, by + 1, DOT, FG) end
    -- ladder every 15 deg (black on the ground), labelled every 30, kept off the home box
    local yl = y0 + floor((y1 - y0) * 0.64)
    local hl, hs = floor(9 * L.hk + 0.5), floor(4 * L.hk + 0.5)
    for th = -90, 90, 15 do
      v = (P - th) * k
      if th ~= -30 and th ~= 0 then
        local px, py = cx + v * sa, cy + v * ca
        local hw = th % 30 == 0 and hl or hs
        local e = hw * (sa < 0 and -sa or sa)
        if py - e >= y0 + 3 and py + e <= yl then
          local c = th < -30 and BG or FG
          local lx1, ly1 = floor(px - hw * ca + 0.5), floor(py + hw * sa + 0.5)
          local lx2, ly2 = floor(px + hw * ca + 0.5), floor(py - hw * sa + 0.5)
          line(lx1, ly1, lx2, ly2, SOL, c); line(lx1, ly1 + 1, lx2, ly2 + 1, SOL, c)
          local s = LBL[th]
          if s then
            local lw = size(s, BLD)
            local lx, ly = floor(px + (hl + 10) * ca + 0.5), floor(py - (hl + 10) * sa - 9.5)
            if lx >= 2 and lx + lw <= x1 - 2 and ly + 2 >= y0 and ly + 18 <= y1 then
              fill(lx - 2, ly + 2, lw + 4, 16, BG)
              text(lx, ly, s, BLD + FG)
            end
          end
        end
      end
    end
    -- cruise line label, right of the centre, just above the line
    local dd = (x1 + 1) * 0.37
    local lx, ly = floor(cx + dd * ca + v0 * sa + 0.5), floor(cy - dd * sa + v0 * ca - 21.5)
    local lw = size("-30", BLD)
    if lx >= 2 and lx + lw <= x1 - 2 and ly + 2 >= y0 and ly + 18 <= y1 then
      fill(lx - 2, ly + 2, lw + 4, 16, BG)
      text(lx, ly, "-30", BLD + FG)
    end
  end
  sym(L)

  -- home: arrow (direction off the nose) + distance, centred just above the tape
  local ty = L.ty
  local nw = size(sDST, MID)
  local uw = uDST ~= "" and size(uDST, SML) or 0
  local bw = 30 + nw + 4 + uw
  local bx = L.cxi - floor(bw / 2)
  fill(bx - 4, ty - 40, bw + 8, 38, BG)
  if REL then arrow(bx + 12, ty - 21, 13, REL) end
  text(bx + 30, ty - 35, sDST, MID + FG)
  if uDST ~= "" then text(bx + 34 + nw, ty - 25, uDST, SML + FG) end

  -- heading tape: ticks every 10 deg, N 3 6 E .. every 30, home house, lubber
  local hk, hc = L.hk, L.cxi
  fill(0, ty, w, 2, FG)
  local mx0, mx1 = -99, -99                   -- the home marker's patch: labels keep clear of it
  if REL then
    if REL <= 55 and REL >= -55 then mx0 = floor(hc + REL * hk + 0.5) - 10; mx1 = mx0 + 20
    elseif REL < 0 then mx0, mx1 = 0, 33 else mx0, mx1 = w - 34, w - 1 end
  end
  if HDG then
    local r = floor(hc / hk)
    for dd = (r - HDG) % 10 - r, (w - hc) / hk, 10 do
      local hd, x = (HDG + dd) % 360, floor(hc + dd * hk + 0.5)
      if hd % 30 == 0 then
        if dd > 5 or dd < -5 then
          local lbl = CMP[hd / 30]
          local hw = floor(size(lbl, MID) / 2)
          if x - hw > 2 and x + hw < w - 2 and (x + hw < mx0 - 3 or x - hw > mx1 + 3) then
            text(x, ty + 10, lbl, MID + CTR + FG)
          end
        end
        fill(x - 1, ty + 2, 3, 4, FG)
      else
        fill(x - 1, ty + 2, 3, 8, FG)
      end
    end
  end
  if REL then
    if REL <= 55 and REL >= -55 then
      fill(mx0, ty + 8, 21, 22, BG); house(mx0 + 3, ty + 12)
    elseif REL < 0 then
      fill(0, ty + 8, 34, 22, BG); chev(3, ty + 12, -1); house(15, ty + 12)
    else
      fill(w - 34, ty + 8, 34, 22, BG); house(w - 33, ty + 12); chev(w - 11, ty + 12, 1)
    end
  end
  fill(hc - 1, ty, 3, L.th, FG); fill(hc - 5, ty + 2, 11, 3, FG)

  -- pack voltage over the speed, current and capacity used under it; altitude pointer
  local cyi = L.cyi
  small(cyi - 33, sVLT, "V")
  pointer(L, 1, sSPD, "KMH", false)
  pointer(L, x1 - 1, sALT, uALT, true)
  small(cyi + 33, sAMP, "A")
  small(cyi + 61, sCAP, "AH")

  -- vertical speed right of the window: zero level with the altitude, full at 10 m/s.
  -- Chevrons every 12 px up to the value: solid climbing, hollow sinking.
  local vx = x1 + 3
  fill(vx, y0, w - vx, y1 - y0 + 1, BG)
  if VN then
    fill(x1 - 1, cyi, w - x1 + 1, 2, FG)
    local sg, n = VN < 0 and 1 or -1, floor((VN < 0 and -VN or VN) * L.vmax / 20)
    local m, xr = vx + floor((w - vx) / 2), w - 3
    while n >= 12 do
      local y = cyi + sg * n
      if sg < 0 then tri(vx + 2, y + 7, m, y, xr, y + 7, FG)
      else
        line(vx + 2, y - 7, m, y, SOL, FG); line(m, y, xr, y - 7, SOL, FG)
        line(vx + 2, y - 6, m, y + 1, SOL, FG); line(m, y + 1, xr, y - 6, SOL, FG)
      end
      n = n - 12
    end
  end
end

-- ---------------------------------------------------------------- widget
local tRun = -1000

local function create(zone, options) return { zone = zone } end

local function refresh(wgt, event)
  local t = getTime()
  if t - tRun > 20 or t - tS >= SAMPLE_T then tS = t; sample(t, true) end   -- shown again: now
  tRun = t
  local w, h = wgt.zone.w, wgt.zone.h
  if event then w, h = LCD_W, LCD_H end       -- full screen
  local L = wgt.L
  if not L or L.w ~= w or L.h ~= h then L = layout(w, h); wgt.L = L end
  draw(L, t)
end

local function background(wgt)
  local t = getTime()
  if t - tS >= BG_T then tS = t; sample(t, false) end
end

return { name = "QFlght", create = create, refresh = refresh, background = background,
  update = function(wgt, options) end }
