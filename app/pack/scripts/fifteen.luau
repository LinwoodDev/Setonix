--!nolint UnknownGlobal

-- A threatened number completes a three-card sum. Check all pairs, including
-- older cards in a hand of four or five.
local function completes(hand, card)
  for i = 1, #hand - 1 do
    for j = i + 1, #hand do
      if Cards.rank(hand[i]) + Cards.rank(hand[j]) + Cards.rank(card) == 15 then return true end
    end
  end
  return false
end

local function won(hand)
  if #hand < 3 then return false end
  local earlier = Setonix.collections.copy(hand)
  local last = table.remove(earlier)
  return completes(earlier, last)
end

local function choose(s)
  -- Win, block, then prioritize numbers in more possible sums.
  local best, score = nil, -1
  for i, card in ipairs(s.pool) do
    if card then
      if completes(s.bot, card) then return i end
      local n = Cards.rank(card)
      local priority = completes(s.hand, card) and 5 or n == 5 and 4 or n % 2 == 0 and 3 or 2
      if priority > score then best, score = i, priority end
    end
  end
  return best
end

-- Retain the original hand and bot keys for saved games. The second row
-- belongs to seat two regardless of who controls it.
local function take(s, i, seat)
  table.insert(seat == 1 and s.hand or s.bot, s.pool[i])
  s.pool[i] = false
  if not Cards.human(2) and not won(s.hand) then
    local nextCard = choose(s)
    if nextCard then
      table.insert(s.bot, s.pool[nextCard])
      s.pool[nextCard] = false
    end
  end
end

Cards.play({
  title = "Fifteen", width = 5, height = 5, seats = 2,
  rules = "Take turns choosing one card from the middle. Your cards go below, your opponent's above. "
    .. "The first to hold **three cards totaling 15** wins. Aces count as 1. Watch for pairs that your opponent can complete.",
  deal = function(deck)
    local pool = {}
    for _, card in ipairs(deck) do
      if Cards.rank(card) <= 9 and Cards.suit(card) == "heart" then table.insert(pool, card) end
    end
    return {pool = pool, hand = Setonix.collections.copy({}), bot = Setonix.collections.copy({})}
  end,
  valid = function(s)
    local seen = {}
    if not Cards.isPile(s.hand, 5, seen) or not Cards.isPile(s.bot, 4, seen)
      or type(s.pool) ~= "table" or #s.pool ~= 9 then return false end
    for _, card in ipairs(s.pool) do
      if card ~= false then
        if not Cards.isCard(card) or seen[card] then return false end
        seen[card] = true
      end
    end
    local count = 0
    for card in pairs(seen) do
      if Cards.rank(card) > 9 or Cards.suit(card) ~= "heart" then return false end
      count += 1
    end
    if count ~= 9 then return false end
    if #s.hand == #s.bot then return not won(s.hand) end
    return #s.hand == #s.bot + 1 and not won(s.bot) and (Cards.human(2) or won(s.hand) or #s.hand == 5)
  end,
  view = function(s, b)
    local mine, other = s.hand, s.bot
    if b.viewer == 2 then mine, other = other, mine end
    local seat = Cards.human(2) and #s.hand > #s.bot and not won(s.hand) and #s.hand < 5 and 2 or 1
    b.turn(seat)
    for i, card in ipairs(mine) do b.card(i - 1, 4, card) end
    for i, card in ipairs(other) do b.card(i - 1, 0, card) end
    if #other > 0 then b.mark(#other - 1, 0, "selection") end
    for i, card in ipairs(s.pool) do
      if card then
        local x, y = 1 + (i - 1) % 3, 1 + math.floor((i - 1) / 3)
        b.card(x, y, card)
        if seat == b.viewer then b.tap(x, y, function() take(s, i, seat) end) end
      end
    end
    if won(mine) then b.finish("You made 15!", true, 15)
    elseif won(other) then b.finish(Cards.human(2) and "Your opponent made 15." or "The computer made 15.", false)
    elseif #s.hand == 5 then b.finish("Draw. Neither hand makes 15.")
    elseif seat ~= b.viewer then b.status("Waiting for your opponent to choose a card.")
    else b.status("Tap a card in the middle to add it to your bottom row.") end
  end,
})
