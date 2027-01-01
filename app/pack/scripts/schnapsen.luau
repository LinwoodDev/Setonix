--!nolint UnknownGlobal

-- In both games the order of the cards agrees with their point values.
local values = {[1] = 11, [10] = 10, [13] = 4, [12] = 3, [11] = 2, [9] = 0}
local function value(card) return values[Cards.rank(card)] end
local function included(card, variant)
  return value(card) ~= nil and (variant == "sixty_six" or Cards.rank(card) ~= 9)
end
local function open(r) return not r.closed and #r.stock > 0 end
local function beats(card, led, trump)
  if Cards.suit(card) == Cards.suit(led) then return value(card) > value(led) end
  return Cards.suit(card) == trump
end

local function legal(r, hand, led)
  if not led or open(r) then return hand end
  local higher, same, trumps = {}, {}, {}
  for _, card in ipairs(hand) do
    if Cards.suit(card) == Cards.suit(led) then
      table.insert(same, card)
      if value(card) > value(led) then table.insert(higher, card) end
    elseif Cards.suit(card) == r.trump then
      table.insert(trumps, card)
    end
  end
  if #higher > 0 then return higher end
  if #same > 0 then return same end
  if #trumps > 0 then return trumps end
  return hand
end

local function marriage(r, hand, card)
  if r.six and not open(r) and r.closedOn ~= r.number then return 0 end
  local rank, suit = Cards.rank(card), Cards.suit(card)
  if rank ~= 12 and rank ~= 13 then return 0 end
  local mate = suit .. (rank == 12 and "-king" or "-queen")
  if not table.find(hand, mate) then return 0 end
  return suit == r.trump and 40 or 20, mate
end

local function stake(r, opponent)
  if r.tricks[opponent] == 0 then return 3 end
  return r.points[opponent] < 33 and 2 or 1
end

local function finish(r, winner)
  if winner == 0 then
    r.result = "Draw. No game points."
    return
  end
  local award = stake(r, 3 - winner)
  if r.closed and r.closed ~= winner then
    -- In 66, going out against the closer is always worth two.
    award = r.six and r.points[winner] >= 66 and 2 or math.max(2, r.stake)
  elseif r.closed and not r.six then
    award = r.stake
  elseif not r.six and r.points[winner] < 66 then
    award = 1
  end
  r.victory = winner == r.viewer
  r.award = r.victory and award or 0
  r.result = (r.victory and "You win!" or r.names[winner] .. " wins.") .. " "
    .. award .. (award == 1 and " game point." or " game points.")
end

-- Only the deck and human decisions are saved. Rebuild the score, legal
-- inputs and deterministic computer moves from the same history on reload.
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
  error("Illegal saved Schnapsen decision")
end

local function exchange(r, player)
  local hand = r.hands[player]
  local i = table.find(hand, r.low)
  r.swap = r.names[player] .. " exchanged " .. Cards.label(r.low) .. " for " .. Cards.label(r.stock[1]) .. "."
  hand[i], r.stock[1] = r.stock[1], r.low
end

local function close(r)
  local other = 3 - r.lead
  r.closed, r.closedOn, r.stake = r.lead, r.number, stake(r, other)
  if not r.six or r.stock[1] == r.low then return end
  if table.find(r.hands[other], r.low) then
    local answer = not Cards.human(other) and "exchange" or ask(r, other,
      "Last chance to exchange the trump nine.", {{"exchange", "Exchange nine"}, {"keep", "Keep nine"}})
    if answer == "exchange" then exchange(r, other) end
  elseif Cards.human(2) then
    -- Always pause for the defender so a change of turn cannot tell the
    -- closer whether the opponent holds the nine.
    ask(r, other, "The stock is closed.", {{"keep", "Continue"}})
  end
end

-- Evaluate only the computer's own hand and public information. Prefer
-- announcements, and spend the cheapest winning card when following.
local function computer(r, led)
  local hand = r.hands[2]
  local best, high = nil, -math.huge
  for _, card in ipairs(legal(r, hand, led)) do
    local trump = Cards.suit(card) == r.trump
    local score = -value(card) - (trump and 12 or 0)
    if led then
      if beats(card, led, r.trump) then
        score += 100
        if r.points[2] + r.pending[2] + value(led) + value(card) >= 66 then score += 100 end
      end
      if marriage(r, hand, card) > 0 then score -= 25 end
    else
      score += marriage(r, hand, card) * 4
      if value(card) == 11 then score += 35 end
      if not open(r) and trump then score += 15 + 2 * value(card) end
    end
    if score > high then high, best = score, card end
  end
  return best
