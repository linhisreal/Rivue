[Docs](README.md) › **Installation**

# Installation

Getting Rivue into your game takes about a minute. RivueUI is a single ModuleScript with a
`runtime` folder inside, and it lives in `ReplicatedStorage`, with any optional packages sitting
right next to it.

## Add the package

There are four ways to do it, so pick whichever fits how you already work.

### Wally

1. Add the packages to `wally.toml`.
2. Run `wally install`.

```toml [wally.toml]
[dependencies]
RivueUI = "linhisreal/rivue-ui@0.10.0-rc.2"
RivueRemote = "linhisreal/rivue-remote@0.8.0-beta.2" # optional, client/server calls
RivueRouter = "linhisreal/rivue-router@0.3.0-beta.2" # optional, screens and history
```

### pesde

```sh
pesde add linhisreal/rivue_ui
```

Want `linhisreal/rivue_remote` or `linhisreal/rivue_router` too? Add them the same way.

### Rojo

1. Add this repo as a git submodule.
2. Point your project file at the package.

```sh
git submodule add https://github.com/linhisreal/Rivue vendor/Rivue
```

```json [default.project.json]
"ReplicatedStorage": {
  "RivueUI": { "$path": "vendor/Rivue/packages/rivue-ui" }
}
```

### Studio

No tooling? No problem.

1. Download `RivueUI.rbxm` from the [latest release](https://github.com/linhisreal/Rivue/releases/latest).
2. Drag it into `ReplicatedStorage`.

The release also has `RivueUI.min.rbxm` (the same thing without comments), `RivueRemote.rbxm`,
`RivueRouter.rbxm`, and the `RivueDevTools.rbxm` plugin.

## Check it loads

1. Add a LocalScript to `StarterPlayerScripts`.
2. Paste the code below and press Play.
3. Look in the Output window for the version you installed.

```lua [LocalScript]
local Rivue = require(game.ReplicatedStorage.RivueUI)
print(Rivue.version)
```

If a version number shows up, you're done!

## Build something

Now for the fun part. [Chapter 1](guide/01-introduction.md) puts your first component on screen.
