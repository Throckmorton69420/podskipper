import Foundation
import SwiftData
import UIKit
import BackgroundTasks

/// Pass 93: the library opened and handed to everything that works on it, once per process, for whoever needs it
/// first.
///
/// His iPad's log, 22 Nov–14 Dec: iOS opened 268 processing windows; in 124 it had to start the app first, and in 112
/// of those nothing was done. The window's work ran at once, but the pipeline got its library only from the first
/// screen's `.task`, a moment later, so every step returned with nothing to work on and the window was reported to
/// iOS as a success. The first screen and the background handlers now wait for the same set-up.
///
/// A failure is not remembered: the next caller tries again (`LibraryStore` keeps the store untouched).
@MainActor
final class LaunchSetup {
    static let shared = LaunchSetup(open: { try await LibraryStore.shared.container() },
                                    services: { await AppServices.start(container: $0, settings: $1) })

    /// The app's one settings object: the screens and the background work read the same one.
    let settings = AppSettings()

    private let open: @MainActor () async throws -> ModelContainer
    private let services: @MainActor (ModelContainer, AppSettings) async -> Void
    private var running: Task<ModelContainer, Error>?
    private(set) var container: ModelContainer?
    /// How many times the services were started (tests: once, however many asked).
    private(set) var starts = 0
    /// What the last set-up took, for the window's record.
    private(set) var seconds: Double?

    init(open: @escaping @MainActor () async throws -> ModelContainer,
         services: @escaping @MainActor (ModelContainer, AppSettings) async -> Void) {
        self.open = open
        self.services = services
    }

    /// The library, with everything set up to work on it. Concurrent callers share one set-up; it is not cancelled
    /// with the caller, so a window that expires part-way leaves the next one a library that is ready.
    @discardableResult
    func ready() async throws -> ModelContainer {
        if let container { return container }
        if let running { return try await running.value }
        let task = Task { @MainActor () throws -> ModelContainer in
            let began = Date.now
            let opened = try await self.open()
            self.starts += 1
            await self.services(opened, self.settings)
            self.container = opened
            self.seconds = Date.now.timeIntervalSince(began)
            return opened
        }
        running = task
        defer { running = nil }
        return try await task.value
    }

    /// The same for background work: nil once ready, else why it isn't.
    func problem() async -> String? {
        do {
            try await ready()
            return nil
        } catch {
            return (error as? LibraryStore.OpenFailure)?.errorDescription ?? error.localizedDescription
        }
    }

    /// The first screen's own part of launching (`PodSkipperApp`), once per process: each Mac window is a scene, and
    /// iOS can reconnect a scene it discarded (Pass 89).
    static var screenDone = false
}

/// Pass 93: a background task told it is finished exactly once. Its work and its expiration can end in either order,
/// on different threads, and iOS wants one answer.
final class FinishOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var finish: ((Bool) -> Void)?

    init(_ finish: @escaping (Bool) -> Void) { self.finish = finish }

    /// Whether this call was the one that finished it.
    @discardableResult
    func callAsFunction(success: Bool) -> Bool {
        let now = lock.withLock { () -> ((Bool) -> Void)? in
            defer { finish = nil }
            return finish
        }
        now?(success)
        return now != nil
    }
}
