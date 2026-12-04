-- Geometry: points as {x, y} or {x, y, z}, polygons as lists of {x, y}.
local M = {}

-- Distance from a point to the segment a-b (2D or 3D), and where along it (0..1).
function M.segment_distance(p, a, b)
  local n = (p[3] and a[3] and b[3]) and 3 or 2
  local len2, dot = 0, 0
  for i = 1, n do
    local d = b[i] - a[i]
    len2 = len2 + d * d
    dot = dot + (p[i] - a[i]) * d
  end
  local t = len2 > 0 and math.max(0, math.min(1, dot / len2)) or 0
  local s = 0
  for i = 1, n do
    local q = a[i] + t * (b[i] - a[i]) - p[i]
    s = s + q * q
  end
  return math.sqrt(s), t
end

function M.distance(a, b)
  local s = 0
  for i = 1, (a[3] and b[3]) and 3 or 2 do
    s = s + (a[i] - b[i]) ^ 2
  end
  return math.sqrt(s)
end

-- Whether the point is inside the polygon (even-odd rule).
function M.inside(poly, x, y)
  local inside = false
  local j = #poly
  for i = 1, #poly do
    local xi, yi = poly[i][1], poly[i][2]
    local xj, yj = poly[j][1], poly[j][2]
    if (yi > y) ~= (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi then
      inside = not inside
    end
    j = i
  end
  return inside
end

-- The mean of a polygon's vertices: a point to mark it by.
function M.center(poly)
  local x, y = 0, 0
  for _, p in ipairs(poly) do
    x, y = x + p[1], y + p[2]
  end
  return { x / #poly, y / #poly }
end

-- The overlap of two straight segments lying on (nearly) the same line:
-- returns its length and middle point, or nil when they are not parallel,
-- are farther apart than `apart` or do not overlap.
function M.collinear_overlap(a1, a2, b1, b2, apart)
  local dx, dy = a2[1] - a1[1], a2[2] - a1[2]
  local len = math.sqrt(dx * dx + dy * dy)
  if len < 1e-9 then
    return nil
  end
  local ux, uy = dx / len, dy / len
  local ex, ey = b2[1] - b1[1], b2[2] - b1[2]
  local blen = math.sqrt(ex * ex + ey * ey)
  if blen < 1e-9 or math.abs(ux * ey - uy * ex) / blen > 0.01 then
    return nil
  end
  -- Distance of b's middle from a's line.
  local mx, my = (b1[1] + b2[1]) / 2 - a1[1], (b1[2] + b2[2]) / 2 - a1[2]
  if math.abs(mx * uy - my * ux) > apart then
    return nil
  end
  local t1 = (b1[1] - a1[1]) * ux + (b1[2] - a1[2]) * uy
  local t2 = (b2[1] - a1[1]) * ux + (b2[2] - a1[2]) * uy
  local lo, hi = math.max(0, math.min(t1, t2)), math.min(len, math.max(t1, t2))
  if hi - lo <= 0 then
    return nil
  end
  local mid = (lo + hi) / 2
  return hi - lo, { a1[1] + ux * mid, a1[2] + uy * mid }
end

return M
