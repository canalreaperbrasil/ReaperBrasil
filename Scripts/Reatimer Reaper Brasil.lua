--[[
  ReaTimer by Reaper Brasil
  Version 1.0.4 (ReaImGui Interface - PT/EN Bilingual)
-Quando não tiver o ReaImgui ele já pergunta e busca por ele
  Logs each work session separately.
- Modo de ociosidade aprimorado (piscando minimizado)
- Detects tab switching
- Records start and end times
- Calculates duration of each period
- Accumulates total time per project
- Saves history to a TSV file
- Exports and opens session log as PDF in the project folder (matches active PT/EN language)
- Minimizes into a compact full-area draggable pill with persistent viewport-clamped position
- Smart optional Idle Auto-Pause (5 / 10 / 15 min) with dead-time subtraction & auto-restore window
- Option to Load on REAPER startup safely via __startup.lua (starts minimized on REAPER boot)
- Exit confirmation prompt when clicking the window close (X) button
- Bulk delete prompt when deleting "Untitled Project" / "Projeto sem título" records
- Instant PT / EN language switcher
- Modern interface with ReaImGui

  Requirement: ReaImGui extension installed via ReaPack or Reaper Brasil Installer
]]

--------------------------------------------------
-- REAIMGUI CHECK AND LOADING
--------------------------------------------------
local res_path = reaper.GetResourcePath()
local imgui_paths = {
  res_path .. '/Scripts/ReaTeam Extensions/API/imgui.lua',
  res_path .. '/Scripts/imgui.lua',
  res_path .. '/UserPlugins/imgui.lua'
}

local imgui_path = nil
for _, path in ipairs(imgui_paths) do
  if reaper.file_exists(path) then
    imgui_path = path
    break
  end
end

local has_native_imgui = (reaper.ImGui_CreateContext ~= nil)
local has_builtin_imgui = (reaper.ImGui_GetBuiltinPath ~= nil)

if not has_native_imgui and not imgui_path and not has_builtin_imgui then
  if reaper.ReaPack_BrowsePackages then
    local choice = reaper.ShowMessageBox(
      "This script requires the ReaImGui extension.\n" ..
      "Este script requer a extensão ReaImGui.\n\n" ..
      "Open ReaPack now to install \"ReaImGui: ReaScript binding for Dear ImGui\"?\n" ..
      "Abrir o ReaPack agora para instalar o \"ReaImGui: ReaScript binding for Dear ImGui\"?",
      "Reaper Brasil - Missing Requirement / Requisito Ausente", 4 -- Yes / No
    )
    if choice == 6 then -- IDYES
      reaper.ReaPack_BrowsePackages("ReaImGui: ReaScript binding for Dear ImGui")
    end
  else
    reaper.ShowMessageBox(
      "This script requires the ReaImGui extension.\n" ..
      "Este script requer a extensão ReaImGui.\n\n" ..
      "Install via ReaPack (Extensions > ReaPack > Browse packages > ReaImGui) or the Reaper Brasil installer and restart REAPER.",
      "Reaper Brasil - Missing Requirement / Requisito Ausente", 0
    )
  end
  return
end

-- Load API version 0.9.3 shim if available; otherwise use native ReaImGui C++ API directly
local using_shim = false
if imgui_path then
  local ok = pcall(function()
    dofile(imgui_path)('0.9.3')
  end)
  if ok then
    using_shim = true
  end
elseif has_builtin_imgui then
  local ok = pcall(function()
    package.path = reaper.ImGui_GetBuiltinPath() .. '/?.lua;' .. package.path
    require 'imgui' '0.9.3'
  end)
  if ok then
    using_shim = true
  end
end

if not reaper.ImGui_CreateContext then
  reaper.ShowMessageBox(
    "Failed to initialize ReaImGui extension.\n" ..
    "Falha ao inicializar a extensão ReaImGui.\n\n" ..
    "Please restart REAPER or reinstall ReaImGui.",
    "Reaper Brasil - ReaImGui Error", 0
  )
  return
end

-- Capture current script action context for startup registration
local _, _, _, script_cmd_id = reaper.get_action_context()

local FILE_NAME = "ReaTimer.tsv"
local file_path = reaper.GetResourcePath() .. "/" .. FILE_NAME

local STARTUP_TAG_BEGIN = "-- [REATIMER_STARTUP_BEGIN]"
local STARTUP_TAG_END   = "-- [REATIMER_STARTUP_END]"

--------------------------------------------------
-- LOCALIZATION (PT / EN) & STATE VARIABLES
--------------------------------------------------

local current_lang = reaper.GetExtState("ReaperBrasil_ReaTimer", "language")
if current_lang ~= "PT" and current_lang ~= "EN" then
  current_lang = "EN"
end

