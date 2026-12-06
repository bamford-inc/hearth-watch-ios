//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import Foundation
import Get
import JellyfinAPI
import Pulse

@MainActor
enum HearthSeed {

    /// The household device the stored session was seeded for (an id, never a token).
    static let seededForKey = "hwSeededFor"

    /// Order DUM: made at the public address at home and away (HearthSeedRule); HearthHome.check moves the session to
    /// the LAN once the house proves it there. A seed that fails drops the stored session the house's new token
    /// replaced, so the next open asks again by itself with nothing dead kept.
    static func seed(_ a: TokenAnswer, home: Bool, device: String) async throws {
        do {
            try await seed(a, at: HearthSeedRule.address(lan: a.lanURL, public: a.publicURL, home: home), device: device)
        } catch {
            await discardReplaced(a)
            throw error
        }
    }

    private static func seed(_ a: TokenAnswer, at current: URL, device: String) async throws {
        HearthHome.remember(lan: a.lanURL, public: a.publicURL, serverID: a.serverID) // order CGJ
        var server = ServerState(
            urls: [a.lanURL, a.publicURL],
            currentURL: current,
            name: "Home",
            id: a.serverID,
            userIDs: [a.userID]
        )
        let publicInfo = try await server.getPublicSystemInfo()
        server = ServerState(
            urls: [a.lanURL, a.publicURL],
            currentURL: current,
            name: publicInfo.serverName ?? "Home",
            id: a.serverID,
            userIDs: [a.userID]
        )
        var servers = StoredValues[.Server.servers]
        servers.removeAll { $0.id == a.serverID }
        servers.append(server)
        StoredValues[.Server.servers] = servers
        StoredValues[.Server.publicInfo(id: a.serverID)] = publicInfo

        let client = JellyfinClient(
            configuration: .swiftfinConfiguration(url: current, accessToken: a.accessToken),
            sessionConfiguration: .swiftfin,
            sessionDelegate: URLSessionProxyDelegate(logger: NetworkLogger.swiftfin())
        )
        let me = try await client.send(Paths.getCurrentUser).value

        let user = UserState(id: a.userID, serverID: a.serverID, username: me.name ?? "")
        var users = StoredValues[.User.users]
        users.removeAll { $0.id == a.userID }
        users.append(user)
        StoredValues[.User.users] = users
        user.accessPolicy = .none
        user.accessToken = a.accessToken
        user.data = me

        UserDefaults.standard.set(device, forKey: seededForKey)
        try await Container.shared.userSessionManager().signIn(userID: a.userID)
        HearthLog.line("session seeded from POST /media/token")
    }

    /// Order DUM: POST /media/token answered, so the house gave this device a new token and the media side ended any
    /// token the device held before. What is stored for it goes: the session signed out, the token, the user row
    /// and the seeded mark. The household stays, so the gate asks again at the next open, nobody typing.
    static func discardReplaced(_ a: TokenAnswer) async {
        let manager = Container.shared.userSessionManager()
        let ids = Set([a.userID, manager.currentSession?.user.id].compactMap(\.self))
        if manager.currentSession != nil {
            await manager.signOut(reason: .accountUnavailable)
        }
        let keychain = Container.shared.keychainService()
        for id in ids {
            keychain.delete("\(id)-accessToken")
        }
        var users = StoredValues[.User.users]
        users.removeAll { ids.contains($0.id) }
        StoredValues[.User.users] = users
        if case let .signedIn(id) = Defaults[.lastSignedInUserID], ids.contains(id) {
            Defaults[.lastSignedInUserID] = .signedOut
        }
        UserDefaults.standard.removeObject(forKey: seededForKey)
        HearthLog.line("seed failed: the stored session the new token replaced is dropped; the next open asks again")
    }

    /// The stored session asks GET /Users/Me: (HTTP status, the user's name). 0 when nothing answered.
    static func usersMe() async -> (Int, String?) {
        guard let session = Container.shared.userSessionManager().currentSession else { return (0, nil) }

        do {
            let me = try await session.client.send(Paths.getCurrentUser).value
            return (200, me.name)
        } catch let APIError.unacceptableStatusCode(code) {
            return (code, nil)
        } catch {
            return (0, nil)
        }
    }

    /// Before the borrowed session starts: a stored user whose token is gone from the Keychain (a wiped or restored
    /// device) is dropped, so the borrowed start never trips over a missing token.
    static func dropOrphans() {
        let keychain = Container.shared.keychainService()
        let users = StoredValues[.User.users]
        let kept = users.filter { keychain.get("\($0.id)-accessToken") != nil }
        guard kept.count != users.count else { return }

        StoredValues[.User.users] = kept
        if case let .signedIn(id) = Defaults[.lastSignedInUserID], !kept.contains(where: { $0.id == id }) {
            Defaults[.lastSignedInUserID] = .signedOut
            UserDefaults.standard.removeObject(forKey: seededForKey)
        }
        HearthLog.line("dropped \(users.count - kept.count) stored user(s) with no token")
    }

    /// A household sign-out seen on this open: the seeded session and its stored user and server go.
    static func clear() async {
        let manager = Container.shared.userSessionManager()
        let session = manager.currentSession
        await manager.signOut(reason: .accountUnavailable)
        if let session {
            Container.shared.keychainService().delete("\(session.user.id)-accessToken")
            var users = StoredValues[.User.users]
            users.removeAll { $0.id == session.user.id }
            StoredValues[.User.users] = users
            var servers = StoredValues[.Server.servers]
            servers.removeAll { $0.id == session.server.id }
            StoredValues[.Server.servers] = servers
        }
        UserDefaults.standard.removeObject(forKey: seededForKey)
        HearthHome.forget() // order CGJ
        HearthLog.line("seeded session cleared")
    }
}
