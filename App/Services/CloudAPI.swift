import Foundation
import WebKit

enum CloudAPIError: LocalizedError {
  case notSignedIn
  case invalidURL
  case badResponse(Int)
  case transport(String)

  var errorDescription: String? {
    switch self {
    case .notSignedIn: return "Sign in to your JetKVM cloud account first."
    case .invalidURL: return "That cloud address is not a valid URL."
    case .badResponse(let code): return "The cloud replied with HTTP \(code)."
    case .transport(let message): return message
    }
  }
}

/// Client for a JetKVM cloud backend.
///
/// Sign-in is an OIDC flow the backend drives: the app posts to `/oidc/google`,
/// the backend redirects through Google and finally sets a `session` cookie on the
/// **API** host. That cookie — not anything on the web app's host — is what
/// authorises `GET /devices` and the signaling socket.
final class CloudAPI: @unchecked Sendable {
  let provider: CloudProvider

  /// Cookie names the backend's `cookie-session` middleware sets.
  private static let sessionCookieNames: Set<String> = ["session", "session.sig"]

  init(provider: CloudProvider) {
    self.provider = provider
  }

  
  // MARK: - Cookie Persistence

  static func persistCookies() {
    guard let cookies = HTTPCookieStorage.shared.cookies else { return }
    let sessionCookies = cookies.filter { sessionCookieNames.contains($0.name) }
    if let data = try? NSKeyedArchiver.archivedData(withRootObject: sessionCookies, requiringSecureCoding: false) {
      UserDefaults.standard.set(data, forKey: "jetkvm_session_cookies")
    }
  }

  static func restoreCookies() {
    guard let data = UserDefaults.standard.data(forKey: "jetkvm_session_cookies") else { return }
    let allowedClasses: [AnyClass] = [NSArray.self, NSDictionary.self, NSString.self, NSNumber.self, NSDate.self, HTTPCookie.self]
    if let cookies = (try? NSKeyedUnarchiver.unarchivedObject(ofClasses: allowedClasses, from: data)) as? [HTTPCookie] {
      for cookie in cookies {
        HTTPCookieStorage.shared.setCookie(cookie)
      }
    } else if let unarchived = (try? NSKeyedUnarchiver.unarchiveTopLevelObjectWithData(data)) as? [HTTPCookie] {
      for cookie in unarchived {
        HTTPCookieStorage.shared.setCookie(cookie)
      }
    }
  }

  // MARK: - Session

  /// Cookies currently held for this backend's API host.
  private func sessionCookies() -> [HTTPCookie] {
    Self.restoreCookies()
    guard let host = provider.apiHost else { return [] }
    let now = Date()
    return HTTPCookieStorage.shared.cookies?.filter { cookie in
      guard cookieMatches(host: host, cookie: cookie),
            Self.sessionCookieNames.contains(cookie.name),
            !cookie.value.isEmpty else { return false }
      // The backend issues a 24 hour session. A cookie left in the jar past its
      // expiry would otherwise read as signed in while every request gets a 401.
      if let expiry = cookie.expiresDate, expiry <= now { return false }
      return true
    } ?? []
  }

  private func cookieMatches(host: String, cookie: HTTPCookie) -> Bool {
    let domain = cookie.domain.hasPrefix(".") ? String(cookie.domain.dropFirst()) : cookie.domain
    return host == domain || host.hasSuffix("." + domain)
  }

  /// Whether a session cookie exists at all.
  ///
  /// This is only a cheap pre-check, never proof of being signed in: the backend
  /// sets this cookie at the *start* of the OIDC flow to carry the CSRF token and
  /// code verifier, long before Google has authenticated anyone and before
  /// `id_token` is written into it. Treating its presence as success is what made
  /// the app report a connection it did not have. Use `validateSession()` to know.
  var hasSessionCookie: Bool {
    !sessionCookies().isEmpty
  }

  /// Asks the backend whether the session actually carries a usable identity.
  /// Only a route behind `authenticated` can answer that, because it is the one
  /// that verifies `id_token` and its expiry.
  func validateSession() async -> Bool {
    guard hasSessionCookie else { return false }
    do {
      _ = try await request(path: "/devices", method: "GET")
      return true
    } catch {
      return false
    }
  }

  /// `Cookie` header for REST calls and the signaling WebSocket.
  func cookieHeader() -> String? {
    let cookies = sessionCookies()
    guard !cookies.isEmpty else { return nil }
    return cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
  }

  func signOut() async {
    for cookie in sessionCookies() {
      HTTPCookieStorage.shared.deleteCookie(cookie)
    }
    Self.persistCookies()
    await Self.clearWebViewCookies(host: provider.apiHost)
    // The web app host keeps its own login state; clearing it avoids a stale
    // session silently signing the user back in.
    await Self.clearWebViewCookies(host: URL(string: provider.appURL)?.host)
  }

  /// Copies cookies out of the sign-in web view into the shared jar that
  /// URLSession and the WebSocket read from.
  @discardableResult
  static func syncCookiesFromWebView() async -> Int {
    let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
    var copied = 0
    for cookie in cookies where sessionCookieNames.contains(cookie.name) {
      HTTPCookieStorage.shared.setCookie(cookie)
      copied += 1
    }
    persistCookies()
    return copied
  }

  @MainActor
  private static func clearWebViewCookies(host: String?) async {
    // WKWebsiteDataStore is main-actor bound; reaching it from a background
    // context is an error under strict concurrency.
    let store = WKWebsiteDataStore.default().httpCookieStore
    let cookies = await store.allCookies()
    for cookie in cookies where host == nil || cookie.domain.contains(host ?? "") {
      await store.deleteCookie(cookie)
    }
  }

  // MARK: - Endpoints

  func devices() async throws -> [CloudDevice] {
    let json = try await request(path: "/devices", method: "GET")
    return CloudDevice.parseList(json)
  }

  /// Relay credentials for reaching a device across the internet. Returns an empty
  /// list when the backend has no TURN configured, which is normal for self-hosted
  /// deployments.
  func iceServers() async throws -> [ICEServerConfig] {
    let json = try await request(path: "/webrtc/ice_config", method: "POST")
    return ICEServerConfig.parse(json)
  }

  private func request(path: String, method: String) async throws -> [String: Any] {
    guard let url = provider.endpoint(path) else { throw CloudAPIError.invalidURL }
    guard let cookie = cookieHeader() else { throw CloudAPIError.notSignedIn }

    var request = URLRequest(url: url)
    request.httpMethod = method
    request.setValue(cookie, forHTTPHeaderField: "Cookie")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue(provider.appURL, forHTTPHeaderField: "Origin")
    request.timeoutInterval = 15
    if method == "POST" {
      request.httpBody = Data("{}".utf8)
    }

    let configuration = URLSessionConfiguration.ephemeral
    configuration.httpShouldSetCookies = false
    let session = URLSession(configuration: configuration)

    do {
      let (data, response) = try await session.data(for: request)
      guard let http = response as? HTTPURLResponse else { throw CloudAPIError.badResponse(0) }
      guard (200...299).contains(http.statusCode) else {
        if http.statusCode == 401 || http.statusCode == 403 { throw CloudAPIError.notSignedIn }
        throw CloudAPIError.badResponse(http.statusCode)
      }
      return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    } catch let error as CloudAPIError {
      throw error
    } catch let error as URLError {
      throw CloudAPIError.transport(error.localizedDescription)
    }
  }
}
