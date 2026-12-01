local processor, pitch = dofile("processor.lua"), dofile("pitch.lua")
local host = { is_current = function() return true end }
local r = {}
function r.time_precise() return os.clock() end
function r.CreateTakeAudioAccessor(take) return take end
function r.DestroyAudioAccessor() end
function r.AudioAccessorStateChanged() return false end
function r.new_array() return {} end
function r.GetAudioAccessorSamples(take, rate, _, start, count, buffer)
    for i = 1, count do
        local time = start + (i - 1) / rate
        buffer[i] = 0.4 * math.sin(2 * math.pi * take.hz * time)
    end
    return 1
end
local inventory = { start = 0, finish = 60, lanes = {} }
for lane = 0, 3 do
    inventory.lanes[#inventory.lanes + 1] = {
        id = lane, name = "Lane " .. lane,
        items = { { start = 0, finish = 60, take = { hz = 220 + lane } } }
    }
end
local job, started, maximum, steps = processor.start(r, host, pitch, inventory), os.clock(), 0, 0
while not job.done do
    local before = os.clock()
    job:step()
    maximum = math.max(maximum, os.clock() - before)
    steps = steps + 1
end
assert(not job.error, job.error)
assert(#job.result.frames == 1200)
assert(maximum < 0.25, "processing slice exceeded 250 ms")
print(string.format("benchmark: 60 s x 4 lanes, %.2f s CPU, %d slices, maximum %.3f s",
    os.clock() - started, steps, maximum))
