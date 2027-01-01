--!nolint UnknownGlobal

local seats = {"You", "Left", "Right"}
local first = {forehand = 1, middlehand = 3, rearhand = 2}
local places = {{2, 2}, {1, 1}, {3, 1}}
local contracts = {"club", "spade", "heart", "diamond", "grand"}
local names = {club = "Clubs", spade = "Spades", heart = "Hearts", diamond = "Diamonds", grand = "Grand", null = "Null"}
local base = {club = 12, spade = 11, heart = 10, diamond = 9, grand = 24}
local eyes = {[1] = 11, [10] = 10, [13] = 4, [12] = 3, [11] = 2}
local jacks = {"club-jack", "spade-jack", "heart-jack", "diamond-jack"}

local function seat(start, offset) return (start - 1 + offset) % 3 + 1 end
local function relative(r, player) return (player - r.viewer) % 3 + 1 end
local function points(card) return eyes[Cards.rank(card)] or 0 end
local function isSkat(card)
  local rank = Cards.rank(card)
  return rank == 1 or rank >= 7
end

-- A jack belongs only to trumps, except in Null where all ranks are natural.
local function suit(card, game)
  if game ~= "null" and (Cards.rank(card) == 11 or Cards.suit(card) == game) then return "trump" end
  return Cards.suit(card)
end

local function strength(card, game)
  local rank = Cards.rank(card)
  if rank == 1 then return 14 end
  if game == "null" then return rank end
  if rank == 11 then return 6 + base[Cards.suit(card)] end
  if rank == 10 then return 13 end
  if rank == 13 then return 12 end
  if rank == 12 then return 11 end
  return rank
end

local function sortHand(hand, game)
  table.sort(hand, function(a, b)
    local sa, sb = suit(a, game), suit(b, game)
    if sa ~= sb then return (base[sa] or 15) > (base[sb] or 15) end
    return strength(a, game) > strength(b, game)
  end)
end

-- Count the uninterrupted run of top trumps present or absent in all twelve cards.
local function matadors(cards, game)
  local trumps = table.clone(jacks)
  if game ~= "grand" then
    for _, rank in ipairs({"ace", "10", "king", "queen", "9", "8", "7"}) do
      table.insert(trumps, game .. "-" .. rank)
    end
  end
  local with = table.find(cards, trumps[1]) ~= nil
  local count = 0
  for _, card in ipairs(trumps) do
    if (table.find(cards, card) ~= nil) ~= with then break end
    count += 1
  end
  return count, with
end

local bids = {23, 35, 46, 59}
for game, value in pairs(base) do
  for multiple = 2, game == "grand" and 11 or 18 do
    local bid = value * multiple
    if not table.find(bids, bid) then table.insert(bids, bid) end
  end
end
table.sort(bids)

-- Evaluate only the bidder's own cards. After pickup, favor a contract that
-- covers the auction before considering extra levels for Schneider or Schwarz.
local function plan(cards, minimum)
  local best, limit, high = nil, 0, -math.huge
  local function consider(game, value, score)
    if value < minimum then score -= 50 end
    if score > high then best, limit, high = game, value, score end
  end
  for _, game in ipairs(contracts) do
    local score = 0
    for _, card in ipairs(cards) do
      if suit(card, game) == "trump" then score += game == "grand" and 3 or 2 end
      if Cards.rank(card) == 1 then score += 2 end
      if Cards.rank(card) == 11 then score += 1 end
      score += points(card) / 12
    end
    consider(game, (matadors(cards, game) + 1) * base[game], score)
  end
  local risk = 0
  for _, card in ipairs(cards) do risk += math.max(0, strength(card, "null") - 9) end
  if minimum <= 23 then consider("null", 23, 30 - risk) end
  return best, high >= 17 and limit or 0
end

