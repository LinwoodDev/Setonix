--!nolint UnknownGlobal

local Cards = {}
local deck, ranks, suits, labels = {}, {}, {}, {}
local symbols = {heart = "♥", diamond = "♦", club = "♣", spade = "♠"}
for _, suit in ipairs({"heart", "diamond", "club", "spade"}) do
  for i, name in ipairs({"ace", "2", "3", "4", "5", "6", "7", "8", "9", "10", "jack", "queen", "king"}) do
    local card = suit .. "-" .. name
    table.insert(deck, card)
    ranks[card], suits[card] = i, suit
    labels[card] = (tonumber(name) and name or string.upper(string.sub(name, 1, 1))) .. symbols[suit]
  end
end

function Cards.rank(card) return ranks[card] end
function Cards.suit(card) return suits[card] end
function Cards.label(card) return labels[card] end
function Cards.isCard(card) return ranks[card] ~= nil end
function Cards.deck() return Setonix.collections.shuffle(deck) end

function Cards.isPile(pile, limit, seen)
  if type(pile) ~= "table" or #pile > (limit or 52) then return false end
  seen = seen or {}
  for i, card in pairs(pile) do
    if type(i) ~= "number" or i < 1 or i > #pile or i % 1 ~= 0
      or not Cards.isCard(card) or seen[card] then return false end
    seen[card] = true
  end
  return true
end
