--!strict
--!optimize 2
--!native

--[[
	Pool.luau
    =========
	
	Advanced object pooling system for Roblox Instances to reduce GC pressure.
	
	@module pool

	@author Rivue

	@version 2.0.0
	
	Type Definitions:
    -----------------

		type PoolConfig = {
			maxPoolSize: number?,
			maxTotalSize: number?,
			enableMetrics: boolean?,
			enableDebug: boolean?,
			defaultTTL: number?,
			enableAutoWarmup: boolean?
		}

		type PoolMetrics = {
			acquires: number,
			releases: number,
			creates: number,
			hits: number,
			misses: number,
			destroyed: number,
			evictions: number
		}

		type PoolStatistics = {
			totalInstances: number,
			poolsByClass: { [string]: number },
			metrics: PoolMetrics,
			hitRate: number
		}

		type ResetHandler = (inst: Instance) -> ()

		type PoolEventHooks = {
			onAcquire: ((inst: Instance, fromPool: boolean) -> ())?,
			onRelease: ((inst: Instance, pooled: boolean) -> ())?,
			onClear: ((totalCleared: number) -> ())?,
			onEvict: ((inst: Instance, reason: string) -> ())?
		}

		type Pool = {
			store: { [string]: { Instance } },
			config: PoolConfig,
			metrics: PoolMetrics,
			customResetHandlers: { [string]: ResetHandler },
			eventHooks: PoolEventHooks,
			instanceMetadata: { [Instance]: { acquiredAt: number, releasedAt: number? } },
			
			acquire: (className: string) -> Instance,
			acquireMultiple: (className: string, count: number) -> { Instance },
			release: (inst: Instance) -> (),
			releaseMultiple: (instances: { Instance }) -> (),
			clear: (className: string?) -> (),
			
			configure: (config: PoolConfig) -> (),
			warmup: (className: string, count: number) -> (),
			getStatistics: () -> PoolStatistics,
			validateHealth: () -> boolean,
			createSnapshot: () -> { [string]: { Instance } },
			restoreSnapshot: (snapshot: { [string]: { Instance } }) -> (),
			
			setResetHandler: (className: string, handler: ResetHandler) -> (),
			setEventHook: (hookName: string, handler: (...any) -> ()) -> (),
			
			_debugMode: boolean,
			_typeCheckCache: { [string]: { isGuiObject: boolean, isText: boolean, isImage: boolean } }
		}
	
	Public API:
    -----------

		acquire(className: string) -> Instance
			Gets an Instance from the pool or creates a new one
			
		acquireMultiple(className: string, count: number) -> { Instance }
			Bulk acquire multiple instances
			
		release(inst: Instance)
			Returns an Instance to the pool after resetting it
			
		releaseMultiple(instances: { Instance })
			Bulk release multiple instances
			
		clear(className: string?)
			Destroys pooled Instances (all or specific class)
			
		configure(config: PoolConfig)
			Update pool configuration
			
		warmup(className: string, count: number)
			Pre-populate pool with instances
			
		getStatistics() -> PoolStatistics
			Get detailed pool statistics and metrics
			
		validateHealth() -> boolean
			Check pool health and remove invalid instances
			
		createSnapshot() -> { [string]: { Instance } }
			Create a snapshot of current pool state
			
		restoreSnapshot(snapshot)
			Restore pool from a snapshot
			
		setResetHandler(className: string, handler: ResetHandler)
			Set custom reset logic for a class
			
		setEventHook(hookName: string, handler: function)
			Register event callbacks (onAcquire, onRelease, onClear, onEvict)
		
	Usage:
    ------
		
		-- Basic usage
		local frame = Pool.acquire("Frame")
		Pool.release(frame)
		
		-- Configuration
		Pool.configure({
			maxPoolSize = 50,
			maxTotalSize = 500,
			enableMetrics = true,
			defaultTTL = 300
		})
		
		-- Warmup
		Pool.warmup("Frame", 10)
		
		-- Bulk operations
		local frames = Pool.acquireMultiple("Frame", 5)
		Pool.releaseMultiple(frames)
		
		-- Custom reset handler
		Pool.setResetHandler("Frame", function(inst)
			inst.BackgroundColor3 = Color3.new(1, 1, 1)
		end)
		
		-- Event hooks
		Pool.setEventHook("onAcquire", function(inst, fromPool)
			print("Acquired:", inst.ClassName, "from pool:", fromPool)
		end)
		
		-- Statistics
		local stats = Pool.getStatistics()
		print("Hit rate:", stats.hitRate)
]]

export type PoolConfig = {
	maxPoolSize: number?,
	maxTotalSize: number?,
	enableMetrics: boolean?,
	enableDebug: boolean?,
	defaultTTL: number?,
	enableAutoWarmup: boolean?,
}

export type PoolMetrics = {
	acquires: number,
	releases: number,
	creates: number,
	hits: number,
	misses: number,
	destroyed: number,
	evictions: number,
}

export type PoolStatistics = {
	totalInstances: number,
	poolsByClass: { [string]: number },
	metrics: PoolMetrics,
	hitRate: number,
}

export type ResetHandler = (inst: Instance) -> ()

export type PoolEventHooks = {
	onAcquire: ((inst: Instance, fromPool: boolean) -> ())?,
	onRelease: ((inst: Instance, pooled: boolean) -> ())?,
	onClear: ((totalCleared: number) -> ())?,
	onEvict: ((inst: Instance, reason: string) -> ())?,
}

type PoolStore = { [string]: { Instance } }
type PoolType = {
	store: PoolStore,
	config: PoolConfig,
	metrics: PoolMetrics,
	customResetHandlers: { [string]: ResetHandler },
	eventHooks: PoolEventHooks,
	instanceMetadata: { [Instance]: { acquiredAt: number, releasedAt: number? } },

	acquire: (className: string) -> Instance,
	acquireMultiple: (className: string, count: number) -> { Instance },
	release: (inst: Instance) -> (),
	releaseMultiple: (instances: { Instance }) -> (),
	clear: (className: string?) -> (),

	configure: (config: PoolConfig) -> (),
	warmup: (className: string, count: number) -> (),
	getStatistics: () -> PoolStatistics,
	validateHealth: () -> boolean,
	createSnapshot: () -> { [string]: { Instance } },
	restoreSnapshot: (snapshot: { [string]: { Instance } }) -> (),

	setResetHandler: (className: string, handler: ResetHandler) -> (),
	setEventHook: (hookName: string, handler: (...any) -> ()) -> (),

	_debugMode: boolean,
	_typeCheckCache: { [string]: { isGuiObject: boolean, isText: boolean, isImage: boolean } },
}

local debugModule = require(script.Parent:WaitForChild("debug"))

-- Default configuration
local DEFAULT_CONFIG: PoolConfig = {
	maxPoolSize = 50, -- Max instances per class
	maxTotalSize = 500, -- Max total instances across all classes
	enableMetrics = true, -- Track usage statistics
	enableDebug = false, -- Enhanced debug logging
	defaultTTL = nil, -- Time-to-live in seconds (nil = infinite)
	enableAutoWarmup = false, -- Auto-warmup on first acquire
}