-- Replaying the short, deterministic decision log validates every restored
-- choice against exactly the same legal options shown at the table.
local function ask(r, player, prompt, options)
  local action = r.actions[r.used + 1]
  if not action then
    r.turn, r.prompt, r.options = player, prompt, options
    return nil
  end
  for _, option in ipairs(options) do
    if option[1] == action then
      r.used += 1
      return action
    end
  end
  error("Illegal saved Skat decision")
end

local function auction(r)
  local limits = {}
  for i = 2, 3 do
    if not Cards.human(i) then
      local _, limit = plan(r.hands[i], 0)
      limits[i] = limit
    end
  end
  local function offer(player, price, hold)
    local yes
    if Cards.human(player) then
      local label = (hold and "Hold " or "Bid ") .. price
      local action = ask(r, player, label .. " or pass?", {{hold and "hold" or "bid", label}, {"pass", "Pass"}})
      if not action then return nil end
      yes = action ~= "pass"
    else
      yes = limits[player] >= price
    end
    table.insert(r.log, seats[relative(r, player)] .. (yes and (hold and " held " or " bid ") .. price or " passed"))
    return yes
  end
  local holder, index = r.fore, 1
  for step = 1, 2 do
    local challenger = seat(r.fore, step)
    while bids[index] do
      local bid = offer(challenger, bids[index], false)
      if bid == nil then return end
      if not bid then break end
      r.bid = bids[index]
      index += 1
      local held = offer(holder, r.bid, true)
      if held == nil then return end
      if not held then
        holder = challenger
        break
      end
    end
  end
  if r.bid == 0 then
    local play = offer(r.fore, 18, false)
    if play == nil then return end
    if not play then
      r.result = "All passed. No score."
      return
    end
    r.bid = 18
  end
  r.solo = holder
end

local function bury(hand, game)
  local choice, low = nil, math.huge
  for i, card in ipairs(hand) do
    local cost = -points(card)
    if game == "null" then
      cost = -strength(card, game)
    elseif suit(card, game) == "trump" then
      cost = 30 + strength(card, game)
    elseif Cards.rank(card) == 1 then
      cost = 20
    end
    if cost < low then choice, low = i, cost end
  end
  return table.remove(hand, choice)
end

local function declare(r)
  local hand = r.hands[r.solo]
  if Cards.human(r.solo) then
    local action = ask(r, r.solo, "You won the auction. Pick up both cards or leave them unseen.",
      {{"take", "Take Skat"}, {"hand", "Hand"}})
    if not action then return end
    r.hand = action == "hand"
  end
  local owned = table.clone(hand)
  for _, card in ipairs(r.skat) do table.insert(owned, card) end
  if not r.hand then
    r.skat = {}
    for i = 11, 12 do table.insert(hand, owned[i]) end
    if Cards.human(r.solo) then
      -- Keep the two new cards together at the end until the first discard.
      for i = 1, 2 do
        local options = {}
        for _, card in ipairs(hand) do table.insert(options, {card}) end
        local hint = i == 1 and "The two new cards are at the bottom right. " or ""
        local action = ask(r, r.solo, hint .. "Tap a card to put it in the Skat (" .. i .. " of 2).", options)
        if not action then return end
        table.insert(r.skat, table.remove(hand, table.find(hand, action)))
      end
    else
      r.game = plan(owned, r.bid)
      for _ = 1, 2 do table.insert(r.skat, bury(hand, r.game)) end
    end
  end
  if Cards.human(r.solo) then
    local options = {}
    for _, game in ipairs(contracts) do
      local value = base[game] * (matadors(owned, game) + 1)
      local label = r.hand and " ×" .. base[game] or " " .. value
      table.insert(options, {game, names[game] .. label})
    end
    local nullValue, openValue = r.hand and 35 or 23, r.hand and 59 or 46
    if r.bid <= nullValue then table.insert(options, {"null", "Null " .. nullValue}) end
    if r.bid <= openValue then table.insert(options, {"null_open", "Null ouvert " .. openValue}) end
    -- In a Hand game the unseen Skat must not influence the displayed values.
    r.game = ask(r, r.solo, r.hand and "Choose a contract. The numbers are base values."
      or "Choose a contract. Values shown are before Schneider or Schwarz.", options)
    if not r.game then
      if not r.hand then r.change = true end
      return
    end
    if r.game == "null_open" then
      r.game, r.level = "null", 3
    elseif r.hand and r.game ~= "null" then
      local chosen = ask(r, r.solo, "Declare the target for " .. names[r.game] .. " Hand.",
        {{"simple", "61 points"}, {"schneider", "Schneider"}, {"schwarz", "Schwarz"}, {"open", "Ouvert"}})
      if not chosen then return end
      r.level = ({simple = 0, schneider = 1, schwarz = 2, open = 3})[chosen]
    end
  end
  if r.game ~= "null" then r.tops, r.with = matadors(owned, r.game) end
  for i, cards in ipairs(r.hands) do if Cards.human(i) then sortHand(cards, r.game) end end
