local pitch = {}

-- A fixed comparison window avoids biasing the difference function at long lags.
function pitch.detect(samples, sample_rate, options, yield_work)
    options = options or {}
    local min_hz = options.min_hz or 60
    local max_hz = options.max_hz or 900
    local threshold = options.threshold or 0.15
    local min_rms = options.min_rms or 0.01
    local min_lag = math.max(2, math.floor(sample_rate / max_hz))
    local max_lag = math.ceil(sample_rate / min_hz)
    local window = #samples - max_lag
    if window < max_lag * 2 then
        return nil, "window too short for the requested pitch range"
    end

    local energy = 0
    for i = 1, #samples do
        energy = energy + samples[i] * samples[i]
    end
    local rms = math.sqrt(energy / #samples)
    if rms < min_rms then
        return nil, "unvoiced"
    end

    local normalized, sum = {}, 0
    normalized[0] = 1
    for lag = 1, max_lag do
        local difference = 0
        for i = 1, window do
            local delta = samples[i] - samples[i + lag]
            difference = difference + delta * delta
        end
        sum = sum + difference
        normalized[lag] = sum > 0 and difference * lag / sum or 1
        if yield_work and lag % 8 == 0 then
            yield_work()
        end
    end

    local lag = min_lag
    while lag < max_lag do
        if normalized[lag] < threshold then
            while lag < max_lag and normalized[lag + 1] < normalized[lag] do
                lag = lag + 1
            end
            local refined = lag
            if lag > 1 and lag < max_lag then
                local a, b, c = normalized[lag - 1], normalized[lag], normalized[lag + 1]
                local denominator = a - 2 * b + c
                if denominator ~= 0 then
                    refined = lag + 0.5 * (a - c) / denominator
                end
            end
            local hz = sample_rate / refined
            if hz < min_hz or hz > max_hz then
                return nil, "outside pitch range"
            end
            return { hz = hz, confidence = 1 - normalized[lag], rms = rms }
        end
        lag = lag + 1
    end
    return nil, "unvoiced"
end

return pitch
