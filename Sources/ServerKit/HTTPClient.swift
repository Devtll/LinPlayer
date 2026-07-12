import Foundation
import CoreModels

/// 接受服务器信任（含自签证书）的 URLSession 委托。
/// 家用 Emby/Jellyfin 常用自签证书；此 App 仅连接用户自己添加的服务器，放宽证书校验。
private final class TrustAllDelegate: NSObject, URLSessionDelegate {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.performDefaultHandling, nil)
        }
    }
}

/// 轻量 HTTP 客户端，基于原生 URLSession + Codable（不引入 Alamofire）。
public struct HTTPClient: Sendable {
    public var baseURL: URL
    public var defaultHeaders: [String: String]
    private let session: URLSession

    /// 共享的、接受自签证书的会话。
    private static let trustingSession: URLSession = {
        URLSession(configuration: .default, delegate: TrustAllDelegate(), delegateQueue: nil)
    }()

    public init(baseURL: URL, defaultHeaders: [String: String] = [:], session: URLSession? = nil) {
        self.baseURL = baseURL
        self.defaultHeaders = defaultHeaders
        self.session = session ?? HTTPClient.trustingSession
    }

    public enum Method: String { case get = "GET", post = "POST", delete = "DELETE" }

    /// 发起请求并解码 JSON 响应。
    public func request<Response: Decodable>(
        _ method: Method = .get,
        path: String,
        query: [String: String] = [:],
        headers: [String: String] = [:],
        body: Data? = nil,
        as type: Response.Type = Response.self
    ) async throws -> Response {
        let data = try await requestData(method, path: path, query: query, headers: headers, body: body)
        do {
            return try JSONDecoder().decode(Response.self, from: data)
        } catch {
            throw ServerError.decoding(String(describing: error))
        }
    }

    /// 发起请求只关心成功与否（如进度上报）。
    @discardableResult
    public func requestData(
        _ method: Method = .get,
        path: String,
        query: [String: String] = [:],
        headers: [String: String] = [:],
        body: Data? = nil
    ) async throws -> Data {
        guard var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false) else {
            throw ServerError.invalidResponse
        }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw ServerError.invalidResponse }

        var req = URLRequest(url: url)
        req.httpMethod = method.rawValue
        req.httpBody = body
        for (k, v) in defaultHeaders { req.setValue(v, forHTTPHeaderField: k) }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if body != nil, req.value(forHTTPHeaderField: "Content-Type") == nil {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse else { throw ServerError.invalidResponse }
            switch http.statusCode {
            case 200...299: return data
            case 401, 403: throw ServerError.unauthorized
            case 404: throw ServerError.notFound
            default: throw ServerError.network("HTTP \(http.statusCode)")
            }
        } catch let error as ServerError {
            throw error
        } catch {
            throw ServerError.network(error.localizedDescription)
        }
    }
}
