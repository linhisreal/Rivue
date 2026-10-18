[Docs](README.md) › **DevTools**

# Rivue DevTools

A Studio plugin for poking at Rivue UI during a playtest. It shows what rendered, why it rendered
and how long it took, and it lets you edit state live while the game runs.

![The DevTools window: the component tree with sparklines and details, and the Activity, Perf and Network tabs](assets/diagrams/devtools-window.webp)

## Install

1. Download `RivueDevTools.rbxm` from the latest release into your Plugins folder, or build it
   yourself with `rojo build packages/rivue-devtools -o RivueDevTools.rbxm`.
2. Turn it on in your game before mounting:

   ```lua
   app.config.devtools = game:GetService("RunService"):IsStudio()
   ```

3. Press Play and open Rivue → DevTools.

And you're done!

> [!WARNING]
> Every render writes attributes, and every attribute write is an engine call, so it isn't free.
> Keep the `IsStudio()` check so DevTools stays off in live servers. RivueRemote only measures
> payloads while the DevTools window is actually open.

## Shortcuts

| Key | Action |
| --- | --- |
| Ctrl+K | Search components, state, network and warnings |
| Ctrl+F | Filter the tree |
| Up / Down | Move through the tree |
| Enter | Open the selected component's source |
| Esc | Close search, stop picking, or clear the selection |

The status bar has a few more toggles:

* Highlight: outlines every re-render on screen.
* Pause: freezes what DevTools shows.
* Settings: the slow threshold, how long activity is kept, and row density.

## How it works

Plugins can't require game modules, so we had to get a little creative. After every render, Rivue
writes each component's name, props, state, render count, time and cause to attributes on its root
Instance, and tags it `RivueComponent`.

Each app also gets a `RivueDevTools` Configuration that holds the timeline and the current route.
Edits travel the other way through a `RivueEdit` attribute, nested paths included (for example
`inventory.flags.vip=true`).

```mermaid
flowchart LR
    G["your game<br/>app.config.devtools = true"] -- "after every render" --> I["root Instance<br/>tag RivueComponent<br/>+ attributes"]
    I -- "tag and attribute signals" --> P["DevTools plugin"]
    P -- "RivueEdit" --> I
```

> [!NOTE]
> Tables show up to eight fields, two levels deep. Anything else that isn't a plain value just
> shows its type.

Fun fact: the plugin's own UI is built with Rivue, and `tests/offline/DevTools.test.luau` keeps it
honest.
