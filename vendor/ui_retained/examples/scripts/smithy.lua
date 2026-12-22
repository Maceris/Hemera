-- What's said at the smithy. Each line waits for as long as it has to: for an answer, or for days.

local function say(text)
    ui.set_text("smithy//said", text)
end

-- Offers answers, and gives the id of the one that's picked
local function ask(text, answers)
    say(text)
    for _, answer in ipairs(answers) do
        talk.offer{id = answer[1], text = answer[2]}
    end
    return await("answered")
end

function visit()
    ::greeting::
    local picked = ask("What'll it be?", {
        {"sword", "A sword, please"},
        {"price", "What does a sword cost?"},
        {"leave", "Nothing today"},
    })
    if picked == "price" then
        ask("Thirty gold, and three days' work.", {{"back", "I see"}})
        goto greeting
    end
    if picked == "leave" then
        say("Mind the step.")
        return
    end

    local ok = pcall(smithy.pay, {gold = 30})
    if not ok then
        ask("You haven't the gold for it.", {{"back", "Ah"}})
        goto greeting
    end
    local ready = data.today + 3
    say("Come back in three days.")
    -- The program posts "dawn" as each day begins, however long that takes
    while data.today < ready do
        await("dawn")
        say("Still at it: " .. ready - data.today .. " to go.")
    end
    say("Here it is. Mind the edge!")
    smithy.give{id = "sword"}
end
