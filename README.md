# spotify-loop

Spotify disables the repeat button during autoplay/radio mode. This Hammerspoon script adds a **Ctrl+L** hotkey that loops the currently playing track. It lets the song play to its literal end and immediately restarts the same track without relying on Spotify's autoplay transition.

## Setup

1. Add to `~/.hammerspoon/init.lua`:

```lua
dofile("/path/to/spotify-loop/loop.lua")
```

2. Reload Hammerspoon (Cmd+Shift+R or click the menubar icon > Reload Config).

## Hotkeys

- **Ctrl+L** (when Spotify is focused) — Toggle loop on the current track. An on-screen alert confirms the state.

## Behavior

- Pressing **next track** while looping disables the loop and lets the next song play.
- Pausing and resuming while looping works as expected.
- The hotkey passes through to other apps when Spotify is not focused.
