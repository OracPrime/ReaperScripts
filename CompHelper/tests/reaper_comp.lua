-- Run only in an empty disposable project with an isolated REAPER resource folder.
local r = reaper
local directory = debug.getinfo(1, "S").source:match("^@(.+[\\/])")
local root = directory .. ".." .. package.config:sub(1, 1)
local comp, host, analysis = dofile(root .. "comp.lua"), dofile(root .. "host.lua"), dofile(root .. "analysis.lua")
local track, backing_track, wav, effect, saved
local source_guids = {}
local function close(a, b) assert(math.abs(a - b) < 1e-7, tostring(a) .. " ~= " .. tostring(b)) end
local function set(item, key, value) assert(r.SetMediaItemInfo_Value(item, key, value)) end
local function chunk(item)
    local ok, value = r.GetItemStateChunk(item, "", false)
    assert(ok)
    return value:gsub("\nYPOS[^\n]*", "")
end
local function find(guid)
    for index = 0, r.CountTrackMediaItems(track) - 1 do
        local item = r.GetTrackMediaItem(track, index)
        local _, current = r.GetSetMediaItemInfo_String(item, "GUID", "", false)
        if current == guid then return item end
    end
    error("Original source item missing.")
end
local function source_lane(index) return r.GetMediaItemInfo_Value(find(source_guids[index]), "I_FIXEDLANE") end
local function items_on(lane)
    local items = {}
    for index = 0, r.CountTrackMediaItems(track) - 1 do
        local item = r.GetTrackMediaItem(track, index)
        if r.GetMediaItemInfo_Value(item, "I_FIXEDLANE") == lane then items[#items + 1] = item end
    end
    table.sort(items, function(a, b)
        return r.GetMediaItemInfo_Value(a, "D_POSITION") < r.GetMediaItemInfo_Value(b, "D_POSITION")
    end)
    return items
end
local function model()
    return assert(host.inventory(r, r.EnumProjects(-1, ""), track,
        { [source_lane(1)] = true, [source_lane(2)] = true }))
end
local function phrases(swapped)
    return { { start = 3, finish = 4, locked = true, manual = source_lane(swapped and 2 or 1) },
        { start = 4, finish = 5 }, { start = 5, finish = 6, suggestion = source_lane(swapped and 1 or 2) } }
end
local function same_project()
    local result = {}
    for index = 0, r.CountTrackMediaItems(track) - 1 do
        result[#result + 1] = chunk(r.GetTrackMediaItem(track, index))
    end
    table.sort(result)
    return table.concat(result)
end
local function native_text()
    local native = assert(comp.native_state(r, track))
    local result = { native.mode }
    for _, area in ipairs(native.areas) do result[#result + 1] = table.concat(area, " ") end
    table.sort(result)
    return table.concat(result, "\n")
end
local function linked(start, finish, source, destination)
    for _, area in ipairs(assert(comp.native_state(r, track)).areas) do
        if area[3] == source and area[4] == destination
            and area[1] <= start + 1e-7 and area[2] >= finish - 1e-7 then return area end
    end
    error(string.format("Missing native source selection %.3f-%.3f, lane %d -> %d", start, finish, source, destination))
end
local function razor(target, value)
    local ok, text = r.GetSetMediaTrackInfo_String(target, "P_RAZOREDITS_EXT", value or "", value ~= nil)
    assert(ok)
    return text
end
local function add_area(start, finish, source)
    local count = r.GetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES")
    razor(track, string.format('%.17g %.17g "" %.17g %.17g', start, finish, (source + 0.2) / count, (source + 0.8) / count))
    r.Main_OnCommandEx(42475, 0, 0)
    razor(track, "")
end
local function run()
    assert(r.CountTracks(0) == 0, "Comp integration requires an empty disposable project.")
    assert(r.GetPlayStateEx(0) == 0)
    local separator = package.config:sub(1, 1)
    local resource = r.GetResourcePath() .. separator
    local id = r.genGuid(""):gsub("[{}%-]", "")
    wav, effect, saved = resource .. "comp-" .. id .. ".wav",
        resource .. "Effects" .. separator .. "comp-" .. id .. ".jsfx", resource .. "comp-" .. id .. ".rpp"
    r.RecursiveCreateDirectory(resource .. "Effects", 0)
    local fx = assert(io.open(effect, "w"))
    fx:write("desc:CompHelper synthetic gain\nslider1:0.5<0,1,0.01>Gain\n@sample\nspl0 *= slider1;\nspl1 *= slider1;\n")
    fx:close()
    local file = assert(io.open(wav, "wb"))
    local rate, count = 8000, 80000
    file:write("RIFF", string.pack("<I4", 36 + count * 2), "WAVEfmt ",
        string.pack("<I4I2I2I4I4I2I2", 16, 1, 1, rate, rate * 2, 2, 16),
        "data", string.pack("<I4", count * 2))
    for index = 0, count - 1 do file:write(string.pack("<i2", math.floor(10000 * math.sin(index * 0.1)))) end
    file:close()
    r.InsertTrackAtIndex(0, false)
    track = r.GetTrack(0, 0)
    assert(r.SetMediaTrackInfo_Value(track, "I_FREEMODE", 2))
    r.SetOnlyTrackSelected(track)
    local function add(lane, start, length, offset)
        local item = assert(r.AddMediaItemToTrack(track))
        local take = assert(r.AddTakeToMediaItem(item))
        assert(r.SetMediaItemTake_Source(take, assert(r.PCM_Source_CreateFromFile(wav))))
        set(item, "D_POSITION", start); set(item, "D_LENGTH", length); set(item, "I_FIXEDLANE", lane)
        assert(r.SetMediaItemTakeInfo_Value(take, "D_STARTOFFS", offset))
        return item, take
    end
    local source, take = add(0, 2, 6, 0.5)
    local second = add(1, 2, 3.5, 0.25)
    _, source_guids[1] = r.GetSetMediaItemInfo_String(source, "GUID", "", false)
    _, source_guids[2] = r.GetSetMediaItemInfo_String(second, "GUID", "", false)
    add(2, 1, 8, 0)
    for lane, name in ipairs({ "Vocal A", "Vocal B", "C1" }) do
        assert(r.GetSetMediaTrackInfo_String(track, "P_LANENAME:" .. (lane - 1), name, true))
    end
    set(source, "D_VOL", 0.7)
    set(source, "I_CUSTOMCOLOR", r.ColorToNative(120, 40, 60) | 0x1000000)
    set(source, "I_GROUPID", 7); set(second, "I_GROUPID", 7)
    assert(r.SetMediaItemTakeInfo_Value(take, "D_VOL", 0.6))
    assert(r.SetMediaItemTakeInfo_Value(take, "D_PAN", 0.2))
    set(source, "B_UISEL", 1); set(second, "B_UISEL", 0)
    r.Main_OnCommand(40693, 0)
    local envelope = assert(r.GetTakeEnvelopeByName(take, "Volume"))
    local scaling = r.GetEnvelopeScalingMode(envelope)
    assert(r.InsertEnvelopePoint(envelope, 0, r.ScaleToEnvelopeMode(scaling, 0.4), 0, 0, false, true))
    assert(r.InsertEnvelopePoint(envelope, 4, r.ScaleToEnvelopeMode(scaling, 0.9), 0, 0, false, true))
    r.Envelope_SortPoints(envelope)
    local fx_index = r.TakeFX_AddByName(take, "JS: comp-" .. id .. ".jsfx", 1)
    assert(fx_index >= 0, "Could not load the synthetic test JSFX.")
    assert(r.TakeFX_SetParam(take, fx_index, 0, 0.37))
    set(source, "C_LOCK", 1)
    r.InsertTrackAtIndex(1, false)
    backing_track = r.GetTrack(0, 1)
    local backing = assert(r.AddMediaItemToTrack(backing_track))
    local backing_take = assert(r.AddTakeToMediaItem(backing))
    assert(r.SetMediaItemTake_Source(backing_take, assert(r.PCM_Source_CreateFromFile(wav))))
    set(backing, "D_POSITION", 20); set(backing, "D_LENGTH", 1)
    r.Main_OnCommand(40311, 0)
    assert(r.GetToggleCommandStateEx(0, 40311) == 1, "All-track ripple was not enabled.")
    r.GetSet_LoopTimeRange2(0, true, false, 3, 6, false)
    r.SetEditCurPos(4.2, false, false)
    razor(track, '2.1 2.4 "" 0.1 0.2')
    razor(backing_track, '20 20.5 "" 0 1')
    r.UpdateArrange()
    r.Undo_OnStateChangeEx2(0, "CompHelper fixture", -1, -1)
    local before, baseline_count = same_project(), r.CountTrackMediaItems(track)
    local sources_before = { chunk(source), chunk(second) }
    local backing_before, fade_before = chunk(backing), r.GetToggleCommandStateEx(0, 42631)
    local original_razor, backing_razor = razor(track), razor(backing_track)
    local plan = assert(comp.prepare(r, host, model(), phrases()))
    assert(plan.name == "AC1" and plan.unresolved == 1 and plan.partial == 1)
    close(plan.gaps, 1.5)
    -- Prohibit the old copied-output backend; native actions perform all media writes.
    local original_add, original_write = r.AddMediaItemToTrack, r.SetItemStateChunk
    r.AddMediaItemToTrack = function() error("Copied-output fallback called.") end
    r.SetItemStateChunk = function() error("Manual item chunk write called.") end
    local created, err = comp.apply(r, host, plan)
    r.AddMediaItemToTrack, r.SetItemStateChunk = original_add, original_write
    assert(created, err)
    assert(created.name == "AC1" and created.lane == 0)
    assert(created.lane_map[0] == 1 and source_lane(1) == 1 and source_lane(2) == 2)
    assert(host.is_current(r, plan.inventory), "Successful output invalidated unchanged analysis.")
    assert(comp.destinations(r, host, plan.inventory) == "AC2")
    assert(#assert(comp.native_state(r, track)).areas == 2)
    linked(3, 4, source_lane(1), 0); linked(5, 5.5, source_lane(2), 0)
    local output = items_on(0)
    assert(#output == 2)
    close(r.GetMediaItemInfo_Value(output[1], "D_POSITION"), 3)
    close(r.GetMediaItemInfo_Value(output[1], "D_LENGTH"), 1)
    close(r.GetMediaItemInfo_Value(output[2], "D_LENGTH"), 0.5)
    close(r.GetMediaItemInfo_Value(output[1], "D_VOL"), 0.7)
    local output_take = assert(r.GetActiveTake(output[1]))
    close(r.GetMediaItemTakeInfo_Value(output_take, "D_STARTOFFS"), 1.5)
    close(r.GetMediaItemTakeInfo_Value(output_take, "D_VOL"), 0.6)
    close(r.GetMediaItemTakeInfo_Value(output_take, "D_PAN"), 0.2)
    assert(r.TakeFX_GetCount(output_take) == 1)
    close(r.TakeFX_GetParam(output_take, 0, 0), 0.37)
    local output_envelope = assert(r.GetTakeEnvelopeByName(output_take, "Volume"))
    local _, expected = r.Envelope_Evaluate(envelope, 1.2, 8000, 1)
    local _, actual = r.Envelope_Evaluate(output_envelope, 0.2, 8000, 1)
    close(actual, expected)
    close(r.GetCursorPositionEx(0), 4.2)
    local first, last = r.GetSet_LoopTimeRange2(0, false, false, 0, 0, false)
    close(first, 3); close(last, 6)
    assert(r.GetPlayStateEx(0) == 0 and r.GetToggleCommandStateEx(0, 42631) == fade_before)
    for lane = 0, 3 do
        assert(r.GetMediaTrackInfo_Value(track, "C_LANEPLAYS:" .. lane) == (lane == 0 and 1 or 0))
    end
    assert(chunk(find(source_guids[1])) == sources_before[1] and chunk(find(source_guids[2])) == sources_before[2])
    assert(chunk(backing) == backing_before and razor(backing_track) == backing_razor)
    assert(razor(track) ~= original_razor, "Native insertion should remap razor lane geometry.")
    local created_native = native_text()
    r.Undo_BeginBlock2(0)
    for index = 0, r.CountTrackMediaItems(track) - 1 do set(r.GetTrackMediaItem(track, index), "B_UISEL", 0) end
    set(output[1], "B_UISEL", 1)
    r.Main_OnCommandEx(42708, 0, 0)
    r.Undo_EndBlock2(0, "Synthetic native source switch", -1)
    linked(3, 4, source_lane(2), 0)
    close(r.GetMediaItemTakeInfo_Value(r.GetActiveTake(items_on(0)[1]), "D_STARTOFFS"), 1.25)
    assert(r.Undo_DoUndo2(0))
    track = r.GetTrack(0, 0)
    assert(native_text() == created_native, "Undo native source edit failed.")
    assert(r.Undo_DoUndo2(0))
    track = r.GetTrack(0, 0)
    assert(r.CountTrackMediaItems(track) == baseline_count and same_project() == before, "Single undo did not restore originals.")
    assert(r.GetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES") == 3 and razor(track) == original_razor)
    assert(r.Undo_DoRedo2(0))
    track, backing_track = r.GetTrack(0, 0), r.GetTrack(0, 1)
    assert(native_text() == created_native and #items_on(0) == 2, "Redo lost native provenance.")
    if fade_before == 1 then r.Main_OnCommandEx(42631, 0, 0) end
    razor(backing_track, "")
    add_area(2.2, 3.2, source_lane(1)); add_area(5.8, 7.5, source_lane(1))
    if fade_before == 1 then r.Main_OnCommandEx(42631, 0, 0) end
    razor(track, '2.1 2.4 "" 0.3 0.4'); razor(backing_track, backing_razor)
    local locked, lock_error = comp.prepare(r, host, model(), phrases(true), "current")
    assert(not locked and lock_error:find("locked item", 1, true), "Inherited destination locks were not protected.")
    for _, item in ipairs(items_on(0)) do set(item, "C_LOCK", 0) end
    r.Undo_OnStateChangeEx2(0, "Outside comp selections and unlocked destination fixture", -1, -1)
    local target_razor = razor(track)
    local before_update, native_before_update = same_project(), native_text()
    local replacement = assert(comp.prepare(r, host, model(), phrases(true), "current"))
    created, err = comp.apply(r, host, replacement)
    assert(created, err)
    assert(created.lane == 0 and r.GetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES") == 4, "Temporary clearing lane leaked.")
    linked(2.2, 3, source_lane(1), 0); linked(3, 4, source_lane(2), 0)
    linked(5, 6, source_lane(1), 0); linked(6, 7.5, source_lane(1), 0)
    for _, area in ipairs(assert(comp.native_state(r, track)).areas) do
        assert(area[2] <= 4 + 1e-7 or area[1] >= 5 - 1e-7, "Unresolved phrase retained a native selection.")
    end
    assert(razor(track) == target_razor and razor(backing_track) == backing_razor)
    assert(r.GetToggleCommandStateEx(0, 42631) == fade_before)
    assert(chunk(find(source_guids[1])) == sources_before[1] and chunk(find(source_guids[2])) == sources_before[2])
    assert(chunk(r.GetTrackMediaItem(backing_track, 0)) == backing_before)
    assert(r.Undo_DoUndo2(0))
    track = r.GetTrack(0, 0)
    assert(same_project() == before_update and native_text() == native_before_update, "Update undo lost outside/inside native selections.")
    assert(r.Undo_DoRedo2(0))
    track, backing_track = r.GetTrack(0, 0), r.GetTrack(0, 1)
    for _, item in ipairs(items_on(0)) do set(item, "C_LOCK", 0) end
    r.Undo_OnStateChangeEx2(0, "Unlocked destination failure fixture", -1, -1)
    local before_failure, native_before_failure = same_project(), native_text()
    for _, mode in ipairs({ "current", "new" }) do
        local failing = assert(comp.prepare(r, host, model(), phrases(true), mode == "current" and mode or nil))
        local original_command, area_calls = r.Main_OnCommandEx, 0
        r.Main_OnCommandEx = function(command, ...)
            if command == 42475 then
                area_calls = area_calls + 1
                if area_calls == 2 then error("Injected native comp action failure.") end
            end
            return original_command(command, ...)
        end
        local failed, failure = comp.apply(r, host, failing)
        r.Main_OnCommandEx = original_command
        assert(not failed and failure:find("operation was rolled back", 1, true), failure)
        track, backing_track = r.GetTrack(0, 0), r.GetTrack(0, 1)
        assert(same_project() == before_failure and native_text() == native_before_failure, "Rollback lost native comp state/content.")
        assert(razor(track) == target_razor and razor(backing_track) == backing_razor)
        assert(r.GetToggleCommandStateEx(0, 42631) == fade_before)
        assert(r.GetMediaTrackInfo_Value(track, "I_NUMFIXEDLANES") == 4)
    end
    local saved_native = native_text()
    r.Main_SaveProjectEx(0, saved, 0)
    r.Main_openProject("noprompt:" .. saved)
    track = r.GetTrack(0, 0)
    assert(native_text() == saved_native, "Save/reopen did not preserve native comp selections.")
    local _, name = r.GetSetMediaTrackInfo_String(track, "P_LANENAME:0", "", false)
    assert(name == "AC1")
    r.SetOnlyTrackSelected(track)
    local second_new = assert(comp.prepare(r, host, model(), phrases()))
    created, err = comp.apply(r, host, second_new)
    assert(created, err)
    assert(created.name == "AC2" and created.lane == 0 and source_lane(1) == 2)
    linked(3, 4, source_lane(1), 0); linked(5, 5.5, source_lane(2), 0)
    linked(3, 4, source_lane(2), 1); linked(6, 7.5, source_lane(1), 1)
    local tail_bins = {}
    for index = 0, 59 do
        local level = index >= 4 and index < 14 and 0.1 or index >= 14 and index < 25 and 0.006 or 0
        tail_bins[#tail_bins + 1] = {
            start = 3 + index * 0.05, finish = 3 + (index + 1) * 0.05, levels = { level }
        }
    end
    local detected = analysis.phrases(tail_bins)
    assert(#detected == 1 and detected[1].finish >= 4.25, "Quiet tail was excluded from the proposed phrase.")
    detected[1].suggestion = source_lane(1)
    local tail_plan = assert(comp.prepare(r, host, model(), detected))
    local expected_end = detected[1].finish
    close(tail_plan.segments[1].finish, expected_end)
    created, err = comp.apply(r, host, tail_plan)
    assert(created, err)
    linked(3.2, expected_end, source_lane(1), created.lane)
    local tail_output = items_on(created.lane)
    assert(#tail_output == 1)
    close(r.GetMediaItemInfo_Value(tail_output[1], "D_POSITION")
        + r.GetMediaItemInfo_Value(tail_output[1], "D_LENGTH"), expected_end)
    return "PASS: native comp; REAPER " .. r.GetAppVersion()
        .. "; LINKEDLANE provenance, native source switching, AC naming/insertion, source integrity, "
        .. "FX/envelope/offsets, gaps, range-only updates, razor/preferences, grouped sources/all-track ripple, "
        .. "single undo/redo, new/update failure rollback, save/reopen, retained inactive comps and quiet phrase tails."
end

local ok, result = xpcall(run, debug.traceback)
if not ok then result = "FAIL: " .. tostring(result) end
if track then
    track = r.GetTrack(0, 0)
    if track then r.DeleteTrack(track) end
end
if backing_track then
    backing_track = r.GetTrack(0, 0)
    if backing_track then r.DeleteTrack(backing_track) end
end
for _, path in ipairs({ wav, effect, saved, saved and saved .. "-bak", wav and wav .. ".reapeaks" }) do
    if path then
        local file = io.open(path, "rb")
        if file then
            file:close()
            local removed, err = os.remove(path)
            if not removed then result = result .. "\nCleanup failed: " .. tostring(err) end
        end
    end
end
_G.COMPH_COMP_TEST_RESULT = result
r.ShowConsoleMsg(result .. "\n")
