-- The model's checks. Each finds a kind of modeling mistake and adds an
-- issue: what it is, how bad (`erro`: the model is wrong; `aviso`: probably
-- wrong), the elements involved and a point to mark it by in the plans.
local geom = require("lib.geom")

local M = {}

M.ALL = { "walls", "rooms", "openings", "duplicates", "mep" }
M.NOTE = "A auditoria acha erros comuns de modelagem; o que ela não marca não está necessariamente certo."

-- Tolerances, in meters.
local TOUCH = 0.01 -- two things this close touch
local CONNECTED = 0.03 -- a pipe end this close to a connector is on it
local MIN_OVERLAP = 0.05 -- walls overlapping less than this are a joint

local function cm(x)
  return string.format("%.0f cm", x * 100)
end

local function m(x)
  return (string.format("%.2f m", x):gsub("%.", ","))
end

local function round(x)
  return string.format("%.2f", x or 0)
end

-- The model, read once per run.
local function reader(level)
  local els, types, comps = {}, {}, {}
  local r = {}
  function r.get(id)
    if els[id] == nil then
      els[id] = ccad.run("element_get", { id = id })
    end
    return els[id]
  end
  function r.type(id)
    if types[id] == nil then
      types[id] = ccad.run("type_get", { type = id })
    end
    return types[id]
  end
  -- A component type's connectors (in its own frame), or {}.
  function r.connectors(id)
    if comps[id] == nil then
      local ok, c = pcall(ccad.run, "component_get", { type = id })
      comps[id] = ok and c.connectors or {}
    end
    return comps[id]
  end
  -- The elements of a category that stand (not demolished), with the level filter.
  function r.list(category)
    local out = {}
    for _, item in ipairs(ccad.run("elements_list", { category = category, level = level })) do
      local el = r.get(item.id)
      if el.phase_demolished == ccad.null or el.phase_demolished == nil then
        table.insert(out, el)
      end
    end
    return out
  end
  r.elevation = {}
  for _, l in ipairs(ccad.run("levels_list", {})) do
    r.elevation[l.id] = l.elevation
  end
  r.kinds = {}
  for _, s in ipairs(ccad.run("systems_list", {})) do
    r.kinds[s.id] = s.kind
  end
  return r
end

local function level_id(el)
  return type(el.level) == "table" and el.level.id or nil
end

local function level_name(el)
  return type(el.level) == "table" and el.level.name or ""
end

-- Elements are compared only within one level and one design option.
local function place_key(el)
  local opt = el.design_option
  return tostring(level_id(el)) .. "/" .. tostring(type(opt) == "table" and opt.id or opt or "")
end

local function label(el)
  return (el.type and el.type.name or el.category) .. " #" .. el.id
end

-- A number of a type's definition: a number, a number as text, or the name
-- of one of its parameters ("Largura", "Width"…).
local function def_number(def, expr)
  if type(expr) == "number" then
    return expr
  end
  if type(expr) ~= "string" then
    return nil
  end
  local n = tonumber(expr)
  if n then
    return n
  end
  for _, p in ipairs(def.params or {}) do
    if p.name == expr and type(p.value) == "number" then
      return p.value
    end
  end
  return nil
end

-- Walls ---------------------------------------------------------------------

local function wall_data(r)
  local walls = {}
  for _, el in ipairs(r.list("wall")) do
    local p = el.params
    table.insert(walls, {
      el = el, id = el.id, key = place_key(el), a = p.start, b = p["end"],
      t = el.derived.thickness or 0.15, len = el.derived.length or geom.distance(p.start, p["end"]),
      curved = (p.bulge or 0) ~= 0, height = el.derived.height,
    })
  end
  return walls
end

local function check_walls(r, add, walls)
  local gap_max = ccad.settings.gap
  local short = ccad.settings.short_wall
  for i, w in ipairs(walls) do
    if w.len < short then
      add("short_wall", "aviso", "Parede muito curta", cm(w.len) .. " de comprimento", { w.id }, w.el,
        { (w.a[1] + w.b[1]) / 2, (w.a[2] + w.b[2]) / 2 })
    end
    for j = i + 1, #walls do
      local v = walls[j]
      if w.key == v.key and not w.curved and not v.curved then
        local len, mid = geom.collinear_overlap(w.a, w.b, v.a, v.b, (w.t + v.t) / 2 - TOUCH)
        if len and len > MIN_OVERLAP then
          add("wall_overlap", "erro", "Paredes sobrepostas", "trecho de " .. m(len) .. " com duas paredes",
            { w.id, v.id }, w.el, mid)
        end
      end
    end
  end
  -- Ends that stop short of another wall.
  for _, w in ipairs(walls) do
    if w.len >= short then
      for _, p in ipairs({ w.a, w.b }) do
        local touching, best, other = false, math.huge, nil
        for _, v in ipairs(walls) do
          if v ~= w and v.key == w.key then
            local d, t = geom.segment_distance(p, v.a, v.b)
            local interior = t > 0 and t < 1
            if d <= TOUCH or (interior and d <= v.t / 2 + TOUCH) then
              touching = true
              break
            end
            local gap = interior and d - v.t / 2 or d
            if gap < best then
              best, other = gap, v
            end
          end
        end
        if not touching and other and best <= gap_max then
          add("wall_gap", "aviso", "Parede não encontra a outra", "folga de " .. cm(best), { w.id, other.id }, w.el, p)
        end
      end
    end
  end
