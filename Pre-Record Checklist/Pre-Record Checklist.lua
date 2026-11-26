--@author OracPrime
--@description Pre-recording checklist: checks high-latency FX, key routing, loop state, and record-armed track counts
--@version 0.1

local PDC_THRESHOLD = 128 -- samples; FX above this are flagged as high latency

local function get_track_display_name(track, index)
  if track == reaper.GetMasterTrack(0) then return "Master" end
  local _, name = reaper.GetSetMediaTrackInfo_String(track, "P_NAME", "", false)
  return name ~= "" and name or ("Track " .. (index + 1))
end

local function get_high_latency_fx()
  local high_latency_fx = {}
  local track_count = reaper.CountTracks(0)
  for i = 0, track_count - 1 do
    local track = reaper.GetTrack(0, i)
    local _, track_name = reaper.GetSetMediaTrackInfo_String(track, "P_NAME", "", false)
    if track_name == "" then track_name = "Track " .. (i + 1) end
    local fx_count = reaper.TrackFX_GetCount(track)
    for j = 0, fx_count - 1 do
      if reaper.TrackFX_GetEnabled(track, j) and not reaper.TrackFX_GetOffline(track, j) then
        local _, pdc_str = reaper.TrackFX_GetNamedConfigParm(track, j, "pdc")
        local pdc = tonumber(pdc_str) or 0
        if pdc > PDC_THRESHOLD then
          local _, fx_name = reaper.TrackFX_GetFXName(track, j, "")
          table.insert(high_latency_fx, string.format("%s / %s (PDC: %d)", track_name, fx_name, pdc))
        end
      end
    end
  end
  return high_latency_fx
end

-- Sums enabled/online FX PDC per track as an approximation of that track's added latency
local function get_max_track_pdc()
  local max_pdc, max_track_name = 0, nil
  local track_count = reaper.CountTracks(0)
  for i = 0, track_count - 1 do
    local track = reaper.GetTrack(0, i)
    local total_pdc = 0
    local fx_count = reaper.TrackFX_GetCount(track)
    for j = 0, fx_count - 1 do
      if reaper.TrackFX_GetEnabled(track, j) and not reaper.TrackFX_GetOffline(track, j) then
        local _, pdc_str = reaper.TrackFX_GetNamedConfigParm(track, j, "pdc")
        total_pdc = total_pdc + (tonumber(pdc_str) or 0)
      end
    end
    if total_pdc > max_pdc then
      max_pdc = total_pdc
      local _, track_name = reaper.GetSetMediaTrackInfo_String(track, "P_NAME", "", false)
      max_track_name = track_name ~= "" and track_name or ("Track " .. (i + 1))
    end
  end
  return max_pdc, max_track_name
end

-- Hardware output sends use category 1; I_DSTCHAN low bits are the 0-based output channel offset
local function track_hw_output_covers_channel(track, target_channel)
  local send_count = reaper.GetTrackNumSends(track, 1)
  for s = 0, send_count - 1 do
    local dst_chan = reaper.GetTrackSendInfo_Value(track, 1, s, "I_DSTCHAN")
    local offset = dst_chan & 1023
    local channel_count = 1
    if (dst_chan & 1024) == 0 then -- not mixed down to mono, so it may span multiple channels
      local src_chan = reaper.GetTrackSendInfo_Value(track, 1, s, "I_SRCCHAN")
      local chan_code = (src_chan >> 10) & 0x3F
      channel_count = 2
      if chan_code == 1 then channel_count = 1
      elseif chan_code >= 2 then channel_count = chan_code * 2 end
    end
    if (target_channel - 1) >= offset and (target_channel - 1) < offset + channel_count then
      return true
    end
  end
  return false
end

-- A stereo hardware output send starting exactly at target_channel (not mixed down to mono)
local function track_hw_output_is_stereo_pair(track, target_channel)
  local send_count = reaper.GetTrackNumSends(track, 1)
  for s = 0, send_count - 1 do
    local dst_chan = reaper.GetTrackSendInfo_Value(track, 1, s, "I_DSTCHAN")
    local offset = dst_chan & 1023
    if offset == (target_channel - 1) and (dst_chan & 1024) == 0 then
      local src_chan = reaper.GetTrackSendInfo_Value(track, 1, s, "I_SRCCHAN")
      local chan_code = (src_chan >> 10) & 0x3F
      if chan_code == 0 then return true end
    end
  end
  return false
