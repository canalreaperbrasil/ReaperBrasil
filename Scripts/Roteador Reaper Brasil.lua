-- @description Roteador Reaper Brasil
-- @author Reaper Brasil
-- @version 1.0.6
-- @about Utilitário de roteamento rápido para REAPER com interface ReaImGui moderna (Deep Midnight Blue + Custom DrawList UI), layout compacto e denso, bilíngue (PT/EN), banner gráfico, ícones de Vídeo Tutorial e Manual, Modo Reduzido, Folder, Sidechain (Áudio + MIDI), Processamento Paralelo, Canais Auxiliares (com opção -inf memorizada por canal), Reordenação por Drag & Drop, Restaurar Fábrica e Executar ao Iniciar. Verifica e abre o ReaPack automaticamente caso o ReaImGui não esteja instalado.
-- @provides
--   [nomain] roteador_logo.png

--------------------------------------------------
-- VERIFICAÇÃO DO REAIMGUI + REAPACK (SEM SHIMS)
--------------------------------------------------
if not reaper.ImGui_CreateContext then
    if reaper.ReaPack_BrowsePackages then
        local choice = reaper.ShowMessageBox(
            "This script requires the ReaImGui extension.\n" ..
            "Este script requer a extensão ReaImGui.\n\n" ..
            "Open ReaPack now to install \"ReaImGui: ReaScript binding for Dear ImGui\"?\n" ..
            "Abrir o ReaPack agora para instalar o \"ReaImGui: ReaScript binding for Dear ImGui\"?",
            "Roteador Reaper Brasil - Missing Requirement / Requisito Ausente", 4 -- Sim / Não
        )
        if choice == 6 then -- Clicou em Sim / OK
            reaper.ReaPack_BrowsePackages("ReaImGui: ReaScript binding for Dear ImGui")
        end
    else
        reaper.ShowMessageBox(
            "This script requires the ReaImGui extension.\n" ..
            "Este script requer a extensão ReaImGui.\n\n" ..
            "Install ReaPack and then install ReaImGui, or use the Reaper Brasil installer.",
            "Roteador Reaper Brasil - Missing Requirement / Requisito Ausente", 0
        )
    end
    return
end

-- ============================================================================
-- LINKS EXTERNOS (VÍDEO TUTORIAL E MANUAL)
-- ============================================================================
local URL_VIDEO_TUTORIAL_PT = "https://youtu.be/XreEK-z5MjA"
local URL_VIDEO_TUTORIAL_EN = "https://youtu.be/dv25NpZ1em4"
local URL_MANUAL_PDF        = "https://ticianodamore.com/downloads/RotRBrManual.pdf"

-- ============================================================================
-- CONFIGURAÇÕES E ESTADO GLOBAL
-- ============================================================================
local EXT_SECTION = "ReaperBrasil_Roteador"
local saved_lang = reaper.GetExtState(EXT_SECTION, "lang")
local current_lang = (saved_lang == "EN") and "EN" or "PT"

local CHILD_BORDER_FLAG = (reaper.ImGui_ChildFlags_Borders and reaper.ImGui_ChildFlags_Borders()) or 1
local CHILD_NONE_FLAG   = (reaper.ImGui_ChildFlags_None and reaper.ImGui_ChildFlags_None()) or 0
local CARD_WIN_FLAGS    = (reaper.ImGui_WindowFlags_NoScrollbar and reaper.ImGui_WindowFlags_NoScrollbar() or 0)
                        | (reaper.ImGui_WindowFlags_NoScrollWithMouse and reaper.ImGui_WindowFlags_NoScrollWithMouse() or 0)

-- Detecta diretório atual do script para carregar o banner gráfico
local _, script_full_path, _, _, _, _, context_str = reaper.get_action_context()
local script_dir = script_full_path:match("^(.*[\\/])") or ""

-- Detecta se o script foi disparado automaticamente pelo __startup.lua do REAPER
local is_startup_launch = (type(context_str) == "string" and context_str:find("RB_ROTEADOR_STARTUP", 1, true) ~= nil)
                       or (reaper.GetExtState(EXT_SECTION, "launching_from_startup") == "1")
if reaper.GetExtState(EXT_SECTION, "launching_from_startup") == "1" then
    reaper.SetExtState(EXT_SECTION, "launching_from_startup", "", false)
end

local MIN_WIDTH, MIN_HEIGHT = 760, 500
local INIT_WIDTH, INIT_HEIGHT = 820, 680

local COMPACT_MIN_WIDTH, COMPACT_MIN_HEIGHT = 240, 380
local COMPACT_INIT_WIDTH, COMPACT_INIT_HEIGHT = 265, 580

-- Fila de ações adiadas para executar fora do ciclo de BeginPopupModal
local pending_deferred_action = nil

local function QueueDeferredAction(fn)
    pending_deferred_action = fn
end

-- Helpers para carregar/salvar posição e tamanho separados por modo (Expandido vs Reduzido)
local function LoadSavedRect(key_prefix, def_w, def_h)
    local x = tonumber(reaper.GetExtState(EXT_SECTION, key_prefix .. "_x"))
    local y = tonumber(reaper.GetExtState(EXT_SECTION, key_prefix .. "_y"))
    local w = tonumber(reaper.GetExtState(EXT_SECTION, key_prefix .. "_w"))
    local h = tonumber(reaper.GetExtState(EXT_SECTION, key_prefix .. "_h"))
    return {
        x = x,
        y = y,
        w = (w and w > 100) and w or def_w,
        h = (h and h > 100) and h or def_h
    }
end

local function SaveRectToExtState(key_prefix, rect)
    if rect.x and rect.y then
        reaper.SetExtState(EXT_SECTION, key_prefix .. "_x", tostring(math.floor(rect.x)), true)
        reaper.SetExtState(EXT_SECTION, key_prefix .. "_y", tostring(math.floor(rect.y)), true)
    end
    if rect.w and rect.h then
        reaper.SetExtState(EXT_SECTION, key_prefix .. "_w", tostring(math.floor(rect.w)), true)
        reaper.SetExtState(EXT_SECTION, key_prefix .. "_h", tostring(math.floor(rect.h)), true)
    end
end

local expanded_rect = LoadSavedRect("exp_rect_v2", INIT_WIDTH, INIT_HEIGHT)
local compact_rect = LoadSavedRect("cmp_rect_v2", COMPACT_INIT_WIDTH, COMPACT_INIT_HEIGHT)

local saved_compact = reaper.GetExtState(EXT_SECTION, "compact_mode")
local is_compact_mode = is_startup_launch or (saved_compact == "1")

local cur_win_x, cur_win_y = nil, nil
local cur_win_w, cur_win_h = nil, nil
local pending_restore_rect = is_compact_mode and compact_rect or expanded_rect

local ctx = reaper.ImGui_CreateContext("Roteador Reaper Brasil")

-- Hierarquia tipográfica compacta e nítida
local font_regular = reaper.ImGui_CreateFont("Segoe UI", 14)
local font_bold    = reaper.ImGui_CreateFont("Segoe UI Semibold", 15)
local font_small   = reaper.ImGui_CreateFont("Segoe UI", 12)
reaper.ImGui_Attach(ctx, font_regular)
reaper.ImGui_Attach(ctx, font_bold)
reaper.ImGui_Attach(ctx, font_small)

-- Helper compatível com ReaImGui v0.10+ (3 args) e v0.9.x (2 args)
local function PushFontSafe(font, size)
    local ok = pcall(reaper.ImGui_PushFont, ctx, font, size)
    if not ok then
        reaper.ImGui_PushFont(ctx, font)
    end
end

-- ============================================================================
-- PALETA DE CORES: DEEP MIDNIGHT BLUE + MODERN STUDIO GLOW
-- ============================================================================
local THEME = {
    win_bg          = 0x080D18FF,
    header_top      = 0x0E172BFF,
    header_bot      = 0x080D18FF,
    card_bg         = 0x101A2EFF,
    card_bg_hover   = 0x15223DFF,
    popup_bg        = 0x0B1222FF,
    title_bg        = 0x060A12FF,
    title_bg_active = 0x0B1324FF,

    border          = 0x1F304FFF,
    border_glow     = 0x38588FFF,
    separator       = 0x182640FF,

    text_primary    = 0xF1F5F9FF,
    text_muted      = 0x8AA0C4FF,
    accent_cyan     = 0x38BDF8FF,

    frame_bg        = 0x0A1120FF,
    frame_hovered   = 0x121F3AFF,
    frame_active    = 0x18294DFF,

    pill_bg         = 0x121E36FF,
    pill_hovered    = 0x1B2D50FF,
    pill_active     = 0x243B68FF,

    header          = 0x1A2B4DFF,
    header_hovered  = 0x243C69FF,
    header_active   = 0x2E4C85FF,

    check_mark      = 0x38BDF8FF,
    scrollbar_bg    = 0x080D18FF,
    scrollbar_grab  = 0x1F304FFF,
    scrollbar_hover = 0x304B7AFF,

    grad_folder     = { top = 0x2563EBFF, bot = 0x1D4ED8FF, hov_top = 0x3B82F6FF, hov_bot = 0x2563EBFF, glow = 0x60A5FAFF, accent = 0x60A5FAFF },
    grad_sc         = { top = 0xEA580CFF, bot = 0xC2410CFF, hov_top = 0xF97316FF, hov_bot = 0xEA580CFF, glow = 0xFDBA74FF, accent = 0xFB923CFF },
    grad_parallel   = { top = 0x0D9488FF, bot = 0x0F766EFF, hov_top = 0x14B8A6FF, hov_bot = 0x0D9488FF, glow = 0x5EEAD4FF, accent = 0x2DD4BFFF },
    grad_aux        = { top = 0x7C3AEDFF, bot = 0x6D28D9FF, hov_top = 0x8B5CF6FF, hov_bot = 0x7C3AEDFF, glow = 0xC4B5FDFF, accent = 0xA78BFAFF },
    grad_aux_all    = { top = 0x5B21B6FF, bot = 0x4C1D95FF, hov_top = 0x6D28D9FF, hov_bot = 0x5B21B6FF, glow = 0xA78BFAFF, accent = 0xA78BFAFF },
    grad_green      = { top = 0x16A34AFF, bot = 0x15803DFF, hov_top = 0x22C55EFF, hov_bot = 0x16A34AFF, glow = 0x86EFACFF, accent = 0x4ADE80FF },
    grad_danger     = { top = 0xDC2626FF, bot = 0x991B1BFF, hov_top = 0xEF4444FF, hov_bot = 0xDC2626FF, glow = 0xFCA5A5FF, accent = 0xF87171FF },

    btn_folder      = 0x1D4ED8FF,
    btn_folder_hov  = 0x2563EBFF,
    btn_sc          = 0xC2410CFF,
    btn_sc_hov      = 0xEA580CFF,
    btn_parallel    = 0x0F766EFF,
    btn_parallel_hov= 0x0D9488FF,
    btn_aux         = 0x6D28D9FF,
    btn_aux_hov     = 0x7C3AEDFF,
    btn_green       = 0x15803DFF,
    btn_green_hov   = 0x16A34AFF,
    btn_green_act   = 0x166534FF,
    btn_danger      = 0x991B1BFF,
    btn_danger_hov  = 0xDC2626FF,
    btn_danger_act  = 0x7F1D1DFF
}

local function PushMidnightBlueTheme()
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowRounding(), 12.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_ChildRounding(), 9.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameRounding(), 7.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_PopupRounding(), 10.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_ScrollbarRounding(), 8.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_GrabRounding(), 7.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowBorderSize(), 1.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_ChildBorderSize(), 1.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameBorderSize(), 1.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_PopupBorderSize(), 1.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowPadding(), 12.0, 10.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FramePadding(), 8.0, 4.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_ItemSpacing(), 6.0, 4.0)

    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_WindowBg(), THEME.win_bg)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ChildBg(), THEME.card_bg)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_PopupBg(), THEME.popup_bg)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_TitleBg(), THEME.title_bg)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_TitleBgActive(), THEME.title_bg_active)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_TitleBgCollapsed(), THEME.title_bg)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Border(), THEME.border)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Separator(), THEME.separator)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), THEME.text_primary)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_TextDisabled(), THEME.text_muted)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBg(), THEME.frame_bg)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBgHovered(), THEME.frame_hovered)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBgActive(), THEME.frame_active)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), 0x00000000)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), 0x00000000)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), 0x00000000)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Header(), THEME.header)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_HeaderHovered(), THEME.header_hovered)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_HeaderActive(), THEME.header_active)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_CheckMark(), THEME.check_mark)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ScrollbarBg(), THEME.scrollbar_bg)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ScrollbarGrab(), THEME.scrollbar_grab)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ScrollbarGrabHovered(), THEME.scrollbar_hover)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ScrollbarGrabActive(), THEME.accent_cyan)
end

local function PopMidnightBlueTheme()
    reaper.ImGui_PopStyleColor(ctx, 24)
    reaper.ImGui_PopStyleVar(ctx, 13)
end

-- ============================================================================
-- WIDGETS VETORIAIS CUSTOMIZADOS (DRAWLIST NATIVO EM LUA)
-- ============================================================================
local function LerpRGBA(c1, c2, t)
    local r1, g1, b1, a1 = (c1 >> 24) & 0xFF, (c1 >> 16) & 0xFF, (c1 >> 8) & 0xFF, c1 & 0xFF
    local r2, g2, b2, a2 = (c2 >> 24) & 0xFF, (c2 >> 16) & 0xFF, (c2 >> 8) & 0xFF, c2 & 0xFF
    local r = math.floor(r1 + (r2 - r1) * t + 0.5)
    local g = math.floor(g1 + (g2 - g1) * t + 0.5)
    local b = math.floor(b1 + (b2 - b1) * t + 0.5)
    local a = math.floor(a1 + (a2 - a1) * t + 0.5)
    return ((r & 0xFF) << 24) | ((g & 0xFF) << 16) | ((b & 0xFF) << 8) | (a & 0xFF)
end

local function BuildCustomGradientPalette(rgba)
    local base = (rgba & 0xFFFFFF00) | 0xFF
    local r = (base >> 24) & 0xFF
    local g = (base >> 16) & 0xFF
    local b = (base >> 8) & 0xFF

    local lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
    local text_col = (lum > 0.62) and 0x0F172AFF or 0xFFFFFFFF

    return {
        top      = base,
        bot      = LerpRGBA(base, 0x000000FF, 0.24),
        hov_top  = LerpRGBA(base, 0xFFFFFFFF, 0.16),
        hov_bot  = LerpRGBA(base, 0x000000FF, 0.10),
        glow     = LerpRGBA(base, 0xFFFFFFFF, 0.42),
        accent   = base,
        text_col = text_col
    }
end

local function GetCardButtonPalette(card, default_grad)
    if card and card.use_color and card.color_rgba then
        return BuildCustomGradientPalette(card.color_rgba)
    end
    return default_grad
end

local function DrawRoundedVerticalGradient(dl, x0, y0, x1, y1, top_col, bot_col, rounding)
    local w = x1 - x0
    local h = y1 - y0
    if w <= 0 or h <= 0 then return end

    local r = math.min(rounding, w * 0.5, h * 0.5)
    local steps = math.max(8, math.min(28, math.floor(h)))
    local step_h = h / steps

    for i = 0, steps - 1 do
        local t0 = i / steps
        local t1 = (i + 1) / steps
        local sy0 = y0 + i * step_h
        local sy1 = (i == steps - 1) and y1 or (y0 + (i + 1) * step_h)
        local mid_y = (sy0 + sy1) * 0.5

        local inset = 0.0
        if r > 0 then
            if mid_y < y0 + r then
                local dy = (y0 + r) - mid_y
                inset = r - math.sqrt(math.max(0.0, r * r - dy * dy))
            elseif mid_y > y1 - r then
                local dy = mid_y - (y1 - r)
                inset = r - math.sqrt(math.max(0.0, r * r - dy * dy))
            end
        end

        local c0 = LerpRGBA(top_col, bot_col, t0)
        local c1 = LerpRGBA(top_col, bot_col, t1)
        reaper.ImGui_DrawList_AddRectFilledMultiColor(dl, x0 + inset, sy0, x1 - inset, sy1, c0, c0, c1, c1)
    end
end

local function DrawVectorIcon(dl, icon_type, cx, cy, col)
    if not icon_type then return end
    if icon_type == "folder" then
        reaper.ImGui_DrawList_AddRectFilled(dl, cx - 5, cy - 2.5, cx + 5, cy + 4.5, col, 1.8)
        reaper.ImGui_DrawList_AddRectFilled(dl, cx - 5, cy - 4.5, cx - 1, cy - 2, col, 1.2)
    elseif icon_type == "sidechain" then
        reaper.ImGui_DrawList_AddLine(dl, cx - 5, cy - 2.5, cx + 4, cy - 2.5, col, 1.5)
        reaper.ImGui_DrawList_AddTriangleFilled(dl, cx + 5.5, cy - 2.5, cx + 1.8, cy - 5.2, cx + 1.8, cy + 0.2, col)
        reaper.ImGui_DrawList_AddLine(dl, cx + 5, cy + 2.5, cx - 4, cy + 2.5, col, 1.5)
        reaper.ImGui_DrawList_AddTriangleFilled(dl, cx - 5.5, cy + 2.5, cx - 1.8, cy - 0.2, cx - 1.8, cy + 5.2, col)
    elseif icon_type == "parallel" then
        reaper.ImGui_DrawList_AddLine(dl, cx - 5, cy - 2.5, cx + 5, cy - 2.5, col, 1.6)
        reaper.ImGui_DrawList_AddLine(dl, cx - 5, cy + 2.5, cx + 5, cy + 2.5, col, 1.6)
        reaper.ImGui_DrawList_AddCircleFilled(dl, cx - 2, cy - 2.5, 1.8, col)
        reaper.ImGui_DrawList_AddCircleFilled(dl, cx + 2, cy + 2.5, 1.8, col)
    elseif icon_type == "aux" then
        reaper.ImGui_DrawList_AddCircle(dl, cx, cy, 4.8, col, 16, 1.5)
        reaper.ImGui_DrawList_AddCircleFilled(dl, cx, cy, 2.0, col)
    elseif icon_type == "plus" then
        reaper.ImGui_DrawList_AddLine(dl, cx - 3.5, cy, cx + 3.5, cy, col, 1.8)
        reaper.ImGui_DrawList_AddLine(dl, cx, cy - 3.5, cx, cy + 3.5, col, 1.8)
    elseif icon_type == "video" then
        reaper.ImGui_DrawList_AddRectFilled(dl, cx - 6, cy - 4, cx + 2, cy + 4, col, 1.8)
        reaper.ImGui_DrawList_AddTriangleFilled(dl, cx + 2, cy, cx + 6.5, cy - 3.4, cx + 6.5, cy + 3.4, col)
    elseif icon_type == "help" then
        reaper.ImGui_DrawList_AddCircle(dl, cx, cy, 6.8, col, 24, 1.5)
        local q_w, q_h = reaper.ImGui_CalcTextSize(ctx, "?")
        reaper.ImGui_DrawList_AddText(dl, cx - math.floor(q_w * 0.5), cy - math.floor(q_h * 0.5), col, "?")
    end
end

local function DrawHeaderIconButton(id, icon_type, size, tooltip_text)
    local dl = reaper.ImGui_GetWindowDrawList(ctx)
    local sx, sy = reaper.ImGui_GetCursorScreenPos(ctx)
    local rounding = 7.0

    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameRounding(), rounding)
    local clicked = reaper.ImGui_InvisibleButton(ctx, id, size, size)
    reaper.ImGui_PopStyleVar(ctx, 1)

    local hovered = reaper.ImGui_IsItemHovered(ctx)
    local active = reaper.ImGui_IsItemActive(ctx)

    if hovered and reaper.ImGui_SetMouseCursor and reaper.ImGui_MouseCursor_Hand then
        reaper.ImGui_SetMouseCursor(ctx, reaper.ImGui_MouseCursor_Hand())
    end

    local bg_col = THEME.pill_bg
    local border_col = THEME.border
    local icon_col = THEME.text_muted

    if active then
        bg_col = THEME.pill_active
        border_col = THEME.accent_cyan
        icon_col = 0xFFFFFFFF
    elseif hovered then
        bg_col = THEME.pill_hovered
        border_col = THEME.accent_cyan
        icon_col = 0xFFFFFFFF
    end

    if hovered then
        reaper.ImGui_DrawList_AddRectFilled(dl, sx - 2, sy - 2, sx + size + 2, sy + size + 2, (THEME.accent_cyan & 0xFFFFFF00) | 0x26, rounding + 2.0)
    end

    reaper.ImGui_DrawList_AddRectFilled(dl, sx, sy, sx + size, sy + size, bg_col, rounding)
    reaper.ImGui_DrawList_AddRect(dl, sx, sy, sx + size, sy + size, border_col, rounding, 0, 1.0)

    local cx = sx + math.floor(size * 0.5)
    local cy = sy + math.floor(size * 0.5)
    DrawVectorIcon(dl, icon_type, cx, cy, icon_col)

    if hovered and tooltip_text and tooltip_text ~= "" then
        reaper.ImGui_SetTooltip(ctx, tooltip_text)
    end

    return clicked
end

