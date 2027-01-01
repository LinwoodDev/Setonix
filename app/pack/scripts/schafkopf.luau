--!nolint UnknownGlobal

local seats = {"South", "West", "North", "East"}
local places = {{3, 2}, {2, 1}, {3, 0}, {4, 1}}
local suits = {"club", "spade", "heart", "diamond"}
local order = {club = 4, spade = 3, heart = 2, diamond = 1}
local points = {[1] = 11, [10] = 10, [13] = 4, [12] = 3, [11] = 2, [9] = 0, [8] = 0, [7] = 0}
local plain = {[1] = 7, [10] = 6, [13] = 5, [12] = 4, [9] = 3, [8] = 2, [7] = 1}

local function seatAt(lead, i)
  return (lead + i - 2) % 4 + 1
end

local function deal(deck)
  local hands = {{}, {}, {}, {}}
  local seat = 1
  for _, card in ipairs(deck) do
    if points[Cards.rank(card)] then
      table.insert(hands[seat], card)
      seat = seat % 4 + 1
    end
  end
  return {hands = hands}
end

-- A nil trump suit means Wenz. Queens then return to their printed suit.
local function group(card, trump)
  local rank, suit = Cards.rank(card), Cards.suit(card)
  if rank == 11 or (trump and (rank == 12 or suit == trump)) then return "trump" end
  return suit
end

local function strength(card, trump)
  local rank, suit = Cards.rank(card), Cards.suit(card)
  if rank == 12 and trump then return 30 + order[suit] end
  if rank == 11 then return 20 + order[suit] end
  return (trump == suit and 10 or 0) + plain[rank]
end

local function count(hand, suit, trump)
  local n = 0
  for _, card in ipairs(hand) do
    if group(card, trump) == suit then n += 1 end
  end
  return n
end

local function callable(hand, ace)
  local suit = Cards.suit(ace)
  return Cards.rank(ace) == 1 and suit ~= "heart" and not table.find(hand, ace)
    and count(hand, suit, "heart") > 0
end

local function botContract(hands, first)
  -- After the human seats pass, each bot looks for a call in a short suit.
  for seat = first, 4 do
    local hand, best, length = hands[seat], nil, 6
    for _, suit in ipairs(suits) do
      local ace = suit .. "-ace"
      local n = count(hand, suit, "heart")
      if callable(hand, ace) and n < length then best, length = ace, n end
    end
    if best then return seat, best end
  end
  return first, "wenz"
end

local function legal(r, hand, card)
  local suit = group(card, r.trump)
  local led = r.trick[1] and group(r.trick[1], r.trump)
  if led and suit ~= led and count(hand, led, r.trump) > 0 then return false end
  if not r.call or r.revealed or not table.find(hand, r.call) then return true end
  local called = Cards.suit(r.call)
  if not led then
    -- Davonlaufen requires four plain cards of the suit still in hand.
    return suit ~= called or card == r.call or count(hand, called, r.trump) >= 4
  end
  if led == called then return card == r.call end
  return card ~= r.call or #hand == 1
end

local function power(r, card)
  local suit = group(card, r.trump)
  if r.trick[1] and suit ~= "trump" and suit ~= group(r.trick[1], r.trump) then return 0 end
  return strength(card, r.trump)
end

local function attacking(r, seat)
  return seat == r.declarer or seat == r.partner
end

local function startTrick(r)
  r.lead, r.number = r.winner, r.number + 1
  r.trick, r.winner, r.high, r.pot = Setonix.collections.copy({}), nil, 0, 0
end

