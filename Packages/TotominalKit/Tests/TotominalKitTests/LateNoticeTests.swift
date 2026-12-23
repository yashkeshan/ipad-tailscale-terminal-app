import Observation
import Testing
@testable import TotominalKit

@MainActor
@Observable
private final class Sample {
    private let _$observationRegistrar = LateNotice()
    var number = 0
    var list: [Int] = []
}

/// What a view would draw if it redrew the moment it heard of a change.
@MainActor
private final class Eager {
    private(set) var drawn = 0
    private(set) var times = 0
    private let read: @MainActor () -> Int

    init(_ read: @escaping @MainActor () -> Int) {
        self.read = read
        draw()
    }

    private func draw() {
        times += 1
        drawn = withObservationTracking { read() } onChange: { [weak self] in
            MainActor.assumeIsolated { self?.draw() }
        }
    }
}

@MainActor
@Suite struct LateNoticeTests {
    @Test func whoeverRedrawsAtOnceSeesTheNewValue() {
        let sample = Sample()
        let view = Eager { sample.number }
        sample.number = 7
        #expect(view.drawn == 7)
        sample.number += 1
        #expect(view.drawn == 8)
        #expect(view.times == 3, "one redraw for each change")
    }

    @Test func aChangeInPlaceIsSeenToo() {
        let sample = Sample()
        let view = Eager { sample.list.count }
        sample.list.append(1)
        #expect(view.drawn == 1)
        sample.list.append(contentsOf: [2, 3])
        #expect(view.drawn == 3)
    }

    @Test func otherPropertiesDontCauseARedraw() {
        let sample = Sample()
        let view = Eager { sample.number }
        sample.list.append(1)
        #expect(view.times == 1)
    }

    @Test func theSessionTellsAfterItsStateHasChanged() {
        let controller = SessionController(historyKey: "practice", history: HistoryStore()) { _ in
            PracticeTransport()
        }
        let view = Eager { controller.state.isActive ? 1 : 0 }
        controller.connect()
        #expect(view.drawn == 1)
        controller.disconnect()
    }
}
