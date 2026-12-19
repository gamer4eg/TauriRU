-- TauriRU: кнопка у миникарты с флагом РФ. Открывает окно настроек.
-- Обычная кнопка-ребёнок Minimap, поэтому её подхватывает сборщик кнопок DragonUI
-- (и другие аддоны, которые собирают кнопки миникарты).
local ADDON, ns = ...

local ICON_TEXTURE = "Interface\\AddOns\\TauriRU\\Textures\\flag-ru.tga"
local BUTTON_NAME = "TauriRU_MinimapButton"
local DEFAULT_ANGLE = 225

local function GetDb()
  if type(_G.TauriRU_DB) ~= "table" then _G.TauriRU_DB = {} end
  return _G.TauriRU_DB
end

local function UpdatePosition(btn)
  local db = GetDb()
  local angle = math.rad(tonumber(db.minimapPos) or DEFAULT_ANGLE)
  local x, y = math.cos(angle), math.sin(angle)
  local shape = type(_G.GetMinimapShape) == "function" and _G.GetMinimapShape() or "ROUND"
  if shape == "SQUARE" then
    x = math.max(-80, math.min(x * 103.13708498985, 80))
    y = math.max(-80, math.min(y * 103.13708498985, 80))
  else
    x, y = x * 80, y * 80
  end
  btn:ClearAllPoints()
  btn:SetPoint("CENTER", _G.Minimap, "CENTER", x, y)
end

local function OnDragUpdate(self)
  local minimap = _G.Minimap
  if not minimap or type(_G.GetCursorPosition) ~= "function" then return end
  local mx, my = minimap:GetCenter()
  if not mx then return end
  local px, py = _G.GetCursorPosition()
  local scale = minimap:GetEffectiveScale()
  if scale and scale ~= 0 then px, py = px / scale, py / scale end
  if px == mx and py == my then return end
  local angle = math.deg(math.atan2(py - my, px - mx)) % 360
  GetDb().minimapPos = angle
  UpdatePosition(self)
end

local function CreateButton()
  if _G[BUTTON_NAME] or not _G.Minimap then return _G[BUTTON_NAME] end

  local btn = CreateFrame("Button", BUTTON_NAME, _G.Minimap)
  btn:SetFrameStrata("MEDIUM")
  btn:SetFrameLevel(8)
  btn:SetSize(31, 31)
  btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  btn:RegisterForDrag("LeftButton")
  btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local overlay = btn:CreateTexture(nil, "OVERLAY")
  overlay:SetSize(53, 53)
  overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  overlay:SetPoint("TOPLEFT")

  local background = btn:CreateTexture(nil, "BACKGROUND")
  background:SetSize(20, 20)
  background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  background:SetPoint("TOPLEFT", 7, -5)

  local icon = btn:CreateTexture(nil, "ARTWORK")
  icon:SetSize(18, 18)
  icon:SetTexture(ICON_TEXTURE)
  icon:SetPoint("TOPLEFT", 7, -6)
  icon:SetTexCoord(0, 1, 0, 1)
  btn.icon = icon

  btn:SetScript("OnClick", function(_, button)
    if button == "LeftButton" or button == "RightButton" then
      if ns.ShowOptions then ns.ShowOptions() end
    end
  end)
  btn:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_NONE")
    GameTooltip:SetPoint("TOPLEFT", self, "TOPRIGHT", 2, 0)
    GameTooltip:ClearLines()
    GameTooltip:AddLine("TauriRU")
    GameTooltip:AddLine("ЛКМ — открыть настройки", 1, 1, 1)
    GameTooltip:AddLine("Перетащить — переместить кнопку", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  btn:SetScript("OnLeave", function()
    if GameTooltip then GameTooltip:Hide() end
  end)
  btn:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", OnDragUpdate)
    if self.LockHighlight then self:LockHighlight() end
    if GameTooltip then GameTooltip:Hide() end
  end)
  btn:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
    if self.UnlockHighlight then self:UnlockHighlight() end
  end)

  UpdatePosition(btn)
  btn:Show()
  return btn
end

ns.InitMinimapButton = CreateButton

if not CreateButton() then
  local f = CreateFrame("Frame")
  f:RegisterEvent("PLAYER_LOGIN")
  f:SetScript("OnEvent", function()
    if CreateButton() then
      if f.UnregisterEvent then f:UnregisterEvent("PLAYER_LOGIN") end
    end
  end)
end
