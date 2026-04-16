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
    lastKnownPos = nil,
    lastSeenAt = nil,
}

local LOG_PATH = os.getenv("HOME") .. "/.hammerspoon/hammerspoon-instrumentation.log"
local SLOW_THRESHOLD = 0.10

local function logLine(kind, name, detail)
    local f = io.open(LOG_PATH, "a")
    if not f then return end
    f:write(string.format(
        "%s [%s] spotify_loop.%s %s\n",
        os.date("%Y-%m-%d %H:%M:%S"),
        kind,
        name,
        detail or ""
    ))
    f:close()
end

local function instrument(name, fn)
    return function(...)
        local started = hs.timer.secondsSinceEpoch()
        local ok, result = xpcall(fn, debug.traceback, ...)
        local elapsed = hs.timer.secondsSinceEpoch() - started
        if elapsed >= SLOW_THRESHOLD then
            logLine("slow", name, string.format("%.3fs", elapsed))
        end
        if not ok then
            logLine("error", name, tostring(result))
            error(result, 0)
        end
        return result
    end
end

local function spotify(cmd)
    local started = hs.timer.secondsSinceEpoch()
    local ok, val = hs.osascript.applescript('tell application "Spotify" to ' .. cmd)
    local elapsed = hs.timer.secondsSinceEpoch() - started
    if elapsed >= SLOW_THRESHOLD then
        logLine("slow", "applescript", string.format("%.3fs cmd=%s", elapsed, cmd))
    end
    return ok and val or nil
end

local function notify(msg)
    hs.alert.show("Spotify Loop: " .. msg, 2)
end

local function restartCurrentTrack()
    state.restartCooldownUntil = hs.timer.secondsSinceEpoch() + 1.5
    spotify("set player position to 0")
    spotify("play")
end

local function recoverFromAutoplayAdvance()
    state.restartCooldownUntil = hs.timer.secondsSinceEpoch() + 1.5
    spotify("previous track")
    hs.timer.doAfter(0.15, function()
        if not state.active then return end
        local cur = spotify("id of current track")
        if cur ~= state.trackURI then
            disable()
            return
        end

        spotify("set player position to 0")
        spotify("play")
    end)
end

local function disable()
    state.active = false
    if state.watcher then state.watcher:stop(); state.watcher = nil end
    if state.poller then state.poller:stop(); state.poller = nil end
    state.trackURI = nil
    state.trackDuration = nil
    state.restartCooldownUntil = nil
    state.lastKnownPos = nil
    state.lastSeenAt = nil
    notify("Loop off")
end

local function shouldRecoverLoopFromTrackChange()
    if not state.trackDuration or not state.lastKnownPos then
        return false
    end

    local now = hs.timer.secondsSinceEpoch()
    local age = state.lastSeenAt and (now - state.lastSeenAt) or math.huge
    local estimatedPos = state.lastKnownPos + math.max(age, 0)
    local endThreshold = math.max(1.0, math.min(2.0, state.trackDuration * 0.02))

    return estimatedPos >= (state.trackDuration - endThreshold)
end

local function handleTrackMismatch()
    if shouldRecoverLoopFromTrackChange() then
        recoverFromAutoplayAdvance()
        return
    end

    disable()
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
    state.lastKnownPos = spotify("player position") or 0
    state.lastSeenAt = hs.timer.secondsSinceEpoch()

    state.watcher = hs.distributednotifications.new(instrument("playback_notification", function()
        if not state.active then return end
        hs.timer.doAfter(0.2, instrument("playback_notification_delayed", function()
            if not state.active then return end
            local cur = spotify("id of current track")
            if cur ~= state.trackURI then
                handleTrackMismatch()
            end
        end))
    end), "com.spotify.client.PlaybackStateChanged")
    state.watcher:start()

    state.poller = hs.timer.doEvery(0.25, instrument("poller", function()
        if not state.active then return end

        local now = hs.timer.secondsSinceEpoch()
        if state.restartCooldownUntil and now < state.restartCooldownUntil then
            return
        end

        local cur = spotify("id of current track")
        if cur ~= state.trackURI then
            handleTrackMismatch()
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

        state.lastKnownPos = pos
        state.lastSeenAt = now

        local remaining = state.trackDuration - pos
        if remaining <= 0.8 then
            restartCurrentTrack()
        end
    end))

    local name = spotify("name of current track") or "Unknown"
    notify("Looping: " .. name)
end

local function toggle()
    if state.active then disable() else enable() end
end

-- Ctrl+L only when Spotify is focused. Loop continues in background after switching apps.
hs.eventtap.new({hs.eventtap.event.types.keyDown}, instrument("eventtap", function(event)
    if event:getKeyCode() == 37 and event:getFlags().ctrl then
        local front = hs.application.frontmostApplication()
        if front and front:bundleID() == "com.spotify.client" then
            toggle()
            return true
        end
    end
    return false
end)):start()
