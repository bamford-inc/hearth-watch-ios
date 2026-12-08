//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import CryptoKit
import Foundation
import UIKit

struct HearthMember {
    /// Order GAP: `outside`, a let-in person outside the house signing in with the ask's kept token.
    enum Source: String { case shared, own, outside }
    let token: String
    let device: String
    let key: String?
    let source: Source
}

@MainActor
final class HearthHousehold: ObservableObject {

    static let shared = HearthHousehold()

    @Published
    var refusal: String?

    private static let refusedSharedKey = "hwRefusedShared"

    /// A short fingerprint of a token (never the token) so a shared token the house refused is not used again.
    private static func fingerprint(_ token: String) -> String {
        SHA256.hash(data: Data(token.utf8)).prefix(4).map { String(format: "%02x", $0) }.joined()
    }

    func current() -> HearthMember? {
        if let t = HearthKeychain.readShared(HearthKeys.tokenItem),
           let d = HearthKeychain.readShared(HearthKeys.deviceItem),
           UserDefaults.standard.string(forKey: Self.refusedSharedKey) != Self.fingerprint(t)
        {
            let key = HearthKeychain.readShared(HearthKeys.keyItem) ?? HearthKeychain.getOwn(HearthKeys.keyItem)
            HearthOutsideShelf.letIn = false // order GAS
            return HearthMember(token: t, device: d, key: key, source: .shared)
        }
        if let t = HearthKeychain.getOwn(HearthKeys.tokenItem), let d = HearthKeychain.getOwn(HearthKeys.deviceItem) {
            HearthOutsideShelf.letIn = false // order GAS
            return HearthMember(token: t, device: d, key: HearthKeychain.getOwn(HearthKeys.keyItem), source: .own)
        }
        // order GAP: the ask's kept token, once the house said `in` (or `shut`) for it; never a house key
        if let t = HearthOutside.token, HearthOutside.isLetIn(t) {
            HearthOutsideShelf.letIn = true // order GAS: the house let this ask in, a person outside the house
            return HearthMember(token: t, device: ownDeviceID(), key: nil, source: .outside)
        }
        return nil
    }

    /// The house refused this household (401): the app's own items go; a shared token is set aside by its fingerprint
    /// (Hearth and Home removes its own items when it signs out; Hearth Watch never deletes them).
    func forget(_ m: HearthMember) {
        switch m.source {
        case .own:
            HearthKeychain.setOwn(HearthKeys.tokenItem, nil)
            HearthKeychain.setOwn(HearthKeys.keyItem, nil)

        case .shared:
            UserDefaults.standard.set(Self.fingerprint(m.token), forKey: Self.refusedSharedKey)

        case .outside:
            HearthOutside.drop() // order GAP
        }
        HearthLog.line("household (\(m.source.rawValue)) refused by the house: forgotten")
    }

    /// The device id the code card redeems with (and, since order GAO, the name card asks with): made once, kept in the
    /// app's own group.
    func ownDeviceID() -> String {
        if let id = HearthKeychain.getOwn(HearthKeys.deviceItem) {
            return id
        }
        let id = UUID().uuidString.lowercased()
        HearthKeychain.setOwn(HearthKeys.deviceItem, id)
        return id
    }

    /// POST /auth/redeem {code, device, person, name}, as Hearth and Home posts it. True when the house took it.
    func redeem(_ typed: String) async -> Bool {
        let code = HearthCode.clean(typed)
        var req = URLRequest(url: HearthLink.base.appending(path: "auth/redeem"), timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "code": code, "device": ownDeviceID(), "person": "", "name": UIDevice.current.model,
        ])
        guard let (data, resp) = try? await URLSession.shared.data(for: req) else {
            refusal = HearthWords.codeOffline
            HearthLog.line("redeem: the house did not answer")
            return false
        }

        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard (resp as? HTTPURLResponse)?.statusCode == 200, let token = obj["token"] as? String, !token.isEmpty else {
            refusal = HearthWords.codeWrong
            HearthLog.line("redeem refused: \(obj["reason"] as? String ?? "refused")")
            return false
        }

        HearthKeychain.setOwn(HearthKeys.tokenItem, token)
        refusal = nil
        HearthLog.line("redeem ok: household kept in the app's own group")
        return true
    }

    /// The house key: the shared one, or the app's own copy, else GET /house/key through the TUNNEL, kept in the app's
    /// own group (never the shared one).
    func houseKey(for m: HearthMember) async -> String? {
        if let k = m.key, HouseProof.key(hex: k) != nil {
            return k
        }
        var req = URLRequest(
            url: HearthLink.tunnel.appending(path: "house/key"),
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 10
        )
        req.setValue("Bearer \(m.token)", forHTTPHeaderField: "Authorization")
        guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let k = obj["key"] as? String, HouseProof.key(hex: k) != nil else { return nil }

        HearthKeychain.setOwn(HearthKeys.keyItem, k)
        HearthLog.line("house key kept in the app's own group")
        return k
    }
}
