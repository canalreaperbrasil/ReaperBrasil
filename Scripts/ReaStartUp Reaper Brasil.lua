-- @description Startup Actions Manager (Gerenciador de Ações de Inicialização)
-- @author Reaper Brasil
-- @version 1.0.5
-- @about
--   Manages actions executed automatically when REAPER starts via __startup.lua.
--   Requires no external extensions (native Lua / gfx) and preserves existing code in __startup.lua.

local r = reaper

-- Caminhos e Tags de Proteção
local sep = package.config:sub(1, 1)
local resource_path = r.GetResourcePath()
local scripts_dir = resource_path .. sep .. "Scripts"
local startup_file = scripts_dir .. sep .. "__startup.lua"

local TAG_START = "-- [RB_STARTUP_MANAGER_BEGIN]"
local TAG_END   = "-- [RB_STARTUP_MANAGER_END]"

-- Estado e Dimensões da Interface
local WIN_TITLE = "ReaStartUp by Reaper Brasil"
local MIN_W, MIN_H = 605, 405
local win_w, win_h = 620, 450

-- Idioma (PT ou EN) com persistência no REAPER
local lang = r.GetExtState("ReaperBrasil_ReaStartUp", "lang")
if lang ~= "EN" and lang ~= "PT" then
  lang = "PT"
end

-- Dicionário de Traduções
local I18N = {
  PT = {
    header_title      = "Gerenciador de Inicialização (__startup.lua)",
    btn_view_raw      = "Ver __startup.lua",
    btn_back_menu     = "Voltar ao Menu",
    raw_path_prefix   = "Conteúdo atual em: ",
    raw_not_created   = "(O arquivo __startup.lua ainda não foi criado.)",
    btn_open_folder   = "Abrir pasta Scripts no Explorer/Finder",
    folder_path_msg   = "Caminho: ",
    ext_warn_title    = "Proteção Ativa: Seu __startup.lua já possui códigos externos (preservados).",
    ext_warn_preview  = "Trecho detectado: ",
    add_section_title = "Adicionar Ação (Command ID):",
    input_placeholder = "Ex: 40042 ou _RS7d3c...",
    btn_paste         = "Colar",
    btn_add           = "Adicionar",
    paste_fallback    = "Clique na caixa e pressione Ctrl+V (ou Cmd+V) para colar.",
    action_detected   = "Ação detectada: ",
    id_not_found      = "ID não encontrado na Action List.",
    tip_text          = "Dica: Na Action List, clique com o botão direito na ação > Copy selected action command ID",
    list_title_fmt    = "Ações na Inicialização (%d) — Ordem de execução:",
    empty_list        = "Nenhuma ação adicionada por este gerenciador ainda.",
    status_default    = "Cole um Command ID da Action List (ex: 40042 ou _RS...)",
    status_empty_id   = "Digite ou cole um Command ID primeiro.",
    status_invalid_id = "ID inválido ou não encontrado na Action List: ",
    status_added      = "Adicionado: ",
    status_saved      = "Salvo com sucesso em __startup.lua!",
    status_save_err   = "Erro ao salvar arquivo: ",
    status_run_now    = "Executado agora: ",
    status_removed    = "Removido: ",
    valid_no_desc     = "Ação válida (sem descrição textual)",
    missing_in_sys    = "(Ação não encontrada no sistema)"
  },
  EN = {
    header_title      = "Startup Actions Manager (__startup.lua)",
    btn_view_raw      = "View __startup.lua",
    btn_back_menu     = "Back to Menu",
    raw_path_prefix   = "Current content in: ",
    raw_not_created   = "(The __startup.lua file has not been created yet.)",
    btn_open_folder   = "Open Scripts folder in Explorer/Finder",
    folder_path_msg   = "Path: ",
    ext_warn_title    = "Protection Active: Your __startup.lua already has external code (preserved).",
    ext_warn_preview  = "Detected snippet: ",
    add_section_title = "Add Action (Command ID):",
    input_placeholder = "e.g. 40042 or _RS7d3c...",
    btn_paste         = "Paste",
    btn_add           = "Add",
    paste_fallback    = "Click inside the box and press Ctrl+V (or Cmd+V) to paste.",
    action_detected   = "Detected action: ",
    id_not_found      = "ID not found in Action List.",
    tip_text          = "Tip: In the Action List, right-click the action > Copy selected action command ID",
    list_title_fmt    = "Startup Actions (%d) — Execution order:",
    empty_list        = "No actions added by this manager yet.",
    status_default    = "Paste a Command ID from the Action List (e.g. 40042 or _RS...)",
    status_empty_id   = "Type or paste a Command ID first.",
    status_invalid_id = "Invalid ID or not found in Action List: ",
    status_added      = "Added: ",
    status_saved      = "Successfully saved to __startup.lua!",
    status_save_err   = "Error saving file: ",
    status_run_now    = "Executed now: ",
    status_removed    = "Removed: ",
    valid_no_desc     = "Valid action (no text description)",
    missing_in_sys    = "(Action not found in system)"
  }
}

