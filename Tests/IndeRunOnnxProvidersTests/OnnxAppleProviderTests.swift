// Exported from ios/IndeRun/Tests/IndeRunTests/IndeRunTests.swift (inderun, #313): the ONNX Runtime
// Apple provider tests of `IndeRunTests`. Uses MockConnectivityService, MockClockService and
// MockTelemetryService from TestSupport.swift.
import XCTest
import IndeRunContracts
@testable import IndeRunCore
@testable import IndeRunOnnxProviders
@testable import IndeRunSwift

final class OnnxAppleProviderTests: XCTestCase {
    private var connectivity: MockConnectivityService!
    private var clock: MockClockService!
    private var telemetry: MockTelemetryService!
    private var hostServices: HostServices!

    override func setUp() {
        super.setUp()
        connectivity = MockConnectivityService()
        clock = MockClockService()
        telemetry = MockTelemetryService()
        hostServices = HostServices(
            connectivity: connectivity,
            clock: clock,
            telemetry: telemetry
        )
    }

    private func makeOnnxModelPackage(sourceType: SourceType = .bundled) -> ModelPackage {
        ModelPackage(
            files: Files(config: nil, external: nil, filesRequired: ["model.onnx"], tokenizer: "tokenizer.json"),
            format: .onnx,
            id: "test-model",
            integrity: nil,
            license: nil,
            limits: nil,
            runtime: nil,
            source: Source(ref: "models/test-model", sourceType: sourceType),
            speech: nil,
            tasks: ["text_to_text"],
            variant: nil,
            version: "1.0"
        )
    }

    func testOnnxAppleDescriptor() {
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(modelPackage: makeOnnxModelPackage(), runtime: createFixtureOnnxRuntime())
        )
        let descriptor = provider.describe()

