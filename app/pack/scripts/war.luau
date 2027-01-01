--!nolint UnknownGlobal

local limit = 1000

local function rank(card)
  local n = Cards.rank(card)
  return n == 1 and 14 or n
end

local function deal(deck)
  local s = {
    hand = Setonix.collections.copy(), bot = Setonix.collections.copy(),
    pot = Setonix.collections.copy(), battles = 0, prize = 0,
  }
  for i, card in ipairs(deck) do table.insert(i % 2 == 1 and s.hand or s.bot, card) end
  return s
end

local function over(s)
  return #s.hand == 0 or #s.bot == 0 or s.battles == limit
end

local function down(s, backs)
  -- Keep the last card of a short pile available for the showdown.
  return #s.pot > 0 and math.min(backs, #s.hand - 1, #s.bot - 1) or 0
end

local function battle(s, backs)
  local hidden = down(s, backs)
  for _ = 1, hidden + 1 do
    table.insert(s.pot, table.remove(s.hand, 1))
    table.insert(s.pot, table.remove(s.bot, 1))
  end
  s.battles += 1
  s.left, s.right = s.pot[#s.pot - 1], s.pot[#s.pot]
  local difference = rank(s.left) - rank(s.right)
  s.prize = 0
  if difference == 0 then
    if #s.hand > 0 and #s.bot > 0 then return end
    difference = #s.hand - #s.bot
    if difference == 0 then return end
  end
  local winner = difference > 0 and s.hand or s.bot
  s.prize = #s.pot
  for _, card in ipairs(Setonix.collections.shuffle(s.pot)) do table.insert(winner, card) end
  s.pot = Setonix.collections.copy()
end

local function valid(s)
  local seen = {}
  if not Cards.isPile(s.hand, 52, seen) or not Cards.isPile(s.bot, 52, seen)
    or not Cards.isPile(s.pot, 52, seen) or #s.hand + #s.bot + #s.pot ~= 52
    or #s.pot % 2 ~= 0 or type(s.battles) ~= "number" or s.battles < 0
    or s.battles > limit or s.battles % 1 ~= 0 then return false end
  if s.pending ~= nil and (s.pending ~= true or not Cards.human(2) or over(s)) then return false end
  if s.battles == 0 then
    return #s.hand == 26 and #s.bot == 26 and s.left == nil and s.right == nil and s.prize == 0
  end
  if not Cards.isCard(s.left) or not Cards.isCard(s.right) or s.left == s.right then return false end
  if #s.pot > 0 then
    return s.prize == 0 and s.left == s.pot[#s.pot - 1] and s.right == s.pot[#s.pot]
      and rank(s.left) == rank(s.right) and (#s.hand == 0) == (#s.bot == 0)
  end
  if rank(s.left) == rank(s.right) and #s.hand > 0 and #s.bot > 0 then return false end
  local winner = (rank(s.left) > rank(s.right) or #s.bot == 0) and s.hand or s.bot
  return type(s.prize) == "number" and s.prize % 2 == 0 and s.prize >= 2 and s.prize <= #winner
    and table.find(winner, s.left) ~= nil and table.find(winner, s.right) ~= nil
end

local function view(s, b, variant)
  local backs = variant == "short" and 1 or 3
  local multiplayer = Cards.human(2)
  local opponent = multiplayer and "Opponent" or "Computer"
  local seat = s.pending and 2 or 1
  b.turn(seat)

  -- Keep the piles intact until the second flip. This also lets a save made
  -- between flips resume the same battle, including the last card of a pile.
  local committed = s.pending and down(s, backs) + 1 or 0
  local mine, other = #s.hand - committed, #s.bot
  local left, right = s.left, s.right
  if s.pending then left, right = s.hand[committed], nil end
  if b.viewer == 2 then
    mine, other = other, mine
    left, right = right, left
  end
  b.card(0, 0, mine > 0)
  b.card(1, 0, left)
  b.card(2, 0, right)
  b.card(3, 0, other > 0)
  b.status("Battle " .. (s.battles + (s.pending and 1 or 0)) .. " · You " .. mine
    .. " · " .. opponent .. " " .. other .. " · Pot " .. (#s.pot + committed))
  if s.pending then
    b.status(b.viewer == 2 and "Tap your pile to answer the flip." or "Waiting for your opponent to flip.")
  elseif s.prize > 0 then
    local won = rank(left) > rank(right) or other == 0
    b.mark(won and 1 or 2, 0, "selection")
    b.status((won and "You won " or opponent .. " won ") .. s.prize .. " cards.")
  elseif #s.pot > 0 and not over(s) then
    local hidden = down(s, backs)
    b.status(hidden > 0 and "War! Each side adds " .. hidden .. " face down, then one face up."
      or "War! Flip the last card without adding any face-down cards.")
  elseif s.battles == 0 then
    b.status(multiplayer and (b.viewer == 1 and "Tap your pile on the left to start." or "Waiting for the first flip.")
      or "Tap your pile on the left to reveal both cards.")
  end
  if over(s) then
    if mine == 52 then b.finish("You won all 52 cards!", true)
    elseif other == 52 then b.finish(multiplayer and "Your opponent won all 52 cards." or "The computer won all 52 cards.", false)
    elseif #s.pot == 52 then b.finish("Draw. Both sides ran out in a tie.")
    else b.finish("Draw after " .. limit .. " battles.") end
    return
  end
  if seat ~= b.viewer then return end
  local function flip()
    if multiplayer and not s.pending then
      s.pending = true
      return
    end
    s.pending = nil
    battle(s, backs)
  end
  b.tap(0, 0, flip)
  b.move(0, 0, 1, 0, flip)
  b.action("flip", #s.pot > 0 and "Go to war" or "Flip", flip)
  if not multiplayer then
    b.action("fast", "Next tie", function()
      repeat flip() until #s.pot > 0 or over(s)
    end)
  end
end

Cards.play({
  title = "War", width = 4, height = 1, seats = 2, deal = deal, valid = valid, view = view,
  variants = {{id = "classic", label = "Three down"}, {id = "short", label = "One down"}},
  rules = function(variant)
    return "Your pile is on the left. Take turns flipping one card each. High card wins, aces high. "
      .. "After a tie, each side adds " .. (variant == "short" and "one card" or "three cards")
      .. " face down, fewer if needed to leave one each for the next flip. "
      .. "The winner shuffles the pot under their pile. Running out during a tie loses unless both run out. "
      .. "In solo play, Next tie plays automatically until a tie or the end. Win all 52 cards or draw after " .. limit .. " battles."
  end,
})
