import Foundation

protocol AppCheckTokenProviding {
    func currentToken() async -> String?
}

struct NoopAppCheckTokenProvider: AppCheckTokenProviding {
    func currentToken() async -> String? { nil }
}

#if canImport(FirebaseCore) && canImport(FirebaseAppCheck)
import FirebaseAppCheck
import FirebaseCore

final class FirebaseAppCheckTokenProvider: AppCheckTokenProviding {
    private let hasConfiguredApp: () -> Bool
    private let fetchToken: (@escaping (String?, (any Error)?) -> Void) -> Void

    init(
        hasConfiguredApp: @escaping () -> Bool = { FirebaseApp.app() != nil },
        fetchToken: @escaping (@escaping (String?, (any Error)?) -> Void) -> Void = { completion in
            AppCheck.appCheck().token(forcingRefresh: false) { token, error in
                completion(token?.token, error)
            }
        }
    ) {
        self.hasConfiguredApp = hasConfiguredApp
        self.fetchToken = fetchToken
    }

    func currentToken() async -> String? {
        guard hasConfiguredApp() else { return nil }

        return await withCheckedContinuation { continuation in
            fetchToken { token, error in
                guard error == nil else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: token)
            }
        }
    }
}
#endif