local STRINGS = {
  EN = {
    no_active_project      = "No active project",
    untitled_project       = "Untitled Project",
    load_on_startup        = "Load on Reaper startup",
    load_on_startup_tip    = "Automatically launch ReaTimer when REAPER starts (__startup.lua)",
    lang_tip               = "Switch interface and PDF report language (Português / English)",
    active_project         = "ACTIVE PROJECT",
    active_project_paused  = "ACTIVE PROJECT (PAUSED)",
    active_project_idle    = "ACTIVE PROJECT (PAUSED - IDLE)",
    reset_btn              = "RESET",
    reset_btn_tip          = "Reset current session timer",
    pause_btn              = "PAUSE",
    resume_btn             = "RESUME",
    started_fmt            = "  |  Started: %s at %s",
    total_per_project      = "TOTAL ACCUMULATED TIME PER PROJECT",
    search_placeholder     = "Search projects...",
    clear_search_tip       = "Clear search",
    clear_history          = "Clear History",
    col_project            = "Project",
    col_total_time         = "Total Time",
    delete_record_tip      = "Delete this project's record",
    log_btn                = "Log",
    view_log_tip           = "View session log",
    file_label             = "File: ",
    idle_checkbox          = "Auto-pause idle",
    idle_checkbox_tip      = "Pause automatically if REAPER is stopped and no mouse/keyboard/project activity occurs",
    idle_cycle_tip         = "Click to switch idle timeout (5 / 10 / 15 min)",
    confirm_clear_title    = "Confirm Clear",
    confirm_clear_msg1     = "Are you sure you want to delete ALL saved history?",
    confirm_clear_msg2     = "This will reset the current timer and cannot be undone.",
    yes_clear_all              = "Yes, clear all",
    confirm_del_untitled_title = "Delete Untitled Projects",
    confirm_del_untitled_msg1  = "There are %d records named \"Untitled Project\".",
    confirm_del_untitled_msg2  = "Do you want to delete ALL \"Untitled Project\" records or only this one?",
    delete_all_untitled_btn    = "Delete all (%d)",
    delete_only_this_btn       = "Only this one",
    confirm_close_title    = "Close ReaTimer",
    confirm_close_msg1     = "Closing ReaTimer will exit the script and stop all session time tracking and logging.",
    confirm_close_tip      = "(Tip: To minimize into a floating timer pill instead, use the window collapse button.)",
    confirm_close_msg2     = "Are you sure you want to close the script anyway?",
    yes_close_script       = "Yes, close",
    cancel_btn             = "Cancel",
    session_log_title      = "Session Log",
    col_date               = "Date",
    col_start              = "Start",
    col_end                = "End",
    col_duration           = "Duration",
    status_paused          = "Paused",
    status_paused_idle     = "Paused (Idle)",
    status_active          = "Active",
    entries_total_fmt      = "Entries: %d  |  Total: %s",
    pdf_saved_msg          = "PDF saved in project's folder",
    pdf_error_msg          = "Error saving PDF",
    pdf_tip                = "Export and open log PDF",
    close_btn              = "Close",
    pill_tip_suffix        = " — Click to restore or drag anywhere to move",
    err_save_history       = "Could not save history:\n",
    err_clear_file         = "Could not clear file:\n",
    -- PDF Strings
    pdf_file_suffix        = " - Session Log.pdf",
    pdf_header_title       = "REATIMER - SESSION LOG",
    pdf_project_prefix     = "Project: ",
    pdf_generated_fmt      = "Generated on %s at %s  |  Reaper Brasil",
    pdf_cont_fmt           = "REATIMER - SESSION LOG  |  %s (cont.)",
    pdf_col_date           = "DATE",
    pdf_col_start          = "START",
    pdf_col_end            = "END",
    pdf_col_duration       = "DURATION",
    pdf_summary_fmt        = "Total Sessions: %d    |    Total Accumulated Time: %s",
    pdf_page_fmt           = "Page %d of %d"
  },
  PT = {
    no_active_project      = "Nenhum projeto ativo",
    untitled_project       = "Projeto sem título",
    load_on_startup        = "Iniciar com o Reaper",
    load_on_startup_tip    = "Abrir o ReaTimer automaticamente ao iniciar o REAPER (__startup.lua)",
    lang_tip               = "Alternar idioma da interface e do relatório PDF (Português / English)",
    active_project         = "PROJETO ATIVO",
    active_project_paused  = "PROJETO ATIVO (PAUSADO)",
    active_project_idle    = "PROJETO ATIVO (PAUSADO POR OCIOSIDADE)",
    reset_btn              = "ZERAR",
    reset_btn_tip          = "Zerar cronômetro da sessão atual",
    pause_btn              = "PAUSAR",
    resume_btn             = "RETOMAR",
    started_fmt            = "  |  Início: %s às %s",
    total_per_project      = "TEMPO TOTAL ACUMULADO POR PROJETO",
    search_placeholder     = "Buscar projetos...",
    clear_search_tip       = "Limpar busca",
    clear_history          = "Limpar Histórico",
    col_project            = "Projeto",
    col_total_time         = "Tempo Total",
    delete_record_tip      = "Excluir registro deste projeto",
    log_btn                = "Log",
    view_log_tip           = "Ver histórico de sessões",
    file_label             = "Arquivo: ",
    idle_checkbox          = "Pausa por ociosidade",
    idle_checkbox_tip      = "Pausar automaticamente se o REAPER estiver parado e sem atividade de mouse, teclado ou edição",
    idle_cycle_tip         = "Clique para alternar o tempo limite (5 / 10 / 15 min)",
    confirm_clear_title    = "Confirmar Limpeza",
    confirm_clear_msg1     = "Tem certeza que deseja apagar TODO o histórico salvo?",
    confirm_clear_msg2     = "Isso zerará o cronômetro atual e não poderá ser desfeito.",
    yes_clear_all              = "Sim, apagar tudo",
    confirm_del_untitled_title = "Excluir Projetos sem Título",
    confirm_del_untitled_msg1  = "Existem %d registros chamados \"Projeto sem título\".",
    confirm_del_untitled_msg2  = "Deseja apagar TODOS os registros sem título ou apenas este?",
    delete_all_untitled_btn    = "Apagar todos (%d)",
    delete_only_this_btn       = "Apenas este",
    confirm_close_title    = "Fechar ReaTimer",
    confirm_close_msg1     = "Fechar o ReaTimer encerrará o script e interromperá toda contagem e registro de tempo das sessões.",
    confirm_close_tip      = "(Dica: Para apenas minimizar em um mini-visor flutuante, use o botão de recolher da janela.)",
    confirm_close_msg2     = "Tem certeza que deseja fechar o script mesmo assim?",
    yes_close_script       = "Sim, fechar",
    cancel_btn             = "Cancelar",
    session_log_title      = "Histórico de Sessões",
    col_date               = "Data",
    col_start              = "Início",
    col_end                = "Fim",
    col_duration           = "Duração",
    status_paused          = "Pausado",
    status_paused_idle     = "Pausado (Ociosidade)",
    status_active          = "Ativo",
    entries_total_fmt      = "Sessões: %d  |  Total: %s",
    pdf_saved_msg          = "PDF salvo na pasta do projeto",
    pdf_error_msg          = "Erro ao salvar o PDF",
    pdf_tip                = "Exportar e abrir relatório em PDF",
    close_btn              = "Fechar",
    pill_tip_suffix        = " — Clique para restaurar ou arraste para mover",
    err_save_history       = "Não foi possível salvar o histórico:\n",
    err_clear_file         = "Não foi possível limpar o arquivo:\n",
    -- PDF Strings
    pdf_file_suffix        = " - Relatório de Sessões.pdf",
    pdf_header_title       = "REATIMER - RELATÓRIO DE SESSÕES",
    pdf_project_prefix     = "Projeto: ",
    pdf_generated_fmt      = "Gerado em %s às %s  |  Reaper Brasil",
    pdf_cont_fmt           = "REATIMER - RELATÓRIO DE SESSÕES  |  %s (cont.)",
    pdf_col_date           = "DATA",
    pdf_col_start          = "INÍCIO",
    pdf_col_end            = "FIM",
    pdf_col_duration       = "DURAÇÃO",
    pdf_summary_fmt        = "Total de Sessões: %d    |    Tempo Total Acumulado: %s",
    pdf_page_fmt           = "Página %d de %d"
  }
}

local function tr(key)
  return (STRINGS[current_lang] and STRINGS[current_lang][key]) or STRINGS.EN[key] or key
end

local projects = {}
local current_session = nil
local closed = false
local current_name = tr("no_active_project")
local open_reset_popup = false
local open_del_untitled_popup = false
local pending_delete_guid = nil
local untitled_total_count = 0
local open_close_popup = false
local confirmed_close = false
local open_log_popup = false
local log_target_guid = nil
local log_target_name = ""
local pdf_status_msg = ""
local pdf_status_path = ""
local pdf_status_is_error = false
local is_minimized = false
local search_query = ""
local expand_next_frame = false
local focus_next_frame = false
local load_on_startup = false

-- Idle auto-pause settings & activity tracking state
local idle_enabled = (reaper.GetExtState("ReaperBrasil_ReaTimer", "idle_enabled") == "1")
local idle_minutes = tonumber(reaper.GetExtState("ReaperBrasil_ReaTimer", "idle_minutes")) or 5
if idle_minutes ~= 5 and idle_minutes ~= 10 and idle_minutes ~= 15 then
  idle_minutes = 5
end

local last_activity_precise = reaper.time_precise()
local last_mouse_x, last_mouse_y = nil, nil
local last_proj_state_count = nil
local last_edit_cursor_pos = nil

local function save_idle_settings()
  reaper.SetExtState("ReaperBrasil_ReaTimer", "idle_enabled", idle_enabled and "1" or "0", true)
  reaper.SetExtState("ReaperBrasil_ReaTimer", "idle_minutes", tostring(idle_minutes), true)
end

local function cycle_idle_minutes()
  if idle_minutes == 5 then
    idle_minutes = 10
  elseif idle_minutes == 10 then
    idle_minutes = 15
  else
    idle_minutes = 5
  end
  save_idle_settings()
  last_activity_precise = reaper.time_precise()
end

local function set_language(lang)
  if lang ~= "PT" and lang ~= "EN" then return end
  current_lang = lang
  reaper.SetExtState("ReaperBrasil_ReaTimer", "language", lang, true)

  -- Update untitled project display name dynamically if active
  if not current_session then
    current_name = tr("no_active_project")
  elseif current_session.guid:match("^unsaved_") then
    current_session.name = tr("untitled_project")
    current_name = current_session.name
    if projects[current_session.guid] then
      projects[current_session.guid].name = current_session.name
    end
  end
  for guid, p in pairs(projects) do
    if guid:match("^unsaved_") then
      p.name = tr("untitled_project")
    end
  end
end

-- Pill drag/click & persistent position state
local pill_pressing = false
local pill_dragging = false
local pill_mouse_start_x = 0
local pill_mouse_start_y = 0
local pill_win_start_x = 0
local pill_win_start_y = 0

local saved_pill_x = tonumber(reaper.GetExtState("ReaperBrasil_ReaTimer", "pill_x"))
local saved_pill_y = tonumber(reaper.GetExtState("ReaperBrasil_ReaTimer", "pill_y"))
local pill_custom_x = saved_pill_x
local pill_custom_y = saved_pill_y

