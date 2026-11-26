-- Global Send Matrix for REAPER (ReaImGui)
-- Persistent state, undo support, cached grid data, track-tinted
-- 45-degree angled headers (aligned via measured column positions),
-- auto-fit sized from measured column spans.

if not reaper.ImGui_CreateContext then
  reaper.MB("ReaImGui extension is required to run this script.\nPlease install ReaImGui via ReaPack.",
            "Missing Extension", 0)
  return
end

local ctx = reaper.ImGui_CreateContext('Global Send Matrix')

-- ============================================================
-- Fixed geometry
-- ============================================================
local SRC_COL_W      = 150.0
local DST_COL_W      = 52.0
local ROW_H          = 36.0

local HEADER_H       = 110.0
local HEADER_H_MIN   = 55.0
local HEADER_H_MAX   = 300.0

local HEADER_PAD_TOP = 0.0
local HEADER_PAD_BOT = 16.0
local HEADER_X_NUDGE = -5.0

local HEADER_BASE_COL = 0x2E2E2EFF

local AUTOFIT_W_PAD = 42.0
local AUTOFIT_H_PAD = 66.0

-- ============================================================
-- Persistent settings
-- ============================================================
local EXT = "GlobalSendMatrix"
local function load_bool(key, default)
  local v = reaper.GetExtState(EXT, key)
  if v == "" then return default end
  return v == "1"
end
local function save_bool(key, v)
  reaper.SetExtState(EXT, key, v and "1" or "0", true)
end

local show_track = load_bool("show_track", true)
local show_hw    = load_bool("show_hw",    true)
local do_fit     = true

-- ============================================================
-- Cached state
-- ============================================================
local sources, dests     = {}, {}
local dirty              = true
local last_state_change  = -1
local dragging_cell_id   = nil

local col_left_cache     = {}
local cache_dests_n      = -1
local cache_win_x        = nil
local cache_win_y        = nil
local cache_win_w        = nil
local cache_win_h        = nil

local measured_dst_col_w = DST_COL_W

-- ============================================================
-- Helpers
-- ============================================================
local LOG10 = math.log(10)
local function vol_to_db(vol)
  if vol <= 1e-7 then return -100.0 end
  return 20 * math.log(vol) / LOG10
end
local function db_to_vol(db)
  if db <= -90.0 then return 0.0 end
  return 10 ^ (db / 20)
end

local function get_track_color(track, alpha)
  if not track then return nil end
  local c = reaper.GetTrackColor(track)
  if c and c ~= 0 then
    local r, g, b = reaper.ColorFromNative(c)
    return (r << 24) | (g << 16) | (b << 8) | (alpha or 0xD8)
  end
  return nil
end

local function get_hw_info(dst_chan)
  local d       = math.floor(dst_chan)
  local is_mono = (d >= 1024)
  local base    = is_mono and (d % 1024) or d

  local ch1 = reaper.GetOutputChannelName(base)
  if not ch1 or ch1 == "" then ch1 = "HW " .. (base + 1) end

  local name
  if is_mono then
    name = ch1 .. " (M)"
  else
    local ch2 = reaper.GetOutputChannelName(base + 1)
    if ch2 and ch2 ~= "" then
      name = ch1 .. " / " .. ch2
    else
      name = ch1 .. " / " .. (base + 2)
    end
  end

  return "HW_" .. d, name, 100000 + base * 2 + (is_mono and 1 or 0)
end

