//
//  StubURLProtocol.swift
//  LDrawTestSupport
//
//  A URL protocol that answers requests without a network.
//
//  Created by Sergey Slobodenyuk on 2026-10-26.
//

import Foundation

/// Answers requests with what `answer(with:)` gives, and keeps the requests.
/// A stub answers only the sessions made with its `configuration()`, so tests
/// that each have their own can run at the same time.
public final class URLStub: @unchecked Sendable {

    public struct Reply {
        public var status: Int
        public var headers: [String: String]
        public var body: Data

        public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
            self.status = status
            self.headers = headers
            self.body = body
        }
    }

    fileprivate let identifier = UUID().uuidString
    private let lock = NSLock()
    private var handler: ((URLRequest) -> Reply)?
    private var seen: [URLRequest] = []

    public init() {}

    /// Sets how to answer, and forgets the requests so far.
    public func answer(with handler: @escaping (URLRequest) -> Reply) {
        lock.lock(); defer { lock.unlock() }
        self.handler = handler
        seen = []
    }

    public var requests: [URLRequest] {
        lock.lock(); defer { lock.unlock() }
        return seen
    }

    /// A configuration whose sessions this stub answers.
    public func configuration() -> URLSessionConfiguration {
        StubURLProtocol.register(self)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        configuration.httpAdditionalHeaders = [StubURLProtocol.stubHeader: identifier]
        return configuration
    }

    fileprivate func reply(to request: URLRequest) -> Reply {
        lock.lock()
        seen.append(request)
        let handler = self.handler
        lock.unlock()
        return handler?(request) ?? Reply(status: 500)
    }
}

/// Finds a request's stub by the header its session adds, and gives it the
/// stub's reply.
final class StubURLProtocol: URLProtocol {

    static let stubHeader = "X-URL-Stub"

    private static let lock = NSLock()
    nonisolated(unsafe) private static let stubs = NSMapTable<NSString, URLStub>.strongToWeakObjects()

    static func register(_ stub: URLStub) {
        lock.lock(); defer { lock.unlock() }
        stubs.setObject(stub, forKey: stub.identifier as NSString)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let identifier = request.value(forHTTPHeaderField: Self.stubHeader) ?? ""
        Self.lock.lock()
        let stub = Self.stubs.object(forKey: identifier as NSString)
        Self.lock.unlock()

        // The stub keeps the request as the code under test made it.
        var made = request
        made.setValue(nil, forHTTPHeaderField: Self.stubHeader)
        let reply = stub?.reply(to: made) ?? URLStub.Reply(status: 500)
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status,
                                       httpVersion: "HTTP/1.1", headerFields: reply.headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
