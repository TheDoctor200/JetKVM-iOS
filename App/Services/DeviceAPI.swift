import Foundation

enum DeviceAPIError: LocalizedError {
  case invalidURL
  case unauthorized
  case notSetUp
  case badResponse(Int)
  case transport(String)

  var errorDescription: String? {
    switch self {
    case .invalidURL: return "The device address is not a valid URL."
    case .unauthorized: return "The device rejected the password."
    case .notSetUp: return "This JetKVM has not finished setup. Open it in a browser and set it up first."
    case .badResponse(let code): return "The device replied with HTTP \(code)."
    case .transport(let message): return message
    }
  }
}

/// REST client for a single JetKVM device: status, local-password login, and the
/// session cookie the WebRTC signaling socket needs.
///
/// The device sets an `authToken` cookie on `POST /auth/login-local` and checks it
/// on every protected route, including the signaling WebSocket. The cookie is held
/// per instance rather than in shared storage so devices never see each other's
/// tokens. Cloud devices instead reuse the shared cookie jar that the Google
/// sign-in web view populates.
final class DeviceAPI: NSObject, URLSessionDelegate, @unchecked Sendable {
  let device: KVMDevice

  private var session: URLSession!
  private var authCookie: HTTPCookie?

  init(device: KVMDevice) {
    self.device = device
    super.init()

    let configuration = URLSessionConfiguration.ephemeral
    configuration.timeoutIntervalForRequest = 10
    configuration.waitsForConnectivity = false
    if device.isCloud {
      configuration.httpCookieStorage = HTTPCookieStorage.shared
      configuration.httpShouldSetCookies = true
      configuration.httpCookieAcceptPolicy = .always
    } else {
      // Cookies are tracked manually; see `captureCookies`.
      configuration.httpCookieStorage = nil
      configuration.httpShouldSetCookies = false
    }
    session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
  }

  // MARK: - Endpoints

  func status() async throws -> DeviceStatus {
    let data = try await get("/device/status")
    return try JSONDecoder().decode(DeviceStatus.self, from: data)
  }

  /// True when the device answers a protected route with the cookies we currently hold.
  /// Devices in `noPassword` mode always answer yes.
  func isAuthorized() async -> Bool {
    do {
      _ = try await get("/device")
      return true
    } catch {
      return false
    }
  }

  func login(password: String) async throws {
    guard let url = url(for: "/auth/login-local") else { throw DeviceAPIError.invalidURL }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONSerialization.data(withJSONObject: ["password": password])

    let (_, response) = try await perform(request)
    guard let http = response as? HTTPURLResponse else { throw DeviceAPIError.badResponse(0) }
    switch http.statusCode {
    case 200...299: return
    case 401: throw DeviceAPIError.unauthorized
    case 400: throw DeviceAPIError.notSetUp
    default: throw DeviceAPIError.badResponse(http.statusCode)
    }
  }

  /// Signs in when the current credentials are not already accepted, then returns the
  /// `Cookie` header value for the signaling socket. Returns nil for devices in
  /// `noPassword` mode, which need no cookie at all.
  @discardableResult
  func authenticateIfNeeded(password: String?) async throws -> String? {
    if await isAuthorized() { return cookieHeader() }

    guard let password, !password.isEmpty else { throw DeviceAPIError.unauthorized }
    try await login(password: password)
    return cookieHeader()
  }

  /// `Cookie` header carrying the device's auth token, if we hold one.
  func cookieHeader() -> String? {
    if device.isCloud {
      return CloudAPI(provider: device.cloudProvider).cookieHeader()
    }
    guard let cookie = authCookie else { return nil }
    return "\(cookie.name)=\(cookie.value)"
  }

  // MARK: - Plumbing

  private func url(for path: String) -> URL? {
    guard let base = device.baseURL else { return nil }
    return URL(string: path, relativeTo: base)
  }

  private func get(_ path: String) async throws -> Data {
    guard let url = url(for: path) else { throw DeviceAPIError.invalidURL }
    let (data, response) = try await perform(URLRequest(url: url))
    guard let http = response as? HTTPURLResponse else { throw DeviceAPIError.badResponse(0) }
    guard (200...299).contains(http.statusCode) else {
      throw http.statusCode == 401 ? DeviceAPIError.unauthorized : DeviceAPIError.badResponse(http.statusCode)
    }
    return data
  }

  private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
    var request = request
    if let header = cookieHeader(), !device.isCloud {
      request.setValue(header, forHTTPHeaderField: "Cookie")
    }
    do {
      let (data, response) = try await session.data(for: request)
      captureCookies(from: response)
      return (data, response)
    } catch let error as URLError {
      throw DeviceAPIError.transport(error.localizedDescription)
    }
  }

  private func captureCookies(from response: URLResponse) {
    guard !device.isCloud,
          let http = response as? HTTPURLResponse,
          let url = http.url,
          let fields = http.allHeaderFields as? [String: String] else { return }
    let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
    if let token = cookies.first(where: { $0.name == "authToken" }) {
      authCookie = token.value.isEmpty ? nil : token
    }
  }

  // MARK: - URLSessionDelegate

  /// JetKVM's optional HTTPS mode ships a self-signed certificate, so the system
  /// trust evaluation always fails for it. Accept the certificate only for the exact
  /// host the user configured, and only for devices they explicitly marked as HTTPS.
  func urlSession(
    _ session: URLSession,
    didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
          let trust = challenge.protectionSpace.serverTrust,
          !device.isCloud,
          device.useTLS,
          challenge.protectionSpace.host == device.host.trimmingCharacters(in: .whitespacesAndNewlines)
    else {
      completionHandler(.performDefaultHandling, nil)
      return
    }
    completionHandler(.useCredential, URLCredential(trust: trust))
  }
}
