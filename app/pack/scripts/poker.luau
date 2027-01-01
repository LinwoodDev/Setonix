--!nolint UnknownGlobal

local streets = {"Pre-flop", "Flop", "Turn", "River"}
local revealed = {0, 3, 4, 5}
local limits = {2, 2, 4, 4}
local stack = 50

local function deal(deck, variant)
  local hands, community = {{}, {}, {}}, {}
  for _ = 1, variant == "omaha" and 4 or 2 do
    for _, hand in ipairs(hands) do table.insert(hand, table.remove(deck)) end
  end
  for _ = 1, 5 do table.insert(community, table.remove(deck)) end
  return {hands = hands, community = community, actions = Setonix.collections.copy({})}
end

local function board(s, street)
  local visible = {}
  for i = 1, revealed[street] do visible[i] = s.community[i] end
  return visible
end

-- Each rival judges its own cards against the visible board only. Return
-- the number of fixed bets it will push for before switching to calls.
local function confidence(hand, visible, omaha)
  if #visible == 0 then
    local level = 0
    for i, a in ipairs(hand) do
      for j = i + 1, #hand do
        local b = hand[j]
        local high, low = PokerHands.rank(a), PokerHands.rank(b)
        if high == low then
          level = math.max(level, high >= 10 and 3 or 2)
        elseif math.min(high, low) >= 12 then
          level = math.max(level, 2)
        elseif math.max(high, low) >= 10 or Cards.suit(a) == Cards.suit(b) then
          level = math.max(level, 1)
        end
      end
    end
    return level
  end
  local _, category = PokerHands.best(hand, visible, omaha)
  return math.min(4, category - 1)
end

local function nextSeat(r, seat, direction)
  repeat seat = (seat - 1 + direction) % 3 + 1 until not r.folded[seat]
  return seat
end

-- Replay the short list of human decisions. Computer play is deterministic,
-- so a save cannot introduce extra chips or move the button mid-hand.
local function play(s, omaha)
  local r = {street = 1, paid = {0, 1, 2}, base = 0, top = 2,
    folded = {}, live = 3, last = 3, moves = {"Button", "Small blind", "Big blind"}}
  local seat, index, strengths = 1, 1, {}
  while true do
    local unit = limits[r.street]
    local bets = (r.top - r.base) / unit
    local cost = r.top - r.paid[seat]
    local move = cost == 0 and "check" or "call"
    local raise = bets == 0 and "bet" or "raise"
    if Cards.human(seat) then
      local choice = s.actions[index]
      if not choice then
        r.turn = seat
        return r
      end
      if choice ~= move and not (choice == raise and bets < 4)
        and not (choice == "fold" and cost > 0) then return nil end
      index += 1
      move = choice
    else
      strengths[seat] = strengths[seat] or confidence(s.hands[seat], board(s, r.street), omaha)
      local level = strengths[seat]
      if level >= 2 and bets < level then
        move = raise
      elseif cost > 0 and bets > level + 1 then
        move = "fold"
      end
    end
    if move == "fold" then
      r.folded[seat] = true
      r.live -= 1
    else
      if move == raise then
        r.top += unit
        -- A raise gives every other live seat another decision.
        r.last = nextSeat(r, seat, -1)
      end
      r.paid[seat] = r.top
    end
    r.moves[seat] = move
    if r.live == 1 or (seat == r.last and r.street == 4) then
      if index <= #s.actions then return nil end
      r.done = true
      return r
    end
    if seat == r.last then
      r.street += 1
      r.base, strengths = r.top, {}
      -- From the flop onward the first live seat left of the button opens.
      seat = nextSeat(r, 1, 1)
      r.last = nextSeat(r, seat, -1)
    else
      seat = nextSeat(r, seat, 1)
    end
  end
end

local function valid(s, variant)
  local seen, omaha = {}, variant == "omaha"
  local size = omaha and 4 or 2
  if type(s.hands) ~= "table" or #s.hands ~= 3
    or not Cards.isPile(s.community, 5, seen) or #s.community ~= 5
    -- At most two checks, one bet, three raises and two calls per street.
    or type(s.actions) ~= "table" or #s.actions > 32 then return false end
  for i = 1, 3 do
    if not Cards.isPile(s.hands[i], size, seen) or #s.hands[i] ~= size then return false end
  end
  for i, move in pairs(s.actions) do
    if type(i) ~= "number" or i < 1 or i > #s.actions or i % 1 ~= 0 or type(move) ~= "string" then
      return false
    end
  end
  return play(s, omaha) ~= nil
end