end

local function wantsClose(r)
  local hand, estimate, bonus = r.hands[2], r.points[2], 0
  for _, card in ipairs(hand) do
    bonus = math.max(bonus, (marriage(r, hand, card)))
    if Cards.suit(card) == r.trump and value(card) >= 10 then estimate += value(card) + 3 end
  end
  return estimate + bonus >= 66
end

local function human(r, player, led)
  local hand = r.hands[player]
  while true do
    local options = {}
    for _, card in ipairs(legal(r, hand, led)) do table.insert(options, {card}) end
    if not led and open(r) then
      if table.find(hand, r.low) and (not r.six or r.tricks[player] > 0) then
        table.insert(options, {"exchange", "Exchange " .. Cards.label(r.low)})
      end
      table.insert(options, {"close", "Close stock"})
    end
    local action = ask(r, player, led and "Follow with a marked card." or "Your lead. Tap a card.", options)
    if action == "exchange" then exchange(r, player)
    elseif action == "close" then
      close(r)
      if r.options then return end
    else return action end
  end
end

local function play(r, count)
  local closeBeforeDraw = false
  for number = 1, count * 2 do
    r.number, r.trick, r.winner, r.mate, r.swap = number, {}, nil, nil, nil
    if closeBeforeDraw then
      close(r)
    elseif not Cards.human(r.lead) and open(r) then
      if table.find(r.hands[2], r.low) then exchange(r, 2) end
      if wantsClose(r) then close(r) end
    end
    if r.options then return end
    local led
    for _, player in ipairs({r.lead, 3 - r.lead}) do
      local hand = r.hands[player]
      local card
      if Cards.human(player) then card = human(r, player, led) else card = computer(r, led) end
      if not card then return end
      r.trick[player] = table.remove(hand, table.find(hand, card))
      if not led then
        led = card
        r.bonus, r.mate = marriage(r, hand, card)
        if r.tricks[player] == 0 then r.pending[player] += r.bonus
        else r.points[player] += r.bonus end
        if r.points[player] >= 66 then return finish(r, player) end
      end
    end
    local reply = r.trick[3 - r.lead]
    local won = beats(reply, led, r.trump) and 3 - r.lead or r.lead
    r.winner = won
    r.tricks[won] += 1
    r.points[won] += value(led) + value(reply) + r.pending[won]
    r.pending[won] = 0
    if #r.hands[1] == 0 and r.six and not r.closed then r.points[won] += 10 end
    if r.points[won] >= 66 then return finish(r, won) end
    if #r.hands[1] == 0 then
      if r.closed then return finish(r, 3 - r.closed) end
      return finish(r, r.six and 0 or won)
    end
    local options = {{"next", "Next trick"}}
    if Cards.human(won) and r.six and open(r) then table.insert(options, {"close", "Close before draw"}) end
    local action = ask(r, Cards.human(won) and won or 1, r.names[won] .. " won trick " .. number .. ".", options)
    if not action then return end
    closeBeforeDraw = action == "close"
    if open(r) and not closeBeforeDraw then
      table.insert(r.hands[won], table.remove(r.stock))
      table.insert(r.hands[3 - won], table.remove(r.stock))
    end
    r.lead = won
  end
  return
end