local function DrawGradientButton(id, label, w, h, grad_palette, icon_type, custom_rounding)
    local dl = reaper.ImGui_GetWindowDrawList(ctx)
    local sx, sy = reaper.ImGui_GetCursorScreenPos(ctx)
    local rounding = custom_rounding or math.min(7.0, h * 0.32)

    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameRounding(), rounding)
    local clicked = reaper.ImGui_InvisibleButton(ctx, id, w, h)
    reaper.ImGui_PopStyleVar(ctx, 1)

    local hovered = reaper.ImGui_IsItemHovered(ctx)
    local active = reaper.ImGui_IsItemActive(ctx)

    if hovered and reaper.ImGui_SetMouseCursor and reaper.ImGui_MouseCursor_Hand then
        reaper.ImGui_SetMouseCursor(ctx, reaper.ImGui_MouseCursor_Hand())
    end

    local top_col = hovered and grad_palette.hov_top or grad_palette.top
    local bot_col = hovered and grad_palette.hov_bot or grad_palette.bot
    if active then
        top_col = grad_palette.bot
        bot_col = grad_palette.top
    end

    DrawRoundedVerticalGradient(dl, sx, sy, sx + w, sy + h, top_col, bot_col, rounding)
    reaper.ImGui_DrawList_AddLine(dl, sx + rounding, sy + 1, sx + w - rounding, sy + 1, 0xFFFFFF35, 1.0)

    local border_col = hovered and grad_palette.glow or ((grad_palette.glow & 0xFFFFFF00) | 0x70)
    reaper.ImGui_DrawList_AddRect(dl, sx, sy, sx + w, sy + h, border_col, rounding, 0, 1.0)

    local content_col = grad_palette.text_col or 0xFFFFFFFF
    local txt_w, txt_h = reaper.ImGui_CalcTextSize(ctx, label)
    local icon_space = icon_type and 15 or 0
    local total_content_w = txt_w + icon_space
    local start_content_x = sx + math.floor((w - total_content_w) * 0.5)
    local center_y = sy + math.floor(h * 0.5)

    if icon_type then
        DrawVectorIcon(dl, icon_type, start_content_x + 5, center_y, content_col)
        start_content_x = start_content_x + icon_space
    end

    reaper.ImGui_DrawList_AddText(dl, start_content_x, sy + math.floor((h - txt_h) * 0.5), content_col, label)
    return clicked
end

local function DrawPillButton(id, label, w, h, active_tint)
    local dl = reaper.ImGui_GetWindowDrawList(ctx)
    local sx, sy = reaper.ImGui_GetCursorScreenPos(ctx)
    local txt_w, txt_h = reaper.ImGui_CalcTextSize(ctx, label)
    if not w or w <= 0 then
        w = txt_w + 20
    end
    if not h or h <= 0 then
        h = reaper.ImGui_GetFrameHeight(ctx)
    end
    local rounding = math.floor(h * 0.5)

    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameRounding(), rounding)
    local clicked = reaper.ImGui_InvisibleButton(ctx, id, w, h)
    reaper.ImGui_PopStyleVar(ctx, 1)

    local hovered = reaper.ImGui_IsItemHovered(ctx)
    local active = reaper.ImGui_IsItemActive(ctx)

    if hovered and reaper.ImGui_SetMouseCursor and reaper.ImGui_MouseCursor_Hand then
        reaper.ImGui_SetMouseCursor(ctx, reaper.ImGui_MouseCursor_Hand())
    end

    local bg = THEME.pill_bg
    local border = THEME.border
    local txt_col = THEME.text_primary

    if active_tint then
        bg = hovered and 0x166534FF or 0x114226FF
        border = 0x4ADE80FF
        txt_col = 0xDCFCE7FF
    else
        if active then
            bg = THEME.pill_active
            border = THEME.accent_cyan
        elseif hovered then
            bg = THEME.pill_hovered
            border = THEME.border_glow
        end
    end

    reaper.ImGui_DrawList_AddRectFilled(dl, sx, sy, sx + w, sy + h, bg, rounding)
    reaper.ImGui_DrawList_AddRect(dl, sx, sy, sx + w, sy + h, border, rounding, 0, 1.0)
    reaper.ImGui_DrawList_AddText(dl, sx + math.floor((w - txt_w) * 0.5), sy + math.floor((h - txt_h) * 0.5), txt_col, label)

    return clicked
end

-- Caixinha toggle simples e compacta (17x17px com cantos arredondados e check vetorial)
local TOGGLE_BOX_SIZE = 17

local function DrawToggleSwitch(id, value, active_color, label_text)
    local dl = reaper.ImGui_GetWindowDrawList(ctx)
    local sx, sy = reaper.ImGui_GetCursorScreenPos(ctx)
    local frame_h = reaper.ImGui_GetFrameHeight(ctx)

    local box_size = TOGGLE_BOX_SIZE
    local box_y = sy + math.floor((frame_h - box_size) * 0.5)
    local rounding = 4.0

    local txt_w, txt_h = 0, 0
    if label_text and label_text ~= "" then
        txt_w, txt_h = reaper.ImGui_CalcTextSize(ctx, label_text)
    end
    local total_w = box_size + (txt_w > 0 and (6 + txt_w) or 0)

    local clicked = reaper.ImGui_InvisibleButton(ctx, id, total_w, frame_h)
    local hovered = reaper.ImGui_IsItemHovered(ctx)
    if clicked then
        value = not value
    end

    if hovered and reaper.ImGui_SetMouseCursor and reaper.ImGui_MouseCursor_Hand then
        reaper.ImGui_SetMouseCursor(ctx, reaper.ImGui_MouseCursor_Hand())
    end

    local on_col = active_color or THEME.accent_cyan
    local box_bg = value and on_col or (hovered and 0x1A2947FF or 0x0E1729FF)
    local box_border = value and 0xFFFFFF66 or (hovered and THEME.border_glow or THEME.border)

    reaper.ImGui_DrawList_AddRectFilled(dl, sx, box_y, sx + box_size, box_y + box_size, box_bg, rounding)
    reaper.ImGui_DrawList_AddRect(dl, sx, box_y, sx + box_size, box_y + box_size, box_border, rounding, 0, 1.1)

    if value then
        local r = (on_col >> 24) & 0xFF
        local g = (on_col >> 16) & 0xFF
        local b = (on_col >> 8) & 0xFF
        local lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
        local check_col = (lum > 0.65) and 0x080D18FF or 0xFFFFFFFF

        local x1 = sx + 4.0
        local y1 = box_y + 9.0
        local x2 = sx + 7.2
        local y2 = box_y + 12.2
        local x3 = sx + 13.0
        local y3 = box_y + 5.2
        reaper.ImGui_DrawList_AddLine(dl, x1, y1, x2, y2, check_col, 2.0)
        reaper.ImGui_DrawList_AddLine(dl, x2, y2, x3, y3, check_col, 2.0)
    end

    if txt_w > 0 then
        local t_col = value and THEME.text_primary or THEME.text_muted
        reaper.ImGui_DrawList_AddText(dl, sx + box_size + 6, sy + math.floor((frame_h - txt_h) * 0.5), t_col, label_text)
    end

    return clicked, value
end

local function DrawSectionHeader(accent_col, title_text, compact_mode)
    local dl = reaper.ImGui_GetWindowDrawList(ctx)
    local sx, sy = reaper.ImGui_GetCursorScreenPos(ctx)
    local frame_h = compact_mode and 18 or reaper.ImGui_GetFrameHeight(ctx)
    local cy = sy + math.floor(frame_h * 0.5)

    local glow_col = (accent_col & 0xFFFFFF00) | 0x38
    reaper.ImGui_DrawList_AddCircleFilled(dl, sx + 4, cy, 5.5, glow_col, 16)
    reaper.ImGui_DrawList_AddCircleFilled(dl, sx + 4, cy, 3.0, accent_col, 16)

    reaper.ImGui_SetCursorPosX(ctx, reaper.ImGui_GetCursorPosX(ctx) + 13)
    if compact_mode then
        PushFontSafe(font_small, 12)
        reaper.ImGui_TextColored(ctx, accent_col, title_text)
        reaper.ImGui_PopFont(ctx)
    else
        reaper.ImGui_AlignTextToFramePadding(ctx)
        PushFontSafe(font_bold, 15)
        reaper.ImGui_TextColored(ctx, accent_col, title_text)
        reaper.ImGui_PopFont(ctx)
    end
end

-- Carregamento seguro do banner gráfico (roteador_logo.png na mesma pasta do script)
local logo_img = nil
local logo_orig_w, logo_orig_h = 0, 0

local function LoadLogoImage()
    if not reaper.ImGui_CreateImage then return end
    local logo_path = script_dir .. "roteador_logo.png"
    local f = io.open(logo_path, "rb")
    if not f then return end
    f:close()

    local ok, img = pcall(reaper.ImGui_CreateImage, logo_path)
    if ok and img then
        reaper.ImGui_Attach(ctx, img)
        local w, h = reaper.ImGui_Image_GetSize(img)
        if w and h and w > 0 and h > 0 then
            logo_img = img
            logo_orig_w = w
            logo_orig_h = h
        end
    end
end

LoadLogoImage()

-- Opções de canais de áudio (envio e destino) incluindo None (-1)
local SC_SRC_OPTIONS = {
    { label = "1/2",        val = 0,    req_ch = 2 },
    { label = "None",       val = -1,   req_ch = 0 },
    { label = "3/4",        val = 2,    req_ch = 4 },
    { label = "5/6",        val = 4,    req_ch = 6 },
    { label = "7/8",        val = 6,    req_ch = 8 },
    { label = "1 (Mono)",   val = 1024, req_ch = 2 },
    { label = "2 (Mono)",   val = 1025, req_ch = 2 },
    { label = "3 (Mono)",   val = 1026, req_ch = 4 },
    { label = "4 (Mono)",   val = 1027, req_ch = 4 }
}

local SC_DST_OPTIONS = {
    { label = "3/4",        val = 2,    req_ch = 4 },
    { label = "None",       val = -1,   req_ch = 0 },
    { label = "1/2",        val = 0,    req_ch = 2 },
    { label = "5/6",        val = 4,    req_ch = 6 },
    { label = "7/8",        val = 6,    req_ch = 8 },
    { label = "1 (Mono)",   val = 1024, req_ch = 2 },
    { label = "2 (Mono)",   val = 1025, req_ch = 2 },
    { label = "3 (Mono)",   val = 1026, req_ch = 4 },
    { label = "4 (Mono)",   val = 1027, req_ch = 4 }
}

-- Opções de canais MIDI (All, None e 1..16)
local SC_MIDI_OPTIONS = {
    { label = "All",  val = 0 },
    { label = "None", val = 31 }
}
for ch = 1, 16 do
    table.insert(SC_MIDI_OPTIONS, { label = tostring(ch), val = ch })
end

-- Listas principais de blocos
local folder_cards = {}
local sidechain_cards = {}
local parallel_cards = {}
local aux_cards = {}

-- Estado do Drag & Drop de reordenação dentro da mesma categoria
local card_drag_state = nil

-- Estado do Modal de FX (compartilhado entre todas as seções)
local active_fx_target = nil
local show_fx_popup = false
local installed_fx_cache = nil
local fx_search_query = ""
local fx_only_vst3 = false
local selected_installed_idx = nil

-- Controle de edição em tempo real de plugin/browser
local editing_fx_state = nil

-- Fluxo interativo em 2 passos para criar Sidechain
local sc_wizard_state = nil
local show_sc_wizard_popup = false

-- Modal de nome do Folder quando várias tracks são selecionadas no Processamento Paralelo
local parallel_folder_dialog_state = nil
local show_parallel_folder_popup = false

-- Fluxo interativo em 1 passo (com pulo opcional) para Canais Auxiliares
local aux_wizard_state = nil
local show_aux_wizard_popup = false

-- Controle do modal de confirmação de Restaurar Fábrica
local show_factory_reset_popup = false

-- Mensagem de status/erro com temporizador de 5s e fade-out
local status_msg = ""
local status_is_error = false
local status_timestamp = 0
local STATUS_HOLD_SEC = 4.0
local STATUS_FADE_SEC = 1.0

-- ============================================================================
-- DICIONÁRIO BILÍNGUE (PT / EN)
-- ============================================================================
local texts = {
    PT = {
        window_title = "Roteador Reaper Brasil v1.0",
        subtitle = "Painel de Roteamento Rápido",
        video_tutorial_tip = "Vídeo Tutorial",
        manual_tip = "Manual em PDF / Documentação",
        link_not_configured = "Link ainda não configurado (em breve será adicionado ao script).",
        startup_chk = "Executar ao iniciar",
        startup_tooltip = "Adiciona ou remove este script no arquivo __startup.lua do REAPER (inicia sempre no modo reduzido)",
        ok_startup_enabled = "Executar ao iniciar ativado! O script abrirá minimizado junto com o REAPER.",
        ok_startup_disabled = "Executar ao iniciar desativado e removido do __startup.lua.",
        err_startup_cmd = "Erro: Não foi possível identificar o Command ID desta ação no REAPER.",
        err_startup_io = "Erro ao acessar ou gravar no arquivo Scripts/__startup.lua.",
        lang_btn = "PT / EN",
        lang_tooltip = "Alternar idioma (Português / Inglês)",
        reduce_btn = "Reduzir",
        expand_btn = "Expandir",
        reduce_tooltip = "Alternar para o modo compacto (salva a posição atual e vai para o canto compacto)",
        expand_tooltip = "Voltar para o modo completo na posição original",
        drag_reorder_tip = "Clique e arraste para reordenar",
        sec_create_folder = "CRIAR FOLDER (AGRUPAMENTO)",
        sec_create_folder_compact = "CRIAR FOLDER",
        add_card_tip = "Adicionar novo bloco de Folder abaixo",
        rem_card_tip = "Remover este bloco",
        folder_name_lbl = "Nome:",
        color_tooltip = "Clique para escolher a cor",
        use_color_tooltip = "Ativar/Desativar aplicação de cor na track (quando desativado, herda a cor da track logo abaixo)",
        use_fx_tooltip = "Ativar/Desativar inserção dos plugins configurados (o botão FX continua acessível mesmo desmarcado)",
        fx_btn = "FX",
        fx_btn_tooltip = "Escolher e configurar plugins ou FX Chains padrão",
        fx_modal_title = "Plugins Padrão - %s",
        fx_search_hint = "Buscar plugin instalado...",
        fx_only_vst3 = "Apenas VST3",
        fx_open_reaper_fx_btn = "Abrir Janela de FX do REAPER",
        fx_open_reaper_fx_tip = "Abre o navegador nativo do REAPER; ao clicar em Add em qualquer plugin ou FX Chain, ele entra direto na lista",
        fx_col_available = "Plugins Instalados (%d)",
        fx_col_selected = "Plugins Configurados (%d)",
        fx_add_btn = "Adicionar ->",
        fx_edit_btn = "Editar",
        fx_edit_tip = "Abre a janela do plugin para ajustar parâmetros e memorizar a configuração",
        fx_bypass_tip = "Ativar/Desativar (Bypass) este plugin ao carregar",
        fx_move_up_tip = "Mover para cima",
        fx_move_down_tip = "Mover para baixo",
        fx_empty_selected = "Nenhum plugin selecionado.\nEscolha na lista ao lado ou clique em Abrir Janela de FX do REAPER.",
        fx_clear = "Limpar Lista",
        fx_clear_confirm_title = "Confirmar Limpeza",
        fx_clear_confirm_msg = "Tem certeza? Você vai apagar todos os plugins que estão ativos na lista padrão.",
        fx_yes = "Sim, apagar",
        fx_no = "Cancelar",
        fx_close = "Concluir",
        create_folder_btn = "Criar Folder",
        err_no_tracks = "Erro: Nenhuma track selecionada! Selecione pelo menos uma track.",
        err_non_contiguous = "Erro: As tracks selecionadas não estão juntas! Selecione tracks adjacentes (sem pular canais).",
        ok_folder_created = "Folder '%s' criado com sucesso acima de %d track(s)!",

        sec_sidechain = "SIDECHAIN",
        sec_sidechain_compact = "SIDECHAIN",
        add_sc_tip = "Adicionar novo bloco de Sidechain abaixo",
        create_sc_btn = "Criar Sidechain",
        sc_send_lbl = "Envio:",
        sc_recv_lbl = "Receber:",
        sc_midi_send_lbl = "MIDI Envio:",
        sc_midi_recv_lbl = "MIDI Receber:",
        sc_send_tip = "Canais de áudio de saída da(s) track(s) que vão enviar o sinal",
        sc_recv_tip = "Canais de áudio de entrada na(s) track(s) que vão receber o sidechain",
        sc_midi_send_tip = "Canal MIDI de origem (All, None ou 1 a 16)",
        sc_midi_recv_tip = "Canal MIDI de destino (All, None ou 1 a 16)",
        sc_fx_tip = "Plugins que serão inseridos nas tracks que vão RECEBER o sidechain",
        sc_wiz_title = "Assistente de Sidechain - %s",
        sc_wiz_step1 = "PASSO 1 de 2: Selecione no REAPER as tracks que vão ENVIAR o sinal (podem ser uma ou várias tracks, inclusive espaçadas) e clique em OK.",
        sc_wiz_step2 = "PASSO 2 de 2: Agora selecione no REAPER as tracks que vão RECEBER o sidechain (elas receberão o roteamento e os plugins configurados) e clique em OK.",
        sc_wiz_sel_count = "Tracks selecionadas agora no REAPER: %d",
        sc_wiz_ok = "OK",
        sc_wiz_cancel = "Cancelar",
        err_sc_no_src = "Erro: Selecione pelo menos uma track para ENVIAR o sinal antes de clicar em OK.",
        err_sc_no_dst = "Erro: Selecione pelo menos uma track para RECEBER o sidechain antes de clicar em OK.",
        err_sc_same_track = "Erro: A track '%s' está nos dois grupos! Não é possível rotear uma track para ela mesma.",
        err_sc_src_deleted = "Erro: Uma ou mais tracks de envio foram removidas antes da confirmação.",
        ok_sc_created = "Sidechain '%s' (Áudio %s -> %s | MIDI %s -> %s) criado de %d track(s) para %d track(s)!",

        sec_parallel = "PROCESSAMENTO PARALELO",
        sec_parallel_compact = "PARALELO",
        add_parallel_tip = "Adicionar novo bloco de Processamento Paralelo abaixo",
        create_parallel_btn = "Criar Paralelo",
        parallel_fx_tip = "Plugins que serão inseridos na track de processamento paralelo",
        parallel_folder_modal_title = "Nome do Folder - Processamento Paralelo",
        parallel_folder_modal_desc = "Você selecionou %d tracks para agrupar em um Folder antes de enviar para o processamento paralelo.\nDigite o nome do Folder abaixo (deixe em branco para criar sem nome):",
        parallel_folder_input_lbl = "Nome do Folder:",
        parallel_folder_input_hint = "Ex: Bateria, Vozes... (opcional)",
        ok_parallel_single = "Processamento paralelo '%s' criado acima da track selecionada (Send 1/2 -> 1/2)!",
        ok_parallel_multi = "Folder%s criado com %d tracks e enviado para o processamento paralelo '%s' (1/2 -> 1/2)!",

        sec_aux = "CANAIS AUXILIARES",
        sec_aux_compact = "AUXILIARES",
        add_aux_tip = "Adicionar novo bloco de Canal Auxiliar abaixo",
        create_all_aux_btn = "Criar Todos os Canais (Criar direto)",
        create_all_aux_compact_btn = "Criar Todos (Direto)",
        create_all_aux_tip = "Cria imediatamente todos os canais auxiliares listados abaixo no final do projeto (sem abrir janela de sends)",
        create_aux_btn = "Criar Canal",
        aux_fx_tip = "Plugins que serão inseridos no canal auxiliar criado",
        aux_skip_sends_lbl = "Criar direto",
        aux_skip_sends_tip = "Quando marcado, cria o canal auxiliar imediatamente sem perguntar quais tracks vão enviar sinal para ele",
        aux_wiz_title = "Assistente de Canal Auxiliar - %s",
        aux_wiz_desc = "Selecione no REAPER as tracks que vão ENVIAR sinal para este canal auxiliar e clique em OK.\nSe não quiser selecionar nenhuma track agora, apenas aperte OK para pular esta etapa.",
        aux_wiz_minus_inf_lbl = "-inf",
        aux_wiz_minus_inf_tip = "Quando marcado, os sends das tracks selecionadas serão criados fechados em -inf dB (e este canal memorizará sua escolha para as próximas vezes)",
        ok_aux_created_with_sends = "Canal auxiliar '%s' criado no final do projeto recebendo sinal de %d track(s) em %s!",
        ok_aux_created_no_sends = "Canal auxiliar '%s' criado no final do projeto (sem sends iniciais).",
        ok_all_aux_created = "%d canal(is) auxiliar(es) criado(s) diretamente no final do projeto!",

        save_preset_btn = "Salvar Preset",
        load_preset_btn = "Carregar Preset",
        factory_reset_btn = "Restaurar Fábrica",
        save_preset_tip = "Exporta toda a configuração atual (Folders, Sidechains, Paralelo e Auxiliares) para um arquivo portátil (.rbpreset)",
        load_preset_tip = "Importa um arquivo de preset (.rbpreset) salvo anteriormente",
        factory_reset_tip = "Restaura todos os blocos para os padrões originais de fábrica",
        factory_reset_title = "Restaurar Padrões de Fábrica",
        factory_reset_msg = "Vamos voltar para os padrões de fábrica. Tem certeza que quer continuar?",
        factory_reset_yes = "Sim",
        factory_reset_no = "Cancelar",
        ok_factory_reset = "Configurações restauradas para os padrões de fábrica!",
        ok_preset_saved = "Preset salvo com sucesso em: %s",
        ok_preset_loaded = "Preset carregado (%d Folder(s), %d Sidechain(s), %d Parallel(s), %d Auxiliar(es))!",
        err_preset_save = "Erro ao salvar o arquivo de preset.",
        err_preset_load = "Erro: Arquivo de preset inválido ou corrompido.",
        status_dismiss_tip = "Clique para ocultar agora (desaparece automaticamente em 5s)"
    },
    EN = {
        window_title = "Roteador Reaper Brasil v1.0",
        subtitle = "Quick Routing Panel",
        video_tutorial_tip = "Video Tutorial",
        manual_tip = "PDF Manual / Documentation",
        link_not_configured = "Link not configured yet (will be added to the script soon).",
        startup_chk = "Run on startup",
        startup_tooltip = "Adds or removes this script in REAPER's __startup.lua file (always starts in compact mode)",
        ok_startup_enabled = "Run on startup enabled! The script will launch minimized with REAPER.",
        ok_startup_disabled = "Run on startup disabled and removed from __startup.lua.",
        err_startup_cmd = "Error: Could not resolve the Command ID for this action in REAPER.",
        err_startup_io = "Error reading or writing Scripts/__startup.lua.",
        lang_btn = "EN / PT",
        lang_tooltip = "Switch language (English / Portuguese)",
        reduce_btn = "Reduce",
        expand_btn = "Expand",
        reduce_tooltip = "Switch to compact mode (saves current position and moves to compact corner)",
        expand_tooltip = "Return to full configuration mode at its original position",
        drag_reorder_tip = "Click and drag to reorder",
        sec_create_folder = "CREATE FOLDER (GROUPING)",
        sec_create_folder_compact = "CREATE FOLDER",
        add_card_tip = "Add a new Folder block below",
        rem_card_tip = "Remove this block",
        folder_name_lbl = "Name:",
        color_tooltip = "Click to pick the track color",
        use_color_tooltip = "Enable/Disable applying color to the track (when disabled, inherits color from the track right below)",
        use_fx_tooltip = "Enable/Disable loading configured plugins (the FX button remains clickable even when unchecked)",
        fx_btn = "FX",
        fx_btn_tooltip = "Pick and configure default plugins or FX Chains",
        fx_modal_title = "Default Plugins - %s",
        fx_search_hint = "Search installed plugin...",
        fx_only_vst3 = "VST3 Only",
        fx_open_reaper_fx_btn = "Open Reaper FX Window",
        fx_open_reaper_fx_tip = "Opens REAPER's native FX browser; clicking Add on any plugin or FX Chain appends it directly to the list",
        fx_col_available = "Installed Plugins (%d)",
        fx_col_selected = "Configured Plugins (%d)",
        fx_add_btn = "Add ->",
        fx_edit_btn = "Edit",
        fx_edit_tip = "Opens the plugin UI to tweak parameters and remember settings",
        fx_bypass_tip = "Enable/Disable (Bypass) this plugin when loaded",
        fx_move_up_tip = "Move up",
        fx_move_down_tip = "Move down",
        fx_empty_selected = "No plugins selected.\nPick from the left list or click Open Reaper FX Window.",
        fx_clear = "Clear List",
        fx_clear_confirm_title = "Confirm Clear",
        fx_clear_confirm_msg = "Are you sure? You will remove all active plugins from the default list.",
        fx_yes = "Yes, clear",
        fx_no = "Cancel",
        fx_close = "Done",
        create_folder_btn = "Create Folder",
        err_no_tracks = "Error: No tracks selected! Please select at least one track.",
        err_non_contiguous = "Error: Selected tracks are not contiguous! Select adjacent tracks without skipping channels.",
        ok_folder_created = "Folder '%s' successfully created above %d track(s)!",

        sec_sidechain = "SIDECHAIN",
        sec_sidechain_compact = "SIDECHAIN",
        add_sc_tip = "Add a new Sidechain block below",
        create_sc_btn = "Create Sidechain",
        sc_send_lbl = "Send:",
        sc_recv_lbl = "Receive:",
        sc_midi_send_lbl = "MIDI Send:",
        sc_midi_recv_lbl = "MIDI Recv:",
        sc_send_tip = "Audio output channels from the source track(s)",
        sc_recv_tip = "Audio input channels on the destination track(s) receiving the sidechain",
        sc_midi_send_tip = "Source MIDI channel (All, None, or 1 to 16)",
        sc_midi_recv_tip = "Destination MIDI channel (All, None, or 1 to 16)",
        sc_fx_tip = "Plugins to be inserted on the tracks RECEIVING the sidechain",
        sc_wiz_title = "Sidechain Wizard - %s",
        sc_wiz_step1 = "STEP 1 of 2: Select in REAPER the tracks that will SEND the signal (can be one or multiple tracks, even non-adjacent) and click OK.",
        sc_wiz_step2 = "STEP 2 of 2: Now select in REAPER the tracks that will RECEIVE the sidechain (they will get the routing and configured plugins) and click OK.",
        sc_wiz_sel_count = "Currently selected tracks in REAPER: %d",
        sc_wiz_ok = "OK",
        sc_wiz_cancel = "Cancel",
        err_sc_no_src = "Error: Select at least one track to SEND the signal before clicking OK.",
        err_sc_no_dst = "Error: Select at least one track to RECEIVE the sidechain before clicking OK.",
        err_sc_same_track = "Error: Track '%s' is in both selections! You cannot route a track into itself.",
        err_sc_src_deleted = "Error: One or more source tracks were removed before confirmation.",
        ok_sc_created = "Sidechain '%s' (Audio %s -> %s | MIDI %s -> %s) created from %d track(s) to %d track(s)!",

        sec_parallel = "PARALLEL PROCESSING",
        sec_parallel_compact = "PARALLEL",
        add_parallel_tip = "Add a new Parallel Processing block below",
        create_parallel_btn = "Create Parallel",
        parallel_fx_tip = "Plugins to be inserted on the parallel processing track",
        parallel_folder_modal_title = "Folder Name - Parallel Processing",
        parallel_folder_modal_desc = "You selected %d tracks to group into a Folder before sending to parallel processing.\nEnter the Folder name below (leave blank to create unnamed):",
        parallel_folder_input_lbl = "Folder Name:",
        parallel_folder_input_hint = "e.g., Drums, Vocals... (optional)",
        ok_parallel_single = "Parallel processing '%s' created above the selected track (Send 1/2 -> 1/2)!",
        ok_parallel_multi = "Folder%s created with %d tracks and routed to parallel processing '%s' (1/2 -> 1/2)!",

        sec_aux = "AUX CHANNELS",
        sec_aux_compact = "AUX CHANNELS",
        add_aux_tip = "Add a new Aux Channel block below",
        create_all_aux_btn = "Create All Channels (Direct create)",
        create_all_aux_compact_btn = "Create All (Direct)",
        create_all_aux_tip = "Immediately creates all listed aux channels at the bottom of the project without opening the send dialog",
        create_aux_btn = "Create Channel",
        aux_fx_tip = "Plugins to be inserted on the newly created aux channel",
        aux_skip_sends_lbl = "Direct create",
        aux_skip_sends_tip = "When checked, creates the aux channel immediately without asking which tracks should send to it",
        aux_wiz_title = "Aux Channel Wizard - %s",
        aux_wiz_desc = "Select in REAPER the tracks that will SEND signal to this aux channel and click OK.\nIf you don't want to select any tracks now, just press OK to skip this step.",
        aux_wiz_minus_inf_lbl = "-inf",
        aux_wiz_minus_inf_tip = "When checked, sends from the selected tracks will be created muted at -inf dB (and this channel remembers your choice for next time)",
        ok_aux_created_with_sends = "Aux channel '%s' created at the bottom of the project receiving from %d track(s) at %s!",
        ok_aux_created_no_sends = "Aux channel '%s' created at the bottom of the project (no initial sends).",
        ok_all_aux_created = "%d aux channel(s) created directly at the bottom of the project!",

        save_preset_btn = "Save Preset",
        load_preset_btn = "Load Preset",
        factory_reset_btn = "Factory Default",
        save_preset_tip = "Export all current configurations (Folders, Sidechains, Parallel & Aux Channels) to a portable preset file (.rbpreset)",
        load_preset_tip = "Import a previously saved preset file (.rbpreset)",
        factory_reset_tip = "Restore all routing blocks back to factory default settings",
        factory_reset_title = "Restore Factory Defaults",
        factory_reset_msg = "We are going back to factory defaults. Are you sure you want to continue?",
        factory_reset_yes = "Yes",
        factory_reset_no = "Cancel",
        ok_factory_reset = "Settings restored to factory defaults!",
        ok_preset_saved = "Preset successfully saved to: %s",
        ok_preset_loaded = "Preset loaded (%d Folder(s), %d Sidechain(s), %d Parallel(s), %d Aux Channel(s))!",
        err_preset_save = "Error saving preset file.",
        err_preset_load = "Error: Invalid or corrupted preset file.",
        status_dismiss_tip = "Click to dismiss now (auto-fades in 5s)"
    }
}

