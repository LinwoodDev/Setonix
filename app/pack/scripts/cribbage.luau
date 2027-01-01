--!nolint UnknownGlobal

local function value(card) return math.min(Cards.rank(card), 10) end

-- Count only the longest runs. A repeated rank offers another choice of card
-- at that position, so e.g. 3-3-4-4-5 gives four distinct runs of three.
local function countHand(hand, starter, crib)
  local ranks, sums = table.create(13, 0), table.create(16, 0)
  local pairs, runs, flush, nobs = 0, 0, 4, 0
  sums[1] = 1 -- One empty subset totals zero.
  for i = 1, starter and 5 or 4 do
    local card = hand[i] or starter
    local rank, cost = Cards.rank(card), value(card)
    pairs += 2 * ranks[rank]
    ranks[rank] += 1
    for total = 15, cost, -1 do sums[total + 1] += sums[total - cost + 1] end
    if i < 5 then
      if Cards.suit(card) ~= Cards.suit(hand[1]) then flush = 0 end
      if starter and rank == 11 and Cards.suit(card) == Cards.suit(starter) then nobs = 1 end
    elseif flush > 0 then
      flush = Cards.suit(card) == Cards.suit(hand[1]) and 5 or (crib and 0 or 4)
    end
  end
  local length, choices = 0, 1
  for _, count in ipairs(ranks) do
    if count == 0 then
      length, choices = 0, 1
    else
      length += 1
      choices *= count
      if length >= 3 then runs = length * choices end
    end
  end
  local fifteens = 2 * sums[16]
  local total = fifteens + pairs + runs + flush + nobs
  if not starter then return total end
  local parts = {}
  for i, points in ipairs({fifteens, pairs, runs, flush, nobs}) do
    if points > 0 then
      table.insert(parts, ({"Fifteens", "Pairs", "Runs", "Flush", "Nobs"})[i] .. " " .. points)
    end
  end
  return total, table.concat(parts, " · ")
end

-- Pick the best four without seeing the starter or the opponent's discards.
local function keep(cards, ownCrib)
  local best = -math.huge
  local kept, thrown
  for i = 1, 5 do
    for j = i + 1, 6 do
      local hand, a, b = {}, cards[i], cards[j]
      for k, card in ipairs(cards) do
        if k ~= i and k ~= j then table.insert(hand, card) end
      end
      local bonus = (Cards.rank(a) == Cards.rank(b) or value(a) + value(b) == 15) and 2 or 0
      if value(a) == 5 or value(b) == 5 then bonus += 1 end
      local score = countHand(hand) + (ownCrib and bonus or -bonus) / 2
      if score > best then best, kept, thrown = score, hand, {a, b} end
    end
  end
  return kept, thrown
end

local function canPlay(hand, count)
  for _, card in ipairs(hand) do if value(card) + count <= 31 then return true end end
  return false
end

-- A pegging run is a contiguous suffix, possibly out of rank order.
local function peg(pile, count, card)
  local total, rank = count + value(card), Cards.rank(card)
  local points = (total == 15 or total == 31) and 2 or 0
  local same, run, low, high, seen = 1, 0, rank, rank, {[rank] = true}
  for i = #pile, 1, -1 do
    if Cards.rank(pile[i]) ~= rank then break end
    same += 1
  end
  for i = #pile, 1, -1 do
    local nextRank = Cards.rank(pile[i])
    if seen[nextRank] then break end
    seen[nextRank] = true
    low, high = math.min(low, nextRank), math.max(high, nextRank)
    local n = #pile - i + 2
    if n >= 3 and high - low + 1 == n then run = n end
  end
  local reason = same > 1 and ({"", "pair", "triple", "four alike"})[same] or (run > 0 and "run" or "")
  return points + same * (same - 1) + run, reason
end

local function choose(hand, pile, count)
  local best = -math.huge
  local selected
  for _, card in ipairs(hand) do
    local total = count + value(card)
    if total <= 31 then
      local score = peg(pile, count, card)
      if total == 5 or total == 21 then score -= 0.5 end
      if score > best then best, selected = score, card end
    end
  end
  return selected
end

