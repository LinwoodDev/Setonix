--!nolint UnknownGlobal

local names = {"A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K", "Joker"}

local function rank(card)
  if card == "joker-red" or card == "joker-black" then return 14 end
  return Cards.rank(card)
end

local function natural(r) return r == 1 or r >= 4 and r <= 13 end
local function red(card) return card == "heart-3" or card == "diamond-3" end
local function goal(variant) return variant == "quick" and 1 or 2 end

local function count(pile, r)
  local n = 0
  for _, card in ipairs(pile) do if rank(card) == r then n += 1 end end
  return n
end

local function removeRank(pile, r)
  for i, card in ipairs(pile) do
    if rank(card) == r then return table.remove(pile, i) end
  end
  return
end

local function wilds(meld) return count(meld, 2) + count(meld, 14) end

local function canastas(player)
  local total = 0
  for _, meld in ipairs(player.melds) do if #meld >= 7 then total += 1 end end
  return total
end

local function draw(stock, player, n)
  local before = #player.hand
  while #stock > 0 and #player.hand < before + n do
    local card = table.remove(stock)
    table.insert(red(card) and player.red or player.hand, card)
  end
  return #player.hand > before
end

local function deal(deck)
  local cards = {"joker-red", "joker-black", "joker-red", "joker-black"}
  for _, card in ipairs(deck) do
    table.insert(cards, card)
    table.insert(cards, card)
  end
  local stock = Setonix.collections.shuffle(cards)
  local function player()
    local p = {hand = Setonix.collections.copy({}), red = Setonix.collections.copy({}), melds = {}}
    for r = 1, 13 do p.melds[r] = Setonix.collections.copy({}) end
    draw(stock, p, 15)
    return p
  end
  local you, bot = player(), player()
  local i = #stock
  while not natural(rank(stock[i])) do i -= 1 end
  return {stock = stock, discard = {table.remove(stock, i)}, phase = "draw", you = you, bot = bot}
end

-- Leave a discard and one card to play on unless this move permits going out.
local function legal(player, r, added, remaining, variant)
  if remaining >= 2 then return true end
  local n = canastas(player)
  if #player.melds[r] < 7 and #player.melds[r] + added >= 7 then n += 1 end
  return n >= goal(variant)
end