local function T(key)
  return I18N[lang][key] or key
end

local input_id = ""
local input_focused = true
local status_key = "status_default"
local status_extra = ""
local status_color = {0.7, 0.7, 0.7}

local function set_status(key, color, extra)
  status_key = key
  status_color = color
  status_extra = extra or ""
end

local function get_status_text()
  return T(status_key) .. status_extra
end

local actions_list = {}      -- Lista gerenciada pelo script: { {id = "...", name = "...", fallback_key = nil}, ... }
local has_external_code = false
local external_preview = ""
local scroll_offset = 0
local show_raw_modal = false
local raw_file_content = ""

-- Controle de Mouse e Teclado
local mouse_cap_last = 0
local cursor_blink = 0

--------------------------------------------------------------------------------
-- FUNÇÕES DE ARQUIVO E PARSING (__startup.lua)
--------------------------------------------------------------------------------

local function get_action_name(cmd_str)
  if not cmd_str or cmd_str == "" then return nil, nil end
  cmd_str = cmd_str:match("^%s*(.-)%s*$") -- trim
  local num_id = r.NamedCommandLookup(cmd_str)
  if num_id and num_id > 0 then
    local name = r.kbd_getTextFromCmd(num_id, 0)
    if name and name ~= "" then
      return name, nil
    else
      return T("valid_no_desc"), "valid_no_desc"
    end
  end
  return nil, nil
end

local function read_startup_file()
  actions_list = {}
  has_external_code = false
  external_preview = ""
  raw_file_content = ""

  local f = io.open(startup_file, "r")
  if not f then
    return
  end

  local content = f:read("*a")
  f:close()
  raw_file_content = content

  -- Separa o bloco gerenciado do restante do arquivo
  local s_idx, s_end = content:find(TAG_START, 1, true)
  local e_idx, e_end = content:find(TAG_END, 1, true)

  local outside_content = content
  if s_idx and e_idx and e_idx > s_idx then
    local managed_block = content:sub(s_end + 1, e_idx - 1)
    outside_content = content:sub(1, s_idx - 1) .. content:sub(e_end + 1)

    for cmd_id in managed_block:gmatch('table%.insert%(%s*cmds%s*,%s*"([^"]+)"%s*%)') do
      local resolved_name, fb_key = get_action_name(cmd_id)
      if not resolved_name then
        resolved_name = T("missing_in_sys")
        fb_key = "missing_in_sys"
      end
      table.insert(actions_list, { id = cmd_id, name = resolved_name, fallback_key = fb_key })
    end
  end

  -- Verifica se há código externo relevante fora das tags
  local clean_outside = outside_content:gsub("%s+", "")
  if clean_outside ~= "" then
    has_external_code = true
    local lines = {}
    for line in outside_content:gmatch("[^\r\n]+") do
      if line:match("%S") then
        table.insert(lines, line)
        if #lines >= 3 then break end
      end
    end
    external_preview = table.concat(lines, " | ")
  end
end

