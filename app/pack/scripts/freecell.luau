--!nolint UnknownGlobal

local function deal(deck)
  local s = {
    columns = Patience.piles(8), cells = Patience.piles(4), foundations = Patience.piles(4),
  }
  for i, card in ipairs(deck) do table.insert(s.columns[(i - 1) % 8 + 1], card) end
  return s
end

local function valid(s)
  if type(s.cells) ~= "table" or #s.cells ~= 4 or s.hidden ~= nil then return false end
  local seen, count = {}, 0
  for i = 1, 4 do
    if not Cards.isPile(s.cells[i], 1, seen) then return false end
    count += #s.cells[i]
  end
  return Patience.valid(s, seen, count)
end

local function view(s, b, variant)
  local cells = {}
  for i, cell in ipairs(s.cells) do cells[i] = cell[1] and Cards.label(cell[1]) or "–" end
  b.status("**Free cells** · " .. table.concat(cells, " · "))
  Patience.tableau(s, b, variant == "suit")
end

Cards.play({
  title = "FreeCell", width = 8, height = 53, undo = true,
  stacks = {
    type = "StackedCellMergeStrategy", visiblePercentage = 46,
    firstRow = 1, lastRow = 52,
  },
  variants = {{id = "alternate", label = "Alternating colors"}, {id = "suit", label = "Same suit"}},
  rules = function(variant)
    return "Build the four foundations at top right from ace to king by suit. Cards there stay put. "
      .. "The four cells at top left can each hold one card. Drag or tap a card and then its destination. "
      .. "Build columns downward " .. (variant == "suit" and "in the same suit" or "in alternating colors")
      .. ". Any card can start an empty column.\n\nChoose the first card of a run to move it together. "
      .. "You can move one card plus one per free cell. Each spare column doubles that total."
  end,
  deal = deal, valid = valid, view = view,
})
