--!nolint UnknownGlobal

local function value(card)
  local rank = Cards.rank(card)
  return rank == 1 and 14 or rank
end

Cards.play({
  title = "Higher or Lower", width = 3, height = 1, competitive = true,
  rules = "Will the card on the right be higher or lower than the middle card? Aces are high. "
    .. "Each correct call earns one point. Equal ranks give no points and preserve your streak. "
    .. "Take turns until the deck runs out. The highest score wins.",
  deal = function(deck)
    local current = table.remove(deck)
    return {stock = deck, current = current, correct = 0, streak = 0, best = 0}
  end,
  valid = function(s)
    local seen = {}
    if not Cards.isPile(s.stock, 51, seen) or not Cards.isCard(s.current) or seen[s.current] then return false end
    if #s.stock < 51 and (not Cards.isCard(s.last) or seen[s.last] or s.last == s.current
      or type(s.higher) ~= "boolean") then return false end
    if #s.stock == 51 and s.last ~= nil then return false end
    return type(s.correct) == "number" and type(s.streak) == "number" and type(s.best) == "number"
      and 0 <= s.streak and s.streak <= s.best and s.best <= s.correct and s.correct <= 51 - #s.stock
  end,
  view = function(s, b)
    b.card(0, 0, s.last)
    b.card(1, 0, s.current)
    b.mark(1, 0, "selection")
    if s.last then
      local delta = value(s.current) - value(s.last)
      local result = delta == 0 and "Equal" or (delta > 0) == s.higher and "Correct" or "Miss"
      b.status("**" .. result .. "** · " .. Cards.label(s.last) .. " → " .. Cards.label(s.current))
    end
    b.status(s.correct .. " correct · " .. #s.stock .. " left · Best streak " .. s.best)
    if #s.stock == 0 then
      b.finish("Deck complete!")
      return
    end
    b.card(2, 0, true)
    local function guess(higher)
      s.last, s.current, s.higher = s.current, table.remove(s.stock), higher
      local delta = value(s.current) - value(s.last)
      if delta ~= 0 then
        if (delta > 0) == higher then
          s.correct += 1
          s.streak += 1
          s.best = math.max(s.best, s.streak)
          b.award()
        else
          s.streak = 0
        end
      end
      b.advance()
    end
    b.action("higher", "Higher", function() guess(true) end)
    b.action("lower", "Lower", function() guess(false) end)
  end,
})
