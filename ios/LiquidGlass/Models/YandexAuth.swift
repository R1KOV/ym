import AuthenticationServices
import SwiftUI
import UIKit

/// Яндекс ID implicit flow: token comes back in the redirect fragment.
@MainActor
final class YandexAuth: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    @Published private(set) var running = false
    @Published var errorText: String?

    private let clientID = "23cabbbdc6cd418abb4b39c32c41195d"

    func signIn(onToken: @escaping (String) async -> Void) {
        guard !running else { return }
        errorText = nil

        var components = URLComponents(string: "https://oauth.yandex.ru/authorize")!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "token"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: "https://music.yandex.ru/"),
            URLQueryItem(name: "force_confirm", value: "yes"),
        ]
        guard let url = components.url else { return }

        running = true
        let completion: (URL?, Error?) -> Void = { [weak self] callback, error in
            guard let self else { return }
            self.running = false
            if let error {
                if (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin {
                    self.errorText = error.localizedDescription
                }
                return
            }
            guard let callback, let token = Self.token(from: callback) else {
                self.errorText = "Не удалось получить access_token"
                return
            }
            Task { await onToken(token) }
        }

        let session: ASWebAuthenticationSession
        if #available(iOS 17.4, *) {
            session = ASWebAuthenticationSession(
                url: url,
                callback: .https(host: "music.yandex.ru", path: "/"),
                completionHandler: completion
            )
        } else {
            session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: "https",
                completionHandler: completion
            )
        }
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        session.start()
    }

    private static func token(from url: URL) -> String? {
        let fragment = url.fragment ?? url.query ?? ""
        var items: [URLQueryItem] = []
        if let components = URLComponents(string: "https://x/?\(fragment)") {
            items = components.queryItems ?? []
        }
        return items.first { $0.name == "access_token" }?.value
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}
