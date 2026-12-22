import XCTest
@testable import PodSkipper

/// Pass 93, B3: leaving the app frees the covers and the Readers, which a suspended app could never do later.
@MainActor
final class Pass93AwayMemoryTests: XCTestCase {
    /// What iOS counts against the app, in MB.
    private func footprint() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }

    func testLeavingFreesTheReaders() throws {
        guard !SentenceTagger.weightURLs.isEmpty else { throw XCTSkip("no reader in this build") }
        let cache = ReaderCache()
        let before = footprint()
        autoreleasepool { _ = cache.readers { SentenceTagger.weightURLs.compactMap { SentenceTagger(url: $0) } } }
        let held = footprint()
        AwayMemory.release(working: false, readers: cache)
        let after = footprint()
        print(String(format: "AWAY-MEMORY readers: %.0f MB before, %.0f held, %.0f after leaving", before, held, after))
        XCTAssertFalse(cache.isHolding)
        // Not by how much: the weights are mapped files, and what of them counts depends on what ran before.
        XCTAssertLessThan(after, held)
    }

    func testAJobStillRunningKeepsItsReaders() {
        let cache = ReaderCache()
        _ = cache.readers { [] }
        AwayMemory.release(working: true, readers: cache)
        XCTAssertTrue(cache.isHolding)
        AwayMemory.release(working: false, readers: cache)
        XCTAssertFalse(cache.isHolding)
    }

    func testLeavingFreesTheCoversAndTheyComeBack() async throws {
        let cover = FileManager.default.temporaryDirectory.appending(path: "pass93-cover-\(UUID().uuidString).png")
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let png = UIGraphicsImageRenderer(size: CGSize(width: 600, height: 600), format: format).pngData { context in
            for i in 0..<60 { UIColor(hue: CGFloat(i) / 60, saturation: 1, brightness: 1, alpha: 1).setFill(); context.fill(CGRect(x: i * 10, y: 0, width: 10, height: 600)) }
        }
        try png.write(to: cover)
        defer { try? FileManager.default.removeItem(at: cover) }
        let address = cover.absoluteString
        let pictures = ImageCache.shared
        let first = await pictures.load(address, size: 200)
        XCTAssertNotNil(first)
        XCTAssertNotNil(pictures.cached(address, size: 200))
        AwayMemory.release(working: false, readers: ReaderCache())
        XCTAssertNil(pictures.cached(address, size: 200), "held while suspended")
        let again = await pictures.load(address, size: 200)
        XCTAssertNotNil(again, "back on return")
    }
}