end

local function any_track_has_hw_output_channel(target_channel)
  local track_count = reaper.CountTracks(0)
  for i = 0, track_count - 1 do
    local track = reaper.GetTrack(0, i)
    if track_hw_output_covers_channel(track, target_channel) then
      return true, get_track_display_name(track, i)
    end
  end
  local master_track = reaper.GetMasterTrack(0)
  if track_hw_output_covers_channel(master_track, target_channel) then
    return true, get_track_display_name(master_track, -1)
  end
  return false
end

local function any_track_has_hw_output_pair(target_channel)
  local track_count = reaper.CountTracks(0)
  for i = 0, track_count - 1 do
    local track = reaper.GetTrack(0, i)
    if track_hw_output_is_stereo_pair(track, target_channel) then
      return true, get_track_display_name(track, i)
    end
  end
  local master_track = reaper.GetMasterTrack(0)
  if track_hw_output_is_stereo_pair(master_track, target_channel) then
    return true, get_track_display_name(master_track, -1)
  end
  return false
end

local function count_armed_tracks()
  local audio_armed, midi_armed = 0, 0
  local track_count = reaper.CountTracks(0)
  for i = 0, track_count - 1 do
    local track = reaper.GetTrack(0, i)
    if reaper.GetMediaTrackInfo_Value(track, "I_RECARM") == 1 then
      local rec_input = reaper.GetMediaTrackInfo_Value(track, "I_RECINPUT")
      if rec_input >= 0 then
        if (rec_input & 4096) ~= 0 then
          midi_armed = midi_armed + 1
        else
          audio_armed = audio_armed + 1
        end
      end
    end
  end
  return audio_armed, midi_armed
end

reaper.Undo_BeginBlock()

reaper.GetSet_LoopTimeRange2(0, true, false, 0, 0, false) -- Clear time selection
reaper.GetSetRepeatEx(0, 0)                                -- Turn looping off

local high_latency_fx = get_high_latency_fx()
local max_pdc, max_pdc_track = get_max_track_pdc()
local has_output_7, output_7_track = any_track_has_hw_output_channel(7)
local has_output_8, output_8_track = any_track_has_hw_output_channel(8)
local has_output_9_10_pair, output_9_10_track = any_track_has_hw_output_pair(9)
local audio_armed, midi_armed = count_armed_tracks()

reaper.Undo_EndBlock("Pre-recording checklist", -1)

local lines = {}

if #high_latency_fx == 0 then
  table.insert(lines, "[OK] No high-latency FX online")
else
  table.insert(lines, string.format("[!] %d high-latency FX online (PDC > %d):", #high_latency_fx, PDC_THRESHOLD))
  for _, entry in ipairs(high_latency_fx) do
    table.insert(lines, "    " .. entry)
  end
end

table.insert(lines, has_output_7 and string.format("[OK] %s is routed to hardware output 7", output_7_track) or "[!] No track routed to hardware output 7")
table.insert(lines, has_output_8 and string.format("[OK] %s is routed to hardware output 8", output_8_track) or "[!] No track routed to hardware output 8")
table.insert(lines, has_output_9_10_pair and string.format("[OK] %s is routed to hardware outputs 9/10 as a pair", output_9_10_track) or "[!] No track routed to hardware outputs 9/10 as a pair")

table.insert(lines, "[OK] Looping turned off")
table.insert(lines, "[OK] Time selection cleared")

if max_pdc_track then
  table.insert(lines, string.format("Max track PDC: %d samples (%s)", max_pdc, max_pdc_track))
else
  table.insert(lines, "Max track PDC: 0 samples")
end

table.insert(lines, string.format("Tracks armed to record: %d audio, %d MIDI", audio_armed, midi_armed))

reaper.ShowMessageBox(table.concat(lines, "\n"), "Pre-Recording Checklist", 0)
