-- Model audit: finds common modeling mistakes and marks them in the plans.
--   show   one click: checks the model, colors the elements with problems
--          (red erro, orange aviso) and puts a numbered note by each one;
--   clear  takes those marks away;
--   check  the same checks as data, for scripts and agents (changes nothing).
-- Types of the ccad table: types/ccad.d.lua (see .luarc.json).
local checks = require("lib.checks")
local marks = require("lib.marks")

-- The report as a person reads it: one numbered line per problem, as in the plans.
local function report_text(report)
  local lines = { checks.summary(report), "" }
  local c = report.checked
  local parts = {}
  local function n(count, one, many)
    if count then
      table.insert(parts, count .. " " .. (count == 1 and one or many))
    end
  end
  n(c.walls, "parede", "paredes")
  n(c.rooms, "ambiente", "ambientes")
  n(c.openings, "porta ou janela", "portas e janelas")
  n(c.elements, "peça, pilar ou tubo", "peças, pilares e tubos")
  n(c.fixtures, "peça com conectores", "peças com conectores")
  table.insert(lines, "Verificados: " .. table.concat(parts, ", ") .. ".")
  if #report.issues > 0 then
    local level
    for _, issue in ipairs(report.issues) do
      if issue.level_name ~= level then
        level = issue.level_name
        table.insert(lines, "")
        table.insert(lines, level ~= "" and level or "Sem nível")
      end
      table.insert(lines, string.format("%d. [%s] %s: %s", issue.n, issue.severity, issue.title, issue.detail))
    end
    table.insert(lines, "")
    table.insert(lines, "Nas plantas, cada problema tem um anel e uma nota com o mesmo número; as peças envolvidas "
      .. "ficam em vermelho (erro) ou laranja (aviso). \"Limpar marcações\" apaga as marcas.")
  end
  table.insert(lines, "")
  table.insert(lines, checks.NOTE)
  return table.concat(lines, "\n")
end

ccad.command {
  name = "show",
  title = "%show.title%",
  description = "%show.description%",
  kind = "edit",
  run = function()
    local report = checks.run(nil, nil)
    marks.show(report, checks.summary(report))
    return report_text(report)
  end,
}

ccad.command {
  name = "clear",
  title = "%clear.title%",
  description = "%clear.description%",
  kind = "edit",
  run = function()
    marks.clear()
    return "Marcações da auditoria removidas."
  end,
}

ccad.command {
  name = "check",
  title = "%check.title%",
  description = "%check.description%",
  kind = "query",
  params = {
    properties = {
      level = { type = "integer", ui = "level", title = "%param.level.title%", description = "%param.level.description%" },
      only = {
        type = "array",
        items = { type = "string", enum = checks.ALL },
        title = "%param.only.title%",
        description = "%param.only.description%",
      },
    },
  },
  run = function(args)
    local report = checks.run(args.level, args.only)
    local issues = {}
    for _, i in ipairs(report.issues) do
      table.insert(issues, {
        n = i.n, check = i.check, severity = i.severity, title = i.title, detail = i.detail, message = i.message,
        ids = i.ids, level = i.level, point = i.point,
      })
    end
    return {
      ok = #issues == 0,
      summary = checks.summary(report),
      checked = report.checked,
      issues = ccad.array(issues),
      note = checks.NOTE,
    }
  end,
}
