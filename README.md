# VoiceOver Signal Filter

macOS companion to [NVDA-Signal-Filter](https://github.com/heath-toby/NVDA-Signal-Filter)
and [orca-signal-filter](https://github.com/heath-toby/orca-signal-filter): announces
Signal Desktop's typing, message-sent, and message-received events via VoiceOver.

VoiceOver has no add-on system, so this ships as a small background app. A tiny
watcher auto-launches at login, spawns a helper when Signal Desktop launches, and
the helper attaches to Signal's accessibility tree, watches for events, and speaks
announcements through VoiceOver. The helper exits cleanly when Signal quits.

## Status

Early development. Phase 1 of the plan
(`~/.claude/plans/i-have-an-add-on-functional-valley.md`): confirming that
Chromium on macOS exposes Signal's CSS class markers via `AXDOMClassList` so the
same anchors the Linux/Windows ports use are readable from Swift.

## Build

```
swift build
.build/debug/SignalFilterHelper --dump $(pgrep -f Signal.app | head -1)
```

The `--dump` mode prints Signal's accessibility tree with role, class list, and
DOM identifier for each node — used to verify our DOM anchors before wiring up
real event detection.

## Requirements

- macOS 14 (Sonoma) or later.
- A `Developer ID Application` certificate (for `release.sh`).
- Accessibility permission (for AX observation of Signal).
- Automation permission to control VoiceOver (granted on first announcement).
