-- Spotify Loop: Ctrl+L to loop the current track.
-- Lets the song play to its literal end, detects autoplay transition,
-- and immediately replays the looped track.
-- Only active when Spotify is the frontmost app.

local state = {
    active = false,
    watcher = nil,
    trackURI = nil,
    trackDuration = nil,
    expectedEndEpoch = nil,
}

local function spotify(cmd)
    local ok, val = hs.osascript.applescript('tell application "Spotify" to ' .. cmd)
    return ok and val or nil
end

local function syncExpectedEnd()
    local pos = spotify("player position")
    if pos and state.trackDuration then
        state.expectedEndEpoch = hs.timer.secondsSinceEpoch() + (state.trackDuration - pos)
    end
end

local function notify(msg)
    hs.alert.show("Spotify Loop: " .. msg, 2)
end

local function disable()
    state.active = false
    if state.watcher then state.watcher:stop(); state.watcher = nil end
    state.trackURI = nil
    state.trackDuration = nil
    state.expectedEndEpoch = nil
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
    syncExpectedEnd()

    state.watcher = hs.distributednotifications.new(function()
        if not state.active then return end
        hs.timer.doAfter(0.2, function()
            if not state.active then return end
            local cur = spotify("id of current track")
            if cur ~= state.trackURI then
                -- Track changed — was it autoplay (song ended) or user skip?
                local now = hs.timer.secondsSinceEpoch()
                if state.expectedEndEpoch and math.abs(now - state.expectedEndEpoch) < 3 then
                    -- Song ended naturally — replay the looped track
                    spotify('play track "' .. state.trackURI .. '"')
                    hs.timer.doAfter(0.5, function()
                        if state.active then syncExpectedEnd() end
                    end)
                else
                    -- User pressed next — disable loop, let next song play
                    disable()
                end
            else
                -- Same track (pause/resume) — re-sync expected end time
                syncExpectedEnd()
            end
        end)
    end, "com.spotify.client.PlaybackStateChanged")
    state.watcher:start()

    local name = spotify("name of current track") or "Unknown"
    notify("Looping: " .. name)
end

local function toggle()
    if state.active then disable() else enable() end
end

-- Ctrl+L, only when Spotify is the frontmost app. Passes through otherwise.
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
