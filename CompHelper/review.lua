local review = {}

function review.valid(phrases, index, start, finish, minimum, maximum)
    if start ~= start or finish ~= finish or start < minimum or finish > maximum or finish <= start then
        return false, "The phrase must have positive duration within the analysis range."
    end
    for i, phrase in ipairs(phrases) do
        if i ~= index and start < phrase.finish and finish > phrase.start then
            return false, "Phrase boundaries must not overlap."
        end
    end
    return true
end

function review.set(phrases, index, start, finish, minimum, maximum)
    local valid, err = review.valid(phrases, index, start, finish, minimum, maximum)
    if not valid then return false, err end
    phrases[index].start, phrases[index].finish = start, finish
    table.sort(phrases, function(a, b) return a.start < b.start end)
    return true
end

function review.add(phrases, start, finish, minimum, maximum)
    local valid, err = review.valid(phrases, nil, start, finish, minimum, maximum)
    if not valid then return false, err end
    phrases[#phrases + 1] = { start = start, finish = finish }
    table.sort(phrases, function(a, b) return a.start < b.start end)
    return true
end

function review.split(phrases, index, point)
    local phrase = phrases[index]
    if point <= phrase.start or point >= phrase.finish then
        return false, "The split must be inside the phrase."
    end
    table.insert(phrases, index + 1, { start = point, finish = phrase.finish })
    phrase.finish = point
    phrase.manual, phrase.locked = nil, nil
    return true
end

function review.merge_next(phrases, index)
    local phrase, next_phrase = phrases[index], phrases[index + 1]
    if not next_phrase then return false, "There is no following phrase." end
    phrase.finish = next_phrase.finish
    phrase.manual, phrase.locked = nil, nil
    table.remove(phrases, index + 1)
    return true
end

return review
