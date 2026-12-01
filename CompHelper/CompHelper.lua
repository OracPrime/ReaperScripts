-- @description CompHelper - review pitch across fixed vocal lanes
-- @author OracPrime
-- @version 0.1.0

local r = reaper
if not r.ImGui_CreateContext or not r.ImGui_GetVersion then
    r.MB("CompHelper requires ReaImGui 0.10 or later. Install it via ReaPack.", "CompHelper", 0)
    return
end
local _, _, imgui_version = r.ImGui_GetVersion()
local major, minor = imgui_version:match("^(%d+)%.(%d+)")
if not major or (tonumber(major) == 0 and tonumber(minor) < 10) then
    r.MB("CompHelper requires ReaImGui 0.10 or later; installed version: " .. imgui_version, "CompHelper", 0)
    return
end
local directory = debug.getinfo(1, "S").source:match("^@(.+[\\/])")
if not directory then
    r.MB("Could not locate the CompHelper modules.", "CompHelper", 0)
    return
end
local ok, modules = pcall(function()
    return {
        host = dofile(directory .. "host.lua"),
        pitch = dofile(directory .. "pitch.lua"),
        processor = dofile(directory .. "processor.lua"),
        analysis = dofile(directory .. "analysis.lua"),
        review = dofile(directory .. "review.lua"),
        timeline = dofile(directory .. "timeline.lua"),
        comp = dofile(directory .. "comp.lua")
    }
end)
if not ok then
    r.MB("Could not load CompHelper modules: " .. tostring(modules), "CompHelper", 0)
    return
end

local host, analysis, review = modules.host, modules.analysis, modules.review
local ctx = r.ImGui_CreateContext("CompHelper")
local track, project, lanes, selected = nil, nil, {}, {}
local inventory, job, result, phrases = nil, nil, nil, {}
local mode, reference, tuning = "consensus", nil, 440
local threshold, gap, tail_padding = 0.015, 0.3, 0.2
local add_start, add_finish = 0, 1
local confirm_replace = false
local active_phrase
local follow_arrange, lane_height = false, 64
local destination
local destination_cache
local message = "Select a fixed-lane track and load it."

local function close_job()
    if job then job:close(); job = nil end
end
r.atexit(close_job)

local function clear_results()
    close_job()
    inventory, result, phrases = nil, nil, {}
    confirm_replace = false
    active_phrase = nil
    destination_cache = nil
end

local function load_track()
    clear_results()
    destination = nil
    local err
    track, err = host.selected_track(r)
    if not track then
        lanes, selected = {}, {}
        message = err
        return
    end
    project = r.EnumProjects(-1, "")
    lanes, selected = host.lanes(r, track), {}
    reference = nil
    message = "Select source lanes explicitly, then start analysis."
end

