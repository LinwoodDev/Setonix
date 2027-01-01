--!nolint UnknownGlobal

local suits = {heart = "Hearts", diamond = "Diamonds", club = "Clubs", spade = "Spades"}

local function rank(card)
  local n = Cards.rank(card)
  return n == 1 and 14 or n
end

local function beats(card, target, trump)
  if Cards.suit(card) == Cards.suit(target) then return rank(card) > rank(target) end
  return Cards.suit(card) == trump
end

local function matches(card, pile, count)
  for i = 1, count or #pile do
    if rank(card) == rank(pile[i]) then return true end
  end
  return false
end

local function canAttack(s, card)
  local defender = s.attacking and s.bot or s.hand
  return #s.attack < math.min(6, #defender + #s.cover)
    and (#s.attack == 0 or matches(card, s.attack) or matches(card, s.cover))
end

local function canTransfer(s, card, variant)
  local attacker = s.attacking and s.hand or s.bot
  return variant == "transfer" and #s.cover == 0 and #s.attack > 0
    and #s.attack < math.min(6, #attacker) and rank(card) == rank(s.attack[1])
end

local function finished(s)
  return #s.stock == 0 and #s.attack == 0 and (#s.hand == 0 or #s.bot == 0)
end

-- Use the cheapest legal card, saving trumps for later. The computer only
-- needs its own hand, the public table and the other player's card count.
local function choose(s, legal)
  local index, cost = nil, math.huge
  for i, card in ipairs(s.bot) do
    local value = rank(card) + (Cards.suit(card) == s.trump and 14 or 0)
    if value < cost and legal(card) then index, cost = i, value end
  end
  return index
end

local function botAttack(s)
  local index = choose(s, function(card) return canAttack(s, card) end)
  if index then table.insert(s.attack, table.remove(s.bot, index)) end
  return index ~= nil
end

local function botDefend(s, variant)
  local transfer = choose(s, function(card) return canTransfer(s, card, variant) end)
  if transfer then
    table.insert(s.attack, table.remove(s.bot, transfer))
    s.attacking = false
    return
  end
  while #s.cover < #s.attack do
    local target = s.attack[#s.cover + 1]
    local index = choose(s, function(card) return beats(card, target, s.trump) end)
    if not index then return end
    table.insert(s.cover, table.remove(s.bot, index))
  end
end

local function start(s)
  s.taking = nil
  s.attack, s.cover = Setonix.collections.copy(), Setonix.collections.copy()
  local attacker, defender = s.hand, s.bot
  if not s.attacking then attacker, defender = defender, attacker end
  for _, hand in ipairs({attacker, defender}) do
    while #hand < 6 and #s.stock > 0 do table.insert(hand, table.remove(s.stock)) end
  end
  for seat, hand in ipairs({s.hand, s.bot}) do
    if Cards.human(seat) then
      table.sort(hand, function(a, b)
        if Cards.suit(a) == Cards.suit(b) then return rank(a) < rank(b) end
        return Cards.suit(a) < Cards.suit(b)
      end)
    end
  end
end

local function resolve(s)
  local take = #s.attack > #s.cover
  if take then
    if not s.attacking and not Cards.human(2) then
      -- Throw in all legal extras before the player picks up.
      while botAttack(s) do end
    end
    local defender = s.attacking and s.bot or s.hand
    for _, pile in ipairs({s.attack, s.cover}) do
      for _, card in ipairs(pile) do table.insert(defender, card) end
    end
  end
  -- The old attacker refills first, even when the defence succeeded.
  start(s)
  if not take then s.attacking = not s.attacking end
  if not finished(s) and not s.attacking and not Cards.human(2) then botAttack(s) end
end

local function deal(deck)
  -- Keep the original save keys. 'bot' holds seat two, and 'attacking'
  -- says whether seat one is currently attacking.
  local s = {
    stock = Setonix.collections.copy(), hand = Setonix.collections.copy(),
    bot = Setonix.collections.copy(), attacking = true,
  }
  for _, card in ipairs(deck) do
    if rank(card) >= 6 then table.insert(s.stock, card) end
  end
  s.trump = Cards.suit(s.stock[1])
  start(s)
  local lowest = math.huge
  for _, hand in ipairs({s.hand, s.bot}) do
    for _, card in ipairs(hand) do
      if Cards.suit(card) == s.trump and rank(card) < lowest then
        s.attacking, lowest = hand == s.hand, rank(card)
      end
    end
  end
  if not s.attacking and not Cards.human(2) then botAttack(s) end
  return s
end

local function valid(s, variant)
  local seen = {}
  if type(s.attacking) ~= "boolean" or not suits[s.trump]
    or not Cards.isPile(s.stock, 24, seen) or not Cards.isPile(s.hand, 36, seen)
    or not Cards.isPile(s.bot, 36, seen) or not Cards.isPile(s.attack, 6, seen)
    or not Cards.isPile(s.cover, #s.attack, seen) then return false end
  local count = 0
  for card in pairs(seen) do
    if rank(card) < 6 then return false end
    count += 1
  end
  if count % 2 ~= 0 then return false end
  local attacker, defender = s.hand, s.bot
  if not s.attacking then attacker, defender = defender, attacker end
  if #s.attack > #defender + #s.cover then return false end
  -- Following a transfer the defender may also have contributed attacking
  -- cards. Before both players have drawn, count those toward the six.
  local transferred = variant == "transfer" and math.floor(#s.attack / 2) or 0
  if #s.stock > 0 and (Cards.suit(s.stock[1]) ~= s.trump
    or #attacker + #s.attack < 6 or #defender + #s.cover + transferred < 6
    or count - #s.stock < 12) then return false end
  if s.taking ~= nil and (s.taking ~= true or not Cards.human(2) or #s.cover >= #s.attack) then return false end
  if #s.attack == 0 then return s.attacking or Cards.human(2) or finished(s) end
  for i, card in ipairs(s.attack) do
    if i > 1 and not matches(card, s.attack, i - 1) and not matches(card, s.cover, math.min(i - 1, #s.cover)) then
      return false
    end
    if s.cover[i] and not beats(s.cover[i], card, s.trump) then return false end
  end
  if not s.taking and (Cards.human(2) or not s.attacking) and #s.attack > #s.cover + 1 then
    if variant ~= "transfer" then return false end
    for _, card in ipairs(s.attack) do
      if rank(card) ~= rank(s.attack[1]) then return false end
    end
  end
  return true
end

local function view(s, b, variant)
  local n, k = #s.attack, #s.cover
  local multiplayer = Cards.human(2)
  local attacker = s.attacking and 1 or 2
  local acting = n > k and not s.taking and 3 - attacker or attacker
  local active = multiplayer and acting or 1
  b.turn(active)
  local hand = b.viewer == 1 and s.hand or s.bot
  local other = b.viewer == 1 and s.bot or s.hand
  local rival = multiplayer and "Opponent" or "Computer"
  for i, card in ipairs(s.attack) do b.card(i - 1, 0, card) end
  for i, card in ipairs(s.cover) do b.card(i - 1, 1, card) end
  b.card(7, 0, s.stock[1] or s.trump)
  b.orient(7, 0, 1)
  b.card(8, 0, #s.stock > 1)
  b.status("**Trump · " .. suits[s.trump] .. "** · Stock " .. #s.stock .. " · " .. rival .. " " .. #other)
  local over, canPlay = finished(s), false
  for i, card in ipairs(hand) do
    local x, y = (i - 1) % 9, 2 + math.floor((i - 1) / 9)
    b.card(x, y, card)
    if over or active ~= b.viewer then continue end
    if b.viewer == attacker then
      if canAttack(s, card) then
        canPlay = true
        local function attack()
          table.insert(s.attack, table.remove(hand, i))
          -- Once the computer has conceded it cannot start defending again.
          if k == n and not multiplayer then botDefend(s, variant) end
        end
        b.mark(x, y, "move")
        b.tap(x, y, attack)
        b.move(x, y, n, 0, attack)
      end
    elseif k < n then
      if beats(card, s.attack[k + 1], s.trump) then
        canPlay = true
        local function defend()
          table.insert(s.cover, table.remove(hand, i))
          if k + 1 == n and not multiplayer then botAttack(s) end
        end
        b.mark(x, y, "move")
        b.tap(x, y, defend)
        b.move(x, y, k, 1, defend)
      end
      if canTransfer(s, card, variant) then
        local function transfer()
          table.insert(s.attack, table.remove(hand, i))
          s.attacking = not s.attacking
          if not multiplayer then botDefend(s, variant) end
        end
        b.action("transfer_" .. i, "Transfer " .. Cards.label(card), transfer)
        b.move(x, y, n, 0, transfer)
      end
    end
  end
  if over then
    if #s.hand == 0 and #s.bot == 0 then b.finish("Draw. Both hands are empty.")
    elseif #hand == 0 then b.finish("You win!", true)
    else b.finish(multiplayer and "Your opponent wins." or "The computer wins.", false) end
  elseif active ~= b.viewer then
    b.status(active == attacker and "Waiting for the attack." or "Your opponent is defending.")
  elseif b.viewer == attacker and n == 0 then
    b.status("Attack. Tap a card in your hand.")
  elseif b.viewer == attacker then
    b.status(rival .. (n > k and " takes." or " defended.")
      .. (canPlay and " Add a matching rank or end the attack." or " End the attack."))
    b.action("done", "End attack", function() resolve(s) end)
  elseif k < n then
    b.mark(k, 0, "selection")
    b.status("Defend against " .. Cards.label(s.attack[k + 1]) .. ". "
      .. (canPlay and "Tap a marked card or take the table." or "No card can cover it."))
    b.action("take", "Take", function()
      -- A human attacker can still add matching ranks before ending the bout.
      if multiplayer then s.taking = true else resolve(s) end
    end)
  else
    b.status("Defence successful. Discard the table.")
    b.action("done", "Discard", function() resolve(s) end)
  end
end

Cards.play({
  title = "Durak", seats = 2, width = 9, height = 6, deal = deal, valid = valid, view = view,
  variants = {{id = "classic", label = "Throw-in"}, {id = "transfer", label = "Transfer"}},
  rules = function(variant)
    return "Play with six through ace. Lowest trump attacks first, or the first seat leads if neither side holds trump. "
      .. "The face-up stock card at the top right sets trump and is drawn last. "
      .. "Beat each attack from left to right with a higher card of its suit or trump a non-trump. "
      .. "Add only ranks already on the table, up to six attacks or the defender's starting hand size. "
      .. (variant == "transfer" and "Before covering, use Transfer to add the same rank and switch roles if the new defender can face all attacks. " or "")
      .. "A successful defender attacks next. Otherwise the defender takes the table, including any extras, and defends again. "
      .. "The attacker refills to six first. Once the stock is gone, empty your hand to win."
  end,
})
