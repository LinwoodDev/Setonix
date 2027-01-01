--!nolint UnknownGlobal

-- The round is authoritative Lua state. Board cells are only a projection:
-- Send() queues board updates, so reading cells again in the same callback can
-- otherwise score an old hand or draw the same card twice.
local StorageKey = "round"
local ScoreNote = "Blackjack"
local MaxScore = 21
local HandWidth = 6
local MaxBots = 3
local Round, Timer
local ActionLock = {busy = false}
local Departed = {}
local Controls = {}
local Menu
local MenuSerial = 0
local TableRef
local DeckCell
local DealerCell

local function score(hand)
  return Setonix.scoring.bestTotal(hand, function(card)
    local rank = Cards.rank(card)
    return rank == 1 and {1, 11} or {math.min(rank, 10)}
  end, MaxScore)
end

local function currentSeat()
  return Round.players[Round.turn]
end

local function seatName(seat)
  return seat.bot and "Bot " .. seat.bot or tostring(seat.id)
end

local function findSeat(id)
  for _, seat in ipairs(Round.players) do
    if seat.id == id then
      return seat
    end
  end
  return nil
end

local function onlineIds(excluded)
  local ids = {}
  for _, player in ipairs(Setonix.players.all()) do
    if player.id ~= excluded and not Departed[player.id] then
      table.insert(ids, player.id)
    end
  end
  return Setonix.collections.sorted(ids)
end

local function reply(id, message)
  Setonix.player(id):sendMessage(message)
end

local function save()
  Setonix.storage.set(StorageKey, Round)
end

local function cardObjects(hand, hidden, dealer)
  local objects = {}
  for index, variation in ipairs(hand) do
    table.insert(objects, Setonix.object(Setonix.namespace() .. ":cards", {
      variation = variation,
      hidden = hidden or (dealer and Round.phase == "playing" and index == 2),
    }))
  end
  return objects
end

