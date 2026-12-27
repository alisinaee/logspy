import Foundation

/// Read-only `URLProtocol` that records HTTP(S) requests made through a
/// `URLSession` whose `protocolClasses` includes `LogSpyURLProtocol`.
public final class LogSpyURLProtocol: URLProtocol, @unchecked Sendable {
    private static let handledKey = "dev.logspy.swift.handled"
    private var dataTask: URLSessionDataTask?
    private var startedAt: Date = Date()
    private var responseData = Data()
    private var receivedResponse: URLResponse?

    public override class func canInit(with request: URLRequest) -> Bool {
        guard LogSpy.isEnabled else { return false }
        if URLProtocol.property(forKey: handledKey, in: request) != nil {
            return false
        }
        guard let scheme = request.url?.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    public override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    public override func startLoading() {
        startedAt = Date()
        guard let mutable = (request as NSURLRequest).mutableCopy() as? NSMutableURLRequest else {
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        URLProtocol.setProperty(true, forKey: Self.handledKey, in: mutable)
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
        dataTask = session.dataTask(with: mutable as URLRequest)
        dataTask?.resume()
    }

    public override func stopLoading() {
        dataTask?.cancel()
        dataTask = nil
    }
}

extension LogSpyURLProtocol: URLSessionDataDelegate {
    public func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        receivedResponse = response
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        responseData.append(data)
        client?.urlProtocol(self, didLoad: data)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let http = receivedResponse as? HTTPURLResponse
        let durationMs = Int(Date().timeIntervalSince(startedAt) * 1000)
        let method = request.httpMethod ?? "GET"
        let url = request.url?.absoluteString ?? ""
        let status = http?.statusCode ?? 0
        let msg = error?.localizedDescription
        LogSpy.recordNetwork(
            method: method,
            url: url,
            status: status,
            durationMs: durationMs,
            requestHeaders: request.allHTTPHeaderFields ?? [:],
            error: msg
        )
        if let error {
            client?.urlProtocol(self, didFailWithError: error)
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }
}
