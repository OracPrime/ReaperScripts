--@author OracPrime
--@description Watches for new/opened projects and re-prompts to offline high-PDC FX if the 128 buffer button is active
--@version 0.1
--@provides
--   BufferSizeCommon.lua

local PDC_THRESHOLD = 128  -- Keep in sync with "Set block size to 128.lua"

local _, script_path = reaper.get_action_context()
local script_dir = script_path:match("^(.+[\\/])")
local BufferSize = dofile(script_dir .. "BufferSizeCommon.lua")

if not BufferSize.require_js_reascript_api() then return end

local last_project
local last_project_path

local function prompt_and_offline(high_pdc_fx)
  local message = "Buffer size is set to 128, but this project has FX with PDC > "
    .. PDC_THRESHOLD .. " samples that haven't been taken offline:\n\n"

  for i, fx_info in ipairs(high_pdc_fx) do
    message = message .. string.format("[%d] %s / %s (PDC: %d)\n",
      i, fx_info.track_name, fx_info.fx_name, fx_info.pdc)
  end

  message = message .. "\nTake these FX offline now for low-latency monitoring?"

  local result = reaper.ShowMessageBox(message, "High PDC FX Detected", 4)  -- Yes/No
  if result == 6 then
    reaper.Undo_BeginBlock()
    BufferSize.disable_fx_list(high_pdc_fx)
    reaper.Undo_EndBlock("Take high PDC FX offline", -1)
  end
end

local function check_current_project()
  if BufferSize.get_active_buffer_mode() ~= "128" then return end

  local high_pdc_fx = BufferSize.scan_high_pdc_fx(PDC_THRESHOLD)
  if #high_pdc_fx > 0 then
    prompt_and_offline(high_pdc_fx)
  end
end

local function loop()
  local current_project, current_path = reaper.EnumProjects(-1, "")
  if current_project ~= last_project or current_path ~= last_project_path then
    last_project = current_project
    last_project_path = current_path
    check_current_project()
  end
  reaper.defer(loop)
end

reaper.defer(loop)