local function layout()
  TableRef:setBounds({x = 0, y = 0}, {x = HandWidth - 1, y = math.max(#Round.players, 1)})
  DealerCell:layout({type = "DistributeCellMergeStrategy", direction = "horizontal", maxCards = 52, fillVariableSpace = false}, HandWidth - 1)
  -- Keep the previous round's rows empty when the player count shrinks.
  for row = 1, math.max(Round.rows or 0, #Round.players, 1) do
    local cell = TableRef:cell(0, row)
    if row <= math.max(#Round.players, 1) then
      cell:layout({type = "DistributeCellMergeStrategy", direction = "horizontal", maxCards = 52, fillVariableSpace = false}, HandWidth)
    end
  end
  Round.rows = math.max(#Round.players, 1)
end

local function render()
  DeckCell:setObjects(cardObjects(Round.deck, true, false))
  DealerCell:setObjects(cardObjects(Round.dealer, false, true))
  for row = 1, math.max(Round.rows or 0, 1) do
    local seat = Round.players[row]
    TableRef:cell(0, row):setObjects(cardObjects(seat and seat.hand or {}, false, false))
  end
end

local function updateToolbar(id)
  local active = Round.phase == "playing" and currentSeat() and currentSeat().id == id
  local betweenRounds = Round.phase ~= "playing"
  local canSwitch = betweenRounds and id == Round.host
  local row = active and #Round.deck > 0 and Round.turn or nil
  local previous = Controls[id]
  if previous and previous.phase == Round.phase and previous.canSwitch == canSwitch
    and previous.active == active and previous.row == row then return end
  local moves, actions = {}, {}
  if betweenRounds then
    table.insert(actions, Setonix.toolbarAction("blackjack_start", Round.phase == "finished" and "Next round" or "Deal"))
    if canSwitch then
      table.insert(actions, Setonix.toolbarAction("blackjack_rules", "Rules"))
      table.insert(actions, Setonix.toolbarAction("blackjack_players", "Players"))
    end
  elseif active then
    if row then
      table.insert(moves, {from = DeckCell, targets = {{cell = TableRef:cell(0, row)}}})
      table.insert(actions, Setonix.toolbarAction("blackjack_hit", "Hit"))
    end
    table.insert(actions, Setonix.toolbarAction("blackjack_stand", "Stand"))
  end
  Setonix.player(id):setToolbar({
    editable = false,
    boardHints = {table = Round.tableName, moves = moves},
    actions = actions,
  })
  Controls[id] = {phase = Round.phase, canSwitch = canSwitch, active = active, row = row}
end

local function updateNotes()
  local lines = {
    "# Blackjack",
    "**Round " .. Round.number .. " · " .. (Round.rules == "dealer" and "Dealer" or "Competition") .. "**",
    "",
  }
  if Round.phase == "ready" then
    table.insert(lines, "Waiting for the first deal.")
  elseif Round.phase == "playing" then
    local seat = currentSeat()
    table.insert(lines, "**Player " .. seat.id .. "'s turn** · row " .. Round.turn)
  else
    table.insert(lines, "Round complete.")
  end
  if Round.rules == "dealer" and #Round.dealer > 0 then
    local hidden = Round.phase == "playing"
    local total = hidden and score({Round.dealer[1]}) or score(Round.dealer)
    table.insert(lines, "")
    table.insert(lines, "**Dealer:** " .. total .. (hidden and " + hidden card" or (total > MaxScore and " · bust" or "")))
  end
  if #Round.players > 0 then
    table.insert(lines, "")
    table.insert(lines, "| Row | Player | Score | Status |")
    table.insert(lines, "| --- | --- | --- | --- |")
    for row, seat in ipairs(Round.players) do
      local status = seat.result or seat.status
      if status == "playing" then status = "**Playing**" end
      table.insert(lines, "| " .. row .. " | " .. seatName(seat) .. " | " .. score(seat.hand) .. " | " .. status .. " |")
    end
  end
  table.insert(lines, "")
  table.insert(lines, "## Rules")
  table.insert(lines, "Aces count as **1 or 11**. Face cards count as **10**. Going over **21** loses.")
  table.insert(lines, Round.rules == "dealer"
    and "Beat the dealer, who stands on **17**, including soft 17. A two-card blackjack beats other 21s. Equal hands push."
    or "The highest hand at or below 21 wins. Ties share the win.")
  table.insert(lines, "")
  table.insert(lines, "Between rounds, the host can change **Rules** or add bots under **Players**. Late arrivals join the next round.")
  if Round.bots > 0 then
    table.insert(lines, "Bot limit · **" .. Round.bots .. "**. Humans take seats first. Bots stand on 17 or more.")
  end
  Setonix.notes.set(ScoreNote, table.concat(lines, "\n"))
end

local function refresh(excluded)
  local ids = onlineIds(excluded)
  if not table.find(ids, Round.host) then
    Round.host = ids[1]
  end
  for _, id in ipairs(ids) do
    updateToolbar(id)
  end
  updateNotes()
  save()
end

local function draw(hand)
  if #Round.deck == 0 then
    return false
  end
  table.insert(hand, table.remove(Round.deck, 1))
  return true
end

local function finishRound()
  Timer.pause()
  Round.elapsedMs = Timer.elapsed()
  Round.phase = "finished"
  if Round.rules == "dealer" then
    local hasLiveHand = false
    for _, seat in ipairs(Round.players) do
      if seat.status ~= "left" and score(seat.hand) <= MaxScore then
        hasLiveHand = true
      end
    end
    while hasLiveHand and score(Round.dealer) < 17 and draw(Round.dealer) do end
    local dealerScore = score(Round.dealer)
    local dealerBlackjack = #Round.dealer == 2 and dealerScore == MaxScore
    for _, seat in ipairs(Round.players) do
      local total = score(seat.hand)
      local natural = seat.status == "blackjack"
      if seat.status == "left" then
        seat.result = "left"
      elseif total > MaxScore then
        seat.result = "loss"
      elseif dealerBlackjack then
        seat.result = natural and "push" or "loss"
      elseif natural or dealerScore > MaxScore or total > dealerScore then
        seat.result = "win"
      elseif total == dealerScore then
        seat.result = "push"
      else
        seat.result = "loss"
      end
      if not seat.bot and seat.status ~= "left" then
        reply(seat.id, "Dealer " .. dealerScore .. " · You " .. total .. " · " .. seat.result)
      end
    end
  else
    local best = 0
    for _, seat in ipairs(Round.players) do
      local total = score(seat.hand)
      if seat.status ~= "left" and total <= MaxScore then
        best = math.max(best, total)
      end
    end
    local winners = {}
    for _, seat in ipairs(Round.players) do
      if seat.status == "left" then
        seat.result = "left"
      elseif score(seat.hand) == best and best > 0 then
        seat.result = "win"
        table.insert(winners, seatName(seat))
      else
        seat.result = "loss"
      end
    end
    Setonix.broadcast(#winners == 0 and "No eligible hands. No winner this round."
      or "Winners: " .. table.concat(winners, ", ") .. " with " .. best .. " points.")
  end
  for _, seat in ipairs(Round.players) do
    if not seat.bot and seat.status ~= "left" then
      local total = score(seat.hand)
      local title = seat.result == "win" and Summary.winTitle or seat.result == "push" and "Push"
        or total > MaxScore and "Bust" or "You lose"
      local values = {Points = tostring(total)}
      if Round.rules == "dealer" then values.Dealer = tostring(score(Round.dealer)) end
      Summary.show(seat.id, title, seat.moves or 0, Round.elapsedMs,
        {id = "blackjack_start", label = "Next round"}, values)
    end
  end
end

local function advance()
  while Round.turn <= #Round.players do
    local seat = currentSeat()
    if seat.bot and seat.status == "waiting" then
      while score(seat.hand) < 17 and draw(seat.hand) do end
      seat.status = score(seat.hand) > MaxScore and "bust" or "stood"
    elseif seat.status == "waiting" then
      seat.status = "playing"
      if #Round.players > 1 then reply(seat.id, "Your turn · row " .. Round.turn .. " · " .. score(seat.hand) .. " points") end
      return
    end
    Round.turn += 1
  end
  finishRound()
end

local function closeMenu()
  if not Menu then return end
  local dialog = Menu
  Menu = nil
  Setonix.send(Setonix.server.events.dialogsClosed({dialog.id}), Round.host)
end

local function start(id)
  if Round.phase == "playing" then
    reply(id, "A round is already in progress.")
    return
  end
  local ids = onlineIds()
  if not table.find(ids, id) then
    reply(id, "Join the game before dealing.")
    return
  end
  closeMenu()
  Summary.clear()
  Timer = Setonix.timer()
  Timer.resume()
  Round.elapsedMs = 0
  local previousRows = Round.rows or 1
  -- Clear old hands before reducing the bounds.
  for row = 1, previousRows do
    TableRef:cell(0, row):setObjects({})
    TableRef:cell(0, row):layout(nil)
  end
  Round.number += 1
  Round.phase = "playing"
  Round.players = {}
  Round.deck = Cards.deck()
  Round.dealer = {}
  Round.turn = 1
  for _, playerId in ipairs(ids) do
    table.insert(Round.players, {id = playerId, hand = {}, status = "waiting"})
  end
  -- Deal in two passes; cap seats by the 52-card deck, leaving late players
  -- as spectators rather than silently giving them empty opening hands.
  local maxPlayers = Round.rules == "dealer" and 25 or 26
  while #Round.players > maxPlayers do
    local seat = table.remove(Round.players)
    reply(seat.id, "The table is full. You can join a later round.")
  end
  -- Bots never consume a network channel or displace a human player.
  for index = 1, math.min(Round.bots, maxPlayers - #Round.players) do
    table.insert(Round.players, {bot = index, hand = {}, status = "waiting"})
  end
  for _ = 1, 2 do
    for _, seat in ipairs(Round.players) do draw(seat.hand) end
    if Round.rules == "dealer" then draw(Round.dealer) end
  end
  for _, seat in ipairs(Round.players) do
    if score(seat.hand) == MaxScore then seat.status = "blackjack" end
  end
  if Round.rules == "dealer" and score(Round.dealer) == MaxScore then
    finishRound()
  else
    advance()
  end
  layout()
  render()
end

local function canPlay(id)
  if Round.phase ~= "playing" then
    reply(id, "Choose Deal or Next round to start.")
    return false
  end
  local seat = currentSeat()
  if seat == nil or seat.id ~= id then
    reply(id, findSeat(id) and "It's not your turn." or "You can join the next round.")
    return false
  end
  return true
end

local function hit(id)
  if not canPlay(id) then return end
  local seat = currentSeat()
  seat.moves = (seat.moves or 0) + 1
  if not draw(seat.hand) then
    reply(id, "The deck is empty. Your hand stands.")
    seat.status = "stood"
  else
    local total = score(seat.hand)
    if total > MaxScore then
      seat.status = "bust"
    elseif total == MaxScore then
      seat.status = "stood"
    end
  end
  if seat.status ~= "playing" then
    Round.turn += 1
    advance()
  end
  render()
end

local function stand(id)
  if not canPlay(id) then return end
  local seat = currentSeat()
  seat.moves = (seat.moves or 0) + 1
  seat.status = "stood"
  Round.turn += 1
  advance()
  render()
end

-- Serialize actions even when Send yields to Dart/browser callbacks.
local function reconcile(excluded)
  if Round.phase ~= "playing" then return end
  local ids = onlineIds(excluded)
  for _, seat in ipairs(Round.players) do
    if not seat.bot and seat.status ~= "left" and not table.find(ids, seat.id) then
      seat.status = "left"
    end
  end
  local seat = currentSeat()
  if seat and seat.status == "left" then
    Round.turn += 1
    advance()
    render()
  end
end

local function action(handler)
  return Setonix.events.guard(function(event)
    reconcile()
    handler(event)
    reconcile()
    refresh()
  end, ActionLock)
end

for name, handler in pairs({start = start, hit = hit, stand = stand}) do
  Setonix.events.action("blackjack_" .. name, action(function(event) handler(event.source) end))
end

Summary.listen(ActionLock, function(id)
  if Round.phase ~= "finished" then return end
  start(id)
  refresh()
end)

local function registerMenu(name, title, choices)
  Setonix.events.action("blackjack_" .. name, Setonix.events.guard(function(event)
    if event.source ~= Round.host or Round.phase == "playing" or Menu then return end
    MenuSerial += 1
    Menu = {id = "blackjack_" .. name .. "_" .. MenuSerial, name = name, choices = choices}
    Setonix.send(Setonix.server.events.dialogOpened({
      id = Menu.id, title = title, actions = choices,
    }), event.source)
  end, ActionLock))
end

registerMenu("rules", "Blackjack rules", {
  {id = "dealer", label = "Dealer"},
  {id = "competitive", label = "Competition"},
})
local botChoices = {{id = "0", label = "No bots"}}
for n = 1, MaxBots do
  table.insert(botChoices, {id = tostring(n), label = n == 1 and "1 bot" or n .. " bots"})
end
registerMenu("players", "Computer players", botChoices)

local choose = Setonix.events.guard(function(event)
  local menu = Menu
  local choice = event.value and event.value.buttonPressed
  closeMenu()
  for _, option in ipairs(menu.choices) do
    if choice == option.id then
      if menu.name == "players" then
        Round.bots = tonumber(choice)
      else
        Round.rules = choice
      end
      updateNotes()
      save()
      return
    end
  end
end, ActionLock)

Setonix.events.on("dialog_close_request", function(event)
  if Menu and event.id == Menu.id and event.source == Round.host and Round.phase ~= "playing" then
    choose(event)
  end
end)

-- Treat a deck drag as Hit, and suppress the sandbox move itself. The card
-- projection below completes the draw before advancing or ending the turn.
Setonix.events.on("objects_moved", action(function(event)
  local seat = currentSeat()
  local target = seat and TableRef:cell(0, Round.turn)
  if Round.phase ~= "playing" or not event.from:equals(DeckCell)
    or target == nil or not event.to:equals(target)
    or #event.objects ~= 1 or event.objects[1] ~= 0 then
    reply(event.source, "Use the blackjack controls to play.")
    return
  end
  hit(event.source)
end))

Setonix.events.block({
  "objects_spawned", "objects_removed", "cell_hide_changed", "cell_rotated", "object_index_changed",
  "shuffle_cell_request", "cell_roll_request", "boards_spawn_request",
  "board_remove_request", "board_move_request", "merge_strategy_changed",
  "table_bounds_changed", "table_removed", "table_renamed", "background_changed",
})

Setonix.events.block({"note_changed", "note_removed"}, function(event) return event.name == ScoreNote end)

Setonix.events.on("user_joined", function(event)
  Departed[event.player.id] = nil
  Controls[event.player.id] = nil
  if Round.host == nil then Round.host = event.player.id end
  updateToolbar(event.player.id)
end)

Setonix.events.on("user_left", function(event)
  Departed[event.player.id] = true
  Controls[event.player.id] = nil
  if event.player.id == Round.host then Menu = nil end
  if ActionLock.busy then return end
  ActionLock.busy = true
  local ok, failure = pcall(function()
    reconcile(event.player.id)
    render()
    refresh(event.player.id)
  end)
  ActionLock.busy = false
  if not ok then error(failure) end
end)

local function checkpoint()
  Round.elapsedMs = Timer.elapsed()
  save()
end
Setonix.events.on("world_saving", checkpoint)
Setonix.events.on("world_closing", function()
  closeMenu()
  checkpoint()
  DealerCell:layout(nil)
  for row = 1, Round.rows or 1 do
    TableRef:cell(0, row):layout(nil)
  end
  TableRef:setBounds(Round.previousMin, Round.previousMax)
  Setonix.server.setToolbar({editable = true})
end)

local function validRound(state)
  if type(state) ~= "table" or state.version ~= 2 or type(state.tableName) ~= "string"
    or (state.rules ~= "competitive" and state.rules ~= "dealer")
    or (state.bots ~= nil and (type(state.bots) ~= "number" or state.bots < 0
      or state.bots > MaxBots or state.bots % 1 ~= 0))
    or not table.find({"ready", "playing", "finished"}, state.phase)
    or type(state.number) ~= "number" or state.number < 0 or state.number % 1 ~= 0
    or type(state.turn) ~= "number" or state.turn < 1 or state.turn % 1 ~= 0
    or type(state.players) ~= "table" or #state.players > 26 then
    return false
  end
  local function validCards(cards)
    if type(cards) ~= "table" or #cards > 52 then return false end
    for _, variation in ipairs(cards) do
      if not Cards.isCard(variation) then return false end
    end
    return true
  end
  if not validCards(state.deck) or not validCards(state.dealer) then return false end
  local ids, bots = {}, 0
  for row, seat in ipairs(state.players) do
    if type(seat) ~= "table" or not validCards(seat.hand)
      or (seat.moves ~= nil and (type(seat.moves) ~= "number" or seat.moves < 0 or seat.moves % 1 ~= 0))
      or not table.find({"waiting", "playing", "stood", "blackjack", "bust", "left"}, seat.status) then
      return false
    end
    if seat.bot ~= nil then
      bots += 1
      if row == 1 or seat.bot ~= bots or bots > MaxBots or seat.id ~= nil
        or (state.phase == "playing" and (row <= state.turn or bots > (state.bots or 0))) then return false end
    else
      if bots > 0 or type(seat.id) ~= "number" or seat.id % 1 ~= 0 or ids[seat.id] then return false end
      ids[seat.id] = true
    end
  end
  if state.phase == "playing" and (state.turn > #state.players or #state.players == 0) then return false end
  if state.rows ~= nil and (type(state.rows) ~= "number" or state.rows < 1 or state.rows > 26 or state.rows % 1 ~= 0) then return false end
  if (state.previousMin == nil) ~= (state.previousMax == nil) then return false end
  for _, corner in ipairs({state.previousMin, state.previousMax}) do
    if type(corner) ~= "table" or type(corner.x) ~= "number" or type(corner.y) ~= "number"
      or corner.x % 1 ~= 0 or corner.y % 1 ~= 0 then return false end
  end
  return true
end

local saved = Setonix.storage.get(StorageKey)
if validRound(saved) then
  Round = saved
  Round.bots = Round.bots or 0
else
  local minimum, maximum = Setonix.tables.current():bounds()
  Round = {
    version = 2, tableName = Setonix.state.tableName(), rules = "competitive", bots = 0,
    number = 0, phase = "ready", players = {}, deck = Cards.deck(), dealer = {}, turn = 1,
    previousMin = minimum and {x = minimum.x, y = minimum.y},
    previousMax = maximum and {x = maximum.x, y = maximum.y},
  }
end
Timer = Summary.timer(Round.elapsedMs)
if Round.phase == "playing" then Timer.resume() end
TableRef = Setonix.tables.get(Round.tableName)
DeckCell = TableRef:cell(0, 0)
DealerCell = TableRef:cell(1, 0)
layout()
render()
refresh()