local function collect_grid_data(filter_track, filter_hw)
  local new_dests, dest_lookup, new_sources = {}, {}, {}

  for i = 0, reaper.CountTracks(0) - 1 do
    local track = reaper.GetTrack(0, i)
    local send_count = filter_track and reaper.GetTrackNumSends(track, 0) or 0
    local hw_count   = filter_hw    and reaper.GetTrackNumSends(track, 1) or 0
    if send_count > 0 or hw_count > 0 then
      local _, src_name = reaper.GetTrackName(track)
      local tr_num = math.floor(reaper.GetMediaTrackInfo_Value(track, "IP_TRACKNUMBER"))
      if src_name == "" then src_name = "Track " .. tr_num end

      local src = {
        track        = track,
        name         = string.format("%d: %s", tr_num, src_name),
        color        = get_track_color(track, 0xD8),
        color_strong = get_track_color(track, 0xFF),
        sends        = {},
      }

      if filter_track then
        for s = 0, send_count - 1 do
          local dest_track = reaper.GetTrackSendInfo_Value(track, 0, s, "P_DESTTRACK")
          if dest_track then
            local key = "TR_" .. tostring(dest_track)
            if not dest_lookup[key] then
              local _, dn = reaper.GetTrackName(dest_track)
              local d_num = math.floor(reaper.GetMediaTrackInfo_Value(dest_track, "IP_TRACKNUMBER"))
              if dn == "" then dn = "Track " .. d_num end
              new_dests[#new_dests + 1] = {
                key          = key,
                name         = string.format("%d: %s", d_num, dn),
                order        = d_num,
                color        = get_track_color(dest_track, 0xD8),
                color_strong = get_track_color(dest_track, 0xFF),
              }
              dest_lookup[key] = true
            end
            if not src.sends[key] then
              src.sends[key] = { category = 0, idx = s }
            end
          end
        end
      end

      if filter_hw then
        for h = 0, hw_count - 1 do
          local dst_chan = reaper.GetTrackSendInfo_Value(track, 1, h, "I_DSTCHAN")
          local key, name, order = get_hw_info(dst_chan)
          if not dest_lookup[key] then
            new_dests[#new_dests + 1] = {
              key = key, name = name, order = order,
              color = nil, color_strong = nil,
            }
            dest_lookup[key] = true
          end
          if not src.sends[key] then
            src.sends[key] = { category = 1, idx = h }
          end
        end
      end

      new_sources[#new_sources + 1] = src
    end
  end

  table.sort(new_dests, function(a, b) return a.order < b.order end)
  return new_sources, new_dests
end

-- ============================================================
-- Cell
-- ============================================================
local function render_knob_cell(ctx, id, track, category, idx)
  local vol   = reaper.GetTrackSendInfo_Value(track, category, idx, "D_VOL")
  local muted = reaper.GetTrackSendInfo_Value(track, category, idx, "B_MUTE") > 0
  local db    = vol_to_db(vol)

  reaper.ImGui_PushID(ctx, id)
  local p_x, p_y = reaper.ImGui_GetCursorScreenPos(ctx)

  reaper.ImGui_SetCursorScreenPos(ctx, p_x, p_y)
  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FramePadding(), 0, 0)
  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameRounding(), 2)
  if muted then
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(),        0xDD2222FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0xFF4444FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),          0xFFFFFFFF)
  else
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(),        0x333333FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x555555FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),          0x808080FF)
  end
  if reaper.ImGui_Button(ctx, "M", 15, 15) then
    reaper.Undo_BeginBlock()
    reaper.SetTrackSendInfo_Value(track, category, idx, "B_MUTE", muted and 0 or 1)
    reaper.Undo_EndBlock("Toggle send mute", -1)
  end
  reaper.ImGui_PopStyleColor(ctx, 3)

  reaper.ImGui_SetCursorScreenPos(ctx, p_x, p_y + 17)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(),        0x2A2A2AFF)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x444444FF)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),          0xCCCCCCFF)
  if reaper.ImGui_Button(ctx, "⇄", 15, 15) then
    reaper.SetOnlyTrackSelected(track)
    reaper.Main_OnCommand(40293, 0)
  end
  if reaper.ImGui_IsItemHovered(ctx) then
    reaper.ImGui_SetTooltip(ctx, "Open Track Routing / Send Details")
  end
  reaper.ImGui_PopStyleColor(ctx, 3)
  reaper.ImGui_PopStyleVar(ctx, 2)

  reaper.ImGui_SetCursorScreenPos(ctx, p_x + 18, p_y)
  local knob_sz = 32.0
  reaper.ImGui_InvisibleButton(ctx, "knob", knob_sz, knob_sz)
  local active  = reaper.ImGui_IsItemActive(ctx)
  local hovered = reaper.ImGui_IsItemHovered(ctx)

  if active and reaper.ImGui_IsMouseDragging(ctx, 0, 1.0) then
    if dragging_cell_id ~= id then
      dragging_cell_id = id
      reaper.Undo_BeginBlock()
    end
    local _, dy = reaper.ImGui_GetMouseDragDelta(ctx, 0, 0)
    reaper.ImGui_ResetMouseDragDelta(ctx, 0)

    local ctrl  = reaper.ImGui_IsKeyDown(ctx, reaper.ImGui_Key_LeftCtrl())  or reaper.ImGui_IsKeyDown(ctx, reaper.ImGui_Key_RightCtrl())
    local shift = reaper.ImGui_IsKeyDown(ctx, reaper.ImGui_Key_LeftShift()) or reaper.ImGui_IsKeyDown(ctx, reaper.ImGui_Key_RightShift())
    local step  = ctrl and 0.1 or (shift and 0.05 or 0.5)

    local new_db = math.max(-60.0, math.min(12.0, db - dy * step))
    if new_db ~= db then
      reaper.SetTrackSendInfo_Value(track, category, idx, "D_VOL", db_to_vol(new_db))
      db = new_db
    end
  end
  if (not active) and dragging_cell_id == id then
    reaper.Undo_EndBlock("Adjust send level", -1)
    dragging_cell_id = nil
  end

  if hovered and reaper.ImGui_IsMouseDoubleClicked(ctx, 0) then
    reaper.Undo_BeginBlock()
    reaper.SetTrackSendInfo_Value(track, category, idx, "D_VOL", 1.0)
    reaper.Undo_EndBlock("Reset send level", -1)
    db = 0.0
  end

  if hovered then
    reaper.ImGui_SetTooltip(ctx, string.format(
      "%.1f dB%s\nDrag: adjust | Ctrl: fine | Shift: finer | Double-click: 0 dB",
      db, muted and " [MUTED]" or ""))
  end

  local dl  = reaper.ImGui_GetWindowDrawList(ctx)
  local ccx = p_x + 18 + knob_sz * 0.5
  local ccy = p_y + knob_sz * 0.5
  local rad = knob_sz * 0.46

  local ring_col = (category == 1) and 0xFF8833FF or 0x33A4FFFF
  local bg_col   = active  and 0x555555FF
                 or hovered and 0x444444FF
                 or 0x222222FF

  reaper.ImGui_DrawList_AddCircleFilled(dl, ccx, ccy, rad, bg_col)
  reaper.ImGui_DrawList_AddCircle(dl, ccx, ccy, rad,
    muted and 0x555555FF or ring_col, 0, 1.5)

  local norm  = math.max(0, math.min(1, (db + 60) / 72))
  local angle = (-225.0 + norm * 270.0) * math.pi / 180.0
  local r_in, r_out = rad * 0.62, rad * 0.92
  reaper.ImGui_DrawList_AddLine(dl,
    ccx + math.cos(angle) * r_in,  ccy + math.sin(angle) * r_in,
    ccx + math.cos(angle) * r_out, ccy + math.sin(angle) * r_out,
    muted and 0x777777FF or 0xFFFFFFFF, 2.0)

  local text
  if     db <= -60           then text = "-inf"
  elseif math.abs(db) < 0.05 then text = "0"
  else                            text = string.format("%.0f", db) end

  local tw, th = reaper.ImGui_CalcTextSize(ctx, text)
  reaper.ImGui_DrawList_AddText(dl, ccx - tw * 0.5, ccy - th * 0.5,
    muted and 0x777777FF or 0xFFFFFFFF, text)

  reaper.ImGui_PopID(ctx)
