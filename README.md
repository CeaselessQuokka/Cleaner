# Cleaner

A typed cleanup manager, like Trove, Maid and Janitor. Cleaning never throws into the caller and never yields it. No
dependencies.

## Install

```toml
[dependencies]
Cleaner = "ceaselessquokka/cleaner@1.0.0"
```

## Using it

```lua
const Cleaner = require(ReplicatedStorage.Packages.Cleaner)

const cleaner = Cleaner.new()
const part = cleaner:Add(Instance.new("Part")) -- returns what it was given, with its type
cleaner:Add(part.Touched:Connect(onTouched))
cleaner:Add(fadeOut, frame, 3) -- calls fadeOut(frame, 3) on cleanup; the arguments are type-checked
cleaner:Clean() -- the Cleaner is empty and can be used again
```

It takes Instances, connections, threads, functions, and tables with a `Destroy` or `Disconnect` method, other Cleaners
included. Anything else is ignored with a warning, and nil silently.

## API

| Method | |
|---|---|
| `Cleaner.new() -> Cleaner` | |
| `:Add(trackable, ...) -> trackable` | Tracks it. The extra arguments are for a function. |
| `:Remove(trackable) -> boolean` | Stops tracking it and cleans it. |
| `:Unlink(trackable) -> boolean` | Stops tracking it without cleaning it. |
| `:Clean()` / `:Destroy()` | Cleans everything. |

## Order

Everything is cleaned in reverse order of adding, with every non-Instance before any Instance. A tracked connection to a
tracked Instance's own event therefore never fires during cleanup; track a function for side effects at cleanup time.
AnimationTracks are stopped and Tweens cancelled a frame before they are destroyed.

## Releasing

1. Raise `version` in `wally.toml` and note the change in `CHANGELOG.md`.
2. Run `bash scripts/check.sh`, then commit and push. GitHub runs the same checks.
3. Run `wally publish` in this folder (`wally login` first if it asks).

With a `WALLY_TOKEN` secret in the repo's Actions settings, GitHub publishes and tags new versions by itself.
