local host = {}

function host.selected_track(r)
    if r.CountSelectedTracks(0) ~= 1 then
        return nil, "Select exactly one fixed-lane track."
    end
    local track = r.GetSelectedTrack(0, 0)
    if r.GetMediaTrackInfo_Value(track, "I_FREEMODE") ~= 2 then
        return nil, "The selected track is not in fixed item lanes mode."
    end
    return track
end

function host.lanes(r, track)
    local lanes = {}
    local count = r.GetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES")
    for lane = 0, count - 1 do
        local _, name = r.GetSetMediaTrackInfo_String(track, "P_LANENAME:" .. lane, "", false)
        if not name or name == "" then name = "Lane " .. (lane + 1) end
        lanes[#lanes + 1] = { id = lane, name = name }
    end
    return lanes
end

local function close_to(a, b)
    return math.abs(a - b) < 1e-8
end

function host.inventory(r, project, track, selected)
    local selected_count = 0
    for _, enabled in pairs(selected) do if enabled then selected_count = selected_count + 1 end end
    if selected_count == 0 then return nil, "Select at least one source lane." end
    local state = r.GetProjectStateChangeCount(project)
    local lanes, first, last = {}, nil, nil
    for _, lane in ipairs(host.lanes(r, track)) do
        if selected[lane.id] then
            lane.items = {}
            lanes[#lanes + 1] = lane
        end
    end
    if #lanes ~= selected_count then return nil, "Source lanes changed; reload the track." end
    local lookup = {}
    for _, lane in ipairs(lanes) do lookup[lane.id] = lane end

    for i = 0, r.CountTrackMediaItems(track) - 1 do
        local item = r.GetTrackMediaItem(track, i)
        local lane_id = r.GetMediaItemInfo_Value(item, "I_FIXEDLANE")
        local lane = lookup[lane_id]
        if lane then
            local label = lane.name .. ", item " .. (i + 1)
            local take = r.GetActiveTake(item)
            if not take or r.CountTakes(item) ~= 1 or r.TakeIsMIDI(take) then
                return nil, label .. ": requires exactly one active audio take."
            end
            if r.GetMediaItemInfo_Value(item, "B_MUTE") ~= 0 then
                return nil, label .. ": muted items are not supported."
            end
            local source = r.GetMediaItemTake_Source(take)
            if not source or r.GetMediaSourceSampleRate(source) <= 0 then
                return nil, label .. ": missing or unsupported audio source."
            end
            if r.GetMediaSourceNumChannels(source) ~= 1 then
                return nil, label .. ": only mono audio sources are currently supported."
            end
            local source_type = r.GetMediaSourceType(source, "")
            if source_type == "SECTION" then
                return nil, label .. ": section/reversed sources are not supported."
            end
            local rate = r.GetMediaItemTakeInfo_Value(take, "D_PLAYRATE")
            local transpose = r.GetMediaItemTakeInfo_Value(take, "D_PITCH")
            local offset = r.GetMediaItemTakeInfo_Value(take, "D_STARTOFFS")
            if not close_to(rate, 1) or not close_to(transpose, 0)
                or r.GetTakeNumStretchMarkers(take) ~= 0 then
                return nil, label .. ": playback rate, pitch changes and stretch markers are not supported."
            end
            local start = r.GetMediaItemInfo_Value(item, "D_POSITION")
            local length = r.GetMediaItemInfo_Value(item, "D_LENGTH")
            local source_length, length_is_beats = r.GetMediaSourceLength(source)
            if type(source_length) ~= "number" or offset < 0 or length <= 0
                or length_is_beats or offset + length > source_length + 1e-6 then
                return nil, label .. ": looped, invalid or beat-based audio sources are not supported."
            end
            local _, item_guid = r.GetSetMediaItemInfo_String(item, "GUID", "", false)
            local _, take_guid = r.GetSetMediaItemTakeInfo_String(take, "GUID", "", false)
            if not item_guid or item_guid == "" or not take_guid or take_guid == "" then
                return nil, label .. ": could not read item/take identity."
            end
            lane.items[#lane.items + 1] = {
                item = item, take = take, item_guid = item_guid, take_guid = take_guid,
                start = start, finish = start + length, offset = offset
            }
            first = first and math.min(first, start) or start
            last = last and math.max(last, start + length) or start + length
        end
    end
    for _, lane in ipairs(lanes) do
        table.sort(lane.items, function(a, b) return a.start < b.start end)
        for i = 2, #lane.items do
            if lane.items[i].start < lane.items[i - 1].finish - 1e-9 then
                return nil, lane.name .. ": overlapping source items are ambiguous."
            end
        end
    end
    if not first then return nil, "The selected lanes contain no audio items." end
    local selection_start, selection_end = r.GetSet_LoopTimeRange2(project, false, false, 0, 0, false)
    if selection_end > selection_start then
        first, last = math.max(first, selection_start), math.min(last, selection_end)
    end
    if last <= first then return nil, "The time selection does not overlap the selected items." end
    if r.GetProjectStateChangeCount(project) ~= state then
        return nil, "The project changed while scanning; retry."
    end
    return { project = project, track = track, state = state, lanes = lanes, start = first, finish = last }
end

function host.is_current(r, inventory)
    local current = r.EnumProjects(-1, "")
    return current == inventory.project
        and r.ValidatePtr2(current, inventory.track, "MediaTrack*")
        and r.GetProjectStateChangeCount(current) == inventory.state
end

return host
