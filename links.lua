-- TauriRU: перевод ссылок в чате (предметы, ключи, задания, журнал, заклинания,
-- рецепты, таланты, достижения). Раньше это делал отдельный аддон RuLinks,
-- теперь его код живёт внутри TauriRU.
local ADDON, ns = ...

local scanTooltip = CreateFrame("GameTooltip", "TauriRUScanTooltip", nil, "GameTooltipTemplate")
scanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")

local questCache = {}
local requestedItems = {}
local updateScheduled = false

local function IsValidName(name)
  if type(name) ~= "string" or name == "" then
    return false
  end
  local badText = _G.RETRIEVING_DATA or "Получение сведений о предмете"
  if name == badText or name:find("Получение сведений", 1, true) then
    return false
  end
  return true
end

local function TranslateInner(inner)
  if type(ns.Translate) == "function" and inner then
    return ns.Translate(inner)
  end
  return nil
end

local function GetQuestNameByID(questId)
  questId = tonumber(questId)
  if not questId then return nil end
  if questCache[questId] then
    return questCache[questId]
  end

  scanTooltip:ClearLines()
  scanTooltip:SetHyperlink("quest:" .. questId)

  local titleLine = _G["TauriRUScanTooltipTextLeft1"]
  if titleLine then
    local name = titleLine:GetText()
    if IsValidName(name) then
      questCache[questId] = name
      return name
    end
  end
  return nil
end

local function GetItemNameSafe(itemString)
  local name = GetItemInfo(itemString)
  if IsValidName(name) then
    return name
  end

  local itemId = tonumber(itemString:match("item:(%d+)"))
  if itemId then
    local baseName = GetItemInfo(itemId)
    if IsValidName(baseName) then
      return baseName
    end

    if not requestedItems[itemId] then
      requestedItems[itemId] = true
      scanTooltip:ClearLines()
      scanTooltip:SetHyperlink("item:" .. itemId)
    end
  end

  local titleLine = _G["TauriRUScanTooltipTextLeft1"]
  if titleLine then
    local tipName = titleLine:GetText()
    if IsValidName(tipName) then
      return tipName
    end
  end

  return nil
end

local function GetJournalNameSafe(jType, id)
  if not EJ_GetInstanceInfo and LoadAddOn then
    pcall(LoadAddOn, "Blizzard_EncounterJournal")
  end

  jType = tonumber(jType)
  id = tonumber(id)
  if not jType or not id then return nil end

  local name
  if jType == 0 and EJ_GetInstanceInfo then
    name = EJ_GetInstanceInfo(id)
  elseif jType == 1 and EJ_GetEncounterInfo then
    name = EJ_GetEncounterInfo(id)
  elseif jType == 2 then
    if C_EncounterJournal and C_EncounterJournal.GetSectionInfo then
      local info = C_EncounterJournal.GetSectionInfo(id)
      name = info and info.title
    elseif EJ_GetSectionInfo then
      name = EJ_GetSectionInfo(id)
    end
  end

  if IsValidName(name) then
    return name
  end
  return nil
end

local function SafeReplace(msg, pattern, replacer)
  local ok, result = pcall(string.gsub, msg, pattern, replacer)
  if ok and result then
    return result
  end
  return msg
end

