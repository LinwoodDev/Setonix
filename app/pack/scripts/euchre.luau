--!nolint UnknownGlobal

local suits = {"heart", "diamond", "club", "spade"}
local names = {heart = "Hearts", diamond = "Diamonds", club = "Clubs", spade = "Spades"}
local mate = {heart = "diamond", diamond = "heart", club = "spade", spade = "club"}
local positions = {{3, 2}, {2, 1}, {3, 0}, {4, 1}}

local function team(seat) return seat % 2 == 1 and 1 or 2 end
local function dealer(s) return Tricks.seat(4, s.number - 1) end
local function resting(s) return s.alone and Tricks.seat(s.maker, 2) or nil end
local function size(s) return s.alone and 3 or 4 end

local function seatAt(s, offset)
  local seat = s.lead
  for _ = 1, offset do
    seat = Tricks.seat(seat, 1)
    if seat == resting(s) then seat = Tricks.seat(seat, 1) end
  end
  return seat
end

-- The left bower belongs to trump for leading, following and taking tricks.
local function suit(card, trump)
  if card == mate[trump] .. "-jack" then return trump end
  return Cards.suit(card)
end

local function strength(card, trump)
  if card == trump .. "-jack" then return 30 end
  if card == mate[trump] .. "-jack" then return 29 end
  return Tricks.rank(card) + (Cards.suit(card) == trump and 14 or 0)
end

local function follow(s, hand)
  if #s.trick == 0 then return nil end
  local led = suit(s.trick[1], s.trump)
  for _, card in ipairs(hand) do
    if suit(card, s.trump) == led then return led end
  end
  return nil
end

local function winner(s)
  local led = suit(s.trick[1], s.trump)
  local best, high = nil, 0
  for i, card in ipairs(s.trick) do
    local value = strength(card, s.trump)
    if value > high and (value > 14 or suit(card, s.trump) == led) then
      best, high = seatAt(s, i - 1), value
    end
  end
  return best, high
end

local function reward(s)
  local makers = team(s.maker)
  local taken = s.taken[makers]
  if taken < 3 then return 3 - makers, 2 end
  if taken == 5 then return makers, s.alone and 4 or 2 end
  return makers, 1
end

-- Lead high, then protect a winning partner or take the trick cheaply.
local function choose(s, seat)
  local hand = s.hands[seat]
  local required = follow(s, hand)
  local best, high
  if #s.trick > 0 then best, high = winner(s) end
  local chosen, cost = nil, math.huge
  for i, card in ipairs(hand) do
    local value = strength(card, s.trump)
    local color = suit(card, s.trump)
    if not required or color == required then
      if not best then
        value = -value
      elseif team(best) ~= team(seat) and value > high and (value > 14 or required) then
        value -= 32
      end
      if value < cost then chosen, cost = i, value end
    end
  end
  return chosen
end

