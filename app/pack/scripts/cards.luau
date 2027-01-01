--!nolint UnknownGlobal

-- Shared by the card modes. A view describes the visible cards and their legal
-- inputs together. Only the current view can change the authoritative round.

-- Seat order is fixed for the duration of a deal, including during replay.
local humans = 1
function Cards.human(seat)
  return type(seat) == "number" and seat % 1 == 0 and seat >= 1 and seat <= humans
end

-- Arrays restored from JSON can have a protected metatable.
local function snapshot(value)
  if type(value) ~= "table" then return value end
  local firstKey = next(value)
  local copy = type(firstKey) == "string" and {} or Setonix.collections.copy({})
  for key, item in pairs(value) do copy[key] = snapshot(item) end
  return copy
end

local function board(game, session, players, viewer)
  local b = {faces = {}, turns = {}, taps = {}, moves = {}, buttons = {}, actions = {}, marks = {}, lines = {}}
  b.viewer, b.actor = viewer or 1, 1
  function b.turn(seat) b.actor = seat or 1 end
  local function key(x, y)
    assert(x >= 0 and x < game.width and y >= 0 and y < game.height, "Card outside board")
    return y * game.width + x
  end
  function b.card(x, y, card) b.faces[key(x, y)] = card or nil end
  function b.orient(x, y, quarterTurns) b.turns[key(x, y)] = quarterTurns % 4 end
  -- The waste is one target. Only its top card (object zero) can move.
  function b.fan(x, y, pile, count)
    if #pile == 0 then return end
    local cards = {}
    for i = #pile, math.max(1, #pile - count + 1), -1 do
      table.insert(cards, pile[i])
    end
    b.faces[key(x, y)] = cards
  end
  function b.tap(x, y, callback) b.taps[key(x, y)] = callback end
  function b.move(x, y, tx, ty, callback)
    local source = key(x, y)
    b.moves[source] = b.moves[source] or {}
    b.moves[source][key(tx, ty)] = callback
  end
  function b.action(name, text, callback)
    table.insert(b.buttons, Setonix.toolbarAction(name, text))
    b.actions[name] = callback
  end
  function b.mark(x, y, marker) b.marks[key(x, y)] = marker end
  function b.status(text) table.insert(b.lines, text) end
  function b.finish(text, won, points)
    b.result = {message = text, won = won, points = points}
  end
  function b.award()
    local id = tostring(session.turn)
    session.scores[id] = (session.scores[id] or 0) + 1
  end
  function b.advance()
    local current = table.find(players, session.turn)
    if current then
      session.turn = players[current % #players + 1]
    else
      session.turn = players[1]
    end
  end
  game.view(session.state, b, session.variant)
  if b.result then
    b.buttons, b.actions, b.moves, b.taps = {}, {}, {}, {}
    table.insert(b.lines, 1, "**" .. b.result.message .. "**")
  end
  return b
end

function Cards.play(game)
  local field = Setonix.tables.current()
  local minimum, maximum = field:bounds()
  local asset = Setonix.namespace() .. ":cards"
  local lock, inactive = {busy = false}, {}
  local view, selection, previous, rosterChanged
  local faces = {}
  local session = Setonix.storage.get("cards")
  local timer
  local host, seats, paused, exposed = nil, {}, false, false
  local confirmSeats = false
  local variants, defaultVariant = {}, nil
  for _, option in ipairs(game.variants or {}) do
    defaultVariant = defaultVariant or option.id
    variants[option.id] = option.label
  end
  local dialog, serial = nil, 0

  local function openRules()
    serial += 1
    dialog = {id = "card_rules_" .. serial, player = host or session.turn}
    local choices = {}
    for _, option in ipairs(game.variants) do
      local label = option.id == session.variant and "Keep " .. option.label or option.label
      table.insert(choices, {id = option.id, label = label})
    end
    Setonix.send(Setonix.server.events.dialogOpened({
      id = dialog.id, title = "Change rules and start a new deal?", actions = choices,
    }), dialog.player)
  end

  local function openPlayers()
    serial += 1
    dialog = {id = "card_players_" .. serial, player = host, seating = true}
    local choices = {{id = "auto", label = "Auto · fill empty seats"}}
    for bots = 0, game.seats - 1 do
      local people = game.seats - bots
      table.insert(choices, {id = "bots_" .. bots,
        label = people .. (people == 1 and " human · " or " humans · ")
          .. bots .. (bots == 1 and " bot" or " bots")})
    end
    Setonix.send(Setonix.server.events.dialogOpened({
      id = dialog.id, title = "Choose seats and start a new deal", actions = choices,
    }), host)
  end

  local function reviewSeats()
    local lines = {"Reveal saved hands to these players?"}
    for seat = 1, humans do
      if not seats[seat] then return end
      table.insert(lines, "Seat " .. seat .. " · Player " .. seats[seat])
    end
    serial += 1
    dialog = {id = "card_seats_" .. serial, player = host, review = true}
    Setonix.send(Setonix.server.events.dialogOpened({
      id = dialog.id, title = table.concat(lines, "\n"),
      actions = {{id = "resume", label = "Reveal saved hands"}},
    }), host)
  end

  local function closeRules()
    if not dialog then return end
    local current = dialog
    dialog = nil
    Setonix.send(Setonix.server.events.dialogsClosed({current.id}), current.player)
  end

  local function valid(saved)
    if type(saved) ~= "table" or saved.version ~= 1 or saved.game ~= game.title
      or type(saved.scores) ~= "table" or type(saved.state) ~= "table"
      or (saved.turn ~= nil and type(saved.turn) ~= "number") then return false end
    for _, value in ipairs({saved.moves or 0, saved.elapsedMs or 0}) do
      if type(value) ~= "number" or value < 0 or value > 1e12 then return false end
    end
    if saved.moves and saved.moves % 1 ~= 0 then return false end
    for id, points in pairs(saved.scores) do
      if not tonumber(id) or type(points) ~= "number" or points < 0 then return false end
    end
    if saved.finalists ~= nil then
      if type(saved.finalists) ~= "table" then return false end
      for _, id in ipairs(saved.finalists) do if type(id) ~= "number" then return false end end
    end
    if (defaultVariant or saved.variant) and not variants[saved.variant] then return false end
    if game.seats then
      humans = saved.humans
      if type(humans) ~= "number" or humans % 1 ~= 0 or humans < 1 or humans > game.seats
        or (saved.bots ~= nil and saved.bots ~= game.seats - humans) then return false end
    end
    return game.valid(saved.state, saved.variant)
  end

  local function participants()
    local ids = {}
    for _, player in ipairs(Setonix.players.all()) do
      if not inactive[player.id] then table.insert(ids, player.id) end
    end
    table.sort(ids)
    return ids
  end

  local function deal(variant, bots)
    Summary.clear()
    if game.seats then
      local ids = participants()
      humans = bots and game.seats - bots or math.clamp(#ids, 1, game.seats)
      -- Keep the host and current players ahead of newly connected guests,
      -- even when the server has reused a lower channel number.
      local reserved = {}
      local function keep(id)
        if id and #reserved < humans and table.find(ids, id) and not table.find(reserved, id) then
          table.insert(reserved, id)
        end
      end
      keep(host)
      for i = 1, game.seats do keep(seats[i]) end
      seats, paused, exposed, confirmSeats = reserved, false, false, false
    end
    timer = Setonix.timer()
    session = {version = 1, moves = 0, elapsedMs = 0, game = game.title, scores = {}, variant = variant, bots = bots,
      humans = game.seats and humans or nil,
      state = game.deal(Cards.deck(), variant)}
    if game.seats and humans > 1 then session.exposed = false end
    selection, previous = nil, nil
  end

  local function save()
    Setonix.storage.set("cards", session)
  end

  local function checkpoint()
    session.elapsedMs = timer.elapsed()
    save()
  end

  local function updateTimer(playing)
    if playing then timer.resume() else timer.pause() end
    if not playing then session.elapsedMs = timer.elapsed() end
    if not view.result then Summary.clear() end
  end

  local function cell(index)
    return field:cell(index % game.width, math.floor(index / game.width))
  end

  -- A back is deliberately anonymous, even on the host's public board.
  -- Diff against the last projection, as board events may still be queued.
  local function project(visible)
    for i = 0, game.width * game.height - 1 do
      local face = visible[i]
      if face ~= faces[i] then
        local objects = {}
        if face then
          for j, card in ipairs(type(face) == "table" and face or {face}) do
            objects[j] = Setonix.object(asset, {
              hidden = card == true, variation = type(card) == "string" and card or nil,
            })
          end
        end
        cell(i):setObjects(objects)
      end
    end
    faces = visible
  end

  local function hints()
    local moves, markers = {}, {}
    local marks = table.clone(view.marks)
    for from, destinations in pairs(view.moves) do
      local targets = {}
      for to in pairs(destinations) do
        table.insert(targets, {cell = cell(to)})
        if selection == from then marks[to] = "move" end
      end
      table.insert(moves, {from = cell(from), targets = targets})
    end
    if selection then marks[selection] = "selection" end
    for index, name in pairs(marks) do
      table.insert(markers, {cell = cell(index), marker = name})
    end
    return {table = field.name, moves = moves, markers = markers}
  end

  local function rulesText()
    return type(game.rules) == "function" and game.rules(session.variant) or game.rules
  end

  -- Keep the local host's hand out of join snapshots too. A private board
  -- travels only in its owner's targeted toolbar alongside the legal moves.
  local function sendView(id, personal, actions, controls, outcome)
    local boardHints = controls or {table = field.name, moves = {}}
    boardHints.stacks = game.stacks
    if personal then
      local cells = {}
      for i, face in pairs(personal.faces) do
        cells[cell(i):key()] = {
          quarterTurns = personal.turns[i],
          objects = {Setonix.object(asset, {
            hidden = face == true, variation = type(face) == "string" and face or nil,
          })},
        }
      end
      boardHints.view = {
        cells = cells, background = Setonix.namespace() .. ":grid",
        minCell = {0, 0}, maxCell = {game.width - 1, game.height - 1},
      }
    end
    Setonix.player(id):setToolbar({editable = false, actions = actions, boardHints = boardHints})
    if not outcome then return end
    local replay
    for _, action in ipairs(actions) do
      if action.id == "new_deal" then replay = action end
    end
    Summary.show(id, outcome.won and Summary.winTitle or outcome.message,
      session.moves, session.elapsedMs, replay, outcome.points and {Points = tostring(outcome.points)})
  end

  local function releaseSeat(i)
    seats[i] = nil
    if dialog and dialog.review then closeRules() end
    if exposed then paused = true end
  end

  local function seatedRefresh(ids)
    local occupied, count, backs = {}, 0, {}
    for i, id in pairs(seats) do
      if not table.find(ids, id) then
        releaseSeat(i)
      else
        occupied[id] = i
        count += 1
      end
    end
    if not table.find(ids, host) then
      host = ids[1]
      for seat = 1, humans do
        if seats[seat] then
          host = seats[seat]
          break
        end
      end
    end
    if not paused then
      for _, id in ipairs(ids) do
        if not occupied[id] then
          for seat = 1, humans do
            if not seats[seat] then
              seats[seat], occupied[id] = id, seat
              count += 1
              break
            end
          end
        end
      end
    end
    local waiting = paused or count < humans or confirmSeats
    if not waiting then
      exposed = true
      if humans > 1 then session.exposed = true end
    end
    local views = {}
    for seat = 1, humans do
      local personal = board(game, session, ids, seat)
      views[seat] = personal
      for i in pairs(personal.faces) do backs[i] = true end
    end
    local actor = views[1].actor
    if views[1].result then actor = 1 end
    assert(Cards.human(actor), "Expected a human turn")
    view = views[actor]
    session.turn = seats[actor]
    if waiting then session.turn, selection = nil, nil end
    updateTimer(not waiting and not view.result)
    project(backs)
    local bots = game.seats - humans
    local summary = count .. "/" .. humans .. " humans · " .. bots .. (bots == 1 and " bot" or " bots")
      .. (session.bots == nil and " · Auto" or "")
    local variant = variants[session.variant]
    local instruction = "The host chooses Players to set the bot count. Auto seats connected players on a new deal."
    for _, id in ipairs(ids) do
      local seat = occupied[id]
      local personal = views[seat]
      local active = session.turn == id
      local buttons = active and table.clone(view.buttons) or {}
      if id == host then
        if confirmSeats and count == humans then
          table.insert(buttons, Setonix.toolbarAction("confirm_seats", "Confirm seats"))
        end
        if defaultVariant then table.insert(buttons, Setonix.toolbarAction("rules", "Rules")) end
        table.insert(buttons, Setonix.toolbarAction("players", "Players"))
        table.insert(buttons, Setonix.toolbarAction("new_deal", session.variant == "match" and "New match" or "New deal"))
      end
      if active then view.controls = buttons end
      sendView(id, not waiting and personal or nil, buttons, active and hints() or nil,
        not waiting and personal and personal.result or nil)
      local lines = {"# " .. game.title, (variant and "**" .. variant .. "** · " or "") .. summary}
      if paused then
        table.insert(lines, "A player left. The host can start a new deal to reassign seats.")
      elseif count < humans then
        table.insert(lines, "Waiting for " .. (humans - count) .. " more to join.")
      elseif confirmSeats then
        if seat then table.insert(lines, "Seat " .. seat .. " · Player " .. id .. " (you)") end
        table.insert(lines, "Saved hands are hidden. The host can choose **Confirm seats** to check the order or start a new deal.")
      elseif not personal then
        table.insert(lines, "Spectating. Ask the host for a seat in the next deal.")
      elseif not view.result and humans > 1 then
        table.insert(lines, "**Seat " .. seat .. "** · " .. (active and "Your turn" or "Seat " .. actor .. " to play"))
      end
      if personal and not waiting then table.insert(lines, table.concat(personal.lines, "\n\n")) end
      table.insert(lines, "## Rules\n\n" .. rulesText() .. "\n\n" .. instruction)
      Setonix.notes.set(game.title, table.concat(lines, "\n\n"), id)
    end
    save()
  end

  local function refresh()
    rosterChanged = false
    local ids = participants()
    if dialog and not table.find(ids, dialog.player) then dialog = nil end
    if game.seats then
      seatedRefresh(ids)
      return
    end
    if #ids > 0 and not table.find(ids, session.turn) then
      if session.turn and game.onTransfer then game.onTransfer(session.state) end
      session.turn, selection = ids[1], nil
    end
    view = board(game, session, ids)
    if not view.result and #ids > 1 then view.status("**Player " .. session.turn .. " to play**") end
    -- Preserve the final standings even after the players leave the table.
    if view.result and game.competitive and not session.finalists then session.finalists = ids end
    updateTimer(#ids > 0 and not view.result)
    local leaders, best = {}, -1
    local seats = session.finalists or ids
    if game.competitive and #seats > 1 then
      local scores = {}
      for _, id in ipairs(seats) do
        local points = session.scores[tostring(id)] or 0
        table.insert(scores, "Player " .. id .. " · " .. points)
        if points > best then best, leaders = points, {} end
        if points == best then table.insert(leaders, tostring(id)) end
      end
      view.status(table.concat(scores, "  \n"))
      if view.result then
        view.status((#leaders == 1 and "Winner · " or "Tied · ") .. table.concat(leaders, ", "))
      end
    end
    if previous then
      view.action("undo", "Undo", function()
        session.state, previous = previous, nil
      end)
    end
    if defaultVariant then
      table.insert(view.lines, 1, "**" .. variants[session.variant] .. "**")
      view.action("rules", "Rules", openRules)
    end
    local restartLabel = session.variant == "match" and "New match" or "New deal"
    view.action("new_deal", restartLabel, function() deal(session.variant) end)
    save()
    project(view.faces)
    local controls = hints()
    for _, id in ipairs(ids) do
      local active = id == session.turn
      local result = view.result
      if result and game.competitive then
        result = table.clone(result)
        result.points = session.scores[tostring(id)] or 0
        if #seats > 1 then
          result.won = #leaders == 1 and leaders[1] == tostring(id)
          result.message = (#leaders == 1 and "Winner · " or "Tied · ") .. table.concat(leaders, ", ")
        end
      end
      sendView(id, nil, active and view.buttons or {}, active and controls or nil, result)
    end
    Setonix.notes.set(game.title, "# " .. game.title .. "\n\n"
      .. table.concat(view.lines, "\n\n") .. "\n\n## Rules\n\n" .. rulesText())
  end

  local function indexOf(position)
    if not position or position.table ~= field.name or position.x < 0 or position.y < 0
      or position.x >= game.width or position.y >= game.height then return nil end
    return position.y * game.width + position.x
  end

  local function input(event)
    -- Closing a hosted connection can drop all peers without individual
    -- leave events. Reclaim a vacant turn before checking the next input.
    local ids = participants()
    if not table.find(ids, event.source) then return end
    if not table.find(ids, session.turn) then
      refresh()
    elseif game.seats then
      for _, id in pairs(seats) do
        if not table.find(ids, id) then
          refresh()
          break
        end
      end
    end
    if dialog then
      if event.id ~= dialog.id or event.source ~= dialog.player then return end
      local choice = event.value and event.value.buttonPressed
      local seating, review = dialog.seating, dialog.review
      closeRules()
      if review then
        if choice == "resume" and not rosterChanged then
          confirmSeats = false
          refresh()
        end
      elseif seating then
        local bots = tonumber(string.match(choice or "", "^bots_(%d+)$"))
        if choice == "auto" or (bots and bots < game.seats) then
          deal(session.variant, bots)
          refresh()
        end
      elseif variants[choice] and choice ~= session.variant then
        deal(choice, session.bots)
        refresh()
      end
      return
    end
    if game.seats and event.source == host then
      if event.actionId == "confirm_seats" and confirmSeats then
        reviewSeats()
        return
      end
      if event.actionId == "players" then
        openPlayers()
        return
      end
      if event.actionId == "rules" and defaultVariant then
        openRules()
        return
      end
      if event.actionId == "new_deal" then
        deal(session.variant, session.bots)
        refresh()
        return
      end
    end
    if session.turn ~= event.source then return end
    local callback
    if event.actionId then
      callback = view.actions[event.actionId]
    elseif event.from then
      if #event.objects ~= 1 or event.objects[1] ~= 0 then return end
      local targets = view.moves[indexOf(event.from)]
      callback = targets and targets[indexOf(event.to)]
    elseif event.selected and event.cell then
      local i = indexOf(event.cell)
      local targets = view.moves[selection]
      callback = (targets and targets[i]) or view.taps[i]
      if not callback and (selection or view.moves[i] or game.clearSelection) then
        selection = i ~= selection and view.moves[i] and i or nil
        if game.clearSelection and game.clearSelection(session.state) then
          refresh()
        else
          sendView(event.source, game.seats and view or nil, view.controls or view.buttons, hints())
        end
      end
    end
    if not callback then return end
    if event.actionId == "rules" then
      callback()
      return
    end
    selection = nil
    -- Choosing the first card of a group is not itself an undoable move.
    local before
    if game.undo and event.actionId ~= "undo" and event.actionId ~= "new_deal" then
      before = snapshot(session.state)
    end
    local round = session
    local committed = callback()
    if session == round and committed ~= false then
      if event.actionId == "undo" then
        session.moves = math.max(0, session.moves - 1)
      elseif event.actionId ~= "continue" and event.actionId ~= "next" then
        session.moves += 1
      end
    end
    if before and committed ~= false then
      if game.clearSelection then game.clearSelection(before) end
      previous = before
    end
    refresh()
  end

  -- A join or departure can arrive while a board update yields to the host.
  local function flushRoster()
    while rosterChanged do refresh() end
  end
  local function presence(id, unavailable)
    inactive[id] = unavailable
    rosterChanged = true
    if lock.busy then return end
    lock.busy = true
    local ok, failure = pcall(flushRoster)
    lock.busy = false
    if not ok then error(failure) end
  end
  local guarded = Setonix.events.guard(function(event)
    input(event)
    flushRoster()
  end, lock)
  for _, name in ipairs({"cell_switched", "objects_moved", "toolbar_action"}) do
    Setonix.events.on(name, guarded)
  end
  Setonix.events.on("dialog_close_request", function(event)
    if dialog and event.id == dialog.id then guarded(event) end
  end)
  Summary.listen(lock, function(id)
    input({source = id, actionId = "new_deal"})
    flushRoster()
  end)
  Setonix.events.block({
    "objects_spawned", "objects_removed", "cell_hide_changed", "cell_rotated", "object_index_changed",
    "shuffle_cell_request", "cell_roll_request", "boards_spawn_request",
    "board_remove_request", "board_move_request", "merge_strategy_changed",
    "table_bounds_changed", "table_removed", "table_renamed", "background_changed",
  })
  Setonix.events.block({"note_changed", "note_removed"}, function(event) return event.name == game.title end)
  Setonix.events.on("user_joined", function(event)
    local response = event.serverEvent
    -- A host restart can reuse a channel without delivering user_left.
    for i, id in pairs(seats) do
      if id == event.player.id then
        releaseSeat(i)
        if id == host then host = nil end
        break
      end
    end
    presence(event.player.id, response and response.type == "AuthenticatedRequested" or nil)
  end)
  Setonix.events.on("authenticate_request", function(event)
    local response = event.serverEvent
    if response and response.type == "WorldInitialized" then presence(event.source, nil) end
  end)
  Setonix.events.on("user_left", function(event)
    local id = event.player.id
    -- Connection IDs are reusable. A new guest starts with zero points.
    if not session.finalists then session.scores[tostring(id)] = nil end
    if id == session.turn then
      if game.onTransfer then game.onTransfer(session.state) end
      session.turn, selection = nil, nil
    end
    presence(id, true)
  end)
  Setonix.events.on("world_saving", checkpoint)
  Setonix.events.on("world_closing", function()
    closeRules()
    checkpoint()
    field:setBounds(minimum, maximum)
    Setonix.server.setToolbar({editable = true})
  end)

  local ok, restored = pcall(valid, session)
  if not ok or not restored then
    deal(defaultVariant)
  else
    session.moves = session.moves or 0
    session.elapsedMs = session.elapsedMs or 0
    timer = Summary.timer(session.elapsedMs)
    confirmSeats = game.seats and humans > 1 and session.exposed ~= false
  end
  field:setBounds({x = 0, y = 0}, {x = game.width - 1, y = game.height - 1})
  -- Clear any obsolete cards from a previous save, even when replacing a
  -- damaged round. Never use public cells as the source for game rules.
  for key, entry in pairs(field:cells()) do
    local i = indexOf(field:cell(key))
    if i and entry.objects and #entry.objects > 0 then faces[i] = false end
  end
  refresh()
end
