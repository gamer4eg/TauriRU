-- Ручные исправления локализации от 20.12.2026 (багрепорты ПК3).
local ADDON, ns = ...

-- Составные строки трекера/подсказок: Driftwood -> Плавник / плавника.
ns.AddTerm("Driftwood", "Плавник", "плавника")
ns.Add("Collect 2 Driftwood", "Соберите 2 плавника", "quests")
ns.Add("Соберите 2 Driftwood", "Соберите 2 плавника", "quests")

-- Диалог Талисры (первая чародейка), квест «Друзья извне».
local THALYSSRA_1 = "<Thalyssra brings a hand to her gaunt cheek.>"
local THALYSSRA_2 = "My body has deteriorated so quickly..."
local THALYSSRA_3 = "It seems we Nightborne live each day upon the razor's edge."
local THALYSSRA_1_RU = "<Талисра подносит руку к своей впалой щеке.>"
local THALYSSRA_2_RU = "Мое тело так быстро увядает..."
local THALYSSRA_3_RU = "Похоже, мы, ночнорожденные, каждый день живем на лезвии бритвы."
ns.Add(THALYSSRA_1, THALYSSRA_1_RU, "gossip")
ns.Add(THALYSSRA_2, THALYSSRA_2_RU, "gossip")
ns.Add(THALYSSRA_3, THALYSSRA_3_RU, "gossip")
ns.Add(THALYSSRA_1 .. " " .. THALYSSRA_2 .. " " .. THALYSSRA_3,
    THALYSSRA_1_RU .. " " .. THALYSSRA_2_RU .. " " .. THALYSSRA_3_RU, "gossip")

-- Текст задания «Друзья извне».
ns.Add("Vanthir is a very pleasant fellow.", "Вантир — очень приятный малый.", "quests")

-- Завершение задания «Отчаянное путешествие» (Асторил).
local ASTORIL_1 = "Excellent. Your part here is done."
local ASTORIL_2 = "Rest assured knowing that you have done me a great service."
local ASTORIL_3 = "Here, take this payment. It is a small token for your service."
local ASTORIL_1_RU = "Превосходно. Твоя часть работы здесь выполнена."
local ASTORIL_2_RU = "Можешь не сомневаться: ты оказал мне огромную услугу."
local ASTORIL_3_RU = "Вот, возьми эту плату. Это небольшая награда за твои труды."
ns.Add(ASTORIL_1, ASTORIL_1_RU, "quests")
ns.Add(ASTORIL_2, ASTORIL_2_RU, "quests")
ns.Add(ASTORIL_3, ASTORIL_3_RU, "quests")
ns.Add(ASTORIL_1 .. " " .. ASTORIL_2 .. " " .. ASTORIL_3,
    ASTORIL_1_RU .. " " .. ASTORIL_2_RU .. " " .. ASTORIL_3_RU, "quests")
