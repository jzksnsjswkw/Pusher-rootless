import Foundation

/// A failure reported by a provider's API, already phrased for the user.
enum ProviderError: LocalizedError {
    case server(String)

    var errorDescription: String? {
        switch self {
        case .server(let message): return message
        }
    }
}

/// Thin clients for the provider endpoints the device and sound pickers read.
///
/// These use URLSession's completion handlers rather than `async`/`await`: the
/// settings bundle must load on iOS 13, which has no Swift concurrency runtime
/// at all. Even one `swift_task_*` undefined symbol makes dyld refuse to load
/// the whole bundle, so the picker cannot use the modern concurrency API.
/// Every completion is delivered on the main queue, where callers update UI.
enum PushoverAPI {
    private static let base = "https://api.pushover.net/1"

    /// Validates the credentials and reads the account's devices.
    static func post(
        path: String,
        body: [String: Any],
        completion: @escaping (Result<[String: Any], Error>) -> Void
    ) {
        var request = URLRequest(url: URL(string: "\(base)/\(path)")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 10
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        perform(request, completion: completion)
    }

    /// The sounds this account may use.
    static func getSounds(
        token: String,
        completion: @escaping (Result<[String: Any], Error>) -> Void
    ) {
        var components = URLComponents(string: "\(base)/sounds.json")!
        components.queryItems = [URLQueryItem(name: "token", value: token)]

        var request = URLRequest(url: components.url!)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10
        perform(request, completion: completion)
    }

    private static func perform(
        _ request: URLRequest,
        completion: @escaping (Result<[String: Any], Error>) -> Void
    ) {
        URLSession.shared.dataTask(with: request) { data, response, error in
            let result: Result<[String: Any], Error> = {
                if let error { return .failure(error) }
                guard let data, !data.isEmpty else {
                    return .failure(ProviderError.server(
                        "Server did not respond. Please check your internet connection or try again later.".localized
                    ))
                }
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    return .failure(ProviderError.server("Network Error".localized))
                }
                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode) else {
                    // A 4xx still carries a JSON body with the provider's own message.
                    return .failure(ProviderError.server(json["error"] as? String ?? "\(json)"))
                }
                return .success(json)
            }()
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }
}

/// Pushbullet's REST API, authenticated with the account token.
enum PushbulletAPI {
    private static let base = "https://api.pushbullet.com/v2"

    static func get(
        _ path: String,
        completion: @escaping (Result<[String: Any], Error>) -> Void
    ) {
        guard let token = currentToken() else {
            completion(.failure(ProviderError.server("Missing access token")))
            return
        }
        var request = URLRequest(url: URL(string: "\(base)/\(path)")!)
        request.httpMethod = "GET"
        request.setValue(token, forHTTPHeaderField: "Access-Token")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10

        URLSession.shared.dataTask(with: request) { data, response, error in
            let result: Result<[String: Any], Error> = {
                if let error { return .failure(error) }
                guard let data, !data.isEmpty else {
                    return .failure(ProviderError.server(
                        "Server did not respond. Please check your internet connection or try again later.".localized
                    ))
                }
                guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    return .failure(ProviderError.server("Network Error".localized))
                }
                if let error = json["error"] as? [String: Any] {
                    return .failure(ProviderError.server(
                        error["message"] as? String ?? "Unknown Error".localized
                    ))
                }
                guard let http = response as? HTTPURLResponse,
                      (200..<300).contains(http.statusCode) else {
                    return .failure(ProviderError.server("\(json)"))
                }
                return .success(json)
            }()
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    /// The access token of the instance being refreshed.
    ///
    /// Pushbullet's API is not per-instance, but the token is: the caller sets
    /// this before making a request, so the client stays a plain transport.
    static var instanceID: String?

    private static func currentToken() -> String? {
        guard let instanceID else { return nil }
        let token = PrefsStore.instance(instanceID).string(PrefKey.token, default: "")
        return token.isEmpty ? nil : token
    }
}