local function advance(s)
  while #s.trick < size(s) do
    local seat = seatAt(s, #s.trick)
    if Cards.human(seat) then return end
    table.insert(s.trick, table.remove(s.hands[seat], choose(s, seat)))
  end
  s.taken[team(winner(s))] += 1
  if s.taken[1] + s.taken[2] == 5 then
    local side, points = reward(s)
    s.scores[side] += points
  end
end

local function begin(s)
  s.phase = "play"
  if s.lead == resting(s) then s.lead = Tricks.seat(s.lead, 1) end
  advance(s)
end

local function declare(s, seat, trump, alone)
  s.bidder = nil
  s.maker, s.trump, s.alone = seat, trump, alone
  if s.phase == "order" then
    local hand = s.hands[dealer(s)]
    table.insert(hand, s.up)
    s.up = nil
    if Cards.human(dealer(s)) then
      s.phase = "discard"
      return
    end
    local lowest = 1
    for i, card in ipairs(hand) do
      if strength(card, trump) < strength(hand[lowest], trump) then lowest = i end
    end
    table.remove(hand, lowest)
  end
  s.up = nil
  begin(s)
end

-- Estimate from the bidder's own cards and the face-up offer only.
local function estimate(hand, trump)
  local total = 0
  for _, card in ipairs(hand) do
    local n = strength(card, trump)
    if n > 14 then total += n - 19
    elseif n == 14 then total += 4 end
  end
  return total
end

local function bid(s, seat)
  while not Cards.human(seat) do
    local choice, best = nil, -1
    local offered = Cards.suit(s.up)
    for _, trump in ipairs(suits) do
      if (s.phase == "order") == (trump == offered) then
        local value = estimate(s.hands[seat], trump)
        if seat == dealer(s) and s.phase == "order" then value += strength(s.up, trump) - 19 end
        if value > best then choice, best = trump, value end
      end
    end
    if best >= 19 or (seat == dealer(s) and s.phase == "name") then
      declare(s, seat, choice, best >= 32)
      return
    end
    if seat == dealer(s) then s.phase = "name" end
    seat = Tricks.seat(seat, 1)
  end
  s.bidder = seat
end

local function start(s, deck)
  local pack = {}
  for _, card in ipairs(deck) do
    if Tricks.rank(card) >= 9 then table.insert(pack, card) end
  end
  s.number += 1
  s.taken, s.phase, s.up = {0, 0}, "order", pack[21]
  s.maker, s.trump, s.alone = nil, nil, false
  Tricks.deal(s, table.move(pack, 1, 20, 1, {}), Tricks.seat(dealer(s), 1))
  bid(s, s.lead)
end

local function valid(s)
  local seen = {}
  if type(s.number) ~= "number" or s.number % 1 ~= 0 or s.number < 1 or s.number > 19
    or not Tricks.numbers(s.scores, 2, 0, 13) or not Tricks.numbers(s.taken, 2, 0, 5)
    or type(s.alone) ~= "boolean" or not Tricks.seats[s.lead]
    or type(s.hands) ~= "table" or #s.hands ~= 4 or not Cards.isPile(s.trick, size(s), seen) then return false end
  for i = 1, 4 do
    if not Cards.isPile(s.hands[i], 6, seen) then return false end
  end
  for card in pairs(seen) do if Tricks.rank(card) < 9 then return false end end
  local played = s.taken[1] + s.taken[2]
  if played > 5 or (played < 5 and math.max(s.scores[1], s.scores[2]) >= 10) then return false end
  if s.phase ~= "play" then
    if #s.trick ~= 0 or played ~= 0 or s.lead ~= Tricks.seat(dealer(s), 1) then return false end
    for i, hand in ipairs(s.hands) do
      if #hand ~= (s.phase == "discard" and i == dealer(s) and 6 or 5) then return false end
    end
    if s.phase == "order" or s.phase == "name" then
      return Cards.human(s.bidder or 1) and s.trump == nil and s.maker == nil
        and Cards.isCard(s.up) and Tricks.rank(s.up) >= 9 and not seen[s.up]
    end
  end
  if not names[s.trump] or not Tricks.seats[s.maker] or s.up ~= nil then return false end
  if s.phase == "discard" then return Cards.human(dealer(s)) end
  if s.phase ~= "play" or s.lead == resting(s) then return false end
  local complete = #s.trick == size(s)
  if complete and played == 0 or not complete and (played == 5 or not Cards.human(seatAt(s, #s.trick))) then return false end
  if s.alone and #s.hands[resting(s)] ~= 5 then return false end
  for i = 1, size(s) do
    local hand = s.hands[seatAt(s, i - 1)]
    if #hand ~= 5 - played - (not complete and i <= #s.trick and 1 or 0) then return false end
    local required = follow(s, hand)
    if s.trick[i] and required and suit(s.trick[i], s.trump) ~= required then return false end
  end
  return true
end

local function bidView(s, b)
  local seat = s.bidder or 1
  b.turn(seat)
  Tricks.hand(s.hands[b.viewer], b)
  b.card(0, 0, s.up)
  if b.viewer ~= seat then
    b.status(Tricks.seats[seat] .. " is deciding on trump.")
    return
  end
  local partner = Tricks.seats[Tricks.seat(seat, 2)]
  b.action("alone", s.alone and "Go with " .. partner or "Go alone", function() s.alone = not s.alone end)
  b.status(s.alone and "Calling trump alone." or "Calling trump with " .. partner .. ".")
  if s.phase == "order" then
    local function order() declare(s, seat, Cards.suit(s.up), s.alone) end
    b.tap(0, 0, order)
    b.action("order", "Order up", order)
    b.status("Order up " .. Cards.label(s.up) .. " for the dealer or pass.")
  else
    local x = 1
    for _, trump in ipairs(suits) do
      if trump ~= Cards.suit(s.up) then
        b.card(x, 1, trump)
        b.mark(x, 1, "move")
        b.tap(x, 1, function() declare(s, seat, trump, s.alone) end)
        x += 1
      end
    end
    b.status("Tap a suit to name trump. " .. (dealer(s) == seat and "As dealer you must choose." or "You may pass."))
  end
  if s.phase == "order" or dealer(s) ~= seat then
    b.action("pass", "Pass", function()
      if dealer(s) == seat then s.phase = "name" end
      s.alone = false
      bid(s, Tricks.seat(seat, 1))
    end)
  end
end

local function view(s, b, variant)
  local hand = s.hands[b.viewer]
  local teams = {Cards.human(2) and "South & North" or "You & North", "West & East"}
  if Cards.human(2) then b.status("Your seat · " .. Tricks.seats[b.viewer]) end
  b.status("Deal " .. s.number .. " · Dealer " .. Tricks.seats[dealer(s)]
    .. "  \n**" .. teams[1] .. " " .. s.scores[1] .. " – " .. s.scores[2] .. " " .. teams[2] .. "**")
  if s.phase == "order" or s.phase == "name" then return bidView(s, b) end
  b.card(0, 0, s.trump)
  b.status(Tricks.seats[s.maker] .. " called **" .. names[s.trump] .. "**"
    .. (s.alone and " alone. " .. Tricks.seats[resting(s)] .. " sits out." or "."))
  if s.phase == "discard" then
    b.turn(dealer(s))
    if b.viewer ~= dealer(s) then
      Tricks.hand(hand, b)
      b.status("The dealer is discarding one card.")
      return
    end
    b.status("As dealer, tap one of your six cards to discard it.")
    Tricks.hand(hand, b, function(_, i, x, y)
      b.tap(x, y, function()
        table.remove(hand, i)
        begin(s)
      end)
    end)
    return
  end
  local active = #s.trick == size(s) and 1 or seatAt(s, #s.trick)
  b.turn(active)
  local played = s.taken[1] + s.taken[2]
  b.status("Tricks · " .. teams[1] .. " " .. s.taken[1] .. " – " .. s.taken[2] .. " " .. teams[2])
  for i, card in ipairs(s.trick) do
    local cell = positions[seatAt(s, i - 1)]
    b.card(cell[1], cell[2], card)
  end
  local required = follow(s, hand)
  Tricks.hand(hand, b, function(card, i, x, y)
    if b.viewer ~= active or #s.trick == size(s) or (required and suit(card, s.trump) ~= required) then return end
    local function play()
      table.insert(s.trick, table.remove(hand, i))
      advance(s)
    end
    b.mark(x, y, "move")
    b.tap(x, y, play)
    b.move(x, y, positions[active][1], positions[active][2], play)
  end)
  if #s.trick < size(s) then
    if b.viewer == active then
      b.status(required and "Follow " .. names[required] .. "." or "Tap a marked card to play.")
    else
      b.status(Tricks.seats[active] .. " to play.")
    end
    return
  end
  local best = winner(s)
  b.mark(positions[best][1], positions[best][2], "selection")
  b.status(Tricks.seats[best] .. " won trick " .. played .. ".")
  if played < 5 then
    b.action("next", "Next trick", function()
      s.lead, s.trick = best, Setonix.collections.copy()
      advance(s)
    end)
  else
    local side, points = reward(s)
    b.status(teams[side] .. " score " .. points .. (points == 1 and " point." or " points."))
    if variant == "single" or s.scores[side] >= 10 then
      b.finish(teams[side] .. " win!", side == (b.viewer - 1) % 2 + 1, s.scores[(b.viewer - 1) % 2 + 1])
    else
      b.action("continue", "Next deal", function() start(s, Cards.deck()) end)
    end
  end
  return
end

Cards.play({
  title = "Euchre", seats = 4, width = 6, height = 4, valid = valid, view = view,
  variants = {{id = "match", label = "Match to 10"}, {id = "single", label = "One deal"}},
  deal = function(deck)
    local s = {scores = {0, 0}, number = 0}
    start(s, deck)
    return s
  end,
  rules = function(variant)
    return (variant == "single" and "Score this deal to win." or "First team to 10 wins.")
      .. " South partners North against West and East. Order up the face-up suit and the dealer picks up and discards. "
      .. "If all pass, name a different suit. The dealer must choose if last. Select Go alone before calling to sit out your partner.\n\n"
      .. "Follow suit if possible. Highest trump wins, otherwise highest of the led suit. The trump jack ranks first, "
      .. "then the other jack of its color, which counts as trump. Aces beat kings. The winner leads next.\n\n"
      .. "Makers earn 1 point for three or four tricks. A sweep earns 2, or 4 alone. Defenders earn 2 for stopping the makers."
  end,
})
