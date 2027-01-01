--!nolint UnknownGlobal

-- Rules use an independent position. The canvas is an asynchronous projection,
-- never the source of truth for legality, captures or draw claims.
local Chess = {}
local Files = "abcdefgh"
local Promotions = {"q", "r", "b", "n"}
local Names = {p = "pawn", n = "knight", b = "bishop", r = "rook", q = "queen", k = "king"}
local KnightSteps = {{1, 2}, {2, 1}, {2, -1}, {1, -2}, {-1, -2}, {-2, -1}, {-2, 1}, {-1, 2}}
local Directions = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}, {1, 1}, {1, -1}, {-1, 1}, {-1, -1}}

local function other(color) return color == "w" and "b" or "w" end
local function square(x: number, y: number)
  if type(x) ~= "number" or type(y) ~= "number" or x % 1 ~= 0 or y % 1 ~= 0 then return nil end
  if x < 1 or x > 8 or y < 1 or y > 8 then return nil end
  return string.sub(Files, x, x) .. tostring(9 - y)
end
local function coordinates(s)
  if type(s) ~= "string" or not string.match(s, "^[a-h][1-8]$") then return nil end
  local rank = tonumber(string.sub(s, 2, 2))
  if not rank then return nil end
  return string.find(Files, string.sub(s, 1, 1), 1, true), 9 - rank
end
local function pieceAt(position, x, y)
  local s = square(x, y)
  return s and position.board[s]
end

function Chess.new()
  local position = {board = {}, turn = "w", rights = "KQkq", halfmove = 0, fullmove = 1}
  for x, kind in ipairs({"r", "n", "b", "q", "k", "b", "n", "r"}) do
    position.board[square(x, 1)] = "b" .. kind
    position.board[square(x, 2)] = "bp"
    position.board[square(x, 7)] = "wp"
    position.board[square(x, 8)] = "w" .. kind
  end
  return position
end

function Chess.attacked(position, target, color)
  local x, y = coordinates(target)
  local step = color == "w" and -1 or 1
  for _, dx in ipairs({-1, 1}) do
    if pieceAt(position, x + dx, y - step) == color .. "p" then return true, square(x + dx, y - step) end
  end
  for _, delta in ipairs(KnightSteps) do
    local nx, ny = x + delta[1], y + delta[2]
    if pieceAt(position, nx, ny) == color .. "n" then return true, square(nx, ny) end
  end
  for index, delta in ipairs(Directions) do
    for distance = 1, 7 do
      local nx, ny = x + delta[1] * distance, y + delta[2] * distance
      if not square(nx, ny) then break end
      local piece = pieceAt(position, nx, ny)
      if piece then
        if string.sub(piece, 1, 1) == color then
          local kind = string.sub(piece, 2)
          if kind == "q" or (index <= 4 and kind == "r") or (index > 4 and kind == "b")
            or (distance == 1 and kind == "k") then return true, square(nx, ny) end
        end
        break
      end
    end
  end
  return false
end

function Chess.check(position, color)
  for s, piece in pairs(position.board) do
    if piece == color .. "k" then
      local attacked, attacker = Chess.attacked(position, s, other(color))
      return attacked, attacker, s
    end
  end
  return true -- Missing kings are never legal positions.
end

function Chess.apply(position, move)
  local next = {
    board = table.clone(position.board), turn = other(position.turn), rights = position.rights,
    halfmove = position.halfmove + 1, fullmove = position.fullmove + (position.turn == "b" and 1 or 0),
  }
  local piece = position.board[move.from]
  local color, kind = string.sub(piece, 1, 1), string.sub(piece, 2)
  local fx, fy = coordinates(move.from)
  local tx, ty = coordinates(move.to)
  local capture = position.board[move.to] ~= nil or move.enPassant
  next.board[move.from] = nil
  next.board[move.to] = move.promotion and color .. move.promotion or piece
  if move.enPassant then next.board[square(tx, fy)] = nil end
  if kind == "k" and math.abs(tx - fx) == 2 then
    local rookFrom = square(tx > fx and 8 or 1, fy)
    local rookTo = square(tx > fx and 6 or 4, fy)
    next.board[rookTo], next.board[rookFrom] = next.board[rookFrom], nil
  end
  local remove = ""
  if kind == "k" then remove = color == "w" and "KQ" or "kq" end
  for s, right in pairs({a1 = "Q", h1 = "K", a8 = "q", h8 = "k"}) do
    if move.from == s or move.to == s then remove ..= right end
  end
  for index = 1, #remove do next.rights = string.gsub(next.rights, string.sub(remove, index, index), "") end
  if kind == "p" then
    next.halfmove = 0
    if math.abs(ty - fy) == 2 then next.ep = square(fx, (fy + ty) / 2) end
  end
  if capture then next.halfmove = 0 end
  return next
