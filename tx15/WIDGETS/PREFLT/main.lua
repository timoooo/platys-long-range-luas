-- Original 128x64 script by PlatyFPV: https://github.com/platy4/platys-long-range-luas
-- (this widget port for color radios / RadioMaster TX15 lives in a fork of it).
-- Preflt for color EdgeTX radios: the preflt pre-flight screen as a widget, laid out for
-- the RadioMaster TX15 (480x320). Full screen, or a one-zone layout with or without the
-- top bar (480x275); any zone down to 300x190 keeps the full layout, smaller ones get a
-- one-line summary.
-- LINK (left): ELRS TX power and the RSSI of both receiver antennas. BAT: quad pack
-- voltage, radio voltage with a bar on the battery range set in Radio Setup (empty at min,
-- full at max, split at the warning voltage). GPS (right): satellites and position.
-- Top: link quality, radio clock, flight mode. Telemetry: ExpressLRS (CRSF), Betaflight or
-- INAV (sensors RQly, Sats, GPS, RxBt, TPWR, 1RSS, 2RSS, FM). Every value is the last packet
-- received: "LQ 100" while the link is up, "LOST <age>" (inverted) once it drops,
-- "NO DATA" (inverted) before the first.
-- Install: /WIDGETS/PREFLT/main.lua. EdgeTX 2.11+ (TX15: 2.12+).

-- ======================= settings =======================
local SAMPLE_T = 40      -- telemetry sampling period, 10 ms ticks (must stay < 100)
-- ========================================================

local getValue, getTime, getFieldInfo, getDateTime = getValue, getTime, getFieldInfo, getDateTime
local getGeneralSettings = getGeneralSettings
local fmt, sub, floor = string.format, string.sub, math.floor
local text, fill, line, rect = lcd.drawText, lcd.drawFilledRectangle, lcd.drawLine, lcd.drawRectangle
local SML, MID, DBL, XXL = SMLSIZE, MIDSIZE, DBLSIZE, XXLSIZE
local XL = XLSIZE or DBLSIZE                  -- XLSIZE: EdgeTX 2.11+
local INV, RGT, CTR, DOT = INVERS, RIGHT, CENTER, DOTTED
local FG, BG = lcd.RGB(255, 255, 255), lcd.RGB(0, 0, 0)

-- ---------------------------------------------------------------- telemetry
local idQ, idS, idG, idB, idP, id1, id2, idF, idT, tRes = nil, nil, nil, nil, nil, nil, nil, nil, nil, -1000
local live, seen, tLive, tS = false, false, 0, -1000
local LQ, SATS, LA, LO, RXBT, TPWR, R1, R2, FM, sFM  -- last packet; nil: not sent by this link

local function fid(n) local f = getFieldInfo(n) return f and f.id end

