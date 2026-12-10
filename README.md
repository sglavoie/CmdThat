# CmdThat

A keyboard-first app and window switcher for macOS, living in the menu bar.

![CmdThat: ⌥⇥ lists apps in recent order with the selected app's windows below; W and M mark windows to close and minimize, 1 pins a window, and releasing ⌥ applies it all. ⌘\` shows the current app's windows as thumbnails, ⌥1 jumps to the pinned window and back, and T tags windows of three apps that then tile the screen.](docs/images/demo.webp)

- **⌥⇥ (alt+tab):** apps in most-recently-used order; the selected app's windows are listed below
  the apps, ready to drill into, minimize, close, or quit.
- **⌘\` (cmd+backtick):** a thumbnail overview of the current app's windows, where you can
  minimize, close, or quit without touching the mouse. It replaces macOS's own ⌘\` window cycling.
- **Tile marks:** in either panel, tag windows with T and release ⌥ (⌘ in the overview): they share the screen, in
  the order you tagged them.
- **Pins:** in either panel, press 1–9 to pin the selected window to that slot; from then on
  **⌥1 … ⌥9** jumps straight to it from anywhere, without opening a panel.

cmd+tab and cmd+shift+\` are left alone. Outside the ⌥⇥ switcher, alt+\` still types a grave accent (à, è) on US layouts.

## Install

With Homebrew (macOS 15 Sequoia or later):

```sh
brew install --cask sglavoie/tap/cmdthat
```

On first launch CmdThat asks for Accessibility (and, optionally, Screen Recording for the
overview's thumbnails); see [Permissions](#permissions). Upgrade with `brew upgrade --cask cmdthat`.

## Keys

### ⌥⇥ switcher

| Key (⌥ held) | Effect |
|---|---|
| ⇥ / ⇧⇥, ← / → (H / L) | Move between apps (wraps) |
| ↓ (J) in the top row / ↑ (K) in the bottom row | Enter the selected app's window list |
| ↑ / ↓ (K / J) in the list | Move between windows (minimized ones are last and dimmed) |
| ↑ (K) on the top list's first window / ↓ (J) on the bottom list's nearest window | Back to the app row |
| ← / → (H / L) in the list | Next/previous app, list stays open |
| D | Remove the selected app or window from the top row, or restore it from the bottom row |
| \` / ⇧\` | Toggle between the top row and the removed items row when both are present |
| M in the list | Mark the selected window for minimize (again to unmark) |
| W in the list | Mark the selected window for close (again to unmark) |
| Q | Quit the selected app on release (again to undo); works for several apps |
| T | Tag the selected window for tiling (again to untag); on the app row, tags the app's front window |
| ⇧T | Next layout for the tagged windows |
| 1–9 | Pin the selected window to that slot (same digit again to unpin); on the app row, pins the app's front window |
| esc | Cancel everything |
| release ⌥ | Apply marks, then activate the app or raise the selected window (un-minimizing it), unless it is marked; with tiles, lay them out and raise them instead |

Marks follow the window, not its place in the list, and stay when you move to another app.

A quick ⌥⇥ (under 150 ms) switches to the most recent other app in the top row without showing
the panel.

### ⌘\` overview

| Key (⌘ held) | Effect |
|---|---|
| ← → ↑ ↓ (H L K J), \` / ⇧\` | Select a window |
| M | Mark for minimize (again to unmark) |
| W | Mark for close (again to unmark) |
| Q | Quit the app on release (again to undo) |
| T / ⇧T | Tag the selected window for tiling (again to untag) / next layout |
| 1–9 | Pin the selected window to that slot (same digit again to unpin) |
| esc | Cancel everything |
| release ⌘ | Apply marks, then raise the selected window if it isn't marked; with tiles, lay them out and raise them instead |

H, J, K and L move like the arrow keys in both panels, Vim-style.

### Mouse

- Moving the pointer over an app in either ⌥⇥ row, a window or a ⌘\` card selects it. A pointer
  resting where the panel opens leaves the initial selection in place.
- On the backdrop, off every app and window, nothing is selected: releasing the key leaves
  focus where it was, but marks, tiles and pins still apply. Meanwhile M, W, T, Q (⌥⇥ only) and
  the digits do nothing, and an arrow key, ⇥ or \` picks up from the last selection.
- Scroll down to enter the top ⌥⇥ window list, or up to enter the bottom row's list. Scroll back
  toward the app row to return to it. In ⌘\`, scrolling steps through the cards.
- Right-click an app or window in ⌥⇥ to remove it from the top row or restore it from the bottom
  row, just like D. Release ⌥ to apply the changes, or press esc to cancel.

### Tile marks

Tag up to six windows with T, from as many apps as you like: tags stay as you move between apps,
and each shows its number (① ② ③). A miniature of the screen below the list shows where each
window will go, with its app's icon. On release, the tagged windows fill the visible part of the
screen the panel is on (no menu bar or Dock), edge to edge with no gaps, and come to the front: the
selected window (or, on the app row, the app's front window) keeps focus if it is tagged, else
window ①.

| Windows | Layouts (⇧T cycles; the first is the default) |
|---|---|
| 1 | Maximize, Center (two thirds wide) |
| 2 | Columns, Rows, Main + side (two thirds and one third) |
| 3 | Main + stack (half, then the rest stacked), Columns, Rows |
| 4–6 | Grid, Main + stack, Columns |

Tagging a window replaces its M or W mark and the other way round; windows of an app marked to
quit are left out. Minimized windows are restored into their place; full-screen ones are skipped.
Quick recipe: ⌥⇥ to an app, T, ⇥ to another, T, release: the two apps sit side by side.

### Pins

Press a digit (1–9) in either panel to pin the selected window to that slot; a window holds one
slot at most, and pinning another window to a held slot replaces it. Pinned windows show their
slot (📌 ⌥2) in the list and on the overview's cards, and app icons show their lowest slot.

| Key (no panel open) | Effect |
|---|---|
| ⌥1 … ⌥9 | Go to the window pinned to that slot, un-minimizing it and switching Space as needed |
| the same ⌥n again | Go back to the window you jumped from (and again to return: a two-key toggle) |

- Only pinned slots are taken: ⌥ plus an empty slot's digit still types ¡ ™ £ and so on.
- Digits are read by position, so the slots are the same on AZERTY or any other layout.
- A pin whose window closed goes to its app's front window; if the app quit, ⌥n launches it.
- Pins are saved and survive relaunches. After an app or CmdThat restarts, a pin finds its window
  again by its title when nothing else changed; until then it goes to the app.
- The menu bar lists pins and has a **Removed from ⌥⇥** section. Click a pin to jump, or hold ⌥
  for Unpin and Unpin All.

Nothing happens until you release ⌥, so esc undoes a misfire (pins included).

Inside the overview, ⌘ is held while you press M, W or Q, but CmdThat takes those keys, so the app
never sees ⌘M, ⌘W or ⌘Q.

### Removing items

Press D or right-click an app or window in ⌥⇥ to move it out of the top row. The dimmed bottom row
shows running apps with removed items, and its window list opens upward. Press \` to switch rows.
Use D or right-click in the bottom row to restore a window or to restore an app and all its
removed windows. Releasing ⌥ on a removed item still switches to it. Release ⌥ to apply changes,
or press esc to cancel.

Removed apps stay removed across relaunches. Removed windows stay removed until they close or
CmdThat restarts. In the menu bar's **Removed from ⌥⇥** section, click an app or window to restore
it, or choose **Restore All**. The menu also lists removed apps that aren't running.

### Custom icons

When several copies of one app run with different arguments, such as Firefox profiles, give each its
own icon in ⌥⇥ and the overview. A rule applies when any of the app's command-line arguments or
environment variables contains `match`. The first matching rule wins:

```sh
defaults write com.sglavoie.cmdthat iconRules -array \
  '{match = "Profiles/abcd1234."; icon = "~/Pictures/firefox-work.png";}'
