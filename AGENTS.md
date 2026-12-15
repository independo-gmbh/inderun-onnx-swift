# Contributor notes

Context for contributors' coding agents. `CLAUDE.md` is a symlink to this file.

## Scope

This repository is the ONNX Runtime provider family of the IndeRun Swift SDK, split out of
[independo-gmbh/inderun](https://github.com/independo-gmbh/inderun) by ADR 026 there (issue #313). It holds one
product, `IndeRunOnnxProviders` (`OnnxRuntimeAppleProvider`, `OnnxNeuralSpeechRuntime` and their runtime
seams), and its tests. Everything else (routing, contracts, the engine, other providers, the neural speech provider
itself) belongs in inderun; change it there. inderun's architecture docs (`docs/architecture/`) and its provider
contract (descriptor, capability check, cancellation, error taxonomy) apply here unchanged.

- `Sources/IndeRunOnnxProviders/`: the provider sources, with their git history from inderun.
- `Tests/IndeRunOnnxProvidersTests/`: the tests moved out of inderun's `IndeRunTests`, plus the shared fixtures
  they need (`TestSupport.swift`, `FixtureAudioOutput.swift`, `SpeechBenchmarkReport.swift`).
- `Package.swift`: depends on inderun (`.upToNextMinor`), `onnxruntime-swift-package-manager` and
  `swift-transformers`.

The sources use `@_spi(IndeRunRuntimeSupport)` symbols of inderun's `IndeRunNeuralSpeech`. That SPI has no semver
promise: when it changes in inderun, bump the inderun range here in the same release.

## Commands

Only these are authoritative:

- `INDERUN_LOCAL_PATH=<inderun checkout> swift build`
- `INDERUN_LOCAL_PATH=<inderun checkout> swift test`
- `swift build` / `swift test` (against the released inderun tag)
- `swiftlint lint --strict` (config: `.swiftlint.yml`)
- `xcodebuild test -scheme IndeRunOnnx -destination "platform=iOS Simulator,id=<udid>"`

Opt-in test variables are listed in `README.md` ("Development").

## Honest status

`microsoft/onnxruntime-swift-package-manager` returns 404 since 2026-11-17, so a fresh resolve fails. Report that
as it is:

- Never claim a build or test passed unless it ran. Say when it ran against a seeded local SwiftPM cache rather than
  a fresh resolve.
- No `continue-on-error`, no dependency caches in CI, no skipping ONNX tests and reporting success. A red CI run is
  the correct state while upstream is gone.
- No tag or release until a fresh resolve works and the tests pass.

## ONNX Runtime

Depend on the official `microsoft/onnxruntime-swift-package-manager` only. Do not mirror, fork, vendor or re-host
ONNX Runtime or its binaries to work around the outage; that decision is ADR 026's, and changing it is an inderun
decision, not a change in this repository.

## Commits

Conventional Commits (`feat:`, `fix:`, `docs:`, `ci:`, `chore:`, `test:`, `refactor:`). Breaking changes use `!`
and a `BREAKING CHANGE:` footer, which goes last, after any trailers. Work on a branch and open a pull request into
`main`.
