--!nolint UnknownGlobal

local seats = {"South", "West", "North", "East"}
local positions = {{3, 2}, {2, 1}, {3, 0}, {4, 1}}
local points = {[1] = 11, [10] = 10, [13] = 4, [12] = 3, [11] = 2, [9] = 0}
local trumps = {}
for i, card in ipairs({
  "diamond-9", "diamond-king", "diamond-10", "diamond-ace",
  "diamond-jack", "heart-jack", "spade-jack", "club-jack",
  "diamond-queen", "heart-queen", "spade-queen", "club-queen", "heart-10",
}) do
  trumps[card] = 20 + i
end

local function value(card)
  return points[Cards.rank(card)]
end

local function group(card)
  return trumps[card] and "trump" or Cards.suit(card)
end

local function strength(card, first)
  if trumps[card] then return trumps[card] end
  return group(card) == group(first) and value(card) or -1
end

local function follow(hand, trick)
  if #trick == 0 then return nil end
  local led = group(trick[1])
  for _, card in ipairs(hand) do
    if group(card) == led then return led end
  end
  return nil
end

local function seatAt(lead, i)
  return (lead + i - 2) % 4 + 1
end

local function size(variant)
  return variant == "short" and 10 or 12
end

local function deal(deck, variant)
  local cards, hands = {}, {{}, {}, {}, {}}
  for _, card in ipairs(deck) do
    if value(card) and (variant ~= "short" or Cards.rank(card) ~= 9) then
      table.insert(cards, card)
      table.insert(cards, card)
    end
  end
  for i, card in ipairs(Setonix.collections.shuffle(cards)) do
    table.insert(hands[seatAt(1, i)], card)
  end
  for seat, hand in ipairs(hands) do
    if Cards.human(seat) then
      table.sort(hand, function(a, b)
        if group(a) ~= group(b) then return group(a) > group(b) end
        return strength(a, a) > strength(b, b)
      end)
    end
  end
  return {deal = hands, tricks = {Setonix.collections.copy({})}}
end