-- Plan and execute the same legal exchanges for the player and the computer.
local function plan(player, r, useWild, variant)
  if not natural(r) then return nil end
  local meld, hand = player.melds[r], player.hand
  local amount = #meld == 0 and 3 or 1
  local needed = amount - (useWild and 1 or 0)
  if count(hand, r) < needed or not legal(player, r, amount, #hand - amount, variant) then return nil end
  local wild
  if useWild then
    if wilds(meld) >= 3 then return nil end
    wild = count(hand, 14) > 0 and 14 or 2
    if count(hand, wild) == 0 then return nil end
  end
  return function()
    for _ = 1, needed do table.insert(meld, removeRank(hand, r)) end
    if wild then table.insert(meld, removeRank(hand, wild)) end
  end, wild
end

local function pickup(s, player, variant)
  local r = rank(s.discard[#s.discard])
  if not natural(r) or count(player.hand, r) < 2
    or not legal(player, r, 3, #player.hand + #s.discard - 3, variant) then return nil end
  return function()
    local meld = player.melds[r]
    for _ = 1, 2 do table.insert(meld, removeRank(player.hand, r)) end
    table.insert(meld, table.remove(s.discard))
    for _, card in ipairs(s.discard) do table.insert(player.hand, card) end
    s.discard = Setonix.collections.copy({})
  end
end

local function value(card)
  local r = rank(card)
  if r == 14 then return 50 end
  if r <= 2 then return 20 end
  return r >= 8 and 10 or 5
end

local function score(player)
  local points = #player.hand == 0 and 100 or 0
  local threes = #player.red == 4 and 800 or #player.red * 100
  local opened = false
  for _, meld in ipairs(player.melds) do
    if #meld > 0 then opened = true end
    if #meld >= 7 then points += wilds(meld) == 0 and 500 or 300 end
    for _, card in ipairs(meld) do points += value(card) end
  end
  for _, card in ipairs(player.hand) do points -= value(card) end
  return points + (opened and threes or -threes)
end

local function computer(s, variant)
  local p = s.bot
  local take = pickup(s, p, variant)
  if take then
    take()
  elseif not draw(s.stock, p, 2) then
    s.phase = "done"
    return
  end
  -- Lay naturals first, then use wild cards to finish the largest melds.
  for r = 1, 13 do
    local add = plan(p, r, false, variant)
    while add do
      add()
      add = plan(p, r, false, variant)
    end
  end
  while #p.hand > 0 do
    local best, size = nil, -1
    for r, meld in ipairs(p.melds) do
      if #meld < 7 and #meld > size then
        local add = plan(p, r, true, variant)
        if add then best, size = add, #meld end
      end
    end
    if not best then break end
    best()
  end
  if #p.hand > 0 then
    local index, cost = 1, math.huge
    for i, card in ipairs(p.hand) do
      local r = rank(card)
      local keep = value(card) + 10 * count(p.hand, r)
      if r == 3 then keep = 0 elseif not natural(r) then keep += 100 end
      if keep < cost then index, cost = i, keep end
    end
    table.insert(s.discard, table.remove(p.hand, index))
  end
  s.phase = (#p.hand == 0 or #s.stock == 0) and "done" or "draw"
end

local function valid(s, variant)
  -- The double pack contains exactly two copies of every face, including
  -- each joker colour. Red threes are always exposed when drawn.
  local seen, total = {}, 0
  local function pile(cards, zone)
    if type(cards) ~= "table" or #cards > 108 then return false end
    for i = 1, #cards do
      local card = cards[i]
      if not rank(card) or (zone ~= "stock" and red(card) ~= (zone == "red")) then return false end
      seen[card] = (seen[card] or 0) + 1
      if seen[card] > 2 then return false end
      total += 1
    end
    return true
  end
  local function player(p)
    if type(p) ~= "table" or not pile(p.hand) or not pile(p.red, "red")
      or type(p.melds) ~= "table" or #p.melds ~= 13 then return false end
    for r = 1, 13 do
      local meld = p.melds[r]
      if not pile(meld) then return false end
      if #meld > 0 then
        local n, w = count(meld, r), wilds(meld)
        if not natural(r) or #meld < 3 or n < 2 or w > 3 or n + w ~= #meld then return false end
      end
    end
    return #p.hand > 0 or (s.phase == "done" and canastas(p) >= goal(variant))
  end
  if not pile(s.stock, "stock") or not pile(s.discard) or not player(s.you)
    or not player(s.bot) or total ~= 108 then return false end
  local actor = s.actor or 1
  if actor ~= 1 and (actor ~= 2 or not Cards.human(2)) then return false end
  local active = actor == 1 and s.you or s.bot
  if s.phase == "draw" then return s.selected == nil and #s.stock > 0 and #s.discard > 0 end
  if s.phase == "done" then
    return s.selected == nil and (#s.stock == 0 or #s.you.hand == 0 or #s.bot.hand == 0)
  end
  if s.phase ~= "play" then return false end
  if s.selected ~= nil and (not names[s.selected]
    or (count(active.hand, s.selected) == 0 and #(active.melds[s.selected] or {}) == 0)) then return false end
  return #active.hand > 1 or canastas(active) >= goal(variant)
end

local function summary(p)
  local groups = {}
  for r, meld in ipairs(p.melds) do
    if #meld > 0 then
      local w = wilds(meld)
      table.insert(groups, names[r] .. "×" .. #meld .. (w > 0 and (" (" .. w .. " wild)") or ""))
    end
  end
  return "Canastas " .. canastas(p) .. " · Red threes " .. #p.red .. "  \n" .. table.concat(groups, " · ")
end

local function view(s, b, variant)
  -- Keep the original save keys. The second hand can now belong to a person.
  local actor = s.actor or 1
  b.turn(actor)
  local player, opponent = s.you, s.bot
  if b.viewer == 2 then player, opponent = opponent, player end
  local other = Cards.human(2) and "Opponent" or "Computer"
  local active = b.viewer == actor
  b.card(0, 0, #s.stock > 0)
  b.card(3, 0, s.discard[#s.discard])
  b.card(6, 0, #opponent.hand > 0)
  local function discard(r)
    s.selected = nil
    table.insert(s.discard, removeRank(player.hand, r))
    if #player.hand == 0 or #s.stock == 0 then
      s.phase = "done"
    elseif Cards.human(2) then
      s.actor, s.phase = 3 - actor, "draw"
    else
      computer(s, variant)
    end
  end
  local function select(x, y, r)
    if not active or s.phase ~= "play" then return end
    if s.selected == r then b.mark(x, y, "selection") end
    b.tap(x, y, function() s.selected = s.selected ~= r and r or nil end)
  end
  local groups, held = 0, {}
  for r, meld in ipairs(player.melds) do
    if #meld > 0 then
      local x, y = groups % 7, 1 + math.floor(groups / 7)
      b.card(x, y, meld[1])
      if #meld >= 7 then b.mark(x, y, "move") end
      select(x, y, r)
      groups += 1
    end
  end
  for r, name in ipairs(names) do
    local n = count(player.hand, r)
    if n > 0 then
      local x, y = #held % 7, 3 + math.floor(#held / 7)
      for _, card in ipairs(player.hand) do
        if rank(card) == r then
          b.card(x, y, card)
          break
        end
      end
      table.insert(held, name .. "×" .. n)
      select(x, y, r)
      if active and s.phase == "play" then b.move(x, y, 3, 0, function() discard(r) end) end
    end
  end
  if s.phase == "done" then
    local yours, theirs = score(player), score(opponent)
    local result = yours == theirs and "Tie" or (yours > theirs and "You win" or other .. " wins")
    b.finish(result .. " · You " .. yours .. " · " .. other .. " " .. theirs, yours > theirs, yours)
  elseif not active then
    b.status("Waiting for your opponent.")
  elseif s.phase == "draw" then
    local function drawTwo() s.phase = draw(s.stock, player, 2) and "play" or "done" end
    b.action("draw", "Draw two", drawTwo)
    b.tap(0, 0, drawTwo)
    local take = pickup(s, player, variant)
    if take then
      local function collect()
        take()
        s.phase = #player.hand == 0 and "done" or "play"
      end
      b.action("take", "Take pile", collect)
      b.tap(3, 0, collect)
      b.mark(3, 0, "move")
    end
  else
    local r = s.selected
    if r then
      local function offer(key, label, add)
        b.action(key, label, function()
          add()
          -- Keep the shortcut for adding more cards of the same rank.
          if count(player.hand, r) == 0 then s.selected = nil end
          if #player.hand == 0 then s.phase = "done" end
        end)
      end
      local add = plan(player, r, false, variant)
      if add then offer("meld", #player.melds[r] == 0 and "Meld three" or "Add one", add) end
      local mixed, wild = plan(player, r, true, variant)
      if mixed then
        local label = #player.melds[r] == 0 and "Pair + " or "Add "
        offer("wild", label .. names[wild], mixed)
      end
      local n = count(player.hand, r)
      if n > 0 then b.action("discard", "Discard " .. names[r], function() discard(r) end) end
      b.status("Selected " .. names[r] .. " · " .. n .. " in hand. Tap the rank again to cancel.")
    end
    b.status("Tap a bottom rank or a meld above it. Drag a bottom card to the top middle to discard.")
  end
  b.status("**Hand** · " .. table.concat(held, " · "))
  b.status("**Your melds** · " .. summary(player))
  b.status("**" .. other .. "** · " .. #opponent.hand .. " in hand · " .. summary(opponent))
  b.status("Stock " .. #s.stock .. " · Discard " .. #s.discard)
end

Cards.play({
  title = "Canasta", width = 7, height = 5, seats = 2,
  variants = {{id = "double", label = "Two canastas"}, {id = "quick", label = "One canasta"}},
  rules = function(variant)
    return "One deal with two decks and four jokers. Draw two or use a natural pair to claim the entire pile. "
      .. "Meld equal ranks in groups of three or more, then discard one. Each face represents a rank. "
      .. "Use at least two naturals and up to three wilds (jokers first, then twos). "
      .. "Red threes score automatically. Black threes only block pickup. No opening minimum or concealed bonus.\n\n"
      .. "Seven cards make a canasta, worth 500 if pure or 300 with wilds. "
      .. "You need " .. (goal(variant) == 1 and "one canasta" or "two canastas") .. " to go out for 100. "
      .. "Otherwise play ends after the last stock draw.\n\n"
      .. "Add melded cards and subtract cards left in hand. Jokers count 50, aces and twos 20, "
      .. "eights through kings 10, others 5. Red threes give 100 each or 800 for all four. "
      .. "Subtract that bonus if you made no melds."
  end,
  deal = deal, valid = valid, view = view,
})
