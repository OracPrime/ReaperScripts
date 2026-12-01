local processor = dofile("processor.lua")
local pitch = dofile("pitch.lua")
local analysis = dofile("analysis.lua")
local host = { is_current = function() return true end }
local r = {}
local created, destroyed = 0, 0
function r.time_precise() return os.clock() end
function r.CreateTakeAudioAccessor(take) created = created + 1; return take end
function r.DestroyAudioAccessor() destroyed = destroyed + 1 end
function r.AudioAccessorStateChanged() return false end
function r.new_array() return {} end
function r.GetAudioAccessorSamples(take, rate, _, start, count, buffer)
    if take.fail then return -1 end
    for i = 1, count do
        local t = start + (i - 1) / rate
        buffer[i] = t >= 0.3 and t < 1.4 and 0.4 * math.sin(2 * math.pi * take.hz * t) or 0
    end
    return 1
end
local item1 = { start = 5, finish = 7, take = { hz = 440 } }
local item2 = { start = 5, finish = 7, take = { hz = 440 * 2 ^ (25 / 1200) } }
local inventory = { start = 5, finish = 7, lanes = {
    { id = 0, name = "A", items = { item1 } }, { id = 1, name = "B", items = { item2 } }
} }
local job = processor.start(r, host, pitch, inventory)
local steps = 0
while not job.done do job:step(); steps = steps + 1; assert(steps < 1000) end
assert(not job.error, job.error)
assert(created == 2 and destroyed == 2)
local phrases = analysis.phrases(job.result.bins)
assert(#phrases == 1 and math.abs(phrases[1].start - 5.3) <= 0.1)
assert(math.abs(phrases[1].finish - 6.6) <= 0.05)
local scores, winner = analysis.rank(job.result.frames, phrases[1], { 0, 1 }, "reference", 0, 440)
assert(winner == 0 and math.abs(scores[0].signed_median) < 5)
assert(scores[0].median < scores[1].median)
assert(math.abs(scores[1].signed_median - 25) < 5)

local original_samples = r.GetAudioAccessorSamples
function r.GetAudioAccessorSamples(take, rate, _, start, count, buffer)
    for i = 1, count do
        local t = start + (i - 1) / rate
        local amplitude = t >= 0.3 and t < 0.8 and 0.4
            or t >= 0.8 and t < (take == item1.take and 1.1 or 1.3) and 0.008 or 0
        buffer[i] = amplitude * math.sin(2 * math.pi * take.hz * t)
    end
    return 1
end
job = processor.start(r, host, pitch, inventory)
while not job.done do job:step() end
assert(not job.error, job.error)
local tail_phrase = analysis.phrases(job.result.bins)
assert(#tail_phrase == 1 and tail_phrase[1].finish >= 6.3,
    "processed staggered low-volume vocal tail must remain inside the phrase")
r.GetAudioAccessorSamples = original_samples

item1.take.fail = true
created, destroyed = 0, 0
job = processor.start(r, host, pitch, inventory)
while not job.done do job:step() end
assert(job.error and job.error:find("accessor status -1", 1, true))
assert(created == destroyed, "accessors must be destroyed after error")
item1.take.fail = nil
created, destroyed = 0, 0
local tick = 0
r.time_precise = function() tick = tick + 0.02; return tick end
job = processor.start(r, host, pitch, inventory)
job:step()
assert(not job.done, "expected a cancellable suspended job")
job:close()
assert(created == destroyed, "cancel must destroy every accessor")
host.is_current = function() return false end
job = processor.start(r, host, pitch, inventory)
job:step()
assert(job.error and job.error:find("changed", 1, true))
print("processor: item-relative time, phrase/rank, accessor failures and cleanup passed")