local function ProcessMessage(msg)
  local hasUnresolved = false

  -- 1. Предметы
  msg = SafeReplace(msg, "(|H(item:[^|]+)|h)%[([^%]]+)%](|h)", function(prefix, itemString, inner, suffix)
    local name = GetItemNameSafe(itemString) or TranslateInner(inner)
    if name then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    hasUnresolved = true
    return nil
  end)

  -- 2. Эпохальные ключи
  msg = SafeReplace(msg, "(|Hkeystone:([^|]+)|h)%[([^%]]+)%](|h)", function(prefix, payload, inner, suffix)
    local p1, p2, p3 = strsplit(":", payload)
    local mapId, level
    if tonumber(p1) == 138019 then
      mapId, level = tonumber(p2), tonumber(p3)
    else
      mapId, level = tonumber(p1), tonumber(p2)
    end

    if mapId and level and C_ChallengeMode and C_ChallengeMode.GetMapInfo then
      local mapName = C_ChallengeMode.GetMapInfo(mapId)
      if IsValidName(mapName) then
        return prefix .. "[Ключ: " .. mapName .. " (" .. level .. ")]" .. suffix
      end
    end
    local name = TranslateInner(inner)
    if name then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    return nil
  end)

  -- 3. Квесты
  msg = SafeReplace(msg, "(|Hquest:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local name = GetQuestNameByID(id) or TranslateInner(inner)
    if name then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    hasUnresolved = true
    return nil
  end)

  -- 4. Путеводитель по приключениям
  msg = SafeReplace(msg, "(|Hjournal:(%d+):(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, jType, id, inner, suffix)
    local name = GetJournalNameSafe(jType, id) or TranslateInner(inner)
    if name then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    return nil
  end)

  -- 5. Заклинания
  msg = SafeReplace(msg, "(|Hspell:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local name = GetSpellInfo(tonumber(id))
    if IsValidName(name) then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    name = TranslateInner(inner)
    if name then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    return nil
  end)

  -- 6. Рецепты профессий
  msg = SafeReplace(msg, "(|Henchant:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local name = GetSpellInfo(tonumber(id))
    if IsValidName(name) then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    name = TranslateInner(inner)
    if name then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    return nil
  end)

  -- 7. Таланты
  msg = SafeReplace(msg, "(|Htalent:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    if GetTalentInfoByID then
      local _, name = GetTalentInfoByID(tonumber(id))
      if IsValidName(name) then
        return prefix .. "[" .. name .. "]" .. suffix
      end
    end
    local name = TranslateInner(inner)
    if name then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    return nil
  end)

  -- 8. Достижения
  msg = SafeReplace(msg, "(|Hachievement:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local _, name = GetAchievementInfo(tonumber(id))
    if IsValidName(name) then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    name = TranslateInner(inner)
    if name then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    return nil
  end)

  -- 9. Валюта
  msg = SafeReplace(msg, "(|Hcurrency:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local name
    if type(_G.GetCurrencyInfo) == "function" then
      local ok, n = pcall(_G.GetCurrencyInfo, tonumber(id))
      if ok and IsValidName(n) then name = n end
    end
    name = name or TranslateInner(inner)
    if name then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    return nil
  end)

  -- 10. Боевые питомцы
  msg = SafeReplace(msg, "(|Hbattlepet:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local name
    if _G.C_PetJournal and _G.C_PetJournal.GetPetInfoBySpeciesID then
      local ok, n = pcall(_G.C_PetJournal.GetPetInfoBySpeciesID, tonumber(id))
      if ok and IsValidName(n) then name = n end
    end
    name = name or TranslateInner(inner)
    if name then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    return nil
  end)

  -- 11. Иллюзии трансмогрификации
  msg = SafeReplace(msg, "(|Htransmogillusion:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local name = TranslateInner(inner)
    if name then
      return prefix .. "[" .. name .. "]" .. suffix
    end
    return nil
  end)

  return msg, hasUnresolved
end
ns.TranslateLinkMessage = ProcessMessage

local function ScanAndReplaceInFrame(frame)
  if not frame or not frame.GetNumMessages or not frame.GetMessageInfo then return false end
  local stillPending = false
  local numMessages = frame:GetNumMessages()
  if not numMessages or numMessages == 0 then return false end

  local startIdx = math.max(1, numMessages - 15)
  local toReplace = {}

  for msgIdx = startIdx, numMessages do
    local ok, text, r, g, b, chatTypeID, messageAccessID = pcall(frame.GetMessageInfo, frame, msgIdx)
    if ok and text and text:find("|H", 1, true) then
      local newText, unresolved = ProcessMessage(text)
      if newText ~= text then
        table.insert(toReplace, {
          oldText = text,
          newText = newText,
          r = r, g = g, b = b,
          chatTypeID = chatTypeID,
          messageAccessID = messageAccessID
        })
      end
      if unresolved then
        stillPending = true
      end
    end
  end

  if #toReplace > 0 and frame.RemoveMessagesByPredicate then
    for _, item in ipairs(toReplace) do
      local removedCount = 0
      frame:RemoveMessagesByPredicate(function(m)
        if m == item.oldText then
          removedCount = removedCount + 1
          return true
        end
        return false
      end)
      for _ = 1, removedCount do
        frame:AddMessage(item.newText, item.r, item.g, item.b, item.chatTypeID, item.messageAccessID)
      end
    end
  end

  return stillPending