end

-- Keep movement rules separate from the final king-safety test so a rejected
-- move can explain which failed, without testing every other piece first.
local function candidateMoves(position, origin)
  local candidates = {}
  local function add(from, to, enPassant)
    if to == nil then return end
    local target = position.board[to]
    if target and (string.sub(target, 1, 1) == position.turn or string.sub(target, 2) == "k") then return end
    local _, y = coordinates(to)
    if string.sub(position.board[from], 2) == "p" and (y == 1 or y == 8) then
      for _, promotion in ipairs(Promotions) do
        table.insert(candidates, {from = from, to = to, promotion = promotion})
      end
    else
      table.insert(candidates, {from = from, to = to, enPassant = enPassant or nil})
    end
  end
  for from, piece in pairs(position.board) do
    if origin and from ~= origin then continue end
    if string.sub(piece, 1, 1) ~= position.turn then continue end
    local kind = string.sub(piece, 2)
    local x, y = coordinates(from)
    if kind == "p" then
      local step = position.turn == "w" and -1 or 1
      if square(x, y + step) and not pieceAt(position, x, y + step) then
        add(from, square(x, y + step))
        if y == (position.turn == "w" and 7 or 2) and not pieceAt(position, x, y + 2 * step) then
          add(from, square(x, y + 2 * step))
        end
      end
      for _, dx in ipairs({-1, 1}) do
        local to = square(x + dx, y + step)
        local target: string? = to and position.board[to]
        if target and string.sub(target, 1, 1) ~= position.turn then add(from, to) end
        if to and to == position.ep and not target and pieceAt(position, x + dx, y) == other(position.turn) .. "p" then
          add(from, to, true)
        end
      end
    elseif kind == "n" then
      for _, delta in ipairs(KnightSteps) do add(from, square(x + delta[1], y + delta[2])) end
    else
      for index, delta in ipairs(Directions) do
        if kind == "b" and index <= 4 or kind == "r" and index > 4 then continue end
        for distance = 1, kind == "k" and 1 or 7 do
          local to = square(x + delta[1] * distance, y + delta[2] * distance)
          if not to then break end
          add(from, to)
          if position.board[to] then break end
        end
      end
      if kind == "k" then
        local rank = position.turn == "w" and "1" or "8"
        if from == "e" .. rank and not Chess.check(position, position.turn) then
          for _, kingSide in ipairs({true, false}) do
            local right = kingSide and "K" or "Q"
            if position.turn == "b" then right = string.lower(right) end
            local rook = (kingSide and "h" or "a") .. rank
            local transit = (kingSide and "f" or "d") .. rank
            local to = (kingSide and "g" or "c") .. rank
            if string.find(position.rights, right, 1, true) and position.board[rook] == position.turn .. "r"
              and not position.board[transit] and not position.board[to]
              and (kingSide or not position.board["b" .. rank])
              and not Chess.attacked(position, transit, other(position.turn))
              and not Chess.attacked(position, to, other(position.turn)) then add(from, to) end
          end
        end
      end
    end
  end
  return candidates
end

function Chess.moves(position)
  local legal = {}
  for _, move in ipairs(candidateMoves(position)) do
    if not Chess.check(Chess.apply(position, move), position.turn) then
      table.insert(legal, move)
    end
  end
  return legal
end

