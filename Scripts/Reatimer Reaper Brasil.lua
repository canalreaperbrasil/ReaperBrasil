--[[
  ReaTimer by Reaper Brasil
  Version 1.2 (ReaImGui Interface)

  Logs each work session separately.
- Detects tab switching
- Records start and end times
- Calculates duration of each period
- Accumulates total time per project
- Saves history to a TSV file
- Modern interface with ReaImGui

  Requirement: ReaImGui extension installed via ReaPack
]]

--------------------------------------------------
-- REAIMGUI CHECK AND LOADING
--------------------------------------------------
local imgui_path = reaper.GetResourcePath() .. '/Scripts/ReaTeam Extensions/API/imgui.lua'
if not reaper.file_exists(imgui_path) then
  reaper.ShowMessageBox(
    "This script requires the ReaImGui extension.\n\n" ..
    "Install via ReaPack (Extensions > ReaPack > Browse packages > ReaImGui) and restart REAPER.",
    "Reaper Brasil - Missing Requirement", 0
  )
  return
end

-- Load API version 0.9.3 to ensure full compatibility
dofile(imgui_path)('0.9.3')

local FILE_NAME = "ReaTimer.tsv"
local file_path = reaper.GetResourcePath() .. "/" .. FILE_NAME

local projects = {}
local current_session = nil
local closed = false
local current_name = "No active project"
local open_reset_popup = false
local open_log_popup = false
local log_target_guid = nil
local log_target_name = ""

-- ReaImGui context initialization
local ctx = reaper.ImGui_CreateContext('Session Timer - Reaper Brasil')
local font_main  = reaper.ImGui_CreateFont('sans-serif', 15)
local font_title = reaper.ImGui_CreateFont('sans-serif', 20, reaper.ImGui_FontFlags_Bold())
local font_timer = reaper.ImGui_CreateFont('monospace', 34, reaper.ImGui_FontFlags_Bold())

reaper.ImGui_Attach(ctx, font_main)
reaper.ImGui_Attach(ctx, font_title)
reaper.ImGui_Attach(ctx, font_timer)

--------------------------------------------------
-- HELPER FUNCTIONS
--------------------------------------------------

local function clean(s)
  return tostring(s or ""):gsub("[\t\r\n]", " ")
end

local function format_time(seconds)
  seconds = math.max(0, math.floor(seconds or 0))
  local h = math.floor(seconds / 3600)
  local m = math.floor((seconds % 3600) / 60)
  local s = seconds % 60
  return string.format("%02d:%02d:%02d", h, m, s)
end

local function get_project_info(proj, full_path)
  local name = ""
  local id = ""

  if full_path and full_path ~= "" then
    name = full_path:match("([^/\\]+)$") or full_path
    name = name:gsub("%.[Rr][Pp][Pp]$", "")
    id = full_path:lower()
  else
    name = "Untitled Project"
    id = "unsaved_" .. tostring(proj)
  end

  return id, clean(name)
end

local function get_session_elapsed(session, now)
  if not session then return 0 end
  now = now or reaper.time_precise()
  if session.is_paused then
    return session.accumulated_active
  else
    return session.accumulated_active + (now - session.last_resume_precise)
  end
end

--------------------------------------------------
-- LOAD EXISTING HISTORY & SESSION LOGS
--------------------------------------------------

local function load_data()
  local f = io.open(file_path, "r")
  if not f then return end

  for line in f:lines() do
    local guid, name, date_start, time_start,
          date_end, time_end, duration =
      line:match(
        "^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([%d%.]+)$"
      )

    if guid and duration then
      if not projects[guid] then
        projects[guid] = { name = name, seconds = 0 }
      end
      projects[guid].name = name
      projects[guid].seconds = projects[guid].seconds + tonumber(duration)
    end
  end

  f:close()
end

