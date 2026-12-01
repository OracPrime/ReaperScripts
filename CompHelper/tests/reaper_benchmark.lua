-- Run only in a new, empty disposable project and isolated REAPER resource path.
local r = reaper
local script_path = debug.getinfo(1, "S").source:match("^@(.+[\\/])")
local separator = package.config:sub(1, 1)
local root = script_path .. ".." .. separator
local host, pitch = dofile(root .. "host.lua"), dofile(root .. "pitch.lua")
local processor = dofile(root .. "processor.lua")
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
    assert(r.CountTracks(0) == 0, "Benchmark requires an empty disposable project.")
    fixture = r.GetResourcePath() .. separator .. "comphelper-benchmark-" .. r.genGuid(""):gsub("[{}%-]", "") .. ".wav"
    local file = assert(io.open(fixture, "wb"))
    local rate, count = 8000, 480000
    file:write("RIFF", string.pack("<I4", 36 + count * 2), "WAVEfmt ",
        string.pack("<I4I2I2I4I4I2I2", 16, 1, 1, rate, rate * 2, 2, 16),
        "data", string.pack("<I4", count * 2))
    for i = 0, count - 1 do
        file:write(string.pack("<i2", math.floor(14000 * math.sin(2 * math.pi * 220 * i / rate))))
    end
    file:close()
    r.InsertTrackAtIndex(0, false)
    local track = r.GetTrack(0, 0)
    fixture_track = track
    assert(r.SetMediaTrackInfo_Value(track, "I_FREEMODE", 2))
    for lane = 0, 3 do
        local item = assert(r.AddMediaItemToTrack(track))
        local take = assert(r.AddTakeToMediaItem(item))
        local source = assert(r.PCM_Source_CreateFromFile(fixture))
        assert(r.SetMediaItemTake_Source(take, source))
        assert(r.SetMediaItemInfo_Value(item, "D_POSITION", 0))
        assert(r.SetMediaItemInfo_Value(item, "D_LENGTH", 60))
        assert(r.SetMediaItemInfo_Value(item, "I_FIXEDLANE", lane))
    end
    r.UpdateArrange()
    local project = r.EnumProjects(-1, "")
    local inventory, err = host.inventory(r, project, track, { [0] = true, [1] = true, [2] = true, [3] = true })
    assert(inventory, err)
    assert(#inventory.lanes == 4, "Expected four fixed lanes.")
    local job = processor.start(r, host, pitch, inventory)
    local maximum, started, steps = 0, r.time_precise(), 0
    local function step()
        local ok, problem = xpcall(function()
            local before = r.time_precise()
            job:step()
            maximum, steps = math.max(maximum, r.time_precise() - before), steps + 1
            if not job.done then r.defer(step); return end
            assert(not job.error, job.error)
            assert(#job.result.frames == 1200, "Incorrect frame count.")
            assert(maximum < 0.25, "An analysis slice exceeded 250 ms.")
            finish(string.format("PASS: REAPER %s; 60 seconds x 4 lanes; %.2f seconds elapsed; %d slices; max %.4f seconds",
                r.GetAppVersion(), r.time_precise() - started, steps, maximum))
        end, debug.traceback)
        if not ok then job:close(); finish("FAIL: " .. problem) end
    end
    r.defer(step)
end

local ok, problem = xpcall(setup, debug.traceback)
if not ok then finish("FAIL: " .. problem) end