function Chess.find(position, from, to, promotion, allowPending)
  for _, move in ipairs(candidateMoves(position, from)) do
    if move.from == from and move.to == to and (move.promotion == promotion or (allowPending and not promotion)) then
      local unsafe, attacker = Chess.check(Chess.apply(position, move), position.turn)
      if unsafe then return nil, true, attacker end
      return move
    end
  end
  return nil
end

function Chess.key(position)
  local parts = {position.turn, position.rights}
  -- En passant only distinguishes repetitions when a legal capture exists.
  local ep = "-"
  if position.ep then
    local x, y = coordinates(position.ep)
    local row = y + (position.turn == "w" and 1 or -1)
    for _, dx in ipairs({-1, 1}) do
      local from = square(x + dx, row)
      if from and position.board[from] == position.turn .. "p" and Chess.find(position, from, position.ep) then
        ep = position.ep
        break
      end
    end
  end
  table.insert(parts, ep)
  for y = 1, 8 do for x = 1, 8 do table.insert(parts, pieceAt(position, x, y) or "--") end end
  return table.concat(parts, ":")
end

function Chess.insufficient(position)
  local minors, bishops, bishopColor = 0, 0, nil
  for s, piece in pairs(position.board) do
    local kind = string.sub(piece, 2)
    if kind == "k" then continue end
    if kind ~= "b" and kind ~= "n" then return false end
    minors += 1
    if kind == "b" then
      local x, y = coordinates(s)
      local color = (x + y) % 2
      if bishopColor ~= nil and bishopColor ~= color then return false end
      bishopColor = color
      bishops += 1
    end
  end
  return minors <= 1 or bishops == minors
end

function Chess.valid(position)
  if type(position) ~= "table" or type(position.board) ~= "table"
    or not table.find({"w", "b"}, position.turn) or type(position.rights) ~= "string"
    or not string.match(position.rights, "^K?Q?k?q?$") then return false end
  for _, key in ipairs({"halfmove", "fullmove"}) do
    if type(position[key]) ~= "number" or position[key] % 1 ~= 0 or position[key] < (key == "fullmove" and 1 or 0)
      or position[key] == math.huge then return false end
  end
  if position.ep ~= nil then
    if not coordinates(position.ep) or string.sub(position.ep, 2) ~= (position.turn == "w" and "6" or "3") then return false end
    local x, y = coordinates(position.ep)
    if position.board[position.ep] or pieceAt(position, x, y + (position.turn == "w" and 1 or -1)) ~= other(position.turn) .. "p" then return false end
  end
  local kings, count = {w = 0, b = 0}, 0
  for s, piece in pairs(position.board) do
    local _, y = coordinates(s)
    if not y or type(piece) ~= "string" or not string.match(piece, "^[wb][pnbrqk]$") then return false end
    local kind = string.sub(piece, 2)
    if kind == "p" and (y == 1 or y == 8) then return false end
    if kind == "k" then local color = string.sub(piece, 1, 1); kings[color] += 1 end
    count += 1
  end
  return count <= 32 and kings.w == 1 and kings.b == 1 and not Chess.check(position, other(position.turn))
end

-- Mode integration.
local StorageKey = "chess.match"
local NoteName = "Chess"
local Match, Timer
local TableRef
local Rendered = {}
local Departed = {}
local Toolbars = {}
local Empty = {}
local MoveRows, CheckMarkers
local Claim
local Dialogs = {}
local DialogSerial = 0
local ActionLock = {busy = false}
local refresh
local function colorName(color) return color == "w" and "White" or "Black" end
local function online(excluded)
  local ids = {}
  for _, player in ipairs(Setonix.players.all()) do
    if player.id ~= excluded and not Departed[player.id] then table.insert(ids, player.id) end
  end
  return Setonix.collections.sorted(ids)
end
local function owns(id, color) return Match.seats[color] == id end
local function participant(id) return owns(id, "w") or owns(id, "b") end
local function bothSeated() return Match.seats.w ~= nil and Match.seats.b ~= nil end
local function playerColor(id) return Match.hotseat and Match.position.turn or (owns(id, "w") and "w" or "b") end
local function reply(id, message) Setonix.player(id):sendMessage(message) end
local function save() Setonix.storage.set(StorageKey, Match) end
local function closeDialog(id)
  local dialog = Dialogs[id]
  if not dialog then return end
  Dialogs[id] = nil
  Setonix.send(Setonix.server.events.dialogsClosed({dialog.id}), id)
