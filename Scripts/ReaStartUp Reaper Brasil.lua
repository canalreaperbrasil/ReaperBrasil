-- @description Gerenciador de Ações de Inicialização (Startup Manager)
-- @author Reaper Brasil
-- @version 1.0.1
-- @about
--   Gerencia ações executadas automaticamente ao abrir o REAPER através do arquivo __startup.lua.
--   Não requer extensões externas (Lua nativo / gfx) e preserva códigos pré-existentes no __startup.lua.

local r = reaper

-- Caminhos e Tags de Proteção
local sep = package.config:sub(1, 1)
local resource_path = r.GetResourcePath()
local scripts_dir = resource_path .. sep .. "Scripts"
local startup_file = scripts_dir .. sep .. "__startup.lua"

local TAG_START = "-- [RB_STARTUP_MANAGER_BEGIN]"
local TAG_END   = "-- [RB_STARTUP_MANAGER_END]"

-- Estado da Interface
local win_w, win_h = 560, 440
local input_id = ""
local input_focused = true
local status_msg = "Cole um Command ID da Action List (ex: 40042 ou _RS...)"
local status_color = {0.7, 0.7, 0.7}

local actions_list = {}      -- Lista gerenciada pelo script: { {id = "...", name = "..."}, ... }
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
  if not cmd_str or cmd_str == "" then return nil end
  cmd_str = cmd_str:match("^%s*(.-)%s*$") -- trim
  local num_id = r.NamedCommandLookup(cmd_str)
  if num_id and num_id > 0 then
    local name = r.kbd_getTextFromCmd(num_id, 0)
    if name and name ~= "" then
      return name
    else
      return "Ação válida (sem descrição textual)"
    end
  end
  return nil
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

    -- CORREÇÃO: Lê corretamente os itens gravados com table.insert(cmds, "ID")
    for cmd_id in managed_block:gmatch('table%.insert%(%s*cmds%s*,%s*"([^"]+)"%s*%)') do
      local resolved_name = get_action_name(cmd_id) or "(Ação não encontrada no sistema)"
      table.insert(actions_list, { id = cmd_id, name = resolved_name })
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
    local safe_id = item.id:gsub('"', '\\"')
    local safe_name = item.name:gsub('"', '\\"'):gsub("[\r\n]", " ")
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
    status_msg = "Salvo com sucesso em __startup.lua!"
    status_color = {0.3, 0.85, 0.45}
  else
    status_msg = "Erro ao salvar arquivo: " .. tostring(err)
    status_color = {0.9, 0.3, 0.3}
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
    status_msg = "Digite ou cole um Command ID primeiro."
    status_color = {0.9, 0.6, 0.2}
    return
  end

  local act_name = get_action_name(clean_id)
  if not act_name then
    status_msg = "ID inválido ou não encontrado na Action List: " .. clean_id
    status_color = {0.9, 0.35, 0.35}
    return
  end

  table.insert(actions_list, { id = clean_id, name = act_name })
  input_id = ""
  save_startup_file()
  status_msg = "Adicionado: " .. act_name
  status_color = {0.3, 0.85, 0.45}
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

  win_w, win_h = gfx.w, gfx.h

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
  -- CABEÇALHO
  ------------------------------------------------------------------------------
  gfx.setfont(1, "Arial", 18, 'b')
  set_color(0.95, 0.95, 0.97, 1)
  gfx.x, gfx.y = pad, cur_y
  gfx.drawstr("Gerenciador de Inicialização (__startup.lua)")

  gfx.setfont(1, "Arial", 13)
  local btn_inspect_w = 135
  if draw_button(show_raw_modal and "Voltar ao Menu" or "Ver __startup.lua", win_w - pad - btn_inspect_w, cur_y - 2, btn_inspect_w, 24, {0.22, 0.25, 0.30}, {0.85, 0.9, 1.0}, mouse_clicked) then
    show_raw_modal = not show_raw_modal
  end

  cur_y = cur_y + 30

  -- MODO VISUALIZAÇÃO DO ARQUIVO BRUTO (__startup.lua)
  if show_raw_modal then
    gfx.setfont(1, "Arial", 13)
    set_color(0.7, 0.75, 0.8, 1)
    gfx.x, gfx.y = pad, cur_y
    gfx.drawstr("Conteúdo atual em: " .. startup_file)
    cur_y = cur_y + 22

    local box_h = win_h - cur_y - 45
    set_color(0.09, 0.10, 0.11, 1)
    gfx.rect(pad, cur_y, win_w - pad * 2, box_h, 1)
    set_color(0.3, 0.32, 0.36, 1)
    gfx.rect(pad, cur_y, win_w - pad * 2, box_h, 0)

    gfx.setfont(1, "Consolas", 13)
    set_color(0.85, 0.88, 0.9, 1)
    local text_y = cur_y + 8
    local display_text = raw_file_content ~= "" and raw_file_content or "(O arquivo __startup.lua ainda não foi criado.)"
    for line in display_text:gmatch("([^\n]*)\n?") do
      if text_y < cur_y + box_h - 16 then
        gfx.x, gfx.y = pad + 8, text_y
        gfx.drawstr(truncate_text(line, win_w - pad * 2 - 16))
        text_y = text_y + 16
      end
    end

    gfx.setfont(1, "Arial", 13)
    if draw_button("Abrir pasta Scripts no Explorer/Finder", pad, win_h - 36, 250, 24, {0.22, 0.28, 0.35}, {1, 1, 1}, mouse_clicked) then
      if r.CF_ShellExecute then
        r.CF_ShellExecute(scripts_dir)
      else
        status_msg = "Caminho: " .. scripts_dir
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
    local banner_h = 38
    set_color(0.18, 0.24, 0.32, 1)
    gfx.rect(pad, cur_y, win_w - pad * 2, banner_h, 1)
    set_color(0.32, 0.48, 0.68, 1)
    gfx.rect(pad, cur_y, win_w - pad * 2, banner_h, 0)

    gfx.setfont(1, "Arial", 13, 'b')
    set_color(0.55, 0.82, 1.0, 1)
    gfx.x, gfx.y = pad + 8, cur_y + 4
    gfx.drawstr("Proteção Ativa: Seu __startup.lua já possui códigos externos (preservados).")

    gfx.setfont(1, "Arial", 12)
    set_color(0.8, 0.85, 0.9, 1)
    gfx.x, gfx.y = pad + 8, cur_y + 20
    gfx.drawstr(truncate_text("Trecho detectado: " .. external_preview, win_w - pad * 2 - 16))

    cur_y = cur_y + banner_h + 10
  end

  ------------------------------------------------------------------------------
  -- ÁREA DE ADIÇÃO DE NOVO COMMAND ID
  ------------------------------------------------------------------------------
  gfx.setfont(1, "Arial", 13, 'b')
  set_color(0.85, 0.85, 0.88, 1)
  gfx.x, gfx.y = pad, cur_y
  gfx.drawstr("Adicionar Ação (Command ID):")
  cur_y = cur_y + 20

  local btn_add_w = 85
  local btn_paste_w = 65
  local input_w = win_w - pad * 2 - btn_add_w - btn_paste_w - 12
  local input_h = 28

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

  gfx.setfont(1, "Consolas", 14)
  set_color(0.95, 0.95, 0.95, 1)
  cursor_blink = (cursor_blink + 1) % 30
  local caret = (input_focused and cursor_blink < 15) and "|" or ""
  gfx.x, gfx.y = pad + 8, cur_y + 6
  if input_id == "" and not input_focused then
    set_color(0.45, 0.45, 0.5, 1)
    gfx.drawstr("Ex: 40042 ou _RS7d3c...")
  else
    gfx.drawstr(truncate_text(input_id .. caret, input_w - 14))
  end

  gfx.setfont(1, "Arial", 13)
  local paste_x = pad + input_w + 6
  if draw_button("Colar", paste_x, cur_y, btn_paste_w, input_h, {0.24, 0.25, 0.28}, {0.9, 0.9, 0.9}, mouse_clicked) then
    if r.CF_GetClipboard then
      input_id = r.CF_GetClipboard():match("^%s*(.-)%s*$")
      input_focused = true
    else
      input_focused = true
      status_msg = "Clique na caixa e pressione Ctrl+V (ou Cmd+V) para colar."
      status_color = {0.8, 0.8, 0.4}
    end
  end

  local add_x = paste_x + btn_paste_w + 6
  if draw_button("Adicionar", add_x, cur_y, btn_add_w, input_h, {0.20, 0.52, 0.34}, {1, 1, 1}, mouse_clicked) then
    add_current_id()
  end

  cur_y = cur_y + input_h + 6

  gfx.setfont(1, "Arial", 12, 'i')
  local preview_trim = input_id:match("^%s*(.-)%s*$")
  if preview_trim ~= "" then
    local found_name = get_action_name(preview_trim)
    if found_name then
      set_color(0.45, 0.85, 0.55, 1)
      gfx.x, gfx.y = pad, cur_y
      gfx.drawstr(truncate_text("Ação detectada: " .. found_name, win_w - pad * 2))
    else
      set_color(0.85, 0.45, 0.45, 1)
      gfx.x, gfx.y = pad, cur_y
      gfx.drawstr("ID não encontrado na Action List.")
    end
  else
    set_color(0.55, 0.55, 0.6, 1)
    gfx.x, gfx.y = pad, cur_y
    gfx.drawstr("Dica: Na Action List, clique com o botão direito na ação > Copy selected action command ID")
  end

  cur_y = cur_y + 22

  ------------------------------------------------------------------------------
  -- LISTA DE AÇÕES CONFIGURADAS
  ------------------------------------------------------------------------------
  gfx.setfont(1, "Arial", 13, 'b')
  set_color(0.85, 0.85, 0.88, 1)
  gfx.x, gfx.y = pad, cur_y
  gfx.drawstr(string.format("Ações na Inicialização (%d) — Ordem de execução:", #actions_list))
  cur_y = cur_y + 20

  local footer_h = 32
  local list_h = win_h - cur_y - footer_h - 8
  set_color(0.10, 0.11, 0.12, 1)
  gfx.rect(pad, cur_y, win_w - pad * 2, list_h, 1)
  set_color(0.28, 0.29, 0.32, 1)
  gfx.rect(pad, cur_y, win_w - pad * 2, list_h, 0)

  local row_h = 34
  local visible_rows = math.floor(list_h / row_h)
  local max_scroll = math.max(0, #actions_list - visible_rows)
  scroll_offset = math.max(0, math.min(scroll_offset, max_scroll))

  if #actions_list == 0 then
    gfx.setfont(1, "Arial", 13)
    set_color(0.5, 0.52, 0.55, 1)
    local empty_txt = "Nenhuma ação adicionada por este gerenciador ainda."
    local tw, th = gfx.measurestr(empty_txt)
    gfx.x = pad + (win_w - pad * 2 - tw) / 2
    gfx.y = cur_y + (list_h - th) / 2
    gfx.drawstr(empty_txt)
  else
    for i = 1 + scroll_offset, math.min(#actions_list, scroll_offset + visible_rows) do
      local item = actions_list[i]
      local ry = cur_y + (i - 1 - scroll_offset) * row_h

      if i % 2 == 0 then
        set_color(0.14, 0.15, 0.17, 1)
      else
        set_color(0.12, 0.13, 0.15, 1)
      end
      gfx.rect(pad + 1, ry + 1, win_w - pad * 2 - 2, row_h - 2, 1)

      gfx.setfont(1, "Arial", 13, 'b')
      set_color(0.92, 0.92, 0.95, 1)
      gfx.x, gfx.y = pad + 8, ry + 4
      local ctrl_area_w = 135
      gfx.drawstr(truncate_text(string.format("%d. %s", i, item.name), win_w - pad * 2 - ctrl_area_w - 16))

      gfx.setfont(1, "Consolas", 11)
      set_color(0.55, 0.65, 0.75, 1)
      gfx.x, gfx.y = pad + 22, ry + 19
      gfx.drawstr("ID: " .. item.id)

      gfx.setfont(1, "Arial", 12, 'b')
      local bx = win_w - pad - 128
      local by = ry + 5
      local bh = 24

      if draw_button("Run", bx, by, 34, bh, {0.22, 0.32, 0.42}, {0.9, 0.95, 1}, mouse_clicked) then
        local cmd_num = r.NamedCommandLookup(item.id)
        if cmd_num > 0 then
          r.Main_OnCommand(cmd_num, 0)
          status_msg = "Executado agora: " .. item.name
          status_color = {0.4, 0.8, 1.0}
        end
      end

      if draw_button("▲", bx + 38, by, 24, bh, {0.22, 0.23, 0.26}, {0.9, 0.9, 0.9}, mouse_clicked) and i > 1 then
        actions_list[i], actions_list[i - 1] = actions_list[i - 1], actions_list[i]
        save_startup_file()
      end

      if draw_button("▼", bx + 65, by, 24, bh, {0.22, 0.23, 0.26}, {0.9, 0.9, 0.9}, mouse_clicked) and i < #actions_list then
        actions_list[i], actions_list[i + 1] = actions_list[i + 1], actions_list[i]
        save_startup_file()
      end

      if draw_button("X", bx + 94, by, 26, bh, {0.55, 0.20, 0.20}, {1, 0.9, 0.9}, mouse_clicked) then
        local removed_name = item.name
        table.remove(actions_list, i)
        save_startup_file()
        status_msg = "Removido: " .. removed_name
        status_color = {0.9, 0.65, 0.3}
        break
      end
    end
  end

  ------------------------------------------------------------------------------
  -- BARRA DE STATUS INFERIOR
  ------------------------------------------------------------------------------
  gfx.setfont(1, "Arial", 12)
  set_color(status_color[1], status_color[2], status_color[3], 1)
  gfx.x, gfx.y = pad, win_h - 24
  gfx.drawstr(truncate_text(status_msg, win_w - pad * 2))

  mouse_cap_last = gfx.mouse_cap
  gfx.update()
  r.defer(main)
end

-- Inicialização
read_startup_file()
gfx.init("Reaper Brasil - Startup Manager", win_w, win_h, 0)
main()