local function start(s, deck, dealer, scores)
  s.dealer, s.scores, s.moves = dealer, scores, Setonix.collections.copy({})
  s.hand, s.cpu = {}, {}
  for i = 1, 6 do s.hand[i], s.cpu[i] = deck[i * 2 - 1], deck[i * 2] end
  local function byRank(a, b) return Cards.rank(a) < Cards.rank(b) end
  table.sort(s.hand, byRank)
  if Cards.human(2) then table.sort(s.cpu, byRank) end
  s.starter = deck[13]
  return s
end

local function without(cards, a, b)
  local kept = {}
  for _, card in ipairs(cards) do
    if card ~= a and card ~= b then table.insert(kept, card) end
  end
  return kept
end

-- Replay the discards in seat order, then pegging in actual play order.
-- The original save field 'cpu' also stores seat two's cards in a human game.
local function resolve(s, variant, viewer)
  local two = Cards.human(2)
  local names = {viewer == 1 and "You" or "Seat 1", viewer == 2 and "You" or (two and "Seat 2" or "CPU")}
  local target = variant == "match" and 121 or math.huge
  local r = {scores = {s.scores[1], s.scores[2]}, log = {}, pile = {}, count = 0,
    names = names, hands = {s.hand, s.cpu}, turn = 1}
  if #s.moves < 2 then return r end
  local hand = without(s.hand, s.moves[1], s.moves[2])
  if two and #s.moves < 4 then
    r.hands[1], r.turn = hand, 2
    return r
  end
  local function award(seat, points, message)
    r.scores[seat] += points
    if r.scores[seat] >= target then r.winner = seat end
    table.insert(r.log, message .. (points > 0 and (" **+" .. points .. "**") or ""))
  end
  local second, crib
  if two then
    second = without(s.cpu, s.moves[3], s.moves[4])
    crib = {s.moves[3], s.moves[4]}
  else
    second, crib = keep(s.cpu, s.dealer == 2)
  end
  crib[3], crib[4] = s.moves[1], s.moves[2]
  r.kept, r.crib = {hand, second}, crib
  r.hands = {table.clone(hand), table.clone(second)}
  if Cards.rank(s.starter) == 11 then
    award(s.dealer, 2, names[s.dealer] .. " · Jack starter")
  end
  local pone = 3 - s.dealer
  local seat, index = pone, two and 5 or 3
  while not r.winner and (#r.hands[1] + #r.hands[2] > 0) do
    local current, other = r.hands[seat], 3 - seat
    local card
    if Cards.human(seat) then
      if index > #s.moves then
        r.turn = seat
        return r
      end
      card = s.moves[index]
      if not table.find(current, card) or r.count + value(card) > 31 then return nil end
      index += 1
    else
      card = choose(current, r.pile, r.count)
    end
    local points, kind = peg(r.pile, r.count, card)
    table.remove(current, table.find(current, card))
    table.insert(r.pile, card)
    r.count += value(card)
    award(seat, points, names[seat] .. " · " .. Cards.label(card) .. " → " .. r.count
      .. (kind ~= "" and " " .. kind or ""))
    if r.winner then break end
    if canPlay(r.hands[other], r.count) then
      seat = other
    elseif canPlay(current, r.count) then
      table.insert(r.log, names[other] .. " · Go")
    else
      -- 31 has already scored two. It never gives an extra last-card point.
      if r.count < 31 then award(seat, 1, names[seat] .. " · Last card") end
      r.count, r.pile = 0, {}
      if #r.hands[other] > 0 then seat = other end
    end
  end
  if index <= #s.moves then return nil end
  if r.winner then return r end
  r.show = true
  for i, player in ipairs({pone, s.dealer, s.dealer}) do
    local isCrib = i == 3
    if isCrib then r.showCrib = true end
    local total, parts = countHand(isCrib and crib or r.kept[player], s.starter, isCrib)
    award(player, total, "**" .. names[player] .. (isCrib and " · Crib" or " · Hand") .. "** · "
      .. (total > 0 and parts or "0"))
    if r.winner then break end
  end
  if variant == "single" then
    r.winner = r.scores[1] == r.scores[2] and 0 or (r.scores[1] > r.scores[2] and 1 or 2)
  end
  return r
end

local function valid(s, variant)
  local seen = {}
  if (s.dealer ~= 1 and s.dealer ~= 2) or type(s.scores) ~= "table" or #s.scores ~= 2
    or not Cards.isPile(s.hand, 6, seen) or #s.hand ~= 6
    or not Cards.isPile(s.cpu, 6, seen) or #s.cpu ~= 6
    or not Cards.isCard(s.starter) or seen[s.starter]
    or not Cards.isPile(s.moves, Cards.human(2) and 12 or 6) then return false end
  for _, score in ipairs(s.scores) do
    if type(score) ~= "number" or score < 0 or score >= 121 or score % 1 ~= 0
      or (variant == "single" and score ~= 0) then return false end
  end
  for i = 1, math.min(#s.moves, Cards.human(2) and 4 or 2) do
    if not table.find(i <= 2 and s.hand or s.cpu, s.moves[i]) then return false end
  end
  return resolve(s, variant, 1) ~= nil
end

local function view(s, b, variant)
  local me, other = b.viewer, 3 - b.viewer
  local r = resolve(s, variant, me)
  b.turn(r.turn)
  local discard, active = not r.kept, me == r.turn
  b.status("**You " .. r.scores[me] .. " · " .. r.names[other] .. " " .. r.scores[other]
    .. "**  \nDealer and crib · " .. r.names[s.dealer])
  b.card(7, 0, discard or s.starter)
  if r.show then
    if r.showCrib then
      for i, card in ipairs(r.crib) do b.card(i - 1, 1, card) end
      b.status("Count complete. Top · " .. r.names[other] .. ", middle · crib, bottom · you. The starter is at top right.")
    end
    if active and not r.winner then
      b.action("next", "Next hand", function() start(s, Cards.deck(), 3 - s.dealer, r.scores) end)
    end
  else
    b.card(7, 2, true)
    for i, card in ipairs(r.pile) do b.card(i - 1, 1, card) end
    if not active and not r.winner then
      b.status("Waiting for " .. r.names[r.turn] .. (discard and " to discard." or " to play at " .. r.count .. "."))
    elseif discard then
      b.status("**Choose two cards for the crib.** Tap the selected card again to undo your first choice.")
    elseif not r.winner then
      b.status("**Count " .. r.count .. " / 31** · Play a marked card. Go is automatic.")
    end
  end
  local hands = r.show and r.kept or r.hands
  for i, card in ipairs(hands[other]) do b.card(i - 1, 0, r.show and card or true) end
  for i, card in ipairs(hands[me]) do
    local x = i - 1
    b.card(x, 2, card)
    if active and not r.winner and not r.show and (discard or r.count + value(card) <= 31) then
      local selected = discard and s.moves[2 * me - 1] == card
      local function select()
        if selected then table.remove(s.moves)
        else table.insert(s.moves, card) end
      end
      b.mark(x, 2, selected and "selection" or "move")
      b.tap(x, 2, select)
      b.move(x, 2, discard and 7 or #r.pile, discard and 2 or 1, select)
    end
  end
  if #r.log > 0 then b.status(table.concat(r.log, "  \n")) end
  if r.winner then
    b.finish(r.winner == 0 and "Tie!" or (r.winner == me and "You win!" or r.names[other] .. " wins."), r.winner == me, r.scores[me])
  end
end

Cards.play({
  title = "Cribbage", seats = 2, width = 8, height = 3, valid = valid, view = view,
  variants = {{id = "match", label = "First to 121"}, {id = "single", label = "Single hand"}},
  deal = function(deck) return start({}, deck, math.random(1, 2), {0, 0}) end,
  rules = function(variant)
    local goal = variant == "match" and "Reach 121 first. Dealers alternate. Next hand keeps the scores."
      or "Win one hand by scoring more than your opponent."
    return goal .. " Each player puts two of six cards in the dealer’s crib. A jack starter earns the dealer 2. "
      .. "The nondealer leads. Aces count 1, court cards 10. Play up to 31. Score 2 at 15 or 31, "
      .. "2/6/12 for two, three or four matching ranks in a row, and one per card in the longest trailing run, in any order. "
      .. "When neither can play, score 1 for the last card unless it made 31. Reset the count and the opponent leads if able.\n\n"
      .. "Count the nondealer, dealer, then crib with the starter. Each pair and each sum of 15 earns 2. "
      .. "Count each longest run of at least three, including repeats from duplicate ranks. Four suited cards earn 4, "
      .. "or 5 with a matching starter. The crib needs all five. A jack matching the starter’s suit earns 1 for nobs."
  end,
})
