local timeline = dofile("timeline.lua")

local function close(actual, expected)
    assert(math.abs(actual - expected) < 1e-8, tostring(actual) .. " ~= " .. tostring(expected))
end

local fit = timeline.viewport(10, 30, 800)
local left, right = timeline.clip(fit, 12, 16)
close(left, 80)
close(right, 240)
local follow = timeline.viewport(10, 30, 800, 15, 100)
close(follow.finish, 23)
left, right = timeline.clip(follow, 12, 17)
close(left, 0)
close(right, 200)
left, right = timeline.clip(follow, 22, 30)
close(left, 700)
close(right, 800)
assert(timeline.clip(follow, 10, 15) == nil)
assert(timeline.clip(follow, 23, 30) == nil)
local resized = timeline.viewport(10, 30, 400, 15, 100)
left, right = timeline.clip(resized, 16, 17)
close(left, 100)
close(right, 200)
close(resized.finish, 19)

local lane = { id = 3, items = { { start = 10, finish = 12 }, { start = 14, finish = 18 } } }
local phrase = { start = 11, finish = 15, suggestion = 3, scores = {
    [3] = { eligible = true, median = 12.5 }
} }
close(timeline.coverage(lane, phrase), 0.5)
local label = timeline.cell(lane, phrase)
assert(label == "Auto / 12.5c / Partial 50%", label)
phrase.manual, phrase.locked = 3, true
label = timeline.cell(lane, phrase)
assert(label == "Manual / 12.5c / Partial 50%", label)
phrase.manual = 7
label = timeline.cell(lane, phrase)
assert(label:find("Suggested /", 1, true), label)
assert(timeline.cell(lane, { start = 12, finish = 14 }) == "Missing")
assert(timeline.cell(lane, { start = 14, finish = 16 }) == "Unknown")
close(timeline.coverage(lane, { start = 14, finish = 16 }), 1)

print("timeline: proportional geometry, exact arrange scale, clipping, gaps and choice labels passed")