end

local function UpdateAllChatFrames()
  local stillPending = false

  for i = 1, NUM_CHAT_WINDOWS do
    local chatFrame = _G["ChatFrame" .. i]
    if ScanAndReplaceInFrame(chatFrame) then
      stillPending = true
    end
  end

  if _G.WIM and _G.WIM.windows and _G.WIM.windows.active then
    for _, category in pairs(_G.WIM.windows.active) do
      if type(category) == "table" then
        for _, win in pairs(category) do
          if win and win.widgets and win.widgets.chat_display then
            if ScanAndReplaceInFrame(win.widgets.chat_display) then
              stillPending = true
            end
          end
        end
      end
    end
  end

  return stillPending
end

local function ScheduleUpdate()
  if updateScheduled then return end
  updateScheduled = true

  C_Timer.After(0.5, function()
    local stillPending = UpdateAllChatFrames()
    if stillPending then
      C_Timer.After(1.5, function()
        UpdateAllChatFrames()
        updateScheduled = false
      end)
    else
      updateScheduled = false
    end
  end)
end

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
eventFrame:SetScript("OnEvent", function(self, event, itemID, success)
  if event == "GET_ITEM_INFO_RECEIVED" and success and itemID then
    requestedItems[itemID] = nil
    UpdateAllChatFrames()
  end
end)

local function TranslateLinks(self, event, msg, ...)
  if not msg or not msg:find("|H", 1, true) then
    return false, msg, ...
  end
  if ns.ModOn and not ns.ModOn("chatlinks") then
    return false, msg, ...
  end

  -- Сначала целая строка из словаря (реплики NPC), потом имена внутри ссылок.
  if (not ns.ModOn or ns.ModOn("npcspeech")) and type(ns.Translate) == "function" then
    local ru = ns.Translate(msg)
    if ru then return false, ru, ... end
  end

  local newMsg, hasUnresolved = ProcessMessage(msg)
  if hasUnresolved then
    ScheduleUpdate()
  end

  return false, newMsg, ...
end

local events = {
  "CHAT_MSG_CHANNEL",
  "CHAT_MSG_SAY",
  "CHAT_MSG_YELL",
  "CHAT_MSG_WHISPER",
  "CHAT_MSG_WHISPER_INFORM",
  "CHAT_MSG_BN_WHISPER",
  "CHAT_MSG_BN_WHISPER_INFORM",
  "CHAT_MSG_GUILD",
  "CHAT_MSG_OFFICER",
  "CHAT_MSG_PARTY",
  "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID",
  "CHAT_MSG_RAID_LEADER",
  "CHAT_MSG_INSTANCE_CHAT",
  "CHAT_MSG_INSTANCE_CHAT_LEADER",
  "CHAT_MSG_LOOT",
  "CHAT_MSG_MONSTER_SAY",
  "CHAT_MSG_MONSTER_YELL",
  "CHAT_MSG_MONSTER_WHISPER",
  "CHAT_MSG_MONSTER_EMOTE",
  "CHAT_MSG_RAID_BOSS_EMOTE",
  "CHAT_MSG_BOSS_EMOTE",
}

for _, event in ipairs(events) do
  ChatFrame_AddMessageEventFilter(event, TranslateLinks)
end

