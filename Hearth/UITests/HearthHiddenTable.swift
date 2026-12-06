//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

//
// Hearth/UITests/HearthHiddenTable.swift: what a parent should not meet, as one table (order 2026-11-15-1914-CGI)
// [via Ultra]. Ours, MPL-2.0. Compiled into the UI test target (HearthBrowseTests walks the screens and looks for each
// entry's labels) and into Hearth/Check (which reads that each file still holds the line that hides it).
//

import Foundation

struct HearthHiddenEntry {
    /// The entry of the order's Build step 4.
    let entry: String
    /// The file that hides it (repo-relative), or "none" when 1.7.0 offers no such control.
    let file: String
    /// A line of that file that does the hiding (checked by Hearth/Check); for "none", a word no route file may hold.
    let marker: String
    /// The page the UI test looks on: settings, advanced, items, videoPlayer, home, media, film.
    let pages: [String]
    /// The labels that would show it, matched whole and case blind on that page.
    let labels: [String]
}

enum HearthHiddenTable {

    static let settings = "Shared/Views/SettingsView/SettingsView.swift"
    static let actions = "Shared/Views/ItemView/Components/ActionButtons/ItemActionButtons.swift"

    static let entries: [HearthHiddenEntry] = [
        .init(
            entry: "servers (the Server row and server details)",
            file: settings,
            marker: "// Hearth Watch (order CGH): no user, server, dashboard or Switch User rows",
            pages: ["settings"],
            labels: ["Server"]
        ),
        .init(
            entry: "users in any form (the user row, Switch user, Quick Connect)",
            file: settings,
            marker: "// Hearth Watch (order CGH): no user, server, dashboard or Switch User rows",
            pages: ["settings"],
            labels: ["Switch user", "Users", "Quick Connect"]
        ),
        .init(
            entry: "the admin dashboard",
            file: settings,
            marker: "// Hearth Watch (order CGH): no user, server, dashboard or Switch User rows",
            pages: ["settings"],
            labels: ["Dashboard"]
        ),
        .init(
            entry: "editing a film or its details (Edit, Refresh metadata)",
            file: actions,
            marker: "guard !HearthHide.itemActions.contains(button) else { return false }",
            pages: ["film"],
            labels: ["Edit", "Refresh metadata"]
        ),
        .init(
            entry: "deleting a film",
            file: actions,
            marker: "guard !HearthHide.itemActions.contains(button) else { return false }",
            pages: ["film"],
            labels: ["Delete"]
        ),
        .init(
            entry: "a film's subtitle files (the editing action)",
            file: actions,
            marker: "guard !HearthHide.itemActions.contains(button) else { return false }",
            pages: ["film"],
            labels: ["Subtitles"]
        ),
        .init(
            entry: "the film page's button lists that offer Edit, Delete and Refresh metadata",
            file: "Shared/Views/SettingsView/CustomizeSettings/Components/ItemSection.swift",
            marker: "// Hearth Watch (order CGI): no film-page button lists",
            pages: ["items"],
            labels: ["Bar buttons", "Menu buttons"]
        ),
        .init(
            entry: "the local user PIN and device lock (Security)",
            file: settings,
            marker: "// Hearth Watch (order CGH): no user, server, dashboard or Switch User rows",
            pages: ["settings"],
            labels: ["Security"]
        ),
        .init(
            entry: "changing a password",
            file: settings,
            marker: "// Hearth Watch (order CGH): no user, server, dashboard or Switch User rows",
            pages: ["settings"],
            labels: ["Password", "Change password"]
        ),
        .init(
            entry: "logs",
            file: settings,
            marker: "// Hearth Watch (order CGH): no Logs row",
            pages: ["settings"],
            labels: ["Logs"]
        ),
        .init(
            entry: "the debug page outside Debug builds",
            file: settings,
            marker: "#if DEBUG\n            ChevronButton(\"Debug\")",
            pages: [],
            labels: []
        ),
        .init(
            entry: "experiments",
            file: settings,
            marker: "// Hearth Watch (order CGI): no Experimental row",
            pages: ["settings"],
            labels: ["Experimental"]
        ),
        // upstream offers casting only behind the Experimental page's Chromecast switch (default off), so hiding
        // that page hides casting; the check also reads that the switch's default stays off
        .init(
            entry: "casting (the Chromecast switch of the Experimental page)",
            file: settings,
            marker: "// Hearth Watch (order CGI): no Experimental row",
            pages: ["home", "film", "settings"],
            labels: ["Cast", "Chromecast"]
        ),
        // Order CPV [via Archiver]: Live TV on the Media tab left this table (the server decides who gets the row);
        // the row opens the channels, so upstream's landing with its guide, recordings and schedule is never reached
        .init(
            entry: "live TV's landing: its guide, recordings and schedule (recording stays hidden for good)",
            file: "Shared/Objects/Libraries/UserViewLibrary.swift",
            marker: "router.route(to: .library(library: HearthLiveChannels()), in: namespace)",
            pages: [],
            labels: []
        ),
        .init(
            entry: "live TV on the home (On Now)",
            file: "Shared/ViewModels/ContentGroupViewModel/DefaultContentGroupProvider.swift",
            marker: "// Hearth Watch (order CGI): no live TV row (On Now)",
            pages: ["home"],
            labels: ["On Now"]
        ),
        .init(
            entry: "recording (live TV) on a film's page",
            file: actions,
            marker: "guard !HearthHide.itemActions.contains(button) else { return false }",
            pages: ["film"],
            labels: ["Record"]
        ),
        .init(
            entry: "downloads",
            file: "none",
            marker: "downloadItem",
            pages: ["home", "film", "settings"],
            labels: ["Downloads", "Download"]
        ),
        .init(
            entry: "the player-engine chooser",
            file: "Shared/Views/SettingsView/VideoPlayerSettingsView.swift",
            marker: "// Hearth Watch (order CGI): no player-engine chooser and no bitrate chooser",
            pages: ["videoPlayer"],
            labels: ["Player"]
        ),
        .init(
            entry: "the bitrate chooser",
            file: "Shared/Views/SettingsView/VideoPlayerSettingsView.swift",
            marker: "// Hearth Watch (order CGI): no player-engine chooser and no bitrate chooser",
            pages: ["videoPlayer"],
            labels: ["Playback quality"]
        ),
        // Order CLB [via Engineer]: a film series' page and search (HearthSeriesTests reads these pages)
        .init(
            entry: "a film series' page: upstream's other groups on an item page (genres, studios, people, extras, more like it, About)",
            file: "Shared/Views/ItemContentGroupView/ItemContentGroupProvider.swift",
            marker: "return try await HearthSeriesPage.groups(for: fullItem, userSession: userSession)",
            pages: ["series"],
            labels: ["About", "Genres", "Studios", "Cast & Crew", "Cast and Crew", "Special Features", "Recommended", "More Like This"]
        ),
        .init(
            entry: "a film series' row of its own in search, under upstream's name for such a group",
            file: "Shared/ViewModels/ContentGroupViewModel/SearchContentGroupProvider.swift",
            marker: "// Hearth Watch (order CLB): no row of its own for a film series; the house puts it first among the films",
            pages: ["search"],
            labels: ["Collections", "Collection"]
        ),
    ]
}