```

Each Firefox profile runs with `XRE_PROFILE_PATH` set to its folder, even when started without
`--profile`. The folder names are random; each profile's name is in
`~/Library/Application Support/Firefox/Profile Groups/*.sqlite`:

```sh
sqlite3 -readonly ~/Library/Application\ Support/Firefox/Profile\ Groups/*.sqlite 'select name, path from Profiles'
```

`icon` is any image file macOS can open. CmdThat reads each app's arguments and environment once,
so a rule takes effect for apps already running, but a changed image file needs a CmdThat restart.
Apps that no rule matches keep their own icon.

## Build and install

Requires macOS 15+ and Xcode (Swift 6).

```sh
just test      # unit tests for the core logic
just install   # build, sign, copy to ~/Applications, launch
just run       # build, sign, launch from build/
just dump      # print the window model the switcher sees
```

Debug flags (run them through `open` so they get the app's own permissions):

```sh
open -W --stdout /dev/stdout ~/Applications/CmdThat.app --args --dump              # window model
open -W --stdout /dev/stdout ~/Applications/CmdThat.app --args --login-item status # on | off | status
open -n -W --stdout /dev/stdout ~/Applications/CmdThat.app --args --preview DIR  # shows both panels, prints their frames, saves DIR/*.png (marks and tiles too)
/usr/bin/log show --last 5m --predicate 'subsystem == "com.sglavoie.cmdthat"' --style compact
```

`scripts/build-app.sh` signs with your first **Apple Development** identity. macOS ties the
Accessibility and Screen Recording grants to the signature, so use the same certificate for every
build (override with `SIGN_IDENTITY=<sha1>`); ad-hoc builds lose their permissions on each rebuild.

The README animation is drawn by `Sources/ReadmeDemo`, which runs a scripted session through
CmdThatCore's real state machines and writes every frame as an SVG still; headless Chrome and
`img2webp` (`brew install webp`) turn them into a lossless animated WebP. After changing what the
panels show, run `just readme-media` and commit `docs/images/demo.webp` and `docs/images/demo.sha256`;
`just check` (and CI) fail while it is stale.

## Releasing

```sh
just release patch   # or minor, major, or an exact vX.Y.Z
```

`scripts/release.sh` refuses unless `main` is clean, matches `origin/main`, has commits since the
last tag, and passed CI (`--force` skips the CI check; `--yes` skips the prompt; `--no-watch`
returns once the tag is pushed). It tags and pushes the next version, which starts
`.github/workflows/release.yml`: a universal CmdThat.app, signed with a Developer ID, notarized and
stapled, is published as a GitHub release, and then `Casks/cmdthat.rb` in
[sglavoie/homebrew-tap](https://github.com/sglavoie/homebrew-tap) moves to it. The script follows
the run and confirms the cask's new version.

The workflow needs these repository secrets: `MACOS_DEVELOPER_ID_P12` (base64 of the Developer ID
Application certificate and key) and `MACOS_DEVELOPER_ID_P12_PASSWORD`; `MACOS_NOTARY_KEY` (base64
of an App Store Connect API key's .p8), `MACOS_NOTARY_KEY_ID` and `MACOS_NOTARY_ISSUER_ID`; and
`HOMEBREW_TAP_GITHUB_TOKEN`, a fine-grained token with contents: write on the tap.

To build the same notarized zip locally:
`NOTARY_PROFILE=<profile> scripts/package-release.sh 1.2.3 build/CmdThat.zip` (see the script
header for the one-time `notarytool` setup).

## Permissions

On first launch a window asks for:

- **Accessibility** (required): for the key handling, and for listing, raising, minimizing and closing windows.
- **Screen Recording** (optional): only for overview thumbnails. Without it, app icons are shown.
  After granting it, relaunch (the window offers a button).

If the menu bar icon shows a warning triangle, either Accessibility is missing or **secure input**
is on (a password field or an app like a terminal with "Secure Keyboard Entry" is holding the
keyboard). While secure input is on, macOS hides keys from every event tap, so the hotkeys pause.

## Scope (v1)

- Windows on the **current Space**, on all displays, including minimized windows. Windows on other
  Spaces and fullscreen apps are not listed.
- Windows of hidden apps are listed (they come back when chosen).
- No configurable bindings (yet).

## How it works

| Piece | File | Notes |
|---|---|---|
| Pure logic | `Sources/CmdThatCore` | State machines for both panels, tap routing, MRU, ordering, geometry. Fully unit tested. |
| Event tap | `EventTap.swift` | Session-level `CGEventTap` on its own thread; decisions come from `TapRouter`. Re-enables itself if macOS disables it. |
| Session token | `TapState` | Atomic generation + mode word: stale events from an earlier session are ignored. |
| Window model | `WindowStore.swift` | Cache of every app's AX windows, kept current by `AXObserver` and workspace notifications. Panels never wait on AX. |
| Ordering | `WindowOrdering` | Front-to-back from `CGWindowListCopyWindowInfo`; windows not on screen are on another Space unless minimized or the app is hidden. |
| Thumbnails | `ThumbnailService.swift` | ScreenCaptureKit, last image cached so minimized windows still show one. |
| Focusing | `WindowActions.swift` | Private SkyLight calls (as AltTab and Hammerspoon do), looked up at runtime with a public-API fallback, because background apps can no longer reliably activate others. |
| UI | `Views.swift`, `SessionController.swift` | Non-activating `NSPanel`s hosting SwiftUI that fill the screen of the frontmost window (menu bar and Dock covered, like LaunchGrid's Full Screen mode). |

## Manual test checklist

These need a real session with permissions granted; unit tests cannot cover them.

Items 7 and 10 can also run unattended: quit CmdThat, then
`open -n -W --stdout out.txt build/CmdThat.app --args --selftest-switcher report.txt` drives it with
real key events against a throwaway two-window copy of the app (tile, then W/M, then Q) and prints
what happened, including the tiled frames against the expected ones. Releasing ⌥ acts on that
copy only, so a stray session cannot touch your own windows.

1. ⌥⇥ quick tap flips between the last two apps without a panel flash.
2. Hold ⌥, press ⇥ a few times: panel appears, selection moves, release activates the app.
3. ↓ on an app with several windows: list opens; pick the second one; release raises it.
4. Minimize a window (⌘\` then M), confirm it shows dimmed at the end of the ⌥⇥ list, and that choosing it restores it.
5. ⌘\` in an app with 3+ windows: thumbnails appear; W on one, M on another, release: one closes, one minimizes, the selected one comes front.
6. ⌘\` then Q then esc: nothing quits. ⌘\` then Q, release: the app quits.
7. ⌥⇥ into an app's list: W on one window, M on another, → to another app, release: both marks apply and the other app comes front. Q on an app tile, release: it quits.
8. Option-typing still works elsewhere (⌥e then e gives é, ⌥\` then a gives à); typing never leaks while a panel is open.
9. Two displays: panels appear on the display of the frontmost window.
10. ⌥⇥ to an app, T, ⇥ to another app, T, release: the two sit side by side, the last selected one focused. Again with ⇧T: stacked instead.
11. ⌘\` in an app with 3+ windows: T on three, ⇧T to cycle the preview, release: they tile as previewed. A minimized window tagged with T comes back in its slot.
12. ⌥⇥ with the pointer resting on an app tile: nothing changes until the mouse moves. Hover another app, then one of its windows, release: that window comes front. Scroll over the list: the selection steps through it.
13. ⌥⇥, hover a window, then move the pointer to the empty backdrop: no highlight. W does nothing; ← moves on from the last window. Hover the backdrop again with a mark pending, release: the mark applies and focus stays put.
14. ⌘\` with 3+ windows: hover a card, release: it comes front. Hover the backdrop, release: nothing is raised. Click anywhere: nothing happens.