end

local function power(card, game, led)
  local color = suit(card, game)
  if color == "trump" then return 20 + strength(card, game) end
  return color == led and strength(card, game) or 0
end

local function legal(hand, game, led)
  local follow = {}
  for _, card in ipairs(hand) do
    if suit(card, game) == led then table.insert(follow, card) end
  end
  return #follow > 0 and follow or hand
end

-- A defender can feed points to a winning partner. Only an ouvert declaration
-- exposes the declarer's cards, allowing the defenders to find a winning lead.
local function computer(r, seatId, cards)
  local choice, low = nil, math.huge
  for _, card in ipairs(cards) do
    local rank = strength(card, r.game)
    local value = power(card, r.game, r.led)
    local cost = points(card) * 2 + rank
    if r.game == "null" then
      cost = (not r.led or value > r.high) and rank or -rank
    elseif not r.led then
      cost = -rank
      if suit(card, r.game) == "trump" then cost += seatId == r.solo and -15 or 15 end
    elseif seatId ~= r.solo and r.winner ~= r.solo then
      cost = -points(card)
    elseif value > r.high then
      cost = value - 50
    end
    if r.level == 3 and not r.led then
      local led = suit(card, r.game)
      local forced = true
      for _, response in ipairs(legal(r.hands[r.solo], r.game, led)) do
        local beats = power(response, r.game, led) > power(card, r.game, led)
        if beats ~= (r.game == "null") then
          forced = false
          break
        end
      end
      if forced then cost -= 100 end
    end
    if cost < low then choice, low = card, cost end
  end
  return choice
end

local function score(r)
  local won, value
  if r.game == "null" then
    won = r.tricks == 0
    value = r.level == 3 and (r.hand and 59 or 46) or (r.hand and 35 or 23)
  else
    r.points += points(r.skat[1]) + points(r.skat[2])
    won = r.points >= 61 and (r.level < 1 or r.points >= 90) and (r.level < 2 or r.tricks == 10)
    local factor = r.tops + 1 + (r.hand and 1 or 0) + r.level
    if r.level >= 1 or r.points >= 90 or r.points <= 30 then factor += 1 end
    if r.level >= 2 or r.tricks == 10 or r.tricks == 0 then factor += 1 end
    value = factor * base[r.game]
    if value < r.bid then
      won, r.overbid = false, true
      value = math.ceil(r.bid / base[r.game]) * base[r.game]
    end
  end
  r.score = won and value or -2 * value
  r.victory = won == (r.solo == r.viewer)
  r.result = (r.victory and "You win!" or "You lose.") .. (r.overbid and " Overbid." or "")
end

