-- Tests of the model audit: `ccad plugins test .`
-- Each test_* function runs over a new project with the plugin loaded.
local t = ccad.test

local function check(only)
  return ccad.run("model_audit__check", { only = only })
end

-- The issues of one check.
local function issues(out, kind)
  local found = {}
  for _, i in ipairs(out.issues) do
    if i.check == kind then
      table.insert(found, i)
    end
  end
  return found
end

local function has(list, id)
  for _, v in ipairs(list) do
    if v == id then
      return true
    end
  end
  return false
end

-- A closed rectangle of walls and the room inside it.
local function room(x, y, w, d, name)
  local c = { { x, y }, { x + w, y }, { x + w, y + d }, { x, y + d } }
  local walls = {}
  for i = 1, 4 do
    walls[i] = ccad.run("wall_create", { start = c[i], ["end"] = c[i % 4 + 1], height = 2.8 }).id
  end
  local r = ccad.run("room_create", { point = { x + w / 2, y + d / 2 }, name = name })
  return r.id, walls
end

function test_a_clean_model_passes()
  local _, walls = room(0, 0, 6, 5, "Sala")
  -- The room beside it shares the wall at x = 6.
  for _, s in ipairs({ { { 6, 0 }, { 9, 0 } }, { { 9, 0 }, { 9, 5 } }, { { 9, 5 }, { 6, 5 } } }) do
    ccad.run("wall_create", { start = s[1], ["end"] = s[2], height = 2.8 })
  end
  ccad.run("room_create", { point = { 7.5, 2.5 }, name = "Quarto" })
  ccad.run("door_create", { wall = walls[1], offset = 1.5 })
  ccad.run("window_create", { wall = walls[1], offset = 4 })
  ccad.run("component_place", { type = "Mesa 120 x 80", position = { 2, 2 } })
  ccad.run("component_place", { type = "Mesa 120 x 80", position = { 4, 2 } })
  local out = check()
  t.eq(out.issues, {}, "no issues")
  t.ok(out.ok)
  t.eq(out.checked.walls, 7)
  t.eq(out.checked.rooms, 2)
  t.eq(out.checked.openings, 2)
end

