[Docs](../README.md) › [Guide](../GUIDE.md) › **1. Introduction**

# 1. Introduction

Put a button on screen that counts its own clicks. Along the way you'll meet the shape every
component in these docs follows, so it's worth a careful read.

## The idea

Without a framework, you create Instances and keep them in sync by hand. The coins change, so
something has to go find the label and set its `Text`, and then do the same again for every value
on every screen. It gets old fast.

With Rivue, you describe what the UI should look like for the current state, and that's it. When
the state changes, Rivue compares the new description with the last one and writes only the
properties that actually differ. You'll never write `label.Text = ...` again.

```mermaid
flowchart LR
    S["State<br/>coins = 10"]:::start --> R["render()<br/>describes the UI"]
    R --> V["Virtual tree<br/>(vnodes)"]
    V --> P["Rivue diffs it<br/>with the last one"]
    P --> I["Instances<br/>only changes are written"]
    I -. "player clicks,<br/>server data" .-> S
```

## Your first component

1. Put Rivue in `ReplicatedStorage` (see [Installation](../INSTALLATION.md)).
2. Add a LocalScript with the code below.

```lua {9,19} /ctx/
-- StarterPlayerScripts/Hud.client.luau
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Rivue = require(ReplicatedStorage.RivueUI)
local h = Rivue.h

local Counter = Rivue.defineComponent({
	name = "Counter",

	setup = function()
		local count = Rivue.ref(0)
		return {
			count = count,
			increment = function()
				count.value += 1
			end,
		}
	end,

	render = function(ctx)
		return h("TextButton", {
			Size = UDim2.fromOffset(200, 50),
			Text = `Clicked {ctx.count} times`,
			onClick = ctx.increment,
		})
	end,
})

Rivue.createApp(Counter):mountToPlayerGui(Players.LocalPlayer)
```

3. Press Play and click the button.

The text counts up with every click. And you're done, that's your first component!

## The two halves of a component

Every component is split into two parts, and knowing which part runs when will save you a lot of
head-scratching later.

```mermaid
flowchart LR
    subgraph once["Runs once, when it appears"]
        Setup["setup()<br/>create state, functions,<br/>watchers, hooks"]
    end
    subgraph often["Runs whenever state it read changes"]
        Render["render(ctx)<br/>return the UI, nothing else"]
    end
    Setup -- "returns { count, increment }" --> Render
```

* `setup()`: runs once, when the component appears. State goes here, along with anything that
  should live as long as the component does.
* `render(ctx)`: runs again every time state it read changes. Because of that, it should only
  describe UI. No connections, no server calls, and no changing state.

What render gets as `ctx` is whatever setup returned, with refs already unwrapped for you
(`ctx.count`, not `ctx.count.value`). After that come the component's props, then helpers like
`ctx.emit`.

`createApp(Counter):mountToPlayerGui(player)` creates a ScreenGui in the player's PlayerGui and
renders into it. Want it somewhere else? `app:mount(instance)` renders into any Instance you like.

> [!NOTE]
> Tiny components can skip the table and return the render function straight from `setup`. A few
> API examples do that to save space, but the rest of these docs stick to `setup` + `render`.

---

**Try it:** [Counter example](../../examples/components/Counter.luau)\
**Reference:** [defineComponent()](../api/component.md#definecomponent) ·
[render()](../api/component.md#render) · [createApp()](../api/application.md#createapp)

[Guide contents](../GUIDE.md) · [2. State →](02-state.md)
