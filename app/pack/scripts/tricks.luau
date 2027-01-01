--!nolint UnknownGlobal

-- Four seats clockwise from South. Saves pause for a human's input
-- or between tricks, with all four cards still visible.
local Tricks = {seats = {"South", "West", "North", "East"}}
local positions = {{3, 2}, {2, 1}, {3, 0}, {4, 1}}

function Tricks.rank(card)
  local value = Cards.rank(card)
  return value == 1 and 14 or value
end

function Tricks.sort(hand)
  table.sort(hand, function(a, b)
    if Cards.suit(a) == Cards.suit(b) then return Tricks.rank(a) < Tricks.rank(b) end
    return Cards.suit(a) < Cards.suit(b)
  end)
end

function Tricks.deal(s, pack, lead)
  s.hands, s.trick, s.lead = {}, Setonix.collections.copy({}), lead
  for i = 1, 4 do s.hands[i] = Setonix.collections.copy({}) end
  for i, card in ipairs(pack) do
    table.insert(s.hands[(i - 1) % 4 + 1], card)
  end
  for i, hand in ipairs(s.hands) do
    if Cards.human(i) then Tricks.sort(hand) end
  end
  return s
end

function Tricks.seat(lead, offset)
  return (lead + offset - 1) % 4 + 1
end

-- A player still waiting to play has one more card than those already
-- in the trick. Count only complete tricks, including the review screen.
function Tricks.played(s)
  return 13 - #s.hands[Tricks.seat(s.lead, #s.trick)]
end

function Tricks.mustFollow(hand, trick)
  if #trick == 0 then return nil end
  local suit = Cards.suit(trick[1])
  for _, card in ipairs(hand) do
    if Cards.suit(card) == suit then return suit end
  end
  return nil
end

local function strength(card, trick, trump)
  local suit = Cards.suit(card)
  if suit == trump then return 14 + Tricks.rank(card) end
  if suit == Cards.suit(trick[1]) then return Tricks.rank(card) end
  return 0
end

function Tricks.winner(s)
  local best, high = nil, 0
  for i, card in ipairs(s.trick) do
    local value = strength(card, s.trick, s.trump)
    if value > high then best, high = Tricks.seat(s.lead, i - 1), value end
  end
  return best, high
end

-- Match the led suit first. A restricted suit can still be led from an
-- all-one-suit hand. Hearts has additional rules on the opening trick.
local function allowed(s, rules, hand)
  local follow = Tricks.mustFollow(hand, s.trick)
  if follow then return function(card) return Cards.suit(card) == follow end end
  if rules.opening and #hand == 13 then return rules.opening(hand, s.trick) end
  if rules.restricted and not s.broken and #s.trick == 0 then
    for _, card in ipairs(hand) do
      if Cards.suit(card) ~= rules.restricted then
        return function(c) return Cards.suit(c) ~= rules.restricted end
      end
    end
  end
  return function() return true end
end

-- The computer uses only its own cards, public bids and the current trick.
function Tricks.choose(s, rules, seat)
  local hand = s.hands[seat]
  local legal = allowed(s, rules, hand)
  local best, high = Tricks.winner(s)
  local partnerAhead = best == Tricks.seat(seat, 2)
  local choice, cost = nil, math.huge
  for i, card in ipairs(hand) do
    if legal(card) then
      local takes = #s.trick == 0 or strength(card, s.trick, s.trump) > high
      local value = Tricks.rank(card)
      if rules.cost then
        value = rules.cost(card, s.trick, takes)
      elseif s.bids and s.bids[seat] == 0 then
        -- With a nil bid, shed high cards under a winner.
        value = takes and 30 + value or -value
      else
        -- Lead high or overtake the opponents as cheaply as possible.
        if #s.trick == 0 then value = -value end
        if Cards.suit(card) == s.trump then value += 14 end
        local coverNil = partnerAhead and s.bids and s.bids[best] == 0
        if #s.trick > 0 and takes and (not partnerAhead or coverNil) then value -= 30 end
      end
      if value < cost then choice, cost = i, value end
    end
  end
  return choice
