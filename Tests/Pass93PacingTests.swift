import XCTest
@testable import PodSkipper

/// Pass 93, B4: a long background read stays under iOS's limit of 80% of a core over any minute.
final class Pass93PacingTests: XCTestCase {
    /// The busiest minute of a read whose every step uses `cpu` CPU-seconds in `wall`, resting as the app does, while an
    /// episode plays (8% of a core).
    private func busiestMinute(cpu: Double, wall: Double) -> Double {
        let period = wall + ReaderPacing.restSeconds(cpu: cpu, wall: wall, paced: true)
        var most = 0.0
        for start in stride(from: 0, to: period, by: period / 400) {
            var used = 0.0, at = start
            while at < start + 60 - 1e-6 {
                let phase = at.truncatingRemainder(dividingBy: period)
                let working = phase < wall - 1e-9
                let span = max(1e-6, min((working ? wall : period) - phase, start + 60 - at))
                if working { used += span * cpu / wall }
                at += span
            }
            most = max(most, used / 60 + 0.08)
        }
        return most
    }

    func testABackgroundReadStaysUnderTheCPULimit() {
        for (cpu, wall) in [(1.2, 0.3), (4, 1), (16, 4), (24, 6), (32, 8), (40, 10), (40, 20)] {
            XCTAssertLessThan(busiestMinute(cpu: cpu, wall: wall), 0.8, "\(cpu) CPU-seconds in \(wall) s")
        }
    }

    func testOnScreenOrOnTheNeuralEngineItNeverWaits() {
        XCTAssertEqual(ReaderPacing.restSeconds(cpu: 24, wall: 6, paced: false), 0)
        XCTAssertEqual(ReaderPacing.restSeconds(cpu: 0.003, wall: 0.6, paced: true), 0)
    }

    /// Pass 98: a read at full speed on screen, then the app is left. Counted together, no three minutes hold 90 CPU-seconds
    /// (a step already running when he leaves can't be taken back).
    func testTheBurstBeforeLeavingTheAppCounts() {
        for (burst, step, wall) in [(0.0, 4.0, 1.5), (30, 4, 1.5), (60, 4, 1.5), (75, 4, 1.5), (0, 24, 6), (60, 24, 6), (30, 12, 3)] {
            var marks = [ReaderPacing.Mark(at: 0, cpu: 0)], at = burst / 3, cpu = burst   // three cores
            marks.append(.init(at: at, cpu: cpu))
            while cpu < 1_600 {
                at += wall; cpu += step
                let now = ReaderPacing.Mark(at: at, cpu: cpu)
                marks.append(now)
                at += max(ReaderPacing.restSeconds(cpu: step, wall: wall, paced: true),
                          min(ReaderPacing.span, ReaderPacing.restToFit(marks, now: now, next: step)))
                marks.append(.init(at: at, cpu: cpu))
            }
            /// CPU-seconds used by `time`, between marks as well.
            func used(by time: Double) -> Double {
                guard let after = marks.firstIndex(where: { $0.at >= time }), after > 0 else { return 0 }
                let (a, b) = (marks[after - 1], marks[after])
                return b.at > a.at ? a.cpu + (time - a.at) / (b.at - a.at) * (b.cpu - a.cpu) : b.cpu
            }
            let most = marks.map { $0.cpu - used(by: $0.at - ReaderPacing.span) }.max() ?? 0
            XCTAssertLessThan(most, 90, "burst \(burst), steps of \(step)")
            // It still gets on with the read: 1,600 CPU-seconds, at two fifths of a core where the steps are small.
            XCTAssertLessThan(at, 1_600 / 0.4 * (step > 10 ? 1.3 : 1.05) + 200, "burst \(burst), steps of \(step)")
        }
    }

    func testARestEndsWhenTheAppIsOpenedOrTheReadIsStopped() {
        var asked = 0
        let started = Date()
        ReaderPacing.wait(120) { asked += 1; return asked < 3 }
        XCTAssertLessThan(Date().timeIntervalSince(started), 5)
        ReaderPacing.wait(0.05) { true }
        XCTAssertLessThan(Date().timeIntervalSince(started), 10)
    }
}
