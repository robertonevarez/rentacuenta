import Combine
import ConvexMobile
import Foundation
import RentacuentaCore

/// Adapts ConvexMobile to the `ConvexTransport` protocol from RentacuentaCore.
final class ConvexMobileTransport: ConvexTransport, @unchecked Sendable {
  private let client: ConvexClient

  init(deploymentUrl: String) {
    client = ConvexClient(deploymentUrl: deploymentUrl)
  }

  private static func encode(_ args: WireArgs) -> [String: ConvexEncodable?] {
    args.mapValues { value -> ConvexEncodable? in
      switch value {
      case .string(let s): return s
      case .number(let d): return d
      case .bool(let b): return b
      }
    }
  }

  static func map(_ error: Error) -> Error {
    if let error = error as? ClientError {
      switch error {
      case .ConvexError(let data):
        let code = (try? JSONDecoder().decode(String.self, from: Data(data.utf8))) ?? data
        return APIError.app(code: code)
      case .ServerError(let msg), .InternalError(let msg):
        return APIError.server(message: msg)
      }
    }
    if error is DecodingError { return APIError.decoding(String(describing: error)) }
    return error
  }

  func mutation<T: Decodable & Sendable>(_ name: String, args: WireArgs) async throws -> T {
    do {
      return try await client.mutation(name, with: Self.encode(args))
    } catch {
      throw Self.map(error)
    }
  }

  func subscribe<T: Decodable & Sendable>(_ name: String, args: WireArgs) -> AsyncThrowingStream<T, Error> {
    let publisher = client.subscribe(to: name, with: Self.encode(args), yielding: T.self)
    return AsyncThrowingStream { continuation in
      let cancellable = publisher.sink(
        receiveCompletion: { completion in
          if case .failure(let error) = completion {
            continuation.finish(throwing: Self.map(error))
          } else {
            continuation.finish()
          }
        },
        receiveValue: { continuation.yield($0) })
      let box = CancellableBox(cancellable)
      continuation.onTermination = { _ in box.cancel() }
    }
  }
}

private final class CancellableBox: @unchecked Sendable {
  private let cancellable: AnyCancellable
  init(_ cancellable: AnyCancellable) { self.cancellable = cancellable }
  func cancel() { cancellable.cancel() }
}
