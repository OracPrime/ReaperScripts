local pitch = dofile("pitch.lua")

local function tone(hz, cents, rate, count)
    local samples = {}
    local actual = hz * 2 ^ (cents / 1200)
    for i = 1, count do
        samples[i] = 0.5 * math.sin(2 * math.pi * actual * (i - 1) / rate)
    end
    return samples, actual
end

local rate, tested, passed = 8000, 0, 0
for _, hz in ipairs({ 65, 80, 110, 150, 220, 330, 440, 660, 850 }) do
    for _, offset in ipairs({ -25, 0, 25 }) do
        local samples, actual = tone(hz, offset, rate, 1024)
        local result = pitch.detect(samples, rate)
        tested = tested + 1
        if result then
            local error_cents = 1200 * math.log(result.hz / actual) / math.log(2)
            if math.abs(error_cents) < 20 then passed = passed + 1 end
        end
    end
end
assert(passed / tested >= 0.95, string.format("pitch accuracy: %d/%d", passed, tested))
for _, hz in ipairs({ 60, 890 }) do
    local samples = tone(hz, 0, rate, 1024)
    local result = assert(pitch.detect(samples, rate))
    assert(math.abs(1200 * math.log(result.hz / hz) / math.log(2)) < 20)
end
local harmonic = {}
for i = 1, 1024 do
    local t = (i - 1) / rate
    harmonic[i] = 0.5 * (0.25 * math.sin(2 * math.pi * 220 * t) + 0.8 * math.sin(2 * math.pi * 440 * t))
end
local harmonic_pitch = assert(pitch.detect(harmonic, rate))
assert(math.abs(1200 * math.log(harmonic_pitch.hz / 220) / math.log(2)) < 20, "octave error")
local silence = {}
for i = 1, 1024 do silence[i] = 0 end
local result, reason = pitch.detect(silence, rate)
assert(result == nil and reason == "unvoiced")
local seed = 12345
local noise = {}
for i = 1, 1024 do
    seed = (seed * 16807) % 2147483647
    noise[i] = (seed / 2147483647 - 0.5) * 0.5
end
assert(pitch.detect(noise, rate) == nil, "noise must not be assigned a confident pitch")
local too_short, err = pitch.detect({ 0.1, 0.1 }, rate)
assert(too_short == nil and err:find("window too short", 1, true))
print(string.format("pitch: %d/%d synthetic tones within 20 cents; silence/noise rejected", passed, tested))
