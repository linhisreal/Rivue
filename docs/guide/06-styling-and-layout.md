[Docs](../README.md) › [Guide](../GUIDE.md) › **6. Styling and layout**

# 6. Styling and layout

Make your UI look good on every device, without a single hand-placed position. A render function
full of `Color3.fromRGB` calls is hard to read and even harder to restyle, so this chapter moves the
looks into style classes, lays things out automatically, and makes one UI work on phones, consoles
and desktops, in the player's own language.

## Style classes

Name your colours, fonts and sizes once as style classes, then apply them anywhere with `class`. If
you've used CSS classes, you already get the idea:

```lua
-- UI/styles.luau
return {
	panel = { BackgroundColor3 = Color3.fromRGB(25, 25, 25), cornerRadius = 8, padding = 12 },
	button = { Size = UDim2.fromOffset(120, 36), TextSize = 16, cornerRadius = 6 },
	active = { BackgroundColor3 = Color3.fromRGB(60, 120, 220) },
}

-- UI.client.luau
Rivue.createApp(App):styles(require(UI.styles)):mountToPlayerGui(player)

-- In any render
h("TextButton", { class = { "button", ctx.isActive and "active" }, Text = "Play" })
```

When two places set the same property, the one further right wins:

```mermaid
flowchart LR
    A["app:styles()"] --> B["the component's<br/>styles option"] --> C["style = table"] --> D["the element's<br/>own props"]
```

`class` takes any of these:

* A name: `"button"`.
* A list: `{ "button", "active" }`, where later entries win.
* A map: `{ active = isActive }`, applied alphabetically.

Styles that only one component uses can live in its own `styles = { ... }` option. Values that
follow state can just stay inline, since the element's own props win anyway.

### Hover, pressed, selected and disabled

A class can also say how an element looks while the player is interacting with it, a lot like
`:hover` and `:active` in CSS:

```lua
button = {
	BackgroundColor3 = Color3.fromRGB(40, 40, 40),
	hover = { BackgroundColor3 = Color3.fromRGB(60, 60, 60) },
	pressed = { BackgroundColor3 = Color3.fromRGB(25, 25, 25) },
	selected = { BackgroundColor3 = Color3.fromRGB(60, 120, 220) }, -- gamepad selection
	disabled = { BackgroundTransparency = 0.5 },
},

h("TextButton", { class = "button", Text = "Buy", disabled = ctx.coins < price })
```

Hover, pressed and selected are written straight to the Instance as the input happens, so they
don't cost a re-render. `disabled = true` does a little more: it applies the `disabled` variant,
sets `Interactable = false`, and switches hover and pressed off.

> [!NOTE]
> If several are active at once, pressed beats hover, and hover beats selected.

### Different devices

Classes can change per device too, the same way media queries do in CSS:

```lua
panel = {
	Size = UDim2.fromOffset(600, 400),
	phone = { Size = UDim2.fromScale(1, 1) },
	console = { TextSize = 24 },
},
```

There are four devices: `"phone"`, `"tablet"`, `"desktop"` and `"console"`, and
`Rivue.useDevice()` gives you the current one as a ref.

A touch screen counts as a phone when its short side is under 500 px, so a phone held sideways is
still a phone. When the device changes, every component using a device variant re-renders.

## Layout without positions

Hand-placed positions break the moment a label wraps or the screen gets smaller. The `layout` prop
creates the layout object for you, and children show up in the order you render them:

![layout = "vertical", "horizontal" and grid](../assets/diagrams/layout-direction.webp)

```lua
h("Frame", { class = "panel", layout = { gap = 8 } }, { -- vertical list, 8 px apart
	h("TextLabel", { Text = "Settings" }),
	h("Frame", { layout = { direction = "horizontal", justify = "space-between", align = "center" } }, {
		h("TextLabel", { Text = "Music", flex = "fill" }),
		h("TextButton", { class = "button", Text = "On" }),
	}),
})
```

`justify` spaces items along the layout's direction, and `align` lines them up across it:

![justify and align](../assets/diagrams/layout-justify-align.webp)

`flex` decides how a child shares the space that's left over:

![flex](../assets/diagrams/layout-flex.webp)

For the common cases, there are shorter components:

* `Rivue.Row`: lays its children out left to right.
* `Rivue.Column`: lays its children out top to bottom.
* `Rivue.Spacer`: soaks up the leftover space, which pushes whatever comes after it to the far end.

![a Row with a Spacer pushing the last button to the far end](../assets/diagrams/row-spacer.webp)

```lua
h(Rivue.Row, { gap = 8, align = "center", Size = UDim2.new(1, 0, 0, 40) }, {
	h("TextButton", { class = "button", Text = "Back" }),
	h("TextLabel", { Text = "Inventory" }),
	h(Rivue.Spacer),
	h("TextButton", { class = "button", Text = "Close" }),
})
```

They take the same `gap`, `align`, `justify` and `wrap` as `layout`, and pass everything else
through to their Frame.

Need a property `layout` doesn't cover? Add a `UIListLayout` or `UIGridLayout` child yourself.
Rivue keeps `LayoutOrder` in render order either way.

## Input type, screen size and safe area

Some decisions are too specific for a style class. For those, read the input type, screen size and
safe area straight in render:

```lua
setup = function()
	return {
		input = Rivue.useInputType(), -- "keyboard" | "gamepad" | "touch"
		viewport = Rivue.useViewportSize(), -- Vector2, follows resizes and rotation
		safeArea = Rivue.useSafeArea(), -- top bar and notch insets
	}
end,

render = function(ctx)
	local compact = ctx.input == "touch" or ctx.viewport.X < 700
	return h("Frame", {
		Size = if compact then UDim2.fromScale(1, 0.4) else UDim2.fromOffset(400, 300),
		Position = UDim2.fromOffset(0, ctx.safeArea.top),
	})
end,
```

Controllers also need something selected to start from:

* `vSelect = true`: selects an element.
* `Rivue.useSelection()`: reads or changes the current selection.
* `useGamepadFocus` ([chapter 5](05-forms-and-input.md#keyboard-and-gamepad-shortcuts)): handles
  menus that open and close.

## Text in the player's language

`Rivue.useTranslator()` reads your game's localization table. Any text that uses it updates once the
translations load, and again whenever the player switches language:

```lua
-- the table has Shop.Buy = "Buy for {price}" in English
local BuyButton = Rivue.defineComponent({
	name = "BuyButton",
	props = { price = { type = "number", required = true } },
	setup = function()
		return { t = Rivue.useTranslator() }
	end,
	render = function(ctx)
		return h("TextButton", { Text = ctx.t("Shop.Buy", { price = ctx.price }) })
	end,
})
```

Until the translator loads, and for any key the table doesn't have, `t` just returns the key itself.
If you need the locale id (`"en-us"`) for formatting, `Rivue.useLocale()` gives it to you as a ref.

---

**Try it:** [Tabs example](../../examples/components/Tabs.luau) (class maps, layout) ·
[Hud example](../../examples/components/Hud.luau) (input type and viewport) ·
[Demo app](../../dev/Demo) (app-wide styles)\
**Reference:** [Element props: class, layout, flex](../api/render-function.md#element-props) ·
[styles option](../api/component.md#styles) · [app:styles()](../api/application.md#appstyles) ·
[Roblox composables](../api/roblox.md) · [useTranslator()](../api/roblox.md#usetranslator)

[← 5. Forms and input](05-forms-and-input.md) · [Guide contents](../GUIDE.md) · [7. Effects and animation →](07-effects-and-animation.md)
