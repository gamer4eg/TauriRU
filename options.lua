-- TauriRU: окно настроек. Блоки перевода включаются и выключаются галочками.
-- Открыть: /tauriru options (или /tauriru opt). Настройки хранятся в TauriRU_DB.options.
local ADDON, ns = ...

local frame

local function Build()
  local f = CreateFrame("Frame", "TauriRU_OptionsFrame", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(560, 600)
  f:SetPoint("CENTER")
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetFrameStrata("DIALOG")
  if f.TitleText then
    f.TitleText:SetText("TauriRU — настройки")
  end

  if type(UISpecialFrames) == "table" then
    local found = false
    for i = 1, #UISpecialFrames do
      if UISpecialFrames[i] == "TauriRU_OptionsFrame" then found = true end
    end
    if not found then table.insert(UISpecialFrames, "TauriRU_OptionsFrame") end
  end

  local intro = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  intro:SetPoint("TOPLEFT", 18, -34)
  intro:SetPoint("RIGHT", f, "RIGHT", -18, 0)
  intro:SetJustifyH("LEFT")
  intro:SetText("Снимите галочку, чтобы выключить блок перевода. Изменения действуют сразу; уже открытые окна обновятся после повторного открытия или /reload.")

  -- Ровные строки: слева галочка с названием, под ним подсказка.
  -- Столбец один, шаг по вертикали постоянный, поэтому нет «лесенки».
  local checkboxes = {}
  local startY = -78
  local rowStep = 46
  for i = 1, #ns.MODULES do
    local m = ns.MODULES[i]
    local y = startY - (i - 1) * rowStep
    local cb = CreateFrame("CheckButton", "TauriRU_Option_" .. m.key, f, "InterfaceOptionsCheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", f, "TOPLEFT", 18, y)
    local name = cb:GetName()
    local label = name and _G[name .. "Text"]
    if label then
      label:SetText(m.label)
      if GameFontHighlight then label:SetFontObject(GameFontHighlight) end
    end
    cb.key = m.key
    cb:SetScript("OnClick", function(self)
      ns.SetMod(self.key, self:GetChecked() and true or false)
      if self.tauriruHint then
        self.tauriruHint:SetAlpha(ns.ModOn(self.key) and 0.8 or 0.35)
      end
    end)

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPLEFT", f, "TOPLEFT", 46, y - 27)
    hint:SetPoint("RIGHT", f, "RIGHT", -18, 0)
    hint:SetJustifyH("LEFT")
    hint:SetText(m.hint or "")
    cb.tauriruHint = hint
    checkboxes[#checkboxes + 1] = cb
  end
  f.checkboxes = checkboxes

  local function Refresh()
    for i = 1, #checkboxes do
      local cb = checkboxes[i]
      local on = ns.ModOn(cb.key)
      cb:SetChecked(on)
      if cb.tauriruHint then cb.tauriruHint:SetAlpha(on and 0.8 or 0.35) end
    end
  end
  f.Refresh = Refresh

  local allOn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  allOn:SetSize(126, 24)
  allOn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 18, 14)
  allOn:SetText("Включить всё")
  allOn:SetScript("OnClick", function()
    for i = 1, #ns.MODULES do ns.SetMod(ns.MODULES[i].key, true) end
    Refresh()
  end)

  local allOff = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  allOff:SetSize(126, 24)
  allOff:SetPoint("LEFT", allOn, "RIGHT", 8, 0)
  allOff:SetText("Выключить всё")
  allOff:SetScript("OnClick", function()
    for i = 1, #ns.MODULES do ns.SetMod(ns.MODULES[i].key, false) end
    Refresh()
  end)

  local close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  close:SetSize(100, 24)
  close:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -18, 14)
  close:SetText("Закрыть")
  close:SetScript("OnClick", function() f:Hide() end)

  f:SetScript("OnShow", Refresh)
  f:Hide()
  return f
end

function ns.ShowOptions()
  if not frame then frame = Build() end
  frame:Refresh()
  frame:Show()
end
