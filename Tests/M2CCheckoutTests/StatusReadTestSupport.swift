import Foundation
import XCTest
@testable import M2CCheckoutCore

func availableStatusReadSlots() -> Int {
    let limiter = StatusReadLimiter.shared
    var available = 0
    while available < 4, limiter.acquire() { available += 1 }
    for _ in 0..<available { limiter.release() }
    return available
}

func assertStatusReadsDrained(file: StaticString = #filePath, line: UInt = #line) async throws {
    // A canceled caller can finish before its underlying read releases the shared slot.
    // Wait for that release so the next test starts with the full four-slot budget.
    let deadline = Date().addingTimeInterval(5)
    var available = availableStatusReadSlots()
    while available < 4, Date() < deadline {
        try await Task.sleep(nanoseconds: 1_000_000)
        available = availableStatusReadSlots()
    }
    XCTAssertEqual(available, 4, "Status-read cleanup left only \(available)/4 slots available", file: file, line: line)
}

final class StatusReadTestGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var released = false

    func wait(entered: XCTestExpectation? = nil) async {
        await withCheckedContinuation { continuation in
            lock.lock()
            if released {
                lock.unlock()
                continuation.resume()
            } else {
                continuations.append(continuation)
                lock.unlock()
            }
            entered?.fulfill()
        }
    }

    func release() {
        lock.lock()
        released = true
        let waiting = continuations
        continuations.removeAll()
        lock.unlock()
        waiting.forEach { $0.resume() }
    }
}
