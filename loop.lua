-- Spotify Loop: Ctrl+L to loop the current track.
-- Lets the song play to its literal end and immediately restart.
-- Works from any app while Spotify is running.

local state = {
    active = false,
    watcher = nil,
    poller = nil,
    trackURI = nil,
    trackDuration = nil,
    restartCooldownUntil = nil,
    prevApp = nil, -- last focused app before Spotify
}

-- Track the previously focused app so we can switch back after Ctrl+L
local appWatcher = hs.application.watcher.new(function(appName, eventType, app)
    if eventType == hs.application.watcher.activated then
        if app and app:bundleID() == "com.spotify.client" then
            -- Spotify just got focus — prevApp is already set from the last non-Spotify activation
        elseif app then
            state.prevApp = app
        end
    end
end)
appWatcher:start()

local function spotify(cmd)
    local ok, val = hs.osascript.applescript('tell application "Spotify" to ' .. cmd)
    return ok and val or nil
end

local function notify(msg)
    hs.alert.show("Spotify Loop: " .. msg, 2)
end

local function restartCurrentTrack()
    local frontApp = hs.application.frontmostApplication()
    state.restartCooldownUntil = hs.timer.secondsSinceEpoch() + 1.5
    spotify('play track "' .. state.trackURI .. '"')
    if frontApp and frontApp:bundleID() ~= "com.spotify.client" then
        hs.timer.doAfter(0.1, function() frontApp:activate() end)
    end
end

local function disable()
    state.active = false
    if state.watcher then state.watcher:stop(); state.watcher = nil end
    if state.poller then state.poller:stop(); state.poller = nil end
    state.trackURI = nil
    state.trackDuration = nil
    state.restartCooldownUntil = nil
    notify("Loop off")
end

local function enable()
    local uri = spotify("id of current track")
    if not uri then
        notify("No track playing")
        return
    end

    local durMs = spotify("duration of current track")
    if not durMs then
        notify("Could not read track duration")
        return
    end

    state.active = true
    state.trackURI = uri
    state.trackDuration = durMs / 1000
    state.restartCooldownUntil = nil

    state.watcher = hs.distributednotifications.new(function()
        if not state.active then return end
        hs.timer.doAfter(0.2, function()
            if not state.active then return end
            local cur = spotify("id of current track")
            if cur ~= state.trackURI then
                -- User changed tracks — disable loop, let the new song play.
                disable()
            end
        end)
    end, "com.spotify.client.PlaybackStateChanged")
    state.watcher:start()

    state.poller = hs.timer.doEvery(0.25, function()
        if not state.active then return end

        local now = hs.timer.secondsSinceEpoch()
        if state.restartCooldownUntil and now < state.restartCooldownUntil then
            return
        end

        local cur = spotify("id of current track")
        if cur ~= state.trackURI then
            disable()
            return
        end

        local playerState = spotify("player state")
        if playerState ~= "playing" then
            return
        end

        local pos = spotify("player position")
        if not pos or not state.trackDuration then
            return
        end

        local remaining = state.trackDuration - pos
        if remaining <= 0.35 then
            restartCurrentTrack()
        end
    end)

    local name = spotify("name of current track") or "Unknown"
    notify("Looping: " .. name)
end

local function toggle()
    if state.active then disable() else enable() end
    -- Switch back to the app the user was on before they came to Spotify
    if state.prevApp and state.prevApp:isRunning() then
        hs.timer.doAfter(0.3, function()
            if state.prevApp and state.prevApp:isRunning() then
                state.prevApp:activate()
            end
        end)
    end
end

-- Ctrl+L only when Spotify is focused. Loop continues in background after switching apps.
hs.eventtap.new({hs.eventtap.event.types.keyDown}, function(event)
    if event:getKeyCode() == 37 and event:getFlags().ctrl then
        local front = hs.application.frontmostApplication()
        if front and front:bundleID() == "com.spotify.client" then
            toggle()
            return true
        end
    end
    return false
end):start()
