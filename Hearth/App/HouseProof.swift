//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CryptoKit
import Foundation

// Build 54 (order MX, KG-Q3 option 1, DEF231, the owner 2026-10-10 12:5x "the house proves itself before any token goes to a LAN
// address; a household with no paired house never probes a LAN at all"). The 1 s ping on the house's LAN address carries
// NO token: the phone sends a fresh one-time challenge (32 random bytes, base64url) to GET /house/proof?c=<challenge>,
// and the house answers HMAC-SHA256(key, "hearth-proof|" + challenge) in hex. The key is the house's own secret
// (/var/lib/hearth/secrets/house-proof.key on the server); the phone fetched it once with GET /house/key through the
// tunnel after sign-in and keeps it in the Keychain, this device only. Only an answer that checks out makes the phone
// "home". Foundation and CryptoKit only, so tools/b54check compiles it. [via Engineer 2026-10-10, order MX]

enum HouseProof {
    /// The Keychain item the key sits in (this device only); Sign out and a reinstall clear it (SignOutPlan.keychainItems).
    nonisolated static let keyItem = "houseProofKey"

    /// A fresh challenge: 32 random bytes as base64url, 43 characters, never reused.
    nonisolated static func challenge() -> String {
        var g = SystemRandomNumberGenerator()
        let bytes = (0 ..< 32).map { _ in UInt8.random(in: 0 ... 255, using: &g) }
        return Data(bytes)
            .base64EncodedString()
            .replacing("+", with: "-")
            .replacing("/", with: "_")
            .replacing("=", with: "")
    }

    /// The key from its hex form (64 hex characters), else nil.
    nonisolated static func key(hex: String?) -> Data? {
        guard let hex, hex.count == 64 else { return nil }

        var out = Data(capacity: 32)
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 2)
            guard let b = UInt8(hex[i ..< j], radix: 16) else { return nil }

            out.append(b)
            i = j
        }
        return out
    }

    /// What the real house answers for this challenge, in lowercase hex.
    nonisolated static func expected(key: Data, challenge: String) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: Data(("hearth-proof|" + challenge).utf8), using: SymmetricKey(data: key))
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    /// True only when the house's answer is the HMAC of this challenge under the key (compared in constant time).
    nonisolated static func verify(answer: Data?, keyHex: String?, challenge: String) -> Bool {
        guard let key = key(hex: keyHex), let answer,
              let obj = try? JSONSerialization.jsonObject(with: answer) as? [String: Any],
              let proof = obj["proof"] as? String else { return false }

        let want = Array(expected(key: key, challenge: challenge).utf8)
        let got = Array(proof.lowercased().utf8)
        guard want.count == got.count else { return false }

        var diff: UInt8 = 0
        for (a, b) in zip(want, got) {
            diff |= a ^ b
        }
        return diff == 0
    }

    /// GET <lan>/house/proof?c=<challenge>: the request the ping makes. No Authorization header, ever.
    nonisolated static func request(lan: URL, challenge: String, timeout: TimeInterval = 1) -> URLRequest {
        var c = URLComponents(url: lan.appending(path: "house/proof"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "c", value: challenge)]
        return URLRequest(url: c.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
    }

    /// Whether a phone may run the ping at all: never an `own` household, never a phone with no household token (a fresh
    /// install, a signed-out phone), never with "At home: use the house network" off. A phone of the household signed in before
    /// build 28 knows no kind and is the house's. The house's own /house/key answers 404 to any other household, so a
    /// phone of another family never holds the key either.
    nonisolated static func mayPing(kind: String?, signedIn: Bool, useLAN: Bool) -> Bool {
        kind != "own" && signedIn && useLAN
    }
}