end

local function play(s, rules, seat, index)
  local card = table.remove(s.hands[seat], index)
  if Cards.suit(card) == rules.restricted then s.broken = true end
  table.insert(s.trick, card)
end

function Tricks.advance(s, rules)
  while #s.trick < 4 do
    local seat = Tricks.seat(s.lead, #s.trick)
    if Cards.human(seat) then return end
    play(s, rules, seat, Tricks.choose(s, rules, seat))
  end
  rules.win(s, Tricks.winner(s))
end

function Tricks.numbers(list, count, minimum, maximum)
  if type(list) ~= "table" or #list ~= count then return false end
  for i = 1, count do
    local n = list[i]
    if type(n) ~= "number" or n % 1 ~= 0 or n < minimum or n > maximum then return false end
  end
  return true
end

function Tricks.valid(s, preparing, controller)
  local seen = {}
  if type(s) ~= "table" or not Tricks.seats[s.lead] or not Cards.isPile(s.trick, 4, seen)
    or type(s.hands) ~= "table" or #s.hands ~= 4 then return false end
  for i = 1, 4 do
    if not Cards.isPile(s.hands[i], 13, seen) then return false end
  end
  local complete = #s.trick == 4
  local nextSeat = Tricks.seat(s.lead, #s.trick)
  local left = #s.hands[nextSeat]
  if preparing and (left ~= 13 or #s.trick > 0) then return false end
  if not preparing and not complete and (left == 0 or not Cards.human(controller or nextSeat)) then return false end
  for i = 1, 4 do
    local hand = s.hands[Tricks.seat(s.lead, i - 1)]
    local extra = not complete and i <= #s.trick and 1 or 0
    if #hand ~= left - extra then return false end
    if s.trick[i] and Tricks.mustFollow(hand, s.trick)
      and Cards.suit(s.trick[i]) ~= Cards.suit(s.trick[1]) then return false end
  end
  return true
end

function Tricks.hand(hand, b, controls)
  for i, card in ipairs(hand) do
    local x, y = (i - 1) % 7, 3 + math.floor((i - 1) / 7)
    b.card(x, y, card)
    if controls then controls(card, i, x, y) end
  end
end

function Tricks.view(s, b, rules)
  local seat = Tricks.seat(s.lead, #s.trick)
  local hand = s.hands[b.viewer]
  local played = Tricks.played(s)
  b.turn(#s.trick == 4 and 1 or seat)
  if Cards.human(2) then b.status("Your seat · " .. Tricks.seats[b.viewer]) end
  local legal = allowed(s, rules, hand)
  for i, card in ipairs(s.trick) do
    local cell = positions[Tricks.seat(s.lead, i - 1)]
    b.card(cell[1], cell[2], card)
  end
  Tricks.hand(hand, b, function(card, i, x, y)
    if #s.trick == 4 or b.viewer ~= seat or not legal(card) then return end
    local function chooseCard()
      play(s, rules, seat, i)
      Tricks.advance(s, rules)
    end
    b.mark(x, y, "move")
    b.tap(x, y, chooseCard)
    b.move(x, y, positions[seat][1], positions[seat][2], chooseCard)
  end)
  if #s.trick == 4 then
    local best = Tricks.winner(s)
    local cell = positions[best]
    b.mark(cell[1], cell[2], "selection")
    b.status(Tricks.seats[best] .. " wins trick " .. played .. ".")
    if played < 13 then
      b.action("next", "Next trick", function()
        s.lead, s.trick = best, Setonix.collections.copy({})
        Tricks.advance(s, rules)
      end)
    end
  elseif b.viewer ~= seat then
    b.status(Tricks.seats[seat] .. " to play.")
  elseif #s.trick == 0 then
    b.status("Lead trick " .. (played + 1) .. " by tapping a marked card.")
  else
    b.status(Tricks.seats[s.lead] .. " led " .. Cards.label(s.trick[1]) .. ". " ..
      (Tricks.mustFollow(hand, s.trick) and "Follow suit." or "Play a marked card."))
  end
end
