--!nolint UnknownGlobal

-- Spider uses two decks. In the easier variants, substitute suits without
-- changing the number of copies of each rank.
local spiderSuits = {one = {"spade"}, two = {"spade", "heart"}, four = {"spade", "heart", "club", "diamond"}}

local function deal(deck, variant)
  local suits = spiderSuits[variant]
  local cards = {}
  for _, card in ipairs(deck) do
    if table.find(suits, Cards.suit(card)) then
      for _ = 1, 8 / #suits do table.insert(cards, card) end
    end
  end
  local s = {
    stock = Setonix.collections.shuffle(cards), columns = {}, hidden = {},
    complete = Setonix.collections.copy({}),
  }
  for x = 1, 10 do
    s.hidden[x] = x <= 4 and 5 or 4
    local pile = Setonix.collections.copy({})
    for _ = 1, s.hidden[x] + 1 do table.insert(pile, table.remove(s.stock)) end
    s.columns[x] = pile
  end
  return s
end

local function valid(s, variant)
  if type(s.columns) ~= "table" or #s.columns ~= 10
    or type(s.hidden) ~= "table" or #s.hidden ~= 10
    or type(s.stock) ~= "table" or #s.stock > 50 or #s.stock % 10 ~= 0
    or type(s.complete) ~= "table" or #s.complete > 8 then return false end
  local suits, counts, total = spiderSuits[variant], {}, 0
  local function count(suit, rank)
    if not table.find(suits, suit) then return false end
    local key = suit .. rank
    counts[key] = (counts[key] or 0) + 1
    total += 1
    return counts[key] <= 8 / #suits
  end
  for _, suit in ipairs(s.complete) do
    for rank = 1, 13 do if not count(suit, rank) then return false end end
  end
  local function pileValid(pile)
    if type(pile) ~= "table" or #pile > 104 then return false end
    for _, card in ipairs(pile) do
      if not Cards.isCard(card) or not count(Cards.suit(card), Cards.rank(card)) then return false end
    end
    return true
  end
  for i = 1, 10 do
    local n, pile = s.hidden[i], s.columns[i]
    if not pileValid(pile) or type(n) ~= "number" or n % 1 ~= 0 or n < 0 or n > (i <= 4 and 5 or 4)
      or n > math.max(#pile - 1, 0) then return false end
  end
  return pileValid(s.stock) and total == 104
end

local function continues(lower, higher)
  return Cards.suit(lower) == Cards.suit(higher) and Cards.rank(lower) + 1 == Cards.rank(higher)
end

local function expose(s, i)
  local pile = s.columns[i]
  while #pile - s.hidden[i] >= 13 and Cards.rank(pile[#pile]) == 1 do
    for j = #pile, #pile - 11, -1 do
      if not continues(pile[j], pile[j - 1]) then return end
    end
    table.insert(s.complete, Cards.suit(pile[#pile]))
    for _ = 1, 13 do table.remove(pile) end
  end
  if #pile > 0 and s.hidden[i] == #pile then s.hidden[i] -= 1 end
end

local function view(s, b)
  for i, suit in ipairs(s.complete) do b.card(i + 1, 0, suit .. "-king") end
  b.status("**" .. #s.complete .. " of 8 runs** · " .. (#s.stock / 10) .. " deals left")
  if #s.complete == 8 then
    b.finish("All eight runs complete. You win!", true)
    return
  end
  local playable, full = false, true
  for _, pile in ipairs(s.columns) do if #pile == 0 then full = false end end
  if #s.stock > 0 then
    b.card(0, 0, true)
    if full then
      local function draw()
        for i, pile in ipairs(s.columns) do
          table.insert(pile, table.remove(s.stock))
          expose(s, i)
        end
      end
      playable = true
      b.tap(0, 0, draw)
      b.action("draw", "Deal row", draw)
    else
      b.status("Fill the empty columns before dealing.")
    end
  end
  Patience.columns(s, b)
  for i, pile in ipairs(s.columns) do
    for j = #pile, s.hidden[i] + 1, -1 do
      if j < #pile and not continues(pile[j + 1], pile[j]) then break end
      for k, target in ipairs(s.columns) do
        if k == i then continue end
        if #target > 0 and Cards.rank(target[#target]) ~= Cards.rank(pile[j]) + 1 then continue end
        if j > 1 or #target > 0 then playable = true end
        b.move(i - 1, j, k - 1, math.max(1, #target), function()
          for _ = j, #pile do table.insert(target, table.remove(pile, j)) end
          expose(s, i)
          expose(s, k)
        end)
      end
    end
  end
  if not playable then b.finish("No moves left. Try a new deal.", false) end
end

Cards.play({
  title = "Spider", width = 10, height = 105, undo = true,
  stacks = {
    type = "StackedCellMergeStrategy", visiblePercentage = 46,
    firstRow = 1, lastRow = 104,
  },
  variants = {{id = "one", label = "One suit"}, {id = "two", label = "Two suits"}, {id = "four", label = "Four suits"}},
  rules = "Build down one rank at a time in any suit. Drag a card or tap it and its destination. "
    .. "A descending run moves together only when it shares a suit. Any card or movable run can start an empty column. "
    .. "Complete a suited run from king to ace to remove it. Clear eight runs to win.\n\n"
    .. "Tap the stock to deal one card to each column. Fill all spaces first.",
  deal = deal, valid = valid, view = view,
})
