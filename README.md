# Hearth Watch

This repository is Hearth Watch, a household's own build of Swiftfin for iPhone and iPad. It opens straight to the family's films as the person whose phone it is, signed in through the household's Hearth and Home app, and it offers no server address, user list, password or switch-user screen. It is the household's own and is not a contribution to upstream: no pull request is ever opened against jellyfin/Swiftfin.

- **Pin:** Swiftfin release `1.7.0`, tag commit `2ff622d0a7cd9a5218646545fc47f420d3005d02` (published 2026-11-11), from `github.com/jellyfin/Swiftfin`. This repository is `github.com/bamford-inc/hearth-watch-ios`; its branch `house` carries the household's changes on top of that commit, as one commit since 2026-12-05 (order GKB) and one more for each later build order.
- **Ours:** everything under `Hearth/` is the household's own code: `Hearth/App` (the house gate, the household sign-in, the code card, the calm not-open screen, the session seeding), `Hearth/Check` (the rules check, `Hearth/Check/run.sh`) and `Hearth/UITests` (the walk's UI tests). Our identity is in `XcodeConfig/Hearth.xcconfig`, and its values are the house file's: `XcodeConfig/House.xcconfig` (the team, the bundle id and the ids made from it, the house's two addresses, the adults' user names and the names the house sentences print) is never tracked, the way upstream leaves out `XcodeConfig/DevelopmentTeam.xcconfig`; without it a clone builds with the stand-ins of the tracked `XcodeConfig/House.example.xcconfig`. The app reads them through the HW keys of `Swiftfin/Resources/Info.plist` (`Hearth/App/HearthConfig.swift`), the UI tests through `Hearth/UITests-Info.plist`, the rules check through `HEARTH_CONFIG`.
- **Changed upstream files** (the smallest change each, licence header kept): `Shared/Coordinators/Root/RootView.swift` (the root shows the house gate), `Shared/Views/SettingsView/SettingsView.swift` (no user, server, dashboard, Switch User or Logs rows), `Shared/Extensions/JellyfinAPI/JellyfinClient.swift` (the household device id), `Shared/Services/SwiftfinDefaults.swift` (the house accent), `Swiftfin/Resources/Info.plist`, `Swiftfin/Resources/Swiftfin.entitlements`, `Swiftfin/Resources/Assets.xcassets` (icon and colours), `XcodeConfig/Shared.xcconfig`, `Swiftfin.xcodeproj/project.pbxproj`.
- **Changed upstream files, play (order CGJ):** `Shared/Objects/MediaPlayerManager/MediaPlayerItem/MediaPlayerItemResolver.swift` (where the player reads its maximum bitrate: at home upstream's own ask, away the house's cap and 720p), `Shared/Objects/MediaPlayerManager/Players/MPVMediaPlayer.swift` (one line: the bytes the default engine counted), `Shared/Views/VideoPlayer/VideoPlayer.swift` (one line: the house's line over the player), `Shared/Views/ItemView/Components/PlayButton.swift` ("Resume from <time>"), `Shared/Objects/Libraries/ResumeItemsLibrary.swift` (the row is "Continue watching"), `Shared/Views/VideoPlayer/Components/Toolbar/ActionButtons/PlaybackSettingsActionButton.swift` (no bitrate or resolution chooser in the player's menu), and the project's build number. The house's player rules are `Hearth/App/HearthPlay.swift` and `Hearth/App/HearthPlayRules.swift`.
- **Changed upstream files, the switch (order CGK):** `Shared/Views/ContentGroupView.swift` (the home's title gives way to the pill and the home asks for its rows again after a switch), `Shared/Views/SearchView.swift` (an empty search names the query and, in Family mode, says some films are not shown), `Shared/Views/ItemView/ItemView.swift` (in Family mode a film's page that did not load names nothing), and the project's build number. The house's switch is `Hearth/App/HearthSwitch.swift` and `Hearth/App/HearthSwitchRules.swift`; its link `hearthwatch://item/<id>` opens a film's page.
- **Changed upstream files, House (order CGL):** `Shared/Views/SettingsView/SettingsView.swift` (one added line: House, the one section of Settings that belongs to the house) and the project's build number. The house's page is `Hearth/App/HearthHouse.swift` and `Hearth/App/HearthHouseRules.swift`; `Hearth/App/HearthGate.swift` gains the Debug-only `-hwOpenHere` for the walk's phone without the admin mark.
- **Changed upstream files, the gear (order CIT):** `Swiftfin/Components/SettingsBarButton.swift` (one line in place of the person's picture: the control at the top right of the shelf draws the house gear, `Hearth/App/HearthGear.swift`, and keeps its label Settings) and the project's build number.
- **Changed upstream files, words at play (order CJJ):** `Shared/Objects/MediaPlayerManager/MediaPlayerItem/MediaPlayerItem.swift` (one line after the segment observer: the house's filter observer), `Shared/Objects/MediaPlayerManager/Players/TextSubtitlePresentation.swift` (one line where the caption is stored: a word of the list is blank), `Shared/Views/VideoPlayer/Components/Toolbar/ActionButtons/VideoPlayer+ActionButtons.swift` (the other-screen button is not offered while a row is on), `Shared/Views/ItemView/Components/PlayButton.swift` (Play greyed while a boy's screen waits), `Shared/Views/ItemView/Components/ItemView+ActionBar.swift` (one line: the line under Play), and the project's build number. The house's filter is `Hearth/App/HearthFilter.swift` and `Hearth/App/HearthFilterRules.swift`.
- **Changed upstream files, the hidden page's bar (order CKB):** `Shared/Views/ItemView/ItemView.swift` (the bar's title goes through `HearthHiddenBar.title`: on the page that says "This one is not on the shelf in Family mode." the bar holds the back control and no word, where upstream drew "Unknown"; every other page keeps upstream's title) and the project's build number. The rule is in `Hearth/App/HearthSwitch.swift`.
- **Changed upstream files, the Filters page (order CJO):** none but the project's build number. The page is new house code under `Hearth/App/Filter/` (`HearthFiltersPage.swift`, `HearthFiltersRules.swift`; the six rows are `HearthSixRows`, which stands alone for the player), hooked into House (`Hearth/App/HearthHouse.swift`, ours) by one added row, `HearthFiltersHouseRow()`.
- **Changed upstream files, Filters in the player (order CJP):** `Shared/Objects/VideoPlayerActionButton.swift` (one more action button, `hearthFilters`, iOS only: its case, its title "Filters" and its symbol), `Shared/Views/VideoPlayer/Components/Toolbar/ActionButtons/VideoPlayer+ActionButtons.swift` (the menu's list goes through `HearthPlayerFiltersMenu.with`, which puts Filters last on an adult's phone and never on a pinned profile's; `view(for:)` draws the entry), and the project's build number. The screen is new house code under `Hearth/App/Filter/` (`HearthPlayerFilters.swift`, `HearthPlayerFiltersRules.swift`): it pauses the film, draws order CJO's `HearthSixRows` and its positions sheet and pad through the same store, and at Done asks for the film's moments again (`HearthFilterObserver.askNow`, ours) before the film goes on. It hangs from the player's own line (`Hearth/App/HearthPlay.swift`, ours).
- **Changed upstream files, the Words page (order CJQ):** none but the project's build number. The page is new house code under `Hearth/App/Filter/` (`HearthWordsPage.swift`, `HearthWordsRules.swift`), hooked into the Filters page (`Hearth/App/Filter/HearthFiltersPage.swift`, ours) by one added row, `HearthWordsRow(other: store.other != nil)`. It reads and changes the word list through `/media/filter/words`; a group's words are asked for only when it is tapped and kept in memory only.
- **Changed upstream files, a film series (order CLB):** `Shared/Views/ItemContentGroupView/ItemContentGroupProvider.swift` (a film series' page is the house's head and its films first to last, `HearthSeriesPage.groups`, in place of upstream's groups), `Shared/Views/ItemView/ItemView.swift` (a series' page carries that head in place of upstream's, and its bar holds the back control only), `Shared/Objects/Libraries/ItemLibrary.swift` (a page of items goes through `HearthSeriesList.arrange`: the Movies list draws a series once and none of its films, search puts a matching series first; every other list as the house sent it), `Shared/ViewModels/ContentGroupViewModel/SearchContentGroupProvider.swift` (no row of its own for a series in search), `Shared/Extensions/JellyfinAPI/BaseItemDto/BaseItemDto.swift` (a series' name is drawn without a last word "Collection" on every screen, `HearthSeriesRule.name`), and the project's build number. The house code is `Hearth/App/HearthSeries.swift` (the one read as the person signed in, the page, the arrangement) and `Hearth/App/HearthSeriesRules.swift` (the rules, with check cases).
- **Changed upstream files, a film series on the home (order CLC):** `Shared/Objects/Libraries/ItemLibrary.swift` (a page of Recently Added goes through `HearthSeriesShelf.recentlyAdded` first: a film of a series is that series' tile, once, at its first film's place), `Shared/Objects/Libraries/LatestInLibrary.swift` (Latest Movies the same, `HearthSeriesShelf.latest`), `Shared/Extensions/JellyfinAPI/BaseItemDto/BaseItemDto+PosterSubtitle.swift` (a tile carries its count under its name, `HearthSeriesTiles.words`), `Shared/Components/PosterButton.swift` (the tile's two card edges behind its picture, render `series-tile-2`, and its mark `hw.series.tile`), and the project's build number. Continue watching and Next Up are untouched. The house code is `Hearth/App/HearthSeriesShelf.swift` (the rows, the tile, its look) and `Hearth/App/HearthSeriesShelfRules.swift` (the rules, with check cases); the kept shelf (`Hearth/App/HearthShelf.swift`, `HearthShelfRules.swift`) keeps each tile with its count and the map beside the rows, per mode, and draws a tile only from a shelf kept in the mode the phone is in.
- **Changed upstream files, live TV, the sample (order CPV):** `Shared/Objects/Libraries/UserViewLibrary.swift` (order CGI's filter that dropped the Live TV view removed; the row after the other shelves; it opens the channels, `HearthLiveChannels`, never upstream's landing with its guide, recordings and schedule), `Shared/Objects/MediaPlayerManager/MediaPlayerItem/MediaPlayerItemResolver.swift` (direct play off for a live channel: the house carries it), `Shared/Views/VideoPlayer/VideoPlayer.swift` (upstream's error alert not shown for a live channel; the house's line says it) and `Shared/Views/ItemView/ItemView.swift` (the hidden page is told the id it was asked for). On Now and Record stay hidden. [via Archiver]
- **Changed upstream files, offline films (order DAZ):** `Shared/Views/ItemView/Components/PlayButton.swift` (Play on for a film on the device while the house is out of reach, from the film's kept page), `Shared/Views/ItemView/Components/ItemView+ActionBar.swift` (one line: the offline control under Play), `Shared/Objects/MediaPlayerManager/MediaPlayerItem/MediaPlayerItemResolver.swift` (one hook: the device's copy as the player item, before the house is asked), and the project's build number. The house's offline films are `Hearth/App/HearthOffline.swift`, `Hearth/App/HearthOfflineRules.swift` and `Hearth/App/HearthOfflineViews.swift`; upstream PR #2012's download code was read first and two of its files' shapes rewritten there, with their source named in the file's header. [via Engineer]
- **Google Cast taken out (build 47, the owner's ruling of 2026-12-08):** the Cast package (and the session fetcher it alone pulled in) left the project and `Package.resolved`; upstream's `Swiftfin/Objects/` Cast controller and media player and `Swiftfin/Views/VideoPlayer/PlaybackDestinationActionButton.swift` (the player's Cast menu) are deleted; changed: `Shared/Objects/VideoPlayerActionButton.swift` (the other-screen button's case, title, symbol and default place), `Shared/Views/VideoPlayer/Components/Toolbar/ActionButtons/VideoPlayer+ActionButtons.swift` (its switch, its view and order CJJ's line that held it back while a row was on), `Shared/Views/SettingsView/ExperimentalSettingsView.swift` (the Cast switch), `Shared/Services/SwiftfinDefaults.swift` (its setting), `Shared/Objects/MediaPlayerManager/PlaybackProfile.swift` (the Cast receiver's profile), `Shared/Views/VideoPlayer/VideoPlayer.swift` (the Casting screen), `Shared/Strings/ProperNouns.swift` (the Cast words), `Swiftfin/Resources/Info.plist` (the Cast local network services), the project file (the package and its link) and the build number. AirPlay and the player are as they were; About lists one notice per pin and no Cast notice (`Hearth/Notices/make_notices.py`).
- **Changed upstream files, pictures carry the token (build 48, order IBK, 2026-12-11):** `Shared/Extensions/Nuke/ImagePipeline.swift` (the three picture pipelines load through `HearthPictureLoader`, which puts the person's token on each request to the house as the SDK's own `Authorization` header, never on the address), `Shared/Services/UserSession/UserSessionManager.swift` (it hands the signed-in client to `HearthPictureAuth` at every sign-in, sign-out and switch of profile, and its refresh asks the person's own profile as `/Users/Me`), `Shared/Services/UserSession/UserSession+Users.swift` (`getCurrentUser()`, `/Users/Me`, refusing an answer for another id as `getUser(id:)` does; the refresh uses it), `Shared/Objects/Libraries/UserViewLibrary.swift` (the home shelf asks `/Users/Me`) and the project's build number. House files: `Hearth/App/HearthPictureAuth.swift`, `Hearth/App/HearthPictureRules.swift` (in the check); `Hearth/App/HearthShelf.swift` and `Hearth/App/HearthOffline.swift` sign the two fetches that keep posters on the device. The admin pages still read other people by id.
- **Licence:** Swiftfin's files are under the Mozilla Public License 2.0 (`LICENSE.md`); the changed upstream files above are offered, with the rest of the source, to whoever receives a build, and they are this repository. The files under `Hearth/` are ours and are offered under the MPL-2.0 too. The default player links mpv and FFmpeg built as GPL-3.0, so a build as a whole is owed in source to anyone who receives it; for the household this repository is that source.

Upstream's README follows unchanged.

---

<div align="center">
  <img alt="Swiftfin" src="./Resources/primary-wide.svg">

  <h1>Swiftfin</h1>
  <img src="https://img.shields.io/badge/iOS-18+-red"/>
  <img src="https://img.shields.io/badge/tvOS-26+-red"/>
  <img src="https://img.shields.io/badge/Jellyfin-12.0-9962be"/>
  
  <a href="https://translate.jellyfin.org/engage/swiftfin/">
    <img src="https://translate.jellyfin.org/widgets/swiftfin/-/svg-badge.svg"/>
  </a>
  <a href="https://matrix.to/#/#jellyfin:matrix.org">
    <img src="https://img.shields.io/matrix/jellyfin:matrix.org">
  </a>
  <a href="https://discord.gg/zHBxVSXdBV">
    <img src="https://img.shields.io/badge/Talk%20on-Discord-brightgreen">
  </a>
</div>

<p align="center">
  <b>Swiftfin</b> is a modern video client for the <a href="https://github.com/jellyfin/jellyfin">Jellyfin</a> media server.
</p>

## ⚡️ Download

<a href="https://apps.apple.com/us/app/swiftfin/id1604098728">
  <img height=75 alt="Download on the Apple App Store" src="./Resources/Download_on_the_App_Store_Badge_US-UK_RGB_blk_092917.svg"/>
</a>

## 🛠️ TestFlight

Use the TestFlight version to test new features and bug fixes before being published to the App Store. We are grateful for your time and resources for reporting new bugs.

<a href="https://testflight.apple.com/join/SqNPfdxq">
  <img height=75 alt="Get the beta on TestFlight" src="./Resources/testflight.svg"/>
</a>

## 📖 Documentation

Swiftfin provides detailed documentation to help you understand key aspects of the app and its development approach:

- [🎞️ Library Support](https://github.com/jellyfin/Swiftfin/blob/main/Documentation/libraries.md) — Information on library compatibility and supported media types in Swiftin.
- [🎬 Media Playback](https://github.com/jellyfin/Swiftfin/blob/main/Documentation/players.md) — Learn about Swiftfin's playback.
- [🧩 OS Version Support](https://github.com/jellyfin/Swiftfin/blob/main/Documentation/version.md) — Read about how we determine the minimum supported OS and which versions of iOS & tvOS are supported.
- [🐞 Common Issues](https://github.com/jellyfin/Swiftfin/blob/main/Documentation/common_issues.md) — If you are experiencing an issue with Swiftfin, this is the best place to start.
- [💜 Supporting Development](https://jellyfin.org/docs/general/contributing/direct-donations) — Learn how you can support project development.

## ⚙️ Development

Thank you for your interest in Swiftfin! Please check out the [Contribution Guidelines](https://github.com/jellyfin/Swiftfin/blob/main/Documentation/contributing.md) to get started.

## 📚 Translations

**Don't see Swiftfin in your language?**

Check out our [Weblate instance](https://translate.jellyfin.org/projects/swiftfin/) to help translate Swiftfin and other Jellyfin projects.

<a href="https://translate.jellyfin.org/engage/swiftfin/">
<img src="https://translate.jellyfin.org/widgets/swiftfin/-/multi-auto.svg"/>
</a>
