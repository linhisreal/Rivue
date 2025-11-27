<div align="center">

# 🎨 Rivue

**A Vue.js-Inspired Reactive UI Framework for Roblox**

[![MIT License](https://img.shields.io/badge/License-MIT-blue.svg?style=for-the-badge)](LICENSE)
[![Luau](https://img.shields.io/badge/Language-Luau-00A2FF.svg?style=for-the-badge&logo=lua)](https://luau-lang.org/)
[![Roblox](https://img.shields.io/badge/Platform-Roblox-E03A3E.svg?style=for-the-badge&logo=roblox)](https://www.roblox.com/)
[![Version](https://img.shields.io/badge/Version-2.1.0-brightgreen.svg?style=for-the-badge)](https://github.com/linhisreal/Rivue/releases)

[![Tests](https://img.shields.io/badge/Tests-85%2F85%20Passing-success.svg?style=flat-square)](tests/)
[![Code Quality](https://img.shields.io/badge/Code%20Quality-A+-brightgreen.svg?style=flat-square)](https://github.com/linhisreal/Rivue)
[![Coverage](https://img.shields.io/badge/Coverage-95%25-success.svg?style=flat-square)](tests/)
[![Maintained](https://img.shields.io/badge/Maintained-Yes-green.svg?style=flat-square)](https://github.com/yourusername/rivue/commits/main)

[Features](#features) • [Demo](#demo) • [Installation](#installation) • [Quick Start](#quick-start) • [Documentation](#documentation) • [Examples](#examples) • [FAQ](#faq) • [Contributing](#contributing)

</div>

---

## Demo

### 📸 More Screenshots

#### Todo App Example

Soon!

#### Reactive Components

Soon!

#### Performance Monitoring

Soon!

---

## Overview

Rivue brings the power and elegance of Vue.js's reactivity system to Roblox game development. Built with modern Luau, it provides a declarative, component-based approach to building dynamic UIs with automatic reactivity, virtual DOM diffing, and a comprehensive set of built-in features.

### Why Rivue?

- **Familiar API**: If you know Vue.js, you already know Rivue
- **High Performance**: Virtual DOM with efficient diffing and object pooling
- **Type-Safe**: Built with strict Luau typing for better developer experience
- **Reactive**: Automatic dependency tracking and updates
- **Component-Based**: Reusable, composable UI components
- **Developer-Friendly**: Comprehensive lifecycle hooks and debugging tools

---

## Features

### Core Features

- ✅ **Reactivity System**: `ref`, `reactive`, `computed`, `watch`, `watchEffect`
- ✅ **Virtual DOM**: Efficient rendering with automatic diffing
- ✅ **Component Lifecycle**: Complete lifecycle hooks (mount, update, unmount)
- ✅ **Built-in Directives**: `v-show`, `v-focus`, `v-drag`, `v-memo`, `v-once`, and more
- ✅ **Two-Way Binding**: `v-model` helpers for seamless data binding
- ✅ **Custom Directives**: Extend functionality with your own directives

### Advanced Features

- ✅ **Suspense**: Handle async components with loading states
- ✅ **KeepAlive**: Cache component state with LRU eviction
- ✅ **Async Components**: Lazy-load components with `defineAsyncComponent`
- ✅ **Composition API**: `useAttrs`, `useSlots`, `defineModel`, `useTheme`, `useStyles`
- ✅ **Effect Scopes**: Fine-grained control over reactive effects
- ✅ **Provide/Inject**: Dependency injection for component trees
- ✅ **Job Scheduler**: Prioritized update batching (micro, render, heartbeat)
- ✅ **Object Pooling**: Minimize garbage collection overhead
- ✅ **Remote Communication**: Built-in network utilities

---

## Installation

### Method 1: Using Wally (Recommended)

Add to your `wally.toml`:

```toml
[dependencies]
Rivue = "username/rivue@2.1.0"
```

Then run:

```bash
wally install
```

### Method 2: Manual Installation

1. Download the latest release from [GitHub Releases](https://github.com/linhisreal/Rivue/releases)
2. Place the `Rivue` folder in `ReplicatedStorage`
3. Require it in your code:

```lua
local Rivue = require(game.ReplicatedStorage.Rivue)
```

---

## Quick Start

### Hello World

```lua
local Rivue = require(game.ReplicatedStorage.Rivue)

-- Create reactive state
local count = Rivue.ref(0)

-- Define a component
local App = Rivue.defineComponent({
    setup = function()
        local increment = function()
            count.value = count.value + 1
        end
        
        return {
            count = count,
            increment = increment
        }
    end,
    
    template = function(props, ctx)
        return Rivue.h("ScreenGui", {}, {
            Rivue.h("TextButton", {
                Size = UDim2.new(0, 200, 0, 50),
                Position = UDim2.new(0.5, -100, 0.5, -25),
                Text = "Count: " .. ctx.count.value,
                [Rivue.on.Activated] = ctx.increment
            })
        })
    end
})

-- Mount the app
Rivue.mount(App, game.Players.LocalPlayer.PlayerGui)
```

### Counter with Computed Values

```lua
local Rivue = require(game.ReplicatedStorage.Rivue)

local App = Rivue.defineComponent({
    setup = function()
        local count = Rivue.ref(0)
        
        -- Computed property automatically updates
        local doubled = Rivue.computed(function()
            return count.value * 2
        end)
        
        local increment = function()
            count.value = count.value + 1
        end
        
        return { count = count, doubled = doubled, increment = increment }
    end,
    
    template = function(props, ctx)
        return Rivue.h("ScreenGui", {}, {
            Rivue.h("Frame", { Size = UDim2.new(1, 0, 1, 0) }, {
                Rivue.h("TextLabel", {
                    Text = string.format("Count: %d (Doubled: %d)", 
                        ctx.count.value, ctx.doubled.value),
                    Size = UDim2.new(0, 300, 0, 50)
                }),
                Rivue.h("TextButton", {
                    Text = "Increment",
                    Size = UDim2.new(0, 200, 0, 50),
                    Position = UDim2.new(0, 0, 0, 60),
                    [Rivue.on.Activated] = ctx.increment
                })
            })
        })
    end
})

Rivue.mount(App, game.Players.LocalPlayer.PlayerGui)
```

---

## Documentation

### Core API Reference

**📖 [Complete API Documentation](docs/API.md)** - Comprehensive guide covering all APIs

**🎓 [Runtime Reference](docs/RUNTIME_REFERENCE.md)** - Deep dive into internal architecture

### Key Concepts

#### Reactivity System

```lua
-- Refs: Reactive primitives
local count = Rivue.ref(0)
count.value = count.value + 1

-- Reactive objects
local state = Rivue.reactive({ user = "Alice", score = 100 })
state.score = state.score + 10

-- Computed values
local doubled = Rivue.computed(function()
    return count.value * 2
end)

-- Watchers
Rivue.watch(count, function(newVal, oldVal)
    print("Count changed from", oldVal, "to", newVal)
end)
```

#### Component Lifecycle

```lua
Rivue.defineComponent({
    setup = function()
        Rivue.onBeforeMount(function() print("Before mount") end)
        Rivue.onMounted(function() print("Mounted!") end)
        Rivue.onBeforeUpdate(function() print("Before update") end)
        Rivue.onUpdated(function() print("Updated!") end)
        Rivue.onBeforeUnmount(function() print("Before unmount") end)
        Rivue.onUnmounted(function() print("Unmounted!") end)
    end
})
```

#### Directives

```lua
-- Built-in directives
Rivue.h("TextBox", {
    ["v-focus"] = true,          -- Auto-focus on mount
    ["v-model"] = textRef,       -- Two-way binding
    ["v-show"] = isVisible,      -- Conditional visibility
    ["v-memo"] = { dep1, dep2 }, -- Memoize rendering
})

-- Custom directives
Rivue.directive("tooltip", {
    mounted = function(el, binding)
        -- Add tooltip logic
    end
})
```

---

## Examples

### Todo List Application

```lua
local Rivue = require(game.ReplicatedStorage.Rivue)

local TodoApp = Rivue.defineComponent({
    setup = function()
        local todos = Rivue.ref({})
        local newTodoText = Rivue.ref("")
        
        local addTodo = function()
            if newTodoText.value ~= "" then
                table.insert(todos.value, {
                    id = #todos.value + 1,
                    text = newTodoText.value,
                    done = false
                })
                newTodoText.value = ""
            end
        end
        
        local toggleTodo = function(id)
            for _, todo in todos.value do
                if todo.id == id then
                    todo.done = not todo.done
                    break
                end
            end
        end
        
        return { todos = todos, newTodoText = newTodoText, addTodo = addTodo, toggleTodo = toggleTodo }
    end,
    
    template = function(props, ctx)
        return Rivue.h("ScreenGui", {}, {
            Rivue.h("Frame", { Size = UDim2.new(1, 0, 1, 0) }, {
                -- Input field
                Rivue.h("TextBox", {
                    PlaceholderText = "Enter todo...",
                    Text = ctx.newTodoText.value,
                    ["v-model"] = Rivue.vModelText(ctx.newTodoText)
                }),
                
                -- Add button
                Rivue.h("TextButton", {
                    Text = "Add",
                    [Rivue.on.Activated] = ctx.addTodo
                }),
                
                -- Todo list
                Rivue.hFor(ctx.todos.value, function(todo)
                    return Rivue.h("Frame", { key = todo.id }, {
                        Rivue.h("TextLabel", { 
                            Text = todo.text,
                            TextStrikethrough = todo.done
                        }),
                        Rivue.h("TextButton", {
                            Text = todo.done and "✓" or "○",
                            [Rivue.on.Activated] = function()
                                ctx.toggleTodo(todo.id)
                            end
                        })
                    })
                end)
            })
        })
    end
})

Rivue.mount(TodoApp, game.Players.LocalPlayer.PlayerGui)
```

### Async Data Fetching with Suspense

```lua
local Rivue = require(game.ReplicatedStorage.Rivue)

local AsyncUserProfile = Rivue.defineAsyncComponent({
    loader = function()
        -- Simulate API call
        task.wait(2)
        return Rivue.defineComponent({
            template = function()
                return Rivue.h("TextLabel", { Text = "User: Alice" })
            end
        })
    end,
    loadingComponent = Rivue.h("TextLabel", { Text = "Loading..." }),
    errorComponent = Rivue.h("TextLabel", { Text = "Error loading user" }),
    delay = 200,
    timeout = 5000
})

local App = Rivue.h(Rivue.Suspense, {
    fallback = Rivue.h("TextLabel", { Text = "Fetching data..." })
}, {
    Rivue.h(AsyncUserProfile)
})

Rivue.mount(App, game.Players.LocalPlayer.PlayerGui)
```

For more examples, check the [tests/](tests/) directory.

---

