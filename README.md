# inderun-onnx-swift

The ONNX Runtime provider family for the [IndeRun](https://github.com/independo-gmbh/inderun) Swift SDK on
iOS and macOS. One product, `IndeRunOnnxProviders`, with:

- `OnnxRuntimeAppleProvider` (`local.onnx.genai.apple`): text generation with developer-supplied local ONNX models.
- `OnnxNeuralSpeechRuntime`: runs neural speech model packages (`pipeline: "articulino"`) through ONNX Runtime, for
  inderun's `NeuralSpeechProvider`.

## Why a separate package

These providers used to be a product of the inderun root package. Their upstream,
`microsoft/onnxruntime-swift-package-manager`, returns 404 since 2026-11-17, and because SwiftPM resolves every
dependency of a package an app adds, that outage broke every app that depended on inderun, whether or not it used
ONNX. The ONNX providers now live here, so an ONNX outage only breaks the apps that opted into ONNX. See ADR 026 in
inderun (`docs/architecture/decisions/026-swift-onnx-package-isolation.md`) and
[independo-gmbh/inderun#313](https://github.com/independo-gmbh/inderun/issues/313).

## Status: blocked upstream

`microsoft/onnxruntime-swift-package-manager` returns 404 since 2026-11-17, so SwiftPM cannot resolve this package
today. No release is tagged until that URL resolves again and the tests pass against it. CI runs weekly and reports
the state: a red weekly run means upstream is still gone.

## Install (once released)

```swift
dependencies: [
    .package(url: "https://github.com/independo-gmbh/inderun-onnx-swift.git", from: "0.1.0")
],
targets: [
    .target(
        name: "MyApp",
        dependencies: [
            .product(name: "IndeRunOnnxProviders", package: "inderun-onnx-swift")
        ]
    )
]
```

`import IndeRunOnnxProviders` is unchanged from inderun 0.5 and earlier. The product re-exports `IndeRunCore` and
`IndeRunNeuralSpeech`. Requires iOS 16+ / macOS 14+.

| inderun-onnx-swift | inderun |
| --- | --- |
| 0.1.x | 0.7.x |

## Usage

### Custom local ONNX models

```swift
import IndeRunOnnxProviders

let modelPackage = ModelPackage(
    files: Files(config: nil, external: nil, filesRequired: ["model.onnx"], tokenizer: "tokenizer.json"),
    format: .onnx,
    id: "my-onnx-model",
    integrity: nil, license: nil, limits: nil, runtime: nil,
    source: Source(ref: "my-model", sourceType: .bundled),
    tasks: ["text_to_text"],
    version: "1.0"
)
try registry.register(OnnxRuntimeAppleProvider(options: OnnxProviderOptions(modelPackage: modelPackage)))
```

Defaults to `SystemOnnxGenAiRuntime` (official ONNX Runtime SPM bindings + `swift-transformers` tokenization, greedy
decoding, no KV-cache reuse). Pass `runtime:` in `OnnxProviderOptions` to supply a different `OnnxGenAiRuntime`
implementation, or `createFixtureOnnxRuntime()` for demos and tests. A provider that built the default runtime owns
it: keep the provider and call `await provider.close()` once no engine routes to it, to release the loaded model
(`IndeRun.close()` does not close providers you registered). A runtime you passed in is yours to close. See inderun's
`docs/architecture/onnx-runtime-provider-family.md#apple-implementation` for the model IO contract, source-type
support, and error mapping.

### Neural speech

```swift
import IndeRunOnnxProviders

// A package with tasks: ["text_to_speech"] and a `speech` block (pipeline, graphs, voices).
let speechPackage = try JSONDecoder().decode(ModelPackage.self, from: packageJSON)
try registry.register(NeuralSpeechProvider(options: NeuralSpeechProviderOptions(
    modelPackage: speechPackage,
    runtime: OnnxNeuralSpeechRuntime()
)))
let playback = try await inderun.speak(SpeakOptions("Der Bus kommt.", locale: "de-AT"))
```

`NeuralSpeechProvider` (inderun's `IndeRunNeuralSpeech`, re-exported here) runs a speech model package through the
runtime you pass in. `OnnxNeuralSpeechRuntime()` runs `pipeline: "articulino"` packages through ONNX Runtime on the CPU
execution provider. The package sits in one directory, as inderun's `tools/neural-speech/README.md` writes it:

```
model-package.json        # the ModelPackage; speech.graphs, speech.voices, integrity.checksums
config.json
text.onnx  dit_step.onnx  decoder.onnx
voices/<id>.safetensors
```

The directory comes from the package `source`: `filesystem` (`ref` is the path), `bundled` (relative to the app
bundle's resources) or `app_managed` (relative to Application Support); other source types are refused with the reason
in `availability`. Declared checksums are verified at `prepare()`. German input goes through inderun's German text
frontend (numbers, dates, abbreviations; inderun ADR 023) before synthesis.

## Development

Today the package only builds against a SwiftPM cache that still holds the ONNX Runtime repository (see Status).
To build against an unreleased inderun, point `INDERUN_LOCAL_PATH` at an inderun checkout:

```sh
INDERUN_LOCAL_PATH=/path/to/inderun swift build
INDERUN_LOCAL_PATH=/path/to/inderun swift test
swiftlint lint --strict
```

Unset or empty, `INDERUN_LOCAL_PATH` changes nothing and inderun resolves from its released tag.

Opt-in tests, skipped unless their variables are set:

- `INDERUN_NEURAL_SPEECH_MODEL_DIR`: a directory written by inderun's
  `tools/neural-speech/prepare_articulino_package.py`; runs `OnnxNeuralSpeechRealModelTests`.
- `INDERUN_SPEECH_BENCHMARK=1`: runs the speech latency benchmark (`OnnxSpeechBenchmarkTests`) and then requires
  `INDERUN_SPEECH_BENCHMARK_CORPUS` (path to inderun's `contracts/fixtures/speech/utterance-corpus.json`, not vendored
  here so the scenarios cannot drift) and `INDERUN_SPEECH_BENCHMARK_MODEL_DIR` (the model package directory).
  Optional: `INDERUN_SPEECH_BENCHMARK_OUT` (report directory), `INDERUN_SPEECH_BENCHMARK_MODEL_ID`,
  `INDERUN_SPEECH_BENCHMARK_SDK_VERSION`. The report format is described in inderun's
  `docs/verification/neural-speech.md`.

```sh
INDERUN_SPEECH_BENCHMARK=1 \
INDERUN_SPEECH_BENCHMARK_CORPUS=/path/to/inderun/contracts/fixtures/speech/utterance-corpus.json \
INDERUN_SPEECH_BENCHMARK_MODEL_DIR=/path/to/package \
swift test --filter OnnxSpeechBenchmarkTests
```

## SPI

`OnnxNeuralSpeechRuntime` uses `@_spi(IndeRunRuntimeSupport)` symbols of inderun's `IndeRunNeuralSpeech` module. SPI
carries no semver promise, so the inderun range in `Package.swift` stays `.upToNextMinor`, and it is bumped (with a
release of this package) whenever that SPI changes.

## License

MIT, see [LICENSE](LICENSE).
