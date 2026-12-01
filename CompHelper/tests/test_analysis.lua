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
assert(math.abs(phrases[1].finish - 1.5) <= 0.1)
assert(math.abs(phrases[2].start - 2.2) <= 0.1)
assert(math.abs(phrases[2].finish - 3.2) <= 0.1)
assert(#analysis.phrases({}) == 0)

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
