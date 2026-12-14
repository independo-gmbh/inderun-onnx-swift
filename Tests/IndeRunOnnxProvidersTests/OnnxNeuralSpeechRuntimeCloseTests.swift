// Exported from ios/IndeRun/Tests/IndeRunTests/NeuralSpeechRuntimeCloseTests.swift (inderun, #313):
// `close()` of the ONNX composed neural speech runtime. Mirrors `onnx neural speech runtime close` on
// Web (`onnx-runtime.test.ts`). The shared `SpeechRuntimeLifecycle` cases stay in inderun.
import Foundation
import XCTest
import IndeRunContracts
@testable import IndeRunCore
@testable import IndeRunNeuralSpeech
@testable import IndeRunOnnxProviders

final class OnnxNeuralSpeechRuntimeCloseTests: XCTestCase {
    private var directories: [URL] = []

    override func tearDown() {
        for directory in directories { try? FileManager.default.removeItem(at: directory) }
        directories = []
        super.tearDown()
    }

    func testOnnxCloseReleasesEveryCachedPipelineExecutorExactlyOnce() async throws {
        let created = ExecutorLog()
        let runtime = makeOnnxRuntime(created)
        _ = await runtime.availability(try makePackage(version: "1"))
        _ = await runtime.availability(try makePackage(version: "2"))
        _ = await runtime.availability(try makePackage(version: "2"))
        XCTAssertEqual(created.executors.count, 2)

        async let first: Void = runtime.close()
        async let second: Void = runtime.close()
        _ = await (first, second)
        await runtime.close()

        XCTAssertEqual(created.executors.map(\.closeCount), [1, 1])
    }

    func testOnnxCloseDropsTheCachedPipelines() async throws {
        let created = ExecutorLog()
        let runtime = makeOnnxRuntime(created)
        _ = await runtime.availability(try makePackage(version: "1"))
        _ = await runtime.availability(try makePackage(version: "2"))
        let cachedBefore = await runtime.cachedPipelineCount()
        XCTAssertEqual(cachedBefore, 2)

        await runtime.close()

        let cachedAfter = await runtime.cachedPipelineCount()
        XCTAssertEqual(cachedAfter, 0, "a closed runtime kept its pipelines alive")
    }

    func testOnnxAfterCloseEverythingReportsRuntimeClosedAndNothingIsCreated() async throws {
        let created = ExecutorLog()
        let runtime = makeOnnxRuntime(created)
        await runtime.close()
        let package = try makePackage(version: "1")
        let closed = NeuralSpeechAvailability(available: false, reason: "runtime closed")

        let availability = await runtime.availability(package)
        let prepared = await runtime.prepare(package)
        XCTAssertEqual(availability, closed)
        XCTAssertEqual(prepared, closed)
        XCTAssertEqual(runtime.normalizeText(package, text: "Es sind 3 Mai.", locale: "de-DE"), "Es sind 3 Mai.")
        let input = NeuralSpeechSynthesisInput(modelPackage: package, text: "Hallo.", locale: "de-DE", voiceId: "v")
        do {
            for try await _ in runtime.synthesize(input) {}
            XCTFail("expected runtime_closed")
        } catch let error as NeuralSpeechRuntimeError {
            XCTAssertEqual(error.kind, .unavailable)
            XCTAssertEqual(error.message, "runtime closed")
            XCTAssertEqual(error.code, "runtime_closed")
        }
        XCTAssertTrue(created.executors.isEmpty)
    }

    // MARK: - Helpers

    private func makeOnnxRuntime(_ log: ExecutorLog) -> OnnxNeuralSpeechRuntime {
        let runtime = OnnxNeuralSpeechRuntime()
        runtime.makeExecutor = { _ in log.make() }
        return runtime
    }

    private func makePackage(version: String) throws -> ModelPackage {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("voices"), withIntermediateDirectories: true)
        directories.append(directory)
        for file in ["text.onnx", "dit_step.onnx", "decoder.onnx", "config.json", "voices/v.safetensors"] {
            FileManager.default.createFile(atPath: directory.appendingPathComponent(file).path, contents: Data())
        }
        let json = """
        {"id":"close-fixture","version":"\(version)","format":"onnx","tasks":["text_to_speech"],
         "source":{"sourceType":"filesystem","ref":"\(directory.path)"},
         "speech":{"pipeline":"articulino","sampleRate":24000,"channels":1,
          "graphs":{"text":"text.onnx","dit_step":"dit_step.onnx","decoder":"decoder.onnx"},
          "frontend":{"kind":"grapheme","assets":{"config":"config.json"}},
          "voices":[{"id":"v","name":"V","locales":["de-DE"],"file":"voices/v.safetensors"}]}}
        """
        return try JSONDecoder().decode(ModelPackage.self, from: Data(json.utf8))
    }
}

private final class ExecutorLog: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [RecordingExecutor] = []
    var executors: [RecordingExecutor] { lock.withLock { all } }
    func make() -> RecordingExecutor {
        let executor = RecordingExecutor()
        lock.withLock { all.append(executor) }
        return executor
    }
}

/// Counts `close()`; `run` of `holdingRole` blocks until `release()`.
private final class RecordingExecutor: SpeechGraphExecutor, @unchecked Sendable {
    private let lock = NSLock()
    private let holdingRole: String?
    private var closes = 0
    private var held: CheckedContinuation<Void, Never>?
    private var heldWaiter: CheckedContinuation<Void, Never>?
    private var isHeld = false
    private var released = false

    init(holdingRole: String? = nil) {
        self.holdingRole = holdingRole
    }

    var closeCount: Int { lock.withLock { closes } }

    func load(graphs: [String: String]) async throws {}

    func run(role: String, inputs: [String: SpeechTensor]) async throws -> [String: SpeechTensor] {
        guard role == holdingRole else { return [:] }
        await withCheckedContinuation { continuation in
            let resumeNow = lock.withLock { () -> (Bool, CheckedContinuation<Void, Never>?) in
                isHeld = true
                let waiter = heldWaiter
                heldWaiter = nil
                if released { return (true, waiter) }
                held = continuation
                return (false, waiter)
            }
            resumeNow.1?.resume()
            if resumeNow.0 { continuation.resume() }
        }
        return [:]
    }

    func waitUntilHeld() async {
        await withCheckedContinuation { continuation in
            let ready = lock.withLock { () -> Bool in
                if isHeld { return true }
                heldWaiter = continuation
                return false
            }
            if ready { continuation.resume() }
        }
    }

    func release() {
        let continuation = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            released = true
            defer { held = nil }
            return held
        }
        continuation?.resume()
    }

    func close() async {
        lock.withLock { closes += 1 }
    }
}
