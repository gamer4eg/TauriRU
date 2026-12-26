-- TauriRU: берёт русский текст из данных самого клиента (DB2 ruRU) и подставляет его
-- вместо английских строк, которые присылает сервер.
local ADDON, ns = ...

local dict = {}
ns.dict = dict
local entryCount = 0
local entryMod = {}
ns.entryMod = entryMod

-- Блоки перевода: каждый можно выключить галочкой в /tauriru options.
-- В TauriRU_DB.options[key] = false значит «выключено»; nil или true — «включено».
ns.MODULES = {
  { key = "quests", label = "Задания и трекер", hint = "окна задания, журнал, трекер, выбор награды" },
  { key = "gossip", label = "Диалоги NPC", hint = "окно разговора с NPC (сплетни)" },
  { key = "talkinghead", label = "Говорящая голова", hint = "окно говорящей головы" },
  { key = "npcspeech", label = "Реплики NPC в чате", hint = "фразы NPC в чате и эмоции боссов" },
  { key = "chatlinks", label = "Ссылки в чате", hint = "имена предметов, заданий, заклинаний в ссылках чата" },
  { key = "books", label = "Книги и таблички", hint = "страницы книг и надписей" },
  { key = "itemdesc", label = "Описания предметов", hint = "текст описания в подсказке предмета" },
  { key = "tooltips", label = "Подсказки (тултипы)", hint = "названия предметов, объектов, NPC и заклинаний в подсказках" },
  { key = "mail", label = "Письма", hint = "текст писем" },
  { key = "chatout", label = "Отправлять английские ссылки", hint = "ссылки уходят в чат с английскими названиями; у вас они видны по-русски" },
}

function ns.ModOn(key)
  local db = _G.TauriRU_DB
  local opts = type(db) == "table" and db.options
  if type(opts) == "table" and opts[key] == false then return false end
  return true
end

function ns.SetMod(key, on)
  if type(_G.TauriRU_DB) ~= "table" then _G.TauriRU_DB = {} end
  local db = _G.TauriRU_DB
  if type(db.options) ~= "table" then db.options = {} end
  if on then db.options[key] = nil else db.options[key] = false end
end

local function ModAllows(key)
  local mod = key and entryMod[key]
  if mod and not ns.ModOn(mod) then return false end
  return true
end

local ESCAPES = { n = "\n", r = "\r", t = "\t", ["\\"] = "\\" }
local SEP_PAIR, SEP_ENTRY = "\2", "\1"

local function unescape(s)
  return (s:gsub("\\(.)", function(c) return ESCAPES[c] or c end))
end
ns.unescape = unescape

-- Данные приходят файлами data/partN.lua.
-- Формат 2: пары разделены \2, внутри пары \1. Так разбор идёт одним проходом,
-- без шаблонов и без раскодирования каждой строки — на большом словаре это в разы быстрее.
-- Формат 1 (старый): "английский<TAB>русский" в строке с экранированием.
function ns.Load(blob, mod)
  local pos, len = 1, #blob

  if blob:find(SEP_PAIR, 1, true) or blob:find(SEP_ENTRY, 1, true) then
    while pos <= len do
      local stop = blob:find(SEP_PAIR, pos, true)
      local piece
      if stop then
        piece = blob:sub(pos, stop - 1)
      else
        piece = blob:sub(pos)
      end
      if piece ~= "" then
        local mid = piece:find(SEP_ENTRY, 1, true)
        if mid then
          local key = piece:sub(1, mid - 1)
          local ru = piece:sub(mid + 1)
          if ru ~= "" and dict[key] == nil then
            dict[key] = ru
            if mod then entryMod[key] = mod end
            entryCount = entryCount + 1
            if #key > 200 then
              local flat = "\0" .. key:gsub("%s+", "")
              dict[flat] = ru
              if mod then entryMod[flat] = mod end
            end
          end
        end
      end
      if not stop then break end
      pos = stop + 1
    end
    return
  end

  for line in blob:gmatch("[^\n]+") do
    local en, ru = line:match("^(.-)\t(.*)$")
    if en and ru and ru ~= "" then
      local key = unescape(en)
      if dict[key] == nil then
        dict[key] = unescape(ru)
        if mod then entryMod[key] = mod end
        entryCount = entryCount + 1
      end
    end
  end
end

-- Ручные пары из файлов-исправлений: ns.Add(en, ru, mod).
function ns.Add(en, ru, mod)
  if type(en) ~= "string" or en == "" or type(ru) ~= "string" or ru == "" then return end
  if dict[en] == nil then
    dict[en] = ru
    if mod then entryMod[en] = mod end
    entryCount = entryCount + 1
    if #en > 200 then
      local flat = "\0" .. en:gsub("%s+", "")
      dict[flat] = ru
      if mod then entryMod[flat] = mod end
    end
  end
end

