import Foundation

#if canImport(FirebaseCore) && canImport(FirebaseAppCheck)
import FirebaseAppCheck
import FirebaseCore
#endif

enum FirebaseBootstrap {
    static func configureIfAvailable() {
        #if canImport(FirebaseCore) && canImport(FirebaseAppCheck)
        importFirebaseIfConfigured()
        #endif
    }

    #if canImport(FirebaseCore) && canImport(FirebaseAppCheck)
    static func importFirebaseIfConfigured(
        hasGoogleServiceInfo: () -> Bool = {
            Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
        },
        useDebugProvider: () -> Bool = {
            Bundle.main.object(forInfoDictionaryKey: "PocketChefUseAppCheckDebugProvider") as? Bool ?? false
        },
        isFirebaseConfigured: () -> Bool = { FirebaseApp.app() != nil },
        setDebugProviderFactory: () -> Void = {
            AppCheck.setAppCheckProviderFactory(AppCheckDebugProviderFactory())
        },
        configureFirebase: () -> Void = { FirebaseApp.configure() }
    ) {
        guard hasGoogleServiceInfo() else {
            return
        }

        // Provider must be set before FirebaseApp.configure().
        if useDebugProvider() {
            setDebugProviderFactory()
        }

        if !isFirebaseConfigured() {
            configureFirebase()
        }
    }
    #endif
}