end

-- Rooms ---------------------------------------------------------------------

local function check_rooms(r, add)
  local rooms = r.list("room")
  local numbers = {}
  for _, el in ipairs(rooms) do
    local p = el.params
    local name = (p.name or "") ~= "" and p.name or "Ambiente"
    if not el.derived.area then
      add("room_open", "erro", "Ambiente sem fechamento",
        "\"" .. name .. "\" não tem paredes fechando em volta", { el.id }, el, p.position)
    end
    local n = p.number or ""
    if n ~= "" then
      numbers[n] = numbers[n] or {}
      table.insert(numbers[n], el)
    end
  end
  for i, a in ipairs(rooms) do
    for j = i + 1, #rooms do
      local b = rooms[j]
      local ba = a.derived.boundary
      if a.derived.area and b.derived.area and place_key(a) == place_key(b) and ba
        and geom.inside(ba, b.params.position[1], b.params.position[2]) then
        add("room_twice", "erro", "Ambientes repetidos",
          "\"" .. (a.params.name or "") .. "\" e \"" .. (b.params.name or "") .. "\" no mesmo espaço",
          { a.id, b.id }, b, b.params.position)
      end
    end
  end
  for n, list in pairs(numbers) do
    if #list > 1 then
      local names = {}
      for _, el in ipairs(list) do
        table.insert(names, "\"" .. (el.params.name or "") .. "\"")
      end
      local ids = {}
      for _, el in ipairs(list) do
        table.insert(ids, el.id)
      end
      for _, el in ipairs(list) do
        add("room_number", "aviso", "Número de ambiente repetido",
          "nº " .. n .. " em " .. table.concat(names, " e "), ids, el, el.params.position)
      end
    end
  end
  return #rooms
end

-- Doors and windows ---------------------------------------------------------

local function check_openings(r, add)
  local by_wall, count = {}, 0
  for _, category in ipairs({ "door", "window" }) do
    for _, el in ipairs(r.list(category)) do
      count = count + 1
      local def = (r.type(el.type.id).params or {}).def or {}
      local o = def.opening or {}
      local w = def_number(def, o.width)
      local h = def_number(def, o.height)
      local wall = el.params.host and r.get(el.params.host)
      if w and h and wall then
        local sill = el.params.sill_height or 0
        local item = { el = el, lo = el.params.offset - w / 2, hi = el.params.offset + w / 2, z1 = sill, z2 = sill + h }
        local a, b = wall.params.start, wall.params["end"]
        local len = wall.derived.length or geom.distance(a, b)
        local t = len > 0 and el.params.offset / len or 0
        item.point = { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t }
        local name = category == "door" and "Porta" or "Janela"
        if item.lo < -TOUCH or item.hi > len + TOUCH then
          local out = math.max(-item.lo, item.hi - len)
          add("opening_outside", "erro", name .. " fora da parede", "passa " .. cm(out) .. " da ponta da parede",
            { el.id, wall.id }, el, item.point)
        end
        local top = wall.derived.height
        if top and item.z2 > top + TOUCH then
          add("opening_tall", "erro", name .. " mais alta que a parede",
            "vai a " .. m(item.z2) .. " numa parede de " .. m(top), { el.id, wall.id }, el, item.point)
        end
        item.name = name
        by_wall[wall.id] = by_wall[wall.id] or {}
        table.insert(by_wall[wall.id], item)
      end
    end
  end
  for _, list in pairs(by_wall) do
    for i, a in ipairs(list) do
      for j = i + 1, #list do
        local b = list[j]
        if math.min(a.hi, b.hi) - math.max(a.lo, b.lo) > TOUCH and math.min(a.z2, b.z2) - math.max(a.z1, b.z1) > TOUCH then
          local what = a.name == b.name and (a.name == "Porta" and "Portas" or "Janelas") or "Porta e janela"
          add("opening_overlap", "erro", what .. " sobrepostas", label(a.el) .. " e " .. label(b.el) .. " no mesmo vão",
            { a.el.id, b.el.id }, a.el, { (a.point[1] + b.point[1]) / 2, (a.point[2] + b.point[2]) / 2 })
        end
      end
    end
  end
  return count
