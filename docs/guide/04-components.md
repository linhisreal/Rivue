[Docs](../README.md) › [Guide](../GUIDE.md) › **4. Components**

# 4. Components, props, events and slots

Split one big screen into small pieces that each do one thing. One huge render function gets hard
to read fast, so this chapter covers how components talk to each other, how a parent hands UI to a
child, and when each lifecycle hook runs.

## Props down, events up

The golden rule: data goes down as props, and requests come back up as events. A child never
changes its own props. It emits an event instead, and the parent decides what to do about it.

```mermaid
flowchart TB
    P["Inventory (parent)<br/>owns selectedId"]
    C["ItemRow (child)"]
    P -- "props: item, selected" --> C
    C -- "emit('select', id)<br/>calls the parent's onSelect" --> P
```

```lua
local ItemRow = Rivue.defineComponent({
	name = "ItemRow",
	props = {
		item = { type = "table", required = true },
		selected = { type = "boolean", default = false },
	},
	emits = { "select" },

	render = function(ctx)
		return h("TextButton", {
			class = { "row", ctx.selected and "row-selected" },
			Text = ctx.item.name,
			onClick = function()
				ctx.emit("select", ctx.item.id)
			end,
		})
	end,
})

local Inventory = Rivue.defineComponent({
	name = "Inventory",
	components = { ItemRow = ItemRow }, -- lets render write h("ItemRow")
	props = { items = { type = "table", required = true } },

	setup = function()
		return { selectedId = Rivue.ref(nil) }
	end,

	render = function(ctx)
		return h("Frame", { layout = "vertical" }, {
			Rivue.hFor(ctx.items, function(item)
				return h("ItemRow", {
					key = item.id,
					item = item,
					selected = ctx.selectedId == item.id,
					onSelect = function(id)
						ctx.selectedId = id -- assigning a returned ref sets it
					end,
				})
			end),
		})
	end,
})
```

* `props`: lists what a component accepts. Types can be Luau ones (`"number"`) or Roblox ones
  (`"UDim2"`), and in Studio, Rivue warns you when a required prop is missing or the type is wrong.
* `emits`: lists the events. `ctx.emit("select", id)` calls the parent's `onSelect(id)`.

Anything you pass that isn't declared, like `Position`, `LayoutOrder` or `class`, falls through to
the component's root element. So `h("ItemRow", { item = item, LayoutOrder = 3 })` puts the row in
third place without `ItemRow` lifting a finger.

Want autocomplete? Annotate setup's parameter (`setup = function(props: Props, ctx)`), and typos in
prop names turn into type errors.

## Small pieces without state

A badge or an icon with no state of its own doesn't need the whole setup. It can be a plain
function from props to UI:

```lua
local function Pill(props)
	return h("TextLabel", {
		Text = props.text,
		Size = UDim2.fromOffset(80, 24),
		cornerRadius = 12,
	})
end

h(Pill, { text = "Online" })
```

A function component re-runs every time its parent re-renders, and it can't use hooks. The moment
it needs state, make it a `defineComponent`.

## Slots: passing UI into a component

Panels, cards and modals all wrap UI that comes from their parent. Slots are how that works:

* Plain array children become the default slot.
* Named functions become named slots.

```lua
local Card = Rivue.defineComponent({
	name = "Card",
	render = function(ctx)
		return h("Frame", { class = "card", layout = { gap = 8 } }, {
			ctx.renderSlot("header"),
			ctx.renderSlot("default"),
			Rivue.hIf(ctx.hasSlot("footer"), h("Frame", nil, ctx.renderSlot("footer"))),
		})
	end,
})

h(Card, nil, {
	header = function()
		return h("TextLabel", { Text = "Shop" })
	end,
	default = function()
		return h(ShopList)
	end,
})
```

The child can pass data back to a slot too, with `ctx.renderSlot("row", { item = item })`, and the
slot function gets it as its argument. Vue calls this a scoped slot.

## Lifecycle

Every component goes through the same life: it's set up, it mounts, it updates whenever its state
changes, and eventually it unmounts.

```mermaid
flowchart TD
    A["setup()"]:::start --> B["onBeforeMount"] --> C["first render"] --> D["onMounted<br/>Instances are parented"]
    D --> E{"read state<br/>changed?"}
    E -- yes --> F["onBeforeUpdate → render again → onUpdated"] --> E
    D --> I["removed from the tree"] --> J["onBeforeUnmount"] --> K["onUnmounted<br/>watchers stop, connections close"]
```

> [!NOTE]
> Register hooks at the top of `setup`. Calling one any later than that errors.

Anything that needs the real Instances, like `AbsoluteSize`, focus or a tween, belongs in
`onMounted`.

Cleanup is mostly automatic. Watchers, `onHeartbeat` connections and `queueJob` jobs from setup all
stop on their own. A `:Connect()` you wrote yourself is the exception, and it needs an
`onUnmounted` ([chapter 7](07-effects-and-animation.md) has more on that).

---

**Try it:** [Modal example](../../examples/components/Modal.luau) (named slots, events) ·
[Tabs example](../../examples/components/Tabs.luau) (a slot per tab)\
**Reference:** [props](../api/component.md#props) · [emits](../api/component.md#emits) ·
[components](../api/component.md#components) · [Function components](../api/render-function.md#function-components) · [Slots](../api/component.md#slots) ·
[Lifecycle hooks](../api/lifecycle.md)

[← 3. Describing UI](03-describing-ui.md) · [Guide contents](../GUIDE.md) · [5. Forms and input →](05-forms-and-input.md)