local function save_startup_file()
  r.RecursiveCreateDirectory(scripts_dir, 0)

  local existing_content = ""
  local f_in = io.open(startup_file, "r")
  if f_in then
    existing_content = f_in:read("*a")
    f_in:close()
  end

  local block_lines = {
    TAG_START,
    "-- Bloco gerenciado automaticamente pelo Startup Manager (Reaper Brasil). Não edite manualmente entre as tags.",
    "do",
    "  local cmds = {}"
  }

  for _, item in ipairs(actions_list) do
    local display_name = item.fallback_key and T(item.fallback_key) or item.name
    local safe_id = item.id:gsub('"', '\\"')
    local safe_name = display_name:gsub('"', '\\"'):gsub("[\r\n]", " ")
    table.insert(block_lines, string.format('  table.insert(cmds, "%s") -- %s', safe_id, safe_name))
  end

  table.insert(block_lines, [[
  for _, cmd in ipairs(cmds) do
    local id = reaper.NamedCommandLookup(cmd)
    if id > 0 then
      reaper.Main_OnCommand(id, 0)
    end
  end
end]])
  table.insert(block_lines, TAG_END)
  local new_block = table.concat(block_lines, "\n")

  local s_idx = existing_content:find(TAG_START, 1, true)
  local _, e_end = existing_content:find(TAG_END, 1, true)

  local final_content = ""
  if s_idx and e_end and e_end > s_idx then
    local before = existing_content:sub(1, s_idx - 1)
    local after  = existing_content:sub(e_end + 1)
    final_content = before .. new_block .. after
  else
    if existing_content ~= "" and not existing_content:match("\n$") then
      existing_content = existing_content .. "\n\n"
    elseif existing_content ~= "" then
      existing_content = existing_content .. "\n"
    end
    final_content = existing_content .. new_block .. "\n"
  end

  local f_out, err = io.open(startup_file, "w")
  if f_out then
    f_out:write(final_content)
    f_out:close()
    raw_file_content = final_content
    set_status("status_saved", {0.3, 0.85, 0.45})
  else
    set_status("status_save_err", {0.9, 0.3, 0.3}, tostring(err))
  end
end

--------------------------------------------------------------------------------
-- FUNÇÕES DE GRÁFICOS E COMPONENTES DE UI (GFX NATIVO)
--------------------------------------------------------------------------------

local function set_color(r_val, g_val, b_val, a_val)
  gfx.set(r_val, g_val, b_val, a_val or 1)
end

local function point_in_rect(px, py, x, y, w, h)
  return px >= x and px <= x + w and py >= y and py <= y + h
end

local function draw_rect_round(x, y, w, h, fill)
  gfx.rect(x, y, w, h, fill and 1 or 0)
end

local function draw_button(label, x, y, w, h, bg_col, text_col, clicked)
  local hover = point_in_rect(gfx.mouse_x, gfx.mouse_y, x, y, w, h)
  local r_c, g_c, b_c = bg_col[1], bg_col[2], bg_col[3]
  if hover then
    r_c = math.min(1, r_c + 0.08)
    g_c = math.min(1, g_c + 0.08)
    b_c = math.min(1, b_c + 0.08)
  end
  set_color(r_c, g_c, b_c, 1)
  draw_rect_round(x, y, w, h, true)

  set_color(0.35, 0.35, 0.38, 1)
  draw_rect_round(x, y, w, h, false)

  set_color(text_col[1], text_col[2], text_col[3], 1)
  local tw, th = gfx.measurestr(label)
  gfx.x = x + (w - tw) / 2
  gfx.y = y + (h - th) / 2
  gfx.drawstr(label)

  return hover and clicked
end