        XCTAssertEqual(descriptor.id, OnnxRuntimeAppleProvider.defaultId)
        XCTAssertEqual(descriptor.type, .local)
        XCTAssertEqual(descriptor.transport, .inProcess)
        XCTAssertTrue(descriptor.supports.run)
        XCTAssertFalse(descriptor.supports.streaming)
        XCTAssertEqual(descriptor.cancel, .soft)
        XCTAssertEqual(descriptor.tasks, ["text_to_text"])
        XCTAssertEqual(descriptor.privacy?.dataLeavesDevice, false)
    }

    func testOnnxAppleCapabilityCheckNeverLoadsTheModelAndReportsItCold() async {
        let runtime = CountingOnnxRuntime()
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(modelPackage: makeOnnxModelPackage(), runtime: runtime)
        )

        let capabilities = await provider.capabilities(host: HostServices(connectivity: MockConnectivityService()))

        XCTAssertEqual(runtime.loads, 0)
        XCTAssertTrue(capabilities.available)
        XCTAssertEqual(capabilities.taskCapabilities?.first?.readiness, .cold)
    }

    func testOnnxApplePrepareLoadsOnceAndThenReportsReady() async throws {
        let runtime = CountingOnnxRuntime()
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(modelPackage: makeOnnxModelPackage(), runtime: runtime)
        )
        let host = HostServices(connectivity: MockConnectivityService())
        let registry = ProviderRegistry()
        try registry.register(provider)
        let inderun = IndeRun(registry: registry, hostServices: host)

        let result = try await inderun.prepare().result()
        _ = try await inderun.run(request: TaskRequest(prompt: "Hi"))

        XCTAssertEqual(result.items.map(\.status), [.prepared])
        XCTAssertEqual(runtime.loads, 1)
        let capabilities = await provider.capabilities(host: host)
        XCTAssertNil(capabilities.taskCapabilities)
    }

    func testOnnxAppleCloseLeavesAnInjectedRuntimeOpen() async {
        let runtime = CountingOnnxRuntime()
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(modelPackage: makeOnnxModelPackage(), runtime: runtime)
        )

        await provider.close()
        await provider.close()

        XCTAssertEqual(runtime.closes, 0)
    }

    func testOnnxAppleCloseClosesARuntimeTheProviderOwns() async {
        let runtime = CountingOnnxRuntime()
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(modelPackage: makeOnnxModelPackage()),
            runtime: runtime,
            ownsRuntime: true
        )

        await provider.close()

        XCTAssertEqual(runtime.closes, 1)
    }

    func testOnnxAppleDefaultRuntimeClosesAndStaysUsable() async throws {
        // The default runtime: close drops nothing loaded yet and leaves the capability check working.
        let provider = OnnxRuntimeAppleProvider(options: OnnxProviderOptions(modelPackage: makeOnnxModelPackage()))
        let host = HostServices(connectivity: MockConnectivityService())
        let before = await provider.capabilities(host: host)

        await provider.close()
        await provider.close()

        let after = await provider.capabilities(host: host)
        XCTAssertEqual(after.available, before.available)
        XCTAssertEqual(after.reason, before.reason)
    }

    func testOnnxAppleRemembersAFailedLoadAndFallsBack() async throws {
        let runtime = CountingOnnxRuntime(loadResult: OnnxRuntimeAvailability(available: false, reason: "model corrupt"))
        let broken = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(id: "a_broken", modelPackage: makeOnnxModelPackage(), runtime: runtime)
        )
        let healthy = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(
                id: "b_healthy",
                modelPackage: makeOnnxModelPackage(),
                runtime: createFixtureOnnxRuntime()
            )
        )
        let host = HostServices(connectivity: MockConnectivityService())
        let registry = ProviderRegistry()
        try registry.register(broken)
        try registry.register(healthy)
        let inderun = IndeRun(registry: registry, hostServices: host)

        let first = try await inderun.run(request: TaskRequest(prompt: "Hi"))
        _ = try await inderun.run(request: TaskRequest(prompt: "Hi"))

        XCTAssertEqual(first.telemetry.providerUsed, "b_healthy")
        XCTAssertEqual(runtime.loads, 1)
        let capabilities = await broken.capabilities(host: host)
        XCTAssertFalse(capabilities.available)
        XCTAssertEqual(capabilities.reason, "model corrupt")
    }

    func testOnnxAppleCapabilitiesRejectsMalformedModelPackage() async {
        let modelPackage = ModelPackage(
            files: nil, format: .onnx, id: "", integrity: nil, license: nil, limits: nil,
            runtime: nil, source: nil, speech: nil, tasks: nil, variant: nil, version: nil
        )
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(modelPackage: modelPackage, runtime: createFixtureOnnxRuntime())
        )

        let capabilities = await provider.capabilities(host: hostServices)

        XCTAssertFalse(capabilities.available)
        XCTAssertTrue(capabilities.reason?.contains("model package malformed") ?? false)
    }

    func testOnnxAppleCapabilitiesRejectsDeferredSourceTypes() async {
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(
                modelPackage: makeOnnxModelPackage(sourceType: .registry),
                runtime: createFixtureOnnxRuntime()
            )
        )

        let capabilities = await provider.capabilities(host: hostServices)

        XCTAssertFalse(capabilities.available)
        XCTAssertTrue(capabilities.reason?.contains("registry") ?? false)
    }

    func testOnnxAppleCapabilitiesAcceptsFilesystemSource() async {
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(
                modelPackage: makeOnnxModelPackage(sourceType: .filesystem),
                runtime: createFixtureOnnxRuntime()
            )
        )

        let capabilities = await provider.capabilities(host: hostServices)

        XCTAssertTrue(capabilities.available)
    }

    func testOnnxAppleCapabilitiesRejectsUnsupportedTask() async {
        var modelPackage = makeOnnxModelPackage()
        modelPackage.tasks = ["image_to_text"]
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(modelPackage: modelPackage, runtime: createFixtureOnnxRuntime())
        )

        let capabilities = await provider.capabilities(host: hostServices)

        XCTAssertFalse(capabilities.available)
        XCTAssertTrue(capabilities.reason?.contains("unsupported task") ?? false)
    }

    func testOnnxAppleCheckedFilesRefusesCoreAIFormat() {
        var modelPackage = makeOnnxModelPackage()
        modelPackage.format = .coreai

        XCTAssertThrowsError(try LoadedSessionBox.checkedFiles(modelPackage)) { error in
            XCTAssertTrue((error as? OnnxRuntimeError)?.message.contains("unsupported model format") ?? false)
        }
    }

    func testOnnxAppleRunReturnsTaskResultFromFixture() async throws {
        let runtime = createFixtureOnnxRuntime(
            options: FixtureOnnxRuntimeOptions(respond: { input in
                OnnxGenerationOutput(text: "Bonjour, \(input.messages.last?.content ?? "")")
            })
        )
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(modelPackage: makeOnnxModelPackage(), runtime: runtime)
        )
        let request = TaskRequest(prompt: "world")

        let result = try await provider.run(
            request: request,
            context: RunContext(runId: "run_onnx_apple", hostServices: hostServices)
        )

        XCTAssertEqual(result.runId, "run_onnx_apple")
        XCTAssertEqual(result.output.text, "Bonjour, world")
        XCTAssertEqual(result.finishReason, .stop)
        XCTAssertEqual(result.telemetry.providerUsed, OnnxRuntimeAppleProvider.defaultId)
    }

    func testOnnxAppleRunThrowsCapabilityMismatchWhenUnavailable() async {
        let runtime = createFixtureOnnxRuntime(
            options: FixtureOnnxRuntimeOptions(availability: OnnxRuntimeAvailability(available: false, reason: "model files missing"))
        )
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(modelPackage: makeOnnxModelPackage(), runtime: runtime)
        )
        let request = TaskRequest(prompt: "Hello")

        do {
            _ = try await provider.run(request: request, context: RunContext(runId: "run_unavailable", hostServices: hostServices))
            XCTFail("Should have thrown CapabilityMismatch")
        } catch let err as IndeRunException {
            XCTAssertEqual(err.errorClass, .CapabilityMismatch)
            XCTAssertEqual(err.providerId, OnnxRuntimeAppleProvider.defaultId)
        } catch {
            XCTFail("Expected IndeRunException")
        }
    }

    func testOnnxAppleRunMapsRuntimeErrorKindsToErrorClasses() async {
        let cases: [(OnnxRuntimeErrorKind, IndeRunErrorClass)] = [
            (.capability, .CapabilityMismatch),
            (.unavailable, .Unavailable),
            (.timeout, .Timeout),
            (.internalFailure, .Internal)
        ]

        for (kind, expectedClass) in cases {
            let runtime = createFixtureOnnxRuntime(
                options: FixtureOnnxRuntimeOptions(failWith: OnnxRuntimeError(kind: kind, message: "runtime failure"))
            )
            let provider = OnnxRuntimeAppleProvider(
                options: OnnxProviderOptions(modelPackage: makeOnnxModelPackage(), runtime: runtime)
            )
            let request = TaskRequest(prompt: "Hello")

            do {
                _ = try await provider.run(request: request, context: RunContext(runId: "run_error", hostServices: hostServices))
                XCTFail("Should have thrown for kind \(kind)")
            } catch let err as IndeRunException {
                XCTAssertEqual(err.errorClass, expectedClass)
            } catch {
                XCTFail("Expected IndeRunException for kind \(kind)")
            }
        }
    }

    func testOnnxAppleRunThrowsRawCancellationErrorWithoutNormalizing() async {
        let runtime = createFixtureOnnxRuntime(options: FixtureOnnxRuntimeOptions(delay: .seconds(10)))
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(modelPackage: makeOnnxModelPackage(), runtime: runtime)
        )
        let request = TaskRequest(prompt: "Hello")

        let runTask = Task {
            try await provider.run(request: request, context: RunContext(runId: "run_cancel", hostServices: hostServices))
        }
        runTask.cancel()

        do {
            _ = try await runTask.value
            XCTFail("Should have thrown CancellationError")
        } catch is CancellationError {
            // expected: real Task cancellation propagates raw, matching OpenAIProvider/IndeRun.swift
        } catch {
            XCTFail("Expected raw CancellationError, got \(error)")
        }
    }

    func testOnnxAppleRunThrowsTimeoutWhenGenerationExceedsDeadline() async {
        let runtime = createFixtureOnnxRuntime(options: FixtureOnnxRuntimeOptions(delay: .seconds(10)))
        let provider = OnnxRuntimeAppleProvider(
            options: OnnxProviderOptions(modelPackage: makeOnnxModelPackage(), runtime: runtime, timeout: .milliseconds(50))
        )
        let request = TaskRequest(prompt: "Hello")

        do {
            _ = try await provider.run(request: request, context: RunContext(runId: "run_timeout", hostServices: hostServices))
            XCTFail("Should have thrown Timeout")
        } catch let err as IndeRunException {
            XCTAssertEqual(err.errorClass, .Timeout)
        } catch {
            XCTFail("Expected IndeRunException, got \(error)")
        }
    }
}

/// An ONNX runtime that counts model loads.
private final class CountingOnnxRuntime: OnnxGenAiRuntime, @unchecked Sendable {
    private let lock = NSLock()
    private var loadCount = 0
    private var closeCount = 0
    private let loadResult: OnnxRuntimeAvailability
    private let fixture = createFixtureOnnxRuntime()

    var loads: Int { lock.withLock { loadCount } }
    var closes: Int { lock.withLock { closeCount } }

    init(loadResult: OnnxRuntimeAvailability = OnnxRuntimeAvailability(available: true)) {
        self.loadResult = loadResult
    }

    func availability(_ modelPackage: ModelPackage) async -> OnnxRuntimeAvailability {
        OnnxRuntimeAvailability(available: true)
    }

    func prepare(_ modelPackage: ModelPackage) async -> OnnxRuntimeAvailability {
        lock.withLock { loadCount += 1 }
        return loadResult
    }

    func generate(_ input: OnnxGenerationInput) async throws -> OnnxGenerationOutput {
        try await fixture.generate(input)
    }

    func close() async {
        lock.withLock { closeCount += 1 }
    }
}
