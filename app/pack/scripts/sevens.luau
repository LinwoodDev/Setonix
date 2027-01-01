--!nolint UnknownGlobal

local suits = {"diamond", "club", "heart", "spade"}

local function lane(card)
  return table.find(suits, Cards.suit(card))
end

-- Each suit is a continuous run, kept in ascending order from ace to king.
local function playable(runs, card)
  if #runs[1] == 0 then return card == "diamond-7" end
  local run = runs[lane(card)]
  local rank = Cards.rank(card)
  if #run == 0 then return rank == 7 end
  return rank == Cards.rank(run[1]) - 1 or rank == Cards.rank(run[#run]) + 1
end

local function place(runs, hand, index)
  local card = table.remove(hand, index)
  local run = runs[lane(card)]
  table.insert(run, Cards.rank(card) < 7 and 1 or #run + 1, card)
end

-- Prefer a move that unlocks more of our own cards on the same side.
local function choose(runs, hand)
  local best, score = nil, -1
  for index, card in ipairs(hand) do
    if playable(runs, card) then
      local rank = Cards.rank(card)
      local blocked = 0
      for _, other in ipairs(hand) do
        if Cards.suit(other) == Cards.suit(card) and
          ((rank <= 7 and Cards.rank(other) < rank) or (rank >= 7 and Cards.rank(other) > rank)) then
          blocked += 1
        end
      end
      if blocked > score then best, score = index, blocked end
    end
  end
  return best
end

local function advance(s, first)
  for seat = first, 4 do
    if Cards.human(seat) then
      s.seat = seat
      return
    end
    local hand = s.hands[seat]
    local index = choose(s.runs, hand)
    if index then
      place(s.runs, hand, index)
      if #hand == 0 then return end
    end
  end
  s.seat = 1
end

local function deal(deck)
  local s = {hands = {}, runs = {}}
  for i = 1, 4 do
    s.hands[i] = Setonix.collections.copy({})
    s.runs[i] = Setonix.collections.copy({})
  end
  local first
  for i, card in ipairs(deck) do
    local seat = (i - 1) % 4 + 1
    table.insert(s.hands[seat], card)
    if card == "diamond-7" then first = seat end
  end
  for i, hand in ipairs(s.hands) do
    if Cards.human(i) then
      table.sort(hand, function(a, b)
        if lane(a) == lane(b) then return Cards.rank(a) < Cards.rank(b) end
        return lane(a) < lane(b)
      end)
    end
  end
  advance(s, first)
  return s
end

local function valid(s)
  if type(s) ~= "table" or type(s.hands) ~= "table" or #s.hands ~= 4
    or type(s.runs) ~= "table" or #s.runs ~= 4 then
    return false
  end
  local seen, count, winners = {}, 0, 0
  for i = 1, 4 do
    local hand, run = s.hands[i], s.runs[i]
    if not Cards.isPile(hand, 13, seen) or not Cards.isPile(run, 13, seen) then return false end
    count += #hand + #run
    if #hand == 0 then winners += 1 end
    if #run > 0 then
      if #s.runs[1] == 0 or not table.find(run, suits[i] .. "-7") then return false end
      for j, card in ipairs(run) do
        if lane(card) ~= i or Cards.rank(card) ~= Cards.rank(run[1]) + j - 1 then return false end
      end
    end
  end
  local seat = s.seat or 1
  return Cards.human(seat) and count == 52 and winners <= 1
    and (#s.runs[1] > 0 or table.find(s.hands[seat], "diamond-7") ~= nil)
end

local function anchor(i)
  return 1 + (i - 1) % 2 * 4, math.floor((i - 1) / 2)
end

local function view(s, b)
  local active = s.seat or 1
  b.turn(active)
  for i, run in ipairs(s.runs) do
    local x, y = anchor(i)
    b.card(x, y, #run == 0 and suits[i] or suits[i] .. "-7")
    if #run > 0 then
      if Cards.rank(run[1]) < 7 then b.card(x - 1, y, run[1]) end
      if Cards.rank(run[#run]) > 7 then b.card(x + 1, y, run[#run]) end
    end
  end
  local hand = s.hands[b.viewer]
  local function name(seat)
    if b.viewer == seat then return "You" end
    return Cards.human(seat) and "Seat " .. seat or "CPU " .. (seat - 1)
  end
  local winner
  local counts = {}
  for seat, cards in ipairs(s.hands) do
    if #cards == 0 then winner = seat end
    table.insert(counts, name(seat) .. " " .. #cards)
  end
  local canPlay = false
  for index, card in ipairs(hand) do
    local x, y = (index - 1) % 7, 3 + math.floor((index - 1) / 7)
    b.card(x, y, card)
    if not winner and active == b.viewer and playable(s.runs, card) then
      canPlay = true
      local function play()
        place(s.runs, hand, index)
        if #hand > 0 then advance(s, active % 4 + 1) end
      end
      local column, row = anchor(lane(card))
      b.mark(x, y, "move")
      b.tap(x, y, play)
      b.move(x, y, column + math.sign(Cards.rank(card) - 7), row, play)
    end
  end
  b.status("Cards left · " .. table.concat(counts, " · "))
  if winner then
    b.finish(winner == b.viewer and "You win!" or name(winner) .. " wins.", winner == b.viewer)
  elseif active ~= b.viewer then
    b.status(name(active) .. " to play.")
  elseif canPlay then
    b.status(#s.runs[1] == 0 and "Tap the 7♦ to open." or "Tap a highlighted card in your hand.")
  else
    b.status("No legal card. Pass to the next player.")
    b.action("pass", "Pass", function() advance(s, active % 4 + 1) end)
  end
end

Cards.play({
  title = "Sevens", seats = 4, width = 7, height = 5,
  rules = "Be the first to empty your hand. The 7♦ opens. Each turn, start another suit with its seven or extend a run by one rank. Aces are low. Pass only if blocked.\n\n"
    .. "Tap a marked card or drag it to its suit. The seven sits in the middle, with lower ranks to the left and higher ranks to the right. Only the ends of each run stay visible.",
  deal = deal, valid = valid, view = view,
})
