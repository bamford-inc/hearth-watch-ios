//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthPictureAuth.swift: every picture asked with the person's token, as a header
// (order 2026-12-11-0833-IBK, build 48) [via Engineer]. Ours, MPL-2.0.
// UserSessionManager hands the signed-in client here on every sign-in, sign-out and switch of profile; the header is
// made at each request from that client's live configuration (HearthPictureRule), so a new token is used at once.
// The picture loaders (the three Nuke pipelines, and the two house fetches that keep posters on the device) put it on
// the request, never on the address. Nothing here logs.
//

import Foundation
import JellyfinAPI
import Nuke

final class HearthPictureAuth: @unchecked Sendable {

    private static let shared = HearthPictureAuth()

    private let lock = NSLock()
    private var client: JellyfinClient?

    /// The signed-in person's client, or nil when no one is signed in.
    static func use(_ client: JellyfinClient?) {
        shared.lock.lock()
        shared.client = client
        shared.lock.unlock()
    }

    /// The header for a picture at `url`: nil when no one is signed in or the address is not the house's.
    static func header(for url: URL?) -> String? {
        shared.lock.lock()
        let client = shared.client
        shared.lock.unlock()

        guard let client, let url else { return nil }

        let c = client.configuration
        guard HearthPictureRule.sameHouse(url, base: c.url) else { return nil }

        return HearthPictureRule.header(
            token: c.accessToken,
            deviceID: c.deviceID,
            device: c.deviceName,
            client: c.client,
            version: c.version
        )
    }

    /// The request with the person's header on it (unchanged when `header(for:)` is nil).
    static func signed(_ request: URLRequest) -> URLRequest {
        guard let value = header(for: request.url) else { return request }

        var request = request
        request.setValue(value, forHTTPHeaderField: "Authorization")
        return request
    }
}

/// A Nuke data loader that signs each picture request before the inner loader sends it.
final class HearthPictureLoader: DataLoading {

    private let inner: any DataLoading

    init(_ inner: any DataLoading) {
        self.inner = inner
    }

    func loadData(
        with request: URLRequest,
        didReceiveData: @escaping @Sendable (Data, URLResponse) -> Void,
        completion: @escaping @Sendable (Error?) -> Void
    ) -> any Cancellable {
        inner.loadData(with: HearthPictureAuth.signed(request), didReceiveData: didReceiveData, completion: completion)
    }
}
