//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/App/HearthLive.swift: live TV in the app (order 2026-11-18-1812-CPV, row 7 of the live TV plan) [via Archiver].
// Ours, MPL-2.0. The house decides who has live TV: the Media row is the server's view, listed only for a person
// with the right. This file holds what the app adds: the row opens the channels themselves (hearted first, by name),
// never upstream's landing with its guide, recordings and schedule; and the ids of channels listed here, so a page
// that will not load in Family mode can say it is live TV without a name or a logo.
//

import Foundation
import JellyfinAPI
import SwiftUI

enum HearthLive {

    /// A channel (TV or radio), as upstream reads it, or an item the house calls a TV channel.
    nonisolated static func isLive(_ item: BaseItemDto?) -> Bool {
        guard let item else { return false }

        return item.isLiveStream || item.type == .tvChannel
    }
}

/// The ids of channels this phone has listed (only a person in Unfiltered gets the list). Ids only: no name, no logo.
enum HearthLiveSeen {

    private nonisolated static let key = "hearthLiveSeen"
    private nonisolated static let most = 20000

    nonisolated static func add(_ ids: [String]) {
        guard ids.isNotEmpty else { return }

        var seen = UserDefaults.standard.stringArray(forKey: key) ?? []
        let have = Set(seen)
        seen.append(contentsOf: ids.filter { !have.contains($0) })
        UserDefaults.standard.set(Array(seen.suffix(most)), forKey: key)
    }

    nonisolated static func contains(_ id: String?) -> Bool {
        guard let id else { return false }

        return (UserDefaults.standard.stringArray(forKey: key) ?? []).contains(id)
    }
}

/// What the Live TV row opens: the channels, a logo and a name each, the hearted ones first, then by name.
struct HearthLiveChannels: BaseItemKindLibrary {

    let libraryItemTypes: [BaseItemKind] = [.tvChannel]

    let parent: TitledLibraryParent = .init(
        displayTitle: L10n.liveTV,
        id: "hearth-live-channels"
    )

    func retrievePage(
        environment: Empty,
        pageState: LibraryPageState
    ) async throws -> [ItemPatch] {
        var parameters = Paths.GetLiveTvChannelsParameters()
        parameters.limit = pageState.pageSize
        parameters.startIndex = pageState.pageOffset
        parameters.userID = pageState.userSession.user.id
        parameters.enableUserData = true
        parameters.enableFavoriteSorting = true
        parameters.sortBy = [.sortName]
        // order DHA: the channels carry no programme; what is on comes from the guide's own ask (HearthGuide.swift)
        parameters.isAddCurrentProgram = false

        let request = Paths.getLiveTvChannels(parameters: parameters)
        let response = try await pageState.userSession.client.send(request)

        let patches = try pageState.items(from: response)
        HearthLiveSeen.add(patches.compactMap(\.value.id))
        // order DHA: what is on now and next for this page's channels, asked of the house before the rows are drawn
        await HearthGuide.shared.load(
            channelIDs: patches.compactMap(\.value.id),
            userSession: pageState.userSession,
            replacing: pageState.pageOffset == 0
        )
        #if DEBUG
        NSLog("%@", "HWLIVE list offset=\(pageState.pageOffset) channels=\(patches.count)")
        #endif
        return patches
    }

    /// Order DHA: the page is the guide as a list (HearthGuide.swift); upstream's loading and error states stay its own.
    /// Order DHC: on the iPad the guide as a time grid (HearthGuideGrid.swift).
    func makeLibraryBody(
        viewModel: PagingLibraryViewModel<Self>,
        @ViewBuilder content: @escaping () -> some View
    ) -> AnyView {
        // order DHC: the iPad draws the guide as a time grid (HearthGuideGrid.swift), the iPhone keeps the list
        HearthGridRule.grid(pad: UIDevice.current.userInterfaceIdiom == .pad)
            ? HearthLiveGuideGrid(viewModel: viewModel, fallback: content().eraseToAnyView()).eraseToAnyView()
            : HearthLiveGuideList(viewModel: viewModel, fallback: content().eraseToAnyView()).eraseToAnyView()
    }
}