local function play(r, card)
  local seat = seatAt(r.lead, #r.trick + 1)
  local hand = r.hands[seat]
  local i = table.find(hand, card)
  if not i or not legal(r, hand, card) then return false end
  local high = power(r, card)
  if high > r.high then r.winner, r.high = seat, high end
  table.insert(r.trick, table.remove(hand, i))
  r.pot += points[Cards.rank(card)]
  if card == r.call then r.revealed = true end
  if #r.trick == 4 then
    r.score[r.winner] += r.pot
    if attacking(r, r.winner) then r.taken += 1 end
    if r.call and not r.revealed and group(r.trick[1], r.trump) == Cards.suit(r.call) then
      r.revealed, r.ran = true, true
    end
  end
  return true
end

-- Derive the remaining hands, points and information revealed to the table
-- from the original deal. Each saved play must have been legal at the time.
local function replay(s)
  if type(s.hands) ~= "table" or #s.hands ~= 4 then return nil end
  local seen = {}
  local r = {hands = {}, score = {0, 0, 0, 0}, taken = 0, number = 0, winner = 1,
    trump = "heart", trick = nil, lead = nil}
  for i, hand in ipairs(s.hands) do
    if not Cards.isPile(hand, 8, seen) or #hand ~= 8 then return nil end
    for _, card in ipairs(hand) do if not points[Cards.rank(card)] then return nil end end
    r.hands[i] = Setonix.collections.copy(hand)
  end
  if not s.contract then
    if s.tricks or s.declarer or not seats[s.offer or 1] or not Cards.human(s.offer or 1) then return nil end
    return r
  end
  if s.offer or not seats[s.declarer] or type(s.tricks) ~= "table" or #s.tricks < 1 or #s.tricks > 8 then return nil end
  r.declarer = s.declarer
  if s.contract == "wenz" then
    r.trump = nil
  elseif order[s.contract] then
    r.trump = s.contract
  elseif callable(r.hands[r.declarer], s.contract) then
    r.call = s.contract
    for i, hand in ipairs(r.hands) do
      if table.find(hand, r.call) then r.partner = i end
    end
  else
    return nil
  end
  for i, trick in ipairs(s.tricks) do
    if not Cards.isPile(trick, 4) or (i < #s.tricks and #trick ~= 4) then return nil end
    startTrick(r)
    for _, card in ipairs(trick) do
      if not play(r, card) then return nil end
    end
  end
  if #r.trick < 4 and not Cards.human(seatAt(r.lead, #r.trick + 1)) then return nil end
  return r
end

local function choose(r, seat)
  -- Before the ace appears, only its holder knows the full partnership.
  local known = not r.call or r.revealed or r.partner == seat
  local ally = r.winner and known and attacking(r, seat) == attacking(r, r.winner)
  local best, cost = nil, math.huge
  for _, card in ipairs(r.hands[seat]) do
    if legal(r, r.hands[seat], card) then
      local value = points[Cards.rank(card)]
      local suit = group(card, r.trump)
      local price = value + (suit == "trump" and strength(card, r.trump) or 0)
      if not r.winner then
        if suit ~= "trump" and value == 11 then price = -1 end
        if r.call and not r.revealed and seat ~= r.declarer and seat ~= r.partner
          and suit == Cards.suit(r.call) then price = -2 end
      elseif ally then
        price = -value
      elseif power(r, card) > r.high then
        price = power(r, card) - 40
      end
      if price < cost then best, cost = card, price end
    end
  end
  return best
end

local function respond(s, r)
  while #r.trick < 4 do
    local seat = seatAt(r.lead, #r.trick + 1)
    if Cards.human(seat) then break end
    assert(play(r, choose(r, seat)))
  end
  s.tricks[r.number] = r.trick
end

local function offer(s, b)
  local bidder = s.offer or 1
  if b.viewer ~= bidder then
    b.status(seats[bidder] .. " is choosing a contract.")
    return
  end
  local function declare(seat, contract)
    s.offer = nil
    s.declarer, s.contract, s.tricks = seat, contract, {Setonix.collections.copy({})}
  end
  local any = false
  for i, suit in ipairs(suits) do
    local ace = suit .. "-ace"
    if callable(s.hands[bidder], ace) then
      any = true
      b.card(i + 1, 0, ace)
      b.mark(i + 1, 0, "selection")
      b.tap(i + 1, 0, function() declare(bidder, ace) end)
    elseif suit ~= "heart" then
      -- The public card backs must not reveal which calls are legal.
      b.card(i + 1, 0, true)
    end
    b.card(i + 1, 1, suit)
    b.mark(i + 1, 1, "move")
    b.tap(i + 1, 1, function() declare(bidder, suit) end)
  end
  b.action("wenz", "Wenz", function() declare(bidder, "wenz") end)
  b.action("pass", "Pass", function()
    if bidder == 4 then
      s.hands, s.offer = deal(Cards.deck()).hands, nil
    elseif Cards.human(bidder + 1) then
      s.offer = bidder + 1
    else
      declare(botContract(s.hands, bidder + 1))
    end
  end)
  b.status(any and "**Rufspiel** · Tap a face-up ace at the top to call its holder as your partner."
    or "No legal ace call with this hand.")
  b.status("**Solo** · Tap a suit symbol for trump, or choose **Wenz** for jacks only. "
    .. (bidder == 4 and "If you pass, everyone gets a new hand." or "**Pass** lets the next seat choose."))
end

local function score(r, b)
  if r.call and not r.revealed and r.partner ~= b.viewer then
    b.status("Partner hidden until " .. Cards.label(r.call) .. " appears or its holder runs away.")
    return
  end
  local names = seats[r.declarer] .. (r.partner and " & " .. seats[r.partner] or "")
  local total, defense = 0, 0
  for seat, value in ipairs(r.score) do
    if attacking(r, seat) then total += value else defense += value end
  end
  b.status(names .. " **" .. total .. "** – **" .. defense .. "** defenders")
  if r.ran then b.status("Davonlaufen · " .. seats[r.partner] .. " led below the called ace.") end
  if #r.trick == 4 and #r.hands[b.viewer] == 0 then
    local won = (total >= 61) == attacking(r, b.viewer)
    local level = (r.taken == 0 or r.taken == 8) and " · Schwarz"
      or (total <= 30 or defense < 30) and " · Schneider" or ""
    b.finish((won and "You win" or "You lose") .. level, won, attacking(r, b.viewer) and total or defense)
  end
end

local function view(s, b)
  local r = replay(s)
  local turn = s.offer or 1
  if r.trick and #r.trick < 4 then turn = seatAt(r.lead, #r.trick + 1) end
  b.turn(turn)
  b.status("You are **" .. seats[b.viewer] .. "**.")
  local hand = r.hands[b.viewer]
  table.sort(hand, function(a, c)
    local x, y = group(a, r.trump), group(c, r.trump)
    if x ~= y then return (order[x] or 5) > (order[y] or 5) end
    return strength(a, r.trump) > strength(c, r.trump)
  end)
  for i, card in ipairs(hand) do
    b.card(i - 1, 3, card)
    if r.trick and #r.trick < 4 and turn == b.viewer and legal(r, hand, card) then
      local function submit()
        assert(play(r, card))
        respond(s, r)
      end
      b.mark(i - 1, 3, "move")
      b.tap(i - 1, 3, submit)
      b.move(i - 1, 3, 3, 2, submit)
    end
  end
  if not r.trick then return offer(s, b) end
  local contract = r.call and "Rufspiel · " .. Cards.label(r.call)
    or r.trump and "Solo · " .. r.trump .. "s" or "Wenz"
  b.status("**" .. contract .. "** · " .. seats[r.declarer] .. " declared")
  b.status("Trick " .. r.number .. " of 8 · " .. seats[r.lead] .. " leads")
  local function position(seat) return places[(seat - b.viewer) % 4 + 1] end
  for i, card in ipairs(r.trick) do
    local cell = position(seatAt(r.lead, i))
    b.card(cell[1], cell[2], card)
  end
  if #r.trick == 4 then
    local cell = position(r.winner)
    b.mark(cell[1], cell[2], "selection")
    b.status(seats[r.winner] .. " takes " .. r.pot .. " points.")
    if r.number < 8 and turn == b.viewer then
      b.action("next", "Next trick", function()
        startTrick(r)
        respond(s, r)
      end)
    end
  elseif turn == b.viewer then
    b.status("Tap a marked card or drag it to the bottom of the trick.")
  else
    b.status(seats[turn] .. " to play.")
  end
  score(r, b)
  return
end

Cards.play({
  title = "Schafkopf", seats = 4, width = 8, height = 4, deal = deal, view = view,
  valid = function(s) return replay(s) ~= nil end,
  rules = "Choose a contract in seat order or pass. Four passes redeal. Computers fill empty seats. "
    .. "South leads first and advances between tricks. No auction, doubling or stakes. "
    .. "Follow the led suit if possible. All trumps form one suit. The highest trump wins, otherwise the highest card of the led suit. The winner leads next.\n\n"
    .. "**Rufspiel** · Call a missing ace in a plain suit you hold. Hearts are trump. The called ace must follow its suit and cannot be discarded before trick eight. "
    .. "Its holder may lead the ace or, with four or more plain cards of that suit, lead a lower one (Davonlaufen). The ace is then unrestricted.\n\n"
    .. "**Solo** · Play alone with a chosen trump suit. In both Solo and Rufspiel, queens (Ober) outrank jacks (Unter), "
    .. "each in ♣ ♠ ♥ ♦ order (Eichel, Gras, Herz, Schellen). Then come A, 10, K, 9, 8, 7 of trumps. "
    .. "**Wenz** · Play alone with only jacks as trumps. Queens rank between K and 9.\n\n"
    .. "A, 10, K, Q, J earn 11, 10, 4, 3, 2 points. Declarers need 61 of 120. Defenders win ties. "
    .. "Schneider means 30 or fewer for declarers or below 30 for defenders. All eight tricks win Schwarz.",
})