-- Термины для составных строк в трекере и подсказках (например, Driftwood: 4/6).
local terms = {}
ns.terms = terms
function ns.AddTerm(en, nom, gen)
  if type(en) == "string" and en ~= "" and type(nom) == "string" and nom ~= "" then
    terms[#terms + 1] = { en = en, nom = nom, gen = gen or nom }
  end
end

function ns.Count()
  return entryCount
end

-- Английские имена предметов по ID (data/itemnames.lua): нужны, чтобы в исходящем
-- сообщении ссылка уходила с английским названием, а не с русским.
local itemNames = {}
ns.itemNames = itemNames
local keyNames = {}
ns.keyNames = keyNames
-- Английские названия по ID для остальных ссылок чата (data/linknames.lua):
-- spell, achievement, quest, talent, journal_instance, journal_encounter,
-- journal_section, currency, battlepet, illusion.
local linkTables = {}
ns.linkTables = linkTables

local function LoadIdNames(blob, target)
  local pos, len = 1, #blob
  while pos <= len do
    local stop = blob:find("\2", pos, true)
    local piece
    if stop then piece = blob:sub(pos, stop - 1) else piece = blob:sub(pos) end
    if piece ~= "" then
      local mid = piece:find("\1", 1, true)
      if mid then
        local id = piece:sub(1, mid - 1)
        local name = piece:sub(mid + 1)
        if id ~= "" and name ~= "" then target[id] = name end
      end
    end
    if not stop then break end
    pos = stop + 1
  end
end

function ns.LoadItemNames(blob)
  LoadIdNames(blob, itemNames)
end

-- Английские названия подземелий по ID из MapChallengeMode (data/keynames.lua):
-- нужны для отправки ссылок на эпохальные ключи на английском.
function ns.LoadKeyNames(blob)
  LoadIdNames(blob, keyNames)
end

function ns.LoadLinkNames(tag, blob)
  local target = linkTables[tag]
  if not target then
    target = {}
    linkTables[tag] = target
  end
  LoadIdNames(blob, target)
end

-- Названия установленных аддонов не переводим: в словаре из DB2 есть обычные слова
-- (Details -> Описание), и без этого TauriRU меняет имена аддонов в списке аддонов и подсказках.
local addonTitles = {}
local titlesCollected = false

local function CollectAddonTitles()
  if titlesCollected then return end
  titlesCollected = true
  if type(_G.GetNumAddOns) ~= "function" or type(_G.GetAddOnInfo) ~= "function" then return end
  local ok, n = pcall(_G.GetNumAddOns)
  if not ok or type(n) ~= "number" then return end
  for i = 1, n do
    local ok2, name, title = pcall(_G.GetAddOnInfo, i)
    if ok2 then
      if type(name) == "string" and name ~= "" then addonTitles[name] = true end
      if type(title) == "string" and title ~= "" then
        addonTitles[title] = true
        local plain = title:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        if plain ~= "" then addonTitles[plain] = true end
      end
    end
  end
end
ns.CollectAddonTitles = CollectAddonTitles

-- Имя персонажа нужно и для поиска (сервер подставляет его вместо $N/$n),
-- и для показа перевода (в русском тексте токен надо заменить обратно на имя).
-- Имя кэшируем: UnitName("player") звался на каждом промахе перевода, а имя
-- в течение сессии не меняется. До входа в мир (имя ещё неизвестно) пробуем снова.
local playerName = nil
local playerNameKnown = false
local playerNameFunc = nil
local function RawPlayerName()
  if type(_G.UnitName) ~= "function" then return nil end
  local ok, name = pcall(_G.UnitName, "player")
  if ok and type(name) == "string" and name ~= "" then return name end
  return nil
end
local function PlayerName()
  local fn = _G.UnitName
  if not playerNameKnown or fn ~= playerNameFunc then
    playerName = RawPlayerName()
    playerNameFunc = fn
    if playerName then playerNameKnown = true end
  end
  return playerName
end

local function FormatOut(s)
  if type(s) ~= "string" or not s:find("$", 1, true) then return s end
  local name = PlayerName()
  if name then
    s = s:gsub("%$[nN]", function() return name end)
  end
  return s
end

local function Check(s)
  local hit = dict[s]
  if hit then return s, hit end
  local t = s:match("^%s*(.-)%s*$")
  if t ~= s and t ~= "" then
    hit = dict[t]
    if hit then return t, hit end
  end
  return nil
end

-- Приводим строку к тому же виду, что tools/ru-pack.js lookupKey:
-- $B/$b — перенос строки, цветовые коды убираем, $n/$N — один токен,
-- пробелы и переводы строк схлопываем. Так находятся переводы, даже если
-- сервер прислал $B$B вместо пробела или лишние пробелы.
local function Canonical(s)
  s = s:gsub("%$[bB]", " ")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
  s = s:gsub("|r", "")
  s = s:gsub("%$[nN]", "$N")
  s = s:gsub("%s+", " ")
  s = s:match("^%s*(.-)%s*$") or s
  return s
end
ns.Canonical = Canonical

-- Описание предмета в подсказке показывается в кавычках: "Текст описания".
-- В словаре описания лежат без кавычек, поэтому пробуем и строку без них.
local function CheckQuoted(s)
  if #s >= 2 and s:sub(1, 1) == '"' and s:sub(-1) == '"' then
    return Check(s:sub(2, -2))
  end
  return nil
end

-- Быстрый отказ: в строке нет ничего, что меняет Canonical ($, |, переводы строки,
-- табы, двойные и краевые пробелы), значит Canonical(text) == text и промежуточных
-- вариантов нет. Экономит 5 gsub + match на каждом промахе перевода.
local function IsPlain(s)
  if s:find("[%$|\r\n\t]") then return false end
  if s:find("  ", 1, true) then return false end
  if s:sub(1, 1) == " " or s:sub(-1) == " " then return false end
  return true
end

local function Lookup(text)
  local key, hit = Check(text)
  if hit then return key, hit end
  key, hit = CheckQuoted(text)
  if hit then return key, hit end
  local len = #text
  if IsPlain(text) then
    -- Длинный текст всё ещё может совпасть без пробелов (склеенные страницы).
    if len > 200 then
      local flat = text:gsub("%s+", "")
      hit = dict["\0" .. flat]
      if hit then return "\0" .. flat, hit end
    end
    return nil
  end
  local canon = Canonical(text)
  if canon ~= text then
    key, hit = Check(canon)
    if hit then return key, hit end
  end
  key, hit = CheckQuoted(canon)
  if hit then return key, hit end
  -- Игра присылает \r\n. В данных бывает n или \n — пробуем все три записи.
  if text:find("\n", 1, true) or text:find("\r", 1, true) then
    local variants = {
      (text:gsub("\r\n", "\n"):gsub("\r", "\n")),
      (text:gsub("\r\n", "n"):gsub("\r", "n"):gsub("\n", "n")),
      (text:gsub("%s+", " ")),
    }
    for i = 1, #variants do
      key, hit = Check(variants[i])
      if hit then return key, hit end
    end
  end
  -- Страница книги склеена из нескольких кусков: пробелы и переводы строки могут
  -- отличаться. Сравниваем без пробелов — для длинных текстов это безопасно.
  if len > 200 then
    local flat = canon:gsub("%s+", "")
    hit = dict["\0" .. flat]
    if hit then return "\0" .. flat, hit end
    if canon ~= text then
      flat = text:gsub("%s+", "")
      hit = dict["\0" .. flat]
      if hit then return "\0" .. flat, hit end
    end
  end
  return nil
end

local function EscapePattern(s)
  return (s:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"))
end

local function ApplyTerms(text)
  local out = text
  for i = 1, #terms do
    local t = terms[i]
    local pat = "%f[%a]" .. EscapePattern(t.en) .. "%f[%A]"
    local pos = 1
    local pieces = {}
    local changed = false
    while true do
      local s, e = out:find(pat, pos)
      if not s then break end
      local before = s > 1 and out:sub(s - 1, s - 1) or ""
      local after = out:sub(e + 1, e + 1)
      local useNom = (after == ":") or (e == #out and (s == 1 or before == "-" or before == "—" or before == "•"))
      pieces[#pieces + 1] = out:sub(pos, s - 1)
      pieces[#pieces + 1] = useNom and t.nom or t.gen
      pos = e + 1
      changed = true
    end
    if changed then
      pieces[#pieces + 1] = out:sub(pos)
      out = table.concat(pieces)
    end
  end
  if out ~= text then return out end
  return nil
end

-- Ищем перевод строки; возвращает nil, если строки нет в словаре.
function ns.Translate(text)
  if type(text) ~= "string" or text == "" then return nil end
  -- Команды чата не трогаем: "/reload" не должен становиться "/перезагрузить".
  if text:sub(1, 1) == "/" then return nil end
  if not titlesCollected then CollectAddonTitles() end
  if addonTitles[text] then return nil end
  local trimmed = text:match("^%s*(.-)%s*$")
  if addonTitles[trimmed] then return nil end
  local key, hit = Lookup(text)
  if hit and not ModAllows(key) then hit = nil end
  if not hit then
    -- Сервер подставляет имя игрока вместо $N/$n. Пробуем найти строку в словаре
    -- с токеном; обычный поиск сам учтёт переносы, пробелы и длинный текст.
    local name = PlayerName()
    if name and #name >= 2 and text:find(name, 1, true) then
      local pat = EscapePattern(name)
      key, hit = Lookup((text:gsub(pat, "$N")))
      if not hit then key, hit = Lookup((text:gsub(pat, "$n"))) end
      if hit and not ModAllows(key) then hit = nil end
    end
  end
  if hit then
    local out = FormatOut(hit)
    -- Описание предмета в подсказке стоит в кавычках — сохраняем их вокруг перевода.
    local trimmed = text:match("^%s*(.-)%s*$")
    if trimmed and #trimmed >= 2 and trimmed:sub(1, 1) == '"' and trimmed:sub(-1) == '"' then
      if not (out:sub(1, 1) == '"' and out:sub(-1) == '"') then
        out = '"' .. out .. '"'
      end
    end
    ns.lastKey = key
    return out
  end
  local replaced = ApplyTerms(text)
  if replaced then
    ns.lastKey = "term"
    return replaced
  end
  return nil
end

-- Последний обработанный текст каждого элемента (слабая таблица, ключи — рамки).
-- Повторный обход с тем же текстом не зовёт Translate и SetText: подсказка и трекер
-- за секунду обходятся десятки раз, а текст у них чаще всего не меняется.
local lastText = setmetatable({}, { __mode = "k" })

-- Обход списка детей/регионов без промежуточной таблицы: в 7.3.5 GetChildren() и
-- GetRegions() возвращают значения списком, поэтому select(i, ...) вместо { ... }.
local walk
local function walkList(depth, ...)
  local changed = false
  local n = select("#", ...)
  for i = 1, n do
    if walk((select(i, ...)), depth) then changed = true end
  end
  return changed
end

-- Переводит текст элемента, если он изменился с прошлого раза.
local function SetTranslated(region, txt)
  if lastText[region] == txt then return false end
  local ru = ns.Translate(txt)
  if ru then
    region:SetText(ru)
    lastText[region] = ru
    return true
  end
  lastText[region] = txt
  return false
end

-- Обход видимых элементов интерфейса: всё, что совпало со словарём, показываем по-русски.
-- Возвращает true, если текст в этой ветке изменился.
walk = function(region, depth)
  if not region or depth > 14 then return false end
  -- pcall: у защищённых рамок (нитры, юнитфреймы) клиент отвечает ошибкой
  -- "Attempt to access forbidden object from code tainted by an AddOn".
  local seen, shown = pcall(region.IsShown, region)
  if not seen or not shown then return false end

  local changed = false
  local objType = region.GetObjectType and region:GetObjectType()

  -- Поля ввода чата и макросов не трогаем: иначе ломаются команды.
  -- Но длинный текст в EditBox — это книга или сводка, её переводим.
  if objType == "EditBox" then
    local nm = region.GetName and region:GetName()
    local txt = region.GetText and region:GetText()
    if txt and #txt > 40 and not (nm and (nm:find("Chat") or nm:find("Macro") or nm:find("Search"))) then
      if SetTranslated(region, txt) then changed = true end
    end
    return changed
  end
  local name = region.GetName and region:GetName()
  if name and name:find("EditBox") then return false end

  -- Книги и таблички рисует SimpleHTML: он разбирает HTML на части и держит текст сам.
  if objType == "SimpleHTML" then
    local txt = region.GetText and region:GetText()
    if txt and SetTranslated(region, txt) then changed = true end
    if region.GetRegions then
      if walkList(depth + 1, region:GetRegions()) then changed = true end
    end
    return changed
  end

  -- Обёрнутые Hyperlinks внутри SimpleHTML приходят кусками — ищем перевод по обрезке.
  if objType == "FontString" then
    local txt = region.GetText and region:GetText()
    if txt and SetTranslated(region, txt) then changed = true end
    return changed
  end

  if region.GetChildren then
    if walkList(depth + 1, region:GetChildren()) then changed = true end
    if walkList(depth + 1, region:GetRegions()) then changed = true end
  end
  return changed
end
ns.walk = walk

-- Только игровые окна с текстом, который приходит от сервера. Весь UIParent не обходим:
-- иначе под замену попадают названия аддонов, кнопки, чужие окна и служебный интерфейс.
local ROOTS = {
  "GameTooltip", "ItemRefTooltip", "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2",
  "ShoppingTooltip1", "ShoppingTooltip2", "FriendsTooltip",
  "QuestFrame", "QuestLogPopupDetailFrame", "QuestLogDetailFrame",
  "GossipFrame", "ItemTextFrame", "QuestChoiceFrame", "MailFrame",
  "TalkingHeadFrame",
  "ObjectiveTrackerFrame", "ObjectiveTrackerBonusBannerFrame",
}

local TOOLTIP_ROOTS = {
  "GameTooltip", "ItemRefTooltip", "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2",
  "ShoppingTooltip1", "ShoppingTooltip2", "FriendsTooltip",
}
local TOOLTIP_SET = {}
for i = 1, #TOOLTIP_ROOTS do TOOLTIP_SET[TOOLTIP_ROOTS[i]] = true end

-- Какой блок перевода отвечает за корневую рамку.
local ROOT_MOD = {
  GameTooltip = "tooltips", ItemRefTooltip = "tooltips",
  ItemRefShoppingTooltip1 = "tooltips", ItemRefShoppingTooltip2 = "tooltips",
  ShoppingTooltip1 = "tooltips", ShoppingTooltip2 = "tooltips", FriendsTooltip = "tooltips",
  QuestFrame = "quests", QuestLogPopupDetailFrame = "quests", QuestLogDetailFrame = "quests",
  QuestChoiceFrame = "quests", ObjectiveTrackerFrame = "quests",
  ObjectiveTrackerBonusBannerFrame = "quests",
  GossipFrame = "gossip",
  ItemTextFrame = "books",
  MailFrame = "mail",
  TalkingHeadFrame = "talkinghead",
}

-- После замены текста подсказка не знает о новом размере: Show() пересчитывает ширину и высоту.
local function ResizeTooltip(frame)
  if not frame or ns.tooltipBusy then return end
  ns.tooltipBusy = true
  if frame.IsShown and frame:IsShown() then pcall(frame.Show, frame) end
  ns.tooltipBusy = false
end

-- Подсказку не прячем: игра и DragonUI сами скрывают её, когда указатель ушёл.
-- Раньше текст прятали до прихода перевода, и при движении мыши по объекту
-- подсказка пропадала и появлялась снова. Теперь её только переводим.
local function OnTooltipShow(frame)
  if not frame or ns.tooltipBusy then return end
  local name = frame.GetName and frame:GetName()
  if not name or not TOOLTIP_SET[name] then return end
  if not ns.ModOn("tooltips") then return end
  ns.tooltipBusy = true
  local changed = walk(frame, 0)
  if changed and frame.IsShown and frame:IsShown() then pcall(frame.Show, frame) end
  ns.tooltipBusy = false
end

local function HookTooltips()
  for i = 1, #TOOLTIP_ROOTS do
    local frame = _G[TOOLTIP_ROOTS[i]]
    if frame and not frame.tauriruTooltipHooked then
      frame.tauriruTooltipHooked = true
      if type(frame.HookScript) == "function" then
        frame:HookScript("OnShow", function(self) OnTooltipShow(self) end)
      end
    end
  end
end
ns.HookTooltips = HookTooltips

-- Говорящая голова: игра вызывает Show() до установки текста, а следующую реплику
-- ставит через C_Timer.After(0.25). Поэтому переводим сразу после PlayCurrent и
-- хуком SetText у имени и текста, плюс в OnShow.
local talkingHeadBusy = false

local function TranslateTalkingHead()
  local frame = _G.TalkingHeadFrame
  if talkingHeadBusy or not frame or not ns.ModOn("talkinghead") then return end
  if not (frame.IsShown and frame:IsShown()) then return end
  talkingHeadBusy = true
  walk(frame, 0)
  talkingHeadBusy = false
end

local function HookTalkingHeadFont(fontString)
  if not fontString or fontString.tauriruTalkingHeadHooked then return end
  if type(hooksecurefunc) ~= "function" then return end
  fontString.tauriruTalkingHeadHooked = true
  hooksecurefunc(fontString, "SetText", function(self, text)
    if talkingHeadBusy or not ns.ModOn("talkinghead") then return end
    local txt = self.GetText and self:GetText() or text
    if type(txt) ~= "string" or txt == "" then return end
    local ru = ns.Translate(txt)
    if not ru or ru == txt then return end
    talkingHeadBusy = true
    pcall(self.SetText, self, ru)
    talkingHeadBusy = false
  end)
end

local function HookTalkingHead()
  local frame = _G.TalkingHeadFrame
  if not frame then return end
  HookTalkingHeadFont(frame.TextFrame and frame.TextFrame.Text)
  HookTalkingHeadFont(frame.NameFrame and frame.NameFrame.Name)
  if not frame.tauriruTalkingHeadHooked and type(frame.HookScript) == "function" then
    frame.tauriruTalkingHeadHooked = true
    frame:HookScript("OnShow", function() TranslateTalkingHead() end)
  end
  if not ns.talkingHeadPlayHooked and type(_G.TalkingHeadFrame_PlayCurrent) == "function" and type(hooksecurefunc) == "function" then
    ns.talkingHeadPlayHooked = true
    hooksecurefunc("TalkingHeadFrame_PlayCurrent", function() TranslateTalkingHead() end)
  end
end
ns.HookTalkingHead = HookTalkingHead

local function Sweep()
  HookTooltips()
  HookTalkingHead()
  for i = 1, #ROOTS do
    local name = ROOTS[i]
    local mod = ROOT_MOD[name]
    local frame = _G[name]
    if frame and (not mod or ns.ModOn(mod)) then
      local changed = walk(frame, 0)
      if changed and TOOLTIP_SET[name] then ResizeTooltip(frame) end
    end
  end
end
ns.Sweep = Sweep

-- Книга: страница лежит в SimpleHTML "ItemTextPageText", у него GetText пустой.
-- Зато глобальная функция ItemTextGetText() отдаёт исходный текст страницы.
-- Так же делает венгерский аддон WoWHU: читает ItemTextGetText и пишет перевод обратно.
-- В наших книгах перевод строки записан буквой n (так он лежал в дампе).
-- Перед показом меняем такие n на настоящие переводы строки.
local function decodeBook(s)
  if not s:find("n", 1, true) then return s end
  local out = s:gsub("^n+", function(m) return string.rep("\n", #m) end)
  out = out:gsub("n+$", function(m) return string.rep("\n", #m) end)
  for _ = 1, 8 do
    local prev = out
    out = out:gsub("([^%a])(n+)([^%a])", function(a, run, b)
      return a .. string.rep("\n", #run) .. b
    end)
    if out == prev then break end
  end
  return out
end
ns.decodeBook = decodeBook

-- Склейка двух частей страницы даёт вложенные <HTML><BODY>…</BODY></HTML>, и окно книги
-- остаётся пустым. Убираем лишние обёртки, оставляем одну.
local function cleanWrapper(s)
  if not s:find("<HTML", 1, true) then return s end
  for _ = 1, 6 do
    local prev = s
    s = s:gsub("</BODY>%s*</HTML>%s*<HTML>%s*<BODY>", "")
    s = s:gsub("</BODY>%s*</HTML>%s*<BODY>", "")
    s = s:gsub("</HTML>%s*<HTML>", "")
    if s == prev then break end
  end
  -- Если закрывающий тег потерялся при склейке — добавляем его.
  if s:find("^%s*<HTML>") and not s:find("</HTML>%s*$") then
    s = s .. "</BODY></HTML>"
  end
  return s
end
ns.cleanWrapper = cleanWrapper

-- Длинные (склеенные) страницы показываем простым текстом, как венгерский аддон WoWHU:
-- такой текст SimpleHTML показывает всегда. Разметка при этом теряется, зато видна речь.
local function toPlain(s)
  s = s:gsub("<[Bb][Rr]%s*/?>", "\n")
  s = s:gsub("</[Pp]>", "\n")
  s = s:gsub("<[Pp][^>]*>", "\n")
  s = s:gsub("</[Hh]%d>", "\n")
  s = s:gsub("<[Hh]%d[^>]*>", "")
  s = s:gsub("<[Hh][Rr]%s*/?>", "\n")
  s = s:gsub("<[Ii][Mm][Gg][^>]*>", "")
  s = s:gsub("<[^>]*>", "")
  s = s:gsub("&nbsp;", " "):gsub("&amp;", "&"):gsub("&lt;", "<"):gsub("&gt;", ">"):gsub("&quot;", '"')
  s = s:gsub("[ \t]+\n", "\n")
  s = s:gsub("\n%s*\n+", "\n\n")
  s = s:gsub("^%s+", ""):gsub("%s+$", "")
  return s
end
ns.toPlain = toPlain

-- Сборка целого HTML-документа для SimpleHTML.
-- SimpleHTML разбирает разметку только у целого документа с закрытыми тегами,
-- иначе показывает теги как обычный текст. В дампе часть страниц — куски без
-- <HTML><BODY> (склеенные страницы) или без закрывающих тегов (обрыв страницы).
-- Поэтому собираем документ заново: обёртка своя, абзацы и заголовки закрываем
-- по стеку, <BR>, <BR></BR>, <br /> приводим к <BR/>, <IMG ...> — к <IMG .../>,
-- лишние закрывающие теги выбрасываем, текст вне абзаца оборачиваем в <P>.
local BLOCK_TAG = { p = true, h1 = true, h2 = true, h3 = true }
local function rebuildHtml(s)
  local out = {}
  local stack = {}
  local function emit(t)
    out[#out + 1] = t
  end
  local function closeTop()
    local top = stack[#stack]
    if top then
      stack[#stack] = nil
      emit("</" .. top.name .. ">")
    end
  end
  local function emitText(t)
    if t == "" then return end
    if #stack == 0 then
      -- Пробелы между блоками оставляем как есть, текст без абзаца оборачиваем в <P>.
      if t:match("^%s*$") then emit(t) return end
      emit("<P>")
      stack[1] = { name = "P", lname = "p" }
    end
    emit(t)
  end
  local pos = 1
  while true do
    local a, b = s:find("<[^>]+>", pos)
    if not a then
      emitText(s:sub(pos))
      break
    end
    if a > pos then emitText(s:sub(pos, a - 1)) end
    local tag = s:sub(a, b)
    local slash, name = tag:match("^<%s*(/?)%s*([%a][%w]*)")
    local closing = slash == "/"
    local lname = name and name:lower() or nil
    if not lname then
      -- не тег, а просто угловые скобки — оставляем как текст
      emitText(tag)
    elseif lname == "html" or lname == "body" then
      -- обёртку выбрасываем: свою поставим в конце
    elseif lname == "br" then
      if not closing then emit("<" .. name .. "/>") end
    elseif lname == "img" or lname == "hr" then
      if not closing then emit((tag:gsub("%s*/?>$", "")) .. "/>") end
    elseif BLOCK_TAG[lname] then
      if closing then
        local k
        for i = #stack, 1, -1 do
          if stack[i].lname == lname then k = i break end
        end
        if k then
          while #stack >= k do closeTop() end
        end
        -- одиночный закрывающий тег без пары выбрасываем
      else
        while #stack > 0 do closeTop() end
        emit(tag)
        stack[#stack + 1] = { name = name, lname = lname }
      end
    else
      -- неподдерживаемый SimpleHTML тег убираем, текст внутри остаётся
    end
    pos = b + 1
  end
  while #stack > 0 do closeTop() end
  local body = table.concat(out):gsub("^%s+", ""):gsub("%s+$", "")
  return "<HTML><BODY>" .. body .. "</BODY></HTML>"
end
ns.rebuildHtml = rebuildHtml

-- Итоговый вид страницы книги.
-- Простой текст без тегов не трогаем: его окно и так показывает.
-- Страницу с тегами собираем в целый документ, иначе SimpleHTML выводит теги как текст.
function ns.BookText(ru)
  local s = decodeBook(ru)
  if not (s:find("<%a") or s:find("</")) then return s end
  return rebuildHtml(s)
end

-- Книга: ставим перевод после клиента. Событие ITEM_TEXT_READY приходит при открытии
-- книги и при каждом перелистывании, и только в нём ItemTextGetText() отдаёт текст
-- страницы. Хук на OnEvent рамки идёт после клиентского обработчика, поэтому наш
-- русский текст остаётся последним, и клиент его уже не перекрывает.
-- Для склеенных страниц (номер 6 и дальше) ItemTextGetText() возвращает пусто —
-- там берём перевод из кеша по номеру страницы.
local function applyBookPage()
  local page = _G.ItemTextPageText
  if ns.paused or not ns.ModOn("books") or not page or type(_G.ItemTextGetText) ~= "function" then return end
  local txt = _G.ItemTextGetText()
  local pg = _G.ItemTextGetPage and _G.ItemTextGetPage() or nil
  local ru = type(txt) == "string" and txt ~= "" and ns.Translate(txt) or nil
  if ru and pg then ns.bookCache[pg] = ru end
  if not ru and pg then ru = ns.bookCache[pg] end
  local db = _G.TauriRU_DB
  if not ru then
    if type(db) == "table" and type(txt) == "string" and #txt > 300 then
      db.miss = txt:sub(1, 600)
      db.missLen = #txt
      db.page = pg
      db.item = _G.ItemTextGetItem and tostring(_G.ItemTextGetItem())
    end
    return
  end
  page:SetText(ns.BookText(ru))
  -- Высота прокрутки считалась по английскому тексту — пересчитываем её.
  local sf = _G.ItemTextScrollFrame
  if sf and sf.UpdateScrollChildRect then pcall(sf.UpdateScrollChildRect, sf) end
  -- Прокрутку ставим в начало только при смене страницы.
  if ns.appliedPage ~= pg then
    ns.appliedPage = pg
    local sb = _G.ItemTextScrollFrameScrollBar
    if sb and sb.SetValue then pcall(sb.SetValue, sb, 0) end
  end
  if type(db) == "table" then
    db.raw = txt:sub(1, 1500)
    db.rawLen = #txt
    db.hit = 1
    db.page = pg
    db.item = _G.ItemTextGetItem and tostring(_G.ItemTextGetItem())
    db.readyHits = (db.readyHits or 0) + 1
  end
end
ns.ApplyBookPage = applyBookPage

-- Подключаем обработчик один раз: без него текст книги остаётся английским.
function ns.HookBookReady()
  local frame = _G.ItemTextFrame
  if not frame or frame.tauriruReady or type(frame.HookScript) ~= "function" then return end
  frame.tauriruReady = true
  frame:HookScript("OnEvent", function(_, event)
    if event == "ITEM_TEXT_READY" then
      applyBookPage()
    elseif event == "ITEM_TEXT_BEGIN" then
      ns.appliedPage = nil
    end
  end)
  -- Книга могла быть открыта раньше, чем загрузился аддон.
  if frame.IsShown and frame:IsShown() then applyBookPage() end
end

-- Переводы страниц книги по номеру страницы: нужны для склеенных страниц,
-- где ItemTextGetText() возвращает пусто.
ns.bookCache = ns.bookCache or {}

-- Диагностика: что лежит внутри окна книги. Пишет имена, типы, размер и длину текста.
local function dumpBook()
  local db = _G.TauriRU_DB
  if type(db) ~= "table" then return end
  local out = {}
  local function scan(r, depth)
    if not r or depth > 4 or #out >= 40 then return end
    local t = r.GetObjectType and r:GetObjectType() or "?"
    local nm = r.GetName and r:GetName() or "-"
    local txt = ""
    if (t == "SimpleHTML" or t == "FontString" or t == "EditBox") and r.GetText then
      local v = r:GetText()
      txt = type(v) == "string" and (#v .. "с:" .. v:sub(1, 40):gsub("[\r\n]", " ")) or "nil"
    end
    local kids = r.GetChildren and select("#", r:GetChildren()) or 0
    out[#out + 1] = depth .. "|" .. t .. "|" .. nm .. "|h" .. tostring(r.GetHeight and r:GetHeight() or "?") .. "|k" .. kids .. "|t" .. txt
    local children = { r:GetChildren() }
    for i = 1, #children do scan(children[i], depth + 1) end
    local regions = { r:GetRegions() }
    for i = 1, #regions do scan(regions[i], depth + 1) end
  end
  scan(_G.ItemTextFrame, 0)
  db.widgets = out
end

-- Диагностика: что именно показывает книжное окно. Пишется в SavedVariables
-- TauriRU_DB.last и сохраняется при выходе из игры.
function ns.Diagnose()
  local db = _G.TauriRU_DB
  if type(db) ~= "table" then db = {}; _G.TauriRU_DB = db end
  local found = {}
  local function scan(region, depth)
    if not region or depth > 10 then return end
    local objType = region.GetObjectType and region:GetObjectType()
    if objType == "SimpleHTML" or objType == "FontString" or objType == "EditBox" then
      local txt = region.GetText and region:GetText()
      local nm = region.GetName and region:GetName()
      if txt and #txt > 3 and #found < 40 then
        found[#found + 1] = { t = objType, n = nm, s = txt:sub(1, 500) }
      end
    end
    if region.GetRegions then
      local regs = { region:GetRegions() }
      for i = 1, #regs do scan(regs[i], depth + 1) end
    end
    if region.GetChildren then
      local kids = { region:GetChildren() }
      for i = 1, #kids do scan(kids[i], depth + 1) end
    end
  end
  scan(_G.ItemTextFrame, 0)
  -- Карта рамки: все элементы книги с типом и именем — видно, чем нарисован текст.
  local tree = {}
  local function scanTree(region, depth)
    if not region or depth > 8 or #tree >= 60 then return end
    local objType = region.GetObjectType and region:GetObjectType() or "?"
    local nm = region.GetName and region:GetName()
    local txt = region.GetText and region:GetText()
    tree[#tree + 1] = { t = objType, n = nm, l = txt and #txt or 0 }
    if region.GetRegions then
      local regs = { region:GetRegions() }
      for i = 1, #regs do scanTree(regs[i], depth + 1) end
    end
    if region.GetChildren then
      local kids = { region:GetChildren() }
      for i = 1, #kids do scanTree(kids[i], depth + 1) end
    end
  end
  scanTree(_G.ItemTextFrame, 0)
  local db2 = _G.TauriRU_DB
  if type(db2) == "table" then
    db2.tree = tree
    local frames = {}
    if _G.UIParent and _G.UIParent.GetChildren then
      local tops = { _G.UIParent:GetChildren() }
      for i = 1, #tops do
        local nm = tops[i].GetName and tops[i]:GetName()
        if nm and tops[i].IsShown and tops[i]:IsShown() and #frames < 120 then frames[#frames + 1] = nm end
      end
    end
    db2.frames = frames
  end

  -- Ищем любой видимый длинный текст на экране: книга может быть нарисована своей рамкой.
  local long = 0
  local function scanLong(region, depth)
    if not region or depth > 5 or long >= 12 then return end
    local objType = region.GetObjectType and region:GetObjectType()
    if objType == "SimpleHTML" or objType == "EditBox" or objType == "FontString" then
      local txt = region.GetText and region:GetText()
      local nm = region.GetName and region:GetName()
      if txt and #txt > 100 then
        found[#found + 1] = { t = objType, n = nm, s = txt:sub(1, 500) }
        long = long + 1
      end
    end
    if region.GetRegions then
      local regs = { region:GetRegions() }
      for i = 1, #regs do scanLong(regs[i], depth + 1) end
    end
    if region.GetChildren then
      local kids = { region:GetChildren() }
      for i = 1, #kids do scanLong(kids[i], depth + 1) end
    end
  end
  if _G.UIParent and _G.UIParent.GetChildren then
    local tops = { _G.UIParent:GetChildren() }
    for i = 1, #tops do
      if tops[i].IsShown and tops[i]:IsShown() then scanLong(tops[i], 0) end
    end
  end
  db.last = found
  db.count = entryCount
end

-- Очередь проходов: интерфейс заполняется не сразу после события, поэтому делаем несколько заходов.
local driver = CreateFrame("Frame")
local scheduled, elapsed = {}, 0

local function Schedule(delay)
  if #scheduled > 40 then return end
  scheduled[#scheduled + 1] = elapsed + (delay or 0)
end
ns.Schedule = Schedule

-- Проход дорогой (обход всех видимых элементов), поэтому все накопившиеся проходы
-- схлопываются в один и не чаще, чем раз в SWEEP_INTERVAL секунд.
local SWEEP_INTERVAL = 0.2
local lastSweep = -SWEEP_INTERVAL

driver:SetScript("OnUpdate", function(_, dt)
  elapsed = elapsed + dt
  -- Подсказки могут обновиться без Show (наведение с объекта на объект): проверяем каждый кадр.
  -- Только переводим текст, видимость подсказки не трогаем.
  if ns.ModOn("tooltips") then
    for i = 1, #TOOLTIP_ROOTS do
      local frame = _G[TOOLTIP_ROOTS[i]]
      if frame and frame.IsShown and frame:IsShown() then
        local changed = walk(frame, 0)
        if changed then ResizeTooltip(frame) end
      end
    end
  end
  -- Всплывающие окна не всегда шлют события: раз в секунду обходим интерфейс сами.
  -- Книгу так не трогаем: её текст ставится только по ITEM_TEXT_READY.
  if elapsed - lastSweep >= 1 then
    lastSweep = elapsed
    Sweep()
    return
  end
  if #scheduled == 0 then return end
  local due = false
  for i = #scheduled, 1, -1 do
    if elapsed >= scheduled[i] then
      table.remove(scheduled, i)
      due = true
    end
  end
  if due and elapsed - lastSweep >= SWEEP_INTERVAL then
    lastSweep = elapsed
    Sweep()
  end
end)

local FRAME_EVENTS = {
  "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_ACCEPTED", "QUEST_FINISHED",
  "QUEST_GREETING", "GOSSIP_SHOW", "GOSSIP_UPDATE_ENDED", "GOSSIP_OPTION_GOSSIP",
  "QUEST_ITEM_UPDATE", "UPDATE_TOOLTIP", "ITEM_TEXT_BEGIN", "ITEM_TEXT_CLOSED",
  "MAIL_SHOW", "MERCHANT_SHOW", "AUCTION_HOUSE_SHOW", "TRADE_SHOW",
  "TALKINGHEAD_REQUESTED",
  "QUEST_LOG_UPDATE", "QUEST_WATCH_UPDATE", "QUEST_TURNED_IN", "CRITERIA_UPDATE",
  "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA",
}

-- Реплики NPC приходят строкой от сервера — переписываем их фильтром чата.
local CHAT_EVENTS = {
  "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER", "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL",
  "CHAT_MSG_MONSTER_WHISPER", "CHAT_MSG_MONSTER_EMOTE", "CHAT_MSG_RAID_BOSS_EMOTE", "CHAT_MSG_BOSS_EMOTE",
}

local function ChatFilter(_, _, msg, ...)
  if not ns.ModOn("npcspeech") then return false, msg, ... end
  local ru = ns.Translate(msg)
  if ru then return false, ru, ... end
  if type(msg) == "string" and msg:find("|H", 1, true) and type(ns.TranslateLinkMessage) == "function" then
    local newMsg = ns.TranslateLinkMessage(msg)
    if newMsg ~= msg then return false, newMsg, ... end
  end
  return false, msg, ...
end

driver:RegisterEvent("PLAYER_LOGIN")
driver:RegisterEvent("ADDON_LOADED")
for i = 1, #FRAME_EVENTS do driver:RegisterEvent(FRAME_EVENTS[i]) end

driver:SetScript("OnEvent", function(self, event, arg1)
  if event == "PLAYER_LOGIN" then
    CollectAddonTitles()
    playerName = RawPlayerName()
    playerNameFunc = _G.UnitName
    playerNameKnown = playerName ~= nil
    for i = 1, #CHAT_EVENTS do
      ChatFrame_AddMessageEventFilter(CHAT_EVENTS[i], ChatFilter)
    end
    Schedule(1); Schedule(4)
    self:RegisterEvent("UPDATE_TOOLTIP")
    if type(_G.TauriRU_DB) ~= "table" then _G.TauriRU_DB = {} end
    _G.TauriRU_DB.count = entryCount
    _G.TauriRU_DB.version = "0.2.12"
    print("|cff33ff99TauriRU|r загружен: строк в словаре " .. entryCount .. ".")
    -- Книги: перевод ставим на ITEM_TEXT_READY, после клиентского обработчика.
    ns.HookBookReady()
    HookTooltips()
    HookTalkingHead()
    return
  end
  if event == "ADDON_LOADED" then
    if arg1 == "Blizzard_TalkingHeadUI" then HookTalkingHead() end
    return
  end
  Schedule(0); Schedule(0.2); Schedule(0.7)
end)

-- Отчёт по экрану: /tauriru report сохраняет в TauriRU_DB.report все видимые фреймы,
-- тексты и причину, почему перевод не подставился.
local ROOT_SET = {}
for i = 1, #ROOTS do ROOT_SET[ROOTS[i]] = true end

local function SafeName(r)
  if not r or not r.GetName then return nil end
  local ok, nm = pcall(r.GetName, r)
  if ok and type(nm) == "string" and nm ~= "" then return nm end
  return nil
end

local function SafeType(r)
  if not r or not r.GetObjectType then return "?" end
  local ok, tp = pcall(r.GetObjectType, r)
  if ok and type(tp) == "string" then return tp end
  return "?"
end

local function SafeShown(r)
  if not r or not r.IsShown then return false end
  local ok, shown = pcall(r.IsShown, r)
  return ok and shown and true or false
end

local function SafeText(r)
  if not r or not r.GetText then return nil end
  local ok, txt = pcall(r.GetText, r)
  if ok and type(txt) == "string" and txt ~= "" then return txt end
  return nil
end

local function FramePath(r)
  local chain = {}
  local cur = r
  for _ = 1, 16 do
    if not cur then break end
    local nm = SafeName(cur)
    local tp = SafeType(cur)
    chain[#chain + 1] = nm or ("?" .. tp)
    if cur == _G.UIParent or not cur.GetParent then break end
    local ok, p = pcall(cur.GetParent, cur)
    if not ok then break end
    cur = p
  end
  local out = {}
  for i = #chain, 1, -1 do out[#out + 1] = chain[i] end
  return table.concat(out, " > ")
end

local function SweepRootOf(r)
  local cur = r
  for _ = 1, 16 do
    if not cur then break end
    local nm = SafeName(cur)
    if nm and ROOT_SET[nm] then return nm end
    if cur == _G.UIParent or not cur.GetParent then break end
    local ok, p = pcall(cur.GetParent, cur)
    if not ok then break end
    cur = p
  end
  return nil
end

local function Diagnose(r, objType, txt, nm)
  local info = {}
  if not titlesCollected then CollectAddonTitles() end
  local trimmed = txt:match("^%s*(.-)%s*$")
  if txt:sub(1, 1) == "/" then
    info.why = "slash"
    return info
  end
  if addonTitles[txt] or (trimmed ~= "" and addonTitles[trimmed]) then
    info.why = "addon_title"
    return info
  end
  if objType == "EditBox" then
    if #txt <= 40 then
      info.why = "editbox_short"
      return info
    end
    if nm and (nm:find("Chat") or nm:find("Macro") or nm:find("Search")) then
      info.why = "editbox_filtered"
      return info
    end
  end
  local root = SweepRootOf(r)
  info.root = root
  local key, hit = Lookup(txt)
  if not hit then
    local name = PlayerName()
    if name and #name >= 2 and txt:find(name, 1, true) then
      local pat = EscapePattern(name)
      key, hit = Lookup((txt:gsub(pat, "$N")))
      if not hit then key, hit = Lookup((txt:gsub(pat, "$n"))) end
    end
  end
  if hit then
    info.key = key
    info.ru = hit
    info.why = root and "translation_exists_but_not_applied" or "translation_exists_not_swept"
    return info
  end
  local canon = Canonical(txt)
  info.canonHit = dict[canon] ~= nil
  if canon ~= txt and trimmed ~= "" then info.trimHit = dict[trimmed] ~= nil end
  if #txt > 200 then
    local flat = canon:gsub("%s+", "")
    info.flatHit = dict["\0" .. flat] ~= nil
  end
  info.why = root and "not_in_dict" or "not_in_dict_not_swept"
  return info
end

local function BuildReport()
  if not titlesCollected then CollectAddonTitles() end
  local db = _G.TauriRU_DB
  if type(db) ~= "table" then db = {}; _G.TauriRU_DB = db end
  local stamp = ""
  if type(_G.date) == "function" then
    stamp = _G.date("%Y-%m-%d %H:%M:%S")
  elseif type(_G.os) == "table" and _G.os.date then
    stamp = _G.os.date("%Y-%m-%d %H:%M:%S")
  end
  local rep = {
    time = stamp,
    dict = entryCount,
    texts = {},
    frames = {},
    misses = 0,
    truncated = false,
  }
  local FRAME_CAP, TEXT_CAP, TEXT_MAX = 800, 400, 1000
  local seen = {}
  local frameCount, textCount = 0, 0
  local function scan(r, depth)
    if not r or depth > 14 or seen[r] then return end
    seen[r] = true
    if not SafeShown(r) then return end
    local tp = SafeType(r)
    if tp ~= "Texture" and tp ~= "FontString" then
      local nm = SafeName(r)
      if nm then
        if frameCount >= FRAME_CAP then
          rep.truncated = true
        else
          frameCount = frameCount + 1
          rep.frames[frameCount] = tp .. "|" .. nm .. "|" .. FramePath(r)
        end
      end
    end
    if tp == "FontString" or tp == "SimpleHTML" or tp == "EditBox" or tp == "Button" then
      local txt = SafeText(r)
      if txt then
        if textCount >= TEXT_CAP then
          rep.truncated = true
        else
          local nm = SafeName(r)
          local info = Diagnose(r, tp, txt, nm)
          textCount = textCount + 1
          local item = {
            path = FramePath(r),
            type = tp,
            name = nm,
            text = txt:sub(1, TEXT_MAX),
            why = info.why,
          }
          if #txt > TEXT_MAX then item.fullLen = #txt end
          if info.root then item.root = info.root end
          if info.key then item.key = info.key:sub(1, 200) end
          if info.ru then item.ru = info.ru:sub(1, TEXT_MAX) end
          if info.canonHit ~= nil then item.canonHit = info.canonHit end
          if info.trimHit ~= nil then item.trimHit = info.trimHit end
          if info.flatHit ~= nil then item.flatHit = info.flatHit end
          rep.texts[textCount] = item
        end
      end
    end
    if r.GetRegions then
      local ok, regs = pcall(function() return { r:GetRegions() } end)
      if ok and regs then
        for i = 1, #regs do scan(regs[i], depth + 1) end
      end
    end
    if r.GetChildren then
      local ok, kids = pcall(function() return { r:GetChildren() } end)
      if ok and kids then
        for i = 1, #kids do scan(kids[i], depth + 1) end
      end
    end
  end
  local parent = _G.UIParent
  if parent and parent.GetChildren then
    local ok, tops = pcall(function() return { parent:GetChildren() } end)
    if ok and tops then
      for i = 1, #tops do scan(tops[i], 0) end
    end
  end
  if type(_G.GetMouseFocus) == "function" then
    local ok, mf = pcall(_G.GetMouseFocus)
    if ok and mf then
      rep.mouse = {
        path = FramePath(mf),
        type = SafeType(mf),
        text = SafeText(mf) and SafeText(mf):sub(1, TEXT_MAX) or nil,
      }
    end
  end
  for i = 1, #rep.texts do
    local w = rep.texts[i].why
    if w == "not_in_dict" or w == "not_in_dict_not_swept"
      or w == "translation_exists_not_swept" or w == "translation_exists_but_not_applied" then
      rep.misses = rep.misses + 1
    end
  end
  rep.textCount = textCount
  rep.frameCount = frameCount
  db.report = rep
  return rep
end

SLASH_TAURIRU1 = "/tauriru"
SlashCmdList["TAURIRU"] = function(msg)
  msg = type(msg) == "string" and msg:match("^%s*(.-)%s*$"):lower() or ""
  if msg == "scan" then
    Sweep()
    print("|cff33ff99TauriRU|r: проход по интерфейсу выполнен.")
  elseif msg == "options" or msg == "opt" or msg == "настройки" then
    if ns.ShowOptions then ns.ShowOptions() else print("|cff33ff99TauriRU|r: окно настроек не загружено.") end
  elseif msg == "off" then
    ns.paused = not ns.paused
    print("|cff33ff99TauriRU|r вмешательство в книги: " .. (ns.paused and "выключено" or "включено"))
  elseif msg == "page" then
    local f = _G.ItemTextFrame
    print("|cff33ff99TauriRU|r окно: shown=" .. tostring(f and f:IsShown())
      .. " GetText=" .. type(_G.ItemTextGetText)
      .. " page=" .. tostring(_G.ItemTextGetPage and _G.ItemTextGetPage())
      .. " readyHits=" .. tostring(_G.TauriRU_DB and _G.TauriRU_DB.readyHits))
    if not f then return end
    -- Кто из чего собран: путь от текстового виджета вверх и соседи внутри прокрутки.
    local pt = _G.ItemTextPageText
    local path = {}
    local cur = pt
    for i = 1, 5 do
      if not cur then break end
      path[#path + 1] = (cur.GetObjectType and cur:GetObjectType() or "?") .. ":" .. tostring(cur.GetName and cur:GetName())
      cur = cur.GetParent and cur:GetParent()
    end
    print("|cff33ff99TauriRU|r путь: " .. table.concat(path, " < "))
    local db = _G.TauriRU_DB or {}
    print("|cff33ff99TauriRU|r сырое: " .. tostring(db.hookRawHead))
    print("|cff33ff99TauriRU|r наш: " .. tostring(db.hookRuHead))
    local par = pt and pt.GetParent and pt:GetParent()
    if par then
      local kids = { par:GetChildren() }
      print("|cff33ff99TauriRU|r в родителе элементов: " .. #kids)
      for i = 1, #kids do
        local k = kids[i]
        local h = k.GetHeight and k:GetHeight() or 0
        if h and h > 30 then
          local v = "-"
          if k.GetText then
            local s0 = k:GetText()
            if type(s0) == "string" then v = #s0 .. ":" .. s0:sub(1, 25):gsub("[\r\n]", " ") end
          end
          print("|cff33ff99TauriRU|r  " .. tostring(k.GetName and k:GetName()) .. " " .. tostring(k.GetObjectType and k:GetObjectType()) .. " h=" .. h .. " t=" .. v)
        end
      end
    end
    local n = 0
    local function scan(r, depth)
      if not r or depth > 3 or n >= 12 then return end
      local t = r.GetObjectType and r:GetObjectType() or "?"
      local nm = (r.GetName and r:GetName()) or "-"
      local txt = "-"
      if t == "SimpleHTML" or t == "FontString" or t == "EditBox" then
        local v = r.GetText and r:GetText()
        txt = type(v) == "string" and (#v .. ":" .. v:sub(1, 30):gsub("[\r\n]", " ")) or "nil"
      end
      n = n + 1
      print(n .. " " .. depth .. " " .. t .. " " .. nm .. " h=" .. tostring(r.GetHeight and r:GetHeight() or "?") .. " t=" .. txt)
      local kids = { r:GetChildren() }
      for i = 1, #kids do scan(kids[i], depth + 1) end
      local regs = { r:GetRegions() }
      for i = 1, #regs do scan(regs[i], depth + 1) end
    end
    scan(f, 0)
  elseif msg == "report" then
    local rep = BuildReport()
    print("|cff33ff99TauriRU|r: отчёт записан: фреймов " .. rep.frameCount .. ", текстов " .. rep.textCount
      .. ", без перевода " .. rep.misses .. ". Сделайте /reload или выйдите из игры, чтобы сохранить.")
  else
    print("|cff33ff99TauriRU|r: строк в словаре " .. entryCount .. ". /tauriru options — настройки блоков, /tauriru scan — экран, /tauriru report — отчёт в лог, /tauriru page — окно книги, /tauriru off — пауза книг.")
  end
end
