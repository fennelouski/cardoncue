import Foundation

/// No protocol handler falls through to a network connection or the real Keychain.
private final class FixtureKeys: KeychainService {
    override func getAccessToken() throws -> String? { fatalError("unexpected credentials") }
}

private final class LocalProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        precondition(url.host == "fixture.invalid")
        precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
        precondition(request.value(forHTTPHeaderField: "Cookie") == nil)
        let result: String
        switch request.httpMethod {
        case "GET":
            precondition(url.absoluteString == "https://fixture.invalid/api/v1/networks/fixture/locations?limit=1000")
            precondition(request.httpBody == nil && request.httpBodyStream == nil)
            result = #"{"network":{"id":"fixture","name":"Fixture"},"locations":[]}"#
        case "POST":
            precondition(url.path == "/api/v1/scan-feedback" && url.query == nil)
            let body: Data
            if let stream = request.httpBodyStream {
                stream.open()
                defer { stream.close() }
                var bytes = [UInt8](repeating: 0, count: 4096)
                let size = stream.read(&bytes, maxLength: bytes.count)
                precondition(size > 0 && !stream.hasBytesAvailable)
                body = Data(bytes.prefix(size))
            } else {
                body = request.httpBody!
            }
            let object = try! JSONSerialization.jsonObject(with: body) as! [String: Any]
            precondition(Set(object.keys) == ["submission_id", "card_id", "worked", "barcode_type", "note"])
            precondition(object["worked"] as? Bool == false && object["barcode_type"] as? String == "code128")
            precondition(object["card_id"] as? String == object["submission_id"] as? String)
            precondition(object["note"] as? String == "Synthetic note")
            result = #"{"success":true}"#
        default: fatalError("unexpected request")
        }
        client!.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                                             headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client!.urlProtocol(self, didLoad: Data(result.utf8))
        client!.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@main struct PrivacyChecks {
    static func main() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [LocalProtocol.self]
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        let client = APIClient(baseURL: "https://fixture.invalid/api", keychainService: FixtureKeys(),
                               session: URLSession(configuration: configuration))
        let locations = try await client.getNetworkLocations(networkId: "fixture", limit: 1000)
        precondition(locations.locations.isEmpty)
        let id = UUID()
        let feedback = ScanFeedbackRequest(submission: id, type: .code128, worked: false, note: " Synthetic note ")
        let retry = ScanFeedbackRequest(submission: id, type: .code128, worked: false, note: " ")
        let fresh = ScanFeedbackRequest(submission: UUID(), type: .qr, worked: true, note: "")
        precondition(retry.note == nil && feedback.cardId == retry.cardId && fresh.cardId != feedback.cardId)
        let response = try await client.submitScanFeedback(feedback)
        precondition(response.success)
        print("PASS intercepted directory and explicit feedback requests, field allowlist and per-report retry identity")
    }
}