-- Desenha a chavezinha PT / EN no cabeçalho
local function draw_lang_switch(x, y, w, h, clicked)
  local hover = point_in_rect(gfx.mouse_x, gfx.mouse_y, x, y, w, h)
  set_color(0.16, 0.18, 0.21, 1)
  gfx.rect(x, y, w, h, 1)
  set_color(hover and 0.50 or 0.35, hover and 0.55 or 0.35, hover and 0.62 or 0.38, 1)
  gfx.rect(x, y, w, h, 0)

  local half_w = math.floor(w / 2)
  if lang == "PT" then
    set_color(0.20, 0.52, 0.34, 1)
    gfx.rect(x + 1, y + 1, half_w - 1, h - 2, 1)
  else
    set_color(0.22, 0.42, 0.68, 1)
    gfx.rect(x + half_w, y + 1, w - half_w - 1, h - 2, 1)
  end

  gfx.setfont(1, "Arial", 13, 'b')
  local tw_pt, th_pt = gfx.measurestr("PT")
  set_color(lang == "PT" and 1 or 0.6, lang == "PT" and 1 or 0.62, lang == "PT" and 1 or 0.65, 1)
  gfx.x = x + (half_w - tw_pt) / 2
  gfx.y = y + (h - th_pt) / 2
  gfx.drawstr("PT")

  local tw_en, th_en = gfx.measurestr("EN")
  set_color(lang == "EN" and 1 or 0.6, lang == "EN" and 1 or 0.62, lang == "EN" and 1 or 0.65, 1)
  gfx.x = x + half_w + ((w - half_w) - tw_en) / 2
  gfx.y = y + (h - th_en) / 2
  gfx.drawstr("EN")

  if hover and clicked then
    lang = (lang == "PT") and "EN" or "PT"
    r.SetExtState("ReaperBrasil_ReaStartUp", "lang", lang, true)
  end
end

local function truncate_text(str, max_w)
  if gfx.measurestr(str) <= max_w then return str end
  while #str > 3 and gfx.measurestr(str .. "...") > max_w do
    str = str:sub(1, -2)
  end
  return str .. "..."
end

--------------------------------------------------------------------------------
-- LOOP PRINCIPAL DA INTERFACE
--------------------------------------------------------------------------------

local function add_current_id()
  local clean_id = input_id:match("^%s*(.-)%s*$")
  if clean_id == "" then
    set_status("status_empty_id", {0.9, 0.6, 0.2})
    return
  end

  local act_name, fb_key = get_action_name(clean_id)
  if not act_name then
    set_status("status_invalid_id", {0.9, 0.35, 0.35}, clean_id)
    return
  end

  table.insert(actions_list, { id = clean_id, name = act_name, fallback_key = fb_key })
  input_id = ""
  save_startup_file()
  set_status("status_added", {0.3, 0.85, 0.45}, act_name)
end

local function enforce_min_window_size()
  local dock_state, wx, wy, ww, wh = gfx.dock(-1, 0, 0, 0, 0)
  if dock_state == 0 and (gfx.w < MIN_W or gfx.h < MIN_H) then
    local target_w = math.max(gfx.w, MIN_W)
    local target_h = math.max(gfx.h, MIN_H)
    gfx.init(WIN_TITLE, target_w, target_h, 0, wx, wy)
  end
end

