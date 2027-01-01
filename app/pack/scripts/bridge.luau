--!nolint UnknownGlobal

local strains = {"club", "diamond", "heart", "spade"}
local icons = {"♣", "♦", "♥", "♠", "NT"}
local gameLevels = {5, 5, 4, 4, 3}
local spots = {{3, 4}, {2, 3}, {3, 2}, {4, 3}}
local seats = Tricks.seats

-- Increasing bids 1♣ .. 7NT are numbered 1 .. 35. Other calls are
-- pass (0), double (-1) and redouble (-2).
local function strain(bid) return (bid - 1) % 5 + 1 end
local function level(bid) return math.ceil(bid / 5) end
local function name(call)
  if call == 0 then return "Pass" end
  if call < 0 then return call == -1 and "X" or "XX" end
  return level(call) .. icons[strain(call)]
end

local function special(c, seat)
  if c.bid == 0 then return nil end
  local ours = seat % 2 == c.declarer % 2
  if not ours and c.factor == 1 then return -1 end
  if ours and c.factor == 2 then return -2 end
  return nil
end

-- Derive the declarer and doubling rights from the saved auction. A new
-- contract cancels doubles but keeps the first bidder of each strain.
local function auction(calls)
  local first = {{}, {}}
  local c = {bid = 0, factor = 1, ended = false}
  local passes = 0
  for i, call in ipairs(calls) do
    local seat = Tricks.seat(1, i - 1)
    if c.ended then return nil end
    if call == 0 then
      passes += 1
      c.ended = passes == (c.bid == 0 and 4 or 3)
    elseif call < 0 then
      if call ~= special(c, seat) then return nil end
      c.factor *= 2
      passes = 0
    else
      if call <= c.bid then return nil end
      local team, suit = first[seat % 2 + 1], strain(call)
      team[suit] = team[suit] or seat
      c.bid, c.factor, c.declarer = call, 1, team[suit]
      passes = 0
    end
  end
  return c
end

local function points(hand)
  local total = 0
  for _, card in ipairs(hand) do total += math.max(0, Tricks.rank(card) - 10) end
  return total
end

local function lengths(hand, partner)
  local count = {0, 0, 0, 0}
  local longest = 1
  for _, cards in ipairs({hand, partner}) do
    for _, card in ipairs(cards) do
      local suit = assert(table.find(strains, Cards.suit(card)), "Unknown suit")
      count[suit] += 1
    end
  end
  for i = 2, 4 do
    if count[i] >= count[longest] then longest = i end
  end
  return count, longest
end

-- Natural estimates only, with one constructive bid per computer. No
-- player can inspect partner's cards during the contract auction.
local function estimate(hand, seat, calls, c)
  local hcp = points(hand)
  local count, suit = lengths(hand)
  local balanced = math.min(table.unpack(count)) >= 2 and count[suit] <= 5
  if special(c, seat) == -2 and hcp >= 16 then return -2 end
  if special(c, seat) == -1 and level(c.bid) >= 3 and hcp + level(c.bid) >= 17 then return -1 end
  for i = seat, #calls, 4 do
    if calls[i] > 0 then return 0 end
  end
  if c.bid > 0 and c.declarer % 2 == seat % 2 then
    local fit = strain(c.bid)
    if hcp < 7 or (fit < 5 and count[fit] < 3) then return 0 end
    local target = hcp >= 13 and gameLevels[fit] or (hcp >= 10 and 3 or 2)
    return target > level(c.bid) and (target - 1) * 5 + fit or 0
  end
  if hcp < 12 then return 0 end
  if balanced and hcp >= 15 then suit = 5 end
  if c.bid == 0 then return suit + (hcp >= 20 and 5 or 0) end
  if suit < 5 and count[suit] < 5 then return 0 end
  while suit <= c.bid do suit += 5 end
  return level(suit) <= (hcp >= 17 and 3 or 2) and suit or 0
end

