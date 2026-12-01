local analysis = {}

local function median(values)
    if #values == 0 then return nil end
    table.sort(values)
    local middle = math.floor((#values + 1) / 2)
    if #values % 2 == 0 then
        return (values[middle] + values[middle + 1]) / 2
    end
    return values[middle]
end

function analysis.phrases(bins, options)
    options = options or {}
    local threshold = options.threshold or 0.015
    local max_gap = options.max_gap or 0.3
    local padding = options.padding or 0.05
    local tail_padding = options.tail_padding or 0.2
    local tail_threshold = threshold * 0.1
    local minimum = options.minimum or 0.1
    local ranges = {}
    for index, bin in ipairs(bins) do
        local active = false
        for _, level in pairs(bin.levels) do
            if level >= threshold then active = true; break end
        end
        if active then
            local previous = ranges[#ranges]
            if previous and bin.start - previous.finish <= max_gap + 1e-9 then
                previous.finish = bin.finish
                previous.last_bin = index
            else
                ranges[#ranges + 1] = { start = bin.start, finish = bin.finish, first_bin = index, last_bin = index }
            end
        end
    end
    local seeds = {}
    for _, range in ipairs(ranges) do
        if range.finish - range.start + 1e-9 >= minimum then
            seeds[#seeds + 1] = range
        end
    end
    local result = {}
    if #bins == 0 then return result end
    for range_index, range in ipairs(seeds) do
        local tail_end = range.finish
        local next_bin = seeds[range_index + 1] and seeds[range_index + 1].first_bin or #bins + 1
        for index = range.last_bin + 1, next_bin - 1 do
            local bin = bins[index]
            if bin.start - tail_end > max_gap + 1e-9 then break end
            for _, level in pairs(bin.levels) do
                if level >= tail_threshold then tail_end = bin.finish; break end
            end
        end
        local start = math.max(bins[1].start, range.start - padding)
        local finish = math.min(bins[#bins].finish, tail_end + tail_padding)
        local previous = result[#result]
        if previous and start <= previous.finish then
            previous.finish = math.max(previous.finish, finish)
        else
            result[#result + 1] = { start = start, finish = finish }
        end
    end
    return result
end

local function note_for(hz, tuning)
    if not hz or hz <= 0 then return nil end
    local note = 69 + 12 * math.log(hz / tuning) / math.log(2)
    local nearest = math.floor(note + 0.5)
    if math.abs(note - nearest) > 0.45 then return nil end
    return nearest
end

function analysis.target(frame, mode, reference_lane, tuning)
    tuning = tuning or 440
    if tuning <= 0 then return nil, "invalid tuning" end
    local selected
    if mode == "reference" then
        local reference = frame.pitches[reference_lane]
        selected = reference and note_for(reference.hz, tuning)
        if not selected then return nil, "reference unvoiced or ambiguous" end
    elseif mode == "consensus" then
        local counts = {}
        for _, value in pairs(frame.pitches) do
            local note = note_for(value.hz, tuning)
            if note then counts[note] = (counts[note] or 0) + 1 end
        end
        local best, tied = 0, false
        for note, count in pairs(counts) do
            if count > best then
                selected, best, tied = note, count, false
            elseif count == best then
                tied = true
            end
        end
        if best < 2 or tied then return nil, "insufficient or conflicting agreement" end
    else
        return nil, "invalid target mode"
    end
    return tuning * 2 ^ ((selected - 69) / 12), selected
end

function analysis.rank(frames, phrase, lane_ids, mode, reference_lane, tuning)
    local candidates, target_count, frame_count = {}, 0, 0
    for _, lane in ipairs(lane_ids) do
        candidates[lane] = { signed = {}, absolute = {}, confidences = {} }
    end
    local low, high = 1, #frames + 1
    while low < high do
        local middle = math.floor((low + high) / 2)
        if frames[middle] and frames[middle].time < phrase.start then low = middle + 1
        else high = middle end
    end
    for index = low, #frames do
        local frame = frames[index]
        if frame.time >= phrase.finish then break end
        do
            frame_count = frame_count + 1
            local target = analysis.target(frame, mode, reference_lane, tuning)
            if target then
                target_count = target_count + 1
                for _, lane in ipairs(lane_ids) do
                    local value = frame.pitches[lane]
                    if value then
                        local cents = 1200 * math.log(value.hz / target) / math.log(2)
                        local candidate = candidates[lane]
                        candidate.signed[#candidate.signed + 1] = cents
                        candidate.absolute[#candidate.absolute + 1] = math.abs(cents)
                        candidate.confidences[#candidate.confidences + 1] = value.confidence
                    end
                end
            end
        end
    end
    local winner, best
    for _, lane in ipairs(lane_ids) do
        local candidate = candidates[lane]
        local count = #candidate.absolute
        candidate.count = count
        candidate.target_count = target_count
        candidate.frame_count = frame_count
        candidate.coverage = target_count > 0 and count / target_count or 0
        candidate.signed_median = median(candidate.signed)
        candidate.median = median(candidate.absolute)
        candidate.confidence = median(candidate.confidences)
        if count > 0 then
            candidate.p90 = candidate.absolute[math.max(1, math.ceil(count * 0.9))]
        end
        candidate.eligible = count >= 3 and candidate.coverage >= 0.7
        if candidate.eligible then
            candidate.rank_value = candidate.median + 0.25 * candidate.p90
        end
        if candidate.eligible and (not best or candidate.rank_value < best) then
            winner, best = lane, candidate.rank_value
        end
    end
    return candidates, winner
end

return analysis
