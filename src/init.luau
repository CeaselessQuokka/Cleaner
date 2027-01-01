--!strict
--[[
	The Cleaner class is similar to Trove, Maid, Janitor, and other cleanup managers. It provides these guarantees:
	1. AnimationTracks and Tweens are automatically Stopped and Cancelled, respectively, a frame before being destroyed.
	2. Errors will never propagate to the thread that invoked cleaning.
	3. Cleaning will never yield the thread that invoked it.
	4. Cleanup is done in reverse insertion order (LIFO), but with non-Instances being cleaned up first.
	5. A method (Unlink) is provided to remove a trackable without cleaning it.
	6. Any trackable is accepted while its type is preserved on return (e.g., `const part = cleaner:Add(Instance.new("Part"))`),
	   including setmetatable objects like custom Signal connections and nested Cleaners.
	7. Tracked functions are type-safe: any number of arguments may be specified and are type-checked
	   against the function (e.g., `cleaner:Add(object.Method, arg1, arg2)`).
	Note: because non-Instances are torn down before Instances, a tracked connection to a tracked Instance's
	own event (e.g., tracking both an AnimationTrack, and its Stopped event) will NOT fire during cleanup.
	This is intentional: it prevents handlers from running mid-teardown. If you need a side effect at
	cleanup time, track a cleanup function instead: `cleaner:Add(function() ... end)`. This guarantee keeps cleanup
	far more predictably.
--]]

--// Cleaner
const Cleaner = {}
Cleaner.__index = Cleaner

type PackedTable = { [number]: unknown, n: number }
type CleanerData = {
	_tracked: { unknown },
	_funcArgs: { PackedTable | false }, -- Parallel to _tracked: a tracked function's arguments, or false.
}

export type Cleaner = setmetatable<CleanerData, typeof(Cleaner)>

--- @static
function Cleaner.new(): Cleaner
	const self: CleanerData = {
		_tracked = {},
		_funcArgs = {},
	}
	return setmetatable(self, Cleaner)
end