end
local function closeDialogs()
  for id in pairs(Dialogs) do closeDialog(id) end
end
local function ask(id, kind, title, actions)
  closeDialog(id)
  -- A delayed response must not apply to a later decision of the same kind.
  DialogSerial += 1
  local key = "chess_" .. kind .. "_" .. DialogSerial
  Dialogs[id] = {id = key, kind = kind}
  Setonix.send(Setonix.server.events.dialogOpened({id = key, title = title, actions = actions}), id)
end
local function matchesCell(cell, objects)
  local current = cell and cell.objects or {}
  if #current ~= #objects then return false end
  if #current == 0 then return true end
  local object = current[1]
  local asset = object.asset
  if type(asset) == "table" then asset = asset.namespace .. ":" .. asset.id end
  return not object.hidden and asset == objects[1].asset and object.variation == objects[1].variation
end
local function figure(piece)
  local color = string.sub(piece, 1, 1) == "w" and "white" or "black"
  return Setonix.object(Setonix.namespace() .. ":chess_" .. color, {variation = Names[string.sub(piece, 2)]})
end
local function render(initialCells)
  for y = 1, 8 do for x = 1, 8 do
    local s = square(x, y)
    local piece = Match.position.board[s]
    if Rendered[s] ~= (piece or false) then
      local objects = piece and {figure(piece)} or {}
      local cell = TableRef:cell(x, y)
      if not initialCells or not matchesCell(initialCells[cell:key()], objects) then cell:setObjects(objects) end
      Rendered[s] = piece or false
    end
  end end
end
local function finish(result, winner)
  Timer.pause()
  Match.elapsedMs = Timer.elapsed()
  closeDialogs()
  Match.phase, Match.result, Match.pending, Match.offer = "finished", result, nil, nil
  Match.votes = {}
  Setonix.server.broadcast(result)
  for _, id in ipairs(online()) do
    if participant(id) then
      local won = winner and owns(id, winner) and not Match.hotseat
      Summary.show(id, won and Summary.winTitle or result, #Match.history, Match.elapsedMs,
        {id = "chess_rematch", label = "Rematch"})
    end
  end
end
-- A player can declare a legal intended move without playing it. Show one
-- qualifying move in the confirmation, and only search when a claim is near.
local function availableClaim(position, moves)
  if (Match.repetitions[Chess.key(position)] or 0) >= 3 then return {reason = "threefold repetition"} end
  if position.halfmove >= 100 then return {reason = "the fifty-move rule"} end
  local repeated = false
  for key, count in pairs(Match.repetitions) do
    if count >= 2 and string.sub(key, 1, 1) == other(position.turn) then repeated = true; break end
  end
  if position.halfmove < 99 and not repeated then return nil end
  for _, move in ipairs(moves) do
    local next = Chess.apply(position, move)
    if next.halfmove >= 100 then return {reason = "the fifty-move rule", move = move} end
    if repeated and (Match.repetitions[Chess.key(next)] or 0) >= 2 then
      return {reason = "threefold repetition", move = move}
    end
  end
  return nil
end
-- Build the projection once per position. The move handler still validates
-- the player's seat and the submitted move against the authoritative board.
local function updateHints(position, moves, checkedKing)
  local bySquare = {}
  MoveRows = {}
  for _, move in ipairs(moves) do
    -- The four promotion choices share one destination on the board.
    if move.promotion and move.promotion ~= "q" then continue end
    local row = bySquare[move.from]
    if not row then
      row = {from = TableRef:cell(coordinates(move.from)), targets = {}}
      bySquare[move.from] = row
      table.insert(MoveRows, row)
    end
    local capture = move.enPassant or position.board[move.to] ~= nil
    table.insert(row.targets, {
      cell = TableRef:cell(coordinates(move.to)),
      marker = capture and "capture" or "move",
    })
  end
  CheckMarkers = checkedKing and {{cell = TableRef:cell(coordinates(checkedKing)), marker = "check"}} or Empty