local function replay(s, variant, viewer)
  local count = #s.deck / 4
  local trump = Cards.suit(s.deck[#s.deck])
  local six = variant == "sixty_six"
  local r = {six = six, trump = trump, low = trump .. (six and "-9" or "-jack"), lead = 1,
    hands = {{}, {}}, stock = {}, points = {0, 0}, tricks = {0, 0}, pending = {0, 0},
    actions = s.actions, used = 0, viewer = viewer or 1, names = {"Opponent", Cards.human(2) and "Opponent" or "Computer"}}
  r.names[r.viewer] = "You"
  for i = 1, count do
    r.hands[1][i], r.hands[2][i] = s.deck[i], s.deck[count + i]
  end
  for i = #s.deck, count * 2 + 1, -1 do table.insert(r.stock, s.deck[i]) end
  play(r, count)
  return r
end

local function valid(s, variant)
  local count = variant == "sixty_six" and 24 or 20
  if not Cards.isPile(s.deck, count) or #s.deck ~= count
    or type(s.actions) ~= "table" or #s.actions > 2 * count + 2 then return false end
  for _, card in ipairs(s.deck) do if not included(card, variant) then return false end end
  for i, action in pairs(s.actions) do
    if type(i) ~= "number" or i < 1 or i > #s.actions or i % 1 ~= 0 or type(action) ~= "string" then return false end
  end
  return replay(s, variant).used == #s.actions
end

local function view(s, b, variant)
  local r = replay(s, variant, b.viewer)
  b.turn(r.turn or 1)
  local hand, other = r.hands[b.viewer], 3 - b.viewer
  for i, card in ipairs(hand) do b.card(i - 1, 3, card) end
  for i = 1, #r.hands[other] do b.card(i - 1, 0, i == 1 and r.lead == other and r.mate or true) end
  b.card(0, 1, r.trump)
  if #r.stock > 0 then
    b.card(4, 1, r.closed and true or r.stock[1])
    if not r.closed then b.orient(4, 1, 1) end
    b.card(5, 1, true)
  end
  for player, card in pairs(r.trick) do
    local y = player == b.viewer and 2 or 1
    b.card(2, y, card)
    if player == r.winner then b.mark(2, y, "selection") end
  end
  local function score(i)
    local pending = r.pending[i] > 0 and " (+" .. r.pending[i] .. " pending)" or ""
    return r.names[i] .. " " .. r.points[i] .. pending
  end
  b.status("**" .. score(b.viewer) .. " · " .. score(other) .. "**")
  local stock = r.closed and r.names[r.closed] .. " closed" or "Stock " .. #r.stock
  b.status(stock .. (open(r) and " · Free play" or " · Must follow and beat if able"))
  if r.swap then b.status(r.swap) end
  if r.mate then b.status(r.names[r.lead] .. " declared " .. r.bonus .. " with " .. Cards.label(r.mate) .. ".") end
  if r.result then return b.finish(r.result, r.victory, r.award) end
  if b.viewer ~= r.turn then
    b.status(r.winner and "Opponent won trick " .. r.number .. "." or "Waiting for opponent.")
    return
  end
  b.status(r.prompt)
  for _, option in ipairs(r.options) do
    local id = option[1]
    local function choose() table.insert(s.actions, id) end
    if option[2] then
      b.action(id, option[2], choose)
    else
      local x = assert(table.find(hand, id), "Card missing from hand") - 1
      b.mark(x, 3, "move")
      b.tap(x, 3, choose)
      b.move(x, 3, 2, 2, choose)
    end
  end
  return
end

Cards.play({
  title = "Schnapsen", seats = 2, width = 6, height = 4, valid = valid, view = view,
  variants = {{id = "schnapsen", label = "Schnapsen"}, {id = "sixty_six", label = "Sixty-Six"}},
  deal = function(deck, variant)
    local cards = {}
    for _, card in ipairs(deck) do if included(card, variant) then table.insert(cards, card) end end
    return {deck = cards, actions = Setonix.collections.copy({})}
  end,
  rules = function(variant)
    local six = variant == "sixty_six"
    return "Play one deal against another player or the computer. Seat 1 leads first. Tap a marked card or drag to the center. "
      .. "The first player to reach 66 wins automatically. High to low and points per card are A 11, 10 10, K 4, Q 3, J 2"
      .. (six and ", 9 0." or ".") .. " Trumps beat other suits. Otherwise the highest card of the led suit wins.\n\n"
      .. "While the stock is open, play any card. The winner draws first and leads next. "
      .. "Before leading you may exchange the trump " .. (six and "nine after winning a trick" or "jack")
      .. " for the face-up card. " .. (six and "You may also exchange as soon as your opponent closes. " or "")
      .. "Lead either card of a K-Q pair to declare 20 automatically, or 40 in trumps. "
      .. "The bonus counts once you take a trick." .. (six and " No new pairs after the closing lead or the last draw." or "") .. "\n\n"
      .. "Close on your lead to stop draws and commit to reaching 66. Once closed or empty, follow suit and beat the lead if able. "
      .. "If void, trump if possible. " .. (six and "With an exhausted stock, the last trick adds 10. Equal scores draw."
        or "If nobody closes or reaches 66, the last trick wins one game point.") .. "\n\n"
      .. "Win 1 game point, 2 if the loser has under 33, or 3 if they took no tricks. "
      .. (six and "Count all tricks on a successful close. " or "A successful close uses the opponent's score at closing. ")
      .. "Fail to close successfully and the opponent wins 2, or 3 if trickless at closing."
      .. (six and " Reaching 66 against the closer always wins 2." or "")
  end,
})
