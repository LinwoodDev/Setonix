--!nolint UnknownGlobal

local function deal(deck)
  local cards = {}
  for i = 1, 9 do cards[i] = table.remove(deck) end
  return {cards = cards, stock = deck, selected = Setonix.collections.copy({})}
end

local function valid(s)
  local seen = {}
  if type(s) ~= "table" or type(s.cards) ~= "table" or #s.cards ~= 9
    or type(s.selected) ~= "table" or #s.selected > 2
    or not Cards.isPile(s.stock, 43, seen) then return false end
  for i = 1, 9 do
    local card = s.cards[i]
    if card == false then
      if #s.stock > 0 then return false end
    else
      if not Cards.isCard(card) or seen[card] then return false end
      seen[card] = true
    end
  end
  local ranks = {}
  for _, i in ipairs(s.selected) do
    if type(i) ~= "number" or not s.cards[i] then return false end
    local rank = Cards.rank(s.cards[i])
    if rank < 11 or ranks[rank] then return false end
    ranks[rank] = true
  end
  return true
end

-- Refill from top left to bottom right, regardless of which card was tapped first.
local function refill(s, indices)
  table.sort(indices)
  for _, i in ipairs(indices) do s.cards[i] = table.remove(s.stock) or false end
  s.selected = Setonix.collections.copy({})
end

local function clearSelection(s)
  if #s.selected == 0 then return false end
  s.selected = Setonix.collections.copy({})
  return true
end

local function selectFace(s, index)
  for j, i in ipairs(s.selected) do
    if i == index then
      table.remove(s.selected, j)
      return false
    elseif Cards.rank(s.cards[i]) == Cards.rank(s.cards[index]) then
      s.selected[j] = index
      return false
    end
  end
  table.insert(s.selected, index)
  if #s.selected < 3 then return false end
  refill(s, s.selected)
  return true
end

local function view(s, b)
  local remaining, faces, pair = #s.stock, {}, false
  for i, card in ipairs(s.cards) do
    if card then
      remaining += 1
      local x, y = (i - 1) % 3, math.floor((i - 1) / 3)
      b.card(x, y, card)
      local rank = Cards.rank(card)
      if rank > 10 then
        faces[rank] = true
        b.tap(x, y, function() return selectFace(s, i) end)
        if table.find(s.selected, i) then b.mark(x, y, "selection") end
      else
        for j = 1, i - 1 do
          if s.cards[j] and Cards.rank(s.cards[j]) + rank == 11 then
            local tx, ty = (j - 1) % 3, math.floor((j - 1) / 3)
            local function remove() refill(s, {i, j}) end
            b.move(x, y, tx, ty, remove)
            b.move(tx, ty, x, y, remove)
            pair = true
          end
        end
      end
    end
  end
  b.status("**" .. (52 - remaining) .. "** of 52 removed · **" .. #s.stock .. "** in stock")
  if remaining == 0 then
    b.finish("You cleared the entire deck!", true)
  elseif not pair and not (faces[11] and faces[12] and faces[13]) then
    b.finish("No pairs or face trios left.", false)
  elseif #s.selected > 0 then
    local labels = {}
    for _, i in ipairs(s.selected) do table.insert(labels, Cards.label(s.cards[i])) end
    b.status("Selected " .. table.concat(labels, " · ") .. ". Tap a selected card to release it.")
  end
end

Cards.play({
  title = "Elevens", width = 3, height = 3, undo = true,
  rules = "Clear all 52 cards. Tap two cards that add up to **11** or drag one onto the other. "
    .. "Aces count as 1. For a face trio, tap one jack, one queen and one king in any order. "
    .. "The stock fills the gaps from top left to bottom right.",
  deal = deal, valid = valid, view = view, clearSelection = clearSelection,
})
