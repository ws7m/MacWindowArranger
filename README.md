# WindowArranger

One macOS app, built once, that takes a layout name as its argument. It looks the layout up in
`~/Documents/WindowArranger.json`, launches any listed application that isn't running, and sets
each window's position and size.

```
WindowArranger cw            # or: WindowArranger arrange cw
WindowArranger wsjt
WindowArranger cw update     # read where the cw windows are now and save that into the JSON
WindowArranger wsjt update
WindowArranger wsjt list     # show every window of the wsjt apps with its title, position and size
WindowArranger close         # quit the apps in the "close" section, in order
```

Messages also go to `~/Library/Logs/WindowArranger.log`.

The apps' windows can be on another desktop (Space): WindowArranger first brings those apps
forward, which switches to their desktop, because macOS only reports windows on the current one.

## Build (once)

```
./build.sh
```

Installs `~/Applications/WindowArranger.app`. Nothing in the layouts needs a rebuild.

The app is signed with a self-signed certificate, "WindowArranger Code Signing", in the login
keychain. macOS ties the Accessibility permission to that certificate, so the permission survives
rebuilds. (Keychain Access shows the certificate as "not trusted"; that is expected and harmless.)
If the certificate is missing, `build.sh` signs ad-hoc, and every rebuild then needs the
permission granted again.

First run: launch it with `open` (see below). macOS asks for Accessibility permission; turn on
WindowArranger in System Settings → Privacy & Security → Accessibility, then run it again.
If it keeps asking even though the switch is on, the entry is stale: select WindowArranger, remove it
with **–**, run the app again and grant the new entry.

Run it through `open` or Alfred, not the program inside the bundle: started directly from a
terminal, macOS checks the terminal's permission instead of WindowArranger's.

## Alfred

Alfred's **Launch Apps** object can't pass an argument to an app, so use a **Run Script** action:

1. Workflow → Inputs → **Keyword**: keyword `arrange`, "Argument Required".
2. Connect it to Actions → **Run Script**, language `/bin/zsh`, "with input as {query}":
   ```
   open -n -a WindowArranger --args "{query}"
   ```

Typing `arrange cw` or `arrange wsjt` in Alfred then runs that layout, and `arrange cw update`
saves the current window positions into the JSON. Launching through `open` makes the app itself hold the Accessibility
permission, so Alfred doesn't need it.

## The JSON file

`~/Documents/WindowArranger.json` (created with defaults on first run):

```json
{
  "launchTimeoutSeconds": 30,
  "layouts": {
    "cw": [
      { "name": "AetherSDR", "path": "/Applications/AetherSDR.app", "x": 0, "y": 38, "width": 1300, "height": 860 },
      ...
    ],
    "wsjt": [ ... ]
  }
}
```

Each layout is a list of windows:

| Field | Meaning |
|---|---|
| `path` | Full path of the application; launched from here if it isn't running. Running apps are matched by this path, so `wsjt-z.app` and `wsjtx.app` are told apart. |
| `x`, `y` | Top-left corner in screen points, measured from the top-left of the main display (y = 38 is just below the menu bar). |
| `width`, `height` | Window size in points. |
| `name` | Optional label used in messages. |
| `title` | Optional. For an app with several windows, add one entry per window with part of its title (case doesn't matter). Run `<layout> list` to see the exact titles. Entries without a title take the app's remaining standard windows front to back. |
| `focus` | Optional `true`: that app ends up in front (otherwise the first entry). |

A layout can also contain a delay line:

```json
{ "name": "AetherSDR", "path": "/Applications/AetherSDR.app", "x": 564, "y": 39, "width": 1492, "height": 669 },
{ "delaySeconds": 4 },
{ "name": "IQSkimmer", ... },
```

Applications are launched in the order listed. At a delay line, if any application above it was
just launched, WindowArranger waits that many seconds before launching the ones below it, so
AetherSDR can start its services first. If everything above it was already running, there's no wait.
Set it to 0 or delete the line to turn it off.

`launchTimeoutSeconds` is how long to wait for launched apps to open their windows.

### Closing

The `close` section lists the applications that `close` quits, in order:

```json
"close": [
  { "name": "wsjtx-z", "path": "/Applications/wsjt-z.app" },
  { "name": "IQSkimmer", "path": "/Applications/IQ Skimmer.app" },
  { "name": "PartyHamsLogger", "path": "/Applications/PartyHamsLogger.app" },
  { "name": "Genius Control", "path": "/Applications/Genius Control.app" },
  { "name": "AetherSDR", "path": "/Applications/AetherSDR.app" }
]
```

Each app gets a normal quit, as from its own menu, and WindowArranger waits for it to exit before
quitting the next, so AetherSDR goes last. Apps that aren't running are skipped. If one hasn't quit
within `closeTimeoutSeconds` (default 15), for example because it's asking a question, a dialog says
so; WindowArranger moves on to the next and never force-quits anything. In Alfred: `arrange close`.
A new layout is just a new key under `layouts`; call it with its name.

Example: wsjt-z has two windows, matched by title:

```json
{ "name": "wsjtx-z Wide Graph", "path": "/Applications/wsjt-z.app", "title": "Wide Graph", "x": 0, "y": 39, "width": 2048, "height": 148 },
{ "name": "wsjtx-z main", "path": "/Applications/wsjt-z.app", "title": "SQ9FVE", "x": 564, "y": 709, "width": 1512, "height": 561, "focus": true },
```

Easiest way to adjust: run the layout, drag and resize the windows where you want them, then run
`<layout> update` (e.g. `cw update`). It reads each window's current position and size and writes
them into that layout; apps that aren't running keep their old values. Problems (an app not found, a window missing, a JSON mistake) are shown in a dialog.
