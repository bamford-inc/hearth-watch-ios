//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Security

/// Two stores. The SHARED group (order CGG) is only read here: no add, update or delete ever names it.
/// The app's OWN group holds what the code card redeemed, the device id it made and the house key it fetched.
enum HearthKeychain {

    /// One item of Hearth and Home's three, read from the shared group; nil when absent.
    static func readShared(_ item: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessGroup as String: HearthKeys.sharedGroup,
            kSecAttrService as String: HearthKeys.sharedService,
            kSecAttrAccount as String: item,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }

        let s = String(decoding: d, as: UTF8.self)
        return s.isEmpty ? nil : s
    }

    static func getOwn(_ item: String) -> String? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessGroup as String: HearthKeys.ownGroup,
            kSecAttrService as String: HearthKeys.ownService,
            kSecAttrAccount as String: item,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }

        let s = String(decoding: d, as: UTF8.self)
        return s.isEmpty ? nil : s
    }

    /// Writes (or with nil removes) one item in the app's OWN group, this device only.
    static func setOwn(_ item: String, _ value: String?) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessGroup as String: HearthKeys.ownGroup,
            kSecAttrService as String: HearthKeys.ownService,
            kSecAttrAccount as String: item
        ]
        SecItemDelete(base as CFDictionary)
        guard let value, !value.isEmpty else { return }

        var add = base
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(add as CFDictionary, nil)
    }
}