end

-- ============================================================
-- Main loop
-- ============================================================
local function loop()
  reaper.ImGui_SetNextWindowSize(ctx, 800, 500, reaper.ImGui_Cond_FirstUseEver())

  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_WindowBg(),      0x1A1A1AFF)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_TableHeaderBg(), 0x282828FF)

  local pushed_angle = false
  if reaper.ImGui_StyleVar_TableAngledHeadersAngle then
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_TableAngledHeadersAngle(),
                              -45.0 * math.pi / 180.0)
    pushed_angle = true
  end

  local visible, open = reaper.ImGui_Begin(ctx, 'Global Send Matrix', true)
  if visible then
    -- Toolbar
    if show_track then
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(),        0x1A66CCFF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x3388EEFF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),          0xFFFFFFFF)
    else
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(),        0x2A2A2AFF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x3A3A3AFF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),          0x6688AAFF)
    end
    if reaper.ImGui_Button(ctx, "TRK", 44, 20) then
      show_track = not show_track; save_bool("show_track", show_track); dirty = true
    end
    reaper.ImGui_PopStyleColor(ctx, 3)

    reaper.ImGui_SameLine(ctx, 0, 5)

    if show_hw then
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(),        0xCC5500FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0xEE7722FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),          0xFFFFFFFF)
    else
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(),        0x2A2A2AFF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x3A3A3AFF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),          0xAA7755FF)
    end
    if reaper.ImGui_Button(ctx, "HW", 44, 20) then
      show_hw = not show_hw; save_bool("show_hw", show_hw); dirty = true
    end
    reaper.ImGui_PopStyleColor(ctx, 3)

    reaper.ImGui_SameLine(ctx, 0, 8)

    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(),        0x333333FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x555555FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),          0xDDDDDDFF)
    if reaper.ImGui_Button(ctx, "Auto-Fit", 68, 20) then do_fit = true end
    reaper.ImGui_PopStyleColor(ctx, 3)
    if reaper.ImGui_IsItemHovered(ctx) then
      reaper.ImGui_SetTooltip(ctx, "Fit window to contents")
    end

    reaper.ImGui_Spacing(ctx)

    local sc = reaper.GetProjectStateChangeCount(0)
    if dirty or sc ~= last_state_change then
      last_state_change = sc
      sources, dests = collect_grid_data(show_track, show_hw)
      dirty = false
    end

    -- Invalidate cached horizontal geometry when the layout changes.
    -- Keep the last measured angled-header height; resetting it to a normal
    -- row height makes the coloured header bands end too early.
    do
      local wpx, wpy = reaper.ImGui_GetWindowPos(ctx)
      local w, h = reaper.ImGui_GetWindowSize(ctx)
      local layout_changed = (cache_dests_n ~= #dests)
                          or (cache_win_x ~= wpx)
                          or (cache_win_y ~= wpy)
                          or (cache_win_w ~= w)
                          or (cache_win_h ~= h)
      if layout_changed then
        -- Clear only the horizontal geometry cache. Do not reset HEADER_H:
        -- the angled-header row is taller than a normal table row, and
        -- forcing the height to HEADER_H_MIN makes the colour bands stop
        -- roughly one row-height before the actual header boundary.
        col_left_cache = {}
      end
      cache_dests_n = #dests
      cache_win_x, cache_win_y = wpx, wpy
      cache_win_w, cache_win_h = w, h
    end

    -- Auto-fit from the actual requested table widths, not cached screen
    -- coordinates. Cached positions are for drawing only: they can be stale
    -- after scrolling, resizing, or moving the window.
    if do_fit then
      -- Use the rendered destination-column pitch when available. The nominal
      -- DST_COL_W does not include all ImGui cell/layout padding, so using it
      -- alone makes the fitted window progressively too narrow.
      local dst_fit_w = math.max(DST_COL_W, measured_dst_col_w)
      local fit_w = SRC_COL_W + #dests * dst_fit_w + AUTOFIT_W_PAD
      -- Small allowance for the final cell/table border.
      fit_w = fit_w + (#dests > 0 and 4 or 0)
      local fit_h = AUTOFIT_H_PAD + HEADER_H + #sources * ROW_H
      reaper.ImGui_SetWindowSize(ctx, math.max(320, fit_w), math.max(220, fit_h))
      do_fit = false
    end

    if #sources == 0 then
      reaper.ImGui_Text(ctx, "No sends to display.  Enable TRK / HW or add some sends.")
    else
      local table_flags = reaper.ImGui_TableFlags_Borders()
                        | reaper.ImGui_TableFlags_RowBg()
                        | reaper.ImGui_TableFlags_ScrollX()
                        | reaper.ImGui_TableFlags_ScrollY()
                        | reaper.ImGui_TableFlags_SizingFixedFit()

      if reaper.ImGui_BeginTable(ctx, 'matrix_table', #dests + 1, table_flags) then
        reaper.ImGui_TableSetupScrollFreeze(ctx, 1, 1)
        reaper.ImGui_TableSetupColumn(ctx, 'Source \\ Destination',
          reaper.ImGui_TableColumnFlags_WidthFixed(), SRC_COL_W)

        local angled = reaper.ImGui_TableColumnFlags_AngledHeader
                    and reaper.ImGui_TableColumnFlags_AngledHeader() or 0
        for _, d in ipairs(dests) do
          reaper.ImGui_TableSetupColumn(ctx, d.name,
            reaper.ImGui_TableColumnFlags_WidthFixed() | angled, DST_COL_W)
        end

        local hx, hy = reaper.ImGui_GetCursorScreenPos(ctx)
        local dl     = reaper.ImGui_GetWindowDrawList(ctx)

        local col_left = {}
        -- These are screen-space positions captured from the previous frame's
        -- first data row. They track actual table layout (including theme padding).
        if col_left_cache[0] then
          for i = 0, #dests do
            col_left[i] = col_left_cache[i] or (hx + SRC_COL_W + i * measured_dst_col_w)
          end
          local pitch = measured_dst_col_w
          if #dests >= 2 then
            pitch = col_left[#dests] - col_left[#dests - 1]
          end
          col_left[#dests + 1] = col_left[#dests] + pitch
        else
          col_left[0] = hx
          for i = 1, #dests do
            col_left[i] = hx + SRC_COL_W + (i - 1) * measured_dst_col_w
          end
          col_left[#dests + 1] = col_left[#dests] + measured_dst_col_w
        end

        local y_top = hy + HEADER_PAD_TOP
        local y_bot = hy + HEADER_H - HEADER_PAD_BOT
        local hh    = y_bot - y_top

        local pushed_clip = false
        if reaper.ImGui_PushClipRect then
          local wx, wy = reaper.ImGui_GetWindowPos(ctx)
          local ww, wh = reaper.ImGui_GetWindowSize(ctx)
          reaper.ImGui_PushClipRect(ctx, wx, wy, wx + ww, wy + wh, false)
          pushed_clip = true
        end

        reaper.ImGui_DrawList_AddRectFilled(dl,
          col_left[0] + HEADER_X_NUDGE, y_top,
          col_left[1] + HEADER_X_NUDGE, y_bot, HEADER_BASE_COL)

        for i = 1, #dests do
          local col = dests[i].color_strong or HEADER_BASE_COL
          local x0  = col_left[i]     + HEADER_X_NUDGE
          local x1  = col_left[i + 1] + HEADER_X_NUDGE
          reaper.ImGui_DrawList_PathClear(dl)
          reaper.ImGui_DrawList_PathLineTo(dl, x0,      y_bot)
          reaper.ImGui_DrawList_PathLineTo(dl, x1,      y_bot)
          reaper.ImGui_DrawList_PathLineTo(dl, x1 - hh, y_top)
          reaper.ImGui_DrawList_PathLineTo(dl, x0 - hh, y_top)
          reaper.ImGui_DrawList_PathFillConvex(dl, col)
        end

        if pushed_clip then
          reaper.ImGui_PopClipRect(ctx)
        end

        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_TableHeaderBg(), 0x00000000)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Header(),        0x00000000)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_HeaderHovered(), 0x00000000)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_HeaderActive(),  0x00000000)

        if reaper.ImGui_TableAngledHeadersRow then
          reaper.ImGui_TableAngledHeadersRow(ctx)
        else
          reaper.ImGui_TableHeadersRow(ctx)
        end

        reaper.ImGui_PopStyleColor(ctx, 4)

        local _, hy2 = reaper.ImGui_GetCursorScreenPos(ctx)
        local measured = hy2 - hy
        if measured >= HEADER_H_MIN and measured <= HEADER_H_MAX then
          HEADER_H = measured
        end

        for row_idx, src in ipairs(sources) do
          reaper.ImGui_TableNextRow(ctx, 0, ROW_H)

          reaper.ImGui_TableSetColumnIndex(ctx, 0)
          if row_idx == 1 then
            col_left_cache[0] = reaper.ImGui_GetCursorScreenPos(ctx)
          end
          if src.color then
            reaper.ImGui_TableSetBgColor(ctx,
              reaper.ImGui_TableBgTarget_CellBg(), src.color, 0)
          end
          reaper.ImGui_AlignTextToFramePadding(ctx)
          reaper.ImGui_Text(ctx, src.name)

          for col_idx, d in ipairs(dests) do
            reaper.ImGui_TableSetColumnIndex(ctx, col_idx)
            if row_idx == 1 then
              col_left_cache[col_idx] = reaper.ImGui_GetCursorScreenPos(ctx)
            end
            local send_data = src.sends[d.key]
            if send_data then
              render_knob_cell(ctx,
                string.format("c_%d_%s", row_idx, d.key),
                src.track, send_data.category, send_data.idx)
            end
          end
        end

        if col_left_cache[1] and col_left_cache[2] then
          local p = col_left_cache[2] - col_left_cache[1]
          if p and p > 1 then measured_dst_col_w = p end
        end

        reaper.ImGui_EndTable(ctx)
      end
    end

    reaper.ImGui_End(ctx)
  end

  if pushed_angle then reaper.ImGui_PopStyleVar(ctx) end
  reaper.ImGui_PopStyleColor(ctx, 2)

  if open then reaper.defer(loop) end
end

reaper.defer(loop)