local function play(r, card)
  local seat = seatAt(r.lead, #r.trick + 1)
  local hand = r.hands[seat]
  local index, required = table.find(hand, card), follow(hand, r.trick)
  if not index or (required and group(card) ~= required) then return false end
  table.insert(r.trick, table.remove(hand, index))
  if card == "club-queen" then r.shown[seat] = true end
  r.pot += value(card)
  local high = strength(card, r.trick[1])
  -- The earlier copy wins a tie, even with both tens of hearts.
  if high > r.high then r.winner, r.high = seat, high end
  if #r.trick == 4 then
    r.score[r.winner] += r.pot
    if r.wedding and not r.resolved then
      if r.winner ~= r.wedding then r.re[r.winner], r.resolved = true, true end
      if r.number == 3 then r.resolved = true end
    end
  end
  return true
end

local function newTrick(r)
  r.lead, r.number = r.winner, r.number + 1
  r.trick, r.pot, r.high, r.winner = Setonix.collections.copy({}), 0, -1, nil
end

-- A saved deal and its public plays suffice to reconstruct all points, legal
-- hands and partnerships. Reject impossible plays instead of trusting totals.
local function replay(s, variant)
  local n = size(variant)
  if type(s.deal) ~= "table" or #s.deal ~= 4 or type(s.tricks) ~= "table"
    or #s.tricks < 1 or #s.tricks > n then return nil end
  local counts = {}
  local r = {hands = {}, re = {false, false, false, false}, shown = {},
    score = {0, 0, 0, 0}, number = 0, winner = 1, trick = nil, lead = nil}
  for seat, hand in ipairs(s.deal) do
    if type(hand) ~= "table" or #hand ~= n then return nil end
    r.hands[seat] = Setonix.collections.copy(hand)
    for _, card in ipairs(hand) do
      if not value(card) or (n == 10 and Cards.rank(card) == 9) then return nil end
      counts[card] = (counts[card] or 0) + 1
      if counts[card] > 2 then return nil end
      if card == "club-queen" then
        if r.re[seat] then r.wedding = seat end
        r.re[seat] = true
      end
    end
  end
  for number, trick in ipairs(s.tricks) do
    if type(trick) ~= "table" or #trick > 4 or (number < #s.tricks and #trick ~= 4) then return nil end
    newTrick(r)
    for _, card in ipairs(trick) do
      if not play(r, card) then return nil end
    end
  end
  if #r.trick < 4 and not Cards.human(seatAt(r.lead, #r.trick + 1)) then return nil end
  return r
end

local function knowsTeams(r, seat)
  if r.wedding then return r.resolved end
  local known = 0
  for i = 1, 4 do
    if r.shown[i] or (i == seat and r.re[i]) then known += 1 end
  end
  return known == 2
end

local function choose(r, seat)
  local hand = r.hands[seat]
  local required = follow(hand, r.trick)
  -- Use only the bot's own cards and what the table has revealed.
  local ally = r.winner and knowsTeams(r, seat) and r.re[r.winner] == r.re[seat]
  local best, cost = nil, math.huge
  for _, card in ipairs(hand) do
    if not required or group(card) == required then
      local bid = value(card) + (trumps[card] or 0)
      if not r.winner then
        if not trumps[card] and value(card) == 11 then bid = -1 end
      elseif ally then
        bid = -value(card)
      elseif strength(card, r.trick[1]) > r.high then
        bid = strength(card, r.trick[1]) - 40
      end
      if bid < cost then best, cost = card, bid end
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

local function teams(r, b)
  if r.wedding and not r.resolved then
    local hint = r.wedding == b.viewer and "The first other winner in tricks 1–3 joins you."
      or "Take a trick before the fourth to join Re."
    b.status("**Hochzeit · " .. seats[r.wedding] .. "** · " .. hint)
    return
  end
  local own = r.re[b.viewer] and "Re" or "Kontra"
  if not knowsTeams(r, b.viewer) then
    local line = "You play **" .. own .. "**. Watch for Q♣."
    for i = 1, 4 do
      if i ~= b.viewer and r.shown[i] then line ..= " " .. seats[i] .. " showed Q♣." end
    end
    b.status(line)
    return
  end
  local re, kontra, reScore, kontraScore = {}, {}, 0, 0
  for i, name in ipairs(seats) do
    table.insert(r.re[i] and re or kontra, name)
    if r.re[i] then reScore += r.score[i] else kontraScore += r.score[i] end
  end
  b.status((#re == 1 and "**Re solo**" or "**Re**") .. " · " .. table.concat(re, " & ") .. " · " .. reScore .. "  \n"
    .. "**Kontra** · " .. table.concat(kontra, " & ") .. " · " .. kontraScore)
  if #r.trick == 4 and #r.hands[b.viewer] == 0 then
    local winning = reScore >= 121 and "Re" or "Kontra"
    b.finish((own == winning and "You win" or "You lose") .. " · Re " .. reScore .. " – " .. kontraScore .. " Kontra", own == winning, own == "Re" and reScore or kontraScore)
  end
end

local function view(s, b, variant)
  local r = replay(s, variant)
  local complete = #r.trick == 4
  local turn = complete and 1 or seatAt(r.lead, #r.trick + 1)
  b.turn(turn)
  local hand = r.hands[b.viewer]
  local required = follow(hand, r.trick)
  -- The viewer sits below the trick on every device.
  local function position(seat) return positions[(seat - b.viewer) % 4 + 1] end
  for i, card in ipairs(r.trick) do
    local cell = position(seatAt(r.lead, i))
    b.card(cell[1], cell[2], card)
  end
  for i, card in ipairs(hand) do
    local x, y = (i - 1) % 7, 3 + math.floor((i - 1) / 7)
    b.card(x, y, card)
    if not complete and turn == b.viewer and (not required or group(card) == required) then
      local function submit()
        assert(play(r, card))
        respond(s, r)
      end
      b.mark(x, y, "move")
      b.tap(x, y, submit)
      b.move(x, y, 3, 2, submit)
    end
  end
  b.status("You are **" .. seats[b.viewer] .. "**.")
  b.status("**Trick " .. r.number .. " of " .. size(variant) .. "** · " .. seats[r.lead] .. " leads")
  if complete then
    local cell = position(r.winner)
    b.mark(cell[1], cell[2], "selection")
    b.status(seats[r.winner] .. " takes " .. r.pot .. " points.")
    if #hand > 0 and turn == b.viewer then
      b.action("next", "Next trick", function()
        newTrick(r)
        respond(s, r)
      end)
    end
  elseif turn ~= b.viewer then
    b.status(seats[turn] .. " to play.")
  elseif required then
    b.status("Follow " .. (required == "trump" and "trump" or required .. "s") .. " with a marked card.")
  else
    b.status("Tap a card or drag it to the bottom of the trick.")
  end
  teams(r, b)
  b.status("South " .. r.score[1] .. " · West " .. r.score[2] .. " · North " .. r.score[3] .. " · East " .. r.score[4])
end

Cards.play({
  title = "Doppelkopf", seats = 4, width = 7, height = 5, deal = deal, view = view,
  variants = {{id = "classic", label = "With nines"}, {id = "short", label = "Without nines"}},
  valid = function(s, variant) return replay(s, variant) ~= nil end,
  rules = "Computers fill empty seats. South opens and advances between tricks. Follow the led suit if possible. All trumps form a separate suit. "
    .. "The highest trump wins, otherwise the highest card of the led suit. The first copy wins ties. The winner leads next.\n\n"
    .. "**Trumps**, high to low · 10♥, queens then jacks (each ♣ ♠ ♥ ♦), then A♦ 10♦ K♦ 9♦. "
    .. "Plain suits rank A, 10, K, 9. The short deck omits nines.\n\n"
    .. "The two Q♣ holders play **Re** against **Kontra**. Both in one hand trigger an automatic Hochzeit. "
    .. "The first other winner in tricks 1–3 joins Re. Otherwise the holder plays alone.\n\n"
    .. "A, 10, K, Q, J, 9 earn 11, 10, 4, 3, 2, 0 points. Re needs 121 of 240. Kontra wins a tie. "
    .. "Single deal without bids, optional solos, bonuses or tournament scoring.",
})