local function get_project_logs(target_guid)
  local logs = {}
  local f = io.open(file_path, "r")
  if f then
    for line in f:lines() do
      local guid, name, date_start, time_start,
            date_end, time_end, duration =
        line:match(
          "^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([%d%.]+)$"
        )

      if guid == target_guid and duration then
        logs[#logs + 1] = {
          date_start = date_start,
          time_start = time_start,
          date_end = date_end,
          time_end = time_end,
          duration = tonumber(duration),
          is_current = false
        }
      end
    end
    f:close()
  end

  if current_session and current_session.guid == target_guid then
    logs[#logs + 1] = {
      date_start = current_session.date_start,
      time_start = current_session.time_start,
      date_end = "",
      time_end = current_session.is_paused and "Paused" or "Active",
      duration = get_session_elapsed(current_session),
      is_current = true
    }
  end

  return logs
end

--------------------------------------------------
-- SAVE RECORD TO FILE
--------------------------------------------------

local function save_record(session, end_epoch, end_precise)
  if not session then return end

  local duration = math.max(0, get_session_elapsed(session, end_precise))
  local date_end = os.date("%d/%m/%Y", end_epoch)
  local time_end = os.date("%H:%M:%S", end_epoch)

  local f = io.open(file_path, "a")
  if not f then
    reaper.ShowMessageBox(
      "Could not save history:\n" .. file_path,
      "Reaper Brasil", 0
    )
    return
  end

  f:seek("end")
  if f:seek() == 0 then
    f:write(
      "GUID\tProject\tStart_Date\tStart_Time\t" ..
      "End_Date\tEnd_Time\tDuration_Seconds\n"
    )
  end

  f:write(string.format(
    "%s\t%s\t%s\t%s\t%s\t%s\t%.2f\n",
    clean(session.guid),
    clean(session.name),
    session.date_start,
    session.time_start,
    date_end,
    time_end,
    duration
  ))

  f:close()

  if not projects[session.guid] then
    projects[session.guid] = { name = session.name, seconds = 0 }
  end

  projects[session.guid].name = session.name
  projects[session.guid].seconds = projects[session.guid].seconds + duration
end

--------------------------------------------------
-- MIGRATE UNSAVED PROJECT WHEN SAVED FOR FIRST TIME
--------------------------------------------------

