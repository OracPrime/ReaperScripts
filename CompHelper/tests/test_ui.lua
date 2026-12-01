local project, track = {}, {}
local items = {
    { lane = 0, length = 0.9, take = { hz = 440, guid = "take0" }, guid = "item0" },
    { lane = 1, length = 2, take = { hz = 440, guid = "take1" }, guid = "item1" }
}
local r = {}
reaper = r
local scheduled, buttons, texts, errors = nil, {}, {}, {}
local inputs, toggles, headers, hits = {}, {}, {}, {}
local combos, previews, prompts = {}, {}, {}
local native_active, lane_count, confirm_creation = 2, 3, false
local lane_names = { [0] = "P_LANENAME:0", [1] = "P_LANENAME:1", [2] = "P_LANENAME:2" }
local visible, end_count, arrange_reads = true, 0, 0
local cursor_x, cursor_y = 0, 0
local select_lanes, state, exit_handler = true, 1, nil
function r.ImGui_CreateContext() return {} end
function r.ImGui_GetVersion() return "1.90", 19000, "0.10.0.5" end
function r.atexit(fn) exit_handler = fn end
function r.defer(fn) scheduled = fn end
function r.MB(message, title, kind)
    if title == "Create comp from choices" and kind == 4 then
        prompts[#prompts + 1] = message
        return confirm_creation and 6 or 7
    end
    errors[#errors + 1] = message
end
function r.CountSelectedTracks() return 1 end
function r.GetSelectedTrack() return track end
function r.GetMediaTrackInfo_Value(_, key)
    return ({ I_FREEMODE = 2, I_NUMFIXEDLANES = lane_count, C_LANESETTINGS = 9 })[key] or 0
end
function r.GetSetMediaTrackInfo_String(_, key)
    if key == "P_RAZOREDITS_EXT" then return true, "" end
    return true, lane_names[tonumber(key:match(":(%d+)"))]
end
function r.EnumProjects() return project end
function r.ValidatePtr2() return true end
function r.GetProjectStateChangeCount() return state end
function r.CountTrackMediaItems() return #items end
function r.GetTrackMediaItem(_, index) return items[index + 1] end
function r.GetMediaItemInfo_Value(item, key)
    return ({ I_FIXEDLANE = item.lane, D_POSITION = 5, D_LENGTH = item.length, B_MUTE = 0 })[key]
end
function r.GetActiveTake(item) return item.take end
function r.CountTakes() return 1 end
function r.TakeIsMIDI() return false end
function r.GetMediaItemTake_Source(take) return take end
function r.GetMediaSourceSampleRate() return 8000 end
function r.GetMediaSourceNumChannels() return 1 end
function r.GetMediaSourceType() return "WAVE" end
function r.GetMediaItemTakeInfo_Value(_, key)
    return ({ D_PLAYRATE = 1, D_PITCH = 0, D_STARTOFFS = 0 })[key]
end
function r.GetTakeNumStretchMarkers() return 0 end
function r.GetMediaSourceLength() return 2, false end
function r.GetSetMediaItemInfo_String(item) return true, item.guid end
function r.GetSetMediaItemTakeInfo_String(take) return true, take.guid end
function r.GetSet_LoopTimeRange2() return 0, 0 end
function r.time_precise() return os.clock() end
function r.CreateTakeAudioAccessor(take) return take end
function r.DestroyAudioAccessor() end
function r.AudioAccessorStateChanged() return false end
function r.new_array() return {} end
function r.GetAudioAccessorSamples(take, rate, _, start, count, buffer)
    for i = 1, count do
        local t = start + (i - 1) / rate
        local amplitude = ((t > 0.2 and t < 0.6) or (t > 1.1 and t < 1.7)) and 0.5
            or (t >= 0.6 and t < 0.8) and 0.008 or 0
        buffer[i] = amplitude * math.sin(2 * math.pi * take.hz * t)
    end
    return 1
end
function r.ImGui_SetNextWindowSize() end
function r.ImGui_Cond_FirstUseEver() return 0 end
function r.ImGui_Begin() return visible, true end
function r.ImGui_End() end_count = end_count + 1 end
function r.ImGui_CollapsingHeader(_, label) return headers[label] or false end
function r.ImGui_TextWrapped(_, text) texts[#texts + 1] = text end
function r.ImGui_Text(_, text) texts[#texts + 1] = text end
function r.ImGui_TextColored(_, _, text) texts[#texts + 1] = text end
function r.ImGui_Button(_, label)
    local value = buttons[label] or false
    buttons[label] = nil
    return value
end
function r.ImGui_Checkbox(_, label, current)
    if toggles[label] ~= nil then
        local value = toggles[label]
        toggles[label] = nil
        return true, value
    end
    if select_lanes and label:find("##lane", 1, true) and not label:find("##lane2", 1, true)
        and not current then return true, true end
    return false, current
end
function r.ImGui_ProgressBar() end
function r.ImGui_InputDouble(_, label, value)
    if inputs[label] then
        local next_value = inputs[label]
        inputs[label] = nil
        return true, next_value
    end
    return false, value
end
function r.ImGui_Separator() end
function r.ImGui_SameLine() end
function r.ImGui_SetNextItemWidth() end
function r.ImGui_BeginChild() return true end
function r.ImGui_EndChild() end
function r.ImGui_GetCursorScreenPos() return 10, 20 end
function r.ImGui_GetContentRegionAvail() return 800, 400 end
function r.ImGui_GetWindowDrawList() return {} end
function r.ImGui_Dummy() end
function r.ImGui_DrawList_PushClipRect(_, left, top, right, bottom)
    assert(right > left and bottom > top)
end
function r.ImGui_DrawList_PopClipRect() end
function r.ImGui_DrawList_AddText(_, _, _, _, text) texts[#texts + 1] = text end
function r.ImGui_DrawList_AddLine() end
function r.ImGui_DrawList_AddRectFilled() end
function r.ImGui_DrawList_AddRect() end
function r.ImGui_SetCursorScreenPos(_, x, y) cursor_x, cursor_y = x, y end
function r.ImGui_InvisibleButton(_, label, width, height)
    assert(width > 0 and height > 0)
    hits[label] = { x = cursor_x, y = cursor_y, width = width, height = height }
    return r.ImGui_Button(nil, label)
end
function r.ImGui_IsItemHovered() return false end
function r.ImGui_SetTooltip() end
function r.GetSet_ArrangeView2(_, set)
    assert(not set, "review must not change the arrange view")
    arrange_reads = arrange_reads + 1
    return 5.5, 10
end
function r.GetHZoom() return 100 end
function r.GetPlayStateEx() return 0 end
function r.kbd_getTextFromCmd() return "Native comp action" end
function r.GetToggleCommandStateEx() return 1 end
function r.CountTracks() return 1 end
function r.GetTrack() return track end
function r.GetTrackStateChunk() return true, "<TRACK\nLANEREC -1 " .. native_active .. " -1 -1\n>\n" end
function r.GetItemStateChunk(item) return true, "<ITEM\nIGUID " .. item.guid .. "\n>\n" end
function r.ImGui_BeginCombo(_, label, preview)
    previews[label] = preview
    return combos[label] or false
end
function r.ImGui_EndCombo() end
function r.ImGui_Selectable(_, label) return r.ImGui_Button(nil, label) end

local function frame()
    local fn = assert(scheduled, "UI stopped unexpectedly")
    scheduled = nil
    fn()
    assert(#errors == 0, errors[1])
end
local function contains(needle)
    for _, text in ipairs(texts) do if text:find(needle, 1, true) then return true end end
    return false
end

local comp_module, original_dofile
original_dofile = dofile
dofile = function(path)
    local value = original_dofile(path)
    if path:match("[\\/]comp%.lua$") then comp_module = value end
    return value
end
dofile("." .. package.config:sub(1, 1) .. "CompHelper.lua")
dofile = original_dofile
buttons["Analyze selected lanes"] = true
frame()
select_lanes = false
for _ = 1, 200 do
    texts = {}
    frame()
    if contains("Analysis complete") then break end
end
assert(contains("Analysis complete"), "analysis did not complete")
assert(contains("Phrase 1") and contains("coverage"), "review scores were not shown")
assert(hits.phrase1 and hits.phrase1.width >= (5.8 - 5.15) * 325,
    "UI phrase did not include the quiet ending")
assert(hits.phrase1 and hits.phrase2 and hits.cell2_0 and hits.cell2_1, "timeline cells were not rendered")
assert(contains("Missing"), "missing source audio was not labeled")
assert(contains("Not analyzed") and not hits.cell2_2, "excluded lane did not remain visible as an unanalyzed row")
local fit_cell = hits.cell2_1
local phrase_start = 5 + (fit_cell.x - 160) / 325
local phrase_duration = fit_cell.width / 325
assert(hits.cell2_1.y - hits.cell2_0.y == 64, "lane rows do not follow track order")
buttons["Choose##choose1_1"] = true
frame()
texts = {}
frame()
assert(contains("Manual choice:"), "manual choice was not retained")
buttons["phrase2"] = true
texts = {}
frame()
assert(contains("Phrase 2:") and not contains("Phrase 1:"), "header did not focus the phrase editor")
buttons["cell2_1"] = true
texts = {}
frame()
assert(contains("Manual choice: P_LANENAME:1"), "cell click did not choose the lane")
buttons["Use suggestion##auto2"] = true
frame()
texts = {}
frame()
assert(contains("Suggested:") and not contains("Manual choice:"), "manual lock did not clear")
buttons["cell2_1"] = true
frame()
buttons["cell2_0"] = true
frame()
texts = {}
frame()
assert(contains("no audio in the phrase") and contains("Manual choice: P_LANENAME:1"),
    "clicking missing audio changed the choice")
toggles["Follow arrange start and zoom"] = true
texts = {}
frame()
assert(arrange_reads == 1 and contains("Same horizontal pixels/second"), "arrange following was not enabled")
assert(math.abs(hits.cell2_1.x - (160 + (phrase_start - 5.5) * 100)) < 1e-8,
    "rendered cell start does not match arrange start and zoom")
assert(math.abs(hits.cell2_1.width - phrase_duration * 100) < 1e-8,
    "rendered cell width does not preserve arrange pixels per second")
inputs["Lane height (pixels)"] = 80
frame()
assert(hits.cell2_1.y - hits.cell2_0.y == 80, "lane height control did not resize rows")
inputs["Lane height (pixels)"] = 0
frame()
texts = {}
frame()
assert(contains("between 28 and 160"), "invalid lane height was not reported")
assert(previews["Comp destination"] == "Create new comp lane", "comp destination did not default to a new AC lane")
buttons["Create comp from choices"] = true
frame()
assert(#prompts == 1 and prompts[1]:find("Create new comp lane: AC1", 1, true), "new native comp was not previewed")
texts = {}
frame()
assert(contains("Comp creation cancelled") and contains("Phrase 2:"), "cancel discarded review results")
combos["Comp destination"] = true
buttons["Update current comp lane"] = true
frame()
combos["Comp destination"] = false
buttons["Create comp from choices"] = true
frame()
assert(#prompts == 2 and prompts[2]:find("Update current comp lane: P_LANENAME:2", 1, true)
    and prompts[2]:find("INSIDE THE ENTIRE ANALYZED RANGE", 1, true), "existing comp replacement was not previewed")
assert(state == 1 and #items == 2, "canceling creation mutated the project")
comp_module.apply = function(_, _, plan)
    assert(plan.destination == nil)
    assert(plan.segments[1].finish >= 5.8, "comp preflight chopped the analyzed quiet ending")
    for _, item in ipairs(items) do item.lane = item.lane + 1 end
    for _, lane in ipairs(plan.inventory.lanes) do lane.id = lane.id + 1 end
    lane_names = { [0] = "AC1", [1] = lane_names[0], [2] = lane_names[1], [3] = lane_names[2] }
    lane_count, native_active, state = 4, 0, state + 1
    plan.inventory.state = state
    return { lane = 0, name = "AC1", segments = 2, lane_map = { [0] = 1, [1] = 2, [2] = 3 } }
end
combos["Comp destination"] = true
buttons["Create new comp lane"] = true
frame()
combos["Comp destination"], confirm_creation = false, true
buttons["Create comp from choices"] = true
frame()
texts = {}
headers["Target and tuning"] = true
inputs["A4 tuning (Hz)"] = 442
buttons["phrase1"] = true
frame()
assert(contains("native source selections") and contains("Manual choice: P_LANENAME:1"),
    "native insertion lost the manual lane choice")
assert(contains("cents | signed") and hits.cell1_2, "native lane insertion did not remap analysis before recalculation")
local original_width = hits.phrase1.width
headers["Detection settings and adding phrases"] = true
inputs["Tail padding (seconds)"] = 0
frame()
assert(hits.phrase1.width == original_width and contains("Manual choice: P_LANENAME:1"),
    "changing detection settings must not replace boundaries or choices")
buttons["Replace all boundaries"] = true
frame()
assert(hits.phrase1.width == original_width, "replacement must require confirmation")
buttons["Confirm replacement of edits"] = true
frame()
texts = {}
frame()
assert(hits.phrase1.width < original_width and contains("manual choices replaced"),
    "confirmed tail padding change was not applied")
inputs["Tail padding (seconds)"] = -1
frame()
texts = {}
frame()
assert(contains("Tail padding must be between zero and ten seconds"), "invalid tail padding was not reported")
state = state + 1
texts = {}
local previous_reads = arrange_reads
frame()
assert(contains("results may be stale"), "stale source changes were not reported")
assert(arrange_reads == previous_reads and contains("Arrange following paused"), "stale view followed the project")
local previous_ends = end_count
visible = false
frame()
assert(end_count == previous_ends + 1, "collapsed window did not call ImGui_End")
assert(exit_handler)
exit_handler()
print("UI: timeline, new/current native comp choices, confirmation, lane remapping and stale state passed")