end
local function adjudicate()
  local position = Match.position
  local moves = Chess.moves(position)
  local check, _, king = Chess.check(position, position.turn)
  updateHints(position, moves, check and king)
  if Match.phase ~= "playing" then return end
  Claim = nil
  if #moves == 0 then
    local winner = check and other(position.turn)
    if winner then finish(colorName(winner) .. " wins by checkmate.", winner)
    else finish("Draw by stalemate.") end
  elseif Chess.insufficient(position) then finish("Draw by insufficient material.")
  elseif (Match.repetitions[Chess.key(position)] or 0) >= 5 then finish("Draw by fivefold repetition.")
  elseif position.halfmove >= 150 then finish("Draw by the seventy-five-move rule.")
  else Claim = availableClaim(position, moves) end
end
local function reconcile(excluded)
  local ids = online(excluded)
  local changed = false
  -- The local host keeps White when a hot-seat game gains an opponent.
  if Match.hotseat and #ids > 1 then
    changed = true
    Match.hotseat = false
    Match.seats.b = nil
  end
  for _, color in ipairs({"w", "b"}) do
    if Match.seats[color] ~= nil and not table.find(ids, Match.seats[color]) then
      changed = true
      Match.votes[tostring(Match.seats[color])] = nil
      Match.seats[color] = nil
      Match.offer = nil
    end
  end
  if Match.hotseat and #ids > 0 and Match.seats.w == nil and Match.seats.b == nil then
    changed = true
    Match.seats.w, Match.seats.b = ids[1], ids[1]
  end
  if changed then closeDialogs() end
  return changed
end
local function canMove(id)
  if Match.phase ~= "playing" then reply(id, "The game has ended. Choose Rematch."); return false end
  if not bothSeated() then reply(id, "Waiting for both players."); return false end
  if not owns(id, Match.position.turn) then reply(id, "It is " .. colorName(Match.position.turn) .. "'s turn."); return false end
  return true
end
local function commit(move)
  closeDialogs()
  local color = Match.position.turn
  if Match.offer and Match.offer ~= color then Match.offer = nil end
  Match.position = Chess.apply(Match.position, move)
  Match.pending = nil
  local key = Chess.key(Match.position)
  Match.repetitions[key] = (Match.repetitions[key] or 0) + 1
  table.insert(Match.history, move.from .. move.to .. (move.promotion or ""))
  adjudicate()
  render()
end
local function choosePiece(id)
  if not Match.pending or not canMove(id) then return end
  local actions = {}
  for _, kind in ipairs(Promotions) do
    table.insert(actions, {
      id = kind,
      label = string.gsub(Names[kind], "^%l", string.upper),
      figure = figure(Match.position.turn .. kind),
    })
  end
  ask(id, "promote", "Promote the pawn on " .. Match.pending.to .. " to…", actions)
end
local function move(id, from, to)
  if not canMove(id) then return end
  if Match.pending then reply(id, "Choose a promotion piece before moving again."); return end
  if not coordinates(from) or not coordinates(to) then reply(id, "Use squares such as e2 and e4."); return end
  local position = Match.position
  local piece, target = position.board[from], position.board[to]
  if not piece then reply(id, "There is no piece on " .. from .. "."); return end
  if string.sub(piece, 1, 1) ~= position.turn then reply(id, "It is " .. colorName(position.turn) .. "'s turn."); return end
  if from == to then reply(id, "Choose a different square."); return end
  if target and string.sub(target, 1, 1) == position.turn then reply(id, "You already have a piece on " .. to .. "."); return end
  local kind = string.sub(piece, 2)
  local candidate, unsafe, attacker = Chess.find(position, from, to, nil, true)
  if kind == "k" and attacker then
    local name = Names[string.sub(position.board[attacker], 2)]
    reply(id, colorName(other(position.turn)) .. "'s " .. name .. " on " .. attacker .. " attacks " .. to .. ".")
    return
  end
  if unsafe then reply(id, "That move would leave your king in check."); return end
  if not candidate then reply(id, "That " .. Names[kind] .. " cannot move to " .. to .. "."); return end
  if candidate.promotion then
    closeDialogs()
    Match.pending = {from = from, to = to}
    choosePiece(id)
  else commit(candidate) end
  return true
