[Docs](../README.md) › [Guide](../GUIDE.md) › **10. Organising a project**

# 10. Organising a project

Keep your project tidy as it grows. One screen fits in one file just fine, but by the third you'll
want some structure. This chapter covers the layout these docs use: where files go, the order of a
component's parts, and when to split one up.

## Folders by role

Every file goes in a folder based on what it does:

```tree
ReplicatedStorage/
  RivueUI/                 the library
  UI/
    App.luau               root component: picks the current view
    styles.luau            app-wide styles, registered with app:styles()
    views/                 screens: own a screen's state, lay out components
      Shop.luau
      Inventory.luau
    components/            reusable pieces: take props, emit events
      ItemRow.luau
      Modal.luau
    composables/           shared logic: use* functions, no UI
      useCountdown.luau
StarterPlayerScripts/
  UI.client.luau           createApp(App):styles(styles):mountToPlayerGui(player)
```

* `views/`: the screens (Shop, Inventory, Settings). A view owns its screen's state and arranges
  components, with very little markup of its own.
* `components/`: the reusable pieces, like rows, cards, buttons and modals. They take props, emit
  events, and only keep their own UI state, like whether they're open or hovered.
* `composables/`: logic that several components share, such as a timer or a data loader. These are
  `use*` functions that return state and functions, never UI.
* `styles.luau`: the app-wide style classes from [chapter 6](06-styling-and-layout.md).

Keep one component per ModuleScript, named after it, so `ItemRow.luau` holds `name = "ItemRow"`.
Inside `UI/`, require by path, relative to the file:

```lua
local ItemRow = require("./ItemRow") -- a sibling
local Modal = require("../components/Modal") -- from views/
local Rivue = require(game.ReplicatedStorage.RivueUI) -- another service: by Instance
```

Want to see it in action? The [demo app](../../dev/Demo) in this repo is laid out exactly this way.

## Anatomy of a component

When every component lists its parts in the same order, you can open any file and instantly know
where to look:

![anatomy of a component](../assets/diagrams/component-anatomy.webp)

Most components skip some of these. A small one might only have `name`, `props` and `render`, and
that's perfectly fine.

## Split before it gets deep

A render function that does everything gets long and deeply nested, and it re-renders as a whole
whenever anything in it changes. Our rough rule: once a render passes 40 lines or 4 levels of
nesting, pull pieces out into components.

![splitting a big render into components](../assets/diagrams/split-components.webp)

```lua
render = function(ctx)
	return h("Frame", { class = "window", layout = { gap = 12 } }, {
		h("ShopHeader", { coins = ctx.coins }),
		h("ProductList", { products = ctx.products, onBuy = ctx.buy }),
		h("ShopFooter"),
	})
end,
```

## Share logic with composables

When two components need the same stateful logic, move it into `composables/` as a `use*` function
and call it from both setups. [Chapter 12](12-writing-composables.md) covers how to write them.

---

**Try it:** [Demo app](../../dev/Demo) (views, components, app styles) · the `rcomponent`,
`rview` and `rcomposable` snippets in `.vscode/rivue.code-snippets` scaffold these files\
**Reference:** [defineComponent()](../api/component.md#definecomponent) ·
[components option](../api/component.md#components)

[← 9. Performance and debugging](09-performance-and-debugging.md) · [Guide contents](../GUIDE.md) · [11. Style rules →](11-style-rules.md)
