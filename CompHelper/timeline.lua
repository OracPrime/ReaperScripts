local timeline = {}

function timeline.viewport(start, finish, width, arrange_start, zoom)
    if arrange_start and zoom and zoom > 0 then
        return { start = arrange_start, finish = arrange_start + width / zoom, scale = zoom, width = width }
    end
    return { start = start, finish = finish, scale = width / (finish - start), width = width }
end

function timeline.clip(view, start, finish)
    local left, right = math.max(start, view.start), math.min(finish, view.finish)
    if right <= left then return nil end
    return (left - view.start) * view.scale, (right - view.start) * view.scale
end

function timeline.coverage(lane, phrase)
    local duration = 0
    for _, item in ipairs(lane.items) do
        duration = duration + math.max(0, math.min(item.finish, phrase.finish) - math.max(item.start, phrase.start))
    end
    return math.min(1, duration / (phrase.finish - phrase.start))
end

function timeline.cell(lane, phrase)
    local coverage = timeline.coverage(lane, phrase)
    if coverage == 0 then return "Missing", 0x888888FF end
    local score = phrase.scores and phrase.scores[lane.id]
    local text, color = "Unknown", 0xBBBBBBFF
    if score and score.eligible then
        text = string.format("%.1fc", score.median)
        color = score.median <= 15 and 0x69DA86FF or (score.median <= 30 and 0xF5C45BFF or 0xFF8383FF)
    end
    if coverage < 1 - 1e-8 then text = text .. string.format(" / Partial %.0f%%", coverage * 100) end
    if phrase.locked and phrase.manual == lane.id then
        text = "Manual / " .. text
    elseif phrase.suggestion == lane.id then
        text = (phrase.locked and "Suggested / " or "Auto / ") .. text
    end
    return text, color
end

