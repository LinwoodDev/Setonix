--!nolint UnknownGlobal

local directions = {"left", "right", "across"}
local offsets = {1, -1, 2}
local rules = {restricted = "heart"}

local function penalty(card)
  if card == "spade-queen" then return 13 end
  return Cards.suit(card) == "heart" and 1 or 0
end

-- Called only when there is no obligation to follow the opening suit.
function rules.opening(hand, trick)
  if #trick == 0 then return function(card) return card == "club-2" end end
  for _, card in ipairs(hand) do
    if penalty(card) == 0 then return function(c) return penalty(c) == 0 end end
  end
  return function() return true end
end

function rules.cost(card, _, takes)
  -- Try to duck the trick. Discard points first when unable to win.
  if not takes then return -Tricks.rank(card) - 15 * penalty(card) end
  return Tricks.rank(card) + 15 * penalty(card)
end

function rules.win(s, seat)
  s.receipts = nil
  for _, card in ipairs(s.trick) do s.points[seat] += penalty(card) end
  if #s.hands[1] > 0 then return end
  local moon = table.find(s.points, 26)
  for i = 1, 4 do
    local amount = moon and (moon == i and 0 or 26) or s.points[i]
    s.scores[i] += amount
  end
end

local function begin(s)
  for i, hand in ipairs(s.hands) do
    if table.find(hand, "club-2") then s.lead = i end
  end
  Tricks.advance(s, rules)
end

local function start(s, pack)
  Tricks.deal(s, pack, 1)
  s.points, s.broken = {0, 0, 0, 0}, false
  s.number += 1
  if s.number % 4 == 0 then
    begin(s)
  else
    s.selected = Setonix.collections.copy({})
    s.passed = Setonix.collections.copy({})
  end
end

local function deal(pack)
  local s = {scores = {0, 0, 0, 0}, number = 0}
  start(s, pack)
  return s
end

local function risk(card)
  local rank = Tricks.rank(card)
  if Cards.suit(card) == "spade" and rank >= 12 then return 30 - rank end
  return rank
end

local function exchange(s, offset)
  -- Keep confirmed choices private until every human has committed.
  local passed = s.passed or Setonix.collections.copy({})
  table.insert(passed, s.selected)
  if #passed < 4 and Cards.human(#passed + 1) then
    s.passed, s.selected = passed, Setonix.collections.copy({})
    return
  end
  for i, selection in ipairs(passed) do
    local hand = s.hands[i]
    for _, card in ipairs(selection) do table.remove(hand, table.find(hand, card)) end
  end
  for i = #passed + 1, 4 do
    local cards = s.hands[i]
    table.sort(cards, function(a, b) return risk(a) < risk(b) end)
    passed[i] = {table.remove(cards), table.remove(cards), table.remove(cards)}
  end
  for i, selection in ipairs(passed) do
    local recipient = s.hands[Tricks.seat(i, offset)]
    for _, card in ipairs(selection) do table.insert(recipient, card) end
  end
  s.selected, s.passed = nil, nil
  s.receipts = {}
  for i = 1, 4 do
    if Cards.human(i) then
      Tricks.sort(s.hands[i])
      s.receipts[i] = passed[Tricks.seat(i, -offset)]
    end
  end
  begin(s)
end

local function owned(s, seat, cards, played)
  if not Cards.isPile(cards, 3) then return false end
  for _, card in ipairs(cards) do
    if not table.find(s.hands[seat], card)
      and not (played and s.trick[(seat - s.lead) % 4 + 1] == card) then return false end
  end
  return true
end

