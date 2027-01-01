--!nolint UnknownGlobal

local seats = {"You", "West", "North", "East"}

local function score(hand, variant)
  local rank = Cards.rank(hand[1])
  if Cards.rank(hand[2]) == rank and Cards.rank(hand[3]) == rank then
    return rank == 1 and variant == "fire" and 32 or 30.5
  end
  local totals, best = {}, 0
  for _, card in ipairs(hand) do
    local suit, value = Cards.suit(card), Cards.rank(card)
    totals[suit] = (totals[suit] or 0) + (value == 1 and 11 or math.min(value, 10))
    best = math.max(best, totals[suit])
  end
  return best
end

local function inDeck(card)
  return Cards.rank(card) == 1 or Cards.rank(card) >= 7
end

local function deal(deck, variant)
  local stock = {}
  for _, card in ipairs(deck) do
    if inDeck(card) then table.insert(stock, card) end
  end
  local function three()
    return {table.remove(stock), table.remove(stock), table.remove(stock)}
  end
  local s = {stock = stock, hands = {}, center = three(), turns = 0, passes = 0, done = false}
  for seat = 1, 4 do
    s.hands[seat] = three()
    if score(s.hands[seat], variant) >= 31 then s.done = true end
  end
  return s
end

local function valid(s, variant)
  local seen, instant = {}, false
  if type(s.hands) ~= "table" or #s.hands ~= 4
    or not Cards.isPile(s.stock, 17, seen) or #s.stock % 3 ~= 2
    or not Cards.isPile(s.center, 3, seen) or #s.center ~= 3
    or type(s.done) ~= "boolean" or s.knock ~= nil and not seats[s.knock]
    or s.actor ~= nil and (not seats[s.actor] or not Cards.human(s.actor))
    or type(s.turns) ~= "number" or s.turns < 0 or s.turns % 1 ~= 0
    or type(s.passes) ~= "number" or s.passes < 0 or s.passes > 3 or s.passes % 1 ~= 0 then return false end
  for i = 1, 4 do
    local hand = s.hands[i]
    if not Cards.isPile(hand, 3, seen) or #hand ~= 3 then return false end
    if score(hand, variant) >= 31 then instant = true end
  end
  for card in pairs(seen) do if not inDeck(card) then return false end end
  if s.done then return instant or s.knock ~= nil or #s.stock == 2 end
  return not instant and s.knock ~= (s.actor or 1)
end

-- Each computer compares the ten possible exchanges with its own hand.
local function choose(s, seat, variant)
  local hand = s.hands[seat]
  local best = score(hand, variant)
  local action, give, take
  if score(s.center, variant) > best then best, action = score(s.center, variant), "all" end
  for i, card in ipairs(hand) do
    for j, candidate in ipairs(s.center) do
      hand[i] = candidate
      local points = score(hand, variant)
      hand[i] = card
      if points > best then best, action, give, take = points, "one", i, j end
    end
  end
  if action then return action, give, take end
  if not s.knock and (best >= 27 or s.turns >= 4) then return "knock" end
  return "pass"
end

local function act(s, seat, variant, action, give, take)
  local hand = s.hands[seat]
  if action == "pass" then
    if s.knock then return end
    s.passes += 1
    if s.passes == 4 then
      s.passes = 0
      if #s.stock < 3 then
        s.done = true
        return
      end
      for i = 1, 3 do s.center[i] = table.remove(s.stock) end
    end
    return
  end
  s.passes = 0
  if action == "knock" then
    s.knock = seat
  elseif action == "all" then
    s.hands[seat], s.center = s.center, hand
  else
    hand[give], s.center[take] = s.center[take], hand[give]
  end
  if score(s.hands[seat], variant) >= 31 then s.done = true end
end

local function turn(s, variant, action, give, take)
  local actor = s.actor or 1
  if actor == 1 then s.turns += 1 end
  act(s, actor, variant, action, give, take)
  for step = 1, 4 do
    if s.done then return end
    local seat = (actor + step - 1) % 4 + 1
    if s.knock == seat then
      s.done = true
      return
    end
    if Cards.human(seat) then
      s.actor = seat
      return
    end
    act(s, seat, variant, choose(s, seat, variant))
  end
end

local function view(s, b, variant)
  local actor = s.actor or 1
  b.turn(actor)
  local function name(seat) return seats[(seat - b.viewer) % 4 + 1] end
  local function other(offset) return s.hands[(b.viewer + offset - 1) % 4 + 1] end
  local hand = s.hands[b.viewer]
  for i = 1, 3 do
    b.card(i, 0, s.done and other(2)[i] or true)
    b.card(0, i, s.done and other(1)[i] or true)
    b.card(4, i, s.done and other(3)[i] or true)
    if not s.done then
      b.orient(0, i, 1)
      b.orient(4, i, -1)
    end
    b.card(i, 2, s.center[i])
    b.card(i, 4, hand[i])
  end
  if s.done then
    local low, high, losses = 32, 0, {}
    for i, cards in ipairs(s.hands) do
      local points = score(cards, variant)
      low, high = math.min(low, points), math.max(high, points)
      b.status(name(i) .. " · " .. points)
    end
    for i, cards in ipairs(s.hands) do
      local points = score(cards, variant)
      if high == 32 and points < 32 or high < 32 and points == low then table.insert(losses, name(i)) end
    end
    b.finish(low == high and "All hands tie." or
      ((high == 32 and "Feuer! " or "") .. "Lost this deal · " .. table.concat(losses, ", ")),
      low ~= high and not table.find(losses, name(b.viewer)))
    return
  end
  b.status("**Your score · " .. score(hand, variant) .. "**  ·  Stock " .. #s.stock)
  if actor ~= b.viewer then
    if s.knock then b.status(name(s.knock) .. " knocked.") end
    b.status(name(actor) .. " to play.")
    return
  end
  if s.knock then
    b.status(name(s.knock) .. " knocked. This is your last turn.")
  else
    b.status("Consecutive passes · " .. s.passes .. " of 4")
    b.action("knock", "Knock", function() turn(s, variant, "knock") end)
  end
  b.status("Drag a bottom card to the middle, or tap both cards.")
  for i = 1, 3 do
    for j = 1, 3 do
      b.move(i, 4, j, 2, function() turn(s, variant, "one", i, j) end)
    end
  end
  b.action("swap", "Swap all", function() turn(s, variant, "all") end)
  b.action("pass", s.knock and "Stand" or "Pass", function() turn(s, variant, "pass") end)
end

Cards.play({
  title = "Schwimmen", width = 5, height = 5, seats = 4,
  variants = {{id = "classic", label = "Classic"}, {id = "fire", label = "Feuer"}},
  rules = function(variant)
    return "Avoid the lowest score in one deal of sevens through aces. Count your best suit. "
      .. "Aces count 11, faces 10. Three of a kind scores 30½. A 31 ends play immediately. "
      .. (variant == "fire" and "Three aces end play at 32 and everyone else loses. " or "")
      .. "Swap one or all three cards, pass, or knock. Four straight passes replace the middle, "
      .. "ending play if the stock runs short. A knock gives each other hand one final turn."
  end,
  deal = deal, valid = valid, view = view,
})
