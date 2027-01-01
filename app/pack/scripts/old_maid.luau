--!nolint UnknownGlobal

local seats = {"You", "West", "North", "East"}

local function inDeck(card, variant)
  if variant == "queen" then return card ~= "club-queen" end
  local rank = Cards.rank(card)
  return card ~= "club-jack" and (rank == 1 or rank >= 7)
end

local function pairKey(card, variant)
  local suit = Cards.suit(card)
  local red = suit == "heart" or suit == "diamond"
  return Cards.rank(card) + (variant ~= "queen" and red and 13 or 0)
end

-- A hand never holds both halves of a pair, even during the deal.
local function receive(hand, card, variant)
  for i, held in ipairs(hand) do
    if pairKey(held, variant) == pairKey(card, variant) then
      table.remove(hand, i)
      return true
    end
  end
  table.insert(hand, card)
  return false
end

local function deal(deck, variant)
  local hands = {}
  for seat = 1, 4 do hands[seat] = Setonix.collections.copy({}) end
  local seat = 1
  for _, card in ipairs(deck) do
    if inDeck(card, variant) then
      receive(hands[seat], card, variant)
      seat = seat % 4 + 1
    end
  end
  return {hands = hands}
end

local function valid(s, variant)
  if type(s.hands) ~= "table" or #s.hands ~= 4 then return false end
  if s.actor ~= nil and (not seats[s.actor] or not Cards.human(s.actor)) then return false end
  if s.drewBy ~= nil and (not seats[s.drewBy] or not Cards.human(s.drewBy)) then return false end
  if s.drawn ~= nil and (not Cards.isCard(s.drawn) or not inDeck(s.drawn, variant)
    or type(s.paired) ~= "boolean") then return false end
  -- The only group with an odd number of cards must be the unmatched one.
  local seen, odd = {}, {[variant == "queen" and 12 or 11] = true}
  for i = 1, 4 do
    local hand, keys = s.hands[i], {}
    if not Cards.isPile(hand, 16, seen) then return false end
    for _, card in ipairs(hand) do
      local key = pairKey(card, variant)
      if not inDeck(card, variant) or keys[key] then return false end
      keys[key], odd[key] = true, not odd[key]
    end
  end
  for _, unmatched in pairs(odd) do if unmatched then return false end end
  return true
end

-- Opening pairs can remove a player before the first turn.
local function actorOf(s)
  if s.actor and #s.hands[s.actor] > 0 then return s.actor end
  for i, hand in ipairs(s.hands) do
    if #hand > 0 and Cards.human(i) then return i end
  end
  return 1
end

local function neighbour(hands, seat)
  for offset = 1, 3 do
    local other = (seat + offset - 1) % 4 + 1
    if #hands[other] > 0 then return other end
  end
  return
end

-- Limit each step to one circuit. After going out the player can still
-- follow the remaining draws until the last holder is known.
local function advance(s, actor, variant)
  local hands = s.hands
  for step = 1, 4 do
    local seat = (actor + step - 1) % 4 + 1
    if #hands[seat] > 0 then
      local other = neighbour(hands, seat)
      if not other then return end
      local pile = hands[other]
      if Cards.human(seat) then
        s.actor = seat
        hands[other] = Setonix.collections.shuffle(pile)
        return
      end
      receive(hands[seat], table.remove(pile, math.random(#pile)), variant)
    end
  end
end

local function view(s, b, variant)
  local hands = s.hands
  local actor = actorOf(s)
  b.turn(actor)
  local function name(seat) return seats[(seat - b.viewer) % 4 + 1] end
  local source = neighbour(hands, b.viewer)
  local last = source or b.viewer
  for i, card in ipairs(hands[b.viewer]) do
    b.card((i - 1) % 8, 2 + math.floor((i - 1) / 8), card)
  end
  local counts = {}
  for seat, hand in ipairs(hands) do table.insert(counts, name(seat) .. " " .. #hand) end
  b.status(table.concat(counts, " · "))
  if s.drawn and (s.drewBy or 1) == b.viewer then
    b.status("You drew " .. Cards.label(s.drawn) .. (s.paired and " and discarded a pair." or "."))
  end
  if not neighbour(hands, last) then
    local odd = Cards.label(hands[last][1])
    if last ~= b.viewer then b.card(0, 0, hands[last][1]) end
    b.finish(last == b.viewer and ("You lose with " .. odd .. ".") or (name(last) .. " loses with " .. odd .. ". You are safe!"), last ~= b.viewer)
    return
  end
  if b.viewer ~= actor then
    b.status(name(actor) .. " to play.")
  elseif #hands[actor] == 0 then
    b.status("You are safe! Watch the other hands play out.")
    b.action("watch", "Next draws", function() advance(s, actor, variant) end)
  else
    b.status("Tap one of " .. name(source) .. "'s face-down cards above your hand.")
  end
  for i = 1, #hands[source] do
    local x, y = (i - 1) % 8, math.floor((i - 1) / 8)
    b.card(x, y, true)
    if b.viewer == actor and #hands[actor] > 0 then
      b.mark(x, y, "move")
      b.tap(x, y, function()
        s.drewBy = actor
        s.drawn = table.remove(hands[source], i)
        s.paired = receive(hands[actor], s.drawn, variant)
        advance(s, actor, variant)
      end)
    end
  end
end

Cards.play({
  title = "Old Maid", width = 8, height = 4, seats = 4,
  variants = {{id = "peter", label = "Schwarzer Peter"}, {id = "queen", label = "Old Maid"}},
  rules = function(variant)
    local matching = variant == "queen"
      and "Remove the Q♣ from a full deck. Pair cards of equal rank. Avoid the last queen."
      or "Play sevens through aces without the J♣. Match both rank and colour. The J♠ has no partner."
    return matching .. " Draw clockwise from the next hand. Pairs leave play automatically. "
      .. "Empty hands are safe and skipped. Whoever holds the last card loses."
  end,
  deal = deal, valid = valid, view = view,
})
