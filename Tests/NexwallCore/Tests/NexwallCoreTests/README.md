# Nexwall engine tests

The suite Nexwall's engine arrived with, kept whole. It uses swift-testing, which
the app's own `expect` harness in `Tests/MetricsTests.swift` cannot run, so it
lives in its own small package and runs alongside it:

    swift test --package-path Tests/NexwallCore

`Sources/NexwallCore` is a symlink to `Sources/Nex/Services/Nexwall/Core`, so
these run against the shipping engine rather than a copy that can drift.

One file was dropped in the move: `VersionFileTests.swift` asserted on the
standalone app's release plumbing — a root `VERSION` file, a `Makefile`, an
XcodeGen `project.yml` and its own `@main` — none of which exists here. It
tested a build system, not the engine.
