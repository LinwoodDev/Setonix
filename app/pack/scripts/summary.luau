--!nolint UnknownGlobal

-- One private dialog per participant. A dismissed result stays dismissed
-- when the table refreshes, and a delayed response cannot start a later deal.
local Summary = {winTitle = "🏆 You win!"}
local shown, serial = {}, 0

function Summary.timer(elapsedMs)
  if type(elapsedMs) ~= "number" or elapsedMs < 0 or elapsedMs > 1e12 then elapsedMs = 0 end
  return Setonix.timer(elapsedMs)
end

function Summary.show(id, title, moves, elapsedMs, replay, extra)
  if shown[id] ~= nil then return end
  serial += 1
  local key = "summary_" .. serial
  local seconds = math.floor(elapsedMs / 1000)
  local metrics = extra or {}
  metrics.Moves = tostring(moves)
  metrics.Time = string.format("%02d:%02d", math.floor(seconds / 60), seconds % 60)
  local choices = {{id = "view", label = "View board"}}
  if replay then table.insert(choices, {id = replay.id, label = replay.label}) end
  shown[id] = {key = key, replay = replay and replay.id}
  Setonix.send(Setonix.server.events.dialogOpened({
    id = key, title = title, metrics = metrics, actions = choices,
  }), id)
end

local function dismiss(id)
  local dialog = shown[id]
  if not dialog then return end
  shown[id] = false
  Setonix.send(Setonix.server.events.dialogsClosed({dialog.key}), id)
end

function Summary.clear()
  if not next(shown) then return end
  for id in pairs(shown) do dismiss(id) end
  shown = {}
end

function Summary.listen(lock, replay)
  local answer = Setonix.events.guard(function(event)
    local dialog = shown[event.source]
    dismiss(event.source)
    if dialog.replay and event.value and event.value.buttonPressed == dialog.replay then
      replay(event.source)
    end
  end, lock)
  Setonix.events.on("dialog_close_request", function(event)
    local dialog = shown[event.source]
    if dialog and dialog.key == event.id then answer(event) end
  end)
  local function forget(event) shown[event.player.id] = nil end
  Setonix.events.on("user_joined", forget)
  Setonix.events.on("user_left", forget)
  Setonix.events.on("world_closing", Summary.clear)
end
