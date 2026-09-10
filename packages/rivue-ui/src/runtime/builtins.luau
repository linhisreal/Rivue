--!strict
--!optimize 2
-- Copyright (c) 2025-2026 linhisreal (ThisisLinh)
-- Licensed under the Rivue License, based on PolyForm Noncommercial 1.0.0. See LICENSE.

local TweenService = game:GetService("TweenService")

local componentModule = require("./component")
local hModule = require("./h")
local reactivity = require("./reactivity")

local h = hModule.h
local Fragment = hModule.Fragment
local ref = reactivity.ref
local shallowRef = reactivity.shallowRef
local computed = reactivity.computed

local Types = require("./types")

type VNode = Types.VNode
type Child = Types.Child
type TransitionConfig = Types.TransitionConfig
type ComponentDef = Types.ComponentDef
type Props = Types.Props
type SetupContext = Types.SetupContext
type AsyncComponentOptions = Types.AsyncComponentOptions
type SuspenseContext = Types.SuspenseContext

local builtins = {}

builtins.Suspense = nil :: ComponentDef?

local function createSuspense(): ComponentDef
	return {
		__is_component = true :: true,
		__name = "Suspense",
		props = {
			fallback = { type = "table" :: "table" },
			timeout = { type = "number" :: "number", default = 5000 },
		},
		emits = { "pending", "fallback", "resolve" },
		setup = function(props: Props, context: SetupContext)
			local isLoading = ref(false)
			local error = ref(nil :: string?)
			local pendingCount = 0
			local timeoutThread: thread? = nil

			local function clearTimeout()
				if timeoutThread then
					task.cancel(timeoutThread)
					timeoutThread = nil
				end
			end

			context.provide("suspense", {
				register = function()
					pendingCount += 1
					isLoading.value = true
					if pendingCount == 1 then
						context.emit("pending")
						context.emit("fallback")
					end
					local timeout = props.timeout
					if not timeoutThread and type(timeout) == "number" and timeout > 0 then
						timeoutThread = task.delay(timeout / 1000, function()
							timeoutThread = nil
							if isLoading.value then
								error.value = "Timeout: Component took too long to load"
							end
						end)
					end
				end,
				resolve = function()
					pendingCount = math.max(0, pendingCount - 1)
					if pendingCount == 0 and isLoading.value then
						isLoading.value = false
						clearTimeout()
						context.emit("resolve")
					end
				end,
				reject = function(err: string)
					error.value = err
					isLoading.value = false
					clearTimeout()
				end,
			})

			componentModule.onUnmounted(clearTimeout)

			return function()
				local failed = error.value
				local loading = isLoading.value
				local overlay: VNode? = nil
				if failed then
					overlay = h("TextLabel", {
						Name = "SuspenseError",
						Size = UDim2.fromScale(1, 1),
						Text = `Error: {failed}`,
						TextColor3 = Color3.fromRGB(255, 100, 100),
						BackgroundTransparency = 1,
						TextWrapped = true,
					})
				elseif loading then
					overlay = props.fallback
						or h("TextLabel", {
							Name = "SuspenseFallback",
							Size = UDim2.fromScale(1, 1),
							Text = "Loading...",
							TextColor3 = Color3.fromRGB(200, 200, 200),
							BackgroundTransparency = 1,
						})
				end

				local children: { VNode } = {
					h("Frame", {
						Name = "SuspenseContent",
						Size = UDim2.fromScale(1, 1),
						BackgroundTransparency = 1,
						Visible = not loading and not failed,
					}, context.slots),
				}
				if overlay then
					table.insert(children, overlay)
				end
				return h("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, children)
			end
		end,
	}
end

builtins.Suspense = createSuspense()

builtins.KeepAlive = nil :: ComponentDef?

local function listContains(list: unknown, name: string): boolean
	if type(list) ~= "table" then
		return false
	end
	local names = list :: { string }
	for i = 1, #names do
		if names[i] == name then
			return true
		end
	end
	return false
end

local function firstVNode(list: { Child }): VNode?
	for _, child in list do
		if type(child) == "table" then
			return child
		end
	end
	return nil
end

local function createKeepAlive(): ComponentDef
	return {
		__is_component = true :: true,
		__name = "KeepAlive",
		__isKeepAlive = true :: true,
		props = {
			include = { type = "table" :: "table" },
			exclude = { type = "table" :: "table" },
			max = { type = "number" :: "number", default = 10 },
		},
		setup = function(props: Props, context: SetupContext)
			local self = componentModule.getCurrentInstance()
			local renderer = if self then self._keepAliveRenderer else nil
			local marker = { disposed = false }
			local cache: { [unknown]: VNode } = {}
			local keys: { unknown } = {}
			local current: VNode? = nil

			local function shouldCache(name: string): boolean
				if props.include and not listContains(props.include, name) then
					return false
				end
				return not listContains(props.exclude, name)
			end

			local function isCurrent(cached: VNode): boolean
				return cached == current
					or (cached._instance ~= nil and current ~= nil and cached._instance == current._instance)
			end

			local function evict(key: unknown)
				local cached = cache[key]
				cache[key] = nil
				local index = table.find(keys, key)
				if index then
					table.remove(keys, index)
				end
				if cached and not isCurrent(cached) and renderer then
					renderer.unmount(cached)
				elseif cached then
					cached._keepAlive = nil
				end
			end

			componentModule.onBeforeUnmount(function()
				marker.disposed = true
			end)
			componentModule.onUnmounted(function()
				local keepAliveRenderer = renderer
				if keepAliveRenderer then
					for _, cached in cache do
						if not isCurrent(cached) then
							keepAliveRenderer.unmount(cached)
						end
					end
				end
				table.clear(cache)
				table.clear(keys)
			end)

			reactivity.watch(function()
				return { props.include, props.exclude }
			end, function()
				for key, cached in cache do
					local def = cached.type :: ComponentDef
					if not shouldCache(def.__name or "anonymous") then
						evict(key)
					end
				end
			end)

			return function(): VNode?
				local child = firstVNode(context.slots)
				local def = if child then child.type else nil
				if not child or type(def) ~= "table" or not (def :: ComponentDef).__is_component then
					current = child
					return child
				end

				local name = (def :: ComponentDef).__name or "anonymous"
				if not shouldCache(name) then
					current = child
					return child
				end

				-- keys is least recently shown first, so going past max evicts from the front, as in Vue
				-- (https://vuejs.org/guide/built-ins/keep-alive.html#max-cached-instances)
				local key: unknown = if child.key ~= nil then child.key else def
				local cached = cache[key]
				if cached and cached._instance then
					child._instance = cached._instance
					child._kept = true
					local index = table.find(keys, key)
					if index then
						table.remove(keys, index)
					end
				end
				table.insert(keys, key)
				child._keepAlive = marker
				cache[key] = child
				current = child

				local max = props.max
				while type(max) == "number" and max > 0 and #keys > max do
					evict(keys[1])
				end
				return child
			end
		end,
	}
end

builtins.KeepAlive = createKeepAlive()

local function transitionConfig(
	props: Props,
	mounted: boolean,
	afterLeave: ((el: Instance) -> ())?,
	afterEnter: ((el: Instance) -> ())?
): TransitionConfig
	local onAfterLeave: ((el: Instance) -> ())? = props.onAfterLeave
	local onAfterEnter: ((el: Instance) -> ())? = props.onAfterEnter
	return {
		tweenInfo = props.tweenInfo,
		info = props.info,
		enterInfo = props.enterInfo,
		leaveInfo = props.leaveInfo,
		from = props.from,
		enterFrom = props.enterFrom,
		enterGoals = props.enterGoals,
		leaveGoals = props.leaveGoals,
		goals = props.goals,
		enter = mounted or props.appear == true,
		leave = true,
		onBeforeEnter = props.onBeforeEnter,
		onAfterEnter = if afterEnter
			then function(el: Instance)
				if onAfterEnter then
					onAfterEnter(el)
				end
				afterEnter(el)
			end
			else onAfterEnter,
		onBeforeLeave = props.onBeforeLeave,
		onAfterLeave = if afterLeave
			then function(el: Instance)
				if onAfterLeave then
					onAfterLeave(el)
				end
				afterLeave(el)
			end
			else onAfterLeave,
	}
end

local function hasElement(vnode: VNode): boolean
	local inst = vnode._instance :: any
	return vnode.el ~= nil or (inst ~= nil and inst.el ~= nil)
end

builtins.Transition = table.freeze({
	__is_component = true :: true,
	__name = "Transition",
	setup = function(props: Props, context: SetupContext)
		local mounted = false
		componentModule.onMounted(function()
			mounted = true
		end)

		local leaving = false
		local leaveDone = ref(0)
		local shown: VNode? = nil

		local function onLeft()
			if leaving then
				leaving = false
				leaveDone.value += 1
			end
		end

		local generation = 0
		local currentKey: unknown = nil
		local currentType: unknown = nil
		local outgoing: VNode? = nil

		local function onEntered()
			if outgoing then
				outgoing = nil
				leaveDone.value += 1
			end
		end

		local function renderInOut(child: VNode?): VNode
			if not child then
				shown, outgoing = nil, nil
				return h(Fragment, nil, {})
			end
			local prev = shown
			if prev and (child.type ~= currentType or child.key ~= currentKey) then
				generation += 1
				outgoing = if hasElement(prev) then prev else nil
			end
			currentType, currentKey = child.type, child.key
			local keyed = hModule.cloneVNode(child)
			keyed.key = `__transition{generation}`
			keyed._transition = transitionConfig(props, mounted, nil, if outgoing then onEntered else nil)
			shown = keyed
			return h(Fragment, nil, if outgoing then { outgoing, keyed } else { keyed })
		end

		return function(): VNode?
			local _ = leaveDone.value
			local child = firstVNode(context.renderSlot("default"))
			if props.mode == "in-out" then
				return renderInOut(child)
			end
			if props.mode == "out-in" then
				if leaving then
					return nil
				end
				local prev = shown
				if prev and child and (prev.type ~= child.type or prev.key ~= child.key) and hasElement(prev) then
					leaving = true
					shown = nil
					return nil
				end
			end
			if child then
				child._transition = transitionConfig(props, mounted, onLeft)
			end
			shown = child
			return child
		end
	end,
}) :: ComponentDef

type MoveSnapshot = {
	container: Instance?,
	order: { unknown },
	elements: { [unknown]: GuiObject },
	positions: { [GuiObject]: Vector2 },
	props: { [GuiObject]: UDim2 },
}

type ActiveMove = {
	layout: Instance,
	layoutParent: Instance?,
	restore: { [GuiObject]: UDim2 },
	tweens: { Tween },
}

local function elementOf(vnode: VNode): GuiObject?
	local inst = (vnode :: any)._instance
	local el: Instance? = (vnode :: any).el or (if inst then inst.el else nil)
	return if el and el:IsA("GuiObject") then el else nil
end

local function layoutOf(container: Instance?): Instance?
	if not container then
		return nil
	end
	for _, child in container:GetChildren() do
		if child:IsA("UIListLayout") or child:IsA("UIGridLayout") then
			return child
		end
	end
	return nil
end

local function canAnimateLayout(layout: Instance): boolean
	if layout:IsA("UIListLayout") then
		-- a wrapping list moves rows onto new lines, which layoutTargets can't predict
		local ok, wraps = pcall(function()
			return (layout :: any).Wraps
		end)
		return not (ok and wraps == true)
	end
	return layout:IsA("UIGridLayout")
end

local function pinnedPosition(el: GuiObject, at: Vector2): UDim2
	local size = el.AbsoluteSize
	return UDim2.fromOffset(at.X + el.AnchorPoint.X * size.X, at.Y + el.AnchorPoint.Y * size.Y)
end

local function layoutTargets(snapshot: MoveSnapshot, order: { unknown }, layout: Instance): { [GuiObject]: Vector2 }
	local targets: { [GuiObject]: Vector2 } = {}
	if layout:IsA("UIGridLayout") then
		for index, key in order do
			local el = snapshot.elements[key]
			local slot = snapshot.elements[snapshot.order[index]]
			targets[el] = snapshot.positions[slot]
		end
		return targets
	end
	-- a list is predicted by walking the new order from the first row's edge:
	--   row k starts at  edge + Σ (size + padding) of the rows before it
	-- a grid just hands each row the slot the row at its new index had
	local list = layout :: UIListLayout
	local vertical = list.FillDirection == Enum.FillDirection.Vertical
	local container = snapshot.container :: GuiObject
	local padding = list.Padding.Offset
		+ list.Padding.Scale * (if vertical then container.AbsoluteSize.Y else container.AbsoluteSize.X)
	local cursor = math.huge
	for _, key in order do
		local at = snapshot.positions[snapshot.elements[key]]
		cursor = math.min(cursor, if vertical then at.Y else at.X)
	end
	for _, key in order do
		local el = snapshot.elements[key]
		local at = snapshot.positions[el]
		local size = el.AbsoluteSize
		targets[el] = if vertical then Vector2.new(at.X, cursor) else Vector2.new(cursor, at.Y)
		cursor += (if vertical then size.Y else size.X) + padding
	end
	return targets
end

builtins.TransitionGroup = table.freeze({
	__is_component = true :: true,
	__name = "TransitionGroup",
	setup = function(props: Props, context: SetupContext)
		local mounted = false
		componentModule.onMounted(function()
			mounted = true
		end)

		local rendered: { VNode } = {}
		local snapshot: MoveSnapshot? = nil
		local active: ActiveMove? = nil
		local sliding: { [GuiObject]: Tween } = {}

		local function finishMove()
			local move = active
			if not move then
				return
			end
			active = nil
			for _, tween in move.tweens do
				tween:Cancel()
			end
			for el, position in move.restore do
				el.Position = position
			end
			move.layout.Parent = move.layoutParent
		end

		local function keyedElements(list: { VNode }): ({ unknown }, { [unknown]: GuiObject })
			local order: { unknown } = {}
			local elements: { [unknown]: GuiObject } = {}
			for _, child in list do
				local el = elementOf(child)
				if el and child.key ~= nil then
					table.insert(order, child.key)
					elements[child.key] = el
				end
			end
			return order, elements
		end

		-- moves are FLIP animations (https://aerotwist.com/blog/flip-your-animations/), as in Vue's
		-- TransitionGroup (https://vuejs.org/guide/built-ins/transition-group.html#move-transitions):
		--   first   here, before the update: where every child is
		--   last    in onUpdated: where each will end up
		--   invert  pin each child back where it was
		--   play    tween it to where it ends up
		componentModule.onBeforeUpdate(function()
			if not props.moveInfo then
				return
			end
			local order, elements = keyedElements(rendered)
			local first = elements[order[1]]
			local container = if first then first.Parent else nil
			local positions: { [GuiObject]: Vector2 } = {}
			local propsBefore: { [GuiObject]: UDim2 } = {}
			if container and container:IsA("GuiBase2d") then
				local origin = (container :: GuiBase2d).AbsolutePosition
				for _, child in container:GetChildren() do
					if child:IsA("GuiObject") then
						positions[child] = child.AbsolutePosition - origin
						propsBefore[child] = child.Position
					end
				end
			end
			snapshot = {
				container = container,
				order = order,
				elements = elements,
				positions = positions,
				props = propsBefore,
			}
			finishMove()
		end)

		componentModule.onUpdated(function()
			local info = props.moveInfo
			local before = snapshot
			snapshot = nil
			if not info or not before then
				return
			end
			local order, elements = keyedElements(rendered)
			local layout = layoutOf(before.container)
			if not layout then
				for key, el in elements do
					local from = before.props[el]
					if before.elements[key] == el and from and from ~= el.Position then
						local running = sliding[el]
						if running then
							running:Cancel()
						end
						local target = el.Position
						el.Position = from
						local tween = TweenService:Create(el, info, { Position = target })
						sliding[el] = tween
						tween.Completed:Once(function()
							if sliding[el] == tween then
								sliding[el] = nil
							end
						end)
						tween:Play()
					end
				end
				return
			end
			if not canAnimateLayout(layout) or #order ~= #before.order then
				return
			end
			for key, el in elements do
				if before.elements[key] ~= el then
					return
				end
			end
			local targets = layoutTargets(before, order, layout)
			local moved = false
			for el, target in targets do
				if target ~= before.positions[el] then
					moved = true
				end
			end
			if not moved then
				return
			end
			-- a layout overrides Position every frame, so it's unparented while the tweens run and put back
			-- by finishMove
			local move: ActiveMove = { layout = layout, layoutParent = layout.Parent, restore = {}, tweens = {} }
			active = move
			layout.Parent = nil
			for el, at in before.positions do
				if el.Parent == before.container then
					move.restore[el] = el.Position
					el.Position = pinnedPosition(el, at)
				end
			end
			local remaining = 0
			for el, target in targets do
				if target ~= before.positions[el] then
					remaining += 1
					local tween = TweenService:Create(el, info, { Position = pinnedPosition(el, target) })
					table.insert(move.tweens, tween)
					tween.Completed:Once(function(state: Enum.PlaybackState)
						remaining -= 1
						if state == Enum.PlaybackState.Completed and remaining == 0 and active == move then
							finishMove()
						end
					end)
					tween:Play()
				end
			end
		end)

		componentModule.onBeforeUnmount(finishMove)

		return function(): VNode
			local config = transitionConfig(props, mounted, nil)
			local children: { Child } = {}
			rendered = {}
			local function add(list: { any })
				for i = 1, table.maxn(list) do
					local child = list[i]
					if type(child) ~= "table" then
						continue
					elseif child.type == nil then
						add(child)
					elseif child.type == Fragment and child.key == nil then
						add(child.children)
					else
						child._transition = config
						table.insert(children, child)
						table.insert(rendered, child)
					end
				end
			end
			add(context.renderSlot("default"))
			local tag = props.tag
			if type(tag) == "string" then
				return h(tag, props.tagProps, children)
			end
			return h(Fragment, nil, children)
		end
	end,
}) :: ComponentDef

local virtualList: ComponentDef = {
	__is_component = true :: true,
	__name = "VirtualList",
	props = {
		items = { type = "table" :: "table", required = true },
		itemSize = { type = { "number", "function" }, required = true },
		render = { type = "function" :: "function", required = true },
		key = { type = "function" :: "function" },
		overscan = { type = "number" :: "number", default = 2 },
		horizontal = { type = "boolean" :: "boolean", default = false },
		columns = { type = "number" :: "number", default = 1 },
		gap = { type = "number" :: "number", default = 0 },
	},
	setup = function(props: Props, _context: SetupContext)
		local self = componentModule.getCurrentInstance()
		local scroll = ref(0)
		local viewport = ref(0)
		local frameRef = shallowRef(nil :: ScrollingFrame?)
		local conns: { RBXScriptConnection } = {}

		componentModule.onMounted(function()
			local frame = frameRef.value
			if not frame then
				return
			end
			local function sync()
				if props.horizontal then
					scroll.value = frame.CanvasPosition.X
					viewport.value = frame.AbsoluteSize.X
				else
					scroll.value = frame.CanvasPosition.Y
					viewport.value = frame.AbsoluteSize.Y
				end
			end
			table.insert(conns, frame:GetPropertyChangedSignal("CanvasPosition"):Connect(sync))
			table.insert(conns, frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(sync))
			sync()
		end)

		componentModule.onUnmounted(function()
			for _, conn in conns do
				conn:Disconnect()
			end
			table.clear(conns)
		end)

		local offsets = computed(function(): { number }?
			local sizeOf = props.itemSize
			if type(sizeOf) ~= "function" then
				return nil
			end
			local items = props.items :: { unknown }
			local gap = props.gap :: number
			local count = #items
			-- prefix sums: list[i] is where row i starts and list[count + 1] is the end, so sizes 20, 40, 20
			-- with gap 4 give 0, 24, 68, 92
			local list: { number } = table.create(count + 1) :: any
			local total = 0
			for i = 1, count do
				list[i] = total
				total += (sizeOf :: (unknown, number) -> number)(items[i], i) + gap
			end
			list[count + 1] = total
			return list
		end)

		local function indexAt(list: { number }, count: number, position: number): number
			-- binary search for the last row that starts at or before position, O(log n)
			local low, high = 1, count
			while low < high do
				local mid = (low + high + 1) // 2
				if list[mid] <= position then
					low = mid
				else
					high = mid - 1
				end
			end
			return low
		end

		return function(): VNode
			local items = props.items :: { unknown }
			local overscan = props.overscan :: number
			local horizontal = props.horizontal == true
			local render = props.render :: (item: unknown, index: number) -> VNode?
			local keyFn = props.key :: ((item: unknown, index: number) -> unknown)?
			local gap = props.gap :: number
			local columns = math.max(1, math.floor(props.columns :: number))
			local count = #items
			local variable = offsets.value

			local first, last, total
			-- CanvasPosition isn't clamped until the shorter canvas applies
			local function clampScroll(contentSize: number): number
				return math.clamp(scroll.value, 0, math.max(0, contentSize - viewport.value))
			end
			if variable then
				if columns > 1 then
					error("[Rivue] VirtualList: itemSize as a function needs columns = 1", 0)
				end
				total = math.max(0, variable[count + 1] - gap)
				local offset = clampScroll(total)
				first = math.max(1, indexAt(variable, count, offset) - overscan)
				last = math.min(count, indexAt(variable, count, offset + viewport.value) + overscan)
			else
				-- fixed-size rows need no table: the first row on screen is floor(scroll / stride)
				local stride = (props.itemSize :: number) + gap
				local rowCount = math.ceil(count / columns)
				total = math.max(0, rowCount * stride - gap)
				local firstRow = math.max(0, math.floor(clampScroll(total) / stride) - overscan)
				local lastRow = math.min(rowCount - 1, firstRow + math.ceil(viewport.value / stride) + overscan * 2)
				first = firstRow * columns + 1
				last = math.min(count, (lastRow + 1) * columns)
			end

			local rows: { Child } = table.create(math.max(last - first + 1, 0)) :: any
			local owner = if self then (self.vnode :: any)._owner else nil
			local previousOwner = if owner then componentModule.setRenderingInstance(owner) else nil
			for i = first, last do
				local item = items[i]
				local row = render(item, i)
				if row then
					local rowProps: Props = row.props or {}
					row.props = rowProps
					local offset, cross, crossSize
					if variable then
						offset = variable[i]
					else
						-- n columns share the width minus the n - 1 gaps between them, so column c (from 0) gets
						--   x     = c/n scale + c·gap/n px
						--   width = 1/n scale - gap·(n - 1)/n px
						local column = (i - 1) % columns
						offset = ((i - 1) // columns) * ((props.itemSize :: number) + gap)
						cross = UDim.new(column / columns, column * gap / columns)
						crossSize = UDim.new(1 / columns, -gap * (columns - 1) / columns)
					end
					if horizontal then
						rowProps.Position = UDim2.new(UDim.new(0, offset), cross or UDim.new(0, 0))
					else
						rowProps.Position = UDim2.new(cross or UDim.new(0, 0), UDim.new(0, offset))
					end
					if columns > 1 and rowProps.Size == nil then
						local mainSize = UDim.new(0, props.itemSize :: number)
						rowProps.Size = if horizontal
							then UDim2.new(mainSize, crossSize :: UDim)
							else UDim2.new(crossSize :: UDim, mainSize)
					end
					row.key = if keyFn then keyFn(item, i) else i
					table.insert(rows, row)
				end
			end
			if owner then
				componentModule.setRenderingInstance(previousOwner)
			end

			return h("ScrollingFrame", {
				ref = frameRef,
				CanvasSize = if horizontal then UDim2.fromOffset(total, 0) else UDim2.fromOffset(0, total),
				ScrollingDirection = if horizontal then Enum.ScrollingDirection.X else Enum.ScrollingDirection.Y,
			}, rows)
		end
	end,
}
builtins.VirtualList = table.freeze(virtualList)

--- where to put the camera so a box this size fills the view: on a sphere around its centre,
--- turned `angle` degrees around and `pitch` degrees up
local function viewportCamera(
	center: Vector3,
	size: Vector3,
	fieldOfView: number,
	angle: number,
	pitch: number,
	distance: number
): (Vector3, Vector3)
	-- the box's bounding sphere has half its diagonal as radius, and at r / tan(fov / 2) that sphere
	-- spans the camera's vertical field of view (r / sin(fov / 2) would keep all of it in view, a
	-- looser fit)
	local radius = size.Magnitude / 2
	local away = radius / math.tan(math.rad(fieldOfView) / 2) * distance
	local yaw, tilt = math.rad(angle), math.rad(pitch)
	-- spherical to Cartesian with Y up (https://en.wikipedia.org/wiki/Spherical_coordinate_system)
	local direction = Vector3.new(math.sin(yaw) * math.cos(tilt), math.sin(tilt), math.cos(yaw) * math.cos(tilt))
	return center + direction * away, center
end
builtins.viewportCamera = viewportCamera

local viewportModel = {
	__is_component = true,
	__name = "ViewportModel",
	props = {
		model = { type = "Instance" :: "Instance", required = true },
		angle = { type = "number" :: "number", default = 30 },
		pitch = { type = "number" :: "number", default = 20 },
		fieldOfView = { type = "number" :: "number", default = 40 },
		distance = { type = "number" :: "number", default = 1 },
	},
	setup = function(props: Props, _context: SetupContext)
		local frameRef = shallowRef(nil :: ViewportFrame?)
		local clone: Instance? = nil
		local camera: Camera? = nil

		local function refresh()
			local frame = frameRef.value
			if not frame then
				return
			end
			if clone then
				clone:Destroy()
				clone = nil
			end
			local copy = (props.model :: Instance):Clone()
			if not copy then
				warn("[Rivue] ViewportModel: the model isn't Archivable, so it can't be cloned")
				return
			end
			local view = camera or Instance.new("Camera")
			camera = view
			view.FieldOfView = props.fieldOfView :: number
			view.Parent = frame
			frame.CurrentCamera = view

			local center: CFrame, size: Vector3
			if copy:IsA("Model") then
				center, size = copy:GetBoundingBox()
			elseif copy:IsA("BasePart") then
				center, size = copy.CFrame, copy.Size
			else
				warn(`[Rivue] ViewportModel needs a Model or a BasePart, got a {copy.ClassName}`)
				copy:Destroy()
				return
			end
			local eye, target = viewportCamera(
				center.Position,
				size,
				props.fieldOfView :: number,
				props.angle :: number,
				props.pitch :: number,
				props.distance :: number
			)
			view.CFrame = CFrame.lookAt(eye, target)
			copy.Parent = frame
			clone = copy
		end

		componentModule.onMounted(function()
			refresh()
			reactivity.watch(function()
				return { props.model, props.angle, props.pitch, props.fieldOfView, props.distance }
			end, refresh)
		end)
		componentModule.onUnmounted(function()
			if clone then
				clone:Destroy()
			end
			if camera then
				camera:Destroy()
			end
		end)

		return function(): VNode
			return h("ViewportFrame", { ref = frameRef, BackgroundTransparency = 1 })
		end
	end,
}
builtins.ViewportModel = table.freeze(viewportModel)

function builtins.defineAsyncComponent(loader: () -> ComponentDef, opts: AsyncComponentOptions?): ComponentDef
	local options: AsyncComponentOptions = opts or {}
	local resolved: ComponentDef? = nil
	local waiting: { thread }? = nil

	local function load(fresh: boolean): (boolean, any)
		if resolved then
			return true, resolved
		end
		-- a caller arriving mid-load waits for that result instead of calling the loader again;
		-- a retry passes `fresh` and starts a new load
		if waiting and not fresh then
			table.insert(waiting, coroutine.running())
			return coroutine.yield()
		end
		local queue: { thread } = {}
		waiting = queue
		local ok, result = pcall(loader)
		if waiting == queue then
			waiting = nil
		end
		if ok then
			resolved = result
		end
		for _, thread in queue do
			task.spawn(thread, ok, result)
		end
		return ok, result
	end

	return {
		__is_component = true,
		__name = "AsyncComponent",
		setup = function(props: Props, context: SetupContext)
			local loaded = resolved
			if loaded then
				return function()
					return h(loaded, props)
				end
			end

			local component = shallowRef(nil :: ComponentDef?)
			local loading = ref(false)
			local error = ref(nil :: string?)
			local showLoading = ref(false)

			local suspense = context.inject("suspense") :: SuspenseContext?

			local delayTimer: thread? = nil
			if options.delay and options.delay > 0 then
				delayTimer = task.delay(options.delay / 1000, function()
					if loading.value then
						showLoading.value = true
					end
				end)
			else
				showLoading.value = true
			end

			local timeoutTimer: thread? = nil
			local attempts = 0
			local finished = false
			local unmounted = false

			local function stopTimers()
				if delayTimer then
					task.cancel(delayTimer)
					delayTimer = nil
				end
				if timeoutTimer then
					task.cancel(timeoutTimer)
					timeoutTimer = nil
				end
			end

			local function finish(loaded: ComponentDef?, message: string?)
				if finished then
					return
				end
				finished = true
				stopTimers()
				component.value = loaded
				error.value = message
				loading.value = false
				showLoading.value = false
				if suspense then
					if message then
						suspense.reject(message)
					else
						suspense.resolve()
					end
				end
			end

			local attempt: () -> ()

			local function failed(message: string)
				local onError = options.onError
				if not onError then
					finish(nil, message)
					return
				end
				local ok, handlerErr = pcall(onError :: (...any) -> ...any, message, function()
					if not finished then
						attempt()
					end
				end, function()
					finish(nil, message)
				end, attempts)
				if not ok then
					finish(nil, tostring(handlerErr))
				end
			end

			function attempt()
				attempts += 1
				local this = attempts
				if timeoutTimer then
					task.cancel(timeoutTimer)
					timeoutTimer = nil
				end
				if options.timeout and options.timeout > 0 then
					timeoutTimer = task.delay(options.timeout / 1000, function()
						timeoutTimer = nil
						if not finished and this == attempts then
							failed("Component load timeout")
						end
					end)
				end
				task.spawn(function()
					local success, result = load(this > 1)
					if unmounted then
						return
					elseif success and error.value ~= nil then
						component.value = result
						error.value = nil
						return
					elseif finished or this ~= attempts then
						return
					end
					if success then
						finish(result, nil)
					else
						failed(tostring(result))
					end
				end)
			end

			if suspense then
				suspense.register()
			end

			loading.value = true
			attempt()

			componentModule.onUnmounted(function()
				finished = true
				unmounted = true
				stopTimers()
			end)

			return function(): VNode?
				if error.value then
					if options.errorComponent then
						return options.errorComponent
					end
					return h("TextLabel", {
						Size = UDim2.fromScale(1, 1),
						Text = "Failed to load component",
						TextColor3 = Color3.fromRGB(255, 100, 100),
						BackgroundTransparency = 1,
					})
				end

				if loading.value and showLoading.value then
					if options.loadingComponent then
						return options.loadingComponent
					end
					return h("TextLabel", {
						Size = UDim2.fromScale(1, 1),
						Text = "Loading...",
						TextColor3 = Color3.fromRGB(200, 200, 200),
						BackgroundTransparency = 1,
					})
				end

				if component.value then
					return h(component.value, props)
				end

				return nil
			end
		end,
	}
end

return builtins
