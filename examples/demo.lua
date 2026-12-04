-- A small house with common modeling mistakes, marked in the plans:
--   ccad --plugins . lua examples/demo.lua
local function wall(a, b)
  return ccad.run("wall_create", { start = a, ["end"] = b, height = 2.8 }).id
end

-- Living room and bedroom, sharing the wall at x = 6.
local s1 = wall({ 0, 0 }, { 6, 0 })
wall({ 6, 0 }, { 6, 5 })
local s3 = wall({ 6, 5 }, { 0, 5 })
wall({ 0, 5 }, { 0, 0 })
wall({ 6, 0 }, { 9.5, 0 })
wall({ 9.5, 0 }, { 9.5, 5 })
wall({ 9.5, 5 }, { 6, 5 })
ccad.run("room_create", { point = { 3, 2.5 }, name = "Sala" })
ccad.run("room_create", { point = { 7.7, 2.5 }, name = "Quarto" })
-- A wall drawn twice over part of another.
wall({ 1, 5 }, { 4, 5 })
-- A bathroom whose last wall stops short: it does not close.
wall({ 0, 5 }, { 0, 7.5 })
wall({ 0, 7.5 }, { 2.5, 7.5 })
wall({ 2.5, 7.5 }, { 2.5, 5.2 })
-- Doors: two in one opening, and a window.
ccad.run("door_create", { wall = s1, offset = 2 })
ccad.run("door_create", { wall = s1, offset = 2.4 })
ccad.run("window_create", { wall = s3, offset = 4.5 })
-- The same table placed twice.
ccad.run("component_place", { type = "Mesa 120 x 80", position = { 3, 2.5 } })
ccad.run("component_place", { type = "Mesa 120 x 80", position = { 3, 2.5 } })
-- A toilet left out of the drain, and a water pipe that stops 6 cm short.
ccad.run("pipe_create", { start = { 3, 5.6 }, ["end"] = { 3, 9 }, type = "Tubo PVC esgoto 100 mm", system = "ES" })
ccad.run("pipe_create", { start = { 3.3, 5.6 }, ["end"] = { 3.3, 9 }, system = "AF" })
ccad.run("pipe_create", { start = { 5, 7 }, ["end"] = { 3.36, 7 }, offset = 0.6, system = "AF" })
ccad.run("component_place", { type = "Bacia com caixa acoplada", position = { 1.2, 6.2 } })
return ccad.run("model_audit__show", {})
