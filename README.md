<p align="center">
  <img src="assets/archi-logo.png" width="112" alt="archi">
</p>

<h1 align="center">archi</h1>

<p align="center">
  <a href="dist/archi.dmg?raw=1"><b>Download for macOS</b></a>
  &nbsp;·&nbsp;
  <a href="dist/archi.exe?raw=1"><b>Download for Windows</b></a>
</p>

<p align="center"><sub>
  macOS: open the .dmg and drag <code>archi.app</code> to Applications.
  Windows: run <code>archi.exe</code> (68&nbsp;MB, self-contained &mdash; nothing to install first).
</sub></p>

<p align="center"><sub>
  <b>First launch is blocked</b>, because these builds are signed ad hoc rather than by a
  registered developer. On macOS, launch it once, dismiss the warning, then go to
  System&nbsp;Settings &rarr; Privacy&nbsp;&amp;&nbsp;Security and press <i>Open Anyway</i> &mdash;
  or run <code>xattr -dr com.apple.quarantine /Applications/archi.app</code> first and it
  opens normally. On Windows, choose <i>More info</i> &rarr; <i>Run anyway</i>.
  Only Developer ID signing and notarization remove the prompt, and that needs a paid
  Apple account.
</sub></p>

---

A tiny queue for the things you were about to lose. One shortcut opens it on the
right edge of whichever screen your mouse is on; newest task sits on top; ✕
finishes one; the shortcut again tucks it away.

- **⌥Space** — show / hide
- **⌥⇧Space** — finish the newest task, from anywhere, without opening the queue
- **↵** — add the task you typed (it lands on top)
- **Esc** — hide
- **✕** — finish a task and remove it
- Menu bar icon — Show / Hide, Quit

The panel never hides by itself. Switching apps, switching screens and clicking
elsewhere all leave it where it is; only the shortcut, Esc or the menu bar item
put it away.

Nothing sits on your screen between reminders. Every 5 minutes, if the queue
still has something in it and the panel is tucked away, archi's mark appears on the
right edge with the newest task beside it, and then waits for you before
fading.

The countdown to fade runs only while you are actually at the machine, so a
reminder is never spent on an empty chair. Step away and it holds; come back,
or wake the screen, and it says the task again before starting the five second
wait. archi reads one number for this — seconds since the last input
anywhere on the machine — which needs no permission and says nothing about
what you typed, only whether someone is there. Click it to bring the queue back. Turn it off
with **Remind me while tasks are open** in the menu bar menu; the setting is
remembered. It does not time out and
cannot disappear on you: opening the queue, or finishing the last task, is what
takes it away. Click it to bring the queue back. 

⌥Space is taken over system-wide while archi runs, so it no longer types a
non-breaking space in other apps. `Sources/main.swift` has a one-line change to
⌃⌥Space if you would rather keep that.

Each row shows how long it has been open (`now`, `12m`, `3h`, `2d`). That number
is the point: it tells you what you dropped into an hour ago and never climbed
back out of.

## Build

Needs only the Command Line Tools — no Xcode.

```sh
./build.sh          # → build/Archi.app  (~180 KB)
open build/Archi.app
```

To keep it around: move `Archi.app` to `/Applications`, then
System Settings → General → Login Items → add it. It has no Dock icon.

## Windows

`windows/` is the same app in C# (.NET 8, WinForms): same queue, same Alt+Space
and Alt+Shift+Space, the same reminder, and the same
refusals — no network code, no installer or service, no registry writes, no
elevation (`asInvoker` in `app.manifest`), and no keyboard hook. The hotkey uses
`RegisterHotKey` and presence uses `GetLastInputInfo`, which are the Windows
equivalents of the two permission-free calls the macOS build relies on. The
queue lives in `%APPDATA%\archi\queue.json`.

`dist/archi.exe` is self-contained: it carries the .NET runtime, so there is no
prerequisite to install. That is what makes it 68 MB. It is built with
`windows/build.sh`, which works from macOS or Linux too, since the .NET SDK
cross-builds for Windows:

```sh
./windows/build.sh
```

CI checks that it still compiles on every push that touches `windows/`, and
pushing a `v*` tag attaches the exe to a release.

## Why it is built this way

The threat model for a little always-running utility is simple: it should own
nothing worth stealing and hold no privilege worth hijacking. So the security
work here is mostly subtraction.

**Sandboxed with zero exceptions.** `Archi.entitlements` contains exactly one
key, `com.apple.security.app-sandbox`. There is no network-client or
network-server entitlement, no file access beyond its own container, no Apple
Events, no camera, mic, Photos, Contacts or Calendar, no USB, no printing, no
JIT or unsigned-memory allowance. Even if the process were fully compromised
there is nothing for it to reach.

**No network code at all.** Verify it yourself:

```sh
otool -L build/Archi.app/Contents/MacOS/Archi | grep -i -E "network|cfnetwork|security"
```

Nothing comes back. `Network`, `CFNetwork` and `URLSession` are never linked, so
there is no code path that could phone out, no update checker, no telemetry, and
no server listening. Your queue never leaves the machine.

**The hotkey needs no permission.** This is the one place a utility like this
usually goes wrong. An `NSEvent` global monitor or a `CGEventTap` would require
the Accessibility permission — which grants the ability to observe *every*
keystroke in *every* app. Archi instead uses Carbon's `RegisterEventHotKey`
(see `Sources/Hotkey.swift`), which needs no permission and is physically
incapable of reporting anything except "that one combination was pressed."
macOS will never prompt you for access, because none is being asked for.

**Nothing in the queue is ever interpreted.** Task text is stored as a string
and drawn as a string. There is no HTML or Markdown renderer, no template
engine, no `NSTask`/`Process`, no shell, and no "run this task" feature — so
pasting something hostile into the input just puts odd characters on screen.
Reading the saved file is the only point where untrusted bytes enter the app,
and the JSON decoder is strict: a malformed or tampered file yields an empty
queue rather than anything clever.

**Nothing outside can talk to it.** No custom URL scheme, no `NSServices`, no
XPC service, no helper tool, no privileged launch daemon. Other apps and web
pages have no way to send it a message, which removes the whole class of
"malicious link drives your utility" attacks.

**Storage is boring and local.** One file,
`~/Library/Containers/local.archi/Data/Library/Application Support/Archi/queue.json`,
written atomically with `0600` permissions inside the sandbox container. No
iCloud, no shared group container, no database engine.

**The panel stays out of screen shares.** `sharingType = .none`, so your queue
does not appear in screen recordings, Zoom shares or screenshots.

The build is ad-hoc signed with the hardened runtime. Since there is no
Developer ID signature, macOS Gatekeeper may ask you to confirm the first launch
of a copy you move elsewhere; the app you build locally runs directly.

## Files

| | |
|---|---|
| `Sources/main.swift` | app entry, menu bar item, the shortcut definition |
| `Sources/Panel.swift` | the floating panel and its right-edge placement |
| `Sources/QueueView.swift` | the UI |
| `Sources/Nudge.swift` | the reminder and its animation |
| `Sources/Store.swift` | the queue and its one JSON file |
| `Sources/Theme.swift` | palette, fonts, the age label |
| `Sources/Hotkey.swift` | the permission-free global shortcut |
| `Resources/Archi.entitlements` | the sandbox, with no exceptions |

Pure AppKit, no dependencies, no package manager, ~850 lines.

## License

MIT. See [LICENSE](LICENSE).
