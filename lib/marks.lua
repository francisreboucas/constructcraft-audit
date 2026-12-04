-- The audit drawn in the floor plans: each problem's elements in red (erro)
-- or orange (aviso), a ring where it is with a numbered note beside it, and
-- a legend above each plan. What it draws and colors is kept in the plugin's
-- project data, so `clear` takes it all away and a new `show` replaces it.
local M = {}

local COLORS = {
  erro = { color = { 220, 38, 38 }, weight = 0.5, style = "Auditoria - erro" },
  aviso = { color = { 234, 128, 0 }, weight = 0.4, style = "Auditoria - aviso" },
}

local function ids_of(result)
  local out = {}
  if type(result) ~= "table" then
    return out
  end
  if result.id then
    table.insert(out, result.id)
  end
  -- detail_line_create lists what it drew in `created`.
  for _, id in ipairs(result.ids or result.created or {}) do
    table.insert(out, id)
  end
  return out
end

local function ensure_styles()
  local have = {}
  for _, s in ipairs(ccad.run("line_styles_list", {})) do
    have[s.name] = true
  end
  for _, c in pairs(COLORS) do
    if not have[c.style] then
      ccad.run("line_style_create", { name = c.style, color = c.color, weight = c.weight })
    end
  end
end

-- The floor plans of each level: { [level id] = { view ids } }.
local function plans_by_level()
  local out = {}
  for _, v in ipairs(ccad.run("views_list", { category = "floor_plan" })) do
    local level = ccad.run("view_get", { view = v.id }).params.level
    if level then
      out[level] = out[level] or {}
      table.insert(out[level], v.id)
    end
  end
  return out
end

-- The largest text type: the notes should read at a glance.
local function note_type()
  local best, size = nil, 0
  for _, tt in ipairs(ccad.run("types_list", { category = "text" })) do
    local s = ccad.run("type_get", { type = tt.id }).params.size or 0
    if s > size then
      best, size = tt.id, s
    end
  end
  return best, size
end

-- The extent of a level's walls and of the issues' points: the notes go in
-- a column to its right, the legend above it.
local function level_extent(level, issues)
  local e = { math.huge, math.huge, -math.huge, -math.huge }
  local function add(q)
    e[1], e[2] = math.min(e[1], q[1]), math.min(e[2], q[2])
    e[3], e[4] = math.max(e[3], q[1]), math.max(e[4], q[2])
  end
  for _, item in ipairs(ccad.run("elements_list", { category = "wall", level = level })) do
    local p = ccad.run("element_get", { id = item.id }).params
    add(p.start)
    add(p["end"])
  end
  for _, issue in ipairs(issues) do
    add(issue.point)
  end
  return e
end

-- Takes away what the last `show` drew and colored.
function M.clear()
  local data = ccad.data.get(nil)
  if type(data) ~= "table" then
    return 0
  end
  local removed = 0
  for _, id in ipairs(data.annotations or {}) do
    if ccad.try("elements_delete", { ids = { id } }) then
      removed = removed + 1
    end
  end
  for _, o in ipairs(data.overrides or {}) do
    -- One at a time: an element deleted since is skipped, not an error.
    for _, id in ipairs(o.ids) do
      ccad.try("element_override_set", { view = o.view, ids = { id }, reset = true })
    end
  end
  ccad.data.set(nil, nil)
  return removed
end

-- Draws the report in every floor plan of each issue's level.
function M.show(report, summary)
  M.clear()
  if #report.issues == 0 then
    return 0
  end
  ensure_styles()
  local plans = plans_by_level()
  local text_type, text_mm = note_type()
  local annotations, overrides = {}, {}
  local function keep(result)
    for _, id in ipairs(ids_of(result)) do
      table.insert(annotations, id)
    end
  end

  local by_level, levels = {}, {}
  for _, issue in ipairs(report.issues) do
    if issue.level then
      if not by_level[issue.level] then
        by_level[issue.level] = {}
        table.insert(levels, issue.level)
      end
      table.insert(by_level[issue.level], issue)
    end
  end

  for _, level in ipairs(levels) do
    local issues = by_level[level]
    local ext = level_extent(level, issues)
    -- Each element in the color of its worst problem; rooms are not colored.
    local worst = {}
    for _, issue in ipairs(issues) do
      if issue.check:sub(1, 5) ~= "room_" then
        for _, id in ipairs(issue.ids) do
          if worst[id] ~= "erro" then
            worst[id] = issue.severity
          end
        end
      end
    end
    local sets = { erro = {}, aviso = {} }
    for id, sev in pairs(worst) do
      table.insert(sets[sev], id)
    end
    for _, view in ipairs(plans[level] or {}) do
      local scale = ccad.run("view_get", { view = view }).scale or 100
      for sev, ids in pairs(sets) do
        if #ids > 0 then
          table.sort(ids)
          local lines = { color = COLORS[sev].color, weight = COLORS[sev].weight }
          ccad.run("element_override_set", {
            view = view, ids = ids, overrides = { cut_lines = lines, projection_lines = lines },
          })
          table.insert(overrides, { view = view, ids = ids })
        end
      end
      -- The notes in a column right of the building, from the top down in the
      -- order of their points, each as level with its point as the notes
      -- above it let it be: the leaders run across and do not cross.
      local line_h = text_mm * 1.7 * scale / 1000
      -- Past the east elevation mark, which stands about 1.5 m off the model.
      local column_x = ext[3] + 3.0
      local sorted = {}
      for _, issue in ipairs(issues) do
        table.insert(sorted, issue)
      end
      table.sort(sorted, function(a, b)
        if a.point[2] ~= b.point[2] then
          return a.point[2] > b.point[2]
        end
        return a.n < b.n
      end)
      local cursor, top = math.huge, ext[4]
      for _, issue in ipairs(sorted) do
        local p = issue.point
        local c = COLORS[issue.severity]
        keep(ccad.run("detail_line_create", {
          view = view, style = c.style, curves = { { kind = "circle", center = p, radius = 0.3 } },
        }))
        local y = math.min(p[2] + line_h, cursor)
        cursor = y - 2 * line_h - 0.25
        top = math.max(top, y)
        keep(ccad.run("text_create", {
          view = view,
          type = text_type,
          position = { column_x, y },
          text = issue.n .. ". " .. issue.title .. "\n" .. issue.detail,
          leaders = { { ["end"] = { p[1] + 0.3, p[2] } } },
        }))
      end
      local legend = { summary, "Vermelho: erro no modelo · laranja: aviso (provável erro)",
        "\"Limpar marcações\" apaga estas notas" }
      keep(ccad.run("text_create", {
        view = view, type = text_type, text = table.concat(legend, "\n"),
        position = { ext[1], top + 0.8 + #legend * line_h },
      }))
    end
  end

  ccad.data.set(nil, { annotations = ccad.array(annotations), overrides = ccad.array(overrides) })
  return #annotations
end

return M