local function migrate_unsaved_project(old_guid, new_guid, new_name)
  -- Atualiza registros no arquivo TSV caso ja existam blocos salvos desse Untitled Project
  local f = io.open(file_path, "r")
  if f then
    local updated_lines = {}
    local changed = false

    for line in f:lines() do
      local guid, name, date_start, time_start,
            date_end, time_end, duration =
        line:match(
          "^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([%d%.]+)$"
        )

      if guid == old_guid and duration then
        updated_lines[#updated_lines + 1] = string.format(
          "%s\t%s\t%s\t%s\t%s\t%s\t%s",
          clean(new_guid),
          clean(new_name),
          date_start,
          time_start,
          date_end,
          time_end,
          duration
        )
        changed = true
      else
        updated_lines[#updated_lines + 1] = line
      end
    end
    f:close()

    if changed then
      local fw = io.open(file_path, "w")
      if fw then
        for _, line in ipairs(updated_lines) do
          fw:write(line .. "\n")
        end
        fw:close()
      end
    end
  end

  -- Transfere tempo acumulado na memoria para o novo projeto e remove o antigo
  if projects[old_guid] then
    if not projects[new_guid] then
      projects[new_guid] = { name = new_name, seconds = 0 }
    end
    projects[new_guid].name = new_name
    projects[new_guid].seconds = projects[new_guid].seconds + projects[old_guid].seconds
    projects[old_guid] = nil
  end

  -- Se a janela de Log estava aberta para esse projeto, atualiza o alvo
  if log_target_guid == old_guid then
    log_target_guid = new_guid
    log_target_name = new_name
  end
end

--------------------------------------------------
-- SESSION CONTROL, PAUSE, RESET & DELETION
--------------------------------------------------

local function start_session(proj, full_path, now)
  local guid, name = get_project_info(proj, full_path)
  local epoch = os.time()

  current_session = {
    proj = proj,
    guid = guid,
    name = name,
    start_epoch = epoch,
    last_resume_precise = now,
    accumulated_active = 0,
    is_paused = false,
    date_start = os.date("%d/%m/%Y", epoch),
    time_start = os.date("%H:%M:%S", epoch)
  }

  current_name = name
end

local function toggle_pause()
  if not current_session then return end
  local now = reaper.time_precise()

  if current_session.is_paused then
    current_session.last_resume_precise = now
    current_session.is_paused = false
  else
    current_session.accumulated_active = current_session.accumulated_active + (now - current_session.last_resume_precise)
    current_session.is_paused = true
  end
end

local function reset_current_session()
  if not current_session then return end
  local now = reaper.time_precise()
  local epoch = os.time()

  current_session.start_epoch = epoch
  current_session.last_resume_precise = now
  current_session.accumulated_active = 0
  current_session.date_start = os.date("%d/%m/%Y", epoch)
  current_session.time_start = os.date("%H:%M:%S", epoch)
end

local function finish_session(now)
  if not current_session then return end
  save_record(current_session, os.time(), now)
  current_session = nil
end

local function delete_project_history(target_guid)
  local kept_lines = {}
  local f = io.open(file_path, "r")
  if f then
    for line in f:lines() do
      local guid = line:match("^([^\t]*)")
      if guid ~= target_guid then
        kept_lines[#kept_lines + 1] = line
      end
    end
    f:close()

    local fw = io.open(file_path, "w")
    if fw then
      for _, line in ipairs(kept_lines) do
        fw:write(line .. "\n")
      end
      fw:close()
    end
  end

  projects[target_guid] = nil

  if current_session and current_session.guid == target_guid then
    reset_current_session()
  end
end

local function execute_reset()
  local f = io.open(file_path, "w")
  if f then
    f:close()
  else
    reaper.ShowMessageBox(
      "Could not clear file:\n" .. file_path,
      "Reaper Brasil", 0
    )
    return
  end

  projects = {}
  current_session = nil

  local proj, full_path = reaper.EnumProjects(-1)
  if proj then
    start_session(proj, full_path, reaper.time_precise())
  else
    current_name = "No active project"
  end
end

--------------------------------------------------
-- VISUAL STYLE (REAPER BRASIL THEME)
--------------------------------------------------

local function push_theme()
  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowPadding(), 18, 16)
  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameRounding(), 6)
  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_ChildRounding(), 8)
  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_PopupRounding(), 8)
  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_ItemSpacing(), 10, 8)

  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_WindowBg(), 0x16181DFF)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ChildBg(), 0x1F2229FF)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_PopupBg(), 0x1F2229FF)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Border(), 0x2E333DFF)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_TableHeaderBg(), 0x262A33FF)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_TableRowBg(), 0x1A1D24FF)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_TableRowBgAlt(), 0x20242CFF)
end

local function pop_theme()
  reaper.ImGui_PopStyleColor(ctx, 7)
  reaper.ImGui_PopStyleVar(ctx, 5)
end

--------------------------------------------------
-- DRAW REAIMGUI INTERFACE
--------------------------------------------------