local function play(r)
  local lead = r.fore
  for number = 1, 10 do
    r.trick, r.high, r.winner, r.led, r.number = {}, 0, nil, nil, number
    for offset = 0, 2 do
      local player = seat(lead, offset)
      local hand = r.hands[player]
      local cards = legal(hand, r.game, r.led)
      local card
      if Cards.human(player) then
        local options = {}
        for _, choice in ipairs(cards) do table.insert(options, {choice}) end
        card = ask(r, player, r.led and "Play a marked card." or "Your lead. Tap a card.", options)
        if not card then return end
      else
        card = computer(r, player, cards)
      end
      r.trick[player] = table.remove(hand, table.find(hand, card))
      r.led = r.led or suit(card, r.game)
      local powerHere = power(card, r.game, r.led)
      if powerHere > r.high then r.winner, r.high = player, powerHere end
    end
    if r.winner == r.solo then
      r.tricks += 1
      for _, card in ipairs(r.trick) do r.points += points(card) end
    end
    r.last = seats[relative(r, r.winner)] .. " won trick " .. number .. "."
    if number == 10 or (r.game == "null" and r.tricks > 0) then return score(r) end
    if not ask(r, Cards.human(r.winner) and r.winner or 1, r.last, {{"next", "Next trick"}}) then return end
    lead, r.last = r.winner, nil
  end
  return
end

local function replay(s, variant, viewer)
  local r = {hands = {{}, {}, {}}, viewer = viewer or 1, fore = first[variant], actions = s.actions, used = 0, log = {},
    bid = 0, skat = {s.deck[10], s.deck[11]}, level = 0, tricks = 0, points = 0,
    solo = nil, options = nil}
  local cursor = 1
  for _, count in ipairs({3, 4, 3}) do
    if count == 4 then cursor += 2 end
    for offset = 0, 2 do
      local hand = r.hands[seat(r.fore, offset)]
      for _ = 1, count do
        table.insert(hand, s.deck[cursor])
        cursor += 1
      end
    end
  end
  for i, cards in ipairs(r.hands) do if Cards.human(i) then sortHand(cards, "grand") end end
  auction(r)
  if r.solo then
    declare(r)
    if not r.options then play(r) end
  end
  return r
end

local function valid(s, variant)
  -- Up to two decisions per bid, two passes, four declaration actions
  -- and all thirty cards plus nine next-trick confirmations.
  if not Cards.isPile(s.deck, 32) or #s.deck ~= 32
    or type(s.actions) ~= "table" or #s.actions > 2 * #bids + 45 then return false end
  for _, card in ipairs(s.deck) do if not isSkat(card) then return false end end
  for i, action in pairs(s.actions) do
    if type(i) ~= "number" or i < 1 or i > #s.actions or i % 1 ~= 0 or type(action) ~= "string" then return false end
  end
  return replay(s, variant).used == #s.actions
end

