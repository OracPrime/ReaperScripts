local comp = dofile("comp.lua")
local project, track = {}, {}
local state, play_state, action_exists = 1, 0, true
local native_active, native_extra = 1, ""
local source = { guid = "{11111111-1111-1111-1111-111111111111}", start = 2, finish = 4,
    lane = 0, take = { guid = "{22222222-2222-2222-2222-222222222222}" } }
local destination = { guid = "{33333333-3333-3333-3333-333333333333}", start = 0, finish = 8,
    lane = 1, take = { guid = "{44444444-4444-4444-4444-444444444444}" } }
local inventory = { project = project, track = track, start = 2, finish = 6, state = 1,
    lanes = { { id = 0, name = "Vocal", items = {
        { item = source, take = source.take, item_guid = source.guid, take_guid = source.take.guid,
            start = 2, finish = 4, offset = 0.5 }
    } } } }
local lanes = { { id = 0, name = "Vocal" }, { id = 1, name = "C1" },
    { id = 2, name = "AC1" }, { id = 3, name = "ac3" } }
local items = { source, destination }
local r, host = {}, {}
function host.is_current(_, model) return model.state == state end
function host.selected_track() return track end
function host.lanes() return lanes end
function host.inventory() return inventory end
function r.GetPlayStateEx() return play_state end
function r.kbd_getTextFromCmd() return action_exists and "Native comp action" or "" end
function r.GetToggleCommandStateEx() return 1 end
function r.CountTracks() return 1 end
function r.GetTrack() return track end
function r.GetTrackStateChunk()
    return true, "<TRACK\nLANEREC -1 " .. (native_active or -1) .. " -1 -1\n" .. native_extra .. ">\n"
end
function r.GetMediaTrackInfo_Value(_, key)
    if key == "I_NUMFIXEDLANES" then return #lanes end
    if key == "C_LANESETTINGS" then return 9 end
    assert(key:find("C_LANEPLAYS:", 1, true))
    return 0
end
function r.GetSetMediaTrackInfo_String(_, key)
    if key == "P_RAZOREDITS_EXT" then return true, "" end
    return true, lanes[tonumber(key:match(":(%d+)")) + 1].name
end
function r.GetProjectStateChangeCount() return state end
function r.CountTrackMediaItems() return #items end
function r.GetTrackMediaItem(_, index) return items[index + 1] end
function r.GetItemStateChunk(item) return true, "<ITEM\nIGUID " .. item.guid .. "\n>\n" end
function r.GetMediaItemInfo_Value(item, key)
    return ({ D_POSITION = item.start, D_LENGTH = item.finish - item.start,
        I_FIXEDLANE = item.lane, C_LOCK = item.locked and 1 or 0 })[key]
end
function r.ValidatePtr2() return true end
function r.GetSetMediaItemInfo_String(item) return true, item.guid end
function r.GetSetMediaItemTakeInfo_String(take) return true, take.guid end
function r.GetActiveTake(item) return item.take end

local phrases = {
    { start = 2, finish = 3, suggestion = 0 },
    { start = 3, finish = 5, locked = true, manual = 0, suggestion = 7 },
    { start = 5, finish = 6 }
}
local name, choices = comp.destinations(r, host, inventory)
assert(name == "AC2" and choices.id == 1, "unique AC name or current native comp lookup failed")
local plan = assert(comp.prepare(r, host, inventory, phrases))
assert(plan.name == "AC2" and plan.lane == nil and #plan.segments == 2)
assert(plan.segments[1].start == 2 and plan.segments[1].finish == 3)
assert(plan.segments[2].start == 3 and plan.segments[2].finish == 4, "missing audio was invented")
assert(plan.unresolved == 1 and plan.partial == 1 and plan.gaps == 2)
plan = assert(comp.prepare(r, host, inventory, phrases, "current"))
assert(plan.name == "C1" and plan.lane == 1 and plan.originals[2].replacing)
assert(comp.summary(plan):find("INSIDE THE ENTIRE ANALYZED RANGE", 1, true))
assert(comp.summary(plan):find("C1", 1, true))
local function rejected(expected, model, target)
    local value, err = comp.prepare(r, host, inventory, model or phrases, target)
    assert(value == nil and err:find(expected, 1, true), tostring(err))
end
rejected("Choose new comp", nil, 0)
native_active = nil
rejected("Activate the desired native comp", nil, "current")
native_active = 0
rejected("cannot also be a selected source", nil, "current")
native_active = 1
destination.locked = true
rejected("locked item", nil, "current")
destination.locked = false
play_state = 1
rejected("Stop playback")
play_state = 0
action_exists = false
rejected("required native comp actions")
action_exists = true
rejected("No chosen source audio", { { start = 2, finish = 3 } })
rejected("no longer a selected source", { { start = 2, finish = 3, suggestion = 99 } })
rejected("ordered", { { start = 1, finish = 3, suggestion = 0 } })
rejected("ordered", { { start = 2, finish = 4, suggestion = 0 }, { start = 3, finish = 5, suggestion = 0 } })
rejected("ordered", { { start = 2, finish = 0 / 0, suggestion = 0 } })
local old_guid = source.take.guid
source.take.guid = "changed"
rejected("identity changed")
source.take.guid = old_guid
native_extra = "LINKEDLANE 2 4 0 1 -1 0.01 0.02\n<ITEM\nLINKEDLANE invalid nested data\n>\n"
local native = assert(comp.native_state(r, track))
assert(#native.areas == 1 and native.areas[1][3] == 0 and native.areas[1][7] == 0.02,
    "native area source/destination parsing or nested item isolation failed")
native_extra = "LINKEDLANE 2 4 0 1 5 0 0\n"
rejected("unsynced comp areas", nil, "current")
native_extra = "LINKEDLANE malformed\n"
local invalid, native_error = comp.native_state(r, track)
assert(not invalid and native_error:find("Unsupported native comp", 1, true))
native_extra = "LINKEDLANE 2 4 0 1 -1 0 0 99\n"
assert(not comp.native_state(r, track), "Unknown native area schema must not be guessed.")
native_extra = ""
state = state + 1
rejected("project changed")
local value, err = comp.apply(r, host, plan)
assert(not value and err:find("project changed", 1, true), "stale confirmation was accepted")

print("comp: native state, AC naming, new/current modes, source ranges, gaps and safety guards passed")