function timeline.draw(r, ctx, inventory, lanes, phrases, bins, options)
    local selected_phrase, selected_lane
    local height = math.min(420, 56 + #lanes * options.lane_height + 12)
    if r.ImGui_BeginChild(ctx, "Lane timeline", 0, height) then
        local origin_x, origin_y = r.ImGui_GetCursorScreenPos(ctx)
        local available = r.ImGui_GetContentRegionAvail(ctx)
        local label_width = math.min(150, available * 0.25)
        local width = math.max(1, available - label_width)
        local view = timeline.viewport(inventory.start, inventory.finish, width, options.arrange_start, options.zoom)
        local x0, row_height = origin_x + label_width, options.lane_height
        local draw_list = r.ImGui_GetWindowDrawList(ctx)
        local total_height = 56 + #lanes * row_height
        r.ImGui_Dummy(ctx, available, total_height)
        local function text(x, y, color, value, right, bottom)
            if right <= x or bottom <= y then return end
            r.ImGui_DrawList_PushClipRect(draw_list, x, y, right, bottom, true)
            r.ImGui_DrawList_AddText(draw_list, x, y, color, value)
            r.ImGui_DrawList_PopClipRect(draw_list)
        end
        local function hit(id, left, top, right, bottom, tooltip)
            r.ImGui_SetCursorScreenPos(ctx, left, top)
            local clicked = r.ImGui_InvisibleButton(ctx, id, right - left, bottom - top)
            if r.ImGui_IsItemHovered(ctx) then r.ImGui_SetTooltip(ctx, tooltip) end
            return clicked
        end
        text(origin_x, origin_y, 0xFFFFFFFF, "Project seconds", x0, origin_y + 26)
        local raw_step = 90 / view.scale
        local power = 10 ^ math.floor(math.log(raw_step) / math.log(10))
        local step = power
        for _, multiplier in ipairs({ 1, 2, 5, 10 }) do
            step = power * multiplier
            if step >= raw_step then break end
        end
        r.ImGui_DrawList_PushClipRect(draw_list, x0, origin_y, x0 + width, origin_y + total_height, true)
        local tick = math.ceil(view.start / step) * step
        while tick < view.finish do
            local x = x0 + (tick - view.start) * view.scale
            r.ImGui_DrawList_AddLine(draw_list, x, origin_y + 20, x, origin_y + total_height, 0x55555566)
            r.ImGui_DrawList_AddText(draw_list, x + 3, origin_y, 0xDDDDDDFF, string.format("%.3f", tick))
            tick = tick + step
        end
        r.ImGui_DrawList_PopClipRect(draw_list)
        for index, phrase in ipairs(phrases) do
            local left, right = timeline.clip(view, phrase.start, phrase.finish)
            if left then
                left, right = x0 + left, x0 + right
                local top = origin_y + 26
                r.ImGui_DrawList_AddRectFilled(draw_list, left, top, right, top + 26,
                    options.active == phrase and 0x586E91FF or 0x343B48FF)
                text(left + 3, top + 3, 0xFFFFFFFF, "P" .. index, right, top + 26)
                if hit("phrase" .. index, left, top, right, top + 26,
                    string.format("Phrase %d: %.3f - %.3f s\nClick to edit boundaries and inspect scores.",
                        index, phrase.start, phrase.finish)) then
                    selected_phrase = phrase
                end
            end
        end
        local lookup = {}
        for _, lane in ipairs(inventory.lanes) do lookup[lane.id] = lane end
        for row, lane in ipairs(lanes) do
            local top = origin_y + 56 + (row - 1) * row_height
            local bottom = top + row_height - 2
            r.ImGui_DrawList_AddRectFilled(draw_list, origin_x, top, x0 + width, bottom, 0x22252BFF)
            text(origin_x + 3, top + 3, 0xFFFFFFFF, lane.name, x0 - 4, bottom)
            local source = lookup[lane.id]
            if source then
                for index, phrase in ipairs(phrases) do
                    local left, right = timeline.clip(view, phrase.start, phrase.finish)
                    if left then
                        left, right = x0 + left, x0 + right
                        local label, color = timeline.cell(source, phrase)
                        r.ImGui_DrawList_AddRectFilled(draw_list, left, top, right, bottom, 0x363C46FF)
                        text(left + 3, top + 2, color, label, right, bottom - 12)
                        local chosen = phrase.locked and phrase.manual == lane.id
                            or not phrase.locked and phrase.suggestion == lane.id
                        r.ImGui_DrawList_AddRect(draw_list, left, top, right, bottom,
                            chosen and 0xFFFFFFFF or (options.active == phrase and 0x829CC5FF or 0x626975FF))
                        if hit("cell" .. index .. "_" .. lane.id, left, top, right, bottom,
                            lane.name .. " / Phrase " .. index .. ": " .. label
                                .. "\n" .. options.describe(phrase.scores[lane.id])
                                .. "\nClick to choose available audio. Full score evidence is below.") then
                            selected_phrase, selected_lane = phrase, lane.id
                        end
                    end
                end
                -- The lower strip shows actual item coverage; empty space is missing audio.
                for _, item in ipairs(source.items) do
                    local left, right = timeline.clip(view, math.max(item.start, inventory.start),
                        math.min(item.finish, inventory.finish))
                    if left then
                        r.ImGui_DrawList_AddRectFilled(draw_list, x0 + left, bottom - 10, x0 + right, bottom - 2, 0x65788FFF)
                    end
                end
                local low, high = 1, #bins + 1
                while low < high do
                    local middle = math.floor((low + high) / 2)
                    if bins[middle] and bins[middle].finish <= view.start then low = middle + 1
                    else high = middle end
                end
                for bin_index = low, #bins do
                    local bin = bins[bin_index]
                    if bin.start >= view.finish then break end
                    local left, right = timeline.clip(view, bin.start, bin.finish)
                    local level = bin.levels[lane.id]
                    if left and level then
                        local amplitude = math.min(1, level * 4) * 8
                        r.ImGui_DrawList_AddRectFilled(draw_list, x0 + left, bottom - 2 - amplitude,
                            x0 + right, bottom - 2, 0xC0D4E6FF)
                    end
                end
            else
                text(x0 + 4, top + 3, 0x888888FF, "Not analyzed", x0 + width, bottom)
            end
        end
        r.ImGui_SetCursorScreenPos(ctx, origin_x, origin_y + total_height)
    end
    r.ImGui_EndChild(ctx)
    return selected_phrase, selected_lane
end

return timeline
