--[[
  ReaTimer by Reaper Brasil
  Version 1.4 (ReaImGui Interface)

  Logs each work session separately.
- Detects tab switching
- Records start and end times
- Calculates duration of each period
- Accumulates total time per project
- Saves history to a TSV file
- Exports and opens session log as PDF in the project folder
- Minimizes into a compact full-area draggable pill in the top-right corner of REAPER
- Option to Load on REAPER startup safely via __startup.lua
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

-- Capture current script action context for startup registration
local _, _, _, script_cmd_id = reaper.get_action_context()

local FILE_NAME = "ReaTimer.tsv"
local file_path = reaper.GetResourcePath() .. "/" .. FILE_NAME

local STARTUP_TAG_BEGIN = "-- [REATIMER_STARTUP_BEGIN]"
local STARTUP_TAG_END   = "-- [REATIMER_STARTUP_END]"

local projects = {}
local current_session = nil
local closed = false
local current_name = "No active project"
local open_reset_popup = false
local open_log_popup = false
local log_target_guid = nil
local log_target_name = ""
local pdf_status_msg = ""
local pdf_status_path = ""
local pdf_status_is_error = false
local is_minimized = false
local expand_next_frame = false
local load_on_startup = false

-- Pill drag/click state
local pill_pressing = false
local pill_dragging = false
local pill_mouse_start_x = 0
local pill_mouse_start_y = 0
local pill_win_start_x = 0
local pill_win_start_y = 0
local pill_custom_x = nil
local pill_custom_y = nil

-- ReaImGui context initialization
local ctx = reaper.ImGui_CreateContext('Session Timer - Reaper Brasil')
local font_main  = reaper.ImGui_CreateFont('sans-serif', 15)
local font_title = reaper.ImGui_CreateFont('sans-serif', 20, reaper.ImGui_FontFlags_Bold())
local font_timer = reaper.ImGui_CreateFont('monospace', 34, reaper.ImGui_FontFlags_Bold())
local font_pill  = reaper.ImGui_CreateFont('sans-serif', 13, reaper.ImGui_FontFlags_Bold())

reaper.ImGui_Attach(ctx, font_main)
reaper.ImGui_Attach(ctx, font_title)
reaper.ImGui_Attach(ctx, font_timer)
reaper.ImGui_Attach(ctx, font_pill)

--------------------------------------------------
-- STARTUP (__startup.lua) MANAGEMENT
--------------------------------------------------

local function get_startup_file_path()
  local sep = package.config:sub(1, 1)
  local scripts_dir = reaper.GetResourcePath() .. sep .. "Scripts"
  return scripts_dir, scripts_dir .. sep .. "__startup.lua"
end

local function get_persistent_command_id()
  if not script_cmd_id or script_cmd_id == 0 then
    return nil
  end
  local named = reaper.ReverseNamedCommandLookup(script_cmd_id)
  if named and named ~= "" then
    if not named:match("^_") then
      return "_" .. named
    end
    return named
  end
  return tostring(script_cmd_id)
end

local function is_registered_in_startup()
  local _, startup_path = get_startup_file_path()
  local f = io.open(startup_path, "r")
  if not f then return false end
  local content = f:read("*a")
  f:close()

  local s_idx = content:find(STARTUP_TAG_BEGIN, 1, true)
  local e_idx = content:find(STARTUP_TAG_END, 1, true)
  return (s_idx ~= nil and e_idx ~= nil and e_idx > s_idx)
end

local function set_load_on_startup(enable)
  local scripts_dir, startup_path = get_startup_file_path()
  reaper.RecursiveCreateDirectory(scripts_dir, 0)

  local existing_content = ""
  local f_in = io.open(startup_path, "r")
  if f_in then
    existing_content = f_in:read("*a")
    f_in:close()
  end

  local s_idx = existing_content:find(STARTUP_TAG_BEGIN, 1, true)
  local _, e_end = existing_content:find(STARTUP_TAG_END, 1, true)

  if not enable then
    if s_idx and e_end and e_end > s_idx then
      local before = existing_content:sub(1, s_idx - 1)
      local after  = existing_content:sub(e_end + 1)
      -- Clean up extra blank lines around the removed block without touching surrounding code
      before = before:gsub("[\r\n]+$", "")
      after  = after:gsub("^[\r\n]+", "")

      local final_content = ""
      if before ~= "" and after ~= "" then
        final_content = before .. "\n\n" .. after .. "\n"
      elseif before ~= "" then
        final_content = before .. "\n"
      elseif after ~= "" then
        final_content = after .. "\n"
      end

      local f_out = io.open(startup_path, "w")
      if f_out then
        f_out:write(final_content)
        f_out:close()
      end
    end
    return true
  end

  -- Enable: build self-contained block with persistent action ID
  local cmd_str = get_persistent_command_id()
  if not cmd_str then
    return false
  end

  local block = table.concat({
    STARTUP_TAG_BEGIN,
    "-- Auto-generated by ReaTimer (Reaper Brasil). Do not edit inside these tags.",
    "do",
    string.format('  local cmd_id = reaper.NamedCommandLookup("%s")', cmd_str),
    "  if cmd_id > 0 then",
    "    reaper.Main_OnCommand(cmd_id, 0)",
    "  end",
    "end",
    STARTUP_TAG_END
  }, "\n")

  local final_content = ""
  if s_idx and e_end and e_end > s_idx then
    local before = existing_content:sub(1, s_idx - 1)
    local after  = existing_content:sub(e_end + 1)
    final_content = before .. block .. after
  else
    if existing_content ~= "" then
      if not existing_content:match("\n$") then
        existing_content = existing_content .. "\n\n"
      elseif not existing_content:match("\n\n$") then
        existing_content = existing_content .. "\n"
      end
    end
    final_content = existing_content .. block .. "\n"
  end

  local f_out = io.open(startup_path, "w")
  if not f_out then
    return false
  end
  f_out:write(final_content)
  f_out:close()
  return true
end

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

local function get_active_project_total_seconds()
  if not current_session then return 0 end
  local saved = (projects[current_session.guid] and projects[current_session.guid].seconds) or 0
  return saved + get_session_elapsed(current_session)
end

local function open_file_in_os(target_path)
  if reaper.CF_ShellExecute then
    reaper.CF_ShellExecute(target_path)
    return
  end

  local os_name = reaper.GetOS()
  if os_name:match("Win") then
    local win_path = target_path:gsub("/", "\\")
    os.execute(string.format('start "" "%s"', win_path))
  elseif os_name:match("OSX") or os_name:match("macOS") then
    os.execute(string.format('open "%s" &', target_path))
  else
    os.execute(string.format('xdg-open "%s" &', target_path))
  end
end

--------------------------------------------------
-- PURE LUA PDF GENERATOR FOR SESSION LOG
--------------------------------------------------

local function pdf_escape_text(str)
  str = tostring(str or "")
  local utf8_to_latin1 = {
    ["á"] = "\225", ["à"] = "\224", ["â"] = "\226", ["ã"] = "\227", ["ä"] = "\228",
    ["Á"] = "\193", ["À"] = "\192", ["Â"] = "\194", ["Ã"] = "\195", ["Ä"] = "\196",
    ["é"] = "\233", ["è"] = "\232", ["ê"] = "\234", ["ë"] = "\235",
    ["É"] = "\201", ["È"] = "\200", ["Ê"] = "\202", ["Ë"] = "\203",
    ["í"] = "\237", ["ì"] = "\236", ["î"] = "\238", ["ï"] = "\239",
    ["Í"] = "\205", ["Ì"] = "\204", ["Î"] = "\206", ["Ï"] = "\207",
    ["ó"] = "\243", ["ò"] = "\242", ["ô"] = "\244", ["õ"] = "\245", ["ö"] = "\246",
    ["Ó"] = "\211", ["Ò"] = "\210", ["Ô"] = "\212", ["Õ"] = "\213", ["Ö"] = "\214",
    ["ú"] = "\250", ["ù"] = "\249", ["û"] = "\251", ["ü"] = "\252",
    ["Ú"] = "\218", ["Ù"] = "\217", ["Û"] = "\219", ["Ü"] = "\220",
    ["ç"] = "\231", ["Ç"] = "\199", ["ñ"] = "\241", ["Ñ"] = "\209",
    ["–"] = "-", ["—"] = "-"
  }
  str = str:gsub("[\194-\244][\128-\191]+", function(seq)
    return utf8_to_latin1[seq] or "?"
  end)
  str = str:gsub("\\", "\\\\"):gsub("%(", "\\("):gsub("%)", "\\)")
  return str
end

local function resolve_project_folder(target_guid)
  local idx = 0
  while true do
    local p, p_path = reaper.EnumProjects(idx)
    if not p then break end
    if p_path and p_path ~= "" and p_path:lower() == target_guid then
      local dir = p_path:match("^(.*)[/\\][^/\\]+$")
      if dir and dir ~= "" then
        return dir, p_path:match("[/\\]") or "/"
      end
    end
    idx = idx + 1
  end

  if target_guid and not target_guid:match("^unsaved_") then
    local dir = target_guid:match("^(.*)[/\\][^/\\]+$")
    if dir and dir ~= "" then
      return dir, target_guid:match("[/\\]") or "/"
    end
  end

  return reaper.GetResourcePath(), "/"
end

local function export_log_to_pdf(target_guid, project_name, logs, total_seconds)
  local folder, sep = resolve_project_folder(target_guid)
  local safe_filename = (project_name ~= "" and project_name or "Project"):gsub('[\\/:*?"<>|]', "_")
  local out_path = folder .. sep .. safe_filename .. " - Session Log.pdf"

  local page_w, page_h = 595, 842
  local margin_x = 50
  local top_y = 785
  local bottom_y = 65
  local pages_streams = {}
  local cur_ops = {}

  local function add_op(s)
    cur_ops[#cur_ops + 1] = s
  end

  local function draw_text(font_tag, size, x, y, text, r, g, b)
    r, g, b = r or 0.1, g or 0.1, b or 0.1
    add_op(string.format(
      "BT /%s %d Tf %.3f %.3f %.3f rg 1 0 0 1 %.2f %.2f Tm (%s) Tj ET",
      font_tag, size, r, g, b, x, y, pdf_escape_text(text)
    ))
  end

  local function draw_line(x1, y1, x2, y2, width, r, g, b)
    r, g, b = r or 0.8, g or 0.8, b or 0.8
    add_op(string.format(
      "%.2f w %.3f %.3f %.3f RG %.2f %.2f m %.2f %.2f l S",
      width or 0.5, r, g, b, x1, y1, x2, y2
    ))
  end

  local function draw_rect(x, y, w, h, r, g, b)
    add_op(string.format(
      "%.3f %.3f %.3f rg %.2f %.2f %.2f %.2f re f",
      r, g, b, x, y, w, h
    ))
  end

  local col_date_x  = margin_x + 8
  local col_start_x = margin_x + 135
  local col_end_x   = margin_x + 250
  local col_dur_x   = margin_x + 375

  local function draw_table_header(y)
    draw_rect(margin_x, y - 6, page_w - (margin_x * 2), 22, 0.15, 0.17, 0.21)
    draw_text("F2", 10, col_date_x,  y + 1, "DATE",     1, 1, 1)
    draw_text("F2", 10, col_start_x, y + 1, "START",    1, 1, 1)
    draw_text("F2", 10, col_end_x,   y + 1, "END",      1, 1, 1)
    draw_text("F2", 10, col_dur_x,   y + 1, "DURATION", 1, 1, 1)
    return y - 24
  end

  local function start_new_page(is_first)
    if #cur_ops > 0 then
      pages_streams[#pages_streams + 1] = table.concat(cur_ops, "\n")
      cur_ops = {}
    end

    local y = top_y
    if is_first then
      draw_text("F2", 18, margin_x, y, "REATIMER - SESSION LOG", 0.10, 0.12, 0.16)
      y = y - 22
      draw_text("F2", 13, margin_x, y, "Project: " .. project_name, 0.12, 0.48, 0.24)
      y = y - 16
      draw_text("F1", 9, margin_x, y, "Generated on " .. os.date("%d/%m/%Y at %H:%M:%S") .. "  |  Reaper Brasil", 0.42, 0.45, 0.50)
      y = y - 14
      draw_line(margin_x, y, page_w - margin_x, y, 1.0, 0.78, 0.80, 0.84)
      y = y - 26
    else
      draw_text("F1", 9, margin_x, y, "REATIMER - SESSION LOG  |  " .. project_name .. " (cont.)", 0.45, 0.48, 0.52)
      y = y - 20
    end

    return draw_table_header(y)
  end

  local y = start_new_page(true)

  for idx, entry in ipairs(logs) do
    if y < bottom_y + 30 then
      y = start_new_page(false)
    end

    if idx % 2 == 0 then
      draw_rect(margin_x, y - 5, page_w - (margin_x * 2), 19, 0.95, 0.96, 0.97)
    end

    local tr, tg, tb = 0.14, 0.16, 0.20
    if entry.is_current then
      tr, tg, tb = 0.10, 0.50, 0.24
    end

    draw_text("F1", 10, col_date_x,  y, entry.date_start, tr, tg, tb)
    draw_text("F1", 10, col_start_x, y, entry.time_start, tr, tg, tb)
    draw_text("F1", 10, col_end_x,   y, entry.time_end,   tr, tg, tb)
    draw_text("F3", 10, col_dur_x,   y, format_time(entry.duration), tr, tg, tb)

    draw_line(margin_x, y - 5, page_w - margin_x, y - 5, 0.3, 0.88, 0.90, 0.92)
    y = y - 20
  end

  if y < bottom_y + 25 then
    y = start_new_page(false)
  end
  y = y - 8
  draw_line(margin_x, y + 12, page_w - margin_x, y + 12, 1.0, 0.20, 0.22, 0.27)
  draw_text(
    "F2", 11, margin_x + 4, y - 4,
    string.format("Total Sessions: %d    |    Total Accumulated Time: %s", #logs, format_time(total_seconds)),
    0.10, 0.12, 0.16
  )

  if #cur_ops > 0 then
    pages_streams[#pages_streams + 1] = table.concat(cur_ops, "\n")
  end

  local objects = {}
  local function add_obj(content)
    objects[#objects + 1] = content
    return #objects
  end

  local catalog_id = add_obj("")
  local pages_id   = add_obj("")
  local font1_id   = add_obj("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
  local font2_id   = add_obj("<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>")
  local font3_id   = add_obj("<< /Type /Font /Subtype /Type1 /BaseFont /Courier-Bold /Encoding /WinAnsiEncoding >>")

  local page_ids = {}
  for p_idx, stream in ipairs(pages_streams) do
    local footer_op = string.format(
      "\nBT /F1 8 Tf 0.50 0.52 0.56 rg 1 0 0 1 %.2f 35.00 Tm (Page %d of %d) Tj ET",
      page_w - margin_x - 52, p_idx, #pages_streams
    )
    local full_stream = stream .. footer_op
    local content_id = add_obj(string.format("<< /Length %d >>\nstream\n%s\nendstream", #full_stream, full_stream))
    local page_id = add_obj(string.format(
      "<< /Type /Page /Parent %d 0 R /MediaBox [0 0 %d %d] /Resources << /Font << /F1 %d 0 R /F2 %d 0 R /F3 %d 0 R >> >> /Contents %d 0 R >>",
      pages_id, page_w, page_h, font1_id, font2_id, font3_id, content_id
    ))
    page_ids[#page_ids + 1] = page_id
  end

  local kids_refs = {}
  for _, pid in ipairs(page_ids) do
    kids_refs[#kids_refs + 1] = pid .. " 0 R"
  end

  objects[catalog_id] = string.format("<< /Type /Catalog /Pages %d 0 R >>", pages_id)
  objects[pages_id]   = string.format("<< /Type /Pages /Kids [ %s ] /Count %d >>", table.concat(kids_refs, " "), #page_ids)

  local pdf_parts = { "%PDF-1.4\n" }
  local offsets = {}
  local current_offset = #pdf_parts[1]

  for id, body in ipairs(objects) do
    offsets[id] = current_offset
    local chunk = string.format("%d 0 obj\n%s\nendobj\n", id, body)
    pdf_parts[#pdf_parts + 1] = chunk
    current_offset = current_offset + #chunk
  end

  local xref_offset = current_offset
  pdf_parts[#pdf_parts + 1] = string.format("xref\n0 %d\n0000000000 65535 f \n", #objects + 1)
  for id = 1, #objects do
    pdf_parts[#pdf_parts + 1] = string.format("%010d 00000 n \n", offsets[id])
  end

  pdf_parts[#pdf_parts + 1] = string.format(
    "trailer\n<< /Size %d /Root %d 0 R >>\nstartxref\n%d\n%%%%EOF\n",
    #objects + 1, catalog_id, xref_offset
  )

  local f = io.open(out_path, "wb")
  if not f then
    return false, out_path
  end
  f:write(table.concat(pdf_parts))
  f:close()

  open_file_in_os(out_path)
  return true, out_path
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

  if projects[old_guid] then
    if not projects[new_guid] then
      projects[new_guid] = { name = new_name, seconds = 0 }
    end
    projects[new_guid].name = new_name
    projects[new_guid].seconds = projects[new_guid].seconds + projects[old_guid].seconds
    projects[old_guid] = nil
  end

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
-- DRAW MINIMIZED TOP-RIGHT PILL
--------------------------------------------------

local function draw_minimized_pill()
  local total_sec = get_active_project_total_seconds()
  local is_paused = current_session and current_session.is_paused
  local label_text = "ReaTimer: " .. format_time(total_sec)

  reaper.ImGui_PushFont(ctx, font_pill)
  local text_w, text_h = reaper.ImGui_CalcTextSize(ctx, label_text)
  local dot_space = 14
  local pad_x = 12
  local pad_y = 5
  local pill_w = text_w + dot_space + (pad_x * 2)
  local pill_h = text_h + (pad_y * 2)

  local vp_x, vp_y = reaper.ImGui_Viewport_GetPos(reaper.ImGui_GetMainViewport(ctx))
  local vp_w, _    = reaper.ImGui_Viewport_GetSize(reaper.ImGui_GetMainViewport(ctx))

  if pill_custom_x == nil or pill_custom_y == nil then
    local right_offset = 435
    local top_offset = 4
    if reaper.GetOS():match("OSX") or reaper.GetOS():match("macOS") then
      right_offset = 410
      top_offset = 28
    end
    pill_custom_x = math.max(vp_x + 120, vp_x + vp_w - pill_w - right_offset)
    pill_custom_y = vp_y + top_offset
  end

  reaper.ImGui_SetNextWindowPos(ctx, pill_custom_x, pill_custom_y, reaper.ImGui_Cond_Always())
  reaper.ImGui_SetNextWindowSize(ctx, pill_w, pill_h, reaper.ImGui_Cond_Always())

  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowPadding(), 0, 0)
  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowRounding(), 6)
  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowBorderSize(), 1)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_WindowBg(), 0x16181DF2)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Border(), is_paused and 0xB58222FF or 0x329E58FF)

  local pill_flags = reaper.ImGui_WindowFlags_NoTitleBar() |
                     reaper.ImGui_WindowFlags_NoResize() |
                     reaper.ImGui_WindowFlags_NoMove() |
                     reaper.ImGui_WindowFlags_NoScrollbar() |
                     reaper.ImGui_WindowFlags_NoCollapse() |
                     reaper.ImGui_WindowFlags_NoDocking()

  local visible, open = reaper.ImGui_Begin(ctx, 'ReaTimer Mini', true, pill_flags)
  if visible then
    local win_x, win_y = reaper.ImGui_GetWindowPos(ctx)
    local is_hovered = reaper.ImGui_IsWindowHovered(ctx)
    local mouse_x, mouse_y = reaper.ImGui_GetMousePos(ctx)

    if is_hovered and reaper.ImGui_IsMouseClicked(ctx, 0) then
      pill_pressing = true
      pill_dragging = false
      pill_mouse_start_x = mouse_x
      pill_mouse_start_y = mouse_y
      pill_win_start_x = win_x
      pill_win_start_y = win_y
    end

    if pill_pressing then
      if reaper.ImGui_IsMouseDown(ctx, 0) then
        local dx = mouse_x - pill_mouse_start_x
        local dy = mouse_y - pill_mouse_start_y
        if not pill_dragging and (math.abs(dx) >= 4 or math.abs(dy) >= 4) then
          pill_dragging = true
        end
        if pill_dragging then
          pill_custom_x = pill_win_start_x + dx
          pill_custom_y = pill_win_start_y + dy
          win_x = pill_custom_x
          win_y = pill_custom_y
        end
      else
        local was_drag = pill_dragging
        pill_pressing = false
        pill_dragging = false
        if not was_drag and is_hovered then
          is_minimized = false
          expand_next_frame = true
        end
      end
    end

    if is_hovered or pill_pressing then
      reaper.ImGui_SetMouseCursor(ctx, pill_dragging and reaper.ImGui_MouseCursor_ResizeAll() or reaper.ImGui_MouseCursor_Hand())
      if not pill_pressing then
        reaper.ImGui_SetTooltip(ctx, current_name .. " — Click to restore or drag anywhere to move")
      end
    end

    local draw_list = reaper.ImGui_GetWindowDrawList(ctx)
    if is_hovered or pill_pressing then
      reaper.ImGui_DrawList_AddRectFilled(
        draw_list,
        win_x + 1,
        win_y + 1,
        win_x + pill_w - 1,
        win_y + pill_h - 1,
        0x262A33CC,
        5.0
      )
    end

    local dot_color = is_paused and 0xF2B84BFF or 0x4CE87AFF
    local txt_color = is_paused and 0xF2B84BFF or 0xFFFFFFFF

    reaper.ImGui_DrawList_AddCircleFilled(
      draw_list,
      win_x + pad_x + 4,
      win_y + (pill_h * 0.5),
      4.0,
      dot_color
    )
    reaper.ImGui_DrawList_AddText(
      draw_list,
      win_x + pad_x + dot_space,
      win_y + pad_y,
      txt_color,
      label_text
    )

    reaper.ImGui_End(ctx)
  end

  reaper.ImGui_PopStyleColor(ctx, 2)
  reaper.ImGui_PopStyleVar(ctx, 3)
  reaper.ImGui_PopFont(ctx)

  return open
end

--------------------------------------------------
-- DRAW REAIMGUI INTERFACE
--------------------------------------------------

local function draw_ui()
  if is_minimized then
    return draw_minimized_pill()
  end

  push_theme()
  reaper.ImGui_PushFont(ctx, font_main)

  if expand_next_frame then
    reaper.ImGui_SetNextWindowCollapsed(ctx, false, reaper.ImGui_Cond_Always())
    expand_next_frame = false
  end

  reaper.ImGui_SetNextWindowSizeConstraints(ctx, 410, 395, 1200, 1200)
  reaper.ImGui_SetNextWindowSize(ctx, 520, 465, reaper.ImGui_Cond_FirstUseEver())
  local visible, open = reaper.ImGui_Begin(ctx, 'ReaTimer by Reaper Brasil v1.4', true, reaper.ImGui_WindowFlags_NoScrollbar())

  if open and not visible then
    is_minimized = true
    pill_pressing = false
    pill_dragging = false
    reaper.ImGui_PopFont(ctx)
    pop_theme()
    return true
  end

  if visible then
    -- HEADER + LOAD ON REAPER STARTUP CHECKBOX
    reaper.ImGui_PushFont(ctx, font_title)
    reaper.ImGui_TextColored(ctx, 0xFFFFFFFF, "REATIMER")
    reaper.ImGui_PopFont(ctx)

    reaper.ImGui_SameLine(ctx)
    local chk_label = "Load on Reaper startup"
    local chk_text_w = reaper.ImGui_CalcTextSize(ctx, chk_label)
    local chk_total_w = chk_text_w + 26
    local hdr_avail_w = reaper.ImGui_GetContentRegionAvail(ctx)
    if hdr_avail_w > chk_total_w then
      reaper.ImGui_SetCursorPosX(ctx, reaper.ImGui_GetCursorPosX(ctx) + hdr_avail_w - chk_total_w)
    end

    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBg(), 0x262A33FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBgHovered(), 0x353B47FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBgActive(), 0x1F2229FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_CheckMark(), 0x4CE87AFF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0xC9D1D9FF)

    local changed, new_val = reaper.ImGui_Checkbox(ctx, chk_label, load_on_startup)
    if changed then
      if set_load_on_startup(new_val) then
        load_on_startup = new_val
      end
    end
    if reaper.ImGui_IsItemHovered(ctx) then
      reaper.ImGui_SetTooltip(ctx, "Automatically launch ReaTimer when REAPER starts (__startup.lua)")
    end
    reaper.ImGui_PopStyleColor(ctx, 5)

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

    -- PREPARE SORTED LIST (Active session always pinned at the top)
    local active_guid = current_session and current_session.guid or nil
    local sorted = {}
    for guid, p in pairs(projects) do
      sorted[#sorted + 1] = {
        guid = guid,
        name = p.name,
        seconds = p.seconds,
        is_active = (active_guid ~= nil and guid == active_guid)
      }
    end

    if current_session then
      local current_elapsed = get_session_elapsed(current_session)
      local found = false
      for _, p in ipairs(sorted) do
        if p.guid == current_session.guid then
          p.seconds = p.seconds + current_elapsed
          p.is_active = true
          found = true
          break
        end
      end
      if not found then
        sorted[#sorted + 1] = {
          guid = current_session.guid,
          name = current_session.name,
          seconds = current_elapsed,
          is_active = true
        }
      end
    end

    table.sort(sorted, function(a, b)
      if a.is_active ~= b.is_active then
        return a.is_active
      end
      return a.seconds > b.seconds
    end)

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
        if p.is_active then
          reaper.ImGui_TextColored(ctx, 0x4CE87AFF, p.name)
        else
          reaper.ImGui_Text(ctx, p.name)
        end

        -- Column 2: Formatted Time
        reaper.ImGui_TableNextColumn(ctx)
        if p.is_active then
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
          pdf_status_msg = ""
          pdf_status_path = ""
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
    reaper.ImGui_SetNextWindowSizeConstraints(ctx, 450, 260, 1200, 1200)
    reaper.ImGui_SetNextWindowSize(ctx, 490, 330, reaper.ImGui_Cond_FirstUseEver())

    if reaper.ImGui_BeginPopupModal(ctx, "Session Log", nil, reaper.ImGui_WindowFlags_NoScrollbar()) then
      reaper.ImGui_TextColored(ctx, 0x4CE87AFF, log_target_name)
      if pdf_status_msg ~= "" then
        reaper.ImGui_SameLine(ctx)
        local status_color = pdf_status_is_error and 0xE86A6AFF or 0x4CE87AFF
        reaper.ImGui_TextColored(ctx, status_color, "  |  " .. pdf_status_msg)
        if pdf_status_path ~= "" and reaper.ImGui_IsItemHovered(ctx) then
          reaper.ImGui_SetTooltip(ctx, pdf_status_path)
        end
      end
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
      local pdf_w = 72
      local close_w = 82
      local btn_gap = 8
      local rem_w = reaper.ImGui_GetContentRegionAvail(ctx)
      reaper.ImGui_SetCursorPosX(ctx, reaper.ImGui_GetCursorPosX(ctx) + rem_w - (pdf_w + btn_gap + close_w))

      -- PDF Button
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x267A44FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x329E58FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x1D5E34FF)
      if reaper.ImGui_Button(ctx, "PDF", pdf_w, 26) then
        local ok, saved_path = export_log_to_pdf(log_target_guid, log_target_name, logs, total_log_seconds)
        pdf_status_path = saved_path
        if ok then
          pdf_status_is_error = false
          pdf_status_msg = "PDF saved in project´s folder"
        else
          pdf_status_is_error = true
          pdf_status_msg = "Error saving PDF"
        end
      end
      if reaper.ImGui_IsItemHovered(ctx) then
        reaper.ImGui_SetTooltip(ctx, "Export and open log PDF")
      end
      reaper.ImGui_PopStyleColor(ctx, 3)

      -- Close Button
      reaper.ImGui_SameLine(ctx, 0, btn_gap)
      if reaper.ImGui_Button(ctx, "Close", close_w, 26) then
        pdf_status_msg = ""
        pdf_status_path = ""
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

load_on_startup = is_registered_in_startup()
load_data()

local proj, full_path = reaper.EnumProjects(-1)
if proj then
  start_session(proj, full_path, reaper.time_precise())
end

loop()
