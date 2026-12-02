import Foundation

/// `BackendTransport` over the HTTP RPC API (`POST {API_URL}/rpc`, aws/PORTING.md "Wire protocol for clients").
///
/// - `mutation` is one POST.
/// - `subscribe` polls the same function: every `activeInterval` while the app is active, backing off to
///   `idleInterval` after `idleAfter` without a change, yielding only when the JSON value changed.
///   It finishes with `APIError.app` on an application error (`NO_AUTORIZADO` included) and with
///   `APIError.server` after `maxConsecutiveFailures` failed polls in a row (with backoff between them).
/// - `setActive(false)` pauses every poller (app in the background); `setActive(true)` resumes them at once.
public final class RPCTransport: BackendTransport, @unchecked Sendable {
  public struct Timing: Sendable {
    public var activeInterval: Duration
    public var idleInterval: Duration
    public var idleAfter: Duration
    public var maxConsecutiveFailures: Int
    public var maxFailureBackoff: Duration

    public init(
      activeInterval: Duration = .seconds(2),
      idleInterval: Duration = .seconds(10),
      idleAfter: Duration = .seconds(300),
      maxConsecutiveFailures: Int = 4,
      maxFailureBackoff: Duration = .seconds(30)
    ) {
      self.activeInterval = activeInterval
      self.idleInterval = idleInterval
      self.idleAfter = idleAfter
      self.maxConsecutiveFailures = maxConsecutiveFailures
      self.maxFailureBackoff = maxFailureBackoff
    }
  }

  public typealias Sleep = @Sendable (Duration) async throws -> Void

  private let endpoint: URL
  private let session: URLSession
  private let sleep: Sleep
  private let timing: Timing
  private let gate = ActivityGate()

  /// - Parameters:
  ///   - baseURL: the `API_URL` (stage URL); `/rpc` is appended.
  ///   - session: injectable for tests (a configuration with a `URLProtocol` stub).
  ///   - sleep: injectable clock for tests; the default is `Task.sleep`.
  public init(
    baseURL: URL,
    session: URLSession = .shared,
    timing: Timing = Timing(),
    sleep: @escaping Sleep = { try await Task.sleep(for: $0) }
  ) {
    self.endpoint = baseURL.appendingPathComponent("rpc")
    self.session = session
    self.timing = timing
    self.sleep = sleep
  }

  /// Pauses (`false`) or resumes (`true`) all polling. Call it from the scene phase. Mutations are never paused.
  public func setActive(_ active: Bool) {
    gate.setActive(active)
  }

  // MARK: - BackendTransport

  public func mutation<T: Decodable & Sendable>(_ name: String, args: WireArgs) async throws -> T {
    let value = try await call(name, args: args)
    return try Self.decode(T.self, from: value)
  }

  public func subscribe<T: Decodable & Sendable>(_ name: String, args: WireArgs) -> AsyncThrowingStream<T, Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        await self.poll(name, args: args, continuation: continuation)
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  // MARK: - Polling

  private func poll<T: Decodable & Sendable>(
    _ name: String, args: WireArgs, continuation: AsyncThrowingStream<T, Error>.Continuation
  ) async {
    var last: Data?
    var unchanged: Duration = .zero
    var failures = 0
    while !Task.isCancelled {
      if await gate.waitUntilActive() {
        // Back from the background: poll right away and start the idle clock over.
        unchanged = .zero
      }
      if Task.isCancelled { break }
      var delay = timing.activeInterval
      do {
        let value = try await call(name, args: args)
        failures = 0
        if value != last {
          last = value
          unchanged = .zero
          continuation.yield(try Self.decode(T.self, from: value))
        } else {
          unchanged += timing.activeInterval
        }
        if unchanged >= timing.idleAfter { delay = timing.idleInterval }
      } catch is CancellationError {
        break
      } catch let error as APIError {
        switch error {
        case .app, .decoding, .notConfigured:
          continuation.finish(throwing: error)
          return
        case .server:
          failures += 1
          if failures >= timing.maxConsecutiveFailures {
            continuation.finish(throwing: error)
            return
          }
          delay = min(timing.activeInterval * (1 << failures), timing.maxFailureBackoff)
        }
      } catch {
        continuation.finish(throwing: error)
        return
      }
      do {
        try await self.sleep(delay)
      } catch {
        break
      }
    }
    continuation.finish()
  }

  // MARK: - One call

  private struct RequestBody: Encodable {
    let path: String
    let args: [String: EncodableWire]
  }

  private struct EncodableWire: Encodable {
    let value: WireValue
    func encode(to encoder: Encoder) throws {
      var container = encoder.singleValueContainer()
      switch value {
      case .string(let s): try container.encode(s)
      case .number(let d): try container.encode(d)
      case .bool(let b): try container.encode(b)
      }
    }
  }

  /// POSTs one call and returns the canonical JSON bytes of `value` (keys sorted, so equal values compare equal).
  private func call(_ name: String, args: WireArgs) async throws -> Data {
    var request = URLRequest(url: endpoint)
    request.httpMethod = "POST"
    request.timeoutInterval = 30
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.httpBody = try JSONEncoder().encode(
      RequestBody(path: name, args: args.mapValues(EncodableWire.init(value:))))

    let data: Data
    let response: URLResponse
    do {
      (data, response) = try await session.data(for: request)
    } catch is CancellationError {
      throw CancellationError()
    } catch let error as URLError where error.code == .cancelled {
      throw CancellationError()
    } catch {
      throw APIError.server(message: error.localizedDescription)
    }
    guard let http = response as? HTTPURLResponse else {
      throw APIError.server(message: "Respuesta inválida")
    }
    let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    if http.statusCode == 200, let envelope {
      switch envelope["status"] as? String {
      case "success":
        guard let value = envelope["value"] else { return Data("null".utf8) }
        do {
          return try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])
        } catch {
          throw APIError.decoding(String(describing: error))
        }
      case "error":
        let message = envelope["errorMessage"] as? String ?? "Server Error"
        // errorData is the ConvexError payload; the app only throws string codes.
        if let code = envelope["errorData"] as? String { throw APIError.app(code: code) }
        throw APIError.server(message: message)
      default:
        throw APIError.server(message: "Respuesta inválida")
      }
    }
    let message = envelope?["errorMessage"] as? String ?? "HTTP \(http.statusCode)"
    throw APIError.server(message: message)
  }

  private static func decode<T: Decodable>(_ type: T.Type, from value: Data) throws -> T {
    do {
      return try JSONDecoder().decode(T.self, from: value)
    } catch {
      throw APIError.decoding(String(describing: error))
    }
  }
}

/// Lets pollers wait while the app is in the background.
private final class ActivityGate: @unchecked Sendable {
  private let lock = NSLock()
  private var active = true
  private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]

  func setActive(_ value: Bool) {
    let resumed: [CheckedContinuation<Void, Never>] = lock.withLock {
      active = value
      guard value else { return [] }
      let all = Array(waiters.values)
      waiters.removeAll()
      return all
    }
    for continuation in resumed { continuation.resume() }
  }

  /// Returns true when it had to wait (the app was inactive). Returns early when the task is cancelled.
  func waitUntilActive() async -> Bool {
    if lock.withLock({ active }) { return false }
    let id = UUID()
    await withTaskCancellationHandler {
      await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
        let resumeNow: Bool = lock.withLock {
          if active || Task.isCancelled { return true }
          waiters[id] = continuation
          return false
        }
        if resumeNow { continuation.resume() }
      }
    } onCancel: {
      let continuation = lock.withLock { waiters.removeValue(forKey: id) }
      continuation?.resume()
    }
    return true
  }
}
