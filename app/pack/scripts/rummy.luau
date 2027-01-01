--!nolint UnknownGlobal

local function sortHand(hand)
  table.sort(hand, function(a, b)
    if Cards.suit(a) == Cards.suit(b) then return Cards.rank(a) < Cards.rank(b) end
    return Cards.suit(a) < Cards.suit(b)
  end)
end

local function deal(deck)
  local hand, bot = {}, {}
  for _ = 1, 10 do
    table.insert(hand, table.remove(deck))
    table.insert(bot, table.remove(deck))
  end
  sortHand(hand)
  return {hand = hand, bot = bot, stock = deck, discard = Setonix.collections.copy({table.remove(deck)}), first = true}
end

-- A bit represents one card. Enumerate every set and run, including shorter
-- ones that free a card for an overlapping meld. Aces only start runs.
local function melds(hand, exposed)
  local masks, suits, ranks = {}, {}, {}
  for i, card in ipairs(hand) do
    local suit, rank, bit = Cards.suit(card), Cards.rank(card), 2 ^ (i - 1)
    suits[suit] = suits[suit] or {}
    suits[suit][rank] = bit
    ranks[rank] = ranks[rank] or {}
    table.insert(ranks[rank], bit)
  end
  for _, bits in pairs(ranks) do
    if #bits >= 3 then
      local mask = bits[1] + bits[2] + bits[3] + (bits[4] or 0)
      table.insert(masks, mask)
      if #bits == 4 then
        for _, bit in ipairs(bits) do table.insert(masks, mask - bit) end
      end
    end
  end
  local function extend(row, start, step, minimum)
    local mask, rank = 0, start
    while row and row[rank] do
      mask += row[rank]
      rank += step
      if math.abs(rank - start) >= minimum then table.insert(masks, mask) end
    end
  end
  for _, row in pairs(suits) do
    for start = 1, 11 do extend(row, start, 1, 3) end
  end
  -- The defender may extend both ends of a run, or complete a three-card
  -- set. Include these choices in the same search as the defender's melds.
  for _, group in ipairs(exposed or {}) do
    local low, high = Cards.rank(group[1]), Cards.rank(group[#group])
    if low == high then
      if ranks[low] then table.insert(masks, ranks[low][1]) end
    else
      local row = suits[Cards.suit(group[1])]
      extend(row, low - 1, -1, 1)
      extend(row, high + 1, 1, 1)
    end
  end
  return masks
end

-- Solve all possible discards against one memoized table. Taking a meld
-- removes its cards from consideration, so no card can score twice.
local function solver(hand, exposed)
  local masks = melds(hand, exposed)
  local costs, picks = {}, {}
  local function cost(available)
    if costs[available] then return costs[available] end
    local best = 0
    for i, card in ipairs(hand) do
      if bit32.btest(available, 2 ^ (i - 1)) then best += math.min(10, Cards.rank(card)) end
    end
    for _, mask in ipairs(masks) do
      if bit32.band(available, mask) == mask then
        local remaining = cost(available - mask)
        if remaining < best then best, picks[available] = remaining, mask end
      end
    end
    costs[available] = best
    return best
  end
  return function(discard, scoreOnly)
    local mask = 2 ^ #hand - 1 - (discard and 2 ^ (discard - 1) or 0)
    local points = cost(mask)
    if scoreOnly then return points end
    local groups = {}
    while picks[mask] do
      local group = {}
      for i, card in ipairs(hand) do
        if bit32.btest(picks[mask], 2 ^ (i - 1)) then table.insert(group, card) end
      end
      sortHand(group)
      table.insert(groups, group)
      mask -= picks[mask]
    end
    return points, groups
  end
end

local function handFor(s, seat)
  return seat == 2 and s.bot or s.hand
end

local function valid(s)
  local hand = handFor(s, s.actor)
  local other = handFor(s, 3 - (s.actor or 1))
  local seen = {}
  if not Cards.isPile(s.stock, 31, seen) or #s.stock < 2
    or not Cards.isPile(hand, 11, seen) or #hand < 10
    or not Cards.isPile(other, 10, seen) or #other ~= 10
    or not Cards.isPile(s.discard, 30, seen)
    or #s.hand + #s.bot + #s.stock + #s.discard ~= 52 then return false end
  if s.first and (#hand ~= 10 or #s.stock ~= 31 or s.knocker) then return false end
  if s.fromDiscard and #hand ~= 11 or #s.discard == 0 and not s.fromDiscard then return false end
  if s.selected and (#hand ~= 11 or not hand[s.selected]
    or s.selected == 11 and s.fromDiscard) then return false end
  if s.knocker then
    return #hand == 10 and (s.knocker == "you" or s.knocker == "bot")
      and solver(s.knocker == "you" and s.hand or s.bot)() <= 10
  end
  return true
end

local function draw(s, fromDiscard)
  s.first, s.fromDiscard = false, fromDiscard
  table.insert(handFor(s, s.actor), table.remove(fromDiscard and s.discard or s.stock))
end

local function bestDiscard(hand, limit)
  local score, index, minimum = solver(hand), nil, math.huge
  for i = 1, limit do
    local total = score(i, true)
    if total < minimum then index, minimum = i, total end
  end
  return index, minimum
end

-- The computer considers only its own cards and the top discard. It takes
-- that card only if its deadwood improves, so play cannot cycle indefinitely.
local function computerTurn(s)
  local before = solver(s.bot)()
  table.insert(s.bot, s.discard[#s.discard])
  local index, score = bestDiscard(s.bot, 10)
  s.botTook = score < before
  if s.botTook then
    table.remove(s.discard)
  elseif s.first then
    table.remove(s.bot)
    draw(s, false)
    return
  else
    s.bot[11] = table.remove(s.stock)
    index, score = bestDiscard(s.bot, 11)
  end
  s.first = false
  table.insert(s.discard, table.remove(s.bot, index))
  if score <= 10 then s.knocker = "bot" end
end

local function discard(s, knock)
  local hand = handFor(s, s.actor)
  table.insert(s.discard, table.remove(hand, s.selected))
  s.selected, s.fromDiscard = nil, nil
  sortHand(hand)
  if knock then
    s.knocker = s.actor == 2 and "bot" or "you"
  elseif #s.stock > 2 then
    if Cards.human(2) then s.actor = 3 - (s.actor or 1) else computerTurn(s) end
  end
end

local function labels(cards)
  local names = {}
  for _, card in ipairs(cards) do table.insert(names, Cards.label(card)) end
  return table.concat(names, " ")
end

local function settle(s, b)
  local player = s.knocker == "you"
  local score, groups = solver(player and s.hand or s.bot)()
  local other = solver(player and s.bot or s.hand, score > 0 and groups or nil)()
  local bonus, reason = 0, "Knock"
  if score == 0 then
    bonus, reason = 25, "Gin"
  elseif other <= score then
    bonus, reason, player = 25, "Undercut", not player
  end
  local opponent = Cards.human(2) and "Opponent" or "Computer"
  local knocked = (s.knocker == "you") == (b.viewer == 1)
  b.status((knocked and "You knocked." or (opponent .. " knocked."))
    .. " Deadwood · You " .. (knocked and score or other)
    .. " · " .. opponent .. " " .. (knocked and other or score))
  if not Cards.human(2) then b.status("Computer hand · " .. labels(s.bot)) end
  local won = player == (b.viewer == 1)
  b.finish(reason .. " · " .. (won and "You win " or (opponent .. " wins ")) .. (bonus + math.abs(score - other)) .. " points.", won, won and bonus + math.abs(score - other) or 0)
end

local function view(s, b)
  local seat = s.actor or 1
  b.turn(seat)
  local hand = handFor(s, b.viewer)
  local selected = b.viewer == seat and s.selected or nil
  local opponent = Cards.human(2) and "your opponent" or "the computer"
  local top = s.discard[#s.discard]
  b.card(0, 0, true)
  b.card(2, 0, top)
  b.card(6, 0, true)
  local points, groups = solver(hand)(selected)
  local joined = {}
  for _, group in ipairs(groups) do
    for _, card in ipairs(group) do joined[card] = true end
  end
  for i, card in ipairs(hand) do
    local x, y = (i - 1) % 7, 1 + math.floor((i - 1) / 7)
    b.card(x, y, card)
    if i == selected then b.mark(x, y, "selection")
    elseif joined[card] then b.mark(x, y, "move") end
    if b.viewer == seat and #hand == 11 and not (i == 11 and s.fromDiscard) then
      b.tap(x, y, function() s.selected = selected ~= i and i or nil end)
    end
  end
  if s.knocker then return settle(s, b) end
  if #s.stock == 2 and #handFor(s, seat) == 10 then return b.finish("Two cards left in stock. No score.") end
  b.status((selected and "After discard" or "Your hand") .. " · **" .. points .. " deadwood** · Stock " .. #s.stock)
  if b.viewer ~= seat then return end
  if #hand == 10 then
    local function take() draw(s, true) end
    b.tap(2, 0, take)
    b.mark(2, 0, "move")
    b.action("take", "Take " .. Cards.label(top), take)
    if s.first then
      b.status("Take the upcard or pass to " .. opponent .. ". If both pass, the first player draws from stock.")
      b.action("pass", "Pass", function()
        if not Cards.human(2) then
          computerTurn(s)
        elseif seat == 1 then
          s.actor = 2
        else
          s.actor = 1
          draw(s, false)
        end
      end)
    else
      if not Cards.human(2) then
        b.status("Computer drew from " .. (s.botTook and "the discard" or "stock") .. " and discarded " .. Cards.label(top) .. ".")
      end
      b.tap(0, 0, function() draw(s, false) end)
      b.mark(0, 0, "move")
      b.action("draw", "Draw", function() draw(s, false) end)
    end
  elseif selected then
    local function drop() discard(s, false) end
    b.action("discard", "Discard " .. Cards.label(hand[selected]), drop)
    b.tap(2, 0, drop)
    if points <= 10 then
      b.action("knock", points == 0 and "Gin" or "Knock", function() discard(s, true) end)
    end
    b.status("Tap the selected card again to cancel or tap another card to change your discard.")
  else
    b.status("You drew " .. Cards.label(hand[11]) .. ". Tap a card to preview your discard."
      .. (s.fromDiscard and " Keep the card you just took." or ""))
  end
  return
end

local ginRules = "Play one deal. Draw from stock or take the discard, then discard a card. "
    .. "Green outlines show groups of equal ranks or runs in one suit, each at least three cards. "
    .. "Aces are low. Unmatched cards count as deadwood, with face cards worth 10. "
    .. "Knock with 10 or less to score the difference. Your opponent may extend your melds. "
    .. "If they tie or beat you, they score the difference plus 25 for an undercut. "
    .. "Zero deadwood gives gin, a 25-point bonus and no extensions. Two stock cards left after a regular discard end the deal unscored."

Cards.play({
  title = "Rummy", width = 7, height = 3, seats = 2,
  variants = {
    {id = "classic", label = "Classic Rummy"},
    {id = "romme", label = "Rommé 40"},
    {id = "gin", label = "Gin Rummy"},
  },
  deal = function(deck, variant)
    if variant == "gin" then return deal(deck) end
    return OpenRummy.deal(deck, variant == "romme")
  end,
  valid = function(s, variant)
    if not Cards.human(s.actor or 1) then return false end
    if variant == "gin" then return valid(s) end
    return OpenRummy.valid(s, variant == "romme")
  end,
  view = function(s, b, variant)
    if variant == "gin" then return view(s, b) end
    return OpenRummy.view(s, b, variant == "romme")
  end,
  rules = function(variant)
    if variant == "gin" then return ginRules end
    return OpenRummy.rules(variant == "romme")
  end,
})
