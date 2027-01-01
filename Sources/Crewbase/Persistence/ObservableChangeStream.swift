import Foundation
import Observation

@MainActor
final class ObservableChangeStream {
    private let observe: @MainActor () -> Void
    private var continuations: [UUID: AsyncStream<Void>.Continuation] = [:]
    private var isObserving = false

    init(observe: @escaping @MainActor () -> Void) {
        self.observe = observe
    }

    func stream() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        let id = UUID()
        continuations[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.removeContinuation(id)
            }
        }
        observeNextChange()
        return stream
    }

    private func observeNextChange() {
        guard !continuations.isEmpty, !isObserving else { return }
        isObserving = true
        withObservationTracking {
            observe()
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                isObserving = false
                continuations.values.forEach { $0.yield(()) }
                observeNextChange()
            }
        }
    }

    private func removeContinuation(_ id: UUID) {
        continuations.removeValue(forKey: id)
    }
}