-- Three overloads:
--  1. A typed function overload, so `Add(obj.Method, a, b)` type-checks its args.
--  2. A catch-all for table-like: connections, nested Cleaners, Instances, custom objects.
--  3. An explicit thread overload (threads aren't table-like, so they need their own).
type AddFunction =
	& (<Ps..., Rs...>(self: Cleaner, trackable: (Ps...) -> Rs..., Ps...) -> (Ps...) -> Rs...)
	& (<T>(self: Cleaner, trackable: T & {}) -> T)
	& ((self: Cleaner, trackable: thread) -> thread)

--- Adds a trackable to the Cleaner and returns it (preserving its type).
--- If the trackable is a function, any additional arguments will be passed to it during cleanup.
--- The same function may be added more than once, each time with its own arguments.
--- `nil` is ignored silently; any other value with no teardown path (a plain table, a number,
--- a Vector3, ...) is ignored with a warning, since the Cleaner has nothing to clean.
Cleaner.Add = function(self: Cleaner, trackable: unknown, ...: unknown): unknown
	if trackable == nil then
		return trackable
	end

	if not Cleaner._isCleanable(trackable) then
		warn(
			debug.traceback(
				`[ Cleaner ] Ignoring untrackable value of type '{typeof(trackable)}' (no Destroy/Disconnect)`,
				2
			)
		)
		return trackable
	end

	local funcArgs: PackedTable | false = false
	if typeof(trackable) == "function" then
		const packed = table.pack(...)
		if packed.n > 0 then
			funcArgs = packed
		end
	end

	table.insert(self._tracked, trackable)
	table.insert(self._funcArgs, funcArgs)

	return trackable
end :: AddFunction

--- Removes a trackable from the Cleaner and cleans it (the most recently added one, if it was added more than once).
--- Returns true if the trackable was removed, false if it is not being tracked.
function Cleaner.Remove<T>(self: Cleaner, trackable: T): boolean
	const index = Cleaner._findLast(self._tracked, trackable)
	if index == nil then
		return false
	end

	const funcArgs = self._funcArgs[index]
	table.remove(self._tracked, index)
	table.remove(self._funcArgs, index)
	Cleaner._cleanTrackable(trackable, funcArgs or nil)
	return true
end

--- Removes a trackable from the Cleaner without cleaning it (the most recently added one, if it was added more than once).
--- Returns true if the trackable was removed, false if it is not being tracked.
function Cleaner.Unlink<T>(self: Cleaner, trackable: T): boolean
	const index = Cleaner._findLast(self._tracked, trackable)
	if index == nil then
		return false
	end

	table.remove(self._tracked, index)
	table.remove(self._funcArgs, index)
	return true
end

--- Cleans all trackables in the Cleaner, in reverse order of insertion (LIFO).
--- Non-Instances are cleaned up first, then Instances.
--- The lists are detached first, so a cleanup function may add to or clean this Cleaner: whatever it adds is kept
--- for the next Clean. Remove and Unlink can't take back an entry this Clean has yet to reach.
function Cleaner.Clean(self: Cleaner)
	const tracked = self._tracked
	const funcArgs = self._funcArgs
	self._tracked = {}
	self._funcArgs = {}

	-- Clean up non-Instances first.
	for idx = #tracked, 1, -1 do
		const trackable = tracked[idx]
		if typeof(trackable) ~= "Instance" then
			Cleaner._cleanTrackable(trackable, funcArgs[idx] or nil)
		end
	end

	-- Then clean up Instances.
	for idx = #tracked, 1, -1 do
		const trackable = tracked[idx]
		if typeof(trackable) == "Instance" then
			Cleaner._cleanTrackable(trackable, nil)
		end
	end
end

Cleaner.Destroy = Cleaner.Clean

--- @static
function Cleaner._findLast(tracked: { unknown }, trackable: unknown): number?
	for idx = #tracked, 1, -1 do
		if tracked[idx] == trackable then
			return idx
		end
	end
	return nil
end

--- Whether a value has a teardown path this Cleaner can act on (see `_cleanTrackable`).
--- @static
function Cleaner._isCleanable(trackable: unknown): boolean
	const kind = typeof(trackable)
	if kind == "table" then
		const trackable_ = trackable :: { [string]: unknown }
		return typeof(trackable_.Destroy) == "function" or typeof(trackable_.Disconnect) == "function"
	end
	return kind == "function" or kind == "thread" or kind == "Instance" or kind == "RBXScriptConnection"
end

--- @static
function Cleaner._cleanTrackable(trackable: unknown, funcArgs: PackedTable?)
	if typeof(trackable) == "thread" then
		pcall(task.cancel, trackable)
	elseif typeof(trackable) == "function" then
		task.spawn(trackable, table.unpack(funcArgs or {}, 1, if funcArgs then funcArgs.n else 0))
	elseif typeof(trackable) == "table" then
		Cleaner._cleanupTable(trackable :: { [unknown]: unknown })
	elseif typeof(trackable) == "RBXScriptConnection" then
		trackable:Disconnect()
	elseif typeof(trackable) == "Instance" then
		Cleaner._cleanInstance(trackable)
	end
end

--- @static
function Cleaner._cleanInstance(instance: Instance)
	if instance:IsA("AnimationTrack") then
		instance:Stop()
	elseif instance:IsA("Tween") then
		instance:Cancel()
	else
		-- Destroy immediately if there is no additional clean up work.
		pcall(instance.Destroy, instance)
		return
	end

	-- Defer one cycle so the AnimationTrack's Stopped and Tween's Completed event can dispatch before the handle is
	-- destroyed. It is not the Cleaner's job to ensure "fully finished" events such as:
	-- AnimationTrack.Ended, VideoFrame.Ended, and so on, are invoked.
	task.delay(0, pcall, instance.Destroy, instance)
end

--- @static
function Cleaner._cleanupTable(tbl: { [unknown]: unknown })
	const cleaner = tbl.Destroy or tbl.Disconnect
	if cleaner and typeof(cleaner) == "function" then
		task.spawn(cleaner, tbl)
	end
end

return Cleaner
