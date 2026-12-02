import Foundation
import Testing

@testable import RentacuentaCore

/// Serves canned responses to every request of a session built with `StubServer.session()`.
final class StubProtocol: URLProtocol, @unchecked Sendable {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

  override func startLoading() {
    let (status, body, failure) = StubServer.respond(to: request)
    if let failure {
      client?.urlProtocol(self, didFailWithError: failure)
      return
    }
    let response = HTTPURLResponse(
      url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: body)
    client?.urlProtocolDidFinishLoading(self)
  }

  override func stopLoading() {}
}

/// Global state, so every suite using it is `.serialized`.
enum StubServer {
  struct Reply {
    var status = 200
    var body = ""
    var failure: URLError?
  }

  private static let lock = NSLock()
  nonisolated(unsafe) private static var replies: [Reply] = []
  nonisolated(unsafe) private static var requests: [(url: URL, body: Data)] = []

  /// Replies are served in order; the last one repeats.
  static func reset(_ replies: [Reply]) {
    lock.withLock {
      self.replies = replies
      requests = []
    }
  }

  static func success(_ valueJSON: String) -> Reply { Reply(body: #"{"status":"success","value":\#(valueJSON)}"#) }

  static func appError(_ code: String) -> Reply {
    Reply(body: #"{"status":"error","errorMessage":"\#(code)","errorData":"\#(code)"}"#)
  }

  static var requestCount: Int { lock.withLock { requests.count } }
  static var recorded: [(url: URL, body: Data)] { lock.withLock { requests } }

  static func respond(to request: URLRequest) -> (Int, Data, URLError?) {
    var body = request.httpBody ?? Data()
    if body.isEmpty, let stream = request.httpBodyStream {
      stream.open()
      defer { stream.close() }
      var buffer = [UInt8](repeating: 0, count: 4096)
      while stream.hasBytesAvailable {
        let count = stream.read(&buffer, maxLength: buffer.count)
        if count <= 0 { break }
        body.append(buffer, count: count)
      }
    }
    return lock.withLock {
      requests.append((request.url!, body))
      let index = min(requests.count - 1, replies.count - 1)
      let reply = replies[index]
      return (reply.status, Data(reply.body.utf8), reply.failure)
    }
  }

  static func session() -> URLSession {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.protocolClasses = [StubProtocol.self]
    return URLSession(configuration: configuration)
  }
}

/// Records the delays the poller asks for, and really waits a millisecond so loops never spin.
final class SleepRecorder: @unchecked Sendable {
  private let lock = NSLock()
  private var _delays: [Duration] = []
  var delays: [Duration] { lock.withLock { _delays } }

  var sleep: RPCTransport.Sleep {
    { [self] delay in
      lock.withLock { _delays.append(delay) }
      try await Task.sleep(for: .milliseconds(1))
    }
  }
}

private let base = URL(string: "https://api.example.com/prod")!

private func makeTransport(
  _ replies: [StubServer.Reply], timing: RPCTransport.Timing = .init(), recorder: SleepRecorder = SleepRecorder()
) -> RPCTransport {
  StubServer.reset(replies)
  return RPCTransport(baseURL: base, session: StubServer.session(), timing: timing, sleep: recorder.sleep)
}

private struct Counter: Decodable, Sendable, Equatable {
  let n: Double
}

@Suite(.serialized) struct RPCMutationTests {
  @Test func successDecodesAndPostsToRPC() async throws {
    let transport = makeTransport([StubServer.success(#"{"n":3.0}"#)])
    let result: Counter = try await transport.mutation(
      "units:create", args: ["sessionToken": .string("tok"), "rentCentavos": .number(1_250_000), "ok": .bool(true)])
    #expect(result == Counter(n: 3))
    let call = try #require(StubServer.recorded.first)
    #expect(call.url.absoluteString == "https://api.example.com/prod/rpc")
    let json = try #require(try JSONSerialization.jsonObject(with: call.body) as? [String: Any])
    #expect(json["path"] as? String == "units:create")
    let args = try #require(json["args"] as? [String: Any])
    #expect(args["sessionToken"] as? String == "tok")
    #expect(args["rentCentavos"] as? Double == 1_250_000)
    #expect(args["ok"] as? Bool == true)
  }

  @Test func nullValueDecodesAsWireNull() async throws {
    let transport = makeTransport([StubServer.success("null")])
    let result: WireNull? = try await transport.mutation("auth:logOut", args: [:])
    _ = result
    #expect(StubServer.requestCount == 1)
  }

  @Test func appErrorBecomesAPIError() async throws {
    let transport = makeTransport([StubServer.appError("NO_AUTORIZADO")])
    do {
      let _: Counter = try await transport.mutation("units:create", args: [:])
      Issue.record("expected an error")
    } catch {
      #expect(error as? APIError == .app(code: "NO_AUTORIZADO"))
      #expect(error.isUnauthorized)
    }
  }

  @Test func serverAndTransportErrors() async throws {
    let serverError = makeTransport([.init(status: 500, body: #"{"status":"error","errorMessage":"Server Error"}"#)])
    do {
      let _: Counter = try await serverError.mutation("x:y", args: [:])
      Issue.record("expected an error")
    } catch {
      #expect(error as? APIError == .server(message: "Server Error"))
    }

    let offline = makeTransport([.init(failure: URLError(.notConnectedToInternet))])
    do {
      let _: Counter = try await offline.mutation("x:y", args: [:])
      Issue.record("expected an error")
    } catch {
      guard case .server = error as? APIError else {
        Issue.record("expected APIError.server, got \(error)")
        return
      }
    }
  }

  @Test func undecodableValueIsADecodingError() async throws {
    let transport = makeTransport([StubServer.success(#""text""#)])
    do {
      let _: Counter = try await transport.mutation("x:y", args: [:])
      Issue.record("expected an error")
    } catch {
      guard case .decoding = error as? APIError else {
        Issue.record("expected APIError.decoding, got \(error)")
        return
      }
    }
  }
}

@Suite(.serialized) struct RPCPollingTests {
  private func collect(_ count: Int, from stream: AsyncThrowingStream<Counter, Error>) async throws -> [Counter] {
    var values: [Counter] = []
    for try await value in stream {
      values.append(value)
      if values.count == count { break }
    }
    return values
  }

  @Test func yieldsOnlyWhenTheValueChanges() async throws {
    // Same value three times (with a different key order), then a new one.
    let transport = makeTransport([
      StubServer.success(#"{"n":1,"m":2}"#),
      StubServer.success(#"{"m":2,"n":1}"#),
      StubServer.success(#"{"n":1,"m":2}"#),
      StubServer.success(#"{"n":2,"m":2}"#),
    ])
    let values = try await collect(2, from: transport.subscribe("charges:listForTenant", args: [:]))
    #expect(values == [Counter(n: 1), Counter(n: 2)])
    #expect(StubServer.requestCount == 4)
  }

  @Test func noAutorizadoEndsTheStream() async throws {
    let transport = makeTransport([StubServer.success(#"{"n":1}"#), StubServer.appError("NO_AUTORIZADO")])
    let stream: AsyncThrowingStream<Counter, Error> = transport.subscribe("auth:me", args: [:])
    var values: [Counter] = []
    var thrown: Error?
    do {
      for try await value in stream { values.append(value) }
    } catch {
      thrown = error
    }
    #expect(values == [Counter(n: 1)])
    #expect(thrown as? APIError == .app(code: "NO_AUTORIZADO"))
  }

  @Test func otherAppErrorsMapToTheirCode() async throws {
    let transport = makeTransport([StubServer.appError("NO_ENCONTRADO")])
    let stream: AsyncThrowingStream<Counter, Error> = transport.subscribe("charges:get", args: [:])
    var thrown: Error?
    do {
      for try await _ in stream {}
    } catch {
      thrown = error
    }
    #expect(thrown as? APIError == .app(code: "NO_ENCONTRADO"))
  }

  @Test func backsOffAfterFiveMinutesUnchanged() async throws {
    let recorder = SleepRecorder()
    let timing = RPCTransport.Timing(activeInterval: .seconds(2), idleInterval: .seconds(10), idleAfter: .seconds(6))
    let transport = makeTransport([StubServer.success(#"{"n":1}"#)], timing: timing, recorder: recorder)
    let stream: AsyncThrowingStream<Counter, Error> = transport.subscribe("auth:me", args: [:])
    let task = Task { for try await _ in stream {} }
    while recorder.delays.count < 6 { try await Task.sleep(for: .milliseconds(2)) }
    task.cancel()
    #expect(Array(recorder.delays.prefix(5)) == [.seconds(2), .seconds(2), .seconds(2), .seconds(10), .seconds(10)])
  }

  @Test func retriesServerErrorsWithBackoffThenFails() async throws {
    let recorder = SleepRecorder()
    let transport = makeTransport(
      [.init(status: 500, body: #"{"status":"error","errorMessage":"Server Error"}"#)], recorder: recorder)
    let stream: AsyncThrowingStream<Counter, Error> = transport.subscribe("auth:me", args: [:])
    var thrown: Error?
    do {
      for try await _ in stream {}
    } catch {
      thrown = error
    }
    #expect(thrown as? APIError == .server(message: "Server Error"))
    #expect(recorder.delays == [.seconds(4), .seconds(8), .seconds(16)])
    #expect(StubServer.requestCount == 4)
  }

  @Test func recoversFromATransientFailure() async throws {
    let transport = makeTransport([
      .init(status: 500, body: "{}"),
      StubServer.success(#"{"n":7}"#),
    ])
    let values = try await collect(1, from: transport.subscribe("auth:me", args: [:]))
    #expect(values == [Counter(n: 7)])
  }

  @Test func pausesInTheBackgroundAndResumes() async throws {
    let transport = makeTransport([StubServer.success(#"{"n":1}"#)])
    transport.setActive(false)
    let stream: AsyncThrowingStream<Counter, Error> = transport.subscribe("auth:me", args: [:])
    let task = Task { try await collect(1, from: stream) }
    try await Task.sleep(for: .milliseconds(100))
    #expect(StubServer.requestCount == 0)
    transport.setActive(true)
    let values = try await task.value
    #expect(values == [Counter(n: 1)])
  }
}