local function save_pill_position()
  if pill_custom_x and pill_custom_y then
    reaper.SetExtState("ReaperBrasil_ReaTimer", "pill_x", string.format("%.0f", pill_custom_x), true)
    reaper.SetExtState("ReaperBrasil_ReaTimer", "pill_y", string.format("%.0f", pill_custom_y), true)
  end
end

local function clamp_pill_position(x, y, pill_w, pill_h, vp_x, vp_y, vp_w, vp_h)
  local margin = 4
  local min_x = vp_x + margin
  local min_y = vp_y + margin
  local max_x = math.max(min_x, vp_x + vp_w - pill_w - margin)
  local max_y = math.max(min_y, vp_y + vp_h - pill_h - margin)

  x = math.min(max_x, math.max(min_x, x))
  y = math.min(max_y, math.max(min_y, y))
  return x, y
end

-- ReaImGui context & font initialization (supports both 0.9.3 shim and direct native 0.10+ API)
local ctx = reaper.ImGui_CreateContext('Session Timer - Reaper Brasil')
local bold_flag = reaper.ImGui_FontFlags_Bold and reaper.ImGui_FontFlags_Bold() or 0

local function make_font(family, size, flags)
  if using_shim then
    return reaper.ImGui_CreateFont(family, size, flags)
  else
    local ok, f = pcall(reaper.ImGui_CreateFont, family, flags or 0)
    if ok and f then return f end
    return reaper.ImGui_CreateFont(family, size, flags)
  end
end

local function push_font(font_obj, size)
  if using_shim then
    reaper.ImGui_PushFont(ctx, font_obj)
  else
    local ok = pcall(reaper.ImGui_PushFont, ctx, font_obj, size)
    if not ok then
      reaper.ImGui_PushFont(ctx, font_obj)
    end
  end
end

local font_main  = make_font('sans-serif', 15, 0)
local font_title = make_font('sans-serif', 20, bold_flag)
local font_timer = make_font('monospace', 34, bold_flag)
local font_pill  = make_font('sans-serif', 13, bold_flag)

reaper.ImGui_Attach(ctx, font_main)
reaper.ImGui_Attach(ctx, font_title)
reaper.ImGui_Attach(ctx, font_timer)
reaper.ImGui_Attach(ctx, font_pill)

--------------------------------------------------
-- EMBEDDED HEADER LOGO (ReaTimer - Reaper Brasil)
--------------------------------------------------

local LOGO_B64 = [[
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
nGzlLd8S2UU+JQBRVhEDhUEgQ8MfG5azX7TYDP3+W32c+zcw8yFRUkVrIvvmBw970wQAOIfmxLaGd54a1vAXKtVa3+T6yUkNfB8A
NELyzbmzZh1Z3zSOopFfTER/9NCngOjpSU/1icVE/SsKfR4Nkwwfde6nq/2zjm6OTYS8XlzChi8NITxKQa/vmz/3wK0bNl84dNl5
jxs+6vVZUJ6oj7e8D3YsSGk6Og9wIITA3Vv04dBEYgELITeMyAaocO7UJwYMnzAiJSAmaMFgYiNKwRgCoywZUKbmaYdZKlAEVUhO
6i2JGMc9BLIk7Cy0YJIIVcQ9W/Uuuw1bti2k/VbP1wWagr40AFSsYrxAJ8ECFFlQNQUaE1S/8TZcf/vdvIoTSq1F7HJqBJFcg9ZV
0FZQQUDBoMITvAoHIZSWN5kisbDVllmz5T5T35Ck8dcXH2LxtINn9cyeH0VpkhqHCqukwWhM4ivifeo8Ui+NtLjv4vOi2l7fqbzy
ZSvIteJO8V/OEImrb9pD1t/7G+VIiNCx5zr2F3dMl26uEHEnvFSW99OtG6BMII5oy1ih379ykyJIWbKyVlNDQrqtCRgDZiYNCmiZ
+l8mJ0rZ100gKqJQDWVXKziItgFqC9smmdAA25aP4yaLy7xqBlCbwBlspZUmUV7U2w0XstlZEKj3yEKgV3/zsymA6m6m5o6+5Ft7
w9C/iyC2SUrSal41/Jx3NIYuOy91QT5W5CpZq9jkAx356ee++R4AOO3Kb/8qb/pvVnp6l7QmWm8mok994opvPT2Kkttb9XaA8ls/
euQbrgCA4V+fd3EQ/jEbIq84HsCvgzKrZxvAZNn0tBvZ8cNHnXjB0GVDFn7fz5oofg/IaFG0PgCif77vknNfWKlVjmiMF6qOPr/8
WW8+teS2nJeGQi9xEZ4igg8MXTZyVtHIc0195Au1caVnXmuy/Z04skMp2cmi4VtdR+j0BeMDiIThheEz+ckHf/W17L4JEMH1RUm0
OAjVt67dctonnvOmz7zz519I/uPYd+c+EFPOVjTqU1C7PZ6/sjepXoEI7U9eOToXahdPbqvf3c6KX3zi2W98Z1fhHVrx9T+g6Q/V
wM9cfvW3lwBYQ7DPLdoaxPPt/7r0dc/vzutfL/n63fUtzWWqrEGwBMDdQdn6wNYLm6hjunghcCD4QCB6uEBkW6RAoahGAg4EMQEQ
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
TkSuQmCC
]]