function test_overlapping_walls_are_errors()
  local a = ccad.run("wall_create", { start = { 0, 0 }, ["end"] = { 5, 0 }, height = 2.8 }).id
  local b = ccad.run("wall_create", { start = { 1, -0.02 }, ["end"] = { 3, -0.02 }, height = 2.8 }).id
  -- Side by side, face to face with a: not an overlap.
  ccad.run("wall_create", { start = { 0, 0.15 }, ["end"] = { 5, 0.15 }, height = 2.8 })
  local found = issues(check({ "walls" }), "wall_overlap")
  t.eq(#found, 1, "one overlap")
  t.eq(found[1].severity, "erro")
  t.ok(has(found[1].ids, a) and has(found[1].ids, b), "both walls")
  t.ok(found[1].detail:find("2,00 m", 1, true), found[1].detail)
end

function test_walls_that_stop_short_are_warnings()
  local a = ccad.run("wall_create", { start = { 0, 0 }, ["end"] = { 5, 0 }, height = 2.8 }).id
  -- Stops 10 cm before the face of a (its center line 17.5 cm away).
  local b = ccad.run("wall_create", { start = { 2, 3 }, ["end"] = { 2, 0.175 }, height = 2.8 }).id
  -- Ends on a's center line: a T joint.
  ccad.run("wall_create", { start = { 4, 3 }, ["end"] = { 4, 0 }, height = 2.8 })
  -- A free end far from anything.
  ccad.run("wall_create", { start = { 10, 0 }, ["end"] = { 10, 3 }, height = 2.8 })
  local found = issues(check({ "walls" }), "wall_gap")
  t.eq(#found, 1, "one gap")
  t.ok(has(found[1].ids, b) and has(found[1].ids, a), "the wall and the one it misses")
  t.ok(found[1].detail:find("10 cm", 1, true), found[1].detail)
end

function test_short_walls_are_warnings()
  ccad.run("wall_create", { start = { 0, 0 }, ["end"] = { 0.05, 0 }, height = 2.8 })
  local found = issues(check({ "walls" }), "short_wall")
  t.eq(#found, 1)
  t.ok(found[1].detail:find("5 cm", 1, true), found[1].detail)
end

function test_open_and_repeated_rooms()
  local r, walls = room(0, 0, 5, 4, "Sala")
  local twin = ccad.run("room_create", { point = { 3, 3 }, name = "Estar" }).id
  local out = check({ "rooms" })
  local repeated = issues(out, "room_twice")
  t.eq(#repeated, 1, "two rooms in one space")
  t.ok(has(repeated[1].ids, r) and has(repeated[1].ids, twin))
  ccad.run("elements_delete", { ids = { walls[4] } })
  local open = issues(check({ "rooms" }), "room_open")
  t.eq(#open, 2, "both lost their walls")
  t.eq(open[1].severity, "erro")
end

function test_repeated_room_numbers()
  room(0, 0, 4, 4, "Sala")
  local r2 = room(4, 0, 4, 4, "Quarto")
  ccad.run("element_set", { id = r2, params = { number = "1" } })
  local found = issues(check({ "rooms" }), "room_number")
  t.ok(#found >= 1, "a repeated number")
  t.ok(found[1].detail:find("nº 1", 1, true), found[1].detail)
end

function test_overlapping_and_outside_openings()
  local _, walls = room(0, 0, 6, 5, "Sala")
  local d1 = ccad.run("door_create", { wall = walls[1], offset = 2 }).id
  local d2 = ccad.run("door_create", { wall = walls[1], offset = 2.3 }).id
  -- Side by side on one wall: not an overlap.
  ccad.run("door_create", { wall = walls[3], offset = 1 })
  ccad.run("window_create", { wall = walls[3], offset = 3 })
  local out = check({ "openings" })
  local overlap = issues(out, "opening_overlap")
  t.eq(#overlap, 1, "the two doors")
  t.ok(has(overlap[1].ids, d1) and has(overlap[1].ids, d2))
  -- Placing keeps an opening in its wall; moving it later need not.
  local w = ccad.run("window_create", { wall = walls[2] }).id
  ccad.run("element_set", { id = w, params = { offset = 0.1 } })
  local outside = issues(check({ "openings" }), "opening_outside")
  t.eq(#outside, 1, "the window past the wall's end")
  t.eq(outside[1].ids[1], w)
  ccad.run("element_set", { id = w, params = { offset = 2.5, sill_height = 2.5 } })
  local tall = issues(check({ "openings" }), "opening_tall")
  t.eq(#tall, 1, "the window above the wall's top")
  t.ok(tall[1].title:find("Janela", 1, true), tall[1].title)
end

function test_duplicate_elements()
  local a = ccad.run("component_place", { type = "Mesa 120 x 80", position = { 2, 2 } }).id
  local b = ccad.run("component_place", { type = "Mesa 120 x 80", position = { 2, 2 } }).id
  ccad.run("component_place", { type = "Mesa 120 x 80", position = { 2, 2 }, rotation = 90 })
  local p1 = ccad.run("pipe_create", { start = { 0, 5 }, ["end"] = { 3, 5 } }).id
  local p2 = ccad.run("pipe_create", { start = { 3, 5 }, ["end"] = { 0, 5 } }).id
  local found = issues(check({ "duplicates" }), "duplicate")
  t.eq(#found, 2, "the tables and the pipes")
  local ids = {}
  for _, f in ipairs(found) do
    for _, id in ipairs(f.ids) do
      ids[id] = true
    end
  end
  t.ok(ids[a] and ids[b] and ids[p1] and ids[p2], "all four")
end

-- Water and drain mains on the ground floor.
local function mains()
  ccad.run("pipe_create", { start = { 0.5, 3.5 }, ["end"] = { 4.5, 3.5 }, type = "Tubo PVC esgoto 100 mm", system = "ES" })
  ccad.run("pipe_create", { start = { 0.5, 3.7 }, ["end"] = { 4.5, 3.7 }, system = "AF" })
end

function test_fixtures_not_connected()
  mains()
  local wc = ccad.run("component_place", { type = "Bacia com caixa acoplada", position = { 2, 3 }, rotation = 30 }).id
  local lav = ccad.run("component_place", { type = "Lavatório de coluna", position = { 3.5, 3 } }).id
  local found = issues(check({ "mep" }), "fixture_loose")
  t.eq(#found, 2, "both loose")
  ccad.run("mep_connect", { elements = { wc, lav } })
  found = issues(check({ "mep" }), "fixture_loose")
  -- No hot water network drawn: the basin's hot water inlet is not asked for.
  t.eq(#found, 0, "connected")
  t.eq(issues(check({ "mep" }), "run_gap"), {}, "the branches end on the mains")
end

function test_pipes_that_almost_connect()
  local main = ccad.run("pipe_create", { start = { 0, 0 }, ["end"] = { 5, 0 }, offset = 0.6 }).id
  local branch = ccad.run("pipe_create", { start = { 2, 2 }, ["end"] = { 2, 0.05 }, offset = 0.6 }).id
  local joined = ccad.run("pipe_create", { start = { 4, 2 }, ["end"] = { 4, 0 }, offset = 0.6 }).id
  local found = issues(check({ "mep" }), "run_gap")
  t.eq(#found, 1, "the branch 5 cm short")
  t.ok(has(found[1].ids, branch) and has(found[1].ids, main))
  t.ok(found[1].detail:find("5 cm", 1, true), found[1].detail)
  t.ok(not has(found[1].ids, joined))
end

function test_show_marks_the_plans_and_clear_takes_it_away()
  local a = ccad.run("wall_create", { start = { 0, 0 }, ["end"] = { 5, 0 }, height = 2.8 }).id
  ccad.run("wall_create", { start = { 1, 0 }, ["end"] = { 3, 0 }, height = 2.8 })
  ccad.run("wall_create", { start = { 2, 3 }, ["end"] = { 2, 0.2 }, height = 2.8 })
  local text = ccad.run("model_audit__show", {})
  t.ok(text:find("1 erro e 1 aviso", 1, true), text)
  local plan = ccad.run("views_list", { category = "floor_plan" })[1].id
  local texts = #ccad.run("elements_list", { category = "text" })
  t.ok(texts >= 3, "two notes and the legend: " .. texts)
  t.ok(#ccad.run("view_graphics_get", { view = plan }).elements > 0, "colored")
  -- Again: replaced, not added.
  ccad.run("model_audit__show", {})
  t.eq(#ccad.run("elements_list", { category = "text" }), texts, "same notes")
  ccad.run("model_audit__clear", {})
  t.eq(#ccad.run("elements_list", { category = "text" }), 0, "no notes")
  t.eq(#ccad.run("view_graphics_get", { view = plan }).elements, 0, "no colors")
  t.eq(#ccad.run("elements_list", { category = "wall" }), 3, "the model untouched")
  t.ok(ccad.run("element_get", { id = a }), "the wall still there")
end
