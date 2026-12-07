//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import JellyfinAPI
import SwiftUI

struct SettingsView: View {

    #if os(iOS)
    @Default
    private var appearance: AppAppearance
    #endif

    @Default
    private var accentColor: Color

    @AppTheme
    private var theme

    @InjectedObject(\.userSessionManager)
    private var userSessionManager: UserSessionManager

    @Router
    private var router

    // Hearth Watch (order GAR): the house's last answer, which says whether this phone is a person outside the house
    @ObservedObject
    private var hearthSwitch = HearthSwitch.shared

    init() {
        let userID = Container.shared.userSessionManager().currentSession?.user.id ?? "default"
        #if os(iOS)
        _appearance = Default(.userAppearance(userID: userID))
        #endif
        _accentColor = Default(.userAccentColor(userID: userID))
    }

    // MARK: - Body

    var body: some View {
        // Hearth Watch (order CGI): the house's gear over Settings, not the borrowed app's mark
        Form(systemImage: "gearshape.fill") {
            // Hearth Watch (order CGH): no user, server, dashboard or Switch User rows; signing out is Hearth and Home's
            // Hearth Watch (order CGL): House, the one section that belongs to the house
            // Hearth Watch (order GAR): a person outside the house, by the kind the house's answer carries, has "My
            // profile" in its place and nothing else; a phone of the household has House and the rest, as before
            if HearthOwnRule.ownPage(outside: hearthSwitch.shown?.outside) {
                HearthOwnSection { router.dismiss() }
            } else if HearthOwnRule.housePage(outside: hearthSwitch.shown?.outside, outsideSignIn: HearthOutside.isOutside) {
                HearthHouseSection()
                customizeSection
                diagnosticsSection
                HearthAboutSection() // Hearth Watch (order FZG): About, the build, its source and the notices
            }
        }
        #if os(iOS)
        .navigationTitle(L10n.settings)
            .navigationBarCloseButton {
                router.dismiss()
            }
        #endif
    }

    // MARK: - Server Section

    @ViewBuilder
    private var serverSection: some View {
        if let userSession = userSessionManager.currentSession {
            Section {
                UserProfileRow(user: userSession.userData) {
                    router.route(to: .localUserSettings(user: userSession.userData))
                }

                ChevronButton(
                    L10n.server,
                    action: {
                        router.route(to: .editLocalServer(server: userSession.server))
                    }
                ) {
                    Label {
                        Text(userSession.server.name)
                    } icon: {
                        if !userSession.server.isVersionCompatible {
                            Image(systemName: "exclamationmark.circle.fill")
                        }
                    }
                    .labelStyle(.sectionFooterWithImage(imageStyle: .orange))
                }

                #if os(iOS)
                if userSession.userData.policy?.isAdministrator == true {
                    ChevronButton(L10n.dashboard) {
                        router.route(to: .adminDashboard)
                    }
                }
                #endif
            }
        }

        Section {
            Button {
                Task { @MainActor in
                    UIDevice.impact(.medium)
                    await userSessionManager.signOut(reason: .explicit)
                    router.dismiss()
                }
            } label: {
                Text(L10n.switchUser)
                    .frame(maxWidth: .infinity)
                    // Otherwise non-Liquid Glass only uses text height
                    .if(!UIDevice.supportsLiquidGlass) { button in
                        button
                            .frame(maxHeight: .infinity)
                    }
            }
            .listRowInsets(.zero)
            .listRowBackground(Color.clear)
            #if os(iOS)
            .listRowSeparator(.hidden)
            #endif
            .fontWeight(.semibold)
            .backport
            .buttonStyle(.glassProminent.shadow(false))
            .tint(theme.accentColor)
            #if os(iOS)
            .controlSize(.large)
            #endif
        }
    }

    // MARK: - Customization Section

    private var customizeSection: some View {
        Section {
            #if os(iOS)
            Picker(L10n.appearance, selection: $appearance)
            #endif

            ColorPicker(L10n.accentColor, selection: $accentColor, supportsOpacity: false)

            ChevronButton(L10n.advanced) {
                router.route(to: .customizeSettingsView)
            }
        } header: {
            Text(L10n.customize)
        } footer: {
            Text(L10n.viewsMayRequireRestart)
        }
    }

    // MARK: - Diagnostics Section

    private var diagnosticsSection: some View {
        Section {

            // Hearth Watch (order CGI): no Experimental row

            // Hearth Watch (order CGH): no Logs row (it shows addresses and requests)

            #if DEBUG
            ChevronButton("Debug") {
                router.route(to: .debugSettings)
            }
            #endif
        }
    }
}
