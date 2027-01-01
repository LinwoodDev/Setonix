--!nolint UnknownGlobal

local OpenRummy = {}
local copy = Setonix.collections.copy
local jokers = {["joker-red"] = true, ["joker-black"] = true, ["joker-mixed"] = true}

local function labels(cards)
  local names = {}
  for _, card in ipairs(cards) do table.insert(names, Cards.label(card) or "Joker") end
  return table.concat(names, " ")
end

local function value(card, german)
  if jokers[card] then return 20 end
  local rank = Cards.rank(card)
  return german and rank == 1 and 11 or math.min(rank, 10)
end

-- Return the public order and the opening value. A joker fills a gap or
-- takes the higher end when both ends are possible. No wrap from king to two.
local function meld(cards, german)
  if #cards < 3 or #cards > 13 then return nil end
  local natural, wild, seen = {}, nil, {}
  for _, card in ipairs(cards) do
    if seen[card] then return nil end
    seen[card] = true
    if jokers[card] then
      if wild or not german then return nil end
      wild = card
    else
      table.insert(natural, card)
    end
  end
  local first = natural[1]
  local sameRank, sameSuit = true, true
  for _, card in ipairs(natural) do
    if Cards.rank(card) ~= Cards.rank(first) then sameRank = false end
    if Cards.suit(card) ~= Cards.suit(first) then sameSuit = false end
  end
  if sameRank and #cards <= 4 then
    if wild then table.insert(natural, wild) end
    return natural, value(first, german) * #cards
  end
  if not sameSuit then return nil end
  local ranks, low = {}, 14
  for _, card in ipairs(natural) do
    local rank = Cards.rank(card)
    ranks[rank], low = card, math.min(low, rank)
  end
  local function run(start)
    local ordered, points, spare = {}, 0, wild
    for rank = start, start + #cards - 1 do
      local card = ranks[rank]
      if not card then
        if not spare then return nil end
        card, spare = spare, nil
      end
      table.insert(ordered, card)
      points += rank == 14 and 11 or math.min(rank, 10)
    end
    return ordered, points
  end
  if german and ranks[1] then
    ranks[14] = ranks[1]
    local high, points = run(15 - #cards)
    if high then return high, points end
    ranks[14] = nil
  end
  return run(math.min(low, (german and 15 or 14) - #cards))
end

local function extend(group, card, german)
  local more = copy(group)
  table.insert(more, card)
  return meld(more, german)
end

function OpenRummy.deal(deck, german)
  if german then
    for i = 1, 52 do table.insert(deck, deck[i]) end
    for joker in pairs(jokers) do
      table.insert(deck, joker)
      table.insert(deck, joker)
    end
    deck = Setonix.collections.shuffle(deck)
  end
  local hand, bot = copy(), copy()
  for _ = 1, german and 13 or 10 do
    table.insert(hand, table.remove(deck))
    table.insert(bot, table.remove(deck))
  end
  table.sort(hand, function(a, b)
    if Cards.suit(a) == Cards.suit(b) then return (Cards.rank(a) or 0) < (Cards.rank(b) or 0) end
    return (Cards.suit(a) or "joker") < (Cards.suit(b) or "joker")
  end)
  return {
    stock = deck, discard = copy({table.remove(deck)}), hand = hand, bot = bot,
    opened = not german, botOpened = not german, groups = copy(),
    drawn = false, picked = copy(), staged = copy(),
  }
end

local function cardsAt(hand, indices)
  local cards = {}
  for _, i in ipairs(indices) do table.insert(cards, hand[i]) end
  return cards
end

function OpenRummy.valid(s, german)
  local hand, other, opened = s.hand, s.bot, s.opened
  if s.actor == 2 then hand, other, opened = s.bot, s.hand, s.botOpened end
  local counts, total = {}, 0
  local function pile(cards, limit)
    if type(cards) ~= "table" or #cards > limit then return false end
    for _, card in ipairs(cards) do
      if not Cards.isCard(card) and not (german and jokers[card]) then return false end
      counts[card] = (counts[card] or 0) + 1
      if counts[card] > (german and 2 or 1) then return false end
      total += 1
    end
    return true
  end
  if type(s.drawn) ~= "boolean" or type(s.opened) ~= "boolean" or type(s.botOpened) ~= "boolean"
    or not pile(hand, german and 14 or 11) or not pile(other, german and 13 or 10)
    or not pile(s.stock, german and 83 or 31) or not pile(s.discard, 110)
    or type(s.groups) ~= "table" or type(s.picked) ~= "table" or type(s.staged) ~= "table"
    or not s.drawn and (s.taken or #s.picked > 0 or #s.staged > 0 or #s.discard == 0 and #other > 0)
    or opened and #s.staged > 0 then return false end
  for _, group in ipairs(s.groups) do
    if not pile(group, 13) or not meld(group, german) then return false end
  end
  local selected = {}
  local function choose(indices)
    if type(indices) ~= "table" then return false end
    for _, i in ipairs(indices) do
      if not hand[i] or selected[i] then return false end
      selected[i] = true
    end
    return true
  end
  for _, indices in ipairs(s.staged) do
    if not choose(indices) or not meld(cardsAt(hand, indices), german) then return false end
  end
  return choose(s.picked) and total == (german and 110 or 52)
end

-- Greedy opponent. Build the most valuable triple, extend it and repeat.
-- Only expose an opening once all its groups together reach the minimum.
local function bestTriple(hand, german)
  local best, score = nil, 0
  for i = 1, #hand - 2 do
    for j = i + 1, #hand - 1 do
      for k = j + 1, #hand do
        local group, points = meld({hand[i], hand[j], hand[k]}, german)
        if group and points > score then best, score = group, points end
      end
    end
  end
  return best
end

local function layOff(hand, groups, german)
  local changed = true
  while changed and #hand > (german and 1 or 0) do
    changed = false
    for index, group in ipairs(groups) do
      for i, card in ipairs(hand) do
        local longer = extend(group, card, german)
        if longer then
          table.remove(hand, i)
          groups[index], changed = longer, true
          break
        end
      end
      if changed then break end
    end
  end
end

local function plan(s, card, german)
  local hand, groups, added = copy(s.bot), copy(s.groups), {}
  table.insert(hand, card)
  while #hand >= (german and 4 or 3) do
    local group = bestTriple(hand, german)
    if not group then break end
    for _, used in ipairs(group) do table.remove(hand, table.find(hand, used)) end
    table.insert(added, group)
    layOff(hand, added, german)
  end
  local score = 0
  for _, group in ipairs(added) do
    local _, points = meld(group, german)
    score += points
    table.insert(groups, group)
  end
  if not s.botOpened and score < 40 then
    hand = copy(s.bot)
    table.insert(hand, card)
    return hand, s.groups, false
  end
  layOff(hand, groups, german)
  return hand, groups, true
end

local function reply(s, german)
  local top = s.discard[#s.discard]
  local hand, groups, opened = plan(s, top, german)
  -- The computer takes a discard only if it can play it this turn.
  if not table.find(hand, top) then
    table.remove(s.discard)
  else
    hand, groups, opened = plan(s, table.remove(s.stock), german)
  end
  s.bot, s.groups, s.botOpened = hand, groups, opened
  if #hand == 0 then return end
  local drop, best = 1, -math.huge
  for i, card in ipairs(hand) do
    local score = jokers[card] and -100 or value(card, german)
    for j, other in ipairs(hand) do
      if i ~= j and not jokers[card] and not jokers[other] and card ~= other
        and (Cards.rank(card) == Cards.rank(other)
          or Cards.suit(card) == Cards.suit(other) and math.abs(Cards.rank(card) - Cards.rank(other)) <= 2) then
        score -= 8
      end
    end
    if score > best then best, drop = score, i end
  end
  table.insert(s.discard, table.remove(hand, drop))
end

local function clear(s)
  s.picked, s.staged = copy(), copy()
end

local function finish(s, b, german)
  local function points(hand)
    local total = 0
    for _, card in ipairs(hand) do total += value(card, german) end
    return total
  end
  local you, them = points(s.hand), points(s.bot)
  if b.viewer == 2 then you, them = them, you end
  local opponent = Cards.human(2) and "Opponent" or "Computer"
  local winner = you == them and "Tie." or (you < them and "You win!" or (opponent .. " wins."))
  b.finish(winner .. " Hand penalties · You " .. you .. " · " .. opponent .. " " .. them, you < them, you)
end

function OpenRummy.view(s, b, german)
  local seat = s.actor or 1
  b.turn(seat)
  local hand, other, opened = s.hand, s.bot, s.opened
  if b.viewer == 2 then hand, other, opened = s.bot, s.hand, s.botOpened end
  local active = b.viewer == seat
  local top = s.discard[#s.discard]
  b.card(0, 0, #s.stock > 0)
  b.card(2, 0, top)
  b.card(6, 0, #other > 0)
  local used, pending, total = {}, {}, 0
  for _, indices in ipairs(active and s.staged or {}) do
    local group, points = meld(cardsAt(hand, indices), german)
    table.insert(pending, group)
    total += points
    for _, i in ipairs(indices) do used[i] = true end
  end
  for i, card in ipairs(hand) do
    local x, y = (i - 1) % 7, 1 + math.floor((i - 1) / 7)
    b.card(x, y, card)
    if used[i] then
      b.mark(x, y, "move")
    elseif active and s.drawn then
      local at = table.find(s.picked, i)
      if at then b.mark(x, y, "selection") end
      b.tap(x, y, function()
        if at then table.remove(s.picked, at) else table.insert(s.picked, i) end
      end)
    end
  end
  local opponent = Cards.human(2) and "Opponent" or "Computer"
  b.status("You " .. #hand .. " · " .. opponent .. " " .. #other .. " · Stock " .. #s.stock)
  local rows = {}
  for i, group in ipairs(s.groups) do table.insert(rows, i .. ". " .. labels(group)) end
  if #rows > 0 then b.status("**Table**\n\n" .. table.concat(rows, "\n")) end
  if #hand == 0 or #other == 0 or #s.stock == 0 and not s.drawn then
    finish(s, b, german)
    return
  end
  if not active then return end
  if not s.drawn then
    for _, x in ipairs({0, 2}) do
      local function draw()
        s.drawn, s.taken = true, x == 2
        table.insert(hand, table.remove(s.taken and s.discard or s.stock))
      end
      b.tap(x, 0, draw)
      b.mark(x, 0, "move")
      b.action(x == 0 and "draw" or "take", x == 0 and "Draw" or ("Take " .. labels({top})), draw)
    end
    b.status("Draw from the stock or take the top discard.")
  else
    b.status("Tap cards to select or release them. Choose one to discard or add to a meld.")
    if not opened then b.status("**Opening · " .. total .. " / 40**") end
    local cards = cardsAt(hand, s.picked)
    local index = s.picked[1]
    if #cards == 1 and #pending == 0 and not (s.taken and index == #hand) then
      b.action("discard", "Discard " .. labels(cards), function()
        table.insert(s.discard, table.remove(hand, index))
        s.taken, s.drawn = nil, false
        clear(s)
        if #hand > 0 and #s.stock > 0 then
          if Cards.human(2) then s.actor = 3 - seat else reply(s, german) end
        end
      end)
    end
    -- Keep pending sets in the hand until the complete opening is legal.
    -- A card taken from the discard cannot be the only remaining discard.
    for _, i in ipairs(s.picked) do used[i] = true end
    local canPlay = not german and #cards == #hand
    for i = 1, #hand do
      if not used[i] and (not s.taken or i < #hand) then canPlay = true end
    end
    local function removeSelected()
      if used[#hand] then s.taken = nil end
      for i = #hand, 1, -1 do if used[i] then table.remove(hand, i) end end
      clear(s)
    end
    local group, points = meld(cards, german)
    if group and canPlay then
      local ready = opened or total + points >= 40
      local button = opened and "Meld" or ((ready and "Open " or "Set aside ") .. (total + points))
      b.action("meld", button, function()
        if ready then
          for _, part in ipairs(pending) do table.insert(s.groups, part) end
          table.insert(s.groups, group)
          if seat == 1 then s.opened = true else s.botOpened = true end
          removeSelected()
        else
          table.insert(s.staged, s.picked)
          s.picked = copy()
        end
      end)
    elseif #cards == 1 and opened and canPlay then
      for i, target in ipairs(s.groups) do
        local longer = extend(target, cards[1], german)
        if longer then
          b.action("add_" .. i, "Add to " .. labels(target), function()
            s.groups[i] = longer
            removeSelected()
          end)
        end
      end
    end
    if #pending + #cards > 0 then b.action("clear", "Clear", function() clear(s) end) end
  end
end

function OpenRummy.rules(german)
  local special = german and "Two decks, six jokers, 13 cards each. Open with 40 points across one or more melds. "
    .. "Set aside smaller melds together. Clear cancels the selection. Open before extending table melds. "
    .. "Aces count 11, or 1 below a two. One joker per meld can shift within it. In hand it costs 20. Save a final discard."
    or "One deck, 10 cards each. Aces are low and count 1. You can finish by melding, adding or discarding."
  return special .. " Draw, then play any number of sets of equal rank in different suits or runs in one suit. "
    .. "Each needs at least three cards. Either player may extend a meld. Discard to end your turn. "
    .. "Keep or play any discard you took. Empty your hand first or have fewer points when stock runs out. Face cards count 10."
end