end

-- Duplicates ----------------------------------------------------------------

local function check_duplicates(r, add)
  local groups, order, count = {}, {}, 0
  local function put(el, sig)
    local key = el.category .. "|" .. el.type.id .. "|" .. place_key(el) .. "|" .. sig
    if not groups[key] then
      groups[key] = {}
      table.insert(order, key)
    end
    table.insert(groups[key], el)
    count = count + 1
  end
  for _, category in ipairs({ "component", "column" }) do
    for _, el in ipairs(r.list(category)) do
      local p = el.params
      if p.position then
        put(el, round(p.position[1]) .. "," .. round(p.position[2]) .. "," .. round(p.base_offset) .. ","
          .. round((p.rotation_deg or 0) % 360))
      end
    end
  end
  for _, category in ipairs({ "beam", "pipe", "conduit" }) do
    for _, el in ipairs(r.list(category)) do
      local p = el.params
      if p.start and p["end"] then
        local s = round(p.start[1]) .. "," .. round(p.start[2]) .. "," .. round(p.start_offset)
        local e = round(p["end"][1]) .. "," .. round(p["end"][2]) .. "," .. round(p.end_offset)
        put(el, s < e and (s .. ";" .. e) or (e .. ";" .. s))
      end
    end
  end
  for _, key in ipairs(order) do
    local list = groups[key]
    if #list > 1 then
      local ids = {}
      for _, el in ipairs(list) do
        table.insert(ids, el.id)
      end
      local el = list[1]
      local p = el.params
      local point = p.position or { (p.start[1] + p["end"][1]) / 2, (p.start[2] + p["end"][2]) / 2 }
      add("duplicate", "erro", "Elemento duplicado",
        #list .. " × " .. el.type.name .. " no mesmo lugar", ids, el, point)
    end
  end
  return count
end

-- Pipes, conduits and fixtures -----------------------------------------------

local PLUMBING = { cold_water = true, hot_water = true, sanitary = true, vent = true, rainwater = true }
local ELECTRICAL = { power = true, lighting = true }

local function check_mep(r, add)
  local gap_max = ccad.settings.gap
  local runs = {} -- { el, a, b (3D), conduit, kinds }
  local present = {} -- [level key][kind] = true: networks drawn on each level
  for _, category in ipairs({ "pipe", "conduit" }) do
    for _, el in ipairs(r.list(category)) do
      local p = el.params
      local z = r.elevation[level_id(el)] or 0
      local run = {
        el = el, conduit = category == "conduit", key = place_key(el),
        a = { p.start[1], p.start[2], z + (p.start_offset or 0) },
        b = { p["end"][1], p["end"][2], z + (p.end_offset or 0) },
      }
      table.insert(runs, run)
      present[run.key] = present[run.key] or {}
      if run.conduit then
        present[run.key].power, present[run.key].lighting = true, true
      end
      for _, s in ipairs(p.systems or {}) do
        local kind = r.kinds[s]
        if kind then
          present[run.key][kind] = true
        end
      end
    end
  end
  -- Connectors where they are in the model.
  local connectors, fixtures = {}, 0
  for _, el in ipairs(r.list("component")) do
    local conns = r.connectors(el.type.id)
    if #conns > 0 then
      fixtures = fixtures + 1
      local p = el.params
      local rot = math.rad(p.rotation_deg or 0)
      local c, s = math.cos(rot), math.sin(rot)
      local z = (r.elevation[level_id(el)] or 0) + (p.base_offset or 0)
      for _, cn in ipairs(conns) do
        local q = cn.point
        table.insert(connectors, {
          el = el, name = cn.name, kind = cn.system, key = place_key(el),
          point = { p.position[1] + q[1] * c - q[2] * s, p.position[2] + q[1] * s + q[2] * c, z + q[3] },
        })
      end
    end
  end
  -- Fixtures not joined to a network drawn on their level.
  local loose, order = {}, {}
  for _, cn in ipairs(connectors) do
    local electrical = ELECTRICAL[cn.kind]
    if (PLUMBING[cn.kind] or electrical) and (present[cn.key] or {})[cn.kind] then
      local joined = false
      for _, run in ipairs(runs) do
        if run.conduit == (electrical == true) and geom.segment_distance(cn.point, run.a, run.b) <= CONNECTED then
          joined = true
          break
        end
      end
      if not joined then
        if not loose[cn.el.id] then
          loose[cn.el.id] = { el = cn.el, names = {} }
          table.insert(order, cn.el.id)
        end
        table.insert(loose[cn.el.id].names, cn.name)
      end
    end
  end
  for _, id in ipairs(order) do
    local l = loose[id]
    add("fixture_loose", "aviso", "Peça não ligada", l.el.type.name .. ": falta " .. table.concat(l.names, " e "),
      { id }, l.el, l.el.params.position)
  end
  -- Run ends that stop just short of another run or a connector.
  for _, run in ipairs(runs) do
    for _, p in ipairs({ run.a, run.b }) do
      local touching, best, other = false, math.huge, nil
      for _, o in ipairs(runs) do
        if o ~= run and o.conduit == run.conduit and o.key == run.key then
          local d = geom.segment_distance(p, o.a, o.b)
          if d <= TOUCH then
            touching = true
            break
          end
          if d < best then
            best, other = d, o.el
          end
        end
      end
      if not touching then
        for _, cn in ipairs(connectors) do
          if cn.key == run.key then
            local d = geom.distance(p, cn.point)
            if d <= CONNECTED then
              touching = true
              break
            end
            if d < best then
              best, other = d, cn.el
            end
          end
        end
      end
      if not touching and other and best <= gap_max then
        add("run_gap", "aviso", run.conduit and "Eletroduto quase ligado" or "Tubo quase ligado",
          "falta " .. cm(best) .. " para chegar em " .. label(other), { run.el.id, other.id }, run.el, { p[1], p[2] })
      end
    end
  end
  return #runs, fixtures
end

-- The run ---------------------------------------------------------------------

local ORDER = {}
for i, k in ipairs(M.ALL) do
  ORDER[k] = i
end

-- Runs the checks (`only`: some of M.ALL) on one level or all. Returns
-- { issues = {…}, checked = { walls, rooms, openings, elements, runs, fixtures } }.
function M.run(level, only)
  local wanted = {}
  for _, k in ipairs(only or M.ALL) do
    wanted[k] = true
  end
  if not ccad.settings.mep then
    wanted.mep = nil
  end
  local r = reader(level)
  local issues, checked = {}, {}
  local group
  local function add(check, severity, title, detail, ids, el, point)
    table.insert(issues, {
      check = check, group = group, severity = severity, title = title, detail = detail,
      message = title .. ": " .. detail, ids = ccad.array(ids), id = ids[1],
      level = level_id(el), level_name = level_name(el), point = { point[1], point[2] },
    })
  end
  if wanted.walls then
    group = "walls"
    local walls = wall_data(r)
    checked.walls = #walls
    check_walls(r, add, walls)
  end
  if wanted.rooms then
    group = "rooms"
    checked.rooms = check_rooms(r, add)
  end
  if wanted.openings then
    group = "openings"
    checked.openings = check_openings(r, add)
  end
  if wanted.duplicates then
    group = "duplicates"
    checked.elements = check_duplicates(r, add)
  end
  if wanted.mep then
    group = "mep"
    checked.runs, checked.fixtures = check_mep(r, add)
  end
  -- By level (lowest first), errors before warnings, then by check.
  table.sort(issues, function(a, b)
    local ea, eb = r.elevation[a.level] or 0, r.elevation[b.level] or 0
    if ea ~= eb then
      return ea < eb
    end
    if a.severity ~= b.severity then
      return a.severity == "erro"
    end
    if a.group ~= b.group then
      return ORDER[a.group] < ORDER[b.group]
    end
    return a.id < b.id
  end)
  for i, issue in ipairs(issues) do
    issue.n = i
  end
  return { issues = issues, checked = checked }
end

-- "3 erros e 2 avisos", or that nothing was found.
function M.summary(report)
  local errors, warnings = 0, 0
  for _, i in ipairs(report.issues) do
    if i.severity == "erro" then
      errors = errors + 1
    else
      warnings = warnings + 1
    end
  end
  if errors + warnings == 0 then
    return "Auditoria do modelo: nenhum problema encontrado."
  end
  local function n(count, one, many)
    return count .. " " .. (count == 1 and one or many)
  end
  return "Auditoria do modelo: " .. n(errors, "erro", "erros") .. " e " .. n(warnings, "aviso", "avisos") .. "."
end

return M
