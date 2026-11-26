-- @description Chord Grid Viewer & Analyzer (Scrollable & Auto-Wrap Lead Sheet)
-- @version 2.6

local ctx = reaper.ImGui_CreateContext('Chord Lead Sheet')

-- Initial estimate of a bar's on-screen width; replaced by the measured width after the first frame
local measured_bar_width = 200

local HIGHLIGHT_COLOR = 0xC08020FF -- 0xRRGGBBAA
local last_scrolled_bar = nil

local sharp_note_names = {"C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"}
local flat_note_names = {"C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"}

local major_key_spellings = {
    [0] = sharp_note_names, -- C
    [1] = flat_note_names,  -- Db
    [2] = sharp_note_names, -- D
    [3] = flat_note_names,  -- Eb
    [4] = sharp_note_names, -- E
    [5] = flat_note_names,  -- F
    [6] = flat_note_names,  -- Gb (preferred over enharmonic F# when inferred)
    [7] = sharp_note_names, -- G
    [8] = flat_note_names,  -- Ab
    [9] = sharp_note_names, -- A
    [10] = flat_note_names, -- Bb
    [11] = sharp_note_names, -- B
}

local minor_key_spellings = {
    [0] = flat_note_names,  -- C
    [1] = sharp_note_names, -- C#
    [2] = flat_note_names,  -- D
    [3] = flat_note_names,  -- Eb (preferred over enharmonic D# when inferred)
    [4] = sharp_note_names, -- E
    [5] = flat_note_names,  -- F
    [6] = sharp_note_names, -- F#
    [7] = flat_note_names,  -- G
    [8] = sharp_note_names, -- G#
    [9] = sharp_note_names, -- A
    [10] = flat_note_names, -- Bb
    [11] = sharp_note_names, -- B
}

local major_key_profile = {6.35, 2.23, 3.48, 2.33, 4.38, 4.09, 2.52, 5.19, 2.39, 3.66, 2.29, 2.88}
local minor_key_profile = {6.33, 2.68, 3.52, 5.38, 2.60, 3.53, 2.54, 4.75, 3.98, 2.69, 3.34, 3.17}

local chord_patterns = {
    ["0,7"]        = "5",     -- Power chord
    ["0,4,7"]      = "",      -- Major
    ["0,3,7"]      = "m",     -- Minor
    ["0,5,7"]      = "sus4",
    ["0,2,7"]      = "sus2",
    ["0,3,6"]      = "dim",
    ["0,4,8"]      = "aug",
    ["0,4,7,10"]   = "7",
    ["0,4,7,11"]   = "maj7",
    ["0,3,7,10"]   = "m7",
    ["0,3,7,11"]   = "mMaj7",
    ["0,3,6,10"]   = "m7b5",
    ["0,3,6,9"]    = "dim7",
    ["0,5,7,10"]   = "7sus4",
    ["0,4,7,9"]    = "6",
    ["0,3,7,9"]    = "m6",
    ["0,2,4,7"]    = "add9",
    ["0,2,3,7"]    = "m(add9)",
    ["0,2,4,7,10"] = "9",
    ["0,2,4,7,11"] = "maj9",
    ["0,2,3,7,10"] = "m9",
    ["0,2,4,7,9"]  = "6/9",
    -- Common voicings with the 5th omitted
    ["0,4,10"]     = "7",
    ["0,4,11"]     = "maj7",
    ["0,3,10"]     = "m7",
}

local function intervals_key(pcs, root)
    local intervals = {}
    for _, pc in ipairs(pcs) do
        table.insert(intervals, (pc - root) % 12)
    end
    table.sort(intervals)
    return table.concat(intervals, ",")
end

local function identify_chord(pitches, note_names)
    if not pitches or #pitches == 0 then return nil end

    local pc_set = {}
    local bass_pitch = math.huge
    for _, p in ipairs(pitches) do
        pc_set[p % 12] = true
        if p < bass_pitch then bass_pitch = p end
    end

    local bass = bass_pitch % 12

    local unique_pcs = {}
    for pc, _ in pairs(pc_set) do
        table.insert(unique_pcs, pc)
    end
    table.sort(unique_pcs)

    if #unique_pcs == 1 then return note_names[bass + 1] end

    -- Prefer the bass note as root (e.g. D F# A B with D in the bass is D6, not Bm7)
    local suffix = chord_patterns[intervals_key(unique_pcs, bass)]
    if suffix then return note_names[bass + 1] .. suffix end

    -- Otherwise try each other note as root and show an inversion as a slash chord
    for _, root in ipairs(unique_pcs) do
        if root ~= bass then
            suffix = chord_patterns[intervals_key(unique_pcs, root)]
            if suffix then
                return note_names[root + 1] .. suffix .. "/" .. note_names[bass + 1]
            end
        end
    end

    return note_names[bass + 1] .. "(" .. #unique_pcs .. "n)"
end

local function infer_note_names(grid, max_bar)
    local pitch_class_counts = {}
    local total_notes = 0
    for pc = 0, 11 do
        pitch_class_counts[pc] = 0
    end

    for bar = 1, max_bar do
        local bar_data = grid[bar]
        if bar_data then
            for beat = 1, 4 do
                for _, pitch in ipairs(bar_data[beat] or {}) do
                    pitch_class_counts[pitch % 12] = pitch_class_counts[pitch % 12] + 1
                    total_notes = total_notes + 1
                end
            end
        end
    end

    if total_notes == 0 then return sharp_note_names end

    local mean_count = total_notes / 12
    local best_score = -math.huge
    local best_tonic = 0
    local best_mode = "major"
    local mode_profiles = {
        {"major", major_key_profile},
        {"minor", minor_key_profile},
    }

    for tonic = 0, 11 do
        for _, mode_profile in ipairs(mode_profiles) do
            local mode = mode_profile[1]
            local profile = mode_profile[2]
            local profile_total = 0
            for _, value in ipairs(profile) do
                profile_total = profile_total + value
            end
            local mean_profile = profile_total / 12
            local numerator = 0
            local count_variance = 0
            local profile_variance = 0
            for interval = 0, 11 do
                local count_delta = pitch_class_counts[(tonic + interval) % 12] - mean_count
                local profile_delta = profile[interval + 1] - mean_profile
                numerator = numerator + count_delta * profile_delta
                count_variance = count_variance + count_delta * count_delta
                profile_variance = profile_variance + profile_delta * profile_delta
            end
            local score = numerator / math.sqrt(count_variance * profile_variance)
            if score > best_score then
                best_score = score
                best_tonic = tonic
                best_mode = mode
            end
        end
    end

    if best_mode == "major" then
        return major_key_spellings[best_tonic]
    end
    return minor_key_spellings[best_tonic]
end

local function get_active_midi_data()
    local take = reaper.MIDIEditor_GetTake(reaper.MIDIEditor_GetActive())
    if not take then return nil, 0 end

    local _, notecnt = reaper.MIDI_CountEvts(take)
    local grid = {}
    local last_bar = 0
    local eps = 1e-6

    for i = 0, notecnt - 1 do
        local _, _, muted, startppq, endppq, _, pitch = reaper.MIDI_GetNote(take, i)
        if not muted then
            local start_qn = reaper.MIDI_GetProjQNFromPPQPos(take, startppq)
            local end_qn = reaper.MIDI_GetProjQNFromPPQPos(take, endppq)

            -- A note belongs to every beat it sounds during (not just the beat it starts in)
            local first_beat = math.floor(start_qn + eps)
            local last_beat = math.max(first_beat, math.ceil(end_qn - eps) - 1)
            for qn_beat = first_beat, last_beat do
                local bar = math.floor(qn_beat / 4) + 1
                local beat = qn_beat % 4 + 1
                if bar >= 1 then
                    grid[bar] = grid[bar] or { {}, {}, {}, {} }
                    table.insert(grid[bar][beat], pitch)
                    if bar > last_bar then last_bar = bar end
                end
            end
        end
    end

    return grid, last_bar, take
end

-- Returns bar, beat (1-based, same grid as get_active_midi_data) if the transport is
-- playing and the play cursor is within the given take's item; otherwise nil.
local function get_playing_beat(take)
    if reaper.GetPlayState() & 1 ~= 1 then return nil end

    local item = reaper.GetMediaItemTake_Item(take)
    local item_start = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    local item_end = item_start + reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
    local play_pos = reaper.GetPlayPosition()
    if play_pos < item_start or play_pos >= item_end then return nil end

    local qn_beat = math.floor(reaper.TimeMap2_timeToQN(0, play_pos))
    return math.floor(qn_beat / 4) + 1, qn_beat % 4 + 1
end

local function loop()
    reaper.ImGui_SetNextWindowSize(ctx, 720, 450, reaper.ImGui_Cond_FirstUseEver())
    reaper.ImGui_SetNextWindowBgAlpha(ctx, 1.0)

    local visible, open = reaper.ImGui_Begin(ctx, 'Chord Lead Sheet', true)
    if visible then
        local grid, max_bar, take = get_active_midi_data()
        if grid then
            local play_bar, play_beat = get_playing_beat(take)
            if not play_bar then last_scrolled_bar = nil end
            local note_names = infer_note_names(grid, max_bar)

            if max_bar == 0 then
                reaper.ImGui_Text(ctx, "No notes in this item.")
            else
                -- Removed the errant boolean argument; ImGui_BeginChild expects flags as arg #5
                if reaper.ImGui_BeginChild(ctx, "scroll_region", 0, 0, reaper.ImGui_WindowFlags_None()) then
                    local avail_w = reaper.ImGui_GetContentRegionAvail(ctx)
                    local spacing_x = reaper.ImGui_GetStyleVar(ctx, reaper.ImGui_StyleVar_ItemSpacing())
                    local bars_per_row = math.max(1, math.floor((avail_w + spacing_x) / (measured_bar_width + spacing_x)))

                    for bar = 1, max_bar do
                        local bar_data = grid[bar] or {}
                        
                        local c1 = identify_chord(bar_data[1], note_names) or "-"
                        local c2 = identify_chord(bar_data[2], note_names) or "-"
                        local c3 = identify_chord(bar_data[3], note_names) or "-"
                        local c4 = identify_chord(bar_data[4], note_names) or "-"

                        reaper.ImGui_PushID(ctx, bar)
                        
                        if (bar - 1) % bars_per_row ~= 0 then
                            reaper.ImGui_SameLine(ctx)
                        end

                        reaper.ImGui_BeginGroup(ctx)
                        reaper.ImGui_Text(ctx, tostring(bar))
                        local table_flags = reaper.ImGui_TableFlags_Borders() + reaper.ImGui_TableFlags_RowBg()
                            + reaper.ImGui_TableFlags_SizingFixedFit() + reaper.ImGui_TableFlags_NoHostExtendX()
                        if reaper.ImGui_BeginTable(ctx, "bar_tbl_" .. bar, 4, table_flags) then
                            reaper.ImGui_TableSetupColumn(ctx, "1", reaper.ImGui_TableColumnFlags_WidthFixed(), 44)
                            reaper.ImGui_TableSetupColumn(ctx, "2", reaper.ImGui_TableColumnFlags_WidthFixed(), 44)
                            reaper.ImGui_TableSetupColumn(ctx, "3", reaper.ImGui_TableColumnFlags_WidthFixed(), 44)
                            reaper.ImGui_TableSetupColumn(ctx, "4", reaper.ImGui_TableColumnFlags_WidthFixed(), 44)
                            
                            reaper.ImGui_TableNextRow(ctx)
                            local chords = { c1, c2, c3, c4 }
                            for col = 0, 3 do
                                reaper.ImGui_TableSetColumnIndex(ctx, col)
                                if bar == play_bar and col + 1 == play_beat then
                                    reaper.ImGui_TableSetBgColor(ctx, reaper.ImGui_TableBgTarget_CellBg(), HIGHLIGHT_COLOR, col)
                                end
                                reaper.ImGui_Text(ctx, chords[col + 1])
                            end
                            
                            reaper.ImGui_EndTable(ctx)
                        end
                        reaper.ImGui_EndGroup(ctx)
                        if bar == play_bar and bar ~= last_scrolled_bar then
                            -- Keep the playing bar visible, without fighting manual scrolling every frame
                            reaper.ImGui_SetScrollHereY(ctx, 0.5)
                            last_scrolled_bar = bar
                        end
                        if bar == 1 then
                            -- Actual rendered width (includes cell padding/borders); used for next frame's layout
                            measured_bar_width = math.max(1, (reaper.ImGui_GetItemRectSize(ctx)))
                        end
                        reaper.ImGui_PopID(ctx)
                    end

                    reaper.ImGui_EndChild(ctx)
                end
            end
        else
            reaper.ImGui_Text(ctx, "Open a MIDI Editor item to analyze chords.")
        end
        reaper.ImGui_End(ctx)
    end
    if open then
        reaper.defer(loop)
    end
end

reaper.defer(loop)