local function draw_ui()
  push_theme()
  reaper.ImGui_PushFont(ctx, font_main)

  reaper.ImGui_SetNextWindowSizeConstraints(ctx, 410, 395, 1200, 1200)
  reaper.ImGui_SetNextWindowSize(ctx, 520, 465, reaper.ImGui_Cond_FirstUseEver())
  local visible, open = reaper.ImGui_Begin(ctx, 'ReaTimer by Reaper Brasil v1.2', true, reaper.ImGui_WindowFlags_NoScrollbar())

  if visible then
    -- HEADER
    reaper.ImGui_PushFont(ctx, font_title)
    reaper.ImGui_TextColored(ctx, 0xFFFFFFFF, "REATIMER")
    reaper.ImGui_PopFont(ctx)

    reaper.ImGui_Spacing(ctx)

    -- ACTIVE PROJECT CARD
    local card_flags = reaper.ImGui_WindowFlags_NoScrollbar() | reaper.ImGui_WindowFlags_NoScrollWithMouse()
    if reaper.ImGui_BeginChild(ctx, "ActiveCard", 0, 126, reaper.ImGui_ChildFlags_Border(), card_flags) then
      if current_session and current_session.is_paused then
        reaper.ImGui_TextColored(ctx, 0xF2B84BFF, "ACTIVE PROJECT (PAUSED)")
      else
        reaper.ImGui_TextColored(ctx, 0x8B949EFF, "ACTIVE PROJECT")
      end

      -- Project Name + RESET & PAUSE / RESUME buttons on the same line
      reaper.ImGui_PushFont(ctx, font_title)
      reaper.ImGui_TextColored(ctx, 0x4CE87AFF, current_name)
      reaper.ImGui_PopFont(ctx)

      if current_session then
        reaper.ImGui_SameLine(ctx)
        local card_avail_w = reaper.ImGui_GetContentRegionAvail(ctx)
        local reset_btn_w = 72
        local pause_btn_w = 90
        local gap_w = 8
        local total_btns_w = reset_btn_w + gap_w + pause_btn_w

        reaper.ImGui_SetCursorPosX(ctx, reaper.ImGui_GetCursorPosX(ctx) + card_avail_w - total_btns_w)

        -- RESET button
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x353B47FF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x495161FF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x262B33FF)
        if reaper.ImGui_Button(ctx, "RESET", reset_btn_w, 24) then
          reset_current_session()
        end
        if reaper.ImGui_IsItemHovered(ctx) then
          reaper.ImGui_SetTooltip(ctx, "Reset current session timer")
        end
        reaper.ImGui_PopStyleColor(ctx, 3)

        -- PAUSE / RESUME button
        reaper.ImGui_SameLine(ctx, 0, gap_w)
        if current_session.is_paused then
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x267A44FF)
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x329E58FF)
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x1D5E34FF)
          if reaper.ImGui_Button(ctx, "RESUME", pause_btn_w, 24) then
            toggle_pause()
          end
          reaper.ImGui_PopStyleColor(ctx, 3)
        else
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0xB58222FF)
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0xD99D2BFF)
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x8F6519FF)
          if reaper.ImGui_Button(ctx, "PAUSE", pause_btn_w, 24) then
            toggle_pause()
          end
          reaper.ImGui_PopStyleColor(ctx, 3)
        end
      end

      if current_session then
        local elapsed = get_session_elapsed(current_session)
        local timer_color = current_session.is_paused and 0xF2B84BFF or 0xFFFFFFFF

        reaper.ImGui_PushFont(ctx, font_timer)
        reaper.ImGui_TextColored(ctx, timer_color, format_time(elapsed))
        reaper.ImGui_PopFont(ctx)

        reaper.ImGui_SameLine(ctx)
        reaper.ImGui_SetCursorPosY(ctx, reaper.ImGui_GetCursorPosY(ctx) + 14)
        reaper.ImGui_TextColored(
          ctx, 0x8B949EFF,
          "  |  Started: " .. current_session.date_start .. " at " .. current_session.time_start
        )
      else
        reaper.ImGui_PushFont(ctx, font_timer)
        reaper.ImGui_TextColored(ctx, 0x555B66FF, "00:00:00")
        reaper.ImGui_PopFont(ctx)
      end

      reaper.ImGui_EndChild(ctx)
    end

    reaper.ImGui_Spacing(ctx)

    -- SECTION HEADER + CLEAR HISTORY BUTTON
    reaper.ImGui_AlignTextToFramePadding(ctx)
    reaper.ImGui_TextColored(ctx, 0xC9D1D9FF, "TOTAL ACCUMULATED TIME PER PROJECT")

    reaper.ImGui_SameLine(ctx)
    local avail_w = reaper.ImGui_GetContentRegionAvail(ctx)
    local btn_w = 115
    reaper.ImGui_SetCursorPosX(ctx, reaper.ImGui_GetCursorPosX(ctx) + avail_w - btn_w)

    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x8F2424FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0xB83232FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x6E1919FF)
    if reaper.ImGui_Button(ctx, "Clear History", btn_w, 24) then
      open_reset_popup = true
    end
    reaper.ImGui_PopStyleColor(ctx, 3)

    -- PREPARE SORTED LIST
    local sorted = {}
    for guid, p in pairs(projects) do
      sorted[#sorted + 1] = {
        guid = guid,
        name = p.name,
        seconds = p.seconds
      }
    end

    if current_session then
      local current_elapsed = get_session_elapsed(current_session)
      local found = false
      for _, p in ipairs(sorted) do
        if p.guid == current_session.guid then
          p.seconds = p.seconds + current_elapsed
          found = true
          break
        end
      end
      if not found then
        sorted[#sorted + 1] = {
          guid = current_session.guid,
          name = current_session.name,
          seconds = current_elapsed
        }
      end
    end

    table.sort(sorted, function(a, b) return a.seconds > b.seconds end)

    -- SCROLLABLE TABLE (Always leaves room for the footer line below)
    local _, avail_h = reaper.ImGui_GetContentRegionAvail(ctx)
    local footer_reserve = reaper.ImGui_GetTextLineHeightWithSpacing(ctx) + 10
    local table_h = math.max(85, avail_h - footer_reserve)

    local table_flags = reaper.ImGui_TableFlags_RowBg() |
                        reaper.ImGui_TableFlags_BordersOuter() |
                        reaper.ImGui_TableFlags_ScrollY()

    if reaper.ImGui_BeginTable(ctx, "ProjectsTable", 3, table_flags, 0, table_h) then
      reaper.ImGui_TableSetupScrollFreeze(ctx, 0, 1)
      reaper.ImGui_TableSetupColumn(ctx, "Project", reaper.ImGui_TableColumnFlags_WidthStretch())
      reaper.ImGui_TableSetupColumn(ctx, "Total Time", reaper.ImGui_TableColumnFlags_WidthFixed(), 90)
      reaper.ImGui_TableSetupColumn(ctx, "##Actions", reaper.ImGui_TableColumnFlags_WidthFixed(), 62)
      reaper.ImGui_TableHeadersRow(ctx)

      local guid_to_delete = nil

      for i, p in ipairs(sorted) do
        reaper.ImGui_TableNextRow(ctx)

        -- Column 1: Project Name
        reaper.ImGui_TableNextColumn(ctx)
        local is_active = current_session and (p.guid == current_session.guid)
        if is_active then
          reaper.ImGui_TextColored(ctx, 0x4CE87AFF, p.name)
        else
          reaper.ImGui_Text(ctx, p.name)
        end

        -- Column 2: Formatted Time
        reaper.ImGui_TableNextColumn(ctx)
        if is_active then
          reaper.ImGui_TextColored(ctx, 0x4CE87AFF, format_time(p.seconds))
        else
          reaper.ImGui_Text(ctx, format_time(p.seconds))
        end

        -- Column 3: Individual X button + Log button
        reaper.ImGui_TableNextColumn(ctx)
        reaper.ImGui_PushID(ctx, i)

        -- X Button
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x00000000)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x8F2424FF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x6E1919FF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0xE86A6AFF)

        if reaper.ImGui_SmallButton(ctx, "X") then
          guid_to_delete = p.guid
        end
        if reaper.ImGui_IsItemHovered(ctx) then
          reaper.ImGui_SetTooltip(ctx, "Delete this project's record")
        end
        reaper.ImGui_PopStyleColor(ctx, 4)

        -- Log Button next to X
        reaper.ImGui_SameLine(ctx, 0, 6)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x262A33FF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x3A4150FF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x1E222AFF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0x8AB4F8FF)

        if reaper.ImGui_SmallButton(ctx, "Log") then
          log_target_guid = p.guid
          log_target_name = p.name
          open_log_popup = true
        end
        if reaper.ImGui_IsItemHovered(ctx) then
          reaper.ImGui_SetTooltip(ctx, "View session log")
        end
        reaper.ImGui_PopStyleColor(ctx, 4)

        reaper.ImGui_PopID(ctx)
      end

      if guid_to_delete then
        delete_project_history(guid_to_delete)
      end

      reaper.ImGui_EndTable(ctx)
    end

    -- FOOTER WITH FILE PATH (Always visible at bottom)
    reaper.ImGui_TextDisabled(ctx, "File: " .. FILE_NAME)
    if reaper.ImGui_IsItemHovered(ctx) then
      reaper.ImGui_SetTooltip(ctx, file_path)
    end

    -- CONFIRMATION MODAL POPUP (CLEAR ALL)
    if open_reset_popup then
      reaper.ImGui_OpenPopup(ctx, "Confirm Clear")
      open_reset_popup = false
    end

    local center_x, center_y = reaper.ImGui_Viewport_GetCenter(reaper.ImGui_GetWindowViewport(ctx))
    reaper.ImGui_SetNextWindowPos(ctx, center_x, center_y, reaper.ImGui_Cond_Appearing(), 0.5, 0.5)

    if reaper.ImGui_BeginPopupModal(ctx, "Confirm Clear", nil, reaper.ImGui_WindowFlags_AlwaysAutoResize()) then
      reaper.ImGui_Text(ctx, "Are you sure you want to delete ALL saved history?")
      reaper.ImGui_TextColored(ctx, 0xE86A6AFF, "This will reset the current timer and cannot be undone.")
      reaper.ImGui_Spacing(ctx)
      reaper.ImGui_Separator(ctx)
      reaper.ImGui_Spacing(ctx)

      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x9E2A2BFF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0xC43739FF)
      if reaper.ImGui_Button(ctx, "Yes, clear all", 130, 28) then
        execute_reset()
        reaper.ImGui_CloseCurrentPopup(ctx)
      end
      reaper.ImGui_PopStyleColor(ctx, 2)

      reaper.ImGui_SameLine(ctx)
      if reaper.ImGui_Button(ctx, "Cancel", 110, 28) then
        reaper.ImGui_CloseCurrentPopup(ctx)
      end

      reaper.ImGui_EndPopup(ctx)
    end

    -- SESSION LOG MODAL POPUP
    if open_log_popup then
      reaper.ImGui_OpenPopup(ctx, "Session Log")
      open_log_popup = false
    end

    reaper.ImGui_SetNextWindowPos(ctx, center_x, center_y, reaper.ImGui_Cond_Appearing(), 0.5, 0.5)
    reaper.ImGui_SetNextWindowSizeConstraints(ctx, 410, 260, 1200, 1200)
    reaper.ImGui_SetNextWindowSize(ctx, 460, 320, reaper.ImGui_Cond_FirstUseEver())

    if reaper.ImGui_BeginPopupModal(ctx, "Session Log", nil, reaper.ImGui_WindowFlags_NoScrollbar()) then
      reaper.ImGui_TextColored(ctx, 0x4CE87AFF, log_target_name)
      reaper.ImGui_Spacing(ctx)

      local logs = get_project_logs(log_target_guid)
      local total_log_seconds = 0
      for _, entry in ipairs(logs) do
        total_log_seconds = total_log_seconds + entry.duration
      end

      local _, log_avail_h = reaper.ImGui_GetContentRegionAvail(ctx)
      local log_footer_space = reaper.ImGui_GetTextLineHeightWithSpacing(ctx) + 18
      local log_table_h = math.max(80, log_avail_h - log_footer_space)
      local log_flags = reaper.ImGui_TableFlags_RowBg() |
                        reaper.ImGui_TableFlags_BordersOuter() |
                        reaper.ImGui_TableFlags_ScrollY()

      if reaper.ImGui_BeginTable(ctx, "LogDetailsTable", 4, log_flags, 0, log_table_h) then
        reaper.ImGui_TableSetupScrollFreeze(ctx, 0, 1)
        reaper.ImGui_TableSetupColumn(ctx, "Date", reaper.ImGui_TableColumnFlags_WidthFixed(), 95)
        reaper.ImGui_TableSetupColumn(ctx, "Start", reaper.ImGui_TableColumnFlags_WidthFixed(), 80)
        reaper.ImGui_TableSetupColumn(ctx, "End", reaper.ImGui_TableColumnFlags_WidthFixed(), 80)
        reaper.ImGui_TableSetupColumn(ctx, "Duration", reaper.ImGui_TableColumnFlags_WidthStretch())
        reaper.ImGui_TableHeadersRow(ctx)

        for _, entry in ipairs(logs) do
          reaper.ImGui_TableNextRow(ctx)
          local row_color = entry.is_current and 0x4CE87AFF or 0xFFFFFFFF

          reaper.ImGui_TableNextColumn(ctx)
          reaper.ImGui_TextColored(ctx, row_color, entry.date_start)

          reaper.ImGui_TableNextColumn(ctx)
          reaper.ImGui_TextColored(ctx, row_color, entry.time_start)

          reaper.ImGui_TableNextColumn(ctx)
          reaper.ImGui_TextColored(ctx, row_color, entry.time_end)

          reaper.ImGui_TableNextColumn(ctx)
          reaper.ImGui_TextColored(ctx, row_color, format_time(entry.duration))
        end

        reaper.ImGui_EndTable(ctx)
      end

      reaper.ImGui_Spacing(ctx)
      reaper.ImGui_AlignTextToFramePadding(ctx)
      reaper.ImGui_TextColored(
        ctx, 0xC9D1D9FF,
        string.format("Entries: %d  |  Total: %s", #logs, format_time(total_log_seconds))
      )

      reaper.ImGui_SameLine(ctx)
      local close_w = 90
      local rem_w = reaper.ImGui_GetContentRegionAvail(ctx)
      reaper.ImGui_SetCursorPosX(ctx, reaper.ImGui_GetCursorPosX(ctx) + rem_w - close_w)
      if reaper.ImGui_Button(ctx, "Close", close_w, 26) then
        reaper.ImGui_CloseCurrentPopup(ctx)
      end

      reaper.ImGui_EndPopup(ctx)
    end

    reaper.ImGui_End(ctx)
  end

  reaper.ImGui_PopFont(ctx)
  pop_theme()

  return open
end

--------------------------------------------------
-- SHUTDOWN SCRIPT
--------------------------------------------------

local function shutdown()
  if closed then return end
  closed = true
  finish_session(reaper.time_precise())
end

reaper.atexit(shutdown)

--------------------------------------------------
-- MAIN LOOP
--------------------------------------------------

local function loop()
  if closed then return end

  local now = reaper.time_precise()
  local proj, full_path = reaper.EnumProjects(-1)

  if proj then
    local guid, name = get_project_info(proj, full_path)

    if not current_session then
      start_session(proj, full_path, now)
    elseif current_session.proj == proj and current_session.guid:match("^unsaved_") and not guid:match("^unsaved_") then
      -- Mesma aba que era Untitled Project foi salva pela primeira vez: migra e continua contando
      local old_guid = current_session.guid
      migrate_unsaved_project(old_guid, guid, name)
      current_session.guid = guid
      current_session.name = name
      current_name = name
    elseif current_session.guid ~= guid then
      finish_session(now)
      start_session(proj, full_path, now)
    else
      current_name = name
      current_session.name = name
    end
  else
    finish_session(now)
    current_name = "No active project"
  end

  local keep_open = draw_ui()

  if not keep_open then
    shutdown()
    return
  end

  reaper.defer(loop)
end

--------------------------------------------------
-- INITIALIZATION
--------------------------------------------------

load_data()

local proj, full_path = reaper.EnumProjects(-1)
if proj then
  start_session(proj, full_path, reaper.time_precise())
end

loop()

