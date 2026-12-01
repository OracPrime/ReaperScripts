local analysis = dofile("analysis.lua")

local bins = {}
for i = 0, 79 do
    local t = i * 0.05
    local loud = (t >= 0.5 and t < 1.5) or (t >= 2.2 and t < 3.2)
    bins[#bins + 1] = { start = t, finish = t + 0.05, levels = { loud and 0.1 or 0 } }
end
local phrases = analysis.phrases(bins)
assert(#phrases == 2, "expected two phrases")
assert(math.abs(phrases[1].start - 0.5) <= 0.1)
assert(math.abs(phrases[1].finish - 1.7) < 1e-8)
assert(math.abs(phrases[2].start - 2.2) <= 0.1)
assert(math.abs(phrases[2].finish - 3.4) < 1e-8)
assert(#analysis.phrases({}) == 0)

local function make_bins(levels)
    local result = {}
    for index, pair in ipairs(levels) do
        result[index] = { start = (index - 1) * 0.05, finish = index * 0.05, levels = pair }
    end
    return result
end
local tails = make_bins({
    {0, 0}, {0.1, 0.1}, {0.1, 0.1}, {0.008, 0.006}, {0, 0},
    {0.004, 0.008}, {0.001, 0.005}, {0.001, 0.002},
    {0, 0}, {0, 0}, {0, 0}, {0, 0}, {0, 0}, {0, 0},
    {0.1, 0.1}, {0.1, 0.1}, {0, 0}, {0, 0}, {0, 0}, {0, 0}
})
local preserved = analysis.phrases(tails, { max_gap = 0.1, tail_padding = 0.05 })
assert(#preserved == 2, "quiet tails or padding incorrectly merged well-separated phrases")
assert(math.abs(preserved[1].finish - 0.45) < 1e-8,
    "quiet staggered tail, including an internal dropout, was chopped")
assert(math.abs(preserved[2].finish - 0.85) < 1e-8)
local merged = analysis.phrases(tails, { max_gap = 0.1, tail_padding = 0.3 })
assert(#merged == 1 and merged[1].finish == 1, "overlapping padded phrases must merge and clip to the range")
local no_padding = analysis.phrases(tails, { max_gap = 0.1, tail_padding = 0 })
assert(math.abs(no_padding[1].finish - 0.4) < 1e-8, "zero tail padding must be respected")
assert(#analysis.phrases(make_bins({ {0.002}, {0.004}, {0.0015}, {0} })) == 0,
    "quiet noise must not create a phrase without main-threshold activity")
local isolated = make_bins({ {0.1}, {0.1}, {0}, {0}, {0}, {0}, {0.005}, {0}, {0} })
local no_bridge = analysis.phrases(isolated, { max_gap = 0.1, tail_padding = 0 })
assert(math.abs(no_bridge[1].finish - 0.1) < 1e-8, "distant quiet noise must not extend a phrase")
local short_peak = make_bins({ {0.1}, {0.1}, {0.004}, {0}, {0.004}, {0}, {0.1}, {0.004}, {0.004} })
local uninterrupted = analysis.phrases(short_peak, { max_gap = 0.1, tail_padding = 0 })
assert(#uninterrupted == 1 and math.abs(uninterrupted[1].finish - 0.45) < 1e-8,
    "a brief louder tail peak must not truncate the quieter continuation")

local function value(cents)
    return { hz = 440 * 2 ^ (cents / 1200), confidence = 0.95 }
end
local frames = {}
for i = 1, 10 do
    frames[i] = { time = i * 0.05, pitches = { [1] = value(0), [2] = value(25), [3] = value(-25) } }
end
local scores, winner = analysis.rank(frames, { start = 0, finish = 1 }, { 1, 2, 3 }, "reference", 1, 440)
assert(winner == 1)
assert(math.abs(scores[2].signed_median - 25) < 0.01)
assert(math.abs(scores[3].signed_median + 25) < 0.01)
assert(scores[1].median < scores[2].median and scores[1].median < scores[3].median)
frames[1].pitches[2] = value(200)
local target = analysis.target(frames[1], "reference", 1, 440)
assert(target == 440, "a wrong in-key note must not become the target")
local score = analysis.rank(frames, { start = 0, finish = 0.1 }, { 1, 2 }, "reference", 1, 440)
assert(not score[1].eligible, "too little evidence must not be ranked")

local no_consensus = { pitches = { [1] = value(0), [2] = value(200) } }
assert(analysis.target(no_consensus, "consensus", nil, 440) == nil)
local tie = { pitches = { [1] = value(0), [2] = value(0), [3] = value(200), [4] = value(200) } }
assert(analysis.target(tie, "consensus", nil, 440) == nil)
local agreement = { pitches = { [1] = value(0), [2] = value(25), [3] = value(200) } }
assert(analysis.target(agreement, "consensus", nil, 440) == 440)
local absent = {}
for i = 1, 10 do
    absent[i] = { time = i * 0.05, pitches = { [1] = value(0), [2] = i <= 5 and value(0) or nil } }
end
local partial = analysis.rank(absent, { start = 0, finish = 1 }, { 1, 2 }, "reference", 1, 440)
assert(not partial[2].eligible and partial[2].coverage == 0.5)
local wrong_note = {}
for i = 1, 10 do
    wrong_note[i] = { time = i * 0.05, pitches = {
        [1] = value(0), [2] = value(i <= 2 and 200 or 0), [3] = value(10)
    } }
end
local _, better = analysis.rank(wrong_note, { start = 0, finish = 1 }, { 2, 3 }, "reference", 1, 440)
assert(better == 3, "a sustained wrong in-key note must affect ranking")
print("analysis: phrase boundaries, pitch ranking, ambiguity, and missing coverage passed")