local function T(key)
    return texts[current_lang][key] or key
end

local function SetStatus(msg, is_error)
    status_msg = msg
    status_is_error = is_error or false
    status_timestamp = reaper.time_precise()
end

local function OpenExternalURL(url)
    if not url or url == "" then
        SetStatus(T("link_not_configured"), false)
        return
    end
    if reaper.CF_ShellExecute then
        reaper.CF_ShellExecute(url)
    else
        local os_name = reaper.GetOS()
        if os_name:match("Win") then
            os.execute(string.format('start "" %q', url))
        elseif os_name:match("OSX") or os_name:match("macOS") then
            os.execute(string.format('open %q', url))
        else
            os.execute(string.format('xdg-open %q', url))
        end
    end
end

local function TruncateTextToWidth(text, max_px)
    if not text or text == "" then return "" end
    if reaper.ImGui_CalcTextSize(ctx, text) <= max_px then
        return text
    end
    local ellipsis = "..."
    local ell_w = reaper.ImGui_CalcTextSize(ctx, ellipsis)
    if max_px <= ell_w then return ellipsis end

    local res = ""
    for p, c in utf8.codes(text) do
        local ch = utf8.char(c)
        if reaper.ImGui_CalcTextSize(ctx, res .. ch) + ell_w > max_px then
            break
        end
        res = res .. ch
    end
    return res .. ellipsis
end

-- ============================================================================
-- INTEGRAÇÃO NÃO-DESTRUTIVA COM O __startup.lua DO REAPER
-- ============================================================================
local STARTUP_TAG_START = "-- [Roteador Reaper Brasil START]"
local STARTUP_TAG_END   = "-- [Roteador Reaper Brasil END]"

local function GetStartupLuaPath()
    local sep = package.config:sub(1, 1)
    local scripts_dir = reaper.GetResourcePath() .. sep .. "Scripts"
    reaper.RecursiveCreateDirectory(scripts_dir, 0)
    return scripts_dir .. sep .. "__startup.lua"
end

local function GetThisScriptCommandID()
    local _, _, section_id, cmd_id = reaper.get_action_context()
    if not cmd_id or cmd_id == 0 then return nil, section_id or 0 end
    local named = reaper.ReverseNamedCommandLookup(cmd_id)
    if named and named ~= "" then
        if not named:match("^_") then
            named = "_" .. named
        end
        return named, section_id or 0
    end
    return tostring(cmd_id), section_id or 0
end

local function RemoveRoteadorStartupBlock(content)
    if not content or content == "" then return "" end
    local s_pos = content:find(STARTUP_TAG_START, 1, true)
    while s_pos do
        local _, e_end = content:find(STARTUP_TAG_END, s_pos, true)
        if e_end then
            local before = content:sub(1, s_pos - 1):gsub("[\r\n]+$", "")
            local after  = content:sub(e_end + 1):gsub("^[\r\n]+", "")
            if before ~= "" and after ~= "" then
                content = before .. "\n\n" .. after
            elseif before ~= "" then
                content = before .. "\n"
            elseif after ~= "" then
                content = after
            else
                content = ""
            end
        else
            break
        end
        s_pos = content:find(STARTUP_TAG_START, 1, true)
    end
    return content
end

local function IsRunOnStartupEnabled()
    local path = GetStartupLuaPath()
    local f = io.open(path, "r")
    if not f then return false end
    local content = f:read("*a") or ""
    f:close()
    return content:find(STARTUP_TAG_START, 1, true) ~= nil
end

local function SetRunOnStartup(enable)
    local path = GetStartupLuaPath()
    local existing = ""
    local f_read = io.open(path, "r")
    if f_read then
        existing = f_read:read("*a") or ""
        f_read:close()
    end

    local cleaned = RemoveRoteadorStartupBlock(existing)

    if enable then
        local cmd_str, sec_id = GetThisScriptCommandID()
        if not cmd_str then
            SetStatus(T("err_startup_cmd"), true)
            return false
        end

        local lookup_expr
        if cmd_str:match("^_") then
            lookup_expr = string.format('reaper.NamedCommandLookup(%q)', cmd_str)
        else
            lookup_expr = cmd_str
        end

        local block_lines = {
            STARTUP_TAG_START,
            'reaper.SetExtState("ReaperBrasil_Roteador", "launching_from_startup", "1", false)',
            string.format('local _rb_rot_cmd = %s', lookup_expr),
            string.format('if _rb_rot_cmd and _rb_rot_cmd ~= 0 then reaper.Main_OnCommandEx(_rb_rot_cmd, 0, 0) end', sec_id),
            STARTUP_TAG_END
        }
        local block = table.concat(block_lines, "\n")

        local final_content
        if cleaned ~= "" then
            final_content = cleaned:gsub("[\r\n]+$", "") .. "\n\n" .. block .. "\n"
        else
            final_content = block .. "\n"
        end

        local f_write = io.open(path, "w")
        if not f_write then
            SetStatus(T("err_startup_io"), true)
            return false
        end
        f_write:write(final_content)
        f_write:close()

        SetStatus(T("ok_startup_enabled"), false)
        return true
    else
        local f_write = io.open(path, "w")
        if not f_write then
            SetStatus(T("err_startup_io"), true)
            return true
        end
        f_write:write(cleaned)
        f_write:close()

        SetStatus(T("ok_startup_disabled"), false)
        return false
    end
end

local run_on_startup_enabled = IsRunOnStartupEnabled()

local function ToggleLanguage()
    current_lang = (current_lang == "PT") and "EN" or "PT"
    reaper.SetExtState(EXT_SECTION, "lang", current_lang, true)
end

local function ToggleCompactMode()
    if is_compact_mode then
        if cur_win_x and cur_win_y then
            compact_rect.x = cur_win_x
            compact_rect.y = cur_win_y
            compact_rect.w = cur_win_w or compact_rect.w
            compact_rect.h = cur_win_h or compact_rect.h
            SaveRectToExtState("cmp_rect_v2", compact_rect)
        end
        is_compact_mode = false
        pending_restore_rect = expanded_rect
    else
        if cur_win_x and cur_win_y then
            expanded_rect.x = cur_win_x
            expanded_rect.y = cur_win_y
            expanded_rect.w = cur_win_w or expanded_rect.w
            expanded_rect.h = cur_win_h or expanded_rect.h
            SaveRectToExtState("exp_rect_v2", expanded_rect)
        end
        is_compact_mode = true
        pending_restore_rect = compact_rect
    end

    reaper.SetExtState(EXT_SECTION, "compact_mode", is_compact_mode and "1" or "0", true)
end

-- ============================================================================
-- SERIALIZAÇÃO E PERSISTÊNCIA EM ARQUIVO LOCAL + ARQUIVO .RBPRESET
-- ============================================================================
local function DeepCopyFXList(list)
    local copy = {}
    for _, item in ipairs(list or {}) do
        table.insert(copy, {
            raw_name = item.raw_name,
            display_name = item.display_name,
            fx_chunk = item.fx_chunk,
            enabled = (item.enabled ~= false)
        })
    end
    return copy
end

local function CreateDefaultFolderCard(index, template_card)
    local next_name = "Folder " .. tostring(index)
    if template_card then
        return {
            name = next_name,
            use_color = template_card.use_color,
            color_rgba = template_card.color_rgba,
            use_fx = template_card.use_fx,
            fx_list = DeepCopyFXList(template_card.fx_list)
        }
    end
    return {
        name = next_name,
        use_color = false,
        color_rgba = 0x3B82F6FF,
        use_fx = false,
        fx_list = {}
    }
end

local function CreateDefaultSidechainCard(index, template_card)
    local next_name = "Sidechain " .. tostring(index)
    if template_card then
        return {
            name = next_name,
            src_idx = template_card.src_idx or 1,
            dst_idx = template_card.dst_idx or 1,
            midi_src_idx = template_card.midi_src_idx or 1,
            midi_dst_idx = template_card.midi_dst_idx or 1,
            use_fx = template_card.use_fx,
            fx_list = DeepCopyFXList(template_card.fx_list)
        }
    end
    return {
        name = next_name,
        src_idx = 1,
        dst_idx = 1,
        midi_src_idx = 1,
        midi_dst_idx = 1,
        use_fx = false,
        fx_list = {}
    }
end

local function CreateDefaultParallelCard(index, template_card)
    local next_name = "Parallel " .. tostring(index)
    if template_card then
        return {
            name = next_name,
            use_color = template_card.use_color,
            color_rgba = template_card.color_rgba,
            use_fx = template_card.use_fx,
            fx_list = DeepCopyFXList(template_card.fx_list)
        }
    end
    return {
        name = next_name,
        use_color = false,
        color_rgba = 0x0D9488FF,
        use_fx = false,
        fx_list = {}
    }
end

local function CreateDefaultAuxCard(index, template_card)
    local next_name = "Aux " .. tostring(index)
    if template_card then
        return {
            name = next_name,
            use_color = template_card.use_color,
            color_rgba = template_card.color_rgba,
            use_fx = template_card.use_fx,
            skip_sends = template_card.skip_sends or false,
            default_minus_inf = template_card.default_minus_inf or false,
            fx_list = DeepCopyFXList(template_card.fx_list)
        }
    end
    return {
        name = next_name,
        use_color = false,
        color_rgba = 0x8B5CF6FF,
        use_fx = false,
        skip_sends = false,
        default_minus_inf = false,
        fx_list = {}
    }
end

local function EscapeLuaStr(s)
    if not s then return '""' end
    local q = string.format("%q", s)
    q = q:gsub("\r", "\\r"):gsub("\n", "\\n")
    return q
end

local function SerializeFXListToLines(out, fx_list, indent)
    table.insert(out, indent .. "fx_list = {")
    for _, fx in ipairs(fx_list or {}) do
        table.insert(out, indent .. "  {")
        table.insert(out, indent .. "    raw_name = " .. EscapeLuaStr(fx.raw_name) .. ",")
        table.insert(out, indent .. "    display_name = " .. EscapeLuaStr(fx.display_name) .. ",")
        table.insert(out, indent .. "    fx_chunk = " .. (fx.fx_chunk and EscapeLuaStr(fx.fx_chunk) or "nil") .. ",")
        table.insert(out, indent .. "    enabled = " .. tostring(fx.enabled ~= false))
        table.insert(out, indent .. "  },")
    end
    table.insert(out, indent .. "}")
end

local function SerializeAllState(single_line)
    local out = { "return {" }
    table.insert(out, "  folders = {")
    for _, card in ipairs(folder_cards) do
        table.insert(out, "    {")
        table.insert(out, "      name = " .. EscapeLuaStr(card.name) .. ",")
        table.insert(out, "      use_color = " .. tostring(card.use_color) .. ",")
        table.insert(out, "      color_rgba = " .. tostring(card.color_rgba) .. ",")
        table.insert(out, "      use_fx = " .. tostring(card.use_fx) .. ",")
        SerializeFXListToLines(out, card.fx_list, "      ")
        table.insert(out, "    },")
    end
    table.insert(out, "  },")

    table.insert(out, "  sidechains = {")
    for _, sc in ipairs(sidechain_cards) do
        table.insert(out, "    {")
        table.insert(out, "      name = " .. EscapeLuaStr(sc.name) .. ",")
        table.insert(out, "      src_idx = " .. tostring(sc.src_idx or 1) .. ",")
        table.insert(out, "      dst_idx = " .. tostring(sc.dst_idx or 1) .. ",")
        table.insert(out, "      midi_src_idx = " .. tostring(sc.midi_src_idx or 1) .. ",")
        table.insert(out, "      midi_dst_idx = " .. tostring(sc.midi_dst_idx or 1) .. ",")
        table.insert(out, "      use_fx = " .. tostring(sc.use_fx) .. ",")
        SerializeFXListToLines(out, sc.fx_list, "      ")
        table.insert(out, "    },")
    end
    table.insert(out, "  },")

    table.insert(out, "  parallels = {")
    for _, pr in ipairs(parallel_cards) do
        table.insert(out, "    {")
        table.insert(out, "      name = " .. EscapeLuaStr(pr.name) .. ",")
        table.insert(out, "      use_color = " .. tostring(pr.use_color) .. ",")
        table.insert(out, "      color_rgba = " .. tostring(pr.color_rgba) .. ",")
        table.insert(out, "      use_fx = " .. tostring(pr.use_fx) .. ",")
        SerializeFXListToLines(out, pr.fx_list, "      ")
        table.insert(out, "    },")
    end
    table.insert(out, "  },")

    table.insert(out, "  aux_channels = {")
    for _, ax in ipairs(aux_cards) do
        table.insert(out, "    {")
        table.insert(out, "      name = " .. EscapeLuaStr(ax.name) .. ",")
        table.insert(out, "      use_color = " .. tostring(ax.use_color) .. ",")
        table.insert(out, "      color_rgba = " .. tostring(ax.color_rgba) .. ",")
        table.insert(out, "      use_fx = " .. tostring(ax.use_fx) .. ",")
        table.insert(out, "      skip_sends = " .. tostring(ax.skip_sends == true) .. ",")
        table.insert(out, "      default_minus_inf = " .. tostring(ax.default_minus_inf == true) .. ",")
        SerializeFXListToLines(out, ax.fx_list, "      ")
        table.insert(out, "    },")
    end
    table.insert(out, "  }")
    table.insert(out, "}")

    if single_line then
        local compact = {}
        for _, line in ipairs(out) do
            table.insert(compact, (line:gsub("^%s+", "")))
        end
        return table.concat(compact, " ")
    end

    return table.concat(out, "\n")
