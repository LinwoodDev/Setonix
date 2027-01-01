--!nolint UnknownGlobal

local Ranks = {"aces", "twos", "threes", "fours", "fives", "sixes", "sevens",
  "eights", "nines", "tens", "jacks", "queens", "kings"}

local function won(s)
  return #s.books == 7 or #s.botBooks == 7
end

local function collect(hand, books, stock)
  table.sort(hand, function(a, b)
    if Cards.rank(a) == Cards.rank(b) then return a < b end
    return Cards.rank(a) < Cards.rank(b)
  end)
  for i = #hand, 4, -1 do
    if hand[i] and Cards.rank(hand[i]) == Cards.rank(hand[i - 3]) then
      local book = {}
      for _ = 1, 4 do table.insert(book, table.remove(hand, i - 3)) end
      table.insert(books, book)
    end
  end
  if #hand == 0 and #stock > 0 then table.insert(hand, table.remove(stock)) end
end

local function deal(deck)
  local s = {
    stock = deck, log = "",
    hand = Setonix.collections.copy(), bot = Setonix.collections.copy(),
    books = Setonix.collections.copy(), botBooks = Setonix.collections.copy(),
  }
  for _ = 1, 7 do
    table.insert(s.hand, table.remove(deck))
    table.insert(s.bot, table.remove(deck))
  end
  collect(s.hand, s.books, deck)
  collect(s.bot, s.botBooks, deck)
  return s
end

-- Pick the largest group using only the computer's own hand.
local function botRank(hand)
  local best, counts = Cards.rank(hand[1]), {}
  for _, card in ipairs(hand) do
    local rank = Cards.rank(card)
    counts[rank] = (counts[rank] or 0) + 1
    if counts[rank] > counts[best] then best = rank end
  end
  return best
end

local function ask(s, rank, seat)
  local hand, other = s.hand, s.bot
  if seat == 2 then hand, other = other, hand end
  local before = #hand
  for i = #other, 1, -1 do
    if Cards.rank(other[i]) == rank then table.insert(hand, table.remove(other, i)) end
  end
  local player = Cards.human(2) and ("Player " .. seat) or (seat == 2 and "Computer" or "You")
  local line = player .. " asked for " .. Ranks[rank]
  local again = #hand > before
  if again then
    line ..= " and took " .. (#hand - before) .. "."
  else
    -- With no stock, every unbooked rank is split between the hands.
    local drawn = table.remove(s.stock)
    table.insert(hand, drawn)
    again = Cards.rank(drawn) == rank
    line ..= again and " and fished a match." or " and went fishing."
  end
  collect(s.hand, s.books, s.stock)
  collect(s.bot, s.botBooks, s.stock)
  return again, line
end

local function turn(s, rank)
  local seat = s.actor or 1
  local again, line = ask(s, rank, seat)
  local history = {line}
  if not again and not won(s) then s.actor = 3 - seat end
  -- Each extra ask takes cards from the other hand or uses up stock.
  while s.actor == 2 and not Cards.human(2) do
    again, line = ask(s, botRank(s.bot), 2)
    table.insert(history, line)
    if not again or won(s) then s.actor = 1 end
  end
  s.log = table.concat(history, " ")
end

local function valid(s)
  if type(s) ~= "table" or type(s.log) ~= "string" or #s.log > 4096
    or s.log:find("[^%a%d .]") or not Cards.human(s.actor or 1) then return false end
  local seen = {}
  local function checkHand(hand)
    if not Cards.isPile(hand, 39, seen) then return false end
    local counts = {}
    for _, card in ipairs(hand) do
      local rank = Cards.rank(card)
      counts[rank] = (counts[rank] or 0) + 1
      if counts[rank] > 3 then return false end
    end
    return true
  end
  local function checkBooks(books)
    if type(books) ~= "table" or #books > 7 then return false end
    for _, book in ipairs(books) do
      if not Cards.isPile(book, 4, seen) or #book ~= 4 then return false end
      for _, card in ipairs(book) do
        if Cards.rank(card) ~= Cards.rank(book[1]) then return false end
      end
    end
    return true
  end
  return Cards.isPile(s.stock, 38, seen) and checkHand(s.hand) and checkHand(s.bot)
    and checkBooks(s.books) and checkBooks(s.botBooks)
    and #s.stock + #s.hand + #s.bot + 4 * (#s.books + #s.botBooks) == 52
    and (won(s) or (#s.hand > 0 and #s.bot > 0))
end

Cards.play({
  title = "Go Fish", width = 8, height = 6, seats = 2,
  rules = "Tap a card in your hand to ask for all cards of that rank. If you get any, ask again. "
    .. "If you miss, draw one automatically. A matching draw gives you another turn. "
    .. "Four of a rank make a book. Your books appear beside the stock in the top row. "
    .. "An empty hand draws one card. The first to seven books wins.",
  deal = deal, valid = valid,
  view = function(s, b)
    local seat = s.actor or 1
    b.turn(seat)
    local hand, other, books, theirs = s.hand, s.bot, s.books, s.botBooks
    if b.viewer == 2 then hand, other, books, theirs = other, hand, theirs, books end
    local opponent = Cards.human(2) and "Opponent" or "Computer"
    b.card(0, 0, #s.stock > 0)
    for i, book in ipairs(books) do b.card(i, 0, book[1]) end
    -- At most three cards of each rank remain after collecting books.
    for i, card in ipairs(hand) do
      local x, y = (i - 1) % 8, 1 + math.floor((i - 1) / 8)
      b.card(x, y, card)
      if b.viewer == seat then b.tap(x, y, function() turn(s, Cards.rank(card)) end) end
    end
    b.status("**Books** · You " .. #books .. " · " .. opponent .. " " .. #theirs)
    b.status(opponent .. " hand " .. #other .. " · Stock " .. #s.stock)
    if won(s) then
      b.finish(#books == 7 and "You won!" or (opponent .. " won."), #books == 7, #books)
    elseif b.viewer == seat then
      b.status("Tap a card below the top row to ask for its rank.")
    end
    if s.log ~= "" then b.status(s.log) end
  end,
})