local function base64_decode(data)
  local b = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'
  data = string.gsub(data, '[^'..b..'=]', '')
  return (data:gsub('.', function(x)
    if (x == '=') then return '' end
    local r, f = '', (b:find(x) - 1)
    for i = 6, 1, -1 do r = r .. (f % 2^i - f % 2^(i-1) > 0 and '1' or '0') end
    return r
  end):gsub('%d%d%d?%d?%d?%d?%d?%d?', function(x)
    if (#x ~= 8) then return '' end
    local c = 0
    for i = 1, 8 do c = c + (x:sub(i,i) == '1' and 2^(8-i) or 0) end
    return string.char(c)
  end))
end

local function is_valid_png(bin)
  if type(bin) ~= "string" or #bin < 24 then
    return false
  end
  if bin:sub(1, 8) ~= "\137PNG\r\n\26\n" then
    return false
  end
  if not bin:find("IEND", math.max(1, #bin - 16), true) then
    return false
  end
  return true
end

local logo_img = nil
if reaper.ImGui_CreateImageFromMem then
  local png_data = base64_decode(LOGO_B64)
  if is_valid_png(png_data) then
    local ok, img = pcall(reaper.ImGui_CreateImageFromMem, png_data)
    if ok and img then
      logo_img = img
      reaper.ImGui_Attach(ctx, logo_img)
    end
  end
end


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
    '    reaper.SetExtState("ReaperBrasil_ReaTimer", "boot_minimized", "1", false)',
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

local function is_untitled_entry(guid, name)
  if guid and tostring(guid):match("^unsaved_") then
    return true
  end
  local n = tostring(name or ""):lower()
  return n == "untitled project" or n == "projeto sem título" or n == "projeto sem titulo"
end

local function count_untitled_entries()
  local seen = {}
  local count = 0
  for guid, p in pairs(projects) do
    if is_untitled_entry(guid, p.name) then
      seen[guid] = true
      count = count + 1
    end
  end
  if current_session and not seen[current_session.guid] and is_untitled_entry(current_session.guid, current_session.name) then
    count = count + 1
  end
  return count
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
    name = tr("untitled_project")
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
  local safe_filename = (project_name ~= "" and project_name or tr("col_project")):gsub('[\\/:*?"<>|]', "_")

  -- Remove previous PDF in the other language if it exists in the same folder
  local other_suffix = (current_lang == "PT") and STRINGS.EN.pdf_file_suffix or STRINGS.PT.pdf_file_suffix
  local other_path = folder .. sep .. safe_filename .. other_suffix
  if reaper.file_exists(other_path) then
    os.remove(other_path)
  end

  local out_path = folder .. sep .. safe_filename .. tr("pdf_file_suffix")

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
    draw_text("F2", 10, col_date_x,  y + 1, tr("pdf_col_date"),     1, 1, 1)
    draw_text("F2", 10, col_start_x, y + 1, tr("pdf_col_start"),    1, 1, 1)
    draw_text("F2", 10, col_end_x,   y + 1, tr("pdf_col_end"),      1, 1, 1)
    draw_text("F2", 10, col_dur_x,   y + 1, tr("pdf_col_duration"), 1, 1, 1)
    return y - 24
  end

  local function start_new_page(is_first)
    if #cur_ops > 0 then
      pages_streams[#pages_streams + 1] = table.concat(cur_ops, "\n")
      cur_ops = {}
    end

    local y = top_y
    if is_first then
      draw_text("F2", 18, margin_x, y, tr("pdf_header_title"), 0.10, 0.12, 0.16)
      y = y - 22
      draw_text("F2", 13, margin_x, y, tr("pdf_project_prefix") .. project_name, 0.12, 0.48, 0.24)
      y = y - 16
      draw_text(
        "F1", 9, margin_x, y,
        string.format(tr("pdf_generated_fmt"), os.date("%d/%m/%Y"), os.date("%H:%M:%S")),
        0.42, 0.45, 0.50
      )
      y = y - 14
      draw_line(margin_x, y, page_w - margin_x, y, 1.0, 0.78, 0.80, 0.84)
      y = y - 26
    else
      draw_text("F1", 9, margin_x, y, string.format(tr("pdf_cont_fmt"), project_name), 0.45, 0.48, 0.52)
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

    local tr_c, tg_c, tb_c = 0.14, 0.16, 0.20
    if entry.is_current then
      tr_c, tg_c, tb_c = 0.10, 0.50, 0.24
    end

    draw_text("F1", 10, col_date_x,  y, entry.date_start, tr_c, tg_c, tb_c)
    draw_text("F1", 10, col_start_x, y, entry.time_start, tr_c, tg_c, tb_c)
    draw_text("F1", 10, col_end_x,   y, entry.time_end,   tr_c, tg_c, tb_c)
    draw_text("F3", 10, col_dur_x,   y, format_time(entry.duration), tr_c, tg_c, tb_c)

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
    string.format(tr("pdf_summary_fmt"), #logs, format_time(total_seconds)),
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
    local page_label = string.format(tr("pdf_page_fmt"), p_idx, #pages_streams)
    local footer_op = string.format(
      "\nBT /F1 8 Tf 0.50 0.52 0.56 rg 1 0 0 1 %.2f 35.00 Tm (%s) Tj ET",
      page_w - margin_x - 62, pdf_escape_text(page_label)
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

local access_counter = 0

local function next_access_order()
  access_counter = access_counter + 1
  return access_counter
end

local function parse_timestamp_br(date_str, time_str)
  local d, m, y = tostring(date_str or ""):match("^(%d%d)/(%d%d)/(%d%d%d%d)$")
  local hh, mm, ss = tostring(time_str or ""):match("^(%d%d):(%d%d):(%d%d)$")
  if d and hh then
    return os.time({
      year = tonumber(y),
      month = tonumber(m),
      day = tonumber(d),
      hour = tonumber(hh),
      min = tonumber(mm),
      sec = tonumber(ss)
    }) or 0
  end
  return 0
end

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
      local display_name = guid:match("^unsaved_") and tr("untitled_project") or name
      if not projects[guid] then
        projects[guid] = { name = display_name, seconds = 0, last_access = 0, last_epoch = 0 }
      end
      projects[guid].name = display_name
      projects[guid].seconds = projects[guid].seconds + tonumber(duration)
      projects[guid].last_access = next_access_order()
      local ep = parse_timestamp_br(date_end, time_end)
      if ep == 0 then
        ep = parse_timestamp_br(date_start, time_start)
      end
      if ep >= (projects[guid].last_epoch or 0) then
        projects[guid].last_epoch = ep
      end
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
    local status_str = tr("status_active")
    if current_session.is_paused then
      status_str = current_session.paused_by_idle and tr("status_paused_idle") or tr("status_paused")
    end

    logs[#logs + 1] = {
      date_start = current_session.date_start,
      time_start = current_session.time_start,
      date_end = "",
      time_end = status_str,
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
      tr("err_save_history") .. file_path,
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
    projects[session.guid] = { name = session.name, seconds = 0, last_access = 0, last_epoch = 0 }
  end

  projects[session.guid].name = session.name
  projects[session.guid].seconds = projects[session.guid].seconds + duration
  projects[session.guid].last_access = next_access_order()
  projects[session.guid].last_epoch = end_epoch or os.time()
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
      projects[new_guid] = { name = new_name, seconds = 0, last_access = 0, last_epoch = 0 }
    end
    projects[new_guid].name = new_name
    projects[new_guid].seconds = projects[new_guid].seconds + projects[old_guid].seconds
    projects[new_guid].last_access = math.max(projects[new_guid].last_access or 0, projects[old_guid].last_access or 0, next_access_order())
    projects[new_guid].last_epoch = math.max(projects[new_guid].last_epoch or 0, projects[old_guid].last_epoch or 0)
    projects[old_guid] = nil
  end

  if log_target_guid == old_guid then
    log_target_guid = new_guid
    log_target_name = new_name
  end
end

--------------------------------------------------
-- SESSION CONTROL, IDLE DETECTION, PAUSE & RESET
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
    paused_by_idle = false,
    date_start = os.date("%d/%m/%Y", epoch),
    time_start = os.date("%H:%M:%S", epoch)
  }

  if projects[guid] then
    projects[guid].name = name
    projects[guid].last_access = next_access_order()
    projects[guid].last_epoch = epoch
  end

  current_name = name
  last_activity_precise = now
  last_proj_state_count = reaper.GetProjectStateChangeCount(proj)
  last_edit_cursor_pos = reaper.GetCursorPosition()
end

local function toggle_pause()
  if not current_session then return end
  local now = reaper.time_precise()

  if current_session.is_paused then
    current_session.last_resume_precise = now
    current_session.is_paused = false
    current_session.paused_by_idle = false
    last_activity_precise = now
  else
    current_session.accumulated_active = current_session.accumulated_active + (now - current_session.last_resume_precise)
    current_session.is_paused = true
    current_session.paused_by_idle = false
  end
end

local function trigger_idle_pause(now, idle_limit_sec)
  if not current_session or current_session.is_paused then return end

  local active_since_resume = now - current_session.last_resume_precise
  local valid_active = math.max(0, active_since_resume - idle_limit_sec)
  current_session.accumulated_active = current_session.accumulated_active + valid_active
  current_session.is_paused = true
  current_session.paused_by_idle = true

  -- Restore and bring full window to front unconditionally when idle triggers
  is_minimized = false
  expand_next_frame = true
  focus_next_frame = true
  pill_pressing = false
  pill_dragging = false
end

local function check_user_activity(proj, now)
  local active = false

  -- 1. Transport playing or recording
  local play_state = reaper.GetPlayState()
  if (play_state & 1) ~= 0 or (play_state & 4) ~= 0 then
    active = true
  end

  -- 2. Any keyboard shortcut, edit, FX tweak, undo/redo, selection or project state change
  if proj then
    local state_cnt = reaper.GetProjectStateChangeCount(proj)
    if last_proj_state_count == nil then
      last_proj_state_count = state_cnt
    elseif state_cnt ~= last_proj_state_count then
      last_proj_state_count = state_cnt
      active = true
    end
  end

  -- 3. Edit cursor navigation via keyboard arrows or actions
  local cursor_pos = reaper.GetCursorPosition()
  if last_edit_cursor_pos == nil then
    last_edit_cursor_pos = cursor_pos
  elseif math.abs(cursor_pos - last_edit_cursor_pos) > 1e-6 then
    last_edit_cursor_pos = cursor_pos
    active = true
  end

  -- 4. Mouse movement or clicks
  local mx, my = reaper.ImGui_GetMousePos(ctx)
  if mx and my then
    if last_mouse_x == nil or last_mouse_y == nil then
      last_mouse_x, last_mouse_y = mx, my
    elseif math.abs(mx - last_mouse_x) >= 1 or math.abs(my - last_mouse_y) >= 1 then
      last_mouse_x, last_mouse_y = mx, my
      active = true
    end
  end

  if reaper.ImGui_IsMouseDown(ctx, 0) or reaper.ImGui_IsMouseDown(ctx, 1) or reaper.ImGui_IsMouseDown(ctx, 2) then
    active = true
  end

  if active then
    last_activity_precise = now
  end

  if idle_enabled and current_session and not current_session.is_paused then
    local limit_sec = idle_minutes * 60
    if (now - last_activity_precise) >= limit_sec then
      trigger_idle_pause(now, limit_sec)
    end
  end
end

local function reset_current_session()
  if not current_session then return end
  local now = reaper.time_precise()
  local epoch = os.time()

  current_session.start_epoch = epoch
  current_session.last_resume_precise = now
  current_session.accumulated_active = 0
  current_session.paused_by_idle = false
  current_session.date_start = os.date("%d/%m/%Y", epoch)
  current_session.time_start = os.date("%H:%M:%S", epoch)
  last_activity_precise = now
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

local function delete_all_untitled_history()
  local kept_lines = {}
  local f = io.open(file_path, "r")
  if f then
    for line in f:lines() do
      local guid, name = line:match("^([^\t]*)\t([^\t]*)")
      if guid == "GUID" or not is_untitled_entry(guid, name) then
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

  for guid, p in pairs(projects) do
    if is_untitled_entry(guid, p.name) then
      projects[guid] = nil
    end
  end

  if current_session and is_untitled_entry(current_session.guid, current_session.name) then
    reset_current_session()
  end
end

local function execute_reset()
  local f = io.open(file_path, "w")
  if f then
    f:close()
  else
    reaper.ShowMessageBox(
      tr("err_clear_file") .. file_path,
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
    current_name = tr("no_active_project")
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

  push_font(font_pill, 13)
  local text_w, text_h = reaper.ImGui_CalcTextSize(ctx, label_text)
  local dot_space = 14
  local pad_x = 12
  local pad_y = 5
  local pill_w = text_w + dot_space + (pad_x * 2)
  local pill_h = text_h + (pad_y * 2)

  local main_vp = reaper.ImGui_GetMainViewport(ctx)
  local vp_x, vp_y = reaper.ImGui_Viewport_GetPos(main_vp)
  local vp_w, vp_h = reaper.ImGui_Viewport_GetSize(main_vp)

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

  local clamped_x, clamped_y = clamp_pill_position(pill_custom_x, pill_custom_y, pill_w, pill_h, vp_x, vp_y, vp_w, vp_h)
  if not pill_pressing then
    pill_custom_x = clamped_x
    pill_custom_y = clamped_y
  end

  reaper.ImGui_SetNextWindowPos(ctx, clamped_x, clamped_y, reaper.ImGui_Cond_Always())
  reaper.ImGui_SetNextWindowSize(ctx, pill_w, pill_h, reaper.ImGui_Cond_Always())

  local is_idle_paused = current_session and current_session.is_paused and current_session.paused_by_idle
  local pill_pulse = is_idle_paused and (0.5 + 0.5 * math.sin(reaper.time_precise() * 5.5)) or 1.0

  local pill_border_color = 0x329E58FF
  if is_paused then
    if is_idle_paused then
      local br = math.floor(0x6E + (0xF2 - 0x6E) * pill_pulse)
      local bg = math.floor(0x4E + (0xB8 - 0x4E) * pill_pulse)
      local bb = math.floor(0x16 + (0x4B - 0x16) * pill_pulse)
      pill_border_color = (br << 24) | (bg << 16) | (bb << 8) | 0xFF
    else
      pill_border_color = 0xB58222FF
    end
  end

  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowPadding(), 0, 0)
  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowRounding(), 6)
  reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowBorderSize(), 1)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_WindowBg(), 0x16181DF2)
  reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Border(), pill_border_color)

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
          pill_custom_x, pill_custom_y = clamp_pill_position(
            pill_win_start_x + dx,
            pill_win_start_y + dy,
            pill_w, pill_h, vp_x, vp_y, vp_w, vp_h
          )
          win_x = pill_custom_x
          win_y = pill_custom_y
        end
      else
        local was_drag = pill_dragging
        pill_pressing = false
        pill_dragging = false
        if was_drag then
          save_pill_position()
        elseif is_hovered then
          is_minimized = false
          expand_next_frame = true
        end
      end
    end

    if is_hovered or pill_pressing then
      reaper.ImGui_SetMouseCursor(ctx, pill_dragging and reaper.ImGui_MouseCursor_ResizeAll() or reaper.ImGui_MouseCursor_Hand())
      if not pill_pressing then
        reaper.ImGui_SetTooltip(ctx, current_name .. tr("pill_tip_suffix"))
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

    local dot_color = 0x4CE87AFF
    local txt_color = 0xFFFFFFFF
    if is_paused then
      if is_idle_paused then
        local dr = math.floor(0x7A + (0xFF - 0x7A) * pill_pulse)
        local dg = math.floor(0x56 + (0xD2 - 0x56) * pill_pulse)
        local db = math.floor(0x18 + (0x4C - 0x18) * pill_pulse)
        dot_color = (dr << 24) | (dg << 16) | (db << 8) | 0xFF
        txt_color = dot_color
      else
        dot_color = 0xF2B84BFF
        txt_color = 0xF2B84BFF
      end
    end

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
  push_font(font_main, 15)

  if expand_next_frame then
    reaper.ImGui_SetNextWindowCollapsed(ctx, false, reaper.ImGui_Cond_Always())
    expand_next_frame = false
  end

  if focus_next_frame then
    if reaper.ImGui_SetNextWindowFocus then
      reaper.ImGui_SetNextWindowFocus(ctx)
    end
    focus_next_frame = false
  end

  reaper.ImGui_SetNextWindowSizeConstraints(ctx, 455, 460, 1200, 1200)
  reaper.ImGui_SetNextWindowSize(ctx, 550, 525, reaper.ImGui_Cond_FirstUseEver())
  local visible, open = reaper.ImGui_Begin(ctx, 'ReaTimer by Reaper Brasil v1.0', true, reaper.ImGui_WindowFlags_NoScrollbar())

  -- Intercept window X button click to show exit warning confirmation
  if not open then
    open = true
    open_close_popup = true
  end

  if open and not visible then
    is_minimized = true
    pill_pressing = false
    pill_dragging = false
    reaper.ImGui_PopFont(ctx)
    pop_theme()
    return true
  end

  if visible then
    -- HEADER LOGO + PT/EN SWITCH + LOAD ON REAPER STARTUP CHECKBOX
    local header_start_y = reaper.ImGui_GetCursorPosY(ctx)
    local header_h = 48

    if logo_img then
      local ok_sz, orig_w, orig_h = pcall(reaper.ImGui_Image_GetSize, logo_img)
      if not ok_sz then orig_w, orig_h = nil, nil end
      if orig_w and orig_h and orig_h > 0 then
        local draw_h = header_h
        local draw_w = math.floor(orig_w * (draw_h / orig_h))
        reaper.ImGui_Image(ctx, logo_img, draw_w, draw_h)
      else
        push_font(font_title, 20)
        reaper.ImGui_TextColored(ctx, 0xFFFFFFFF, "REATIMER")
        reaper.ImGui_PopFont(ctx)
        header_h = 22
      end
    else
      push_font(font_title, 20)
      reaper.ImGui_TextColored(ctx, 0xFFFFFFFF, "REATIMER")
      reaper.ImGui_PopFont(ctx)
      header_h = 22
    end

    reaper.ImGui_SameLine(ctx)
    local chk_label = tr("load_on_startup")
    local chk_text_w = reaper.ImGui_CalcTextSize(ctx, chk_label)
    local chk_total_w = chk_text_w + 26
    local lang_btn_w = 28
    local lang_gap = 2
    local lang_block_w = (lang_btn_w * 2) + lang_gap
    local header_gap = 12
    local right_controls_w = lang_block_w + header_gap + chk_total_w

    local hdr_avail_w = reaper.ImGui_GetContentRegionAvail(ctx)
    if hdr_avail_w > right_controls_w then
      reaper.ImGui_SetCursorPosX(ctx, reaper.ImGui_GetCursorPosX(ctx) + hdr_avail_w - right_controls_w)
    end
    local ctrl_offset_y = math.max(0, math.floor((header_h - 22) * 0.5))
    reaper.ImGui_SetCursorPosY(ctx, header_start_y + ctrl_offset_y)

    -- PT / EN Toggle Switch
    local pt_active = (current_lang == "PT")
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(),        pt_active and 0x267A44FF or 0x262A33FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), pt_active and 0x329E58FF or 0x353B47FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(),  pt_active and 0x1D5E34FF or 0x1F2229FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),          pt_active and 0xFFFFFFFF or 0x8B949EFF)
    if reaper.ImGui_Button(ctx, "PT", lang_btn_w, 22) then
      set_language("PT")
    end
    if reaper.ImGui_IsItemHovered(ctx) then
      reaper.ImGui_SetTooltip(ctx, tr("lang_tip"))
    end
    reaper.ImGui_PopStyleColor(ctx, 4)

    reaper.ImGui_SameLine(ctx, 0, lang_gap)
    reaper.ImGui_SetCursorPosY(ctx, header_start_y + ctrl_offset_y)

    local en_active = (current_lang == "EN")
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(),        en_active and 0x267A44FF or 0x262A33FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), en_active and 0x329E58FF or 0x353B47FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(),  en_active and 0x1D5E34FF or 0x1F2229FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(),          en_active and 0xFFFFFFFF or 0x8B949EFF)
    if reaper.ImGui_Button(ctx, "EN", lang_btn_w, 22) then
      set_language("EN")
    end
    if reaper.ImGui_IsItemHovered(ctx) then
      reaper.ImGui_SetTooltip(ctx, tr("lang_tip"))
    end
    reaper.ImGui_PopStyleColor(ctx, 4)

    reaper.ImGui_SameLine(ctx, 0, header_gap)
    reaper.ImGui_SetCursorPosY(ctx, header_start_y + ctrl_offset_y)

    -- Load on Startup Checkbox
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
      reaper.ImGui_SetTooltip(ctx, tr("load_on_startup_tip"))
    end
    reaper.ImGui_PopStyleColor(ctx, 5)

    reaper.ImGui_SetCursorPosY(ctx, header_start_y + header_h + 2)

    reaper.ImGui_Spacing(ctx)

    -- ACTIVE PROJECT CARD
    local card_flags = reaper.ImGui_WindowFlags_NoScrollbar() | reaper.ImGui_WindowFlags_NoScrollWithMouse()
    local child_border = reaper.ImGui_ChildFlags_Border and reaper.ImGui_ChildFlags_Border() or (reaper.ImGui_ChildFlags_Borders and reaper.ImGui_ChildFlags_Borders() or 1)
    if reaper.ImGui_BeginChild(ctx, "ActiveCard", 0, 126, child_border, card_flags) then
      if current_session and current_session.is_paused then
        local status_header = current_session.paused_by_idle and tr("active_project_idle") or tr("active_project_paused")
        reaper.ImGui_TextColored(ctx, 0xF2B84BFF, status_header)
      else
        reaper.ImGui_TextColored(ctx, 0x8B949EFF, tr("active_project"))
      end

      -- Project Name + RESET & PAUSE / RESUME buttons on the same line
      push_font(font_title, 20)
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
        if reaper.ImGui_Button(ctx, tr("reset_btn"), reset_btn_w, 24) then
          reset_current_session()
        end
        if reaper.ImGui_IsItemHovered(ctx) then
          reaper.ImGui_SetTooltip(ctx, tr("reset_btn_tip"))
        end
        reaper.ImGui_PopStyleColor(ctx, 3)

        -- PAUSE / RESUME button (blinks smoothly whenever paused)
        reaper.ImGui_SameLine(ctx, 0, gap_w)
        if current_session.is_paused then
          local pulse = 0.5 + 0.5 * math.sin(reaper.time_precise() * 5.5)
          local r_col = math.floor(0x1D + (0x4C - 0x1D) * pulse)
          local g_col = math.floor(0x63 + (0xE8 - 0x63) * pulse)
          local b_col = math.floor(0x36 + (0x7A - 0x36) * pulse)
          local blink_btn_color = (r_col << 24) | (g_col << 16) | (b_col << 8) | 0xFF

          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), blink_btn_color)
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x4CE87AFF)
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x1D5E34FF)
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0xFFFFFFFF)
          if reaper.ImGui_Button(ctx, tr("resume_btn"), pause_btn_w, 24) then
            toggle_pause()
          end
          reaper.ImGui_PopStyleColor(ctx, 4)
        else
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0xB58222FF)
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0xD99D2BFF)
          reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x8F6519FF)
          if reaper.ImGui_Button(ctx, tr("pause_btn"), pause_btn_w, 24) then
            toggle_pause()
          end
          reaper.ImGui_PopStyleColor(ctx, 3)
        end
      end

      if current_session then
        local elapsed = get_session_elapsed(current_session)
        local timer_color = current_session.is_paused and 0xF2B84BFF or 0xFFFFFFFF

        push_font(font_timer, 34)
        reaper.ImGui_TextColored(ctx, timer_color, format_time(elapsed))
        reaper.ImGui_PopFont(ctx)

        reaper.ImGui_SameLine(ctx)
        reaper.ImGui_SetCursorPosY(ctx, reaper.ImGui_GetCursorPosY(ctx) + 14)
        reaper.ImGui_TextColored(
          ctx, 0x8B949EFF,
          string.format(tr("started_fmt"), current_session.date_start, current_session.time_start)
        )
      else
        push_font(font_timer, 34)
        reaper.ImGui_TextColored(ctx, 0x555B66FF, "00:00:00")
        reaper.ImGui_PopFont(ctx)
      end

      reaper.ImGui_EndChild(ctx)
    end

    reaper.ImGui_Spacing(ctx)

    -- SECTION HEADER + CLEAR HISTORY BUTTON
    reaper.ImGui_AlignTextToFramePadding(ctx)
    reaper.ImGui_TextColored(ctx, 0xC9D1D9FF, tr("total_per_project"))

    reaper.ImGui_SameLine(ctx)
    local avail_w = reaper.ImGui_GetContentRegionAvail(ctx)
    local clear_label = tr("clear_history")
    local btn_w = math.max(115, reaper.ImGui_CalcTextSize(ctx, clear_label) + 20)
    reaper.ImGui_SetCursorPosX(ctx, reaper.ImGui_GetCursorPosX(ctx) + avail_w - btn_w)

    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x8F2424FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0xB83232FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x6E1919FF)
    if reaper.ImGui_Button(ctx, clear_label, btn_w, 24) then
      open_reset_popup = true
    end
    reaper.ImGui_PopStyleColor(ctx, 3)

    -- SEARCH BAR (New row below "TOTAL ACCUMULATED TIME PER PROJECT")
    reaper.ImGui_Spacing(ctx)
    local has_search = (search_query ~= "")
    local clear_search_w = 24
    local search_gap = 6
    local search_avail_w = reaper.ImGui_GetContentRegionAvail(ctx)
    local input_w = has_search and math.max(80, search_avail_w - clear_search_w - search_gap) or search_avail_w

    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBg(), 0x1F2229FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBgHovered(), 0x262A33FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBgActive(), 0x262A33FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Border(), 0x2E333DFF)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameBorderSize(), 1)
    reaper.ImGui_SetNextItemWidth(ctx, input_w)

    local search_changed, new_search
    if reaper.ImGui_InputTextWithHint then
      search_changed, new_search = reaper.ImGui_InputTextWithHint(ctx, "##ProjectSearch", tr("search_placeholder"), search_query)
    else
      search_changed, new_search = reaper.ImGui_InputText(ctx, "##ProjectSearch", search_query)
    end
    if search_changed then
      search_query = new_search
    end
    reaper.ImGui_PopStyleVar(ctx, 1)
    reaper.ImGui_PopStyleColor(ctx, 4)

    if has_search then
      reaper.ImGui_SameLine(ctx, 0, search_gap)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x262A33FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x3A4150FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x1E222AFF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0xC9D1D9FF)
      if reaper.ImGui_Button(ctx, "X##ClearSearch", clear_search_w, 22) then
        search_query = ""
      end
      if reaper.ImGui_IsItemHovered(ctx) then
        reaper.ImGui_SetTooltip(ctx, tr("clear_search_tip"))
      end
      reaper.ImGui_PopStyleColor(ctx, 4)
    end

    reaper.ImGui_Spacing(ctx)

    -- PREPARE SORTED LIST (Active session pinned at top, followed by most recently accessed)
    local active_guid = current_session and current_session.guid or nil
    local sorted = {}
    for guid, p in pairs(projects) do
      sorted[#sorted + 1] = {
        guid = guid,
        name = p.name,
        seconds = p.seconds,
        last_access = p.last_access or 0,
        last_epoch = p.last_epoch or 0,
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
          last_access = access_counter + 1,
          last_epoch = current_session.start_epoch or os.time(),
          is_active = true
        }
      end
    end

    table.sort(sorted, function(a, b)
      if a.is_active ~= b.is_active then
        return a.is_active
      end
      if a.last_epoch ~= b.last_epoch then
        return a.last_epoch > b.last_epoch
      end
      return a.last_access > b.last_access
    end)

    -- APPLY SEARCH FILTER (Active project always remains first; filter entries from the 2nd item onward)
    local trimmed_query = search_query:match("^%s*(.-)%s*$"):lower()
    if trimmed_query ~= "" then
      local filtered = {}
      for _, p in ipairs(sorted) do
        if p.is_active then
          filtered[#filtered + 1] = p
        elseif p.name:lower():find(trimmed_query, 1, true) then
          filtered[#filtered + 1] = p
        end
      end
      sorted = filtered
    end

    -- SCROLLABLE TABLE (Always leaves room for the footer line below)
    local _, avail_h = reaper.ImGui_GetContentRegionAvail(ctx)
    local footer_reserve = reaper.ImGui_GetTextLineHeightWithSpacing(ctx) + 12
    local table_h = math.max(85, avail_h - footer_reserve)

    local table_flags = reaper.ImGui_TableFlags_RowBg() |
                        reaper.ImGui_TableFlags_BordersOuter() |
                        reaper.ImGui_TableFlags_ScrollY()

    if reaper.ImGui_BeginTable(ctx, "ProjectsTable", 3, table_flags, 0, table_h) then
      reaper.ImGui_TableSetupScrollFreeze(ctx, 0, 1)
      reaper.ImGui_TableSetupColumn(ctx, tr("col_project"), reaper.ImGui_TableColumnFlags_WidthStretch())
      reaper.ImGui_TableSetupColumn(ctx, tr("col_total_time"), reaper.ImGui_TableColumnFlags_WidthFixed(), 95)
      reaper.ImGui_TableSetupColumn(ctx, "##Actions", reaper.ImGui_TableColumnFlags_WidthFixed(), 62)
      reaper.ImGui_TableHeadersRow(ctx)

      local entry_to_delete = nil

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
          entry_to_delete = p
        end
        if reaper.ImGui_IsItemHovered(ctx) then
          reaper.ImGui_SetTooltip(ctx, tr("delete_record_tip"))
        end
        reaper.ImGui_PopStyleColor(ctx, 4)

        -- Log Button next to X
        reaper.ImGui_SameLine(ctx, 0, 6)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x262A33FF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x3A4150FF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x1E222AFF)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0x8AB4F8FF)

        if reaper.ImGui_SmallButton(ctx, tr("log_btn")) then
          log_target_guid = p.guid
          log_target_name = p.name
          pdf_status_msg = ""
          pdf_status_path = ""
          open_log_popup = true
        end
        if reaper.ImGui_IsItemHovered(ctx) then
          reaper.ImGui_SetTooltip(ctx, tr("view_log_tip"))
        end
        reaper.ImGui_PopStyleColor(ctx, 4)

        reaper.ImGui_PopID(ctx)
      end

      if entry_to_delete then
        if is_untitled_entry(entry_to_delete.guid, entry_to_delete.name) then
          untitled_total_count = count_untitled_entries()
          if untitled_total_count > 1 then
            pending_delete_guid = entry_to_delete.guid
            open_del_untitled_popup = true
          else
            delete_project_history(entry_to_delete.guid)
          end
        else
          delete_project_history(entry_to_delete.guid)
        end
      end

      reaper.ImGui_EndTable(ctx)
    end

    -- FOOTER: FILE PATH (LEFT) + AUTO-PAUSE IDLE CONTROLS (RIGHT)
    reaper.ImGui_AlignTextToFramePadding(ctx)
    reaper.ImGui_TextDisabled(ctx, tr("file_label") .. FILE_NAME)
    if reaper.ImGui_IsItemHovered(ctx) then
      reaper.ImGui_SetTooltip(ctx, file_path)
    end

    reaper.ImGui_SameLine(ctx)
    local idle_chk_label = tr("idle_checkbox")
    local idle_chk_w = reaper.ImGui_CalcTextSize(ctx, idle_chk_label) + 26
    local idle_min_label = string.format("%d min", idle_minutes)
    local idle_min_btn_w = 54
    local idle_gap = 6
    local right_footer_w = idle_chk_w + idle_gap + idle_min_btn_w

    local footer_avail_w = reaper.ImGui_GetContentRegionAvail(ctx)
    if footer_avail_w > right_footer_w then
      reaper.ImGui_SetCursorPosX(ctx, reaper.ImGui_GetCursorPosX(ctx) + footer_avail_w - right_footer_w)
    end

    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBg(), 0x262A33FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBgHovered(), 0x353B47FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBgActive(), 0x1F2229FF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_CheckMark(), 0x4CE87AFF)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0xC9D1D9FF)

    local idle_changed, new_idle_val = reaper.ImGui_Checkbox(ctx, idle_chk_label, idle_enabled)
    if idle_changed then
      idle_enabled = new_idle_val
      save_idle_settings()
      last_activity_precise = reaper.time_precise()
    end
    if reaper.ImGui_IsItemHovered(ctx) then
      reaper.ImGui_SetTooltip(ctx, tr("idle_checkbox_tip"))
    end
    reaper.ImGui_PopStyleColor(ctx, 5)

    reaper.ImGui_SameLine(ctx, 0, idle_gap)

    if idle_enabled then
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x262A33FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x353B47FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x1F2229FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0x4CE87AFF)
    else
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x1D2026FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x262A33FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x1D2026FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0x555B66FF)
    end
    if reaper.ImGui_Button(ctx, idle_min_label, idle_min_btn_w, 22) then
      cycle_idle_minutes()
    end
    if reaper.ImGui_IsItemHovered(ctx) then
      reaper.ImGui_SetTooltip(ctx, tr("idle_cycle_tip"))
    end
    reaper.ImGui_PopStyleColor(ctx, 4)

    -- CONFIRMATION MODAL POPUP (CLOSE SCRIPT WARNING)
    local close_popup_id = tr("confirm_close_title") .. "###ConfirmCloseModal"
    if open_close_popup then
      reaper.ImGui_OpenPopup(ctx, close_popup_id)
      open_close_popup = false
    end

    local center_x, center_y = reaper.ImGui_Viewport_GetCenter(reaper.ImGui_GetWindowViewport(ctx))
    reaper.ImGui_SetNextWindowPos(ctx, center_x, center_y, reaper.ImGui_Cond_Appearing(), 0.5, 0.5)

    if reaper.ImGui_BeginPopupModal(ctx, close_popup_id, nil, reaper.ImGui_WindowFlags_AlwaysAutoResize()) then
      reaper.ImGui_PushTextWrapPos(ctx, reaper.ImGui_GetCursorPosX(ctx) + 410)
      reaper.ImGui_TextColored(ctx, 0xF2B84BFF, tr("confirm_close_msg1"))
      reaper.ImGui_Spacing(ctx)
      reaper.ImGui_TextDisabled(ctx, tr("confirm_close_tip"))
      reaper.ImGui_Spacing(ctx)
      reaper.ImGui_Text(ctx, tr("confirm_close_msg2"))
      reaper.ImGui_PopTextWrapPos(ctx)

      reaper.ImGui_Spacing(ctx)
      reaper.ImGui_Separator(ctx)
      reaper.ImGui_Spacing(ctx)

      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x9E2A2BFF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0xC43739FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x6E1919FF)
      local yes_close_w = math.max(125, reaper.ImGui_CalcTextSize(ctx, tr("yes_close_script")) + 24)
      if reaper.ImGui_Button(ctx, tr("yes_close_script"), yes_close_w, 28) then
        confirmed_close = true
        reaper.ImGui_CloseCurrentPopup(ctx)
      end
      reaper.ImGui_PopStyleColor(ctx, 3)

      reaper.ImGui_SameLine(ctx)
      if reaper.ImGui_Button(ctx, tr("cancel_btn"), 110, 28) then
        reaper.ImGui_CloseCurrentPopup(ctx)
      end

      reaper.ImGui_EndPopup(ctx)
    end

    -- CONFIRMATION MODAL POPUP (DELETE UNTITLED PROJECTS)
    local del_untitled_popup_id = tr("confirm_del_untitled_title") .. "###ConfirmDelUntitledModal"
    if open_del_untitled_popup then
      reaper.ImGui_OpenPopup(ctx, del_untitled_popup_id)
      open_del_untitled_popup = false
    end

    reaper.ImGui_SetNextWindowPos(ctx, center_x, center_y, reaper.ImGui_Cond_Appearing(), 0.5, 0.5)

    if reaper.ImGui_BeginPopupModal(ctx, del_untitled_popup_id, nil, reaper.ImGui_WindowFlags_AlwaysAutoResize()) then
      reaper.ImGui_Text(ctx, string.format(tr("confirm_del_untitled_msg1"), untitled_total_count))
      reaper.ImGui_TextColored(ctx, 0xF2B84BFF, tr("confirm_del_untitled_msg2"))
      reaper.ImGui_Spacing(ctx)
      reaper.ImGui_Separator(ctx)
      reaper.ImGui_Spacing(ctx)

      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x9E2A2BFF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0xC43739FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x6E1919FF)
      local del_all_lbl = string.format(tr("delete_all_untitled_btn"), untitled_total_count)
      local del_all_w = math.max(135, reaper.ImGui_CalcTextSize(ctx, del_all_lbl) + 22)
      if reaper.ImGui_Button(ctx, del_all_lbl, del_all_w, 28) then
        delete_all_untitled_history()
        pending_delete_guid = nil
        reaper.ImGui_CloseCurrentPopup(ctx)
      end
      reaper.ImGui_PopStyleColor(ctx, 3)

      reaper.ImGui_SameLine(ctx)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x353B47FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x495161FF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x262B33FF)
      local del_one_lbl = tr("delete_only_this_btn")
      local del_one_w = math.max(115, reaper.ImGui_CalcTextSize(ctx, del_one_lbl) + 22)
      if reaper.ImGui_Button(ctx, del_one_lbl, del_one_w, 28) then
        if pending_delete_guid then
          delete_project_history(pending_delete_guid)
          pending_delete_guid = nil
        end
        reaper.ImGui_CloseCurrentPopup(ctx)
      end
      reaper.ImGui_PopStyleColor(ctx, 3)

      reaper.ImGui_SameLine(ctx)
      if reaper.ImGui_Button(ctx, tr("cancel_btn"), 100, 28) then
        pending_delete_guid = nil
        reaper.ImGui_CloseCurrentPopup(ctx)
      end

      reaper.ImGui_EndPopup(ctx)
    end

    -- CONFIRMATION MODAL POPUP (CLEAR ALL)
    local clear_popup_id = tr("confirm_clear_title") .. "###ConfirmClearModal"
    if open_reset_popup then
      reaper.ImGui_OpenPopup(ctx, clear_popup_id)
      open_reset_popup = false
    end

    reaper.ImGui_SetNextWindowPos(ctx, center_x, center_y, reaper.ImGui_Cond_Appearing(), 0.5, 0.5)

    if reaper.ImGui_BeginPopupModal(ctx, clear_popup_id, nil, reaper.ImGui_WindowFlags_AlwaysAutoResize()) then
      reaper.ImGui_Text(ctx, tr("confirm_clear_msg1"))
      reaper.ImGui_TextColored(ctx, 0xE86A6AFF, tr("confirm_clear_msg2"))
      reaper.ImGui_Spacing(ctx)
      reaper.ImGui_Separator(ctx)
      reaper.ImGui_Spacing(ctx)

      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x9E2A2BFF)
      reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0xC43739FF)
      local yes_w = math.max(135, reaper.ImGui_CalcTextSize(ctx, tr("yes_clear_all")) + 24)
      if reaper.ImGui_Button(ctx, tr("yes_clear_all"), yes_w, 28) then
        execute_reset()
        reaper.ImGui_CloseCurrentPopup(ctx)
      end
      reaper.ImGui_PopStyleColor(ctx, 2)

      reaper.ImGui_SameLine(ctx)
      if reaper.ImGui_Button(ctx, tr("cancel_btn"), 110, 28) then
        reaper.ImGui_CloseCurrentPopup(ctx)
      end

      reaper.ImGui_EndPopup(ctx)
    end

    -- SESSION LOG MODAL POPUP
    local log_popup_id = tr("session_log_title") .. "###SessionLogModal"
    if open_log_popup then
      reaper.ImGui_OpenPopup(ctx, log_popup_id)
      open_log_popup = false
    end

    reaper.ImGui_SetNextWindowPos(ctx, center_x, center_y, reaper.ImGui_Cond_Appearing(), 0.5, 0.5)
    reaper.ImGui_SetNextWindowSizeConstraints(ctx, 450, 260, 1200, 1200)
    reaper.ImGui_SetNextWindowSize(ctx, 490, 330, reaper.ImGui_Cond_FirstUseEver())

    if reaper.ImGui_BeginPopupModal(ctx, log_popup_id, nil, reaper.ImGui_WindowFlags_NoScrollbar()) then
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
        reaper.ImGui_TableSetupColumn(ctx, tr("col_date"), reaper.ImGui_TableColumnFlags_WidthFixed(), 95)
        reaper.ImGui_TableSetupColumn(ctx, tr("col_start"), reaper.ImGui_TableColumnFlags_WidthFixed(), 80)
        reaper.ImGui_TableSetupColumn(ctx, tr("col_end"), reaper.ImGui_TableColumnFlags_WidthFixed(), 80)
        reaper.ImGui_TableSetupColumn(ctx, tr("col_duration"), reaper.ImGui_TableColumnFlags_WidthStretch())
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
        string.format(tr("entries_total_fmt"), #logs, format_time(total_log_seconds))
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
          pdf_status_msg = tr("pdf_saved_msg")
        else
          pdf_status_is_error = true
          pdf_status_msg = tr("pdf_error_msg")
        end
      end
      if reaper.ImGui_IsItemHovered(ctx) then
        reaper.ImGui_SetTooltip(ctx, tr("pdf_tip"))
      end
      reaper.ImGui_PopStyleColor(ctx, 3)

      -- Close Button
      reaper.ImGui_SameLine(ctx, 0, btn_gap)
      if reaper.ImGui_Button(ctx, tr("close_btn"), close_w, 26) then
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

  if confirmed_close then
    return false
  end

  return open
end

--------------------------------------------------
-- SHUTDOWN SCRIPT
--------------------------------------------------

local function shutdown()
  if closed then return end
  closed = true
  save_pill_position()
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

    check_user_activity(proj, now)
  else
    finish_session(now)
    current_name = tr("no_active_project")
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

if load_on_startup then
  set_load_on_startup(true)
end

if reaper.GetExtState("ReaperBrasil_ReaTimer", "boot_minimized") == "1" then
  reaper.DeleteExtState("ReaperBrasil_ReaTimer", "boot_minimized", false)
  is_minimized = true
end

load_data()

local proj, full_path = reaper.EnumProjects(-1)
if proj then
  start_session(proj, full_path, reaper.time_precise())
end

loop()