-- Исходящие ссылки: в отправляемом сообщении название предмета заменяется на английское.
-- Локально в чате ссылка снова станет русской: её переводит фильтр TranslateLinks.
local function ToEnglishLinks(msg)
  if type(msg) ~= "string" or not msg:find("|H", 1, true) then return msg end
  msg = SafeReplace(msg, "(|H(item:[^|]+)|h)%[([^%]]+)%](|h)", function(prefix, itemString, inner, suffix)
    local id = itemString:match("item:(%d+)")
    local en = id and ns.itemNames and ns.itemNames[id]
    if en and en ~= "" then
      return prefix .. "[" .. en .. "]" .. suffix
    end
    return nil
  end)
  -- Эпохальные ключи: |Hkeystone:<mapID>:<level>:...|h[Ключ: Имя (N)]|h
  msg = SafeReplace(msg, "(|Hkeystone:([^|]+)|h)%[([^%]]+)%](|h)", function(prefix, payload, inner, suffix)
    local p1, p2, p3 = strsplit(":", payload)
    local mapId, level
    if tonumber(p1) == 138019 then
      mapId, level = tonumber(p2), tonumber(p3)
    else
      mapId, level = tonumber(p1), tonumber(p2)
    end
    local en = mapId and ns.keyNames and ns.keyNames[tostring(mapId)]
    if not en or en == "" then return nil end
    local text = "Keystone: " .. en
    if level and level > 0 then text = text .. " (" .. level .. ")" end
    return prefix .. "[" .. text .. "]" .. suffix
  end)

  local tables = ns.linkTables or {}
  local function En(tag, id)
    local t = tables[tag]
    local v = id and t and t[id]
    if type(v) == "string" and v ~= "" then return v end
    return nil
  end

  -- Заклинания и рецепты профессий.
  msg = SafeReplace(msg, "(|Hspell:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local en = En("spell", id)
    if en then return prefix .. "[" .. en .. "]" .. suffix end
    return nil
  end)
  msg = SafeReplace(msg, "(|Henchant:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local en = En("spell", id)
    if en then return prefix .. "[" .. en .. "]" .. suffix end
    return nil
  end)

  -- Задания.
  msg = SafeReplace(msg, "(|Hquest:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local en = En("quest", id)
    if en then return prefix .. "[" .. en .. "]" .. suffix end
    return nil
  end)

  -- Путеводитель по приключениям: 0 — подземелье, 1 — босс, 2 — раздел.
  msg = SafeReplace(msg, "(|Hjournal:(%d+):(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, jType, id, inner, suffix)
    local tag
    if jType == "0" then tag = "journal_instance"
    elseif jType == "1" then tag = "journal_encounter"
    elseif jType == "2" then tag = "journal_section" end
    local en = tag and En(tag, id)
    if en then return prefix .. "[" .. en .. "]" .. suffix end
    return nil
  end)

  -- Таланты.
  msg = SafeReplace(msg, "(|Htalent:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local en = En("talent", id) or En("spell", id)
    if en then return prefix .. "[" .. en .. "]" .. suffix end
    return nil
  end)

  -- Достижения.
  msg = SafeReplace(msg, "(|Hachievement:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local en = En("achievement", id)
    if en then return prefix .. "[" .. en .. "]" .. suffix end
    return nil
  end)

  -- Валюта.
  msg = SafeReplace(msg, "(|Hcurrency:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local en = En("currency", id)
    if en then return prefix .. "[" .. en .. "]" .. suffix end
    return nil
  end)

  -- Боевые питомцы.
  msg = SafeReplace(msg, "(|Hbattlepet:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local en = En("battlepet", id)
    if en then return prefix .. "[" .. en .. "]" .. suffix end
    return nil
  end)

  -- Иллюзии трансмогрификации.
  msg = SafeReplace(msg, "(|Htransmogillusion:(%d+)[^|]*|h)%[([^%]]+)%](|h)", function(prefix, id, inner, suffix)
    local en = En("illusion", id)
    if en then return prefix .. "[" .. en .. "]" .. suffix end
    return nil
  end)
  return msg
end
ns.ToEnglishLinks = ToEnglishLinks

if type(SendChatMessage) == "function" and not ns.tauriruSendHooked then
  ns.tauriruSendHooked = true
  local origSend = SendChatMessage
  SendChatMessage = function(msg, ...)
    if (not ns.ModOn or ns.ModOn("chatout")) and type(msg) == "string" then
      msg = ToEnglishLinks(msg)
    end
    return origSend(msg, ...)
  end
end
