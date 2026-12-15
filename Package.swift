// swift-tools-version: 5.9
import Foundation
import PackageDescription

// The ONNX Runtime provider family of the IndeRun Swift SDK, kept out of the inderun root package
// so that an outage of its upstream (microsoft/onnxruntime-swift-package-manager) only breaks the
// apps that opt into ONNX (inderun ADR 026, independo-gmbh/inderun#313).

// Ranged rather than `exact:` so a consumer that also depends on `inderun`
// directly can unify the graph. `.upToNextMinor` rather than `from:` because
// `from:` on a 0.x means `<1.0.0` — it would let SwiftPM float across a minor
// (where an 0.x SDK's breaking changes live), onto an inderun this package
// was never built or tested against. Both operators exclude prereleases:
// tracking a `-dev.N` again requires going back to `exact:`.
//
// This package also uses `@_spi(IndeRunRuntimeSupport)` symbols of inderun's IndeRunNeuralSpeech
// module, which carry no semver promise: bump this range whenever that SPI changes.
//
// Local-artifact mode (for building against an unreleased SDK): with INDERUN_LOCAL_PATH set to an
// inderun checkout, IndeRun resolves from that directory instead. Unset or empty, this is the
// released dependency and nothing else changes.
let inderunDependency: Package.Dependency = {
    if let localPath = Context.environment["INDERUN_LOCAL_PATH"], !localPath.isEmpty {
        return .package(path: localPath)
    }
    return .package(url: "https://github.com/independo-gmbh/inderun.git", .upToNextMinor(from: "0.7.0"))
}()

// SwiftPM names a path dependency after its directory, not its manifest, so a checkout that is not
// called `inderun` (a git worktree, say) would not match `package: "IndeRun"`. Use the identity
// SwiftPM actually assigns.
let inderunPackage: String = {
    if let localPath = Context.environment["INDERUN_LOCAL_PATH"], !localPath.isEmpty {
        return URL(fileURLWithPath: localPath).standardizedFileURL.lastPathComponent
    }
    return "IndeRun"
}()

let package = Package(
    name: "IndeRunOnnx",
    // inderun's own floor; ONNX Runtime needs macOS 14 / iOS 16 as well.
    platforms: [
        .iOS(.v16),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "IndeRunOnnxProviders",
            targets: ["IndeRunOnnxProviders"]
        )
    ],
    dependencies: [
        inderunDependency,
        // ONNX Runtime C/Objective-C bindings.
        .package(url: "https://github.com/microsoft/onnxruntime-swift-package-manager", from: "1.24.2"),
        // Hugging Face tokenizer parsing, used by the default ONNX text runtime to tokenize model input.
        .package(url: "https://github.com/huggingface/swift-transformers", from: "1.3.3")
    ],
    targets: [
        .target(
            name: "IndeRunOnnxProviders",
            dependencies: [
                .product(name: "IndeRunCore", package: inderunPackage),
                .product(name: "IndeRunContracts", package: inderunPackage),
                .product(name: "IndeRunNeuralSpeech", package: inderunPackage),
                .product(name: "onnxruntime", package: "onnxruntime-swift-package-manager"),
                .product(name: "Tokenizers", package: "swift-transformers")
            ],
            path: "Sources/IndeRunOnnxProviders"
        ),
        .testTarget(
            name: "IndeRunOnnxProvidersTests",
            dependencies: [
                "IndeRunOnnxProviders",
                // The `IndeRun` facade (module IndeRunSwift), used by the provider tests that run
                // a request end to end.
                .product(name: "IndeRun", package: inderunPackage),
                .product(name: "IndeRunCore", package: inderunPackage),
                .product(name: "IndeRunContracts", package: inderunPackage),
                .product(name: "IndeRunNeuralSpeech", package: inderunPackage)
            ],
            path: "Tests/IndeRunOnnxProvidersTests"
        )
    ]
)
