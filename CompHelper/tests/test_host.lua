local host = dofile("host.lua")

local project, track = {}, {}
local items = {
    { lane = 0, start = 1, length = 2, offset = 0, guid = "item1", take = { guid = "take1" } },
    { lane = 1, start = 1.5, length = 1, offset = 0, guid = "item2", take = { guid = "take2" } }
}
local state, selection_start, selection_end = 3, 0, 0
local r = {}
function r.CountSelectedTracks() return 1 end
function r.GetSelectedTrack() return track end
function r.GetMediaTrackInfo_Value(_, key) return key == "I_FREEMODE" and 2 or 2 end
function r.GetSetMediaTrackInfo_String(_, key) return true, key end
function r.CountTrackMediaItems() return #items end
function r.GetTrackMediaItem(_, index) return items[index + 1] end
function r.GetMediaItemInfo_Value(item, key)
    return ({ I_FIXEDLANE = item.lane, D_POSITION = item.start, D_LENGTH = item.length,
        B_MUTE = item.mute or 0 })[key]
end
function r.GetActiveTake(item) return item.take end
function r.CountTakes(item) return item.take_count or 1 end
function r.TakeIsMIDI(take) return take.midi or false end
function r.GetMediaItemTake_Source(take) return take end
function r.GetMediaSourceSampleRate() return 44100 end
function r.GetMediaSourceNumChannels(take) return take.channels or 1 end
function r.GetMediaSourceType(take) return take.source_type or "WAVE" end
function r.GetMediaItemTakeInfo_Value(take, key)
    return ({ D_PLAYRATE = take.rate or 1, D_PITCH = take.pitch or 0, D_STARTOFFS = take.offset or 0 })[key]
end
function r.GetTakeNumStretchMarkers(take) return take.stretch or 0 end
function r.GetMediaSourceLength() return 10, false end
function r.GetSetMediaItemInfo_String(item) return true, item.guid end
function r.GetSetMediaItemTakeInfo_String(take) return true, take.guid end
function r.GetProjectStateChangeCount() return state end
function r.GetSet_LoopTimeRange2() return selection_start, selection_end end
function r.EnumProjects() return project end
function r.ValidatePtr2() return true end

assert(host.selected_track(r) == track)
local inventory = assert(host.inventory(r, project, track, { [0] = true, [1] = true }))
assert(inventory.start == 1 and inventory.finish == 3 and #inventory.lanes == 2)
assert(inventory.lanes[1].items[1].item_guid == "item1")
assert(host.is_current(r, inventory))
state = state + 1
assert(not host.is_current(r, inventory))
selection_start, selection_end = 1.5, 2
inventory = assert(host.inventory(r, project, track, { [0] = true }))
assert(inventory.start == 1.5 and inventory.finish == 2)
selection_start, selection_end = 0, 0
items[1].take.channels = 2
local _, err = host.inventory(r, project, track, { [0] = true })
assert(err:find("mono", 1, true))
items[1].take.channels = nil
items[1].take.rate = 2
_, err = host.inventory(r, project, track, { [0] = true })
assert(err:find("playback rate", 1, true))
items[1].take.rate = nil
items[3] = { lane = 0, start = 2, length = 2, guid = "item3", take = { guid = "take3" } }
_, err = host.inventory(r, project, track, { [0] = true })
assert(err:find("overlapping", 1, true))
items[3] = nil
_, err = host.inventory(r, project, track, {})
assert(err:find("Select", 1, true))
print("host: fixed lanes, selection, stale state, unsupported sources, and overlap passed")
