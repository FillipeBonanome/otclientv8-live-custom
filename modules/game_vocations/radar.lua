-- radar.lua: draws a radar (spider) chart into a PNG image, in pure Lua, so it can be shown with
-- widget:setImageSourceBase64(base64.encode(png)). The OTClient has no chart widget that can draw polygons.
--
-- Radar.render(values, options) -> png string
--   values  : list of numbers, 0 to max (one per axis, drawn clockwise from the top)
--   options : { size = 200, max = 10, rings = 5, color = {r, g, b}, padding = 6 }
-- Radar.axisPoint(index, count, value, max, size, padding) -> x, y   (pixel inside the image, to place the labels)
Radar = {}

local bit = _G.bit
local floor, min, max, sqrt, cos, sin, pi = math.floor, math.min, math.max, math.sqrt, math.cos, math.sin, math.pi

-- PNG ----------------------------------------------------------------------------------------------------------

local crcTable
local function crc32(str)
  if not crcTable then
    crcTable = {}
    for n = 0, 255 do
      local c = n
      for _ = 1, 8 do
        if bit.band(c, 1) == 1 then c = bit.bxor(bit.rshift(c, 1), 0xEDB88320) else c = bit.rshift(c, 1) end
      end
      crcTable[n] = c
    end
  end
  local crc = 0xFFFFFFFF
  for i = 1, #str do
    crc = bit.bxor(crcTable[bit.band(bit.bxor(crc, str:byte(i)), 0xFF)], bit.rshift(crc, 8))
  end
  return bit.bxor(crc, 0xFFFFFFFF)
end

local function u32(v)
  if v < 0 then v = v + 4294967296 end
  return string.char(floor(v / 16777216) % 256, floor(v / 65536) % 256, floor(v / 256) % 256, v % 256)
end

