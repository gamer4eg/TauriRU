-- TauriRU: берёт русский текст из данных самого клиента (DB2 ruRU) и подставляет его
-- вместо английских строк, которые присылает сервер.
local ADDON, ns = ...

local dict = {}
ns.dict = dict
local entryCount = 0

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
function ns.Load(blob)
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
            entryCount = entryCount + 1
            if #key > 200 then dict["\0" .. key:gsub("%s+", "")] = ru end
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
        entryCount = entryCount + 1
      end
    end
  end
end

function ns.Count()
  return entryCount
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
local function PlayerName()
  if type(_G.UnitName) ~= "function" then return nil end
  local ok, name = pcall(_G.UnitName, "player")
  if ok and type(name) == "string" and name ~= "" then return name end
  return nil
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

local function Lookup(text)
  local key, hit = Check(text)
  if hit then return key, hit end
  local canon = Canonical(text)
  if canon ~= text then
    key, hit = Check(canon)
    if hit then return key, hit end
  end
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
  if #text > 200 then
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
  if not hit then
    -- Сервер подставляет имя игрока вместо $N/$n. Пробуем найти строку в словаре
    -- с токеном; обычный поиск сам учтёт переносы, пробелы и длинный текст.
    local name = PlayerName()
    if name and #name >= 2 and text:find(name, 1, true) then
      local pat = EscapePattern(name)
      key, hit = Lookup((text:gsub(pat, "$N")))
      if not hit then key, hit = Lookup((text:gsub(pat, "$n"))) end
    end
  end
  if hit then ns.lastKey = key; return FormatOut(hit) end
  return nil
end

-- Обход видимых элементов интерфейса: всё, что совпало со словарём, показываем по-русски.
local function walk(region, depth)
  if not region or depth > 14 then return end
  -- pcall: у защищённых рамок (нитры, юнитфреймы) клиент отвечает ошибкой
  -- "Attempt to access forbidden object from code tainted by an AddOn".
  local seen, shown = pcall(region.IsShown, region)
  if not seen or not shown then return end

  local objType = region.GetObjectType and region:GetObjectType()

  -- Поля ввода чата и макросов не трогаем: иначе ломаются команды.
  -- Но длинный текст в EditBox — это книга или сводка, её переводим.
  if objType == "EditBox" then
    local nm = region.GetName and region:GetName()
    local txt = region.GetText and region:GetText()
    if txt and #txt > 40 and not (nm and (nm:find("Chat") or nm:find("Macro") or nm:find("Search"))) then
      local ru = ns.Translate(txt)
      if ru then region:SetText(ru) end
    end
    return
  end
  local name = region.GetName and region:GetName()
  if name and name:find("EditBox") then return end

  -- Книги и таблички рисует SimpleHTML: он разбирает HTML на части и держит текст сам.
  if objType == "SimpleHTML" then
    local txt = region.GetText and region:GetText()
    if txt then
      local ru = ns.Translate(txt)
      if ru then region:SetText(ru) end
    end
    if region.GetRegions then
      local parts = { region:GetRegions() }
      for i = 1, #parts do walk(parts[i], depth + 1) end
    end
    return
  end

  -- Обёрнутые Hyperlinks внутри SimpleHTML приходят кусками — ищем перевод по обрезке.
  if objType == "FontString" then
    local txt = region.GetText and region:GetText()
    if txt then
      local ru = ns.Translate(txt)
      if ru then region:SetText(ru) end
    end
    return
  end

  if region.GetChildren then
    local kids = { region:GetChildren() }
    for i = 1, #kids do walk(kids[i], depth + 1) end
    local regions = { region:GetRegions() }
    for i = 1, #regions do walk(regions[i], depth + 1) end
  end
end
ns.walk = walk

-- Только игровые окна с текстом, который приходит от сервера. Весь UIParent не обходим:
-- иначе под замену попадают названия аддонов, кнопки, чужие окна и служебный интерфейс.
local ROOTS = {
  "GameTooltip", "ItemRefTooltip", "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2",
  "ShoppingTooltip1", "ShoppingTooltip2", "FriendsTooltip",
  "QuestFrame", "QuestLogPopupDetailFrame", "QuestLogDetailFrame",
  "GossipFrame", "ItemTextFrame", "QuestChoiceFrame", "MailFrame",
}

local function Sweep()
  for i = 1, #ROOTS do
    local frame = _G[ROOTS[i]]
    if frame then walk(frame, 0) end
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

-- Итоговый вид страницы книги.
-- Короткие страницы — как в клиенте, полной разметкой.
-- Длинные (склеенные) — простая разметка: только <BR/>. Такой текст окно показывает всегда.
function ns.BookText(ru)
  return cleanWrapper(decodeBook(ru))
end

-- Книга: ставим перевод после клиента. Событие ITEM_TEXT_READY приходит при открытии
-- книги и при каждом перелистывании, и только в нём ItemTextGetText() отдаёт текст
-- страницы. Хук на OnEvent рамки идёт после клиентского обработчика, поэтому наш
-- русский текст остаётся последним, и клиент его уже не перекрывает.
-- Для склеенных страниц (номер 6 и дальше) ItemTextGetText() возвращает пусто —
-- там берём перевод из кеша по номеру страницы.
local function applyBookPage()
  local page = _G.ItemTextPageText
  if ns.paused or not page or type(_G.ItemTextGetText) ~= "function" then return end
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
}

-- Реплики NPC приходят строкой от сервера — переписываем их фильтром чата.
local CHAT_EVENTS = {
  "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER", "CHAT_MSG_MONSTER_SAY", "CHAT_MSG_MONSTER_YELL",
  "CHAT_MSG_MONSTER_WHISPER", "CHAT_MSG_MONSTER_EMOTE", "CHAT_MSG_RAID_BOSS_EMOTE", "CHAT_MSG_BOSS_EMOTE",
}

local function ChatFilter(_, _, msg, ...)
  local ru = ns.Translate(msg)
  if ru then return false, ru, ... end
  return false, msg, ...
end

driver:RegisterEvent("PLAYER_LOGIN")
for i = 1, #FRAME_EVENTS do driver:RegisterEvent(FRAME_EVENTS[i]) end

driver:SetScript("OnEvent", function(self, event)
  if event == "PLAYER_LOGIN" then
    CollectAddonTitles()
    for i = 1, #CHAT_EVENTS do
      ChatFrame_AddMessageEventFilter(CHAT_EVENTS[i], ChatFilter)
    end
    Schedule(1); Schedule(4)
    self:RegisterEvent("UPDATE_TOOLTIP")
    if type(_G.TauriRU_DB) ~= "table" then _G.TauriRU_DB = {} end
    _G.TauriRU_DB.count = entryCount
    _G.TauriRU_DB.version = "0.2.6"
    print("|cff33ff99TauriRU|r загружен: строк в словаре " .. entryCount .. ".")
    -- Книги: перевод ставим на ITEM_TEXT_READY, после клиентского обработчика.
    ns.HookBookReady()
    return
  end
  Schedule(0); Schedule(0.2); Schedule(0.7)
end)

SLASH_TAURIRU1 = "/tauriru"
SlashCmdList["TAURIRU"] = function(msg)
  if msg == "scan" then
    Sweep()
    print("|cff33ff99TauriRU|r: проход по интерфейсу выполнен.")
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
  else
    print("|cff33ff99TauriRU|r: строк в словаре " .. entryCount .. ". /tauriru scan — экран, /tauriru page — окно книги, /tauriru off — пауза.")
  end
end