end
local function join(id, color)
  if Match.seats[color] == id then return end
  if Match.seats[color] ~= nil then reply(id, colorName(color) .. " is already taken."); return end
  if participant(id) then reply(id, "You already have a seat."); return end
  Match.hotseat = false
  Match.seats[color] = id
end
local function draw(id)
  if Match.phase ~= "playing" or not participant(id) or Match.pending or not bothSeated() then return false end
  if Match.hotseat then
    ask(id, "draw", "Agree to a draw?", {{id = "accept", label = "Agree"}})
    return false
  end
  if Match.offer and owns(id, Match.offer) then return false end
  local newOffer = Match.offer == nil
  Match.offer = Match.offer or playerColor(id)
  ask(Match.seats[other(Match.offer)], "draw", colorName(Match.offer) .. " offers a draw", {
    {id = "decline", label = "Decline"}, {id = "accept", label = "Accept"},
  })
  return newOffer
end
local function rematch(id)
  if Match.phase ~= "finished" or not participant(id) then return end
  Match.votes[tostring(id)] = true
  if Match.seats.w and Match.seats.b and Match.votes[tostring(Match.seats.w)] and Match.votes[tostring(Match.seats.b)] then
    Summary.clear()
    Timer = Setonix.timer()
    Match.elapsedMs = 0
    Match.position = Chess.new()
    Match.phase, Match.result, Match.pending, Match.offer = "playing", nil, nil, nil
    Match.history, Match.votes = {}, {}
    Match.repetitions = {[Chess.key(Match.position)] = 1}
    adjudicate()
    render()
  end
end
local function actionsFor(id, active)
  local actions = {}
  local function add(name, label)
    table.insert(actions, Setonix.toolbarAction("chess_" .. name, label))
  end
  if not participant(id) then
    if not Match.seats.w then add("white", "Join White") end
    if not Match.seats.b then add("black", "Join Black") end
  elseif Match.phase == "finished" then
    if not Match.votes[tostring(id)] then add("rematch", "Rematch") end
  else
    if Match.pending then
      if active then add("promote", "Choose piece") end
    elseif bothSeated() then
      if not Match.offer then add("draw", "Offer draw")
      elseif owns(id, other(Match.offer)) then add("draw", "Respond to draw") end
      if active and Claim then add("claim", "Claim draw") end
    end
    add("resign", "Resign")
  end
  return actions
end
local function toolbarChanged(previous, actions, moves)
  if not previous or previous.boardHints.moves ~= moves or previous.boardHints.markers ~= CheckMarkers then return true end
  if #previous.actions ~= #actions then return true end
  for i, action in ipairs(actions) do
    local old = previous.actions[i]
    if old.id ~= action.id or old.label ~= action.label then return true end
  end
  return false
