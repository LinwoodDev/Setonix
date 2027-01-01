--!nolint UnknownGlobal

local PokerHands = {
  names = {"High card", "One pair", "Two pairs", "Three of a kind", "Straight",
    "Flush", "Full house", "Four of a kind", "Straight flush", "Royal flush"},
}

function PokerHands.rank(card)
  local rank = Cards.rank(card)
  return rank == 1 and 14 or rank
end

-- A category followed by five base-15 digits compares as a single number.
-- Grouping by multiplicity first puts pairs, trips etc. ahead of kickers.
function PokerHands.five(hand)
  local counts, flush = table.create(14, 0), true
  for i = 1, 5 do
    local card = hand[i]
    if not card then return nil end
    local rank = PokerHands.rank(card)
    counts[rank] += 1
    if Cards.suit(card) ~= Cards.suit(hand[1]) then flush = false end
  end
  local values = {}
  for count = 4, 1, -1 do
    for rank = 14, 2, -1 do
      if counts[rank] == count then table.insert(values, rank) end
    end
  end
  local first, second = counts[values[1]], counts[values[2]]
  local category = 1
  if #values == 5 then
    local wheel = values[1] == 14 and values[2] == 5
    if wheel or values[1] - values[5] == 4 then
      values = {wheel and 5 or values[1]}
      category = flush and (values[1] == 14 and 10 or 9) or 5
    elseif flush then
      category = 6
    end
  elseif first == 4 then
    category = 8
  elseif first == 3 then
    category = second == 2 and 7 or 4
  else
    category = second == 2 and 3 or 2
  end
  local score = category
  for i = 1, 5 do score = score * 15 + (values[i] or 0) end
  return score, category
end

-- Enumerate each legal hand once. Omaha must take two private cards first.
function PokerHands.best(hole, board, omaha)
  local cards, hand = {}, {}
  for _, card in ipairs(hole) do table.insert(cards, card) end
  for _, card in ipairs(board) do table.insert(cards, card) end
  local best = 0
  local category, selected
  local function choose(start)
    if #hand == 5 then
      local score, kind = PokerHands.five(hand)
      if score > best then best, category, selected = score, kind, table.clone(hand) end
      return
    end
    local last = #cards - (4 - #hand)
    if omaha and #hand < 2 then
      last = #hole - (1 - #hand)
    elseif omaha and #hand == 2 then
      start = #hole + 1
    end
    for i = start, last do
      table.insert(hand, cards[i])
      choose(i + 1)
      table.remove(hand)
    end
  end
  choose(1)
  return best, category, selected
end
