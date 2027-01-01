--!nolint UnknownGlobal

local rules = {restricted = "spade"}

local function bidLabel(n)
  if n == -1 then return "–" end
  return n == 0 and "Nil" or tostring(n)
end

-- Estimate from one's own hand only. Allow for ruffs with long trumps.
local function estimate(hand)
  local spades, high = 0, 0
  for _, card in ipairs(hand) do
    local rank = Tricks.rank(card)
    if Cards.suit(card) == "spade" then spades += 1 end
    if rank == 14 then high += 1
    elseif rank == 13 then high += 0.7
    elseif rank == 12 then high += 0.3 end
  end
  if high < 0.7 and spades < 3 then return 0 end
  return math.clamp(math.floor(high + 0.5) + math.max(0, spades - 3), 1, 13)
end

local function bidTurn(s)
  for offset = 0, 3 do
    local seat = Tricks.seat(s.lead, offset)
    if s.bids[seat] == -1 then return seat end
  end
  return
end

local function advanceBids(s)
  local seat = bidTurn(s)
  while seat and not Cards.human(seat) do
    s.bids[seat] = estimate(s.hands[seat])
    seat = bidTurn(s)
  end
  if seat then
    s.offer = estimate(s.hands[seat])
  else
    s.offer = nil
    Tricks.advance(s, rules)
  end
end

local function start(s, pack)
  -- The opening lead and first bid rotate clockwise each deal.
  Tricks.deal(s, pack, s.number % 4 + 1)
  s.number += 1
  s.trump, s.broken = "spade", false
  s.bids, s.taken = {-1, -1, -1, -1}, {0, 0, 0, 0}
  advanceBids(s)
end

local function deal(pack)
  local s = {scores = {0, 0}, bags = {0, 0}, number = 0}
  start(s, pack)
  return s
end

local function settle(s, team)
  local contract, tricks, extra, points = 0, 0, 0, 0
  for seat = team, team + 2, 2 do
    local bid, taken = s.bids[seat], s.taken[seat]
    if bid == 0 then
      points += taken == 0 and 100 or -100
      extra += taken
    else
      contract += bid
      tricks += taken
    end
  end
  if tricks >= contract then
    points += 10 * contract
    extra += tricks - contract
  else
    points -= 10 * contract
  end
  local bags = s.bags[team] + extra
  s.scores[team] += points + extra - 100 * math.floor(bags / 10)
  s.bags[team] = bags % 10
end

function rules.win(s, seat)
  s.taken[seat] += 1
  if #s.hands[1] == 0 then
    settle(s, 1)
    settle(s, 2)
  end
end

local function valid(s)
  if type(s) ~= "table" or not Tricks.valid(s, s.offer ~= nil)
    or s.trump ~= "spade" or type(s.broken) ~= "boolean"
    or type(s.number) ~= "number" or s.number < 1 or s.number % 1 ~= 0
    or not Tricks.numbers(s.scores, 2, -math.huge, math.huge)
    or not Tricks.numbers(s.bags, 2, 0, 9) or not Tricks.numbers(s.taken, 4, 0, 13)
    or not Tricks.numbers(s.bids, 4, -1, 13) then return false end
  local completed = s.taken[1] + s.taken[2] + s.taken[3] + s.taken[4]
  if completed ~= Tricks.played(s) then return false end
  if s.offer ~= nil then
    if type(s.offer) ~= "number" or s.offer % 1 ~= 0 or s.offer < 0 or s.offer > 13 then return false end
    local bidder = bidTurn(s)
    if not bidder or not Cards.human(bidder) then return false end
    for offset = 0, 3 do
      local seat = Tricks.seat(s.lead, offset)
      if (offset >= (bidder - s.lead) % 4) ~= (s.bids[seat] == -1) then return false end
    end
  elseif table.find(s.bids, -1) then return false end
  return true
end

local function bidView(s, b)
  local seat = bidTurn(s)
  b.turn(seat)
  Tricks.hand(s.hands[b.viewer], b)
  b.status("Your seat · " .. Tricks.seats[b.viewer] .. " · Partner · " .. Tricks.seats[Tricks.seat(b.viewer, 2)])
  if b.viewer ~= seat then
    b.status(Tricks.seats[seat] .. " to bid.")
    return
  end
  b.status("Choose your bid. " .. Tricks.seats[s.lead] .. " leads.")
  if s.offer > 0 then b.action("minus", "−", function() s.offer -= 1 end) end
  b.action("bid", "Bid " .. bidLabel(s.offer), function()
    s.bids[seat] = s.offer
    advanceBids(s)
  end)
  if s.offer < 13 then b.action("plus", "+", function() s.offer += 1 end) end
end

local function view(s, b, variant)
  b.card(0, 0, "spade")
  b.status("**Deal " .. s.number .. "** · " .. (s.broken and "Spades broken" or "Spades unbroken"))
  if s.offer ~= nil then
    bidView(s, b)
  else
    Tricks.view(s, b, rules)
  end
  local rows = {"| Player | Bid | Tricks |", "| --- | --- | --- |"}
  for i, name in ipairs(Tricks.seats) do
    table.insert(rows, "| " .. name .. " | " .. bidLabel(s.bids[i]) .. " | " .. s.taken[i] .. " |")
  end
  b.status(table.concat(rows, "\n"))
  b.status("**South & North** · " .. s.scores[1] .. " points · " .. s.bags[1] .. " bags  \n" ..
    "**West & East** · " .. s.scores[2] .. " points · " .. s.bags[2] .. " bags")
  if Tricks.played(s) ~= 13 then return end
  local us, them = s.scores[1], s.scores[2]
  if variant == "single" or (math.max(us, them) >= 500 and us ~= them) then
    if us == them then b.finish("Tied deal.")
    else
      local team = b.viewer == 1 and "You and North" or "South and North"
      b.finish((us > them and team or "West and East") .. " win!", (us > them) == (b.viewer % 2 == 1), b.viewer % 2 == 1 and us or them)
    end
  else
    b.action("continue", "Next deal", function() start(s, Cards.deck()) end)
  end
end

Cards.play({
  title = "Spades", seats = 4, width = 7, height = 5, deal = deal, valid = valid, view = view,
  variants = {{id = "match", label = "Match to 500"}, {id = "single", label = "One deal"}},
  rules = function(variant)
    local goal = variant == "single" and "Highest score after one deal wins."
      or "Lead with at least 500 points after a deal to win."
    return goal .. " Partners sit opposite each other. Set a bid from nil to 13. Tap a marked card to play. " ..
      "Follow suit if possible. Highest spade wins, otherwise highest of the led suit. Aces are high. " ..
      "The winner leads next. Lead spades only after one falls or if you hold only spades.\n\n" ..
      "Make the combined bid for 10 points per bid trick, or lose that amount. Each extra trick adds 1 point and 1 bag. " ..
      "Every 10 bags cost 100 points. Nil earns 100 for taking no tricks or loses 100 otherwise. " ..
      "Tricks taken on nil count as extras, never towards your partner's bid."
  end,
})