end
refresh = function(excluded)
  reconcile(excluded)
  if Match.phase == "playing" and bothSeated() then Timer.resume() else Timer.pause() end
  local position = Match.position
  for _, id in ipairs(online(excluded)) do
    local active = Match.phase == "playing" and owns(id, position.turn) and bothSeated()
    local actions = actionsFor(id, active)
    local moves = active and not Match.pending and MoveRows or Empty
    if toolbarChanged(Toolbars[id], actions, moves) then
      local hints = {table = Match.tableName, moves = moves, markers = CheckMarkers}
      local toolbar = {editable = false, actions = actions, boardHints = hints}
      Setonix.player(id):setToolbar(toolbar)
      Toolbars[id] = toolbar
    end
  end
  local lines = {"# Chess", ""}
  for _, color in ipairs({"w", "b"}) do
    table.insert(lines, "**" .. colorName(color) .. ":** " .. (Match.seats[color] and "Player " .. Match.seats[color] or "Open seat"))
  end
  table.insert(lines, "")
  if Match.phase == "finished" then
    table.insert(lines, "**" .. Match.result .. "**")
    if next(Match.votes) then table.insert(lines, "Waiting for the other player to agree to a rematch.") end
  else
    table.insert(lines, "**" .. colorName(position.turn) .. " to move" .. (#CheckMarkers > 0 and " — check!" or "") .. "**")
    if not bothSeated() then table.insert(lines, "Waiting for both players.") end
    if Match.pending then table.insert(lines, "Promotion pending on " .. Match.pending.to .. ".") end
    if Match.offer then table.insert(lines, colorName(Match.offer) .. " offers a draw.") end
  end
  if #Match.history > 0 then
    local recent = {}
    for index = math.max(1, #Match.history - 11), #Match.history do table.insert(recent, Match.history[index]) end
    table.insert(lines, "\nRecent moves: " .. table.concat(recent, " "))
  end
  Setonix.notes.set(NoteName, table.concat(lines, "\n"))
  save()
end
local function action(handler)
  return Setonix.events.guard(function(event)
    local seatsChanged = reconcile()
    -- Rejected moves only need a private reply, not a new note, toolbar and save.
    if handler(event) ~= false or seatsChanged then refresh() end
  end, ActionLock)
end
Summary.listen(ActionLock, function(id)
  rematch(id)
  refresh()
end)
local function resign(id)
  if Match.phase ~= "playing" or not participant(id) then return end
  local color = playerColor(id)
  local winner = other(color)
  local canMate = false
  for _, piece in pairs(Match.position.board) do
    if string.sub(piece, 1, 1) == winner and string.sub(piece, 2) ~= "k" then canMate = true; break end
  end
  if not canMate then finish("Draw by resignation: the opponent cannot checkmate."); return end
  finish(colorName(winner) .. " wins by resignation.", winner)
end
for name, handler in pairs({
  white = function(event) join(event.source, "w") end,
  black = function(event) join(event.source, "b") end,
  promote = function(event) choosePiece(event.source); return false end,
  resign = function(event)
    if Match.phase == "playing" and participant(event.source) then
      ask(event.source, "resign", "Resign as " .. colorName(playerColor(event.source)) .. "?", {{id = "resign", label = "Resign"}})
    end
    return false
  end,
  draw = function(event) return draw(event.source) end,
  claim = function(event)
    if Claim and not Match.pending and canMove(event.source) then
      local move = Claim.move
      local intent = move and (" with " .. move.from .. move.to .. (move.promotion or "")) or ""
      ask(event.source, "claim", "Claim a draw by " .. Claim.reason .. intent .. "?", {{id = "claim", label = "Claim draw"}})
    end
    return false
  end,
  rematch = function(event) rematch(event.source) end,
}) do Setonix.events.action("chess_" .. name, action(handler)) end
local answer = action(function(event)
  local id = event.source
  local dialog = Dialogs[id]
  if not dialog or dialog.id ~= event.id then return false end
  closeDialog(id)
  if Match.phase ~= "playing" or not participant(id) then return false end
  local button = event.value and event.value.buttonPressed
  if dialog.kind == "resign" and button == "resign" then
    resign(id)
  elseif dialog.kind == "draw" and not Match.pending and bothSeated()
    and (Match.hotseat or (Match.offer and owns(id, other(Match.offer)))) then
    if button == "accept" then finish("Draw by agreement.")
    elseif button == "decline" and Match.offer then Match.offer = nil
    else return false end
  elseif dialog.kind == "promote" and Match.pending and table.find(Promotions, button) and canMove(id) then
    local move = Chess.find(Match.position, Match.pending.from, Match.pending.to, button)
    if not move then return false end
    commit(move)
  elseif dialog.kind == "claim" and button == "claim" and Claim and not Match.pending and canMove(id) then
    finish("Draw claimed by " .. Claim.reason .. ".")
  else return false end
  return true
end)
Setonix.events.on("dialog_close_request", function(event)
  local dialog = Dialogs[event.source]
  if dialog and dialog.id == event.id then answer(event) end
end)
Setonix.events.on("objects_moved", action(function(event)
  if event.table ~= Match.tableName or #event.objects ~= 1 or event.objects[1] ~= 0 then
    reply(event.source, "Move one chess piece at a time."); return false
  end
  return move(event.source, square(event.from.x, event.from.y), square(event.to.x, event.to.y)) or false
end))
Setonix.events.block({
  "objects_spawned", "objects_removed", "cell_hide_changed", "cell_rotated", "object_index_changed",
  "shuffle_cell_request", "cell_roll_request", "boards_spawn_request", "board_remove_request", "board_move_request",
  "merge_strategy_changed", "table_bounds_changed", "table_removed", "table_renamed", "background_changed",
})
Setonix.events.block({"note_changed", "note_removed"}, function(event) return event.name == NoteName end)
Setonix.events.on("user_joined", function(event)
  Departed[event.player.id] = nil
  Toolbars[event.player.id] = nil
  if ActionLock.busy then return end
  refresh()
end)
Setonix.events.on("user_left", function(event)
  Departed[event.player.id] = true
  Toolbars[event.player.id] = nil
  Dialogs[event.player.id] = nil
  if ActionLock.busy then return end
  refresh(event.player.id)
end)
local function checkpoint()
  Match.elapsedMs = Timer.elapsed()
  save()
end
Setonix.events.on("world_saving", checkpoint)
Setonix.events.on("world_closing", function()
  closeDialogs()
  checkpoint()
  TableRef:setBounds(Match.previousMin, Match.previousMax)
  Setonix.server.setToolbar({editable = true})
end)
local function validMatch(state)
  if type(state) ~= "table" or state.version ~= 1 or not Chess.valid(state.position)
    or type(state.tableName) ~= "string" or type(state.seats) ~= "table"
    or type(state.hotseat) ~= "boolean" or not table.find({"playing", "finished"}, state.phase)
    or type(state.repetitions) ~= "table" or type(state.history) ~= "table" or type(state.votes) ~= "table" then return false end
  for _, id in pairs(state.seats) do if type(id) ~= "number" or id % 1 ~= 0 or math.abs(id) == math.huge then return false end end
  if not state.hotseat and state.seats.w ~= nil and state.seats.w == state.seats.b then return false end
  if state.phase == "finished" and type(state.result) ~= "string" then return false end
  for key, value in pairs(state.repetitions) do
    if type(key) ~= "string" or type(value) ~= "number" or value < 1 or value % 1 ~= 0 or value == math.huge then return false end
  end
  for _, value in ipairs(state.history) do if type(value) ~= "string" then return false end end
  if state.pending ~= nil and (type(state.pending) ~= "table" or not Chess.find(state.position, state.pending.from, state.pending.to, "q")) then return false end
  if state.offer ~= nil and not table.find({"w", "b"}, state.offer) then return false end
  if (state.previousMin == nil) ~= (state.previousMax == nil) then return false end
  for _, corner in ipairs({state.previousMin, state.previousMax}) do
    if type(corner) ~= "table" or type(corner.x) ~= "number" or type(corner.y) ~= "number"
      or corner.x % 1 ~= 0 or corner.y % 1 ~= 0 or math.abs(corner.x) == math.huge or math.abs(corner.y) == math.huge then return false end
  end
  return true
end
local saved = Setonix.storage.get(StorageKey)
if validMatch(saved) then Match = saved
else
  local minimum, maximum = Setonix.tables.current():bounds()
  local ids = online()
  local position = Chess.new()
  Match = {
    version = 1, position = position, tableName = Setonix.state.tableName(), phase = "playing",
    seats = {w = ids[1], b = ids[2] or (#ids == 1 and ids[1] or nil)}, hotseat = #ids == 1,
    repetitions = {[Chess.key(position)] = 1}, history = {}, votes = {},
    previousMin = minimum and {x = minimum.x, y = minimum.y},
    previousMax = maximum and {x = maximum.x, y = maximum.y},
  }
end
Timer = Summary.timer(Match.elapsedMs)
TableRef = Setonix.tables.get(Match.tableName)
TableRef:setBounds({x = 0, y = 0}, {x = 9, y = 9})
local initialKey = Chess.key(Match.position)
Match.repetitions[initialKey] = Match.repetitions[initialKey] or 1
adjudicate()
-- The template and saved games usually already contain the right pieces.
render(TableRef:cells())
refresh()