-- Minibridge uses the publicly announced hand values instead of an auction.
local function miniContract(s)
  local p = s.points
  local total = p[1] + p[3]
  local seat = total > 20 and 1 or 2
  if p[seat + 2] > p[seat] then seat += 2 end
  return {declarer = seat, bid = s.miniBid or 0, factor = 1, ended = total == 20 or s.miniBid ~= nil}
end

-- The declarer directs both hands. If only the dummy seat is occupied,
-- that player takes over for the computer declarer after the auction.
local function controller(c, seat)
  if seat % 2 ~= c.declarer % 2 then return seat end
  if Cards.human(c.declarer) then return c.declarer end
  return Tricks.seat(c.declarer, 2)
end

local function advance(s, c)
  while #s.trick < 4 do
    local seat = Tricks.seat(s.lead, #s.trick)
    if Cards.human(controller(c, seat)) then return end
    local index = Tricks.choose(s, {}, seat)
    table.insert(s.trick, table.remove(s.hands[seat], index))
  end
  if Tricks.winner(s) % 2 == c.declarer % 2 then s.won += 1 end
end

local function begin(s, c)
  s.offer = nil
  if c.bid == 0 then return end
  s.lead = Tricks.seat(c.declarer, 1)
  s.trump = strains[strain(c.bid)]
  advance(s, c)
end

local function call(s, choice)
  table.insert(s.calls, choice)
  local c = auction(s.calls)
  while not c.ended do
    local seat = Tricks.seat(1, #s.calls)
    if Cards.human(seat) then break end
    table.insert(s.calls, estimate(s.hands[seat], seat, s.calls, c))
    c = auction(s.calls)
  end
  if c.ended then begin(s, c)
  else s.offer = math.min(35, c.bid + 1) end
end

local function deal(pack, variant)
  local s = Tricks.deal({won = 0, offer = 1}, pack, 1)
  for i = 2, 4 do Tricks.sort(s.hands[i]) end
  if variant == "mini" then
    s.points = {}
    for i, hand in ipairs(s.hands) do s.points[i] = points(hand) end
    local c = miniContract(s)
    if c.ended then
      s.offer = nil
      return s
    end
    local count, longest = lengths(s.hands[c.declarer], s.hands[Tricks.seat(c.declarer, 2)])
    s.offer = count[longest] >= 8 and longest or 5
    if not Cards.human(controller(c, c.declarer)) then
      local total = s.points[c.declarer] + s.points[Tricks.seat(c.declarer, 2)]
      local game = total >= (s.offer <= 2 and 28 or 25)
      s.miniBid = s.offer + (game and (gameLevels[s.offer] - 1) * 5 or 0)
      begin(s, miniContract(s))
    end
  else
    s.calls = Setonix.collections.copy({})
  end
  return s
end

local function valid(s, variant)
  if type(s) ~= "table" or type(s.won) ~= "number" or s.won % 1 ~= 0 or s.won < 0
    or s.bids ~= nil or not Tricks.seats[s.lead] or not Cards.isPile(s.trick, 4) then return false end
  local c
  if variant == "mini" then
    if not Tricks.numbers(s.points, 4, 0, 37) or s.points[1] + s.points[2] + s.points[3] + s.points[4] ~= 40 then
      return false
    end
    if s.miniBid ~= nil then
      local bid = s.miniBid
      if type(bid) ~= "number" or bid % 1 ~= 0 or bid < 1
        or (level(bid) ~= 1 and level(bid) ~= gameLevels[strain(bid)]) then return false end
    end
    c = miniContract(s)
    if not c.ended and not Cards.human(controller(c, c.declarer)) then return false end
  else
    if type(s.calls) ~= "table" or #s.calls > 325 or not Tricks.numbers(s.calls, #s.calls, -2, 35) then return false end
    c = auction(s.calls)
    if not c or (not c.ended and not Cards.human(Tricks.seat(1, #s.calls))) then return false end
  end
  if not c.ended then
    if type(s.offer) ~= "number" or s.offer % 1 ~= 0 or s.offer < math.min(c.bid + 1, 35)
      or s.offer > (variant == "mini" and 5 or 35) then return false end
  elseif s.offer ~= nil then return false end
  if not c.ended or c.bid == 0 then return s.won == 0 and Tricks.valid(s, true) end
  if s.trump ~= strains[strain(c.bid)] then return false end
  local nextSeat = Tricks.seat(s.lead, #s.trick)
  return Tricks.valid(s, false, controller(c, nextSeat)) and s.won <= Tricks.played(s)
end

-- Single-board score for declarer. Neither side is vulnerable.
local function score(c, tricks)
  local n, suit, factor = level(c.bid), strain(c.bid), c.factor
  local extra = tricks - 6 - n
  if extra < 0 then
    if factor == 1 then return extra * 50 end
    local down = -extra
    return -(100 + math.min(2, down - 1) * 200 + math.max(0, down - 3) * 300) * factor / 2
  end
  local rate = suit <= 2 and 20 or 30
  local base = (n * rate + (suit == 5 and 10 or 0)) * factor
  local bonus = base >= 100 and 300 or 50
  if n == 6 then bonus += 500 elseif n == 7 then bonus += 1000 end
  if factor > 1 then bonus += factor * 25 end
  return base + bonus + extra * (factor == 1 and rate or factor * 50)
end

local function handView(s, b, seat, y, active, c)
  local hand = s.hands[seat]
  local follow = Tricks.mustFollow(hand, s.trick)
  for i, card in ipairs(hand) do
    local x, row = (i - 1) % 7, y + math.floor((i - 1) / 7)
    b.card(x, row, card)
    if active and (not follow or Cards.suit(card) == follow) then
      local function play()
        table.insert(s.trick, table.remove(hand, i))
        advance(s, c)
      end
      b.mark(x, row, "move")
      b.tap(x, row, play)
      b.move(x, row, spots[seat][1], spots[seat][2], play)
    end
  end
end

local function bidding(s, b, c, mini)
  local seat = mini and controller(c, c.declarer) or Tricks.seat(1, #s.calls)
  b.turn(seat)
  if b.viewer ~= seat then
    b.status(seats[seat] .. " to bid.")
    return
  end
  if not mini then
    b.action("pass", "Pass", function() call(s, 0) end)
    local double = special(c, seat)
    if double then
      b.action("double", double == -1 and "Double" or "Redouble", function() call(s, double) end)
    end
    if c.bid == 35 then return end
    b.status(seats[seat] .. " · " .. points(s.hands[seat]) .. " high-card points. Pick a suit or NT and set the level.")
  else
    b.status("Pick a suit or NT, then choose part score or game.")
  end
  for i, suit in ipairs(strains) do
    b.card(i, 3, suit)
    local offer = (level(s.offer) - 1) * 5 + i
    if offer <= c.bid then offer += 5 end
    if offer <= 35 then
      b.mark(i, 3, strain(s.offer) == i and "selection" or "move")
      b.tap(i, 3, function() s.offer = offer end)
    end
  end
  if mini then
    local function choose(bid)
      s.miniBid = bid
      begin(s, miniContract(s))
    end
    b.action("part", "Part · 1" .. icons[s.offer], function() choose(s.offer) end)
    local game = (gameLevels[s.offer] - 1) * 5 + s.offer
    b.action("game", "Game · " .. name(game), function() choose(game) end)
  else
    if s.offer - 5 > c.bid then b.action("lower", "−", function() s.offer -= 5 end) end
    b.action("bid", "Bid " .. name(s.offer), function() call(s, s.offer) end)
    if s.offer <= 30 then b.action("raise", "+", function() s.offer += 5 end) end
  end
  b.action("nt", "NT", function() s.offer = level(s.offer) * 5 end)
end

local function view(s, b, variant)
  local mini = variant == "mini"
  local c = mini and miniContract(s) or auction(s.calls)
  local playing = c.ended and c.bid > 0
  local active = playing and #s.trick < 4 and Tricks.seat(s.lead, #s.trick)
  local deciding = active and controller(c, active)
  if c.ended then b.turn(deciding or 1) end
  if Cards.human(2) then b.status("Your seat · " .. seats[b.viewer]) end
  handView(s, b, b.viewer, 5, deciding == b.viewer and active == b.viewer, c)
  if mini then
    b.status("High-card points · S " .. s.points[1] .. " · W " .. s.points[2] .. " · N " .. s.points[3] .. " · E " .. s.points[4])
  elseif #s.calls > 0 then
    local calls = {}
    for i, bid in ipairs(s.calls) do
      table.insert(calls, string.sub(seats[Tricks.seat(1, i - 1)], 1, 1) .. " " .. name(bid))
    end
    b.status(table.concat(calls, " · "))
  end
  if c.ended and c.bid == 0 then
    b.finish(mini and "20–20 in high-card points. Deal again." or "Passed out. Both sides score zero.")
    return
  end
  local dummy = c.declarer and Tricks.seat(c.declarer, 2)
  if mini or (playing and (#s.trick > 0 or Tricks.played(s) > 0)) then
    if b.viewer == dummy and Cards.human(c.declarer) then
      b.status("You are dummy. " .. seats[c.declarer] .. " plays your hand.")
    else
      local top = dummy == b.viewer and c.declarer or dummy
      handView(s, b, top, 0, deciding == b.viewer and active == top, c)
      b.status("Top · " .. seats[top] .. "  ·  Dummy · " .. seats[dummy])
    end
  end
  if not playing then
    bidding(s, b, c, mini)
    return
  end
  local playedCount = Tricks.played(s)
  local contract = name(c.bid) .. (c.factor == 4 and "XX" or c.factor == 2 and "X" or "")
  b.status("**" .. seats[c.declarer] .. " · " .. contract .. "** · Declarers " .. s.won .. "/" .. (6 + level(c.bid)) ..
    " · Defenders " .. (playedCount - s.won))
  for i, card in ipairs(s.trick) do
    local spot = spots[Tricks.seat(s.lead, i - 1)]
    b.card(spot[1], spot[2], card)
  end
  if active then
    if b.viewer == deciding then
      b.status("Play " .. seats[active] .. " · " .. (#s.trick == 0 and "Lead a card." or
        seats[s.lead] .. " led " .. Cards.label(s.trick[1]) .. "."))
    else
      b.status(seats[deciding] .. " to play for " .. seats[active] .. ".")
    end
  else
    local best = Tricks.winner(s)
    b.mark(spots[best][1], spots[best][2], "selection")
    b.status(seats[best] .. " wins trick " .. playedCount .. ".")
    if playedCount == 13 then
      local result = score(c, s.won)
      local ours = (result > 0) == (c.declarer % 2 == 1)
      local team = b.viewer == 1 and "You & North" or "South & North"
      b.finish((ours and team or "West & East") .. " score " .. math.abs(result) .. " points.", ours == (b.viewer % 2 == 1), ours == (b.viewer % 2 == 1) and math.abs(result) or 0)
    else
      b.action("next", "Next trick", function()
        s.lead, s.trick = best, Setonix.collections.copy({})
        advance(s, c)
      end)
    end
  end
end

Cards.play({
  title = "Bridge", seats = 4, width = 7, height = 7, deal = deal, valid = valid, view = view,
  variants = {{id = "contract", label = "Contract bridge"}, {id = "mini", label = "Minibridge"}},
  rules = function(variant)
    local intro = variant == "mini" and
      "A, K, Q and J count 4, 3, 2 and 1. The stronger pair declares. Choose seven tricks for part score or game at 3NT, 4♥/♠ or 5♣/♦."
      or "South deals. Raise the last bid in order ♣ ♦ ♥ ♠ NT, pass, double an opponent or redouble your side. Three passes close a bid. Computers use simple points and suit lengths. Dummy appears after the opening lead."
    return intro .. " The target is six plus the level. NT has no trumps. Declarer directs dummy. A human dummy takes over for a computer declarer. " ..
      "Tap a marked card. Follow suit when possible. The highest trump wins, otherwise the highest card of the led suit. Aces are high. " ..
      "One non-vulnerable deal with contract bonuses or undertrick penalties."
  end,
})