local function main()
  local char = gfx.getchar()
  if char < 0 or char == 27 then
    if show_raw_modal and char == 27 then
      show_raw_modal = false
    else
      return
    end
  end

  enforce_min_window_size()
  win_w, win_h = math.max(gfx.w, MIN_W), math.max(gfx.h, MIN_H)

  local mouse_down = (gfx.mouse_cap & 1) == 1
  local mouse_clicked = mouse_down and (mouse_cap_last & 1) == 0

  if gfx.mouse_wheel ~= 0 then
    scroll_offset = scroll_offset - (gfx.mouse_wheel > 0 and 1 or -1)
    gfx.mouse_wheel = 0
  end

  set_color(0.13, 0.14, 0.16, 1)
  gfx.rect(0, 0, win_w, win_h, 1)

  local pad = 16
  local cur_y = pad

  ------------------------------------------------------------------------------
  -- CABEÇALHO (Título + Chave PT/EN + Botão Ver __startup.lua)
  ------------------------------------------------------------------------------
  local btn_inspect_w = 142
  local switch_w = 64
  local right_controls_w = btn_inspect_w + switch_w + 8

  gfx.setfont(1, "Arial", 19, 'b')
  set_color(0.95, 0.95, 0.97, 1)
  gfx.x, gfx.y = pad, cur_y
  gfx.drawstr(truncate_text(T("header_title"), win_w - pad * 2 - right_controls_w - 10))

  draw_lang_switch(win_w - pad - btn_inspect_w - switch_w - 8, cur_y - 2, switch_w, 25, mouse_clicked)

  gfx.setfont(1, "Arial", 14)
  if draw_button(show_raw_modal and T("btn_back_menu") or T("btn_view_raw"), win_w - pad - btn_inspect_w, cur_y - 2, btn_inspect_w, 25, {0.22, 0.25, 0.30}, {0.85, 0.9, 1.0}, mouse_clicked) then
    show_raw_modal = not show_raw_modal
  end

  cur_y = cur_y + 32

  -- MODO VISUALIZAÇÃO DO ARQUIVO BRUTO (__startup.lua)
  if show_raw_modal then
    gfx.setfont(1, "Arial", 14)
    set_color(0.7, 0.75, 0.8, 1)
    gfx.x, gfx.y = pad, cur_y
    gfx.drawstr(truncate_text(T("raw_path_prefix") .. startup_file, win_w - pad * 2))
    cur_y = cur_y + 23

    local box_h = win_h - cur_y - 46
    set_color(0.09, 0.10, 0.11, 1)
    gfx.rect(pad, cur_y, win_w - pad * 2, box_h, 1)
    set_color(0.3, 0.32, 0.36, 1)
    gfx.rect(pad, cur_y, win_w - pad * 2, box_h, 0)

    gfx.setfont(1, "Consolas", 14)
    set_color(0.85, 0.88, 0.9, 1)
    local text_y = cur_y + 8
    local display_text = raw_file_content ~= "" and raw_file_content or T("raw_not_created")
    for line in display_text:gmatch("([^\n]*)\n?") do
      if text_y < cur_y + box_h - 17 then
        gfx.x, gfx.y = pad + 8, text_y
        gfx.drawstr(truncate_text(line, win_w - pad * 2 - 16))
        text_y = text_y + 17
      end
    end

    gfx.setfont(1, "Arial", 14)
    if draw_button(T("btn_open_folder"), pad, win_h - 36, 275, 25, {0.22, 0.28, 0.35}, {1, 1, 1}, mouse_clicked) then
      if r.CF_ShellExecute then
        r.CF_ShellExecute(scripts_dir)
      else
        set_status("folder_path_msg", {0.7, 0.85, 1.0}, scripts_dir)
      end
    end

    mouse_cap_last = gfx.mouse_cap
    gfx.update()
    r.defer(main)
    return
  end

  ------------------------------------------------------------------------------
  -- AVISO DE CÓDIGO PRÉ-EXISTENTE PROTEGIDO
  ------------------------------------------------------------------------------
  if has_external_code then
    local banner_h = 40
    set_color(0.18, 0.24, 0.32, 1)
    gfx.rect(pad, cur_y, win_w - pad * 2, banner_h, 1)
    set_color(0.32, 0.48, 0.68, 1)
    gfx.rect(pad, cur_y, win_w - pad * 2, banner_h, 0)

    gfx.setfont(1, "Arial", 14, 'b')
    set_color(0.55, 0.82, 1.0, 1)
    gfx.x, gfx.y = pad + 8, cur_y + 4
    gfx.drawstr(truncate_text(T("ext_warn_title"), win_w - pad * 2 - 16))

    gfx.setfont(1, "Arial", 13)
    set_color(0.8, 0.85, 0.9, 1)
    gfx.x, gfx.y = pad + 8, cur_y + 21
    gfx.drawstr(truncate_text(T("ext_warn_preview") .. external_preview, win_w - pad * 2 - 16))

    cur_y = cur_y + banner_h + 10
  end

  ------------------------------------------------------------------------------
  -- ÁREA DE ADIÇÃO DE NOVO COMMAND ID
  ------------------------------------------------------------------------------
  gfx.setfont(1, "Arial", 14, 'b')
  set_color(0.85, 0.85, 0.88, 1)
  gfx.x, gfx.y = pad, cur_y
  gfx.drawstr(T("add_section_title"))
  cur_y = cur_y + 21

  local btn_add_w = 90
  local btn_paste_w = 68
  local input_w = win_w - pad * 2 - btn_add_w - btn_paste_w - 12
  local input_h = 29

  if mouse_clicked then
    input_focused = point_in_rect(gfx.mouse_x, gfx.mouse_y, pad, cur_y, input_w, input_h)
  end

  if input_focused and char > 0 then
    if char == 8 then
      input_id = input_id:sub(1, -2)
    elseif char == 13 then
      add_current_id()
    elseif char == 22 then
      if r.CF_GetClipboard then
        input_id = r.CF_GetClipboard()
      end
    elseif char >= 32 and char <= 126 then
      input_id = input_id .. string.char(char)
    end
  end

  set_color(0.09, 0.09, 0.11, 1)
  gfx.rect(pad, cur_y, input_w, input_h, 1)
  if input_focused then
    set_color(0.35, 0.65, 0.95, 1)
  else
    set_color(0.35, 0.35, 0.38, 1)
  end
  gfx.rect(pad, cur_y, input_w, input_h, 0)

  gfx.setfont(1, "Consolas", 15)
  set_color(0.95, 0.95, 0.95, 1)
  cursor_blink = (cursor_blink + 1) % 30
  local caret = (input_focused and cursor_blink < 15) and "|" or ""
  gfx.x, gfx.y = pad + 8, cur_y + 6
  if input_id == "" and not input_focused then
    set_color(0.45, 0.45, 0.5, 1)
    gfx.drawstr(T("input_placeholder"))
  else
    gfx.drawstr(truncate_text(input_id .. caret, input_w - 14))
  end

  gfx.setfont(1, "Arial", 14)
  local paste_x = pad + input_w + 6
  if draw_button(T("btn_paste"), paste_x, cur_y, btn_paste_w, input_h, {0.24, 0.25, 0.28}, {0.9, 0.9, 0.9}, mouse_clicked) then
    if r.CF_GetClipboard then
      input_id = r.CF_GetClipboard():match("^%s*(.-)%s*$")
      input_focused = true
    else
      input_focused = true
      set_status("paste_fallback", {0.8, 0.8, 0.4})
    end
  end

  local add_x = paste_x + btn_paste_w + 6
  if draw_button(T("btn_add"), add_x, cur_y, btn_add_w, input_h, {0.20, 0.52, 0.34}, {1, 1, 1}, mouse_clicked) then
    add_current_id()
  end

  cur_y = cur_y + input_h + 6

  gfx.setfont(1, "Arial", 13, 'i')
  local preview_trim = input_id:match("^%s*(.-)%s*$")
  if preview_trim ~= "" then
    local found_name = get_action_name(preview_trim)
    if found_name then
      set_color(0.45, 0.85, 0.55, 1)
      gfx.x, gfx.y = pad, cur_y
      gfx.drawstr(truncate_text(T("action_detected") .. found_name, win_w - pad * 2))
    else
      set_color(0.85, 0.45, 0.45, 1)
      gfx.x, gfx.y = pad, cur_y
      gfx.drawstr(T("id_not_found"))
    end
  else
    set_color(0.55, 0.55, 0.6, 1)
    gfx.x, gfx.y = pad, cur_y
    gfx.drawstr(truncate_text(T("tip_text"), win_w - pad * 2))
  end

  cur_y = cur_y + 23

  ------------------------------------------------------------------------------
  -- LISTA DE AÇÕES CONFIGURADAS
  ------------------------------------------------------------------------------
  gfx.setfont(1, "Arial", 14, 'b')
  set_color(0.85, 0.85, 0.88, 1)
  gfx.x, gfx.y = pad, cur_y
  gfx.drawstr(string.format(T("list_title_fmt"), #actions_list))
  cur_y = cur_y + 21

  local footer_h = 33
  local list_h = win_h - cur_y - footer_h - 8
  set_color(0.10, 0.11, 0.12, 1)
  gfx.rect(pad, cur_y, win_w - pad * 2, list_h, 1)
  set_color(0.28, 0.29, 0.32, 1)
  gfx.rect(pad, cur_y, win_w - pad * 2, list_h, 0)

  local row_h = 36
  local visible_rows = math.max(1, math.floor(list_h / row_h))
  local max_scroll = math.max(0, #actions_list - visible_rows)
  scroll_offset = math.max(0, math.min(scroll_offset, max_scroll))

  if #actions_list == 0 then
    gfx.setfont(1, "Arial", 14)
    set_color(0.5, 0.52, 0.55, 1)
    local empty_txt = T("empty_list")
    local tw, th = gfx.measurestr(empty_txt)
    gfx.x = pad + (win_w - pad * 2 - tw) / 2
    gfx.y = cur_y + (list_h - th) / 2
    gfx.drawstr(empty_txt)
  else
    for i = 1 + scroll_offset, math.min(#actions_list, scroll_offset + visible_rows) do
      local item = actions_list[i]
      local item_display_name = item.fallback_key and T(item.fallback_key) or item.name
      local ry = cur_y + (i - 1 - scroll_offset) * row_h

      if i % 2 == 0 then
        set_color(0.14, 0.15, 0.17, 1)
      else
        set_color(0.12, 0.13, 0.15, 1)
      end
      gfx.rect(pad + 1, ry + 1, win_w - pad * 2 - 2, row_h - 2, 1)

      gfx.setfont(1, "Arial", 14, 'b')
      set_color(0.92, 0.92, 0.95, 1)
      gfx.x, gfx.y = pad + 8, ry + 4
      local ctrl_area_w = 138
      gfx.drawstr(truncate_text(string.format("%d. %s", i, item_display_name), win_w - pad * 2 - ctrl_area_w - 16))

      gfx.setfont(1, "Consolas", 12)
      set_color(0.55, 0.65, 0.75, 1)
      gfx.x, gfx.y = pad + 22, ry + 20
      gfx.drawstr("ID: " .. item.id)

      gfx.setfont(1, "Arial", 13, 'b')
      local bx = win_w - pad - 130
      local by = ry + 6
      local bh = 24

      if draw_button("Run", bx, by, 36, bh, {0.22, 0.32, 0.42}, {0.9, 0.95, 1}, mouse_clicked) then
        local cmd_num = r.NamedCommandLookup(item.id)
        if cmd_num > 0 then
          r.Main_OnCommand(cmd_num, 0)
          set_status("status_run_now", {0.4, 0.8, 1.0}, item_display_name)
        end
      end

      if draw_button("▲", bx + 40, by, 24, bh, {0.22, 0.23, 0.26}, {0.9, 0.9, 0.9}, mouse_clicked) and i > 1 then
        actions_list[i], actions_list[i - 1] = actions_list[i - 1], actions_list[i]
        save_startup_file()
      end

      if draw_button("▼", bx + 67, by, 24, bh, {0.22, 0.23, 0.26}, {0.9, 0.9, 0.9}, mouse_clicked) and i < #actions_list then
        actions_list[i], actions_list[i + 1] = actions_list[i + 1], actions_list[i]
        save_startup_file()
      end

      if draw_button("X", bx + 96, by, 26, bh, {0.55, 0.20, 0.20}, {1, 0.9, 0.9}, mouse_clicked) then
        table.remove(actions_list, i)
        save_startup_file()
        set_status("status_removed", {0.9, 0.65, 0.3}, item_display_name)
        break
      end
    end
  end

  ------------------------------------------------------------------------------
  -- BARRA DE STATUS INFERIOR
  ------------------------------------------------------------------------------
  gfx.setfont(1, "Arial", 13)
  set_color(status_color[1], status_color[2], status_color[3], 1)
  gfx.x, gfx.y = pad, win_h - 25
  gfx.drawstr(truncate_text(get_status_text(), win_w - pad * 2))

  mouse_cap_last = gfx.mouse_cap
  gfx.update()
  r.defer(main)
end

-- Inicialização
read_startup_file()
gfx.init(WIN_TITLE, win_w, win_h, 0)
main()
