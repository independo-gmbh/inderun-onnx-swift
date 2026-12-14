// Exported from ios/IndeRun/Tests/IndeRunTests/IndeRunTests.swift (inderun, #313): the host service
// mocks the exported tests share (OnnxAppleProviderTests, OnnxNeuralSpeechRealModelTests).
import Foundation
import IndeRunContracts
import IndeRunCore

final class MockConnectivityService: ConnectivityService, @unchecked Sendable {
    var online: Bool = true
    func isOnline() async -> Bool { online }
}

final class MockClockService: ClockService, @unchecked Sendable {
    var currentTime: Int64 = 1000
    func now() -> Int64 {
        currentTime += 10
        return currentTime
    }
}

final class MockTelemetryService: TelemetryService, @unchecked Sendable {
    private let lock = NSRecursiveLock()
    private var _events: [TelemetryEvent] = []

    var events: [TelemetryEvent] {
        lock.lock()
        defer { lock.unlock() }
        return _events
    }

    func emit(event: TelemetryEvent) {
        lock.lock()
        defer { lock.unlock() }
        _events.append(event)
    }
}
