--!nolint UnknownGlobal

local Suits = {"heart", "diamond", "club", "spade"}
local Names = {heart = "♥ Hearts", diamond = "♦ Diamonds", club = "♣ Clubs", spade = "♠ Spades"}

local function wildRank(mau)
  return mau and 11 or 8
end

local function deal(deck, variant)
  local mau = variant == "mau_mau"
  if mau then
    for i = #deck, 1, -1 do
      local rank = Cards.rank(deck[i])
      if rank > 1 and rank < 7 then table.remove(deck, i) end
    end
  end
  local hand, bot = Setonix.collections.copy(), Setonix.collections.copy()
  for _ = 1, mau and 5 or 7 do
    table.insert(hand, table.remove(deck))
    table.insert(bot, table.remove(deck))
  end
  -- The opening card is never wild. Only cards played from a hand trigger effects.
  local index = #deck
  while Cards.rank(deck[index]) == wildRank(mau) do index -= 1 end
  local first = table.remove(deck, index)
  return {stock = deck, hand = hand, bot = bot, discard = {first}, suit = Cards.suit(first), choosing = false}
end

local function valid(s, variant)
  local mau = variant == "mau_mau"
  if not Cards.human(s.actor or 1) then return false end
  local seen = {}
  if not Cards.isPile(s.stock, mau and 21 or 37, seen) or not Cards.isPile(s.hand, 40, seen)
    or not Cards.isPile(s.bot, 40, seen) or not Cards.isPile(s.discard, 52, seen) or #s.discard == 0
    or not Names[s.suit] or type(s.choosing) ~= "boolean" then return false end
  if mau then
    for card in pairs(seen) do
      if Cards.rank(card) > 1 and Cards.rank(card) < 7 then return false end
    end
  end
  if s.log and (type(s.log) ~= "string" or #s.log > 1024 or s.log:find("[^%a%d .♥♦♣♠]")) then return false end
  local top = s.discard[#s.discard]
  if s.choosing and (#s.hand == 0 or #s.bot == 0 or Cards.rank(top) ~= wildRank(mau)) then return false end
  if Cards.rank(top) ~= wildRank(mau) and s.suit ~= Cards.suit(top) then return false end
  return #s.stock + #s.hand + #s.bot + #s.discard == (mau and 32 or 52) and #s.hand + #s.bot > 0
end

local function matches(s, card, mau)
  local rank = Cards.rank(card)
  return rank == wildRank(mau) or Cards.suit(card) == s.suit or rank == Cards.rank(s.discard[#s.discard])
end

local function discard(s, hand, index)
  local card = table.remove(hand, index)
  table.insert(s.discard, card)
  s.suit = Cards.suit(card)
  return Cards.rank(card)
end

-- Save wild cards for later and call a suit that is plentiful in our own hand.
local function choice(s, hand, mau)
  local wild
  for index, card in ipairs(hand) do
    if Cards.rank(card) == wildRank(mau) then wild = index
    elseif matches(s, card, mau) then return index end
  end
  return wild
end

local function chooseSuit(s, mau)
  local counts = {heart = 0, diamond = 0, club = 0, spade = 0}
  for _, card in ipairs(s.bot) do
    if Cards.rank(card) ~= wildRank(mau) then counts[Cards.suit(card)] += 1 end
  end
  for _, suit in ipairs(Suits) do
    if counts[suit] > counts[s.suit] then s.suit = suit end
  end
end

local function skip(s, rank, recipient)
  local amount = rank == 7 and math.min(#s.stock, 2) or 0
  for _ = 1, amount do table.insert(recipient, table.remove(s.stock)) end
  local player = recipient == s.hand and "You" or "Computer"
  if Cards.human(2) then player = recipient == s.hand and "Player 1" or "Player 2" end
  return player .. (amount > 0 and (" drew " .. amount .. " and") or "") .. " missed a turn."
end

local function computerTurn(s, mau)
  local lines = {}
  -- Each extra turn consumes one of the eight sevens and eights.
  while true do
    local index = choice(s, s.bot, mau)
    if not index and #s.stock > 0 then
      table.insert(s.bot, table.remove(s.stock))
      table.insert(lines, "Computer drew.")
      if matches(s, s.bot[#s.bot], mau) then index = #s.bot end
    end
    if not index then
      table.insert(lines, "Computer passed.")
      break
    end
    table.insert(lines, "Computer played " .. Cards.label(s.bot[index]) .. ".")
    local rank = discard(s, s.bot, index)
    if #s.bot == 0 then break end
    if rank == wildRank(mau) then chooseSuit(s, mau) end
    if not mau or (rank ~= 7 and rank ~= 8) then break end
    table.insert(lines, skip(s, rank, s.hand))
  end
  s.log = table.concat(lines, " ")
end

local function nextTurn(s, mau)
  if Cards.human(2) then
    s.actor, s.log = 3 - (s.actor or 1), nil
  else
    computerTurn(s, mau)
  end
end

local function points(hand, mau)
  local total = 0
  for _, card in ipairs(hand) do
    local rank = Cards.rank(card)
    if rank == wildRank(mau) then total += mau and 20 or 50
    elseif mau and rank == 1 then total += 11
    else total += math.min(rank, 10) end
  end
  return total
end

local function view(s, b, variant)
  local mau = variant == "mau_mau"
  local seat = s.actor or 1
  b.turn(seat)
  local hand, other = s.hand, s.bot
  if b.viewer == 2 then hand, other = other, hand end
  local opponent = Cards.human(2) and "Opponent" or "Computer"
  local top = s.discard[#s.discard]
  b.card(0, 0, #s.stock > 0)
  b.card(3, 0, top)
  b.card(7, 0, #other > 0)
  b.status("You " .. #hand .. " · " .. opponent .. " " .. #other .. " · Stock " .. #s.stock)
  for i, card in ipairs(hand) do
    b.card((i - 1) % 8, 1 + math.floor((i - 1) / 8), card)
  end
  if #hand == 0 then return b.finish("You win! Your hand is empty.", true) end
  if #other == 0 then return b.finish(opponent .. " played the last card and wins.", false) end

  if s.choosing then
    if b.viewer ~= seat then return b.status("Waiting for the suit choice.") end
    b.status("**Choose the next suit.**")
    for _, suit in ipairs(Suits) do
      b.action(suit, Names[suit], function()
        s.suit, s.choosing = suit, false
        nextTurn(s, mau)
      end)
    end
    return
  end
  if Cards.rank(top) == wildRank(mau) then b.card(4, 0, s.suit) end
  if s.log then b.status(s.log) end

  if #s.stock == 0 and not choice(s, hand, mau) and not choice(s, other, mau) then
    local mine, theirs = points(hand, mau), points(other, mau)
    local result = mine == theirs and "Tie." or (mine < theirs and "You win!" or (opponent .. " wins."))
    return b.finish("Both blocked. You " .. mine .. " · " .. opponent .. " " .. theirs .. " points. " .. result, mine < theirs, mine)
  end
  if b.viewer ~= seat then return end
  if choice(s, hand, mau) then
    b.status("**Tap a marked card** or drag it to the discard. Current suit · " .. Names[s.suit])
    for i, card in ipairs(hand) do
      if matches(s, card, mau) then
        local x, y = (i - 1) % 8, 1 + math.floor((i - 1) / 8)
        local function play()
          local rank = discard(s, hand, i)
          if #hand == 0 then return end
          if rank == wildRank(mau) then s.choosing = true
          elseif mau and (rank == 7 or rank == 8) then s.log = skip(s, rank, other)
          else nextTurn(s, mau) end
        end
        b.mark(x, y, "move")
        b.tap(x, y, play)
        b.move(x, y, 3, 0, play)
      end
    end
  elseif #s.stock > 0 then
    local function draw()
      local card = table.remove(s.stock)
      table.insert(hand, card)
      if not matches(s, card, mau) then nextTurn(s, mau) end
    end
    b.status("No match. Tap the **top left** stack to draw one card.")
    b.mark(0, 0, "move")
    b.tap(0, 0, draw)
    b.action("draw", "Draw", draw)
  else
    b.status("Stock empty. Pass to your opponent.")
    b.action("pass", "Pass", function() nextTurn(s, mau) end)
  end
  return
end

Cards.play({
  title = "Crazy Eights", width = 8, height = 6, seats = 2, deal = deal, valid = valid, view = view,
  variants = {{id = "classic", label = "Crazy Eights"}, {id = "mau_mau", label = "Mau-Mau"}},
  rules = function(variant)
    local mau = variant == "mau_mau"
    local special = mau and "Start with five cards from a 32-card deck. Jacks are wild and call a suit. "
      .. "An eight skips the opponent. A seven also makes them draw up to two, with no stacking."
      or "Start with seven cards. Eights are wild and call a suit."
    return "Empty your hand first. Match rank or suit. " .. special
      .. " If stuck, draw once and play the card if possible. Otherwise the turn passes. "
      .. "No redeals. If both hands are blocked, fewer points win. "
      .. (mau and "Jacks count 20, aces 11, kings and queens 10." or "Eights count 50, court cards 10 and aces 1.")
      .. " Other cards count at face value."
  end,
})