local function view(s, b, variant)
  local r = replay(s, variant, b.viewer)
  b.turn(r.turn or 1)
  local hand = r.hands[b.viewer]
  for i, card in ipairs(hand) do b.card((i - 1) % 6, 3 + math.floor((i - 1) / 6), card) end
  local visible = r.score or (r.solo == b.viewer and r.hand == false and not r.number)
  for i = 1, 2 do
    if visible then b.card(3 + i, 0, r.skat[i]) else b.card(3 + i, 0, true) end
  end
  if r.solo then
    b.status("**Declarer · " .. seats[relative(r, r.solo)] .. "** · Bid " .. r.bid)
  end
  local prompt = r.turn == b.viewer and r.prompt or r.last
  if not prompt and r.turn then prompt = "Waiting for " .. seats[relative(r, r.turn)] .. "." end
  if r.number then
    local level = ({"", " · Schneider", " · Schwarz", " · Ouvert"})[r.level + 1]
    local progress = r.game == "null" and "avoid every trick" or r.points .. (r.score and " points" or " trick points")
    b.status("**" .. names[r.game] .. (r.hand and " Hand" or "") .. level .. "** · " .. progress)
    if base[r.game] and r.game ~= "grand" then b.card(0, 0, r.game) end
    for player, card in pairs(r.trick) do
      local p = places[relative(r, player)]
      b.card(p[1], p[2], card)
      if player == r.winner then b.mark(p[1], p[2], "selection") end
    end
    if r.level == 3 and b.viewer ~= r.solo and #r.hands[r.solo] > 0 then
      local shown = {}
      for _, card in ipairs(r.hands[r.solo]) do table.insert(shown, Cards.label(card)) end
      b.status("Open hand · " .. table.concat(shown, " "))
    end
    if r.score then
      b.status(r.last .. " Declarer took " .. r.tricks .. (r.tricks == 1 and " trick." or " tricks."))
      if r.tops then
        local bonus = ""
        if r.tricks == 0 or r.tricks == 10 then bonus = " · Schwarz"
        elseif r.points <= 30 or r.points >= 90 then bonus = " · Schneider" end
        b.status((r.with and "With " or "Without ") .. r.tops .. " · Base " .. base[r.game] .. bonus)
      end
      b.status("**Declarer score · " .. r.score .. "**")
    else
      b.status("Trick " .. r.number .. " of 10 · " .. prompt)
    end
  else
    if prompt then b.status(prompt) end
    if #r.log > 0 then b.status(table.concat(r.log, " · ", math.max(1, #r.log - 5))) end
  end
  if r.result then return b.finish(r.result, r.victory, r.solo == r.viewer and r.score or nil) end
  if b.viewer ~= r.turn then return end
  for _, option in ipairs(r.options) do
    local id = option[1]
    local function choose() table.insert(s.actions, id) end
    if option[2] then
      b.action(id, option[2], choose)
    else
      local index = assert(table.find(hand, id), "Card missing from hand") - 1
      local x, y = index % 6, 3 + math.floor(index / 6)
      b.mark(x, y, "move")
      b.tap(x, y, choose)
      if r.number then b.move(x, y, 2, 2, choose) end
    end
  end
  if r.change then
    b.action("change", "Change discards", function()
      table.remove(s.actions)
      table.remove(s.actions)
    end)
  end
  return
end

Cards.play({
  title = "Skat", seats = 3, width = 6, height = 5, valid = valid, view = view,
  variants = {{id = "forehand", label = "Forehand"}, {id = "middlehand", label = "Middlehand"},
    {id = "rearhand", label = "Rearhand"}},
  deal = function(deck)
    local cards = {}
    for _, card in ipairs(deck) do if isSkat(card) then table.insert(cards, card) end end
    return {deck = cards, actions = Setonix.collections.copy({})}
  end,
  rules = "Play one deal with three seats. Computers fill empty seats. The chosen starting position applies to seat 1. "
    .. "Middlehand bids to Forehand. Rearhand challenges the survivor. "
    .. "Bid or hold the next value, or pass. The winner plays alone against the other two. "
    .. "Pick up the Skat and put two cards back, or play Hand without looking.\n\n"
    .. "Forehand leads. Tap a marked card or drag to the center. Follow suit if possible. Highest trump wins, "
    .. "otherwise highest in the led suit. The winner leads next. Jacks are trumps in order ♣ ♠ ♥ ♦, "
    .. "followed by the trump suit. Grand has only jack trumps. A 10 K Q J score 11 10 4 3 2. "
    .. "The declarer needs 61 of 120 including the Skat. Null has no trumps, ranks A K Q J 10 9 8 7 and loses on the first trick taken.\n\n"
    .. "Base ♦9 ♥10 ♠11 ♣12 Grand 24. Multiply by consecutive top trumps held or missing plus one for game, "
    .. "one for Hand, one for Schneider (losers at 30 or less) and one for Schwarz (no tricks). "
    .. "Hand announcements commit to the target and add a level each. Ouvert reveals your hand and requires every trick except in Null. "
    .. "Null scores 23, Hand 35, ouvert 46 or both 59. Falling short of the bid loses. Losses count double.",
})
