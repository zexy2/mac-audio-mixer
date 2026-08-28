# Architecture

This document describes the implementation boundary of MacMixer 0.1.x. It is intentionally specific about what is deterministic in tests and what still depends on a live macOS audio environment.

## System overview

MacMixer is a native SwiftUI/AppKit menu-bar application with a separate Core Audio engine module. The engine discovers audio processes, groups them into user-facing applications, builds a private aggregate-device graph, and applies per-target gain in the realtime callback.

```mermaid
flowchart TD
    ProcessCatalog[AudioProcessCatalog]
    Grouping[ProcessGrouping]
    Store[ProfileStore]
    Engine[AudioMixerEngine]
    Graph[CoreAudioGraph]
    TapA[Process tap A]
    TapB[Process tap B]
    Aggregate[Private aggregate device]
    Output[Current default output device]
    UI[MixerStore / SwiftUI popover]

    ProcessCatalog --> Grouping
    Grouping --> Engine
    Store --> Engine
    UI -->|profile updates| Engine
    Engine --> Graph
    Graph --> TapA
    Graph --> TapB
    TapA --> Aggregate
    TapB --> Aggregate
    Aggregate --> Output
```

## Package modules

| Module | Responsibility |
| --- | --- |
| `AudioMixerCore` | Value models, gain math, process grouping, profile persistence, and Chrome profile planning/cloning |
| `AudioMixerEngine` | Core Audio process/output discovery, process taps, aggregate-device graph, atomic realtime parameters, lifecycle |
| `MacMixer` | Menu-bar status item, popover, icons, controls, permission flow, login item, and Chrome migration UI |
| `MacMixerProbe` | Read-only discovery diagnostics plus explicit opt-in Chrome preparation and live smoke test commands |

## Discovery and grouping

1. Core Audio process objects are read through the process catalog.
2. MacMixer excludes its own process to prevent feedback loops.
3. Processes without a resolvable application name are not presented as `Process <PID>` rows.
4. Helper processes are normalized to the parent application bundle ID where the grouping rules recognize them.
5. Chrome instances remain distinct when Core Audio exposes distinct instance identifiers.
6. A concrete mixer row uses the bundle ID, or `bundleID#instance:<instance-id>` for an isolated instance.
7. A process with an active input session may keep an application visible during a silent voice call.

The grouping key is deliberately different from the display name. The UI shows a human-readable application name, while persistence and graph updates use the stable concrete identifier.

## Graph lifecycle

### Start

`AudioMixerEngine.start` stores the current profiles, discovers processes and the default output, computes tap targets, and asks `CoreAudioGraph` to build the graph. A periodic refresh then tracks process activity and output changes.

For each target, the graph creates a process tap, routes the tap through a private aggregate device, and starts IO against the current default output. The target's effective gain is `0` when muted and otherwise the clamped profile volume.

The current realtime implementation accepts 32-bit Float PCM stereo in both interleaved and non-interleaved layouts. It does not assume a fixed sample rate. Unsupported channel layouts or sample formats stop the graph and surface an error instead of attempting unsafe conversion.

### Realtime update

Slider and mute changes update an atomic volume/mute pair associated with the target. The audio callback reads that pair and applies gain to supported PCM buffers without waiting on UI state.

The realtime path must not:

- allocate memory;
- call Swift actors or other potentially blocking async work;
- log or perform filesystem operations;
- acquire a heavyweight lock;
- depend on a UI object.

### Refresh and rebuild

The engine computes a signature from the current output and tap process-object IDs. A changed signature triggers a graph rebuild. If Core Audio reports an unsupported buffer layout, the graph stops, the normal path is restored, and the engine enters a degraded state rather than repeatedly rebuilding the same invalid graph.

### Stop and failure

Every failed start path calls graph teardown before exposing the error. Normal stop tears down the graph and clears runtime state. Force Quit cannot execute application cleanup code; restoration after Force Quit is therefore a live manual acceptance check, not an automated guarantee.

## State and persistence

`AppProfile` stores:

- a concrete app or instance identifier;
- a volume clamped to `0.0...1.0`;
- a mute flag.

`ProfileStore` persists a versioned `ProfileDocument` in `UserDefaults`. Runtime process descriptors, process object IDs, audio buffers, and output-device state are not persisted. Malformed profile data falls back to an empty/default profile set.

## Chrome isolation

Chrome's built-in Profile menu does not necessarily create separate OS-level audio processes. MacMixer therefore treats independent control as an OS-instance problem:

- different `--user-data-dir` paths produce separate Chrome instances;
- the optional clone flow reads Chrome's `Local State`, selects recently active profiles, copies each profile into a new MacMixer-owned directory, rewrites the copied metadata to a single `Default` profile, and launches each copy separately;
- the source directory is not overwritten;
- the copy contains browser state and must be treated as sensitive local data.

## Testing boundary

The engine protocols permit fake process catalogs, output catalogs, and graph backends. This keeps unit tests deterministic and prevents CI from muting a real user's audio. Live Core Audio permission, device routing, Bluetooth/HDMI transitions, call behavior, and perceived loudness remain in [MANUAL-TEST.md](../MANUAL-TEST.md).