end

local function ParseFXListTable(raw_list)
    local fx_clean = {}
    if type(raw_list) == "table" then
        for _, fx in ipairs(raw_list) do
            if type(fx) == "table" and fx.raw_name then
                table.insert(fx_clean, {
                    raw_name = tostring(fx.raw_name),
                    display_name = tostring(fx.display_name or fx.raw_name),
                    fx_chunk = (type(fx.fx_chunk) == "string" and fx.fx_chunk ~= "") and fx.fx_chunk or nil,
                    enabled = (fx.enabled ~= false)
                })
            end
        end
    end
    return fx_clean
end

local function DeserializeStateFromString(str)
    if not str or str == "" then return nil, nil, nil, nil end
    local fn = load(str, "preset", "t", {})
    if not fn then return nil, nil, nil, nil end
    local ok, data = pcall(fn)
    if not ok or type(data) ~= "table" then return nil, nil, nil, nil end

    local raw_folders = data.folders or (data[1] and data or nil)
    local raw_sidechains = data.sidechains
    local raw_parallels = data.parallels
    local raw_aux = data.aux_channels

    local has_new_schema = (type(data.folders) == "table")
                        or (type(data.sidechains) == "table")
                        or (type(data.parallels) == "table")
                        or (type(data.aux_channels) == "table")

    local loaded_folders = {}
    if type(raw_folders) == "table" then
        for i, c in ipairs(raw_folders) do
            if type(c) == "table" then
                table.insert(loaded_folders, {
                    name = tostring(c.name or ("Folder " .. i)),
                    use_color = (c.use_color == true),
                    color_rgba = tonumber(c.color_rgba) or 0x3B82F6FF,
                    use_fx = (c.use_fx == true),
                    fx_list = ParseFXListTable(c.fx_list)
                })
            end
        end
    end

    local loaded_sidechains = {}
    if type(raw_sidechains) == "table" then
        for i, s in ipairs(raw_sidechains) do
            if type(s) == "table" then
                local s_idx = math.max(1, math.min(#SC_SRC_OPTIONS, tonumber(s.src_idx) or 1))
                local d_idx = math.max(1, math.min(#SC_DST_OPTIONS, tonumber(s.dst_idx) or 1))
                local ms_idx = math.max(1, math.min(#SC_MIDI_OPTIONS, tonumber(s.midi_src_idx) or 1))
                local md_idx = math.max(1, math.min(#SC_MIDI_OPTIONS, tonumber(s.midi_dst_idx) or 1))
                table.insert(loaded_sidechains, {
                    name = tostring(s.name or ("Sidechain " .. i)),
                    src_idx = s_idx,
                    dst_idx = d_idx,
                    midi_src_idx = ms_idx,
                    midi_dst_idx = md_idx,
                    use_fx = (s.use_fx == true),
                    fx_list = ParseFXListTable(s.fx_list)
                })
            end
        end
    end

    local loaded_parallels = {}
    if type(raw_parallels) == "table" then
        for i, p in ipairs(raw_parallels) do
            if type(p) == "table" then
                table.insert(loaded_parallels, {
                    name = tostring(p.name or ("Parallel " .. i)),
                    use_color = (p.use_color == true),
                    color_rgba = tonumber(p.color_rgba) or 0x0D9488FF,
                    use_fx = (p.use_fx == true),
                    fx_list = ParseFXListTable(p.fx_list)
                })
            end
        end
    end

    local loaded_aux = {}
    if type(raw_aux) == "table" then
        for i, a in ipairs(raw_aux) do
            if type(a) == "table" then
                table.insert(loaded_aux, {
                    name = tostring(a.name or ("Aux " .. i)),
                    use_color = (a.use_color == true),
                    color_rgba = tonumber(a.color_rgba) or 0x8B5CF6FF,
                    use_fx = (a.use_fx == true),
                    skip_sends = (a.skip_sends == true),
                    default_minus_inf = (a.default_minus_inf == true),
                    fx_list = ParseFXListTable(a.fx_list)
                })
            end
        end
    end

    if not has_new_schema and #loaded_folders == 0 then
        return nil, nil, nil, nil
    end

    if type(data.parallels) ~= "table" then
        loaded_parallels = { CreateDefaultParallelCard(1) }
    end
    if type(data.aux_channels) ~= "table" then
        loaded_aux = { CreateDefaultAuxCard(1) }
    end

    return loaded_folders, loaded_sidechains, loaded_parallels, loaded_aux
end

local function GetPersistentStateFilePath()
    local sep = package.config:sub(1, 1)
    local data_dir = reaper.GetResourcePath() .. sep .. "Scripts" .. sep .. "ReaperBrasil_Data"
    reaper.RecursiveCreateDirectory(data_dir, 0)
    return data_dir .. sep .. "roteador_state.lua"
end

local function SaveAllStateToExtState()
    local serialized = SerializeAllState(false)
    local path = GetPersistentStateFilePath()
    local f = io.open(path, "w")
    if f then
        f:write(serialized)
        f:close()
    end
end

local function LoadAllStateFromExtState()
    local raw = nil

    -- 1. Lê do arquivo dedicado (suporta chunks grandes de plugins sem truncamento)
    local path = GetPersistentStateFilePath()
    local f = io.open(path, "r")
    if f then
        raw = f:read("*a")
        f:close()
    end

    -- 2. Fallback / migração de versões antigas que salvavam no ExtState
    if not raw or raw == "" then
        raw = reaper.GetExtState(EXT_SECTION, "full_state_v2")
    end
    if not raw or raw == "" then
        raw = reaper.GetExtState(EXT_SECTION, "full_state_v1")
    end
    if not raw or raw == "" then
        raw = reaper.GetExtState(EXT_SECTION, "cards_serialized")
    end

    local f_list, sc_list, pr_list, aux_list = DeserializeStateFromString(raw)
    if f_list and sc_list and pr_list and aux_list then
        folder_cards = f_list
        sidechain_cards = sc_list
        parallel_cards = pr_list
        aux_cards = aux_list
    else
        folder_cards = { CreateDefaultFolderCard(1) }
        sidechain_cards = { CreateDefaultSidechainCard(1) }
        parallel_cards = { CreateDefaultParallelCard(1) }
        aux_cards = { CreateDefaultAuxCard(1) }
    end
end

LoadAllStateFromExtState()

local function ExportPresetToFile()
    local default_dir = reaper.GetResourcePath() .. "/Presets"
    reaper.RecursiveCreateDirectory(default_dir, 0)
    local default_file = default_dir .. "/Roteador_Preset.rbpreset"

    local filepath = nil
    if reaper.JS_Dialog_BrowseForSaveFile then
        local retval, fname = reaper.JS_Dialog_BrowseForSaveFile(
            T("save_preset_btn"), default_dir, "Roteador_Preset.rbpreset", "Reaper Brasil Preset (*.rbpreset)\0*.rbpreset\0All Files (*.*)\0*.*\0"
        )
        if retval == 1 and fname ~= "" then
            filepath = fname
        else
            return
        end
    else
        local ok, fname = reaper.GetUserInputs(T("save_preset_btn"), 1, "Caminho do arquivo / File path:,extrawidth=260", default_file)
        if ok and fname ~= "" then
            filepath = fname
        else
            return
        end
    end

    if not filepath:lower():match("%.rbpreset$") then
        filepath = filepath .. ".rbpreset"
    end

    local f = io.open(filepath, "w")
    if not f then
        SetStatus(T("err_preset_save"), true)
        return
    end
    f:write(SerializeAllState(false))
    f:close()
    SetStatus(string.format(T("ok_preset_saved"), filepath), false)
end

local function ImportPresetFromFile()
    local default_dir = reaper.GetResourcePath() .. "/Presets"
    local retval, filepath = reaper.GetUserFileNameForRead(default_dir, T("load_preset_btn"), ".rbpreset")
    if not retval or not filepath or filepath == "" then return end

    local f = io.open(filepath, "r")
    if not f then
        SetStatus(T("err_preset_load"), true)
        return
    end
    local content = f:read("*a")
    f:close()

    local f_list, sc_list, pr_list, aux_list = DeserializeStateFromString(content)
    if not f_list or not sc_list or not pr_list or not aux_list then
        SetStatus(T("err_preset_load"), true)
        return
    end

    folder_cards = f_list
    sidechain_cards = sc_list
    parallel_cards = pr_list
    aux_cards = aux_list
    SaveAllStateToExtState()
    SetStatus(string.format(T("ok_preset_loaded"), #folder_cards, #sidechain_cards, #parallel_cards, #aux_cards), false)
end

-- ============================================================================
-- HELPER PARA OBTER O CARD ATIVO NO MODAL DE FX
-- ============================================================================
local function GetCardByTarget(ref)
    if not ref then return nil end
    if ref.target_type == "folder" then
        return folder_cards[ref.index]
    elseif ref.target_type == "sidechain" then
        return sidechain_cards[ref.index]
    elseif ref.target_type == "parallel" then
        return parallel_cards[ref.index]
    elseif ref.target_type == "aux" then
        return aux_cards[ref.index]
    end
    return nil
end

local function GetActiveFXCard()
    return GetCardByTarget(active_fx_target)
end

-- ============================================================================
-- CAPTURA E APLICAÇÃO DE PLUGINS / FX CHAINS (TRACK OCULTA DE RASCUNHO)
-- ============================================================================
local function ExtractFXChainChunkFromTrack(tr)
    if not tr or not reaper.ValidatePtr(tr, "MediaTrack*") then return nil end
    local ok, track_chunk = reaper.GetTrackStateChunk(tr, "", false)
    if not ok or not track_chunk or track_chunk == "" then return nil end

    local start_pos = track_chunk:find("\n<FXCHAIN", 1, true)
    if start_pos then
        start_pos = start_pos + 1
    else
        start_pos = track_chunk:find("^<FXCHAIN")
    end
    if not start_pos then return nil end

    local depth = 0
    local lines = {}
    local sub = track_chunk:sub(start_pos)
    for line in sub:gmatch("([^\r\n]+)") do
        table.insert(lines, line)
        local trimmed = line:match("^%s*(.-)%s*$") or ""
        if trimmed:sub(1, 1) == "<" then
            depth = depth + 1
        elseif trimmed:sub(1, 1) == ">" then
            depth = depth - 1
            if depth == 0 then
                break
            end
        end
    end

    if depth == 0 and #lines > 0 then
        return table.concat(lines, "\n")
    end
    return nil
end

local function InjectFXChunkIntoTrack(tr, fx_chunk)
    if not tr or not reaper.ValidatePtr(tr, "MediaTrack*") then return false end
    if not fx_chunk or fx_chunk == "" then return false end

    local ok, base_chunk = reaper.GetTrackStateChunk(tr, "", false)
    if not ok or not base_chunk or base_chunk == "" then return false end

    local existing_start = base_chunk:find("\n<FXCHAIN", 1, true)
    if existing_start then
        local depth = 0
        local pos = existing_start + 1
        local len = #base_chunk
        local end_pos = nil
        while pos <= len do
            local nl = base_chunk:find("\n", pos, true) or (len + 1)
            local line = base_chunk:sub(pos, nl - 1):match("^%s*(.-)%s*$") or ""
            if line:sub(1, 1) == "<" then
                depth = depth + 1
            elseif line:sub(1, 1) == ">" then
                depth = depth - 1
                if depth == 0 then
                    end_pos = nl
                    break
                end
            end
            pos = nl + 1
        end
        if end_pos then
            base_chunk = base_chunk:sub(1, existing_start) .. base_chunk:sub(end_pos + 1)
        end
    end

    local rev = base_chunk:reverse()
    local rev_gt = rev:find(">", 1, true)
    if not rev_gt then return false end
    local last_gt = #base_chunk - rev_gt + 1

    local before = base_chunk:sub(1, last_gt - 1):gsub("[\r\n]+$", "")
    local updated = before .. "\n" .. fx_chunk .. "\n>\n"
    return reaper.SetTrackStateChunk(tr, updated, false)
end

local function CaptureSingleSlotChunk(src_tr, slot_idx)
    local iso_idx = reaper.CountTracks(0)
    reaper.InsertTrackAtIndex(iso_idx, false)
    local iso_tr = reaper.GetTrack(0, iso_idx)
    reaper.SetMediaTrackInfo_Value(iso_tr, "B_SHOWINTCP", 0)
    reaper.SetMediaTrackInfo_Value(iso_tr, "B_SHOWINMIXER", 0)

    reaper.TrackFX_CopyToTrack(src_tr, slot_idx, iso_tr, 0, false)
    reaper.TrackFX_SetEnabled(iso_tr, 0, true)

    local single_chunk = ExtractFXChainChunkFromTrack(iso_tr)
    reaper.DeleteTrack(iso_tr)
    return single_chunk
end

local function PopulateTrackWithFXList(target_tr, fx_list)
    for _, fx_item in ipairs(fx_list or {}) do
        local dest_fx_idx = reaper.TrackFX_GetCount(target_tr)
        local added = false

        if fx_item.fx_chunk and fx_item.fx_chunk ~= "" then
            local tmp_idx = reaper.CountTracks(0)
            reaper.InsertTrackAtIndex(tmp_idx, false)
            local tmp_tr = reaper.GetTrack(0, tmp_idx)
            reaper.SetMediaTrackInfo_Value(tmp_tr, "B_SHOWINTCP", 0)
            reaper.SetMediaTrackInfo_Value(tmp_tr, "B_SHOWINMIXER", 0)

            if InjectFXChunkIntoTrack(tmp_tr, fx_item.fx_chunk) and reaper.TrackFX_GetCount(tmp_tr) > 0 then
                reaper.TrackFX_CopyToTrack(tmp_tr, 0, target_tr, dest_fx_idx, false)
                added = (reaper.TrackFX_GetCount(target_tr) > dest_fx_idx)
            end
            reaper.DeleteTrack(tmp_tr)
        end

        if not added and fx_item.raw_name and fx_item.raw_name ~= "" then
            local idx = reaper.TrackFX_AddByName(target_tr, fx_item.raw_name, false, -1)
            if idx >= 0 then
                dest_fx_idx = idx
                added = true
            end
        end

        if added then
            local should_enable = (fx_item.enabled ~= false)
            reaper.TrackFX_SetEnabled(target_tr, dest_fx_idx, should_enable)
        end
    end
end

local function AppendNewFXFromStagingTrack(temp_tr, target_ref)
    local card = GetCardByTarget(target_ref)
    if not card then return end

    local fx_count = reaper.TrackFX_GetCount(temp_tr)
    if fx_count == 0 then return end

    for i = 0, fx_count - 1 do
        local _, fx_name = reaper.TrackFX_GetFXName(temp_tr, i, "")
        local clean_disp = fx_name:gsub("^VST3i?:%s*", ""):gsub("^VSTi?:%s*", ""):gsub("^JS:%s*", ""):gsub("^CLAPi?:%s*", "")
        local is_enabled = reaper.TrackFX_GetEnabled(temp_tr, i)
        local single_chunk = CaptureSingleSlotChunk(temp_tr, i)

        table.insert(card.fx_list, {
            raw_name = fx_name,
            display_name = clean_disp,
            fx_chunk = single_chunk,
            enabled = is_enabled
        })
    end

    SaveAllStateToExtState()
end

local function FinishEditingPluginUI()
    if not editing_fx_state then return end
    local state = editing_fx_state
    editing_fx_state = nil

    if state.temp_track and reaper.ValidatePtr(state.temp_track, "MediaTrack*") then
        reaper.PreventUIRefresh(1)
        local card = GetCardByTarget(state.target_ref)
        if state.mode == "single" and card then
            local is_enabled = reaper.TrackFX_GetEnabled(state.temp_track, 0)
            reaper.TrackFX_SetEnabled(state.temp_track, 0, true)
            local captured = ExtractFXChainChunkFromTrack(state.temp_track)
            if card.fx_list[state.fx_index] then
                if captured and captured ~= "" then
                    card.fx_list[state.fx_index].fx_chunk = captured
                end
                card.fx_list[state.fx_index].enabled = is_enabled
                SaveAllStateToExtState()
            end
        elseif state.mode == "add_from_browser" then
            AppendNewFXFromStagingTrack(state.temp_track, state.target_ref)
        end
        reaper.TrackFX_Show(state.temp_track, 0, 0)
        reaper.TrackFX_Show(state.temp_track, 0, 2)
        reaper.DeleteTrack(state.temp_track)
        reaper.PreventUIRefresh(-1)
    end
end

local function StartEditingSinglePluginUI(target_ref, list_idx)
    if editing_fx_state then FinishEditingPluginUI() end

    local card = GetCardByTarget(target_ref)
    if not card then return end
    local item = card.fx_list[list_idx]
    if not item then return end

    reaper.PreventUIRefresh(1)
    local tr_idx = reaper.CountTracks(0)
    reaper.InsertTrackAtIndex(tr_idx, false)
    local temp_tr = reaper.GetTrack(0, tr_idx)

    reaper.SetMediaTrackInfo_Value(temp_tr, "B_SHOWINTCP", 0)
    reaper.SetMediaTrackInfo_Value(temp_tr, "B_SHOWINMIXER", 0)
    reaper.SetMediaTrackInfo_Value(temp_tr, "B_MUTE", 1)
    reaper.GetSetMediaTrackInfo_String(temp_tr, "P_NAME", "__RB_FX_PREVIEW__", true)

    local loaded = false
    if item.fx_chunk and item.fx_chunk ~= "" then
        loaded = InjectFXChunkIntoTrack(temp_tr, item.fx_chunk) and (reaper.TrackFX_GetCount(temp_tr) > 0)
    end

    if not loaded and item.raw_name and item.raw_name ~= "" then
        reaper.TrackFX_AddByName(temp_tr, item.raw_name, false, -1)
        loaded = (reaper.TrackFX_GetCount(temp_tr) > 0)
    end

    if loaded then
        reaper.TrackFX_SetEnabled(temp_tr, 0, item.enabled ~= false)
    end

    reaper.PreventUIRefresh(-1)

    if loaded then
        reaper.TrackFX_Show(temp_tr, 0, 3)
        editing_fx_state = {
            mode = "single",
            target_ref = { target_type = target_ref.target_type, index = target_ref.index },
            fx_index = list_idx,
            temp_track = temp_tr
        }
    else
        reaper.DeleteTrack(temp_tr)
    end
end

local function StartAddingFromNativeFXBrowser(target_ref)
    if editing_fx_state then FinishEditingPluginUI() end

    reaper.PreventUIRefresh(1)
    local tr_idx = reaper.CountTracks(0)
    reaper.InsertTrackAtIndex(tr_idx, false)
    local temp_tr = reaper.GetTrack(0, tr_idx)

    reaper.SetMediaTrackInfo_Value(temp_tr, "B_SHOWINTCP", 0)
    reaper.SetMediaTrackInfo_Value(temp_tr, "B_SHOWINMIXER", 0)
    reaper.SetMediaTrackInfo_Value(temp_tr, "B_MUTE", 1)
    reaper.GetSetMediaTrackInfo_String(temp_tr, "P_NAME", "__RB_FX_ADD__", true)
    reaper.PreventUIRefresh(-1)

    reaper.TrackFX_Show(temp_tr, 0, 1)

    editing_fx_state = {
        mode = "add_from_browser",
        target_ref = { target_type = target_ref.target_type, index = target_ref.index },
        temp_track = temp_tr
    }
end

local function MonitorPluginEditingWindow()
    if not editing_fx_state then return end
    local tr = editing_fx_state.temp_track
    if not tr or not reaper.ValidatePtr(tr, "MediaTrack*") then
        editing_fx_state = nil
        return
    end

    if editing_fx_state.mode == "single" then
        local hwnd = reaper.TrackFX_GetFloatingWindow(tr, 0)
        if not hwnd then
            FinishEditingPluginUI()
        end
    elseif editing_fx_state.mode == "add_from_browser" then
        if reaper.TrackFX_GetCount(tr) > 0 then
            FinishEditingPluginUI()
        else
            local chain_vis = reaper.TrackFX_GetChainVisible(tr)
            if chain_vis == -1 then
                FinishEditingPluginUI()
            end
        end
    end
end

-- ============================================================================
-- LEITURA DOS PLUGINS INSTALADOS NO REAPER
-- ============================================================================
local function LoadInstalledFX()
    if installed_fx_cache then return end
    installed_fx_cache = {}

    if not reaper.EnumInstalledFX then return end

    local i = 0
    while true do
        local retval, name, ident = reaper.EnumInstalledFX(i)
        if not retval then break end
        if name and name ~= "" then
            local is_vst3 = name:match("^VST3i?:") ~= nil
            local clean_display = name:gsub("^VST3i?:%s*", ""):gsub("^VSTi?:%s*", ""):gsub("^JS:%s*", ""):gsub("^CLAPi?:%s*", "")
            table.insert(installed_fx_cache, {
                raw_name = name,
                display_name = clean_display,
                is_vst3 = is_vst3
            })
        end
        i = i + 1
    end

    table.sort(installed_fx_cache, function(a, b)
        return a.display_name:lower() < b.display_name:lower()
    end)
end

-- ============================================================================
-- AÇÃO 1: CRIAR FOLDER
-- ============================================================================
local function ImGuiColorToReaperColor(rgba)
    local r = (rgba >> 24) & 0xFF
    local g = (rgba >> 16) & 0xFF
    local b = (rgba >> 8) & 0xFF
    return reaper.ColorToNative(r, g, b) | 0x1000000
end

local function ApplyCardOrInheritedColor(target_tr, reference_tr, use_color, color_rgba)
    if use_color then
        local native_col = ImGuiColorToReaperColor(color_rgba)
        reaper.SetTrackColor(target_tr, native_col)
    elseif reference_tr and reaper.ValidatePtr(reference_tr, "MediaTrack*") then
        local ref_col = reaper.GetTrackColor(reference_tr)
        if ref_col ~= 0 then
            reaper.SetTrackColor(target_tr, ref_col)
        end
    end
end

local function CreateFolderFromCard(card_idx)
    if editing_fx_state then
        FinishEditingPluginUI()
    end

    local card = folder_cards[card_idx]
    if not card then return end

    local sel_count = reaper.CountSelectedTracks(0)

    if sel_count == 0 then
        SetStatus(T("err_no_tracks"), true)
        return
    end

    local indices = {}
    for i = 0, sel_count - 1 do
        local tr = reaper.GetSelectedTrack(0, i)
        local idx = math.floor(reaper.GetMediaTrackInfo_Value(tr, "IP_TRACKNUMBER")) - 1
        table.insert(indices, idx)
    end
    table.sort(indices)

    for i = 2, #indices do
        if indices[i] ~= indices[i - 1] + 1 then
            SetStatus(T("err_non_contiguous"), true)
            return
        end
    end

    local first_idx = indices[1]
    local last_idx = indices[#indices]

    reaper.Undo_BeginBlock()
    reaper.PreventUIRefresh(1)

    reaper.InsertTrackAtIndex(first_idx, true)
    local folder_tr = reaper.GetTrack(0, first_idx)
    local track_below = reaper.GetTrack(0, first_idx + 1)

    local final_name = (card.name ~= "" and card.name) or ("Folder " .. card_idx)
    reaper.GetSetMediaTrackInfo_String(folder_tr, "P_NAME", final_name, true)

    ApplyCardOrInheritedColor(folder_tr, track_below, card.use_color, card.color_rgba)

    if card.use_fx and #card.fx_list > 0 then
        PopulateTrackWithFXList(folder_tr, card.fx_list)
    end

    local new_last_idx = last_idx + 1
    local last_tr = reaper.GetTrack(0, new_last_idx)

    reaper.SetMediaTrackInfo_Value(folder_tr, "I_FOLDERDEPTH", 1)
    local current_last_depth = reaper.GetMediaTrackInfo_Value(last_tr, "I_FOLDERDEPTH")
    reaper.SetMediaTrackInfo_Value(last_tr, "I_FOLDERDEPTH", current_last_depth - 1)

    reaper.SetOnlyTrackSelected(folder_tr)

    reaper.PreventUIRefresh(-1)
    reaper.TrackList_AdjustWindows(false)
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Roteador Reaper Brasil: " .. final_name, -1)

    SetStatus(string.format(T("ok_folder_created"), final_name, sel_count), false)

    local num = final_name:match("^Folder%s+(%d+)$")
    if num then
        card.name = "Folder " .. tostring(tonumber(num) + 1)
        SaveAllStateToExtState()
    end
end

-- ============================================================================
-- AÇÃO 2: ASSISTENTE E EXECUÇÃO DO SIDECHAIN (2 PASSOS)
-- ============================================================================
local function StartSidechainWizard(sc_idx)
    if editing_fx_state then
        FinishEditingPluginUI()
    end
    sc_wizard_state = {
        card_idx = sc_idx,
        step = 1,
        source_tracks = {}
    }
    show_sc_wizard_popup = true
end

local function ExecuteSidechainRouting(sc_idx, src_tracks, dst_tracks)
    local sc = sidechain_cards[sc_idx]
    if not sc then return end

    local src_opt = SC_SRC_OPTIONS[sc.src_idx] or SC_SRC_OPTIONS[1]
    local dst_opt = SC_DST_OPTIONS[sc.dst_idx] or SC_DST_OPTIONS[1]
    local midi_src_opt = SC_MIDI_OPTIONS[sc.midi_src_idx] or SC_MIDI_OPTIONS[1]
    local midi_dst_opt = SC_MIDI_OPTIONS[sc.midi_dst_idx] or SC_MIDI_OPTIONS[1]

    local midi_flags = ((midi_dst_opt.val & 31) << 5) | (midi_src_opt.val & 31)

    reaper.Undo_BeginBlock()
    reaper.PreventUIRefresh(1)

    for _, dst_tr in ipairs(dst_tracks) do
        if reaper.ValidatePtr(dst_tr, "MediaTrack*") then
            if dst_opt.req_ch and dst_opt.req_ch > 0 then
                local cur_ch = reaper.GetMediaTrackInfo_Value(dst_tr, "I_NCHAN")
                if cur_ch < dst_opt.req_ch then
                    reaper.SetMediaTrackInfo_Value(dst_tr, "I_NCHAN", dst_opt.req_ch)
                end
            end

            for _, src_tr in ipairs(src_tracks) do
                if reaper.ValidatePtr(src_tr, "MediaTrack*") then
                    if src_opt.req_ch and src_opt.req_ch > 0 then
                        local src_ch = reaper.GetMediaTrackInfo_Value(src_tr, "I_NCHAN")
                        if src_ch < src_opt.req_ch then
                            reaper.SetMediaTrackInfo_Value(src_tr, "I_NCHAN", src_opt.req_ch)
                        end
                    end

                    local send_idx = reaper.CreateTrackSend(src_tr, dst_tr)
                    if send_idx >= 0 then
                        reaper.SetTrackSendInfo_Value(src_tr, 0, send_idx, "I_SRCCHAN", src_opt.val)
                        reaper.SetTrackSendInfo_Value(src_tr, 0, send_idx, "I_DSTCHAN", dst_opt.val)
                        reaper.SetTrackSendInfo_Value(src_tr, 0, send_idx, "D_VOL", (src_opt.val >= 0 and dst_opt.val >= 0) and 1.0 or 0.0)
                        reaper.SetTrackSendInfo_Value(src_tr, 0, send_idx, "I_SENDMODE", 0)
                        reaper.SetTrackSendInfo_Value(src_tr, 0, send_idx, "I_MIDIFLAGS", midi_flags)
                    end
                end
            end

            if sc.use_fx and #sc.fx_list > 0 then
                PopulateTrackWithFXList(dst_tr, sc.fx_list)
            end
        end
    end

    reaper.PreventUIRefresh(-1)
    reaper.TrackList_AdjustWindows(false)
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Roteador Reaper Brasil: Sidechain " .. (sc.name or ""), -1)

    SetStatus(string.format(
        T("ok_sc_created"),
        sc.name or "Sidechain",
        src_opt.label,
        dst_opt.label,
        midi_src_opt.label,
        midi_dst_opt.label,
        #src_tracks,
        #dst_tracks
    ), false)
end

local function DrawSidechainWizardModal()
    if show_sc_wizard_popup and sc_wizard_state then
        local sc = sidechain_cards[sc_wizard_state.card_idx]
        local title = string.format(T("sc_wiz_title"), sc and sc.name or "Sidechain") .. "###SCWizard"
        reaper.ImGui_OpenPopup(ctx, title)
        show_sc_wizard_popup = false
    end

    if not sc_wizard_state then return end
    local sc = sidechain_cards[sc_wizard_state.card_idx]
    if not sc then
        sc_wizard_state = nil
        return
    end

    local modal_id = string.format(T("sc_wiz_title"), sc.name) .. "###SCWizard"
    reaper.ImGui_SetNextWindowSize(ctx, 540, 235, reaper.ImGui_Cond_Appearing())

    if reaper.ImGui_BeginPopupModal(ctx, modal_id, true, reaper.ImGui_WindowFlags_NoResize()) then
        local sel_now = reaper.CountSelectedTracks(0)

        if sc_wizard_state.step == 1 then
            reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), THEME.accent_cyan)
            reaper.ImGui_TextWrapped(ctx, T("sc_wiz_step1"))
            reaper.ImGui_PopStyleColor(ctx, 1)
        else
            reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0x4ADE80FF)
            reaper.ImGui_TextWrapped(ctx, T("sc_wiz_step2"))
            reaper.ImGui_PopStyleColor(ctx, 1)
        end

        reaper.ImGui_Spacing(ctx)
        reaper.ImGui_Text(ctx, string.format(T("sc_wiz_sel_count"), sel_now))
        reaper.ImGui_Spacing(ctx)
        reaper.ImGui_Separator(ctx)
        reaper.ImGui_Spacing(ctx)

        if DrawGradientButton("##SCWizOK", T("sc_wiz_ok"), 120, 28, THEME.grad_green, nil) then
            if sc_wizard_state.step == 1 then
                if sel_now == 0 then
                    sc_wizard_state = nil
                    reaper.ImGui_CloseCurrentPopup(ctx)
                    QueueDeferredAction(function()
                        SetStatus(T("err_sc_no_src"), true)
                    end)
                else
                    local srcs = {}
                    for i = 0, sel_now - 1 do
                        table.insert(srcs, reaper.GetSelectedTrack(0, i))
                    end
                    sc_wizard_state.source_tracks = srcs
                    sc_wizard_state.step = 2
                    QueueDeferredAction(function()
                        reaper.Main_OnCommand(40297, 0)
                    end)
                end
            elseif sc_wizard_state.step == 2 then
                if sel_now == 0 then
                    sc_wizard_state = nil
                    reaper.ImGui_CloseCurrentPopup(ctx)
                    QueueDeferredAction(function()
                        SetStatus(T("err_sc_no_dst"), true)
                    end)
                else
                    local dsts = {}
                    for i = 0, sel_now - 1 do
                        table.insert(dsts, reaper.GetSelectedTrack(0, i))
                    end

                    local card_idx = sc_wizard_state.card_idx
                    local srcs = sc_wizard_state.source_tracks

                    for _, s_tr in ipairs(srcs) do
                        if not reaper.ValidatePtr(s_tr, "MediaTrack*") then
                            sc_wizard_state = nil
                            reaper.ImGui_CloseCurrentPopup(ctx)
                            QueueDeferredAction(function()
                                SetStatus(T("err_sc_src_deleted"), true)
                            end)
                            reaper.ImGui_EndPopup(ctx)
                            return
                        end
                    end

                    for _, s_tr in ipairs(srcs) do
                        for _, d_tr in ipairs(dsts) do
                            if s_tr == d_tr then
                                local _, tr_name = reaper.GetTrackName(d_tr, "")
                                sc_wizard_state = nil
                                reaper.ImGui_CloseCurrentPopup(ctx)
                                QueueDeferredAction(function()
                                    SetStatus(string.format(T("err_sc_same_track"), tr_name), true)
                                end)
                                reaper.ImGui_EndPopup(ctx)
                                return
                            end
                        end
                    end

                    sc_wizard_state = nil
                    reaper.ImGui_CloseCurrentPopup(ctx)
                    QueueDeferredAction(function()
                        ExecuteSidechainRouting(card_idx, srcs, dsts)
                    end)
                end
            end
        end

        reaper.ImGui_SameLine(ctx, 0, 12)
        if DrawPillButton("##SCWizCancel", T("sc_wiz_cancel"), 120, 28, false) then
            sc_wizard_state = nil
            reaper.ImGui_CloseCurrentPopup(ctx)
        end

        reaper.ImGui_EndPopup(ctx)
    else
        sc_wizard_state = nil
    end
end

-- ============================================================================
-- AÇÃO 3: PROCESSAMENTO PARALELO (1 TRACK OU MÚLTIPLAS TRACKS COM FOLDER)
-- ============================================================================
local function ExecuteParallelSingleTrack(pr_idx, target_idx)
    local pr = parallel_cards[pr_idx]
    if not pr then return end

    reaper.Undo_BeginBlock()
    reaper.PreventUIRefresh(1)

    reaper.InsertTrackAtIndex(target_idx, true)
    local parallel_tr = reaper.GetTrack(0, target_idx)
    local source_tr = reaper.GetTrack(0, target_idx + 1)

    local final_name = (pr.name ~= "" and pr.name) or ("Parallel " .. pr_idx)
    reaper.GetSetMediaTrackInfo_String(parallel_tr, "P_NAME", final_name, true)

    ApplyCardOrInheritedColor(parallel_tr, source_tr, pr.use_color, pr.color_rgba)

    if pr.use_fx and #pr.fx_list > 0 then
        PopulateTrackWithFXList(parallel_tr, pr.fx_list)
    end

    local send_idx = reaper.CreateTrackSend(source_tr, parallel_tr)
    if send_idx >= 0 then
        reaper.SetTrackSendInfo_Value(source_tr, 0, send_idx, "I_SRCCHAN", 0)
        reaper.SetTrackSendInfo_Value(source_tr, 0, send_idx, "I_DSTCHAN", 0)
        reaper.SetTrackSendInfo_Value(source_tr, 0, send_idx, "D_VOL", 1.0)
        reaper.SetTrackSendInfo_Value(source_tr, 0, send_idx, "I_SENDMODE", 0)
    end

    reaper.SetOnlyTrackSelected(parallel_tr)

    reaper.PreventUIRefresh(-1)
    reaper.TrackList_AdjustWindows(false)
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Roteador Reaper Brasil: " .. final_name, -1)

    SetStatus(string.format(T("ok_parallel_single"), final_name), false)

    local num = final_name:match("^Parallel%s+(%d+)$")
    if num then
        pr.name = "Parallel " .. tostring(tonumber(num) + 1)
        SaveAllStateToExtState()
    end
end

local function ExecuteParallelWithFolder(pr_idx, sorted_indices, folder_custom_name)
    local pr = parallel_cards[pr_idx]
    if not pr then return end

    local first_idx = sorted_indices[1]
    local last_idx = sorted_indices[#sorted_indices]
    local sel_count = #sorted_indices

    reaper.Undo_BeginBlock()
    reaper.PreventUIRefresh(1)

    reaper.InsertTrackAtIndex(first_idx, true)
    local folder_tr = reaper.GetTrack(0, first_idx)
    local first_child_tr = reaper.GetTrack(0, first_idx + 1)

    local clean_folder_name = tostring(folder_custom_name or ""):gsub("%z", ""):gsub("^%s+", ""):gsub("%s+$", "")
    reaper.GetSetMediaTrackInfo_String(folder_tr, "P_NAME", clean_folder_name, true)

    ApplyCardOrInheritedColor(folder_tr, first_child_tr, false, 0)

    local shifted_last_idx = last_idx + 1
    local last_child_tr = reaper.GetTrack(0, shifted_last_idx)
    reaper.SetMediaTrackInfo_Value(folder_tr, "I_FOLDERDEPTH", 1)
    local current_last_depth = reaper.GetMediaTrackInfo_Value(last_child_tr, "I_FOLDERDEPTH")
    reaper.SetMediaTrackInfo_Value(last_child_tr, "I_FOLDERDEPTH", current_last_depth - 1)

    reaper.InsertTrackAtIndex(first_idx, true)
    local parallel_tr = reaper.GetTrack(0, first_idx)
    local folder_tr_shifted = reaper.GetTrack(0, first_idx + 1)

    local final_parallel_name = (pr.name ~= "" and pr.name) or ("Parallel " .. pr_idx)
    reaper.GetSetMediaTrackInfo_String(parallel_tr, "P_NAME", final_parallel_name, true)

    ApplyCardOrInheritedColor(parallel_tr, folder_tr_shifted, pr.use_color, pr.color_rgba)

    if pr.use_fx and #pr.fx_list > 0 then
        PopulateTrackWithFXList(parallel_tr, pr.fx_list)
    end

    local send_idx = reaper.CreateTrackSend(folder_tr_shifted, parallel_tr)
    if send_idx >= 0 then
        reaper.SetTrackSendInfo_Value(folder_tr_shifted, 0, send_idx, "I_SRCCHAN", 0)
        reaper.SetTrackSendInfo_Value(folder_tr_shifted, 0, send_idx, "I_DSTCHAN", 0)
        reaper.SetTrackSendInfo_Value(folder_tr_shifted, 0, send_idx, "D_VOL", 1.0)
        reaper.SetTrackSendInfo_Value(folder_tr_shifted, 0, send_idx, "I_SENDMODE", 0)
    end

    reaper.SetOnlyTrackSelected(parallel_tr)

    reaper.PreventUIRefresh(-1)
    reaper.TrackList_AdjustWindows(false)
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Roteador Reaper Brasil: " .. final_parallel_name, -1)

    local folder_label_status = (clean_folder_name ~= "") and (" '" .. clean_folder_name .. "'") or ""
    SetStatus(string.format(T("ok_parallel_multi"), folder_label_status, sel_count, final_parallel_name), false)

    local num = final_parallel_name:match("^Parallel%s+(%d+)$")
    if num then
        pr.name = "Parallel " .. tostring(tonumber(num) + 1)
        SaveAllStateToExtState()
    end
end

local function StartParallelFromCard(pr_idx)
    if editing_fx_state then
        FinishEditingPluginUI()
    end

    local pr = parallel_cards[pr_idx]
    if not pr then return end

    local sel_count = reaper.CountSelectedTracks(0)
    if sel_count == 0 then
        SetStatus(T("err_no_tracks"), true)
        return
    end

    local indices = {}
    for i = 0, sel_count - 1 do
        local tr = reaper.GetSelectedTrack(0, i)
        local idx = math.floor(reaper.GetMediaTrackInfo_Value(tr, "IP_TRACKNUMBER")) - 1
        table.insert(indices, idx)
    end
    table.sort(indices)

    if sel_count == 1 then
        ExecuteParallelSingleTrack(pr_idx, indices[1])
        return
    end

    for i = 2, #indices do
        if indices[i] ~= indices[i - 1] + 1 then
            SetStatus(T("err_non_contiguous"), true)
            return
        end
    end

    parallel_folder_dialog_state = {
        card_idx = pr_idx,
        sorted_indices = indices,
        folder_name = "",
        needs_focus = true
    }
    show_parallel_folder_popup = true
end

local function DrawParallelFolderNameModal()
    if show_parallel_folder_popup and parallel_folder_dialog_state then
        local title = T("parallel_folder_modal_title") .. "###ParallelFolderModal"
        reaper.ImGui_OpenPopup(ctx, title)
        show_parallel_folder_popup = false
    end

    if not parallel_folder_dialog_state then return end

    local modal_id = T("parallel_folder_modal_title") .. "###ParallelFolderModal"
    reaper.ImGui_SetNextWindowSize(ctx, 520, 240, reaper.ImGui_Cond_Appearing())

    if reaper.ImGui_BeginPopupModal(ctx, modal_id, true, reaper.ImGui_WindowFlags_NoResize()) then
        local st = parallel_folder_dialog_state
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0x5EEAD4FF)
        reaper.ImGui_TextWrapped(ctx, string.format(T("parallel_folder_modal_desc"), #st.sorted_indices))
        reaper.ImGui_PopStyleColor(ctx, 1)

        reaper.ImGui_Spacing(ctx)
        reaper.ImGui_AlignTextToFramePadding(ctx)
        reaper.ImGui_Text(ctx, T("parallel_folder_input_lbl"))
        reaper.ImGui_SameLine(ctx, 0, 8)
        reaper.ImGui_SetNextItemWidth(ctx, 310)
        if st.needs_focus then
            reaper.ImGui_SetKeyboardFocusHere(ctx)
            st.needs_focus = false
        end

        local _, updated_text
        if reaper.ImGui_InputTextWithHint then
            _, updated_text = reaper.ImGui_InputTextWithHint(
                ctx,
                "##ParallelFolderNameInput",
                T("parallel_folder_input_hint"),
                st.folder_name or ""
            )
        else
            _, updated_text = reaper.ImGui_InputText(
                ctx,
                "##ParallelFolderNameInput",
                st.folder_name or ""
            )
        end
        if updated_text ~= nil then
            st.folder_name = updated_text
        end

        reaper.ImGui_Spacing(ctx)
        reaper.ImGui_Separator(ctx)
        reaper.ImGui_Spacing(ctx)

        if DrawGradientButton("##ParallelFolderOK", T("sc_wiz_ok"), 120, 28, THEME.grad_parallel, nil) then
            local card_idx = st.card_idx
            local sorted_indices = st.sorted_indices
            local chosen_name = st.folder_name or ""
            parallel_folder_dialog_state = nil
            reaper.ImGui_CloseCurrentPopup(ctx)
            QueueDeferredAction(function()
                ExecuteParallelWithFolder(card_idx, sorted_indices, chosen_name)
            end)
        end

        reaper.ImGui_SameLine(ctx, 0, 12)
        if DrawPillButton("##ParallelFolderCancel", T("sc_wiz_cancel"), 120, 28, false) then
            parallel_folder_dialog_state = nil
            reaper.ImGui_CloseCurrentPopup(ctx)
        end

        reaper.ImGui_EndPopup(ctx)
    else
        parallel_folder_dialog_state = nil
    end
end

-- ============================================================================
-- AÇÃO 4: ASSISTENTE E CRIAÇÃO DE CANAIS AUXILIARES
-- ============================================================================
local function InsertSingleAuxTrack(aux_idx, src_tracks, send_minus_inf)
    local ax = aux_cards[aux_idx]
    if not ax then return nil, 0 end

    local bottom_idx = reaper.CountTracks(0)
    reaper.InsertTrackAtIndex(bottom_idx, true)
    local aux_tr = reaper.GetTrack(0, bottom_idx)

    local final_name = (ax.name ~= "" and ax.name) or ("Aux " .. aux_idx)
    reaper.GetSetMediaTrackInfo_String(aux_tr, "P_NAME", final_name, true)

    if ax.use_color then
        local native_col = ImGuiColorToReaperColor(ax.color_rgba)
        reaper.SetTrackColor(aux_tr, native_col)
    end

    if ax.use_fx and #ax.fx_list > 0 then
        PopulateTrackWithFXList(aux_tr, ax.fx_list)
    end

    local send_vol = send_minus_inf and 0.0 or 1.0
    local valid_sends = 0
    for _, src_tr in ipairs(src_tracks or {}) do
        if reaper.ValidatePtr(src_tr, "MediaTrack*") and src_tr ~= aux_tr then
            local send_idx = reaper.CreateTrackSend(src_tr, aux_tr)
            if send_idx >= 0 then
                reaper.SetTrackSendInfo_Value(src_tr, 0, send_idx, "I_SRCCHAN", 0)
                reaper.SetTrackSendInfo_Value(src_tr, 0, send_idx, "I_DSTCHAN", 0)
                reaper.SetTrackSendInfo_Value(src_tr, 0, send_idx, "D_VOL", send_vol)
                reaper.SetTrackSendInfo_Value(src_tr, 0, send_idx, "I_SENDMODE", 0)
                valid_sends = valid_sends + 1
            end
        end
    end

    return aux_tr, valid_sends, final_name
end

local function ExecuteCreateAuxChannel(aux_idx, src_tracks, send_minus_inf)
    local ax = aux_cards[aux_idx]
    if not ax then return end

    reaper.Undo_BeginBlock()
    reaper.PreventUIRefresh(1)

    local aux_tr, valid_sends, final_name = InsertSingleAuxTrack(aux_idx, src_tracks, send_minus_inf)
    if aux_tr then
        reaper.SetOnlyTrackSelected(aux_tr)
    end

    reaper.PreventUIRefresh(-1)
    reaper.TrackList_AdjustWindows(false)
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Roteador Reaper Brasil: Aux " .. (final_name or ""), -1)

    if valid_sends > 0 then
        local level_str = send_minus_inf and "-inf dB" or "0.0 dB"
        SetStatus(string.format(T("ok_aux_created_with_sends"), final_name, valid_sends, level_str), false)
    else
        SetStatus(string.format(T("ok_aux_created_no_sends"), final_name), false)
    end
end

local function ExecuteCreateAllAuxChannelsDirect()
    if editing_fx_state then
        FinishEditingPluginUI()
    end
    if #aux_cards == 0 then return end

    reaper.Undo_BeginBlock()
    reaper.PreventUIRefresh(1)

    local last_created_tr = nil
    for idx = 1, #aux_cards do
        local tr = InsertSingleAuxTrack(idx, {}, false)
        if tr then
            last_created_tr = tr
        end
    end

    if last_created_tr then
        reaper.SetOnlyTrackSelected(last_created_tr)
    end

    reaper.PreventUIRefresh(-1)
    reaper.TrackList_AdjustWindows(false)
    reaper.UpdateArrange()
    reaper.Undo_EndBlock("Roteador Reaper Brasil: Criar Todos os Auxiliares", -1)

    SetStatus(string.format(T("ok_all_aux_created"), #aux_cards), false)
end

local function StartAuxWizard(aux_idx)
    if editing_fx_state then
        FinishEditingPluginUI()
    end
    local ax = aux_cards[aux_idx]
    if not ax then return end

    if ax.skip_sends then
        ExecuteCreateAuxChannel(aux_idx, {}, false)
        return
    end

    aux_wizard_state = {
        card_idx = aux_idx,
        minus_inf = (ax.default_minus_inf == true)
    }
    show_aux_wizard_popup = true
end

local function DrawAuxWizardModal()
    if show_aux_wizard_popup and aux_wizard_state then
        local ax = aux_cards[aux_wizard_state.card_idx]
        local title = string.format(T("aux_wiz_title"), ax and ax.name or "Aux") .. "###AuxWizard"
        reaper.ImGui_OpenPopup(ctx, title)
        show_aux_wizard_popup = false
    end

    if not aux_wizard_state then return end
    local ax = aux_cards[aux_wizard_state.card_idx]
    if not ax then
        aux_wizard_state = nil
        return
    end

    local modal_id = string.format(T("aux_wiz_title"), ax.name) .. "###AuxWizard"
    reaper.ImGui_SetNextWindowSize(ctx, 540, 235, reaper.ImGui_Cond_Appearing())

    if reaper.ImGui_BeginPopupModal(ctx, modal_id, true, reaper.ImGui_WindowFlags_NoResize()) then
        local sel_now = reaper.CountSelectedTracks(0)

        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0xC4B5FDFF)
        reaper.ImGui_TextWrapped(ctx, T("aux_wiz_desc"))
        reaper.ImGui_PopStyleColor(ctx, 1)

        reaper.ImGui_Spacing(ctx)
        reaper.ImGui_AlignTextToFramePadding(ctx)
        reaper.ImGui_Text(ctx, string.format(T("sc_wiz_sel_count"), sel_now))

        reaper.ImGui_SameLine(ctx, 0, 18)
        local _, new_minus_inf = DrawToggleSwitch("##AuxWizMinusInfToggle", aux_wizard_state.minus_inf == true, 0xA78BFAFF, T("aux_wiz_minus_inf_lbl"))
        aux_wizard_state.minus_inf = new_minus_inf
        if reaper.ImGui_IsItemHovered(ctx) then
            reaper.ImGui_SetTooltip(ctx, T("aux_wiz_minus_inf_tip"))
        end

        reaper.ImGui_Spacing(ctx)
        reaper.ImGui_Separator(ctx)
        reaper.ImGui_Spacing(ctx)

        if DrawGradientButton("##AuxWizOK", T("sc_wiz_ok"), 120, 28, THEME.grad_green, nil) then
            local srcs = {}
            for i = 0, sel_now - 1 do
                table.insert(srcs, reaper.GetSelectedTrack(0, i))
            end
            local card_idx = aux_wizard_state.card_idx
            local use_minus_inf = (aux_wizard_state.minus_inf == true)

            if aux_cards[card_idx] then
                aux_cards[card_idx].default_minus_inf = use_minus_inf
                SaveAllStateToExtState()
            end

            aux_wizard_state = nil
            reaper.ImGui_CloseCurrentPopup(ctx)
            QueueDeferredAction(function()
                ExecuteCreateAuxChannel(card_idx, srcs, use_minus_inf)
            end)
        end

        reaper.ImGui_SameLine(ctx, 0, 12)
        if DrawPillButton("##AuxWizCancel", T("sc_wiz_cancel"), 120, 28, false) then
            aux_wizard_state = nil
            reaper.ImGui_CloseCurrentPopup(ctx)
        end

        reaper.ImGui_EndPopup(ctx)
    else
        aux_wizard_state = nil
    end
end

-- ============================================================================
-- MODAL DE CONFIRMAÇÃO: RESTAURAR PADRÕES DE FÁBRICA
-- ============================================================================
local function PerformFactoryReset()
    if editing_fx_state then
        FinishEditingPluginUI()
    end
    active_fx_target = nil
    sc_wizard_state = nil
    parallel_folder_dialog_state = nil
    aux_wizard_state = nil
    card_drag_state = nil

    folder_cards = { CreateDefaultFolderCard(1) }
    sidechain_cards = { CreateDefaultSidechainCard(1) }
    parallel_cards = { CreateDefaultParallelCard(1) }
    aux_cards = { CreateDefaultAuxCard(1) }

    SaveAllStateToExtState()
    SetStatus(T("ok_factory_reset"), false)
end

local function DrawFactoryResetModal()
    if show_factory_reset_popup then
        reaper.ImGui_OpenPopup(ctx, T("factory_reset_title") .. "###FactoryResetModal")
        show_factory_reset_popup = false
    end

    reaper.ImGui_SetNextWindowSize(ctx, 440, 175, reaper.ImGui_Cond_Appearing())
    if reaper.ImGui_BeginPopupModal(ctx, T("factory_reset_title") .. "###FactoryResetModal", true, reaper.ImGui_WindowFlags_NoResize()) then
        reaper.ImGui_TextWrapped(ctx, T("factory_reset_msg"))
        reaper.ImGui_Spacing(ctx)
        reaper.ImGui_Separator(ctx)
        reaper.ImGui_Spacing(ctx)

        if DrawGradientButton("##FactoryResetYes", T("factory_reset_yes"), 120, 28, THEME.grad_danger, nil) then
            reaper.ImGui_CloseCurrentPopup(ctx)
            QueueDeferredAction(function()
                PerformFactoryReset()
            end)
        end

        reaper.ImGui_SameLine(ctx, 0, 12)
        if DrawPillButton("##FactoryResetNo", T("factory_reset_no"), 120, 28, false) then
            reaper.ImGui_CloseCurrentPopup(ctx)
        end

        reaper.ImGui_EndPopup(ctx)
    end
end

-- ============================================================================
-- MODAL DE SELEÇÃO E CONFIGURAÇÃO DE PLUGINS / FX CHAINS
-- ============================================================================
local function DrawFXConfigModal()
    local card = GetActiveFXCard()

    if show_fx_popup and card then
        LoadInstalledFX()
        local title = string.format(T("fx_modal_title"), card.name or "") .. "###FXModal"
        reaper.ImGui_OpenPopup(ctx, title)
        show_fx_popup = false
    end

    if not card then return end
    local modal_id = string.format(T("fx_modal_title"), card.name or "") .. "###FXModal"

    reaper.ImGui_SetNextWindowSize(ctx, 840, 490, reaper.ImGui_Cond_Appearing())
    local modal_open = true
    if reaper.ImGui_BeginPopupModal(ctx, modal_id, modal_open, reaper.ImGui_WindowFlags_NoResize()) then
        reaper.ImGui_SetNextItemWidth(ctx, 240)
        local _
        _, fx_search_query = reaper.ImGui_InputTextWithHint(ctx, "##FXSearch", T("fx_search_hint"), fx_search_query)

        reaper.ImGui_SameLine(ctx, 0, 12)
        local _, new_vst3 = DrawToggleSwitch("##OnlyVST3Toggle", fx_only_vst3, THEME.accent_cyan, T("fx_only_vst3"))
        fx_only_vst3 = new_vst3

        local fx_win_label = T("fx_open_reaper_fx_btn")
        local fx_win_w = reaper.ImGui_CalcTextSize(ctx, fx_win_label) + 24
        reaper.ImGui_SameLine(ctx)
        reaper.ImGui_SetCursorPosX(ctx, reaper.ImGui_GetWindowWidth(ctx) - fx_win_w - 14)

        if DrawGradientButton("##OpenReaperFXBtn", fx_win_label, fx_win_w, 26, THEME.grad_green, nil) then
            StartAddingFromNativeFXBrowser(active_fx_target)
        end
        if reaper.ImGui_IsItemHovered(ctx) then
            reaper.ImGui_SetTooltip(ctx, T("fx_open_reaper_fx_tip"))
        end

        reaper.ImGui_Spacing(ctx)
        reaper.ImGui_Separator(ctx)
        reaper.ImGui_Spacing(ctx)

        local filtered_fx = {}
        local q = fx_search_query:lower()
        if installed_fx_cache then
            for _, item in ipairs(installed_fx_cache) do
                local pass_type = (not fx_only_vst3) or item.is_vst3
                local pass_search = (q == "") or (item.display_name:lower():find(q, 1, true) ~= nil)
                if pass_type and pass_search then
                    table.insert(filtered_fx, item)
                end
            end
        end

        local list_h = 300

        PushFontSafe(font_bold, 15)
        reaper.ImGui_TextColored(ctx, THEME.accent_cyan, string.format(T("fx_col_available"), #filtered_fx))
        reaper.ImGui_SameLine(ctx, 405)
        reaper.ImGui_TextColored(ctx, 0x4ADE80FF, string.format(T("fx_col_selected"), #card.fx_list))
        reaper.ImGui_PopFont(ctx)

        if reaper.ImGui_BeginChild(ctx, "InstalledFXList", 285, list_h, CHILD_BORDER_FLAG) then
            for idx, item in ipairs(filtered_fx) do
                local is_sel = (selected_installed_idx == idx)
                if reaper.ImGui_Selectable(ctx, item.display_name .. "##inst_" .. idx, is_sel) then
                    selected_installed_idx = idx
                end
                if reaper.ImGui_IsItemHovered(ctx) and reaper.ImGui_IsMouseDoubleClicked(ctx, 0) then
                    table.insert(card.fx_list, {
                        raw_name = item.raw_name,
                        display_name = item.display_name,
                        fx_chunk = nil,
                        enabled = true
                    })
                    SaveAllStateToExtState()
                end
            end
            reaper.ImGui_EndChild(ctx)
        end

        reaper.ImGui_SameLine(ctx, 0, 8)
        reaper.ImGui_BeginGroup(ctx)
        reaper.ImGui_Dummy(ctx, 1, (list_h / 2) - 18)
        local can_add = (selected_installed_idx ~= nil and filtered_fx[selected_installed_idx] ~= nil)
        reaper.ImGui_BeginDisabled(ctx, not can_add)
        if DrawGradientButton("##AddFXToCardBtn", T("fx_add_btn"), 90, 30, THEME.grad_folder, nil) and can_add then
            local chosen = filtered_fx[selected_installed_idx]
            table.insert(card.fx_list, {
                raw_name = chosen.raw_name,
                display_name = chosen.display_name,
                fx_chunk = nil,
                enabled = true
            })
            SaveAllStateToExtState()
        end
        reaper.ImGui_EndDisabled(ctx)
        reaper.ImGui_EndGroup(ctx)

        reaper.ImGui_SameLine(ctx, 0, 8)
        if reaper.ImGui_BeginChild(ctx, "SelectedFolderFXList", 415, list_h, CHILD_BORDER_FLAG) then
            if #card.fx_list == 0 then
                reaper.ImGui_TextDisabled(ctx, T("fx_empty_selected"))
            else
                local remove_idx = nil
                local edit_idx = nil
                local swap_a, swap_b = nil, nil

                local btn_up_x = 255
                local max_label_px = btn_up_x - 36

                for i, fx in ipairs(card.fx_list) do
                    local is_enabled = (fx.enabled ~= false)
                    local changed_en, new_en = reaper.ImGui_Checkbox(ctx, "##fx_en_" .. i, is_enabled)
                    if changed_en then
                        fx.enabled = new_en
                        SaveAllStateToExtState()
                    end
                    if reaper.ImGui_IsItemHovered(ctx) then
                        reaper.ImGui_SetTooltip(ctx, T("fx_bypass_tip"))
                    end

                    reaper.ImGui_SameLine(ctx, 0, 6)
                    local is_custom = (fx.fx_chunk ~= nil and fx.fx_chunk ~= "")
                    local full_label = string.format("%d. %s", i, fx.display_name)
                    local clipped_label = TruncateTextToWidth(full_label, max_label_px)

                    if not is_enabled then
                        reaper.ImGui_TextDisabled(ctx, clipped_label)
                    elseif is_custom then
                        reaper.ImGui_TextColored(ctx, 0x4ADE80FF, clipped_label)
                    else
                        reaper.ImGui_Text(ctx, clipped_label)
                    end
                    if clipped_label ~= full_label and reaper.ImGui_IsItemHovered(ctx) then
                        reaper.ImGui_SetTooltip(ctx, full_label)
                    end

                    reaper.ImGui_SameLine(ctx, btn_up_x)
                    reaper.ImGui_BeginDisabled(ctx, i == 1)
                    if reaper.ImGui_SmallButton(ctx, "^##up_" .. i) then
                        swap_a, swap_b = i, i - 1
                    end
                    reaper.ImGui_EndDisabled(ctx)
                    if reaper.ImGui_IsItemHovered(ctx) then
                        reaper.ImGui_SetTooltip(ctx, T("fx_move_up_tip"))
                    end

                    reaper.ImGui_SameLine(ctx, 278)
                    reaper.ImGui_BeginDisabled(ctx, i == #card.fx_list)
                    if reaper.ImGui_SmallButton(ctx, "v##dn_" .. i) then
                        swap_a, swap_b = i, i + 1
                    end
                    reaper.ImGui_EndDisabled(ctx)
                    if reaper.ImGui_IsItemHovered(ctx) then
                        reaper.ImGui_SetTooltip(ctx, T("fx_move_down_tip"))
                    end

                    reaper.ImGui_SameLine(ctx, 305)
                    if is_custom then
                        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), THEME.btn_green)
                    end
                    if reaper.ImGui_SmallButton(ctx, T("fx_edit_btn") .. "##ed_" .. i) then
                        edit_idx = i
                    end
                    if is_custom then
                        reaper.ImGui_PopStyleColor(ctx, 1)
                    end
                    if reaper.ImGui_IsItemHovered(ctx) then
                        reaper.ImGui_SetTooltip(ctx, T("fx_edit_tip"))
                    end

                    reaper.ImGui_SameLine(ctx, 372)
                    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), THEME.btn_danger)
                    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), THEME.btn_danger_hov)
                    if reaper.ImGui_SmallButton(ctx, "X##rem_fx_" .. i) then
                        remove_idx = i
                    end
                    reaper.ImGui_PopStyleColor(ctx, 2)
                end

                if swap_a and swap_b then
                    card.fx_list[swap_a], card.fx_list[swap_b] = card.fx_list[swap_b], card.fx_list[swap_a]
                    SaveAllStateToExtState()
                end

                if edit_idx then
                    StartEditingSinglePluginUI(active_fx_target, edit_idx)
                end

                if remove_idx then
                    if editing_fx_state and editing_fx_state.mode == "single" and editing_fx_state.fx_index == remove_idx then
                        FinishEditingPluginUI()
                    end
                    table.remove(card.fx_list, remove_idx)
                    SaveAllStateToExtState()
                end
            end
            reaper.ImGui_EndChild(ctx)
        end

        reaper.ImGui_Spacing(ctx)

        local win_w = reaper.ImGui_GetWindowWidth(ctx)
        local close_w = 110
        local clear_w = 115
        local right_margin = 14

        if #card.fx_list > 0 then
            reaper.ImGui_SetCursorPosX(ctx, win_w - close_w - clear_w - right_margin - 8)
            if DrawGradientButton("##FXClearBtn", T("fx_clear"), clear_w, 28, THEME.grad_danger, nil) then
                reaper.ImGui_OpenPopup(ctx, T("fx_clear_confirm_title") .. "###ConfirmClearFX")
            end
            reaper.ImGui_SameLine(ctx, 0, 8)
        else
            reaper.ImGui_SetCursorPosX(ctx, win_w - close_w - right_margin)
        end

        if DrawGradientButton("##FXDoneBtn", T("fx_close"), close_w, 28, THEME.grad_folder, nil) then
            if editing_fx_state then FinishEditingPluginUI() end
            reaper.ImGui_CloseCurrentPopup(ctx)
        end

        reaper.ImGui_SetNextWindowSize(ctx, 430, 170, reaper.ImGui_Cond_Appearing())
        if reaper.ImGui_BeginPopupModal(ctx, T("fx_clear_confirm_title") .. "###ConfirmClearFX", true, reaper.ImGui_WindowFlags_NoResize()) then
            reaper.ImGui_TextWrapped(ctx, T("fx_clear_confirm_msg"))
            reaper.ImGui_Spacing(ctx)
            reaper.ImGui_Separator(ctx)
            reaper.ImGui_Spacing(ctx)

            if DrawGradientButton("##FXConfirmYes", T("fx_yes"), 120, 28, THEME.grad_danger, nil) then
                if editing_fx_state then FinishEditingPluginUI() end
                card.fx_list = {}
                SaveAllStateToExtState()
                reaper.ImGui_CloseCurrentPopup(ctx)
            end

            reaper.ImGui_SameLine(ctx, 0, 12)
            if DrawPillButton("##FXConfirmNo", T("fx_no"), 120, 28, false) then
                reaper.ImGui_CloseCurrentPopup(ctx)
            end

            reaper.ImGui_EndPopup(ctx)
        end

        reaper.ImGui_EndPopup(ctx)
    end
end

-- ============================================================================
-- HELPER PARA RENDERIZAR A MENSAGEM DE STATUS (COM FADE-OUT DE 5s)
-- ============================================================================
local function DrawStatusLine(wrap_text)
    if status_msg ~= "" then
        local elapsed = reaper.time_precise() - status_timestamp
        local total_dur = STATUS_HOLD_SEC + STATUS_FADE_SEC

        if elapsed >= total_dur then
            status_msg = ""
            status_is_error = false
            reaper.ImGui_TextDisabled(ctx, " ")
        else
            local alpha_ratio = 1.0
            if elapsed > STATUS_HOLD_SEC then
                alpha_ratio = 1.0 - ((elapsed - STATUS_HOLD_SEC) / STATUS_FADE_SEC)
                if alpha_ratio < 0.0 then alpha_ratio = 0.0 end
            end

            local alpha_byte = math.floor(alpha_ratio * 255 + 0.5)
            local base_rgb = status_is_error and 0xF8717100 or 0x38BDF800
            local msg_color = base_rgb | alpha_byte

            if wrap_text then
                reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), msg_color)
                reaper.ImGui_TextWrapped(ctx, status_msg)
                reaper.ImGui_PopStyleColor(ctx, 1)
            else
                reaper.ImGui_TextColored(ctx, msg_color, status_msg)
            end

            if reaper.ImGui_IsItemHovered(ctx) then
                if reaper.ImGui_SetMouseCursor and reaper.ImGui_MouseCursor_Hand then
                    reaper.ImGui_SetMouseCursor(ctx, reaper.ImGui_MouseCursor_Hand())
                end
                reaper.ImGui_SetTooltip(ctx, T("status_dismiss_tip"))
            end
            if reaper.ImGui_IsItemClicked(ctx) then
                status_msg = ""
                status_is_error = false
            end
        end
    else
        reaper.ImGui_TextDisabled(ctx, " ")
    end
end

-- ============================================================================
-- HELPER PARA DESENHAR O BANNER / LOGO NO CABEÇALHO
-- ============================================================================
local function DrawHeaderBanner(target_h, max_w)
    if logo_img and logo_orig_w > 0 and logo_orig_h > 0 then
        local aspect = logo_orig_w / logo_orig_h
        local draw_h = target_h
        local draw_w = draw_h * aspect
        if max_w and draw_w > max_w then
            draw_w = max_w
            draw_h = draw_w / aspect
        end
        reaper.ImGui_Image(ctx, logo_img, draw_w, draw_h)
        return true
    end
    return false
end

-- ============================================================================
-- HELPER PARA DESENHAR CARD COMPACTO COM ALÇA INTERATIVA DE DRAG & DROP
-- ============================================================================
local function BeginStyledCard(id, height, accent_col, category, idx, total_count)
    local is_dragging_this = (card_drag_state ~= nil and card_drag_state.category == category and card_drag_state.src_idx == idx)

    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowPadding(), 10.0, 7.0)
    local opened = reaper.ImGui_BeginChild(ctx, id, -1, height, CHILD_BORDER_FLAG, CARD_WIN_FLAGS)
    reaper.ImGui_PopStyleVar(ctx, 1)

    if opened then
        local dl = reaper.ImGui_GetWindowDrawList(ctx)
        local wx, wy = reaper.ImGui_GetWindowPos(ctx)
        local ww, wh = reaper.ImGui_GetWindowSize(ctx)
        local _, my = reaper.ImGui_GetMousePos(ctx)

        -- Atualiza destino durante arraste ativo
        if card_drag_state and card_drag_state.category == category then
            if my >= wy and my <= wy + wh then
                local mid_y = wy + (wh * 0.5)
                if my < mid_y then
                    card_drag_state.target_idx = idx
                else
                    card_drag_state.target_idx = idx + 1
                end
            elseif idx == 1 and my < wy then
                card_drag_state.target_idx = 1
            elseif idx == total_count and my > wy + wh then
                card_drag_state.target_idx = total_count + 1
            end
        end

        -- Destaque sutil no card que está sendo arrastado
        if is_dragging_this then
            reaper.ImGui_DrawList_AddRectFilled(dl, wx + 1, wy + 1, wx + ww - 1, wy + wh - 1, (THEME.accent_cyan & 0xFFFFFF00) | 0x16, 8.0)
            reaper.ImGui_DrawList_AddRect(dl, wx, wy, wx + ww, wy + wh, THEME.accent_cyan, 9.0, 0, 1.5)
        end

        -- Alça interativa real (InvisibleButton) para capturar clique sem arrastar a janela principal
        local hover_handle = false
        if total_count and total_count > 1 then
            local saved_cx, saved_cy = reaper.ImGui_GetCursorPos(ctx)
            reaper.ImGui_SetCursorScreenPos(ctx, wx + 2, wy + 2)
            reaper.ImGui_InvisibleButton(ctx, "##DragHandle_" .. category .. "_" .. idx, 14, wh - 4)
            hover_handle = reaper.ImGui_IsItemHovered(ctx)

            if reaper.ImGui_IsItemActive(ctx) and not card_drag_state then
                card_drag_state = {
                    category = category,
                    src_idx = idx,
                    target_idx = idx
                }
            end

            if hover_handle and not card_drag_state then
                if reaper.ImGui_SetMouseCursor and reaper.ImGui_MouseCursor_ResizeNS then
                    reaper.ImGui_SetMouseCursor(ctx, reaper.ImGui_MouseCursor_ResizeNS())
                end
                reaper.ImGui_SetTooltip(ctx, T("drag_reorder_tip"))
            end

            reaper.ImGui_SetCursorPos(ctx, saved_cx + 6, saved_cy)
        end

        -- Barrinha colorida na borda esquerda
        local bar_col = (hover_handle or is_dragging_this) and LerpRGBA(accent_col, 0xFFFFFFFF, 0.35) or accent_col
        reaper.ImGui_DrawList_AddRectFilled(dl, wx + 1, wy + 6, wx + 4, wy + wh - 6, bar_col, 2.0)

        -- Pontinhos verticais (⋮⋮) indicando alça de arraste quando houver 2+ itens
        if total_count and total_count > 1 then
            local dot_col = (hover_handle or is_dragging_this) and 0xF1F5F9FF or 0x64748BFF
            local cy = wy + math.floor(wh * 0.5)
            for row = -1, 1 do
                local dy = cy + (row * 4)
                reaper.ImGui_DrawList_AddCircleFilled(dl, wx + 8,  dy, 1.2, dot_col, 8)
                reaper.ImGui_DrawList_AddCircleFilled(dl, wx + 12, dy, 1.2, dot_col, 8)
            end
        end

        -- Linha guia ciano indicando onde o item vai encaixar
        if card_drag_state and card_drag_state.category == category then
            local fg_dl = reaper.ImGui_GetForegroundDrawList and reaper.ImGui_GetForegroundDrawList(ctx) or dl
            if card_drag_state.target_idx == idx and card_drag_state.src_idx ~= idx and card_drag_state.src_idx ~= idx - 1 then
                reaper.ImGui_DrawList_AddLine(fg_dl, wx + 4, wy - 2, wx + ww - 4, wy - 2, THEME.accent_cyan, 2.0)
                reaper.ImGui_DrawList_AddCircleFilled(fg_dl, wx + 4, wy - 2, 3.5, THEME.accent_cyan, 12)
            elseif idx == total_count and card_drag_state.target_idx == total_count + 1 and card_drag_state.src_idx ~= total_count then
                reaper.ImGui_DrawList_AddLine(fg_dl, wx + 4, wy + wh + 2, wx + ww - 4, wy + wh + 2, THEME.accent_cyan, 2.0)
                reaper.ImGui_DrawList_AddCircleFilled(fg_dl, wx + 4, wy + wh + 2, 3.5, THEME.accent_cyan, 12)
            end
        end
    end
    return opened
end

local function EndStyledCard()
    reaper.ImGui_EndChild(ctx)
end

local function FinalizeCardDragAndDrop()
    if not card_drag_state then return end

    if reaper.ImGui_SetMouseCursor and reaper.ImGui_MouseCursor_ResizeNS then
        reaper.ImGui_SetMouseCursor(ctx, reaper.ImGui_MouseCursor_ResizeNS())
    end

    if not reaper.ImGui_IsMouseDown(ctx, 0) then
        local st = card_drag_state
        card_drag_state = nil

        local list = nil
        if st.category == "folder" then
            list = folder_cards
        elseif st.category == "sidechain" then
            list = sidechain_cards
        elseif st.category == "parallel" then
            list = parallel_cards
        elseif st.category == "aux" then
            list = aux_cards
        end

        if list and st.src_idx >= 1 and st.src_idx <= #list then
            local dst = st.target_idx
            if dst > st.src_idx then
                dst = dst - 1
            end
            dst = math.max(1, math.min(#list, dst))

            if dst ~= st.src_idx then
                local moved_item = table.remove(list, st.src_idx)
                table.insert(list, dst, moved_item)
                SaveAllStateToExtState()
            end
        end
    end
end

-- ============================================================================
-- INTERFACE GRÁFICA: MODO REDUZIDO (COMPACTO)
-- ============================================================================
local function DrawCompactModeUI()
    local expand_label = T("expand_btn")
    local expand_w = reaper.ImGui_CalcTextSize(ctx, expand_label) + 18
    local win_w = reaper.ImGui_GetWindowWidth(ctx)

    local banner_h = 30
    local btn_h = 22
    local header_start_y = reaper.ImGui_GetCursorPosY(ctx)

    local avail_logo_w = win_w - expand_w - 24
    local has_banner = DrawHeaderBanner(banner_h, avail_logo_w)

    reaper.ImGui_SetCursorPos(ctx, win_w - expand_w - 10, header_start_y + math.floor((banner_h - btn_h) / 2))
    if DrawPillButton("##CompactExpandBtn", expand_label, expand_w, btn_h, false) then
        ToggleCompactMode()
    end
    if reaper.ImGui_IsItemHovered(ctx) then
        reaper.ImGui_SetTooltip(ctx, T("expand_tooltip"))
    end

    if has_banner then
        reaper.ImGui_SetCursorPosY(ctx, header_start_y + banner_h + 2)
    end

    reaper.ImGui_Separator(ctx)

    local has_active_status = (status_msg ~= "") and ((reaper.time_precise() - status_timestamp) < (STATUS_HOLD_SEC + STATUS_FADE_SEC))
    local avail_w, avail_h = reaper.ImGui_GetContentRegionAvail(ctx)

    local line_h = reaper.ImGui_GetTextLineHeightWithSpacing(ctx)
    local status_text_h = line_h
    if has_active_status then
        local raw_w = reaper.ImGui_CalcTextSize(ctx, status_msg)
        local est_lines = math.max(1, math.ceil(raw_w / math.max(50, avail_w - 14)) + 1)
        status_text_h = est_lines * line_h
    end

    local footer_reserve = status_text_h + 12
    local scroll_h = math.max(100, avail_h - footer_reserve)

    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_ItemSpacing(), 4.0, 3.0)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ChildBg(), THEME.win_bg)
    local compact_scroll_open = reaper.ImGui_BeginChild(ctx, "CompactRoutingScrollArea", -1, scroll_h, CHILD_NONE_FLAG)
    reaper.ImGui_PopStyleColor(ctx, 1)

    if compact_scroll_open then
        local inner_w = reaper.ImGui_GetContentRegionAvail(ctx)
        local btn_compact_h = 25

        if #folder_cards > 0 then
            DrawSectionHeader(0x60A5FAFF, T("sec_create_folder_compact"), true)
            for idx, card in ipairs(folder_cards) do
                reaper.ImGui_PushID(ctx, "CompactFolder_" .. idx)
                local btn_label = (card.name ~= "" and card.name) or ("Folder " .. idx)
                local btn_pal = GetCardButtonPalette(card, THEME.grad_folder)
                if DrawGradientButton("##CompactFolderBtn", btn_label, inner_w, btn_compact_h, btn_pal, "folder", 6.0) then
                    CreateFolderFromCard(idx)
                end
                reaper.ImGui_PopID(ctx)
            end
            reaper.ImGui_Separator(ctx)
        end

        if #sidechain_cards > 0 then
            DrawSectionHeader(0xFB923CFF, T("sec_sidechain_compact"), true)
            for idx, sc in ipairs(sidechain_cards) do
                reaper.ImGui_PushID(ctx, "CompactSC_" .. idx)
                local btn_label = (sc.name ~= "" and sc.name) or ("Sidechain " .. idx)
                if DrawGradientButton("##CompactSCBtn", btn_label, inner_w, btn_compact_h, THEME.grad_sc, "sidechain", 6.0) then
                    StartSidechainWizard(idx)
                end
                reaper.ImGui_PopID(ctx)
            end
            reaper.ImGui_Separator(ctx)
        end

        if #parallel_cards > 0 then
            DrawSectionHeader(0x2DD4BFFF, T("sec_parallel_compact"), true)
            for idx, pr in ipairs(parallel_cards) do
                reaper.ImGui_PushID(ctx, "CompactParallel_" .. idx)
                local btn_label = (pr.name ~= "" and pr.name) or ("Parallel " .. idx)
                local btn_pal = GetCardButtonPalette(pr, THEME.grad_parallel)
                if DrawGradientButton("##CompactParallelBtn", btn_label, inner_w, btn_compact_h, btn_pal, "parallel", 6.0) then
                    StartParallelFromCard(idx)
                end
                reaper.ImGui_PopID(ctx)
            end
            reaper.ImGui_Separator(ctx)
        end

        if #aux_cards > 0 then
            DrawSectionHeader(0xA78BFAFF, T("sec_aux_compact"), true)
            for idx, ax in ipairs(aux_cards) do
                reaper.ImGui_PushID(ctx, "CompactAux_" .. idx)
                local btn_label = (ax.name ~= "" and ax.name) or ("Aux " .. idx)
                local btn_pal = GetCardButtonPalette(ax, THEME.grad_aux)
                if DrawGradientButton("##CompactAuxBtn", btn_label, inner_w, btn_compact_h, btn_pal, "aux", 6.0) then
                    StartAuxWizard(idx)
                end
                reaper.ImGui_PopID(ctx)
            end

            if DrawGradientButton("##CompactAllAux", T("create_all_aux_compact_btn"), inner_w, btn_compact_h, THEME.grad_aux_all, nil, 6.0) then
                ExecuteCreateAllAuxChannelsDirect()
            end
            if reaper.ImGui_IsItemHovered(ctx) then
                reaper.ImGui_SetTooltip(ctx, T("create_all_aux_tip"))
            end
        end

        reaper.ImGui_EndChild(ctx)
    end
    reaper.ImGui_PopStyleVar(ctx, 1)

    reaper.ImGui_Separator(ctx)
    DrawStatusLine(true)
end

-- ============================================================================
-- INTERFACE GRÁFICA: MODO EXPANDIDO (COMPLETO E COMPACTO)
-- ============================================================================
local function DrawExpandedModeUI()
    local startup_label = T("startup_chk")
    local frame_h = reaper.ImGui_GetFrameHeight(ctx)
    local startup_w = TOGGLE_BOX_SIZE + 6 + reaper.ImGui_CalcTextSize(ctx, startup_label)

    local icon_btn_size = frame_h
    local icon_gap = 5
    local icons_group_w = (icon_btn_size * 2) + icon_gap

    local lang_label = T("lang_btn")
    local lang_w = 74
    local reduce_label = T("reduce_btn")
    local reduce_w = reaper.ImGui_CalcTextSize(ctx, reduce_label) + 22
    local win_w = reaper.ImGui_GetWindowWidth(ctx)

    local right_margin = 12
    local spacing = 10
    local total_right_w = icons_group_w + spacing + startup_w + spacing + reduce_w + 6 + lang_w
    local max_banner_w = win_w - total_right_w - 30

    local banner_h = 52
    local header_start_y = reaper.ImGui_GetCursorPosY(ctx)

    local has_banner = DrawHeaderBanner(banner_h, max_banner_w)
    if not has_banner then
        reaper.ImGui_AlignTextToFramePadding(ctx)
        PushFontSafe(font_bold, 15)
        reaper.ImGui_TextColored(ctx, THEME.accent_cyan, T("window_title"))
        reaper.ImGui_PopFont(ctx)
        reaper.ImGui_SameLine(ctx, 0, 8)
        reaper.ImGui_TextDisabled(ctx, "•  " .. T("subtitle"))
    end

    local controls_y = has_banner and (header_start_y + math.floor((banner_h - frame_h) / 2)) or header_start_y
    reaper.ImGui_SetCursorPos(ctx, win_w - total_right_w - right_margin, controls_y)

    if DrawHeaderIconButton("##HeaderVideoTutorialBtn", "video", icon_btn_size, T("video_tutorial_tip")) then
        local video_url = (current_lang == "EN") and URL_VIDEO_TUTORIAL_EN or URL_VIDEO_TUTORIAL_PT
        OpenExternalURL(video_url)
    end

    reaper.ImGui_SameLine(ctx, 0, icon_gap)
    if DrawHeaderIconButton("##HeaderManualBtn", "help", icon_btn_size, T("manual_tip")) then
        OpenExternalURL(URL_MANUAL_PDF)
    end

    reaper.ImGui_SameLine(ctx, 0, spacing)
    local changed_startup, new_startup_val = DrawToggleSwitch("##StartupToggle", run_on_startup_enabled, THEME.accent_cyan, startup_label)
    if changed_startup then
        run_on_startup_enabled = SetRunOnStartup(new_startup_val)
    end
    if reaper.ImGui_IsItemHovered(ctx) then
        reaper.ImGui_SetTooltip(ctx, T("startup_tooltip"))
    end

    reaper.ImGui_SameLine(ctx, 0, spacing)
    if DrawPillButton("##ExpReduceBtn", reduce_label, reduce_w, frame_h, false) then
        ToggleCompactMode()
    end
    if reaper.ImGui_IsItemHovered(ctx) then
        reaper.ImGui_SetTooltip(ctx, T("reduce_tooltip"))
    end

    reaper.ImGui_SameLine(ctx, 0, 6)
    if DrawPillButton("##ExpLangBtn", lang_label, lang_w, frame_h, false) then
        ToggleLanguage()
    end
    if reaper.ImGui_IsItemHovered(ctx) then
        reaper.ImGui_SetTooltip(ctx, T("lang_tooltip"))
    end

    if has_banner then
        reaper.ImGui_SetCursorPosY(ctx, header_start_y + banner_h + 4)
    end

    reaper.ImGui_Separator(ctx)

    local footer_reserve = 68
    local _, avail_h = reaper.ImGui_GetContentRegionAvail(ctx)
    local scroll_h = math.max(150, avail_h - footer_reserve)

    -- Constantes compactas dos controles internos dos cards
    local MAIN_BTN_W   = 132
    local MAIN_BTN_H   = 25
    local NAME_INPUT_W = 118
    local FX_BTN_W     = 78
    local FX_BTN_H     = 24
    local DEL_BTN_SIZE = 22
    local CARD_H_1ROW  = 40
    local CARD_H_2ROW  = 70

    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ChildBg(), THEME.win_bg)
    local main_scroll_open = reaper.ImGui_BeginChild(ctx, "MainRoutingScrollArea", -1, scroll_h, CHILD_NONE_FLAG)
    reaper.ImGui_PopStyleColor(ctx, 1)

    if main_scroll_open then
        -- --------------------------------------------------------------------
        -- SEÇÃO 1: CRIAR FOLDER (AGRUPAMENTO)
        -- --------------------------------------------------------------------
        DrawSectionHeader(0x60A5FAFF, T("sec_create_folder"), false)

        reaper.ImGui_SameLine(ctx, 0, 8)
        if DrawGradientButton("##AddFolderCard", "+", 24, 22, THEME.grad_green, nil) then
            table.insert(folder_cards, CreateDefaultFolderCard(#folder_cards + 1))
            SaveAllStateToExtState()
        end
        if reaper.ImGui_IsItemHovered(ctx) then
            reaper.ImGui_SetTooltip(ctx, T("add_card_tip"))
        end

        local remove_folder_idx = nil
        for idx, card in ipairs(folder_cards) do
            local btn_pal = GetCardButtonPalette(card, THEME.grad_folder)
            local card_open = BeginStyledCard("FolderBox_" .. idx, CARD_H_1ROW, btn_pal.accent, "folder", idx, #folder_cards)
            if card_open then
                reaper.ImGui_PushID(ctx, "FolderCard_" .. idx)
                reaper.ImGui_AlignTextToFramePadding(ctx)

                if DrawGradientButton("##CreateFolderBtn", T("create_folder_btn"), MAIN_BTN_W, MAIN_BTN_H, btn_pal, "folder") then
                    CreateFolderFromCard(idx)
                end

                reaper.ImGui_SameLine(ctx, 0, 10)
                reaper.ImGui_TextColored(ctx, THEME.text_muted, T("folder_name_lbl"))
                reaper.ImGui_SameLine(ctx, 0, 5)

                reaper.ImGui_SetNextItemWidth(ctx, NAME_INPUT_W)
                local changed_name
                changed_name, card.name = reaper.ImGui_InputText(ctx, "##FolderName", card.name)
                if changed_name then SaveAllStateToExtState() end

                reaper.ImGui_SameLine(ctx, 0, 10)

                local changed_use_col
                changed_use_col, card.use_color = DrawToggleSwitch("##UseFolderColor", card.use_color, 0x3B82F6FF, nil)
                if changed_use_col then SaveAllStateToExtState() end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("use_color_tooltip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 4)
                local color_flags = reaper.ImGui_ColorEditFlags_NoInputs() | reaper.ImGui_ColorEditFlags_NoLabel()
                local changed_col
                changed_col, card.color_rgba = reaper.ImGui_ColorEdit4(ctx, "##FolderColorPicker", card.color_rgba, color_flags)
                if changed_col then SaveAllStateToExtState() end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("color_tooltip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 12)

                local changed_use_fx
                changed_use_fx, card.use_fx = DrawToggleSwitch("##UseFolderFX", card.use_fx, 0x22C55EFF, nil)
                if changed_use_fx then SaveAllStateToExtState() end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("use_fx_tooltip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 5)
                local has_fx = (#card.fx_list > 0)
                local fx_label = has_fx and (T("fx_btn") .. " (" .. #card.fx_list .. ")") or T("fx_btn")
                if DrawPillButton("##FolderFXBtn", fx_label, FX_BTN_W, FX_BTN_H, has_fx and card.use_fx) then
                    active_fx_target = { target_type = "folder", index = idx }
                    show_fx_popup = true
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("fx_btn_tooltip"))
                end

                local box_w = reaper.ImGui_GetWindowWidth(ctx)
                reaper.ImGui_SameLine(ctx)
                reaper.ImGui_SetCursorPosX(ctx, box_w - 32)
                if DrawGradientButton("##DelFolderCard", "X", DEL_BTN_SIZE, DEL_BTN_SIZE, THEME.grad_danger, nil) then
                    remove_folder_idx = idx
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("rem_card_tip"))
                end

                reaper.ImGui_PopID(ctx)
                EndStyledCard()
            end
        end

        if remove_folder_idx then
            table.remove(folder_cards, remove_folder_idx)
            if active_fx_target and active_fx_target.target_type == "folder" then
                if active_fx_target.index == remove_folder_idx then
                    active_fx_target = nil
                elseif active_fx_target.index > remove_folder_idx then
                    active_fx_target.index = active_fx_target.index - 1
                end
            end
            SaveAllStateToExtState()
        end

        reaper.ImGui_Spacing(ctx)
        reaper.ImGui_Separator(ctx)

        -- --------------------------------------------------------------------
        -- SEÇÃO 2: SIDECHAIN (ÁUDIO + MIDI)
        -- --------------------------------------------------------------------
        DrawSectionHeader(0xFB923CFF, T("sec_sidechain"), false)

        reaper.ImGui_SameLine(ctx, 0, 8)
        if DrawGradientButton("##AddSidechainCard", "+", 24, 22, THEME.grad_green, nil) then
            table.insert(sidechain_cards, CreateDefaultSidechainCard(#sidechain_cards + 1))
            SaveAllStateToExtState()
        end
        if reaper.ImGui_IsItemHovered(ctx) then
            reaper.ImGui_SetTooltip(ctx, T("add_sc_tip"))
        end

        local remove_sc_idx = nil
        for idx, sc in ipairs(sidechain_cards) do
            sc.midi_src_idx = math.max(1, math.min(#SC_MIDI_OPTIONS, tonumber(sc.midi_src_idx) or 1))
            sc.midi_dst_idx = math.max(1, math.min(#SC_MIDI_OPTIONS, tonumber(sc.midi_dst_idx) or 1))

            reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_ItemSpacing(), 6.0, 4.0)
            local card_open = BeginStyledCard("SidechainBox_" .. idx, CARD_H_2ROW, 0xEA580CFF, "sidechain", idx, #sidechain_cards)
            if card_open then
                reaper.ImGui_PushID(ctx, "SidechainCard_" .. idx)
                reaper.ImGui_AlignTextToFramePadding(ctx)

                if DrawGradientButton("##CreateSCBtn", T("create_sc_btn"), MAIN_BTN_W, MAIN_BTN_H, THEME.grad_sc, "sidechain") then
                    StartSidechainWizard(idx)
                end

                reaper.ImGui_SameLine(ctx, 0, 10)
                local row2_align_x = reaper.ImGui_GetCursorPosX(ctx)
                reaper.ImGui_TextColored(ctx, THEME.text_muted, T("folder_name_lbl"))
                reaper.ImGui_SameLine(ctx, 0, 5)

                reaper.ImGui_SetNextItemWidth(ctx, NAME_INPUT_W)
                local changed_sc_name
                changed_sc_name, sc.name = reaper.ImGui_InputText(ctx, "##SCName", sc.name)
                if changed_sc_name then SaveAllStateToExtState() end

                reaper.ImGui_SameLine(ctx, 0, 10)
                reaper.ImGui_TextColored(ctx, THEME.text_muted, T("sc_send_lbl"))
                reaper.ImGui_SameLine(ctx, 0, 5)
                reaper.ImGui_SetNextItemWidth(ctx, 84)
                local cur_src = SC_SRC_OPTIONS[sc.src_idx] or SC_SRC_OPTIONS[1]
                if reaper.ImGui_BeginCombo(ctx, "##SCSrcCombo", cur_src.label) then
                    for opt_i, opt in ipairs(SC_SRC_OPTIONS) do
                        local is_sel = (sc.src_idx == opt_i)
                        if reaper.ImGui_Selectable(ctx, opt.label, is_sel) then
                            sc.src_idx = opt_i
                            SaveAllStateToExtState()
                        end
                    end
                    reaper.ImGui_EndCombo(ctx)
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("sc_send_tip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 10)
                reaper.ImGui_TextColored(ctx, THEME.text_muted, T("sc_recv_lbl"))
                reaper.ImGui_SameLine(ctx, 0, 5)
                reaper.ImGui_SetNextItemWidth(ctx, 84)
                local cur_dst = SC_DST_OPTIONS[sc.dst_idx] or SC_DST_OPTIONS[1]
                if reaper.ImGui_BeginCombo(ctx, "##SCDstCombo", cur_dst.label) then
                    for opt_i, opt in ipairs(SC_DST_OPTIONS) do
                        local is_sel = (sc.dst_idx == opt_i)
                        if reaper.ImGui_Selectable(ctx, opt.label, is_sel) then
                            sc.dst_idx = opt_i
                            SaveAllStateToExtState()
                        end
                    end
                    reaper.ImGui_EndCombo(ctx)
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("sc_recv_tip"))
                end

                local box_w = reaper.ImGui_GetWindowWidth(ctx)
                reaper.ImGui_SameLine(ctx)
                reaper.ImGui_SetCursorPosX(ctx, box_w - 32)
                if DrawGradientButton("##DelSCCard", "X", DEL_BTN_SIZE, DEL_BTN_SIZE, THEME.grad_danger, nil) then
                    remove_sc_idx = idx
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("rem_card_tip"))
                end

                -- Segunda linha alinhada exatamente com o início de "Nome:"
                reaper.ImGui_SetCursorPosX(ctx, row2_align_x)
                reaper.ImGui_AlignTextToFramePadding(ctx)
                reaper.ImGui_TextColored(ctx, THEME.text_muted, T("sc_midi_send_lbl"))
                reaper.ImGui_SameLine(ctx, 0, 5)
                reaper.ImGui_SetNextItemWidth(ctx, 74)
                local cur_msrc = SC_MIDI_OPTIONS[sc.midi_src_idx] or SC_MIDI_OPTIONS[1]
                if reaper.ImGui_BeginCombo(ctx, "##SCMidiSrcCombo", cur_msrc.label) then
                    for opt_i, opt in ipairs(SC_MIDI_OPTIONS) do
                        local is_sel = (sc.midi_src_idx == opt_i)
                        if reaper.ImGui_Selectable(ctx, opt.label, is_sel) then
                            sc.midi_src_idx = opt_i
                            SaveAllStateToExtState()
                        end
                    end
                    reaper.ImGui_EndCombo(ctx)
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("sc_midi_send_tip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 10)
                reaper.ImGui_TextColored(ctx, THEME.text_muted, T("sc_midi_recv_lbl"))
                reaper.ImGui_SameLine(ctx, 0, 5)
                reaper.ImGui_SetNextItemWidth(ctx, 74)
                local cur_mdst = SC_MIDI_OPTIONS[sc.midi_dst_idx] or SC_MIDI_OPTIONS[1]
                if reaper.ImGui_BeginCombo(ctx, "##SCMidiDstCombo", cur_mdst.label) then
                    for opt_i, opt in ipairs(SC_MIDI_OPTIONS) do
                        local is_sel = (sc.midi_dst_idx == opt_i)
                        if reaper.ImGui_Selectable(ctx, opt.label, is_sel) then
                            sc.midi_dst_idx = opt_i
                            SaveAllStateToExtState()
                        end
                    end
                    reaper.ImGui_EndCombo(ctx)
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("sc_midi_recv_tip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 12)
                local changed_sc_use_fx
                changed_sc_use_fx, sc.use_fx = DrawToggleSwitch("##UseSCFX", sc.use_fx, 0x22C55EFF, nil)
                if changed_sc_use_fx then SaveAllStateToExtState() end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("use_fx_tooltip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 5)
                local sc_has_fx = (#sc.fx_list > 0)
                local sc_fx_label = sc_has_fx and (T("fx_btn") .. " (" .. #sc.fx_list .. ")") or T("fx_btn")
                if DrawPillButton("##SCFXBtn", sc_fx_label, FX_BTN_W, FX_BTN_H, sc_has_fx and sc.use_fx) then
                    active_fx_target = { target_type = "sidechain", index = idx }
                    show_fx_popup = true
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("sc_fx_tip"))
                end

                reaper.ImGui_PopID(ctx)
                EndStyledCard()
            end
            reaper.ImGui_PopStyleVar(ctx, 1)
        end

        if remove_sc_idx then
            table.remove(sidechain_cards, remove_sc_idx)
            if active_fx_target and active_fx_target.target_type == "sidechain" then
                if active_fx_target.index == remove_sc_idx then
                    active_fx_target = nil
                elseif active_fx_target.index > remove_sc_idx then
                    active_fx_target.index = active_fx_target.index - 1
                end
            end
            SaveAllStateToExtState()
        end

        reaper.ImGui_Spacing(ctx)
        reaper.ImGui_Separator(ctx)

        -- --------------------------------------------------------------------
        -- SEÇÃO 3: PROCESSAMENTO PARALELO (PARALLEL PROCESSING)
        -- --------------------------------------------------------------------
        DrawSectionHeader(0x2DD4BFFF, T("sec_parallel"), false)

        reaper.ImGui_SameLine(ctx, 0, 8)
        if DrawGradientButton("##AddParallelCard", "+", 24, 22, THEME.grad_green, nil) then
            table.insert(parallel_cards, CreateDefaultParallelCard(#parallel_cards + 1))
            SaveAllStateToExtState()
        end
        if reaper.ImGui_IsItemHovered(ctx) then
            reaper.ImGui_SetTooltip(ctx, T("add_parallel_tip"))
        end

        local remove_parallel_idx = nil
        for idx, pr in ipairs(parallel_cards) do
            local btn_pal = GetCardButtonPalette(pr, THEME.grad_parallel)
            local card_open = BeginStyledCard("ParallelBox_" .. idx, CARD_H_1ROW, btn_pal.accent, "parallel", idx, #parallel_cards)
            if card_open then
                reaper.ImGui_PushID(ctx, "ParallelCard_" .. idx)
                reaper.ImGui_AlignTextToFramePadding(ctx)

                if DrawGradientButton("##CreateParallelBtn", T("create_parallel_btn"), MAIN_BTN_W, MAIN_BTN_H, btn_pal, "parallel") then
                    StartParallelFromCard(idx)
                end

                reaper.ImGui_SameLine(ctx, 0, 10)
                reaper.ImGui_TextColored(ctx, THEME.text_muted, T("folder_name_lbl"))
                reaper.ImGui_SameLine(ctx, 0, 5)

                reaper.ImGui_SetNextItemWidth(ctx, NAME_INPUT_W)
                local changed_pr_name
                changed_pr_name, pr.name = reaper.ImGui_InputText(ctx, "##ParallelName", pr.name)
                if changed_pr_name then SaveAllStateToExtState() end

                reaper.ImGui_SameLine(ctx, 0, 10)

                local changed_pr_use_col
                changed_pr_use_col, pr.use_color = DrawToggleSwitch("##UseParallelColor", pr.use_color, 0x0D9488FF, nil)
                if changed_pr_use_col then SaveAllStateToExtState() end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("use_color_tooltip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 4)
                local color_flags = reaper.ImGui_ColorEditFlags_NoInputs() | reaper.ImGui_ColorEditFlags_NoLabel()
                local changed_pr_col
                changed_pr_col, pr.color_rgba = reaper.ImGui_ColorEdit4(ctx, "##ParallelColorPicker", pr.color_rgba, color_flags)
                if changed_pr_col then SaveAllStateToExtState() end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("color_tooltip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 12)

                local changed_pr_use_fx
                changed_pr_use_fx, pr.use_fx = DrawToggleSwitch("##UseParallelFX", pr.use_fx, 0x22C55EFF, nil)
                if changed_pr_use_fx then SaveAllStateToExtState() end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("use_fx_tooltip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 5)
                local pr_has_fx = (#pr.fx_list > 0)
                local pr_fx_label = pr_has_fx and (T("fx_btn") .. " (" .. #pr.fx_list .. ")") or T("fx_btn")
                if DrawPillButton("##ParallelFXBtn", pr_fx_label, FX_BTN_W, FX_BTN_H, pr_has_fx and pr.use_fx) then
                    active_fx_target = { target_type = "parallel", index = idx }
                    show_fx_popup = true
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("parallel_fx_tip"))
                end

                local box_w = reaper.ImGui_GetWindowWidth(ctx)
                reaper.ImGui_SameLine(ctx)
                reaper.ImGui_SetCursorPosX(ctx, box_w - 32)
                if DrawGradientButton("##DelParallelCard", "X", DEL_BTN_SIZE, DEL_BTN_SIZE, THEME.grad_danger, nil) then
                    remove_parallel_idx = idx
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("rem_card_tip"))
                end

                reaper.ImGui_PopID(ctx)
                EndStyledCard()
            end
        end

        if remove_parallel_idx then
            table.remove(parallel_cards, remove_parallel_idx)
            if active_fx_target and active_fx_target.target_type == "parallel" then
                if active_fx_target.index == remove_parallel_idx then
                    active_fx_target = nil
                elseif active_fx_target.index > remove_parallel_idx then
                    active_fx_target.index = active_fx_target.index - 1
                end
            end
            SaveAllStateToExtState()
        end

        reaper.ImGui_Spacing(ctx)
        reaper.ImGui_Separator(ctx)

        -- --------------------------------------------------------------------
        -- SEÇÃO 4: CANAIS AUXILIARES (AUX CHANNELS)
        -- --------------------------------------------------------------------
        DrawSectionHeader(0xA78BFAFF, T("sec_aux"), false)

        reaper.ImGui_SameLine(ctx, 0, 8)
        if DrawGradientButton("##AddAuxCard", "+", 24, 22, THEME.grad_green, nil) then
            table.insert(aux_cards, CreateDefaultAuxCard(#aux_cards + 1))
            SaveAllStateToExtState()
        end
        if reaper.ImGui_IsItemHovered(ctx) then
            reaper.ImGui_SetTooltip(ctx, T("add_aux_tip"))
        end

        if #aux_cards > 0 then
            reaper.ImGui_SameLine(ctx, 0, 10)
            local all_aux_label = T("create_all_aux_btn")
            local all_aux_w = reaper.ImGui_CalcTextSize(ctx, all_aux_label) + 20
            if DrawGradientButton("##CreateAllAuxBtn", all_aux_label, all_aux_w, 22, THEME.grad_aux_all, nil) then
                ExecuteCreateAllAuxChannelsDirect()
            end
            if reaper.ImGui_IsItemHovered(ctx) then
                reaper.ImGui_SetTooltip(ctx, T("create_all_aux_tip"))
            end
        end

        local remove_aux_idx = nil
        for idx, ax in ipairs(aux_cards) do
            local btn_pal = GetCardButtonPalette(ax, THEME.grad_aux)
            local card_open = BeginStyledCard("AuxBox_" .. idx, CARD_H_1ROW, btn_pal.accent, "aux", idx, #aux_cards)
            if card_open then
                reaper.ImGui_PushID(ctx, "AuxCard_" .. idx)
                reaper.ImGui_AlignTextToFramePadding(ctx)

                if DrawGradientButton("##CreateAuxBtn", T("create_aux_btn"), MAIN_BTN_W, MAIN_BTN_H, btn_pal, "aux") then
                    StartAuxWizard(idx)
                end

                reaper.ImGui_SameLine(ctx, 0, 10)
                reaper.ImGui_TextColored(ctx, THEME.text_muted, T("folder_name_lbl"))
                reaper.ImGui_SameLine(ctx, 0, 5)

                reaper.ImGui_SetNextItemWidth(ctx, NAME_INPUT_W)
                local changed_ax_name
                changed_ax_name, ax.name = reaper.ImGui_InputText(ctx, "##AuxName", ax.name)
                if changed_ax_name then SaveAllStateToExtState() end

                reaper.ImGui_SameLine(ctx, 0, 10)
                local changed_ax_use_col
                changed_ax_use_col, ax.use_color = DrawToggleSwitch("##UseAuxColor", ax.use_color, 0x7C3AEDFF, nil)
                if changed_ax_use_col then SaveAllStateToExtState() end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("use_color_tooltip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 4)
                local color_flags = reaper.ImGui_ColorEditFlags_NoInputs() | reaper.ImGui_ColorEditFlags_NoLabel()
                local changed_ax_col
                changed_ax_col, ax.color_rgba = reaper.ImGui_ColorEdit4(ctx, "##AuxColorPicker", ax.color_rgba, color_flags)
                if changed_ax_col then SaveAllStateToExtState() end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("color_tooltip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 12)
                local changed_ax_use_fx
                changed_ax_use_fx, ax.use_fx = DrawToggleSwitch("##UseAuxFX", ax.use_fx, 0x22C55EFF, nil)
                if changed_ax_use_fx then SaveAllStateToExtState() end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("use_fx_tooltip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 5)
                local ax_has_fx = (#ax.fx_list > 0)
                local ax_fx_label = ax_has_fx and (T("fx_btn") .. " (" .. #ax.fx_list .. ")") or T("fx_btn")
                if DrawPillButton("##AuxFXBtn", ax_fx_label, FX_BTN_W, FX_BTN_H, ax_has_fx and ax.use_fx) then
                    active_fx_target = { target_type = "aux", index = idx }
                    show_fx_popup = true
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("aux_fx_tip"))
                end

                reaper.ImGui_SameLine(ctx, 0, 10)
                local changed_skip
                changed_skip, ax.skip_sends = DrawToggleSwitch("##SkipAuxSends", ax.skip_sends, 0xA78BFAFF, T("aux_skip_sends_lbl"))
                if changed_skip then SaveAllStateToExtState() end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("aux_skip_sends_tip"))
                end

                local box_w = reaper.ImGui_GetWindowWidth(ctx)
                reaper.ImGui_SameLine(ctx)
                reaper.ImGui_SetCursorPosX(ctx, box_w - 32)
                if DrawGradientButton("##DelAuxCard", "X", DEL_BTN_SIZE, DEL_BTN_SIZE, THEME.grad_danger, nil) then
                    remove_aux_idx = idx
                end
                if reaper.ImGui_IsItemHovered(ctx) then
                    reaper.ImGui_SetTooltip(ctx, T("rem_card_tip"))
                end

                reaper.ImGui_PopID(ctx)
                EndStyledCard()
            end
        end

        if remove_aux_idx then
            table.remove(aux_cards, remove_aux_idx)
            if active_fx_target and active_fx_target.target_type == "aux" then
                if active_fx_target.index == remove_aux_idx then
                    active_fx_target = nil
                elseif active_fx_target.index > remove_aux_idx then
                    active_fx_target.index = active_fx_target.index - 1
                end
            end
            SaveAllStateToExtState()
        end
        reaper.ImGui_EndChild(ctx)
    end

    FinalizeCardDragAndDrop()

    -- ========================================================================
    -- RODAPÉ FIXO: SALVAR / CARREGAR PRESET + RESTAURAR FÁBRICA + STATUS
    -- ========================================================================
    reaper.ImGui_Separator(ctx)
    reaper.ImGui_Spacing(ctx)

    if DrawPillButton("##SavePresetPill", T("save_preset_btn"), 130, 26, false) then
        ExportPresetToFile()
    end
    if reaper.ImGui_IsItemHovered(ctx) then
        reaper.ImGui_SetTooltip(ctx, T("save_preset_tip"))
    end

    reaper.ImGui_SameLine(ctx, 0, 8)
    if DrawPillButton("##LoadPresetPill", T("load_preset_btn"), 130, 26, false) then
        ImportPresetFromFile()
    end
    if reaper.ImGui_IsItemHovered(ctx) then
        reaper.ImGui_SetTooltip(ctx, T("load_preset_tip"))
    end

    reaper.ImGui_SameLine(ctx, 0, 8)
    if DrawGradientButton("##FactoryResetBtn", T("factory_reset_btn"), 148, 26, THEME.grad_danger, nil) then
        show_factory_reset_popup = true
    end
    if reaper.ImGui_IsItemHovered(ctx) then
        reaper.ImGui_SetTooltip(ctx, T("factory_reset_tip"))
    end

    DrawStatusLine(false)
end

-- ============================================================================
-- SALVAMENTO DE ENCERRAMENTO (FECHAR JANELA OU FECHAR REAPER DIRETAMENTE)
-- ============================================================================
local function PersistOnExit()
    if editing_fx_state then
        FinishEditingPluginUI()
    end
    SaveAllStateToExtState()
    if cur_win_x and cur_win_y then
        if is_compact_mode then
            compact_rect.x, compact_rect.y = cur_win_x, cur_win_y
            compact_rect.w, compact_rect.h = cur_win_w or compact_rect.w, cur_win_h or compact_rect.h
            SaveRectToExtState("cmp_rect_v2", compact_rect)
        else
            expanded_rect.x, expanded_rect.y = cur_win_x, cur_win_y
            expanded_rect.w, expanded_rect.h = cur_win_w or expanded_rect.w, cur_win_h or expanded_rect.h
            SaveRectToExtState("exp_rect_v2", expanded_rect)
        end
    end
end

-- ============================================================================
-- LOOP PRINCIPAL DA JANELA
-- ============================================================================
local function Loop()
    if pending_deferred_action then
        local fn = pending_deferred_action
        pending_deferred_action = nil
        fn()
    end

    MonitorPluginEditingWindow()

    PushFontSafe(font_regular, 14)
    PushMidnightBlueTheme()

    if is_compact_mode then
        reaper.ImGui_SetNextWindowSizeConstraints(ctx, COMPACT_MIN_WIDTH, COMPACT_MIN_HEIGHT, 550, 9999)
    else
        reaper.ImGui_SetNextWindowSizeConstraints(ctx, MIN_WIDTH, MIN_HEIGHT, 9999, 9999)
    end

    if pending_restore_rect then
        local r = pending_restore_rect
        reaper.ImGui_SetNextWindowSize(ctx, r.w, r.h, reaper.ImGui_Cond_Always())
        if r.x and r.y then
            reaper.ImGui_SetNextWindowPos(ctx, r.x, r.y, reaper.ImGui_Cond_Always())
        end
        pending_restore_rect = nil
    end

    local window_flags = reaper.ImGui_WindowFlags_NoCollapse()
                       | reaper.ImGui_WindowFlags_NoScrollbar()
                       | reaper.ImGui_WindowFlags_NoScrollWithMouse()

    local visible, open = reaper.ImGui_Begin(ctx, T("window_title") .. "###MainWin", true, window_flags)

    if visible then
        cur_win_x, cur_win_y = reaper.ImGui_GetWindowPos(ctx)
        cur_win_w, cur_win_h = reaper.ImGui_GetWindowSize(ctx)

        if is_compact_mode then
            DrawCompactModeUI()
        else
            DrawExpandedModeUI()
        end

        DrawFXConfigModal()
        DrawSidechainWizardModal()
        DrawParallelFolderNameModal()
        DrawAuxWizardModal()
        DrawFactoryResetModal()

        reaper.ImGui_End(ctx)
    end

    PopMidnightBlueTheme()
    reaper.ImGui_PopFont(ctx)

    if open then
        reaper.defer(Loop)
    else
        PersistOnExit()
    end
end

reaper.atexit(PersistOnExit)
reaper.defer(Loop)