local function valid(s)
  if type(s) ~= "table" or not Tricks.valid(s, s.selected ~= nil)
    or s.trump ~= nil or s.bids ~= nil or type(s.broken) ~= "boolean"
    or not Tricks.numbers(s.points, 4, 0, 26) or not Tricks.numbers(s.scores, 4, 0, 125)
    or type(s.number) ~= "number" or s.number < 1 or s.number % 1 ~= 0 then return false end
  local total = s.points[1] + s.points[2] + s.points[3] + s.points[4]
  if total > 26 or (Tricks.played(s) == 13 and total ~= 26) then return false end
  if s.receipts then
    for i, cards in ipairs(s.receipts) do
      if not Cards.human(i) or not owned(s, i, cards, true) or #cards ~= 3 then return false end
    end
  end
  if s.selected ~= nil then
    local passed = s.passed or {}
    if s.number % 4 == 0 or #passed >= 4 or not Cards.human(#passed + 1)
      or not owned(s, #passed + 1, s.selected) then return false end
    for i, cards in ipairs(passed) do
      if not owned(s, i, cards) or #cards ~= 3 then return false end
    end
  elseif Tricks.played(s) == 0 then
    local first = #s.trick == 0 and table.find(s.hands[s.lead], "club-2") or s.trick[1] == "club-2"
    if not first then return false end
  end
  return true
end

local function passView(s, b)
  local seat = #(s.passed or {}) + 1
  b.turn(seat)
  if b.viewer ~= seat then
    Tricks.hand(s.hands[b.viewer], b)
    b.status("Your seat · " .. Tricks.seats[b.viewer] .. " · " .. Tricks.seats[seat] .. " is choosing cards.")
    return
  end
  local phase = (s.number - 1) % 4 + 1
  local target = directions[phase] .. " to " .. Tricks.seats[Tricks.seat(seat, offsets[phase])]
  b.status(Tricks.seats[seat] .. " · Pass three cards " .. target .. ". Tap to select or undo. **" .. #s.selected .. "/3**")
  Tricks.hand(s.hands[seat], b, function(card, _, x, y)
    local index = table.find(s.selected, card)
    if index then
      b.mark(x, y, "selection")
      b.tap(x, y, function() table.remove(s.selected, index) end)
    elseif #s.selected < 3 then
      b.tap(x, y, function() table.insert(s.selected, card) end)
    end
  end)
  for i, card in ipairs(s.selected) do
    b.card(1 + i, 1, card)
    b.tap(1 + i, 1, function() table.remove(s.selected, i) end)
  end
  if #s.selected == 3 then
    b.action("pass", "Pass " .. directions[phase], function() exchange(s, offsets[phase]) end)
  end
end

local function view(s, b, variant)
  b.status("**Deal " .. s.number .. "** · " .. (s.broken and "Hearts broken" or "Hearts unbroken"))
  if s.selected then
    passView(s, b)
  else
    local receipt = s.receipts and s.receipts[b.viewer]
    if receipt then
      local labels = {}
      for i, card in ipairs(receipt) do labels[i] = Cards.label(card) end
      b.status("Received " .. table.concat(labels, " · "))
    elseif s.number % 4 == 0 and Tricks.played(s) == 0 then
      b.status("Keep your hand this deal.")
    end
    Tricks.view(s, b, rules)
  end
  local rows = {"| Player | Taken | Score |", "| --- | --- | --- |"}
  for i, name in ipairs(Tricks.seats) do
    table.insert(rows, "| " .. name .. " | " .. s.points[i] .. " | " .. s.scores[i] .. " |")
  end
  b.status(table.concat(rows, "\n"))
  if Tricks.played(s) ~= 13 then return end
  local moon = table.find(s.points, 26)
  if moon then b.status(Tricks.seats[moon] .. " shot the moon! Everyone else gains 26.") end
  if variant == "single" or math.max(table.unpack(s.scores)) >= 100 then
    local low, winners = math.min(table.unpack(s.scores)), {}
    for i, score in ipairs(s.scores) do
      if score == low then table.insert(winners, Tricks.seats[i]) end
    end
    b.finish(table.concat(winners, " & ") .. (#winners == 1 and " wins" or " tie") .. " with " .. low .. " points.", #winners == 1 and s.scores[b.viewer] == low, s.scores[b.viewer])
  else
    b.action("continue", "Next deal", function() start(s, Cards.deck()) end)
  end
end

Cards.play({
  title = "Hearts", seats = 4, width = 7, height = 5, deal = deal, valid = valid, view = view,
  variants = {{id = "match", label = "Match to 100"}, {id = "single", label = "One deal"}},
  rules = function(variant)
    local goal = variant == "single" and "Lowest score after one deal wins. Pass three cards left."
      or "Lowest score wins when anyone reaches 100. Pass three left, right, across, then keep your hand. Repeat."
    return goal .. " The 2♣ opens. Follow suit if possible. Avoid points on trick one unless forced. " ..
      "The highest card of the led suit wins and leads next. Aces are high. Lead hearts only after a heart falls or if you have only hearts. " ..
      "Each heart costs 1 and Q♠ costs 13. Take all 26 and everyone else gets 26 instead."
  end,
})
