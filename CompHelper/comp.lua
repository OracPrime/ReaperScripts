local comp = {}

local function check(value, message)
    if not value then error(message, 0) end
    return value
end

local function item_chunk(r, item)
    local ok, chunk = r.GetItemStateChunk(item, "", false)
    check(ok and chunk and chunk ~= "", "Could not read an item's complete state.")
    return chunk
end

local function without_geometry(chunk)
    return chunk:gsub("\nYPOS[^\n]*", "")
end

function comp.native_state(r, track)
    local ok, chunk = r.GetTrackStateChunk(track, "", false)
    if not ok then return nil, "Could not read native comp state." end
    local state, depth = { areas = {}, mode = "" }, 0
    for line in chunk:gmatch("[^\r\n]+") do
        if depth == 1 then
            if line:match("^LANEREC ") then
                local active = tonumber(line:match("^LANEREC%s+%-?%d+%s+(%-?%d+)"))
                if not active then return nil, "Unsupported native comp mode data." end
                state.active, state.mode = active >= 0 and active or nil, line
            elseif line:match("^LINKEDLANE ") then
                local values = {}
                for token in line:sub(12):gmatch("%S+") do
                    local number = tonumber(token)
                    if not number or number ~= number or math.abs(number) == math.huge then
                        return nil, "Unsupported native comp area data."
                    end
                    values[#values + 1] = number
                end
                if #values ~= 7 or values[2] <= values[1] then return nil, "Unsupported native comp area range/schema." end
                state.areas[#state.areas + 1] = values
            end
        end
        if line:match("^%s*<") then depth = depth + 1
        elseif line:match("^%s*>") then depth = depth - 1 end
    end
    return state
end

function comp.destinations(r, host, inventory)
    local names, lanes = {}, host.lanes(r, inventory.track)
    for _, lane in ipairs(lanes) do names[lane.name:upper()] = true end
    local number = 1
    while names["AC" .. number] do number = number + 1 end
    local state, err = comp.native_state(r, inventory.track)
    if not state then return nil, nil, err end
    local current
    for _, lane in ipairs(lanes) do if lane.id == state.active then current = lane end end
    if state.active ~= nil and not current then return nil, nil, "Native comp lane is no longer available." end
    return "AC" .. number, current
end

local function writable(r, host, inventory)
    check(host.is_current(r, inventory), "The project changed. Reload and analyze again before creating a comp.")
    check(host.selected_track(r) == inventory.track, "Select the analyzed track before creating a comp.")
    check(r.GetPlayStateEx(inventory.project) == 0, "Stop playback and recording before creating a comp.")
    for _, action in ipairs({ 42797, 42475, 42631 }) do
        local name = r.kbd_getTextFromCmd(action, 0)
        check(name and name ~= "", "This REAPER version does not provide the required native comp actions.")
    end
end

local function razor_states(r)
    local states = {}
    for index = 0, r.CountTracks(0) - 1 do
        local track = r.GetTrack(0, index)
        local ok, razor = r.GetSetMediaTrackInfo_String(track, "P_RAZOREDITS_EXT", "", false)
        check(ok, "Could not read razor edit selections.")
        states[#states + 1] = { track = track, razor = razor }
    end
    return states
end

local function restore_razors(r, states)
    for _, state in ipairs(states) do
        check(r.GetSetMediaTrackInfo_String(state.track, "P_RAZOREDITS_EXT", state.razor, true),
            "Could not restore razor edit selections.")
        local read, actual = r.GetSetMediaTrackInfo_String(state.track, "P_RAZOREDITS_EXT", "", false)
        check(read and actual == state.razor, "Razor edit restoration could not be verified.")
    end
end

function comp.prepare(r, host, inventory, phrases, destination)
    local ok, plan = xpcall(function()
        writable(r, host, inventory)
        check(destination == nil or destination == "current", "Choose new comp or update current comp.")
        local name, current, err = comp.destinations(r, host, inventory)
        check(name, err)
        if destination == "current" then
            check(current, "Activate the desired native comp lane in REAPER first, then reload and analyze.")
            name = current.name
        end
        local native = check(comp.native_state(r, inventory.track), "Could not read native comp state.")
        local plan = {
            inventory = inventory, state = inventory.state, destination = destination,
            lane = destination == "current" and current.id or nil, name = name, native = native,
            lane_count = r.GetMediaTrackInfo_Value(inventory.track, "I_NUMFIXEDLANES"),
            settings = r.GetMediaTrackInfo_Value(inventory.track, "C_LANESETTINGS"),
            auto_fade = r.GetToggleCommandStateEx(0, 42631),
            segments = {}, originals = {}, lane_states = {}, razors = razor_states(r),
            unresolved = 0, partial = 0, duration = 0
        }
        check(plan.auto_fade == 0 or plan.auto_fade == 1, "Could not read native comp crossfade preference.")
        for lane = 0, plan.lane_count - 1 do
            local read, lane_name = r.GetSetMediaTrackInfo_String(inventory.track, "P_LANENAME:" .. lane, "", false)
            check(read, "Could not read lane names.")
            plan.lane_states[lane + 1] = {
                name = lane_name, plays = r.GetMediaTrackInfo_Value(inventory.track, "C_LANEPLAYS:" .. lane)
            }
        end
        local sources, selected, chunks = {}, {}, {}
        for _, lane in ipairs(inventory.lanes) do
            check(lane.id ~= plan.lane, "The current comp lane cannot also be a selected source.")
            sources[lane.id], selected[lane.id] = lane, true
        end
        local fresh, problem = host.inventory(r, inventory.project, inventory.track, selected)
        check(fresh, problem)
        check(math.abs(fresh.start - inventory.start) < 1e-8 and math.abs(fresh.finish - inventory.finish) < 1e-8,
            "The analysis range changed. Restore the time selection or analyze again.")
        for index = 0, r.CountTrackMediaItems(inventory.track) - 1 do
            local item = r.GetTrackMediaItem(inventory.track, index)
            local chunk = item_chunk(r, item)
            local start = r.GetMediaItemInfo_Value(item, "D_POSITION")
            local finish = start + r.GetMediaItemInfo_Value(item, "D_LENGTH")
            local lane = r.GetMediaItemInfo_Value(item, "I_FIXEDLANE")
            local replacing = lane == plan.lane and start < inventory.finish and finish > inventory.start
            if replacing then
                check(r.GetMediaItemInfo_Value(item, "C_LOCK") % 2 == 0,
                    "The destination range contains a locked item. Unlock it before updating.")
            end
            local _, guid = r.GetSetMediaItemInfo_String(item, "GUID", "", false)
            plan.originals[#plan.originals + 1] = { item = item, guid = guid, chunk = chunk, lane = lane, replacing = replacing }
            chunks[item] = chunk
        end
        for _, area in ipairs(native.areas) do
            check(not (area[4] == plan.lane and area[1] < inventory.finish and area[2] > inventory.start
                and area[5] ~= -1), "The destination has unsynced comp areas. Resolve them in REAPER before updating.")
        end
        local previous = inventory.start
        for _, phrase in ipairs(phrases) do
            check(phrase.start == phrase.start and phrase.finish == phrase.finish and phrase.start >= previous
                and phrase.finish > phrase.start and phrase.finish <= inventory.finish,
                "Phrase boundaries must be ordered, non-overlapping and within the analysis range.")
            previous = phrase.finish
            local choice = phrase.locked and phrase.manual or phrase.suggestion
            if choice == nil then plan.unresolved = plan.unresolved + 1
            else
                local lane = check(sources[choice], "A phrase choice is no longer a selected source lane.")
                local duration = 0
                for _, source in ipairs(lane.items) do
                    check(r.ValidatePtr2(inventory.project, source.item, "MediaItem*") and chunks[source.item],
                        "A source item is no longer available. Reload and analyze again.")
                    local _, guid = r.GetSetMediaItemInfo_String(source.item, "GUID", "", false)
                    local take = check(r.GetActiveTake(source.item), "A source take is no longer available.")
                    local _, take_guid = r.GetSetMediaItemTakeInfo_String(take, "GUID", "", false)
                    check(guid == source.item_guid and take_guid == source.take_guid,
                        "A source item's identity changed. Reload and analyze again.")
                    local start, finish = math.max(phrase.start, source.start), math.min(phrase.finish, source.finish)
                    if finish > start then
                        plan.segments[#plan.segments + 1] = { start = start, finish = finish, lane = lane.id }
                        duration = duration + finish - start
                    end
                end
                plan.duration = plan.duration + duration
                if duration < phrase.finish - phrase.start - 1e-8 then plan.partial = plan.partial + 1 end
            end
        end
        check(#plan.segments > 0, "No chosen source audio. Choose at least one available phrase.")
        check(host.is_current(r, inventory), "The project changed during preflight. Reload and analyze again.")
        plan.gaps = math.max(0, inventory.finish - inventory.start - plan.duration)
        return plan
    end, function(err) return tostring(err) end)
    if not ok then return nil, plan end
    return plan
end

function comp.summary(plan)
    return string.format("%s: %s\nRange: %.3f - %.3f seconds\n"
        .. "%d native source selections; %d unresolved phrases; %d partial phrases; %.3f seconds left as gaps.\n\n"
        .. "%s\nSource items remain unchanged. REAPER creates real, editable, source-linked comp areas.\n"
        .. "The destination stays in native comping mode and plays exclusively. Transport will not start.\n"
        .. "Automatic comp crossfades are temporarily disabled/restored to keep exact ranges and gaps. "
        .. "Adjust transitions using REAPER's native comp controls afterward.\n"
        .. "Razor selections are restored. One undo restores the entire operation.\n\nCreate comp?",
        plan.destination == "current" and "Update current comp lane" or "Create new comp lane", plan.name,
        plan.inventory.start, plan.inventory.finish, #plan.segments, plan.unresolved, plan.partial, plan.gaps,
        plan.destination == "current"
            and "Existing comp selections INSIDE THE ENTIRE ANALYZED RANGE will be replaced, including gaps. Outside selections are retained."
            or "REAPER will insert a new native comp lane, named " .. plan.name .. ".")
end

local function fade_preference(r, value, project)
    local current = r.GetToggleCommandStateEx(0, 42631)
    check(current == 0 or current == 1, "Could not read native comp crossfade preference.")
    if current ~= value then r.Main_OnCommandEx(42631, 0, project) end
    check(r.GetToggleCommandStateEx(0, 42631) == value, "Could not restore/set native comp crossfade preference.")
end

local function covered(start, finish, intervals)
    table.sort(intervals, function(a, b) return a[1] < b[1] end)
    local position = start
    for _, interval in ipairs(intervals) do
        if interval[1] > position + 1e-7 then return false end
        if interval[2] > position then position = interval[2] end
        if position >= finish - 1e-7 then return true end
    end
    return false
end

local function area_signature(area, map)
    local values = {}
    for index, value in ipairs(area) do
        if map and (index == 3 or index == 4) and value >= 0 then value = map[value] end
        values[index] = string.format("%.12g", value)
    end
    return table.concat(values, " ")
end

local function retained_areas(plan, map)
    local signatures = {}
    local function add(area, start, finish, fade_in, fade_out)
        local copy = {}
        for index, value in ipairs(area) do copy[index] = value end
        copy[1], copy[2], copy[6], copy[7] = start, finish, fade_in, fade_out
        local key = area_signature(copy, map)
        signatures[key] = (signatures[key] or 0) + 1
    end
    for _, area in ipairs(plan.native.areas) do
        if area[4] ~= plan.lane or plan.destination == nil
            or area[2] <= plan.inventory.start or area[1] >= plan.inventory.finish then
            add(area, area[1], area[2], area[6], area[7])
        else
            if area[1] < plan.inventory.start then add(area, area[1], plan.inventory.start, area[6], 0) end
            if area[2] > plan.inventory.finish then add(area, plan.inventory.finish, area[2], 0, area[7]) end
        end
    end
    return signatures
end

local function verify_rollback(r, plan)
    local track = plan.inventory.track
    check(r.GetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES") == plan.lane_count
        and r.GetMediaTrackInfo_Value(track, "C_LANESETTINGS") == plan.settings
        and r.CountTrackMediaItems(track) == #plan.originals, "Rollback item/lane count/settings mismatch.")
    local expected = {}
    for _, original in ipairs(plan.originals) do expected[original.guid] = original end
    for index = 0, r.CountTrackMediaItems(track) - 1 do
        local item = r.GetTrackMediaItem(track, index)
        local _, guid = r.GetSetMediaItemInfo_String(item, "GUID", "", false)
        local original = expected[guid]
        check(original and r.GetMediaItemInfo_Value(item, "I_FIXEDLANE") == original.lane
            and without_geometry(item_chunk(r, item)) == without_geometry(original.chunk),
            "Rollback did not restore original item content.")
        expected[guid] = nil
    end
    check(next(expected) == nil, "Rollback lost an original item.")
    for lane, state in ipairs(plan.lane_states) do
        local read, name = r.GetSetMediaTrackInfo_String(track, "P_LANENAME:" .. (lane - 1), "", false)
        check(read and name == state.name
            and r.GetMediaTrackInfo_Value(track, "C_LANEPLAYS:" .. (lane - 1)) == state.plays,
            "Rollback did not restore lane names/playback.")
    end
    local native = check(comp.native_state(r, track), "Could not verify native rollback.")
    check(native.mode == plan.native.mode and #native.areas == #plan.native.areas, "Rollback native comp mode/area mismatch.")
    local old, current = {}, {}
    for _, area in ipairs(plan.native.areas) do old[#old + 1] = area_signature(area) end
    for _, area in ipairs(native.areas) do current[#current + 1] = area_signature(area) end
    table.sort(old); table.sort(current)
    check(table.concat(old, "\n") == table.concat(current, "\n"), "Rollback did not restore native comp selections.")
end

function comp.apply(r, host, plan)
    local inventory, track, project = plan.inventory, plan.inventory.track, plan.inventory.project
    local ready, reason = pcall(function()
        writable(r, host, inventory)
        check(r.GetProjectStateChangeCount(project) == plan.state, "The project changed after confirmation. Try again.")
        for _, original in ipairs(plan.originals) do
            check(r.ValidatePtr2(project, original.item, "MediaItem*") and item_chunk(r, original.item) == original.chunk,
                "An item changed after confirmation. Reload and analyze again.")
        end
    end)
    if not ready then return nil, tostring(reason) end
    local label = "CompHelper: native comp from choices " .. r.genGuid("")
    local target, map = plan.lane, {}
    local restore
    r.Undo_BeginBlock2(project)
    r.PreventUIRefresh(1)
    local ok, problem = xpcall(function()
        fade_preference(r, 0, project)
        if plan.destination == nil then
            r.Main_OnCommandEx(42797, 0, project)
            target = check(comp.native_state(r, track), "Could not read the new native comp.").active
            check(target ~= nil and r.GetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES") == plan.lane_count + 1,
                "REAPER did not create exactly one native comp lane.")
        else
            check(check(comp.native_state(r, track), "Could not read native comp state.").active == target,
                "The active native comp lane changed after confirmation.")
        end
        for lane = 0, plan.lane_count - 1 do
            map[lane] = plan.destination == nil and lane >= target and lane + 1 or lane
        end
        restore = razor_states(r)
        for _, state in ipairs(restore) do
            check(r.GetSetMediaTrackInfo_String(state.track, "P_RAZOREDITS_EXT", "", true),
                "Could not isolate razor edits to the target track.")
        end
        local function area(lane, start, finish)
            local count = r.GetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES")
            local razor = string.format('%.17g %.17g "" %.17g %.17g', start, finish,
                (lane + 0.2) / count, (lane + 0.8) / count)
            check(r.GetSetMediaTrackInfo_String(track, "P_RAZOREDITS_EXT", razor, true),
                "Could not select the native comp source range.")
            r.Main_OnCommandEx(42475, 0, project)
        end
        if plan.destination == "current" then
            -- A native empty-source comp clears only this range; removing its lane removes the empty areas.
            check(r.SetMediaTrackInfo_Value(track, "C_LANESETTINGS", plan.settings - plan.settings % 2),
                "Could not retain the temporary empty source lane.")
            check(r.SetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES", plan.lane_count + 1)
                and r.GetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES") == plan.lane_count + 1,
                "Could not add a temporary empty source lane.")
            area(plan.lane_count, inventory.start, inventory.finish)
            check(r.SetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES", plan.lane_count),
                "Could not remove the temporary empty source lane.")
            check(r.SetMediaTrackInfo_Value(track, "C_LANESETTINGS", plan.settings), "Could not restore lane settings.")
        end
        for _, segment in ipairs(plan.segments) do area(map[segment.lane], segment.start, segment.finish) end
        check(r.GetSetMediaTrackInfo_String(track, "P_LANENAME:" .. target, plan.name, true), "Could not name the native comp lane.")
        check(r.SetMediaTrackInfo_Value(track, "C_LANEPLAYS:" .. target, 1), "Could not set comp-only playback.")
        local native = check(comp.native_state(r, track), "Could not verify native comp areas.")
        check(native.active == target, "REAPER did not retain the destination as the active native comp lane.")
        local retained = retained_areas(plan, map)
        local function retain(value, start, finish)
            local copy = {}
            for index, field in ipairs(value) do copy[index] = field end
            copy[1], copy[2] = start, finish
            if start ~= value[1] then copy[6] = 0 end
            if finish ~= value[2] then copy[7] = 0 end
            local key = area_signature(copy)
            check(retained[key] and retained[key] > 0, "An unrelated native comp area changed.")
            retained[key] = retained[key] - 1
            if retained[key] == 0 then retained[key] = nil end
        end
        for _, area_value in ipairs(native.areas) do
            local start, finish = math.max(area_value[1], inventory.start), math.min(area_value[2], inventory.finish)
            if area_value[4] == target and finish > start then
                local allowed = {}
                for _, segment in ipairs(plan.segments) do
                    if map[segment.lane] == area_value[3] then allowed[#allowed + 1] = { segment.start, segment.finish } end
                end
                check(covered(start, finish, allowed), "Native comp source selections filled a gap or used the wrong lane.")
                if area_value[1] < inventory.start then retain(area_value, area_value[1], inventory.start) end
                if area_value[2] > inventory.finish then retain(area_value, inventory.finish, area_value[2]) end
            else
                retain(area_value, area_value[1], area_value[2])
            end
        end
        check(next(retained) == nil, "An outside native comp selection was not preserved.")
        for _, segment in ipairs(plan.segments) do
            local intervals = {}
            for _, value in ipairs(native.areas) do
                if value[4] == target and value[3] == map[segment.lane] then intervals[#intervals + 1] = { value[1], value[2] } end
            end
            check(covered(segment.start, segment.finish, intervals), "REAPER did not create the requested native comp selection.")
        end
        check(r.GetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES") == plan.lane_count + (plan.destination == nil and 1 or 0),
            "Unexpected fixed-lane count after comp creation.")
        for lane = 0, r.GetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES") - 1 do
            check(r.GetMediaTrackInfo_Value(track, "C_LANEPLAYS:" .. lane) == (lane == target and 1 or 0),
                "Comp-only lane playback could not be verified.")
        end
        local read, name = r.GetSetMediaTrackInfo_String(track, "P_LANENAME:" .. target, "", false)
        check(read and name == plan.name, "The native comp name could not be verified.")
        for index, state in ipairs(plan.lane_states) do
            local lane = map[index - 1]
            local named, old_name = r.GetSetMediaTrackInfo_String(track, "P_LANENAME:" .. lane, "", false)
            check(named and old_name == state.name, "An original lane name changed unexpectedly.")
        end
        local allowed = {}
        for _, segment in ipairs(plan.segments) do allowed[#allowed + 1] = { segment.start, segment.finish } end
        for index = 0, r.CountTrackMediaItems(track) - 1 do
            local item = r.GetTrackMediaItem(track, index)
            if r.GetMediaItemInfo_Value(item, "I_FIXEDLANE") == target then
                local start = r.GetMediaItemInfo_Value(item, "D_POSITION")
                local finish = math.min(start + r.GetMediaItemInfo_Value(item, "D_LENGTH"), inventory.finish)
                start = math.max(start, inventory.start)
                check(finish <= start or covered(start, finish, allowed), "Comp audio filled a requested gap.")
            end
        end
        for _, original in ipairs(plan.originals) do
            if not original.replacing then
                check(r.ValidatePtr2(project, original.item, "MediaItem*")
                    and r.GetMediaItemInfo_Value(original.item, "I_FIXEDLANE") == map[original.lane]
                    and without_geometry(item_chunk(r, original.item)) == without_geometry(original.chunk),
                    "An original source or unrelated item changed unexpectedly.")
            end
        end
        restore_razors(r, restore)
        fade_preference(r, plan.auto_fade, project)
    end, debug.traceback)
    r.Undo_EndBlock2(project, label, -1)
    local rolled_back = r.GetProjectStateChangeCount(project) == plan.state
    if not ok and not rolled_back and r.Undo_CanUndo2(project) == label then
        rolled_back = r.Undo_DoUndo2(project)
    end
    local cleaned, cleanup_error = pcall(function()
        fade_preference(r, plan.auto_fade, project)
        if not ok then restore_razors(r, plan.razors) end
        if not ok and rolled_back then verify_rollback(r, plan) end
    end)
    r.PreventUIRefresh(-1)
    r.TrackList_AdjustWindows(false)
    r.UpdateArrange()
    if not cleaned then
        return nil, "Comp cleanup/rollback could not be verified: " .. tostring(cleanup_error)
            .. "\n" .. tostring(problem or "") .. "\nInspect the project before continuing."
    end
    if not ok then
        return nil, "Native comp creation failed: " .. tostring(problem)
            .. (rolled_back and "\nThe operation was rolled back. Reload and analyze again."
                or "\nROLLBACK COULD NOT BE VERIFIED. Inspect the project before continuing.")
    end
    for _, lane in ipairs(inventory.lanes) do lane.id = map[lane.id] end
    inventory.state = r.GetProjectStateChangeCount(project)
    return { lane = target, name = plan.name, segments = #plan.segments, lane_map = map }
end

return comp
