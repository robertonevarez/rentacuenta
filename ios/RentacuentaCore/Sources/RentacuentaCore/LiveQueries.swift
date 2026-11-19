import Foundation

/// The running subscriptions of one screen. Each stream feeds its values to `onValue` on the main
/// actor until `cancel()`; a failure other than cancellation goes to `onError`.
@MainActor
final class LiveQueries {
  private var tasks: [Task<Void, Never>] = []

  var isRunning: Bool { !tasks.isEmpty }

  func add<T: Sendable>(
    _ stream: AsyncThrowingStream<T, Error>, onValue: @escaping @MainActor (T) -> Void,
    onError: @escaping @MainActor (Error) -> Void
  ) {
    tasks.append(
      Task {
        do {
          for try await value in stream { onValue(value) }
        } catch {
          if !(error is CancellationError) { onError(error) }
        }
      })
  }

  func cancel() {
    tasks.forEach { $0.cancel() }
    tasks = []
  }
}
