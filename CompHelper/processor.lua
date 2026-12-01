local processor = {}

function processor.start(r, host, pitch, inventory)
    local rate, hop, window = 8000, 0.05, 1024
    local job = {
        progress = 0, accessors = {}, done = false,
        open_lane = 1, open_item = 1, bin_index = 0, lane_index = 1,
        bins = {}, frames = {}, cursors = {}
    }
    local total = math.ceil((inventory.finish - inventory.start) / hop)

    function job:close()
        for _, accessor in pairs(self.accessors) do
            r.DestroyAudioAccessor(accessor)
        end
        self.accessors = {}
    end

    local function read(item, start, count)
        local buffer = r.new_array(count)
        local status = r.GetAudioAccessorSamples(job.accessors[item], rate, 1,
            start - item.start, count, buffer)
        if status ~= 1 then
            error("Could not read source audio at " .. string.format("%.3f", start)
                .. " seconds (accessor status " .. tostring(status) .. ").")
        end
        return buffer
    end

    local function open_next()
        local lane = inventory.lanes[job.open_lane]
        if not lane then return false end
        local item = lane.items[job.open_item]
        if item then
            local accessor = r.CreateTakeAudioAccessor(item.take)
            if not accessor then error("Could not create an audio accessor for " .. lane.name .. ".") end
            job.accessors[item] = accessor
            job.open_item = job.open_item + 1
        else
            job.open_lane, job.open_item = job.open_lane + 1, 1
        end
        return true
    end

    local function prepare_lane()
        local lane = inventory.lanes[job.lane_index]
        local start, finish, center = job.bin.start, job.bin.finish, job.frame.time
        local half_window = window / (2 * rate)
        local cursor = job.cursors[lane.id] or 1
        while cursor <= #lane.items and lane.items[cursor].finish <= center - half_window do
            cursor = cursor + 1
        end
        job.cursors[lane.id] = cursor
        local energy, sample_count, pitch_item = 0, 0, nil
        for index = cursor, #lane.items do
            local item = lane.items[index]
            if item.start >= math.max(finish, center + half_window) then break end
            local from, to = math.max(start, item.start), math.min(finish, item.finish)
            if to > from then
                local n = math.floor((to - from) * rate)
                if n > 0 then
                    local buffer = read(item, from, n)
                    for j = 1, n do energy = energy + buffer[j] * buffer[j] end
                    sample_count = sample_count + n
                end
            end
            if center - half_window >= item.start and center + half_window <= item.finish then
                pitch_item = item
            end
        end
        if sample_count > 0 then
            job.bin.levels[lane.id] = math.sqrt(energy / sample_count)
        end
        if pitch_item then
            local buffer = read(pitch_item, center - half_window, window)
            local samples = {}
            for j = 1, window do samples[j] = buffer[j] end
            -- GetAudioAccessorSamples returns nil inside a REAPER Lua coroutine.
            job.pitch_worker = coroutine.create(function()
                return pitch.detect(samples, rate, nil, coroutine.yield)
            end)
        else
            job.lane_index = job.lane_index + 1
        end
    end

    local function work()
        if open_next() then return end
        if job.bin_index >= total then
            job.result = { bins = job.bins, frames = job.frames }
            job.done = true
            job:close()
            return
        end
        if not job.bin then
            local start = inventory.start + job.bin_index * hop
            local finish = math.min(start + hop, inventory.finish)
            job.bin = { start = start, finish = finish, levels = {} }
            job.frame = { time = (start + finish) / 2, pitches = {} }
        end
        if job.pitch_worker then
            local ok, value = coroutine.resume(job.pitch_worker)
            if not ok then error(value) end
            if coroutine.status(job.pitch_worker) == "dead" then
                job.frame.pitches[inventory.lanes[job.lane_index].id] = value
                job.pitch_worker = nil
                job.lane_index = job.lane_index + 1
            end
        elseif job.lane_index <= #inventory.lanes then
            prepare_lane()
        else
            job.bins[#job.bins + 1], job.frames[#job.frames + 1] = job.bin, job.frame
            job.bin, job.frame = nil, nil
            job.bin_index, job.lane_index = job.bin_index + 1, 1
            job.progress = job.bin_index / total
        end
    end

    function job:step()
        if self.done then return end
        local ok, err = xpcall(function()
            if not host.is_current(r, inventory) then
                error("The project changed or was switched during analysis. Reload and retry.")
            end
            for _, accessor in pairs(self.accessors) do
                if r.AudioAccessorStateChanged(accessor) then
                    error("Source audio changed during analysis. Reload and retry.")
                end
            end
            local start = r.time_precise()
            repeat
                work()
            until self.done or r.time_precise() - start >= 0.015
        end, debug.traceback)
        if not ok then
            self.error = tostring(err)
            self.done = true
            self:close()
        end
    end

    return job
end

return processor
