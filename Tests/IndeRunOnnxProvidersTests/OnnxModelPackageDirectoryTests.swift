// Exported from ios/IndeRun/Tests/IndeRunTests/ModelPackageDirectoryTests.swift (inderun, #313): the
// test of the ONNX wrapper around `ModelPackageDirectory` (`LoadedSessionBox.resolveDirectory`).
import Foundation
import IndeRunContracts
import XCTest
@testable import IndeRunCore
@testable import IndeRunOnnxProviders

final class OnnxModelPackageDirectoryTests: XCTestCase {
    private func package(source: Source?, checksums: [String: String]? = nil) -> ModelPackage {
        ModelPackage(
            files: nil,
            format: .onnx,
            id: "test-model",
            integrity: checksums.map { Integrity(checksums: $0) },
            license: nil,
            limits: nil,
            runtime: nil,
            source: source,
            speech: nil,
            tasks: ["text_to_speech"],
            variant: nil,
            version: "1.0"
        )
    }

    func testTheOnnxWrapperNamesTheApplicationRuntimeForProgrammaticSources() {
        XCTAssertThrowsError(
            try LoadedSessionBox.resolveDirectory(package(source: Source(ref: nil, sourceType: .programmatic)))
        ) { error in
            let error = error as? OnnxRuntimeError
            XCTAssertEqual(error?.kind, .capability)
            XCTAssertEqual(
                error?.message,
                "model source unavailable: 'programmatic' sources require an application-supplied OnnxGenAiRuntime."
            )
        }
    }
}
