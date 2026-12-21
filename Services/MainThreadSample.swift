import Foundation
import Darwin

/// Pass 93, A5: where the main thread is right now, read from another thread, so a stall's line in the log says what the
/// screen was waiting for. (His 5–14 Dec export held 14 real stalls on Compare Models and not one hang report from iOS.)
///
/// The main thread is stopped for the few microseconds it takes to copy its return addresses. While it is stopped nothing
/// here may allocate, log or take a lock: the main thread could be holding the one needed. Names are looked up after it
/// runs again. The app's own frames read as `PodSkipper+offset`, which `atos` turns into lines with that build's symbols.
final class MainThreadSample: @unchecked Sendable {
    private static let depth = 48
    private let thread: thread_t
    private let stackTop: UInt
    private let stackBottom: UInt
    private let frames = UnsafeMutablePointer<UInt>.allocate(capacity: depth)

    /// Made on the main thread.
    init?() {
        guard pthread_main_np() == 1 else { return nil }
        let me = pthread_self()
        thread = pthread_mach_thread_np(me)
        stackTop = UInt(bitPattern: pthread_get_stackaddr_np(me))
        stackBottom = stackTop - UInt(pthread_get_stacksize_np(me))
        // Once here, with nothing stopped, so whatever Swift sets up on first use is there before a real reading.
        _ = copyAddresses()
    }

    deinit { frames.deallocate() }

    /// The innermost frames, outermost last. Nil when called on the main thread or when it can't be read.
    func read() -> [UInt]? {
        guard pthread_main_np() == 0, thread_suspend(thread) == KERN_SUCCESS else { return nil }
        let count = copyAddresses()   // Allocates nothing.
        thread_resume(thread)
        guard count > 0 else { return nil }
        return Array(UnsafeBufferPointer(start: frames, count: count))
    }

    /// Follows the frame pointers up the main thread's stack into `frames`.
    private func copyAddresses() -> Int {
        #if arch(arm64)
        var state = arm_thread_state64_t()
        var size = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let got = withUnsafeMutablePointer(to: &state) {
            $0.withMemoryRebound(to: natural_t.self, capacity: Int(size)) { thread_get_state(thread, ARM_THREAD_STATE64, $0, &size) }
        }
        guard got == KERN_SUCCESS else { return 0 }
        frames[0] = UInt(state.__pc)
        var count = 1
        var fp = UInt(state.__fp)
        while count < Self.depth, fp >= stackBottom, fp &+ 16 <= stackTop, fp & 0xF == 0,
              let record = UnsafePointer<UInt>(bitPattern: fp) {
            let next = record[0], back = record[1] & 0x0000_007F_FFFF_FFFF
            if back == 0 { break }
            frames[count] = back
            count += 1
            guard next > fp else { break }
            fp = next
        }
        return count
        #else
        return 0
        #endif
    }

    /// "libsystem_kernel mach_msg2_trap · QuartzCore+1234 · PodSkipper+5678": the first frames, then the app's own.
    static func words(_ frames: [UInt], limit: Int = 10) -> String {
        var out: [String] = [], own = 0
        for (index, address) in frames.enumerated() {
            var info = Dl_info()
            guard dladdr(UnsafeRawPointer(bitPattern: address), &info) != 0, let path = info.dli_fname, let base = info.dli_fbase else { continue }
            let image = String(cString: path).split(separator: "/").last.map(String.init) ?? "?"
            let mine = image == ProcessInfo.processInfo.processName || image.hasPrefix("PodSkipper")
            guard index < 4 || mine, out.count < limit else { continue }
            if mine { own += 1 }
            let offset = address - UInt(bitPattern: base)
            if !mine, let symbol = info.dli_sname { out.append(image + " " + String(cString: symbol).prefix(60)) }
            else { out.append("\(image)+\(offset)") }
        }
        return out.joined(separator: " · ")
    }
}