local function settle(s, r, pot, omaha, b, seats)
  local best, winners, results = 0, {}, {}
  -- Odd chips go to the first tied seats to the left of the button.
  for _, seat in ipairs({2, 3, 1}) do
    if not r.folded[seat] then
      local score = 0
      if r.live > 1 then
        local category, five
        score, category, five = PokerHands.best(s.hands[seat], s.community, omaha)
        local labels = {}
        for i, card in ipairs(five) do labels[i] = Cards.label(card) end
        results[seat] = PokerHands.names[category] .. " · " .. table.concat(labels, " ")
      end
      if score > best then best, winners = score, {} end
      if score == best then table.insert(winners, seat) end
    end
  end
  local payout, names = {0, 0, 0}, {}
  for i, seat in ipairs(winners) do
    payout[seat] = math.floor(pot / #winners) + (i <= pot % #winners and 1 or 0)
    names[i] = seats[seat]
  end
  local result = #names > 1 and ("Split pot · " .. table.concat(names, " & "))
    or (winners[1] == b.viewer and "You win" or names[1] .. " wins")
  if r.live == 1 then result ..= " · Everyone else folded" end
  b.finish(result, #winners == 1 and winners[1] == b.viewer)
  if r.live > 1 then
    for seat = 1, 3 do
      if results[seat] then b.status("**" .. seats[seat] .. "** · " .. results[seat]) end
    end
  end
  return payout
end

local function view(s, b, variant)
  local omaha = variant == "omaha"
  local r = play(s, omaha)
  b.turn(r.turn or 1)
  local pot = r.paid[1] + r.paid[2] + r.paid[3]
  for i = 1, 5 do b.card(i + 1, 1, i <= revealed[r.street] and s.community[i] or true) end
  local start = omaha and {2, 0, 5} or {3, 1, 6}
  local seats = {}
  for seat, hand in ipairs(s.hands) do
    local mine = seat == b.viewer
    seats[seat] = mine and "You" or (Cards.human(seat) and "Seat " .. seat or "CPU " .. (seat - 1))
    local reveal = mine or (r.done and r.live > 1 and not r.folded[seat])
    local place = (seat - b.viewer) % 3 + 1
    for i, card in ipairs(hand) do b.card(start[place] + i - 1, mine and 2 or 0, reveal and card or true) end
  end
  b.status("**" .. streets[r.street] .. "** · Pot " .. pot .. " chips")
  b.status("Top left · " .. seats[b.viewer % 3 + 1] .. "  \nTop right · " .. seats[(b.viewer + 1) % 3 + 1])
  local payout = {0, 0, 0}
  if r.done then
    payout = settle(s, r, pot, omaha, b, seats)
  elseif r.turn == b.viewer then
    local cost = r.top - r.paid[b.viewer]
    local unit = limits[r.street]
    local function option(id, label)
      b.action(id, label, function() table.insert(s.actions, id) end)
    end
    if cost == 0 then option("check", "Check") else option("call", "Call " .. cost) end
    if r.top - r.base < 4 * unit then
      if r.top == r.base then option("bet", "Bet " .. unit)
      else option("raise", "Raise to " .. (r.top - r.base + unit)) end
    end
    if cost > 0 then option("fold", "Fold") end
    b.status(cost > 0 and ("Match **" .. cost .. "** more chips or fold. Raises include the call.")
      or "Check for free or increase the bet.")
  else
    b.status("Waiting for " .. seats[r.turn] .. ".")
  end
  if not r.done and r.street > 1 and not r.folded[b.viewer] then
    local _, category = PokerHands.best(s.hands[b.viewer], board(s, r.street), omaha)
    b.status("Your hand · **" .. PokerHands.names[category] .. "**")
  end
  local rows = {"| Seat | Last action | In pot | Chips |", "| --- | --- | --- | --- |"}
  for seat, name in ipairs(seats) do
    local chips = stack - r.paid[seat] + payout[seat]
    table.insert(rows, "| " .. name .. " | " .. r.moves[seat] .. " | " .. r.paid[seat] .. " | " .. chips .. " |")
  end
  b.status(table.concat(rows, "\n"))
end

Cards.play({
  title = "Poker", seats = 3, width = 9, height = 3, deal = deal, valid = valid, view = view,
  variants = {{id = "holdem", label = "Texas Hold’em"}, {id = "omaha", label = "Omaha High"}},
  rules = function(variant)
    local hand = variant == "omaha" and "Use exactly **two of your four cards** and **three shared cards**."
      or "Make your best five from your two cards and the board. You may play the board alone."
    return "Your cards are below. Computers fill vacant seats. "
      .. "Everyone starts with **50 play chips**. Blinds are 1 and 2. The button (seat 1) acts first before the flop and last after it. "
      .. "The middle row reveals three cards, then one, then one. Bets and raises are 2 before and on the flop, "
      .. "then 4 on the turn and river. Each street allows one bet and three raises.\n\n"
      .. hand .. " The last player left or the highest hand takes the pot. Ties split it, with odd chips going "
      .. "clockwise from the left of the button. New deal resets all chips."
  end,
})