local function recalculate()
    if not result or not inventory then return end
    local ids = {}
    for _, lane in ipairs(inventory.lanes) do ids[#ids + 1] = lane.id end
    for _, phrase in ipairs(phrases) do
        phrase.scores, phrase.suggestion = analysis.rank(
            result.frames, phrase, ids, mode, reference, tuning)
    end
end

local function start_analysis()
    clear_results()
    local current, err = host.selected_track(r)
    if current ~= track or r.EnumProjects(-1, "") ~= project then
        message = err or "The selected track or project changed. Load the track again."
        return
    end
    inventory, err = host.inventory(r, project, track, selected)
    if not inventory then message = err; return end
    add_start, add_finish = inventory.start, math.min(inventory.finish, inventory.start + 1)
    job = modules.processor.start(r, host, modules.pitch, inventory)
    message = "Analyzing pre-FX source audio..."
end

local function propose_phrases()
    return analysis.phrases(result.bins, { threshold = threshold, max_gap = gap, tail_padding = tail_padding })
end

local function update_job()
    if not job then return end
    job:step()
    if job.done then
        if job.error then
            message = job.error
            inventory = nil
        else
            result = job.result
            phrases = propose_phrases()
            recalculate()
            message = #phrases == 0 and "No activity detected. Adjust the threshold and replace boundaries."
                or "Analysis complete. Review every phrase and listen in REAPER."
        end
        job = nil
    end
end

local function lane_name(id)
    for _, lane in ipairs(lanes) do if lane.id == id then return lane.name end end
    return "None"
end

local function draw_target()
    if r.ImGui_BeginCombo(ctx, "Target", mode == "consensus" and "Lane consensus" or "Reference lane") then
        if r.ImGui_Selectable(ctx, "Lane consensus", mode == "consensus") then
            mode = "consensus"; recalculate()
        end
        if r.ImGui_Selectable(ctx, "Reference lane", mode == "reference") then
            mode = "reference"; recalculate()
        end
        r.ImGui_EndCombo(ctx)
    end
    if mode == "reference" and r.ImGui_BeginCombo(ctx, "Reference", lane_name(reference)) then
        for _, lane in ipairs(inventory.lanes) do
            if r.ImGui_Selectable(ctx, lane.name .. "##ref" .. lane.id, reference == lane.id) then
                reference = lane.id
                recalculate()
            end
        end
        r.ImGui_EndCombo(ctx)
    end
    local changed, value = r.ImGui_InputDouble(ctx, "A4 tuning (Hz)", tuning, 0, 0, "%.2f")
    if changed then
        if value >= 300 and value <= 600 then
            tuning = value
            recalculate()
        else
            message = "Tuning must be between 300 and 600 Hz."
        end
    end
end

local function draw_boundaries()
    local changed, value = r.ImGui_InputDouble(ctx, "Activity threshold (RMS)", threshold, 0, 0, "%.4f")
    if changed then
        if value > 0 and value <= 1 then threshold = value
        else message = "Activity threshold must be greater than zero and at most one." end
    end
    changed, value = r.ImGui_InputDouble(ctx, "Maximum gap (seconds)", gap, 0, 0, "%.2f")
    if changed then
        if value >= 0 and value <= 10 then gap = value
        else message = "Maximum gap must be between zero and ten seconds." end
    end
    changed, value = r.ImGui_InputDouble(ctx, "Tail padding (seconds)", tail_padding, 0, 0, "%.2f")
    if changed then
        if value >= 0 and value <= 10 then tail_padding = value
        else message = "Tail padding must be between zero and ten seconds." end
    end
    r.ImGui_TextWrapped(ctx, "Quiet tails are followed at one tenth of the activity threshold across the selected lanes. "
        .. "Noise can lengthen or merge phrases; review boundaries. Changes apply when replacing boundaries.")
    if r.ImGui_Button(ctx, "Replace all boundaries") then confirm_replace = true end
    if confirm_replace then
        r.ImGui_SameLine(ctx)
        if r.ImGui_Button(ctx, "Confirm replacement of edits") then
            phrases = propose_phrases()
            confirm_replace = false
            recalculate()
            message = "Phrase boundaries and manual choices replaced."
        end
        r.ImGui_SameLine(ctx)
        if r.ImGui_Button(ctx, "Keep edits") then confirm_replace = false end
    end
    r.ImGui_Text(ctx, "Add a phrase in an unused part of the analysis range:")
    changed, value = r.ImGui_InputDouble(ctx, "New start", add_start, 0, 0, "%.3f")
    if changed then add_start = value end
    changed, value = r.ImGui_InputDouble(ctx, "New end", add_finish, 0, 0, "%.3f")
    if changed then add_finish = value end
    if r.ImGui_Button(ctx, "Add phrase") then
        local added, err = review.add(phrases, add_start, add_finish, inventory.start, inventory.finish)
        if added then recalculate(); message = "Phrase added." else message = err end
    end
end

local function score_text(score)
    if not score or not score.eligible then
        if score and score.target_count > 0 then
            return string.format("Unknown (%d/%d voiced; needs 3 frames and 70%% coverage)",
                score.count, score.target_count), 0xBBBBBBFF
        end
        return "Unknown (no target)", 0xBBBBBBFF
    end
    local color = score.median <= 15 and 0x69DA86FF or (score.median <= 30 and 0xF5C45BFF or 0xFF8383FF)
    return string.format("%.1f cents | signed %+.1f | p90 %.1f | %d%% coverage | target %d/%d | periodicity %.2f",
        score.median, score.signed_median, score.p90, math.floor(score.coverage * 100 + 0.5),
        score.target_count, score.frame_count, score.confidence), color
end

local function choose(phrase, lane_id)
    for _, lane in ipairs(inventory.lanes) do
        if lane.id == lane_id then
            local coverage = modules.timeline.coverage(lane, phrase)
            if coverage == 0 then
                message = "This lane has no audio in the phrase. Choose another lane."
                return
            end
            phrase.manual, phrase.locked = lane_id, true
            message = coverage < 1 - 1e-8
                and "Manual choice saved, but this lane has gaps in the phrase. Review in REAPER."
                or "Manual choice saved. Listen in REAPER before building the comp."
            return
        end
    end
end

local function draw_timeline(current)
    local changed, value = r.ImGui_Checkbox(ctx, "Follow arrange start and zoom", follow_arrange)
    if changed then follow_arrange = value end
    r.ImGui_SameLine(ctx)
    r.ImGui_SetNextItemWidth(ctx, 100)
    changed, value = r.ImGui_InputDouble(ctx, "Lane height (pixels)", lane_height, 0, 0, "%.0f")
    if changed then
        if value >= 28 and value <= 160 then lane_height = value
        else message = "Lane height must be between 28 and 160 pixels." end
    end
    local arrange_start, zoom
    if follow_arrange and current then
        arrange_start = r.GetSet_ArrangeView2(project, false, 0, 0)
        zoom = r.GetHZoom()
    end
    r.ImGui_TextWrapped(ctx, "Rows follow REAPER lane order. Click a phrase header to edit, or a cell to choose. "
        .. "White outline = chosen; Auto / Manual labels identify the choice. Lower strips show source audio and RMS activity.")
    if follow_arrange then
        r.ImGui_TextWrapped(ctx, current
            and "Same horizontal pixels/second and start as arrange; align the timeline's left edge manually. Height is adjustable, not linked."
            or "Arrange following paused: project changed. Showing the analysis range.")
    end
    local phrase, lane = modules.timeline.draw(r, ctx, inventory, lanes, phrases, result.bins, {
        active = active_phrase, lane_height = lane_height, arrange_start = arrange_start, zoom = zoom,
        describe = score_text
    })
    if phrase then
        active_phrase = phrase
        if lane ~= nil then choose(phrase, lane) end
    end
end

local function draw_phrases()
    if #phrases == 0 then
        r.ImGui_TextWrapped(ctx, "No phrases yet. Adjust activity settings or add one manually.")
        return
    end
    local index = 1
    for candidate, phrase in ipairs(phrases) do
        if phrase == active_phrase then index = candidate; break end
    end
    active_phrase = phrases[index]
    local phrase = active_phrase
    r.ImGui_Separator(ctx)
    r.ImGui_Text(ctx, string.format("Phrase %d: %.3f - %.3f seconds", index, phrase.start, phrase.finish))
    local changed, value = r.ImGui_InputDouble(ctx, "Start##start" .. index, phrase.start, 0, 0, "%.3f")
    if changed then
        local valid, err = review.set(phrases, index, value, phrase.finish, inventory.start, inventory.finish)
        if valid then phrase.manual, phrase.locked = nil, nil; recalculate(); message = "Phrase changed; choice cleared."
        else message = err end
    end
    changed, value = r.ImGui_InputDouble(ctx, "End##end" .. index, phrase.finish, 0, 0, "%.3f")
    if changed then
        local valid, err = review.set(phrases, index, phrase.start, value, inventory.start, inventory.finish)
        if valid then phrase.manual, phrase.locked = nil, nil; recalculate(); message = "Phrase changed; choice cleared."
        else message = err end
    end
    if r.ImGui_Button(ctx, "Split in half##split" .. index) then
        review.split(phrases, index, (phrase.start + phrase.finish) / 2)
        recalculate(); message = "Phrase split; adjust the boundary as needed."; return
    end
    r.ImGui_SameLine(ctx)
    if r.ImGui_Button(ctx, "Merge next##merge" .. index) then
        local merged, err = review.merge_next(phrases, index)
        if merged then recalculate(); message = "Phrases merged." else message = err end
        return
    end
    r.ImGui_SameLine(ctx)
    if r.ImGui_Button(ctx, "Remove##remove" .. index) then
        table.remove(phrases, index); recalculate(); message = "Phrase removed."; return
    end
    local choice = phrase.locked and phrase.manual or phrase.suggestion
    local choice_label = choice and lane_name(choice) or "Unresolved"
    r.ImGui_Text(ctx, (phrase.locked and "Manual choice: " or "Suggested: ") .. choice_label)
    if phrase.locked and r.ImGui_Button(ctx, "Use suggestion##auto" .. index) then
        phrase.locked, phrase.manual = nil, nil
    end
    for _, lane in ipairs(inventory.lanes) do
        local text, color = score_text(phrase.scores[lane.id])
        local coverage = modules.timeline.coverage(lane, phrase)
        if coverage > 0 then
            if r.ImGui_Button(ctx, "Choose##choose" .. index .. "_" .. lane.id) then
                choose(phrase, lane.id)
            end
            r.ImGui_SameLine(ctx)
        end
        local availability = coverage == 0 and "Missing audio. "
            or (coverage < 1 - 1e-8 and string.format("Partial audio (%.0f%%). ", coverage * 100) or "")
        r.ImGui_TextColored(ctx, color, lane.name .. ": " .. availability .. text)
    end
end

local function draw_comp()
    if not destination_cache or destination_cache.inventory ~= inventory or destination_cache.state ~= inventory.state then
        local new_name, current, err = modules.comp.destinations(r, host, inventory)
        destination_cache = { inventory = inventory, state = inventory.state, name = new_name, current = current, err = err }
    end
    local new_name, current, err = destination_cache.name, destination_cache.current, destination_cache.err
    r.ImGui_Separator(ctx)
    if not new_name then r.ImGui_TextWrapped(ctx, err); return end
    local preview = destination == "current" and "Update current comp lane" or "Create new comp lane"
    if r.ImGui_BeginCombo(ctx, "Comp destination", preview) then
        if r.ImGui_Selectable(ctx, "Create new comp lane", destination == nil) then destination = nil end
        if r.ImGui_Selectable(ctx, "Update current comp lane", destination == "current") then destination = "current" end
        r.ImGui_EndCombo(ctx)
    end
    r.ImGui_Text(ctx, destination == "current" and ("Current native comp: " .. (current and current.name or "None active in REAPER"))
        or ("New native comp: " .. new_name))
    r.ImGui_TextWrapped(ctx, "Creates editable native comp selections. Updates replace only the analyzed range, including gaps. "
        .. "Activate the desired current comp in REAPER before analysis; do not include it as a source. Stop playback first.")
    if r.ImGui_Button(ctx, "Create comp from choices") then
        local plan
        plan, err = modules.comp.prepare(r, host, inventory, phrases, destination)
        if not plan then message = err; return end
        if r.MB(modules.comp.summary(plan), "Create comp from choices", 4) ~= 6 then
            message = "Comp creation cancelled. The project was not changed."
            return
        end
        local created
        created, err = modules.comp.apply(r, host, plan)
        if not created then message = err; return end
        local map = created.lane_map
        local function remap(values)
            local remapped = {}
            for id, value in pairs(values) do remapped[map[id]] = value end
            return remapped
        end
        selected = remap(selected)
        if reference ~= nil then reference = map[reference] end
        for _, frame in ipairs(result.frames) do frame.pitches = remap(frame.pitches) end
        for _, bin in ipairs(result.bins) do bin.levels = remap(bin.levels) end
        for _, phrase in ipairs(phrases) do
            phrase.scores = remap(phrase.scores)
            if phrase.suggestion ~= nil then phrase.suggestion = map[phrase.suggestion] end
            if phrase.manual ~= nil then phrase.manual = map[phrase.manual] end
        end
        lanes = host.lanes(r, track)
        message = string.format("Created %s with %d native source selections. Edit the comp areas directly in REAPER. "
            .. "Only this lane plays; one undo restores the operation.", created.name, created.segments)
    end
end

local loop
local function draw()
    update_job()
    r.ImGui_SetNextWindowSize(ctx, 900, 700, r.ImGui_Cond_FirstUseEver())
    local visible, open = r.ImGui_Begin(ctx, "CompHelper", true)
    if visible then
        r.ImGui_TextWrapped(ctx, "Experimental. Source items are never split, colored or changed. "
            .. "Comp output requires confirmation; review choices live only in this window.")
        if r.ImGui_CollapsingHeader(ctx, "Limitations and safety") then
            r.ImGui_TextWrapped(ctx, "Pitch is pre-FX and is not a judgment of tone, timing or expression. "
                .. "Consensus and reference lanes may both be wrong; listen before choosing.")
            r.ImGui_TextWrapped(ctx, "Item/take gain is not included; fades may not be reflected.")
            r.ImGui_TextWrapped(ctx, "Audition with REAPER's own lane/playback controls. "
                .. "Output uses native source-linked comp areas, editable in REAPER. Automatic audition is not available.")
        end
        if not result or r.ImGui_CollapsingHeader(ctx, "Source lanes and analysis") then
            if r.ImGui_Button(ctx, "Load selected track") then load_track() end
            for _, lane in ipairs(lanes) do
                local changed, enabled = r.ImGui_Checkbox(ctx, lane.name .. "##lane" .. lane.id, selected[lane.id] or false)
                if changed then
                    selected[lane.id] = enabled
                    clear_results()
                    message = "Source selection changed. Start analysis again."
                end
            end
            if #lanes > 0 and not job and r.ImGui_Button(ctx, "Analyze selected lanes") then start_analysis() end
            if job then
                r.ImGui_ProgressBar(ctx, job.progress)
                if r.ImGui_Button(ctx, "Cancel analysis") then
                    close_job(); inventory = nil; message = "Analysis cancelled."
                end
            end
        end
        r.ImGui_TextWrapped(ctx, message)
        if result and inventory then
            local current = host.is_current(r, inventory)
            if not current then
                r.ImGui_TextColored(ctx, 0xFF8888FF,
                    "Project changed: results may be stale. Reload and analyze again before relying on them.")
            end
            draw_timeline(current)
            if r.ImGui_CollapsingHeader(ctx, "Target and tuning") then draw_target() end
            if r.ImGui_CollapsingHeader(ctx, "Detection settings and adding phrases") then draw_boundaries() end
            draw_phrases()
            if current then
                draw_comp()
            else
                r.ImGui_TextWrapped(ctx, "Comp creation is unavailable until you reload and analyze the changed project.")
            end
        end
    end
    r.ImGui_End(ctx)
    if open then r.defer(loop) end
end

loop = function()
    local succeeded, err = xpcall(draw, debug.traceback)
    if not succeeded then
        close_job()
        r.MB("CompHelper stopped: " .. tostring(err), "CompHelper", 0)
    end
end

load_track()
r.defer(loop)
