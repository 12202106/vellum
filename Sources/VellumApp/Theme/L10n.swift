#if canImport(SwiftUI) && canImport(UIKit)
import Foundation
import VellumCore

enum L10n {
    static func resolveIsZH(_ pref: AppLanguage) -> Bool {
        switch pref {
        case .zhHans:
            return true
        case .en:
            return false
        case .system:
            let preferred = Locale.preferredLanguages.first ?? "en"
            return preferred.lowercased().hasPrefix("zh")
        }
    }

    static func t(_ zh: String, _ en: String, pref: AppLanguage) -> String {
        resolveIsZH(pref) ? zh : en
    }

    static func t(_ zh: String, _ en: String, isZH: Bool) -> String {
        isZH ? zh : en
    }
}
#endif