local function chunk(kind, data)
  return u32(#data) .. kind .. data .. u32(crc32(kind .. data))
end

local function adler32(str)
  local a, b = 1, 0
  for i = 1, #str do
    a = (a + str:byte(i)) % 65521
    b = (b + a) % 65521
  end
  return b * 65536 + a
end

-- zlib stream made of stored (uncompressed) deflate blocks
local function zlibStore(data)
  local out = { string.char(0x78, 0x01) }
  local pos, len = 1, #data
  repeat
    local size = min(65535, len - pos + 1)
    local final = (pos + size > len) and 1 or 0
    out[#out + 1] = string.char(final, size % 256, floor(size / 256), (65535 - size) % 256, floor((65535 - size) / 256))
    out[#out + 1] = data:sub(pos, pos + size - 1)
    pos = pos + size
  until pos > len
  out[#out + 1] = u32(adler32(data))
  return table.concat(out)
end

local function encodePng(width, height, px)
  local rows = {}
  for y = 0, height - 1 do
    local row = { 0 } -- filter type "none"
    local base = y * width * 4
    for i = 1, width * 4 do row[i + 1] = px[base + i] end
    rows[#rows + 1] = string.char(unpack(row))
  end
  local header = u32(width) .. u32(height) .. string.char(8, 6, 0, 0, 0) -- 8 bit RGBA
  return "\137PNG\r\n\26\n" .. chunk("IHDR", header) .. chunk("IDAT", zlibStore(table.concat(rows))) .. chunk("IEND", "")
end

-- drawing ------------------------------------------------------------------------------------------------------

local function newImage(size)
  local px = {}
  for i = 1, size * size * 4 do px[i] = 0 end
  return px
end

-- source-over blend of colour c = {r, g, b} with coverage a (0 to 1) on the pixel (x, y), 0 based
local function blend(px, size, x, y, c, a)
  if a <= 0 or x < 0 or y < 0 or x >= size or y >= size then return end
  local i = (y * size + x) * 4
  local da = px[i + 4] / 255
  local oa = a + da * (1 - a)
  for k = 1, 3 do
    px[i + k] = floor((c[k] * a + px[i + k] * da * (1 - a)) / oa + 0.5)
  end
  px[i + 4] = floor(oa * 255 + 0.5)
end

local function distanceToSegment(px, py, x1, y1, x2, y2)
  local dx, dy = x2 - x1, y2 - y1
  local lengthSq = dx * dx + dy * dy
  local t = lengthSq > 0 and max(0, min(1, ((px - x1) * dx + (py - y1) * dy) / lengthSq)) or 0
  local cx, cy = x1 + t * dx, y1 + t * dy
  return sqrt((px - cx) ^ 2 + (py - cy) ^ 2)
end

local function line(px, size, x1, y1, x2, y2, width, c, alpha)
  local half = width / 2
  for y = floor(min(y1, y2) - half - 1), floor(max(y1, y2) + half + 1) do
    for x = floor(min(x1, x2) - half - 1), floor(max(x1, x2) + half + 1) do
      local d = distanceToSegment(x + 0.5, y + 0.5, x1, y1, x2, y2)
      blend(px, size, x, y, c, max(0, min(1, half + 0.5 - d)) * alpha)
    end
  end
end

local function dot(px, size, cx, cy, radius, c, alpha)
  for y = floor(cy - radius - 1), floor(cy + radius + 1) do
    for x = floor(cx - radius - 1), floor(cx + radius + 1) do
      local d = sqrt((x + 0.5 - cx) ^ 2 + (y + 0.5 - cy) ^ 2)
      blend(px, size, x, y, c, max(0, min(1, radius + 0.5 - d)) * alpha)
    end
  end
end

-- polygon that is star shaped around (cx, cy): the union of the triangles (centre, vertex i, vertex i + 1)
local function fillStar(px, size, cx, cy, points, c, alpha)
  local n = #points
  for y = 0, size - 1 do
    for x = 0, size - 1 do
      local qx, qy = x + 0.5, y + 0.5
      local inside = false
      for i = 1, n do
        local a, b = points[i], points[i % n + 1]
        local d1 = (a[1] - cx) * (qy - cy) - (a[2] - cy) * (qx - cx)
        local d2 = (b[1] - a[1]) * (qy - a[2]) - (b[2] - a[2]) * (qx - a[1])
        local d3 = (cx - b[1]) * (qy - b[2]) - (cy - b[2]) * (qx - b[1])
        if (d1 >= 0 and d2 >= 0 and d3 >= 0) or (d1 <= 0 and d2 <= 0 and d3 <= 0) then
          inside = true
          break
        end
      end
      if inside then blend(px, size, x, y, c, alpha) end
    end
  end
end

-- radar ----------------------------------------------------------------------------------------------------------

function Radar.axisPoint(index, count, value, maxValue, size, padding)
  local center = size / 2
  local radius = (size / 2 - (padding or 6)) * value / maxValue
  local angle = -pi / 2 + (index - 1) * 2 * pi / count
  return center + radius * cos(angle), center + radius * sin(angle)
end

function Radar.render(values, options)
  options = options or {}
  local size = options.size or 200
  local maxValue = options.max or 10
  local rings = options.rings or 5
  local padding = options.padding or 6
  local color = options.color or { 74, 200, 255 }
  local n = #values
  local center = size / 2
  local px = newImage(size)
  local gridColor, axisColor = { 150, 150, 150 }, { 120, 120, 120 }

  -- rings and axes
  for ring = 1, rings do
    local pts = {}
    for i = 1, n do pts[i] = { Radar.axisPoint(i, n, maxValue * ring / rings, maxValue, size, padding) } end
    for i = 1, n do
      local a, b = pts[i], pts[i % n + 1]
      line(px, size, a[1], a[2], b[1], b[2], ring == rings and 1.4 or 1, gridColor, ring == rings and 0.75 or 0.35)
    end
  end
  for i = 1, n do
    local x, y = Radar.axisPoint(i, n, maxValue, maxValue, size, padding)
    line(px, size, center, center, x, y, 1, axisColor, 0.5)
  end

  -- the values
  local pts = {}
  for i = 1, n do pts[i] = { Radar.axisPoint(i, n, max(0, min(maxValue, values[i])), maxValue, size, padding) } end
  fillStar(px, size, center, center, pts, color, 0.38)
  for i = 1, n do
    local a, b = pts[i], pts[i % n + 1]
    line(px, size, a[1], a[2], b[1], b[2], 2.2, color, 1)
  end
  for i = 1, n do dot(px, size, pts[i][1], pts[i][2], 3, { 255, 255, 255 }, 1) end

  return encodePng(size, size, px)
end