local function sample(t)
  if not (idQ and idS and idG and idB and idP and id1 and id2 and idF) and t - tRes > 200 then
    tRes = t                                  -- sensors appear once discovered: look again
    idQ = idQ or fid("RQly"); idS = idS or fid("Sats"); idG = idG or fid("GPS")
    idB = idB or fid("RxBt"); idP = idP or fid("TPWR"); id1 = id1 or fid("1RSS")
    id2 = id2 or fid("2RSS"); idF = idF or fid("FM")
  end
  local q = idQ and getValue(idQ) or 0
  if type(q) ~= "number" or q <= 0 then       -- link gone (sensors read 0): hold the last packet
    live = false
    return
  end
  if not live then                            -- link up: show only what this quad sends
    live, seen = true, true
    SATS, LA, LO, RXBT, TPWR, R1, R2, FM, sFM = nil
  end
  tLive = t
  local r1 = id1 and getValue(id1) or 0
  local r2 = id2 and getValue(id2) or 0
  LQ, SATS = q, idS and getValue(idS) or nil
  RXBT, TPWR = idB and getValue(idB) or nil, idP and getValue(idP) or nil
  R1, R2 = r1 ~= 0 and r1 or nil, r2 ~= 0 and r2 or nil   -- 0 dBm: antenna not reported
  local f = idF and getValue(idF)             -- flight mode: shown as sent, at most 9 chars
  if f ~= FM then
    FM = f
    sFM = type(f) == "string" and f ~= "" and (#f > 9 and sub(f, 1, 9) or f) or nil
  end
  local g = idG and getValue(idG)
  if type(g) == "table" then
    local la, lo = g.lat, g.lon               -- 0,0 or out of range: no fix yet, keep the last
    if la and lo and (la ~= 0 or lo ~= 0) and la <= 90 and la >= -90 and lo <= 180 and lo >= -180 then
      LA, LO = la, lo
    end
  end
end

-- ---------------------------------------------------------------- radio battery range
-- Radio Setup > Battery range and low battery warning, in tenths of a volt (getGeneralSettings
-- gives float32 volts: 6.6 reads 6.5999999). Read when the widget is created or shown again.
local bMin, bSpan, bWarn

local function radio()
  bMin, bSpan, bWarn = nil, nil, nil
  local g = getGeneralSettings and getGeneralSettings()
  if type(g) ~= "table" then return end
  local mn, mx, wn = g.battMin, g.battMax, g.battWarn
  if type(mn) ~= "number" or type(mx) ~= "number" then return end
  mn = floor(mn * 10 + 0.5); mx = floor(mx * 10 + 0.5)
  if not (mx > mn and mx - mn <= 1000) then return end
  bMin, bSpan = mn, mx - mn
  if type(wn) == "number" then
    wn = floor(wn * 10 + 0.5)
    if wn > mn and wn < mx then bWarn = wn - mn end   -- inside the range: split the bar there
  end
end

-- ---------------------------------------------------------------- formatting
local function fcoord(v)                      -- 5 decimals (~1 m)
  local s = ""
  if v < 0 then s = "-"; v = -v end
  local d = floor(v)
  local f = floor((v - d) * 100000 + 0.5)
  if f > 99999 then d = d + 1; f = 0 end
  return fmt("%s%d.%05d", s, d, f)
end

local function fage(s)
  if s < 60 then return fmt("%ds", s) end
  local m = (s - s % 60) / 60
  if s < 600 then return fmt("%dm%02ds", m, s % 60) end
  if s < 3600 then return fmt("%dm", m) end
  local h = (s - s % 3600) / 3600
  if s < 36000 then return fmt("%dh%02dm", h, m % 60) end
  return fmt("%dh", h < 9999 and h or 9999)
end

local function int(v) return fmt("%d", floor(v)) end

-- ---------------------------------------------------------------- layout
-- Fonts (EdgeTX std set): digits sit at y+7..+55 in XXLSIZE, +6..+40 in XLSIZE,
-- +9..+31 in DBLSIZE, +6..+23 in MIDSIZE, +4..+13 in SMLSIZE.
local TOP = { [XXL] = 7, [XL] = 6, [DBL] = 9, [MID] = 6, [SML] = 4 }
local CAP = { [XXL] = 48, [XL] = 34, [DBL] = 22, [MID] = 17, [SML] = 9 }

local function layout(w, h)
  local L = { w = w, h = h, small = w < 300 or h < 190 }
  if L.small then return L end
  local cw = floor((w - 4) / 3)
  L.cw, L.x = cw, { 0, cw + 2, 2 * cw + 4 }
  L.cx = { floor(cw / 2), cw + 2 + floor(cw / 2), 2 * cw + 4 + floor(cw / 2) }
  L.bh = h >= 300 and 14 or 12                -- bar height
  L.b2 = h - 3 - L.bh                         -- rows anchored to the bottom: text, bar, text, bar
  L.t2 = L.b2 - 28
  L.b1 = L.t2 + 6 - 10 - L.bh
  L.t1 = L.b1 - 28
  local top, avail = 64, L.t1 + 6 - 64        -- big value + unit between titles and rows
  local big, unit, gap
  if avail >= 92 and cw >= 152 then big, unit, gap = XXL, MID, 14
  elseif avail >= 70 then big, unit, gap = XL, MID, 10
  else big, unit, gap = DBL, SML, 6 end
  local blk = CAP[big] + gap + CAP[unit]
  local y = top + floor((avail - blk) / 2)
  L.big, L.unit = big, unit
  L.by = y - TOP[big]
  L.uy = y + CAP[big] + gap - TOP[unit]
  return L
end

local function bar(x, y, w, h, r)             -- RSSI bar: -110 dBm empty, -30 dBm full
  rect(x, y, w, h, FG, 2)
  if r then
    local iw = w - 8
    local f = floor((r + 110) * iw / 80 + 0.5)
    if f > iw then f = iw end
    if f > 0 then fill(x + 4, y + 4, f, h - 8, FG) end
  end
end

-- Radio battery on the Radio Setup range. Split at the warning: two boxes 3 px apart; the
-- fill (f of iw inner px) skips the gap, as on the B&W screen.
local function txbar(x, y, w, h, tv)
  local iw = w - 8
  local f = floor((tv * 10 - bMin) * iw / bSpan + 0.5)
  if f > iw then f = iw elseif not (f > 0) then f = 0 end   -- NaN, inf: empty
  if bWarn then
    local s = floor(bWarn * iw / bSpan + 0.5)
    if s < 6 then s = 6 elseif s > iw - 12 then s = iw - 12 end
    rect(x, y, s + 6, h, FG, 2); rect(x + s + 9, y, w - s - 9, h, FG, 2)
    if f > 0 then fill(x + 4, y + 4, f < s - 2 and f or s - 2, h - 8, FG) end
    if f > s + 9 then fill(x + s + 13, y + 4, f - s - 9, h - 8, FG) end
  else
    rect(x, y, w, h, FG, 2)
    if f > 0 then fill(x + 4, y + 4, f, h - 8, FG) end
  end
end

local function flag(t, x, y, f)
  if live then text(x, y, fmt("LQ %d", floor(LQ)), f + FG)
  elseif seen then text(x, y, "LOST " .. fage(floor((t - tLive) / 100)), f + INV + FG)
  else text(x, y, "NO DATA", f + INV + FG) end
end

local function draw(L, t)
  local w, h = L.w, L.h
  fill(0, 0, w, h, BG)
  local tv = getValue(idT or "tx-voltage") or 0
  if L.small then                             -- zone too small for the screen: one line
    flag(t, 2, 2, MID)
    local s = fmt("%s mW  %s V  %s SATS", TPWR and int(TPWR) or "--", RXBT and fmt("%.1f", RXBT) or "--",
      SATS and int(SATS) or "--")
    text(floor(w / 2), floor(h / 2) - 4, s, SML + CTR + FG)
    return
  end
  -- status strip: link quality (or how long lost), radio clock, flight mode
  flag(t, 2, 3, MID)
  local d = getDateTime()
  text(floor(w / 2), 3, fmt("%02d:%02d", d.hour, d.min), MID + CTR + FG)
  text(w - 2, 3, sFM or "--", MID + RGT + FG)
  -- section titles, always highlighted
  local x, cx, cw = L.x, L.cx, L.cw
  for i = 1, 3 do fill(x[i], 36, cw, 28, FG) end
  text(cx[1], 35, "LINK", MID + CTR + BG); text(cx[2], 35, "BAT", MID + CTR + BG)
  text(cx[3], 35, "GPS", MID + CTR + BG)
  line(x[2] - 1, 64, x[2] - 1, h - 1, DOT, FG); line(x[3] - 1, 64, x[3] - 1, h - 1, DOT, FG)
  -- big values and their units
  local big, unit = L.big, L.unit
  text(cx[1], L.by, TPWR and int(TPWR) or "--", big + CTR + FG)
  text(cx[1], L.uy, "mW", unit + CTR + FG)
  text(cx[2], L.by, RXBT and fmt("%.1f", RXBT) or "--", big + CTR + FG)
  text(cx[2], L.uy, "V", unit + CTR + FG)
  text(cx[3], L.by, SATS and int(SATS) or "--", big + CTR + FG)
  text(cx[3], L.uy, "SATS", unit + CTR + FG)
  -- LINK: both antennas
  text(x[1] + cw - 6, L.t1, R1 and int(R1) .. " dBm" or "--", MID + RGT + FG)
  bar(x[1] + 4, L.b1, cw - 8, L.bh, R1)
  text(x[1] + cw - 6, L.t2, R2 and int(R2) .. " dBm" or "--", MID + RGT + FG)
  bar(x[1] + 4, L.b2, cw - 8, L.bh, R2)
  -- BAT: radio voltage (always live) on the row of the 2nd antenna, bar under it
  text(cx[2], L.t2, fmt("TX %.1f V", tv), MID + CTR + FG)
  if bMin then txbar(x[2] + 6, L.b2, cw - 12, L.bh, tv) end
  -- GPS: last position
  text(cx[3], L.t1, LA and fcoord(LA) or "--", MID + CTR + FG)
  text(cx[3], L.t2, LO and fcoord(LO) or "--", MID + CTR + FG)
end

-- ---------------------------------------------------------------- widget
local tRun = -1000

local function create(zone, options)
  idT = fid("tx-voltage") or "tx-voltage"     -- getValue takes the name too
  radio()
  return { zone = zone }
end

local function refresh(wgt, event)
  local t = getTime()
  if t - tS >= SAMPLE_T then tS = t; sample(t) end
  if t - tRun > 20 then radio() end           -- shown again
  tRun = t
  local w, h = wgt.zone.w, wgt.zone.h
  if event then w, h = LCD_W, LCD_H end       -- full screen
  local L = wgt.L
  if not L or L.w ~= w or L.h ~= h then L = layout(w, h); wgt.L = L end
  draw(L, t)
end

local function background(wgt)
  local t = getTime()
  if t - tS >= SAMPLE_T then tS = t; sample(t) end
end

return { name = "Preflt", create = create, refresh = refresh, background = background,
  update = function(wgt, options) end }
