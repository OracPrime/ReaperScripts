-- Run only in a new, empty disposable project and isolated REAPER resource path.
local r = reaper
local script_path = debug.getinfo(1, "S").source:match("^@(.+[\\/])")
local separator = package.config:sub(1, 1)
local root = script_path .. ".." .. separator
local host, pitch = dofile(root .. "host.lua"), dofile(root .. "pitch.lua")
local processor, analysis = dofile(root .. "processor.lua"), dofile(root .. "analysis.lua")
local fixture, fixture_track

local function finish(message)
    if fixture_track then r.DeleteTrack(fixture_track); fixture_track = nil end
    if fixture then
        local removed, err = os.remove(fixture)
        if not removed then message = message .. "\nFixture cleanup failed: " .. tostring(err) end
    end
    _G.COMPH_TEST_RESULT = message
    r.ShowConsoleMsg(message .. "\n")
end

local function setup()
    assert(r.CountTracks(0) == 0, "Integration test requires an empty disposable project.")
    fixture = r.GetResourcePath() .. separator .. "comphelper-test-" .. r.genGuid(""):gsub("[{}%-]", "") .. ".wav"
    local file = assert(io.open(fixture, "wb"))
    local rate, count = 8000, 16000
    file:write("RIFF", string.pack("<I4", 36 + count * 2), "WAVEfmt ",
        string.pack("<I4I2I2I4I4I2I2", 16, 1, 1, rate, rate * 2, 2, 16),
        "data", string.pack("<I4", count * 2))
    for i = 0, count - 1 do
        local amplitude = (i >= 2400 and i < 12800) and 0.45 or 0
        file:write(string.pack("<i2", math.floor(amplitude * 32767 * math.sin(2 * math.pi * 440 * i / rate))))
    end
    file:close()
    r.InsertTrackAtIndex(0, false)
    local track = r.GetTrack(0, 0)
    fixture_track = track
    assert(r.SetMediaTrackInfo_Value(track, "I_FREEMODE", 2))
    r.SetOnlyTrackSelected(track)
    for lane = 0, 1 do
        local item = assert(r.AddMediaItemToTrack(track))
        local take = assert(r.AddTakeToMediaItem(item))
        local source = assert(r.PCM_Source_CreateFromFile(fixture))
        assert(r.SetMediaItemTake_Source(take, source))
        assert(r.SetMediaItemInfo_Value(item, "D_POSITION", 5))
        assert(r.SetMediaItemInfo_Value(item, "D_LENGTH", lane == 0 and 2 or 1.8))
        assert(r.SetMediaItemInfo_Value(item, "I_FIXEDLANE", lane))
    end
    r.UpdateArrange()
    assert(host.selected_track(r) == track)
    local project = r.EnumProjects(-1, "")
    local inventory, err = host.inventory(r, project, track, { [0] = true, [1] = true })
    assert(inventory, err)
    assert(#inventory.lanes == 2 and inventory.start == 5 and inventory.finish == 7)
    local job = processor.start(r, host, pitch, inventory)
    local maximum = 0
    local function step()
        local ok, problem = xpcall(function()
            local before = r.time_precise()
            job:step()
            maximum = math.max(maximum, r.time_precise() - before)
            if not job.done then r.defer(step); return end
            assert(not job.error, job.error)
            local phrases = analysis.phrases(job.result.bins)
            assert(#phrases == 1, "Expected one phrase.")
            assert(math.abs(phrases[1].start - 5.3) <= 0.1, "Incorrect activity onset.")
            assert(math.abs(phrases[1].finish - 6.6) <= 0.1, "Incorrect activity ending.")
            local scores, winner = analysis.rank(job.result.frames, phrases[1], { 0, 1 }, "reference", 0, 440)
            assert(winner ~= nil and scores[0].median < 5 and scores[1].median < 5, "Incorrect pitch scores.")
            assert(maximum < 0.25, "An analysis slice exceeded 250 ms.")
            finish(string.format("PASS: REAPER %s; 2 lanes; item-relative audio; phrases and pitch; max slice %.4f s",
                r.GetAppVersion(), maximum))
        end, debug.traceback)
        if not ok then job:close(); finish("FAIL: " .. problem) end
    end
    r.defer(step)
end

local ok, problem = xpcall(setup, debug.traceback)
if not ok then finish("FAIL: " .. problem) end
