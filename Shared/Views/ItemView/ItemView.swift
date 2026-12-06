//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

// TODO: Add scrollTargetLayout and scrollTargetBehavior to the scroll views.

struct ItemView: View {

    enum Component {

        static let header = "itemView-header"
        static let menu = "itemView-menu"
        static let play = "itemView-play"
    }

    @Default(.Customization.itemViewType)
    private var itemViewType

    @AdaptiveLayout
    private var viewLayout

    @Environment(\.frameForParentView)
    private var frameForParentView

    @Router
    private var router

    private var buttonConfiguration = ItemActionButtons.Configuration()

    @StateObject
    private var focusCoordinator = FocusCoordinator(initial: Component.play)
    @StateObject
    private var provider: ItemContentGroupProvider
    @StateObject
    private var viewModel: ContentGroupViewModel<ItemContentGroupProvider>
    @StateObject
    private var deleteViewModel: ItemEditorViewModel

    // Hearth Watch (order EDV): the house's mode, so a page left open follows it
    @ObservedObject
    private var hearthSwitch = HearthSwitch.shared

    private var hearthCloses: Bool {
        HearthLiveRule.pageCloses(family: hearthSwitch.reading?.family ?? false, isLive: HearthLive.isLive(provider.item))
    }

    init(provider: ItemContentGroupProvider) {
        self._provider = StateObject(wrappedValue: provider)
        self._viewModel = StateObject(wrappedValue: ContentGroupViewModel(provider: provider))
        self._deleteViewModel = StateObject(wrappedValue: ItemEditorViewModel(item: provider.item))
    }

    private var isCompact: Bool {
        viewLayout.usesCompactDetail
    }

    private var usesCompactEnhancedHeader: Bool {
        guard !viewLayout.isLarge,
              let navigation = frameForParentView[.navigationStack],
              navigation.frame.width > 0
        else { return isCompact }

        return viewLayout.resolving(size: navigation.sizeIncludingSafeArea).usesCompactDetail
    }

    private var isEnhanced: Bool {
        switch itemViewType {
        case .enhanced:
            guard provider.item.backdropImageTags?.isNotEmpty == true else {
                return false
            }

            if usesCompactEnhancedHeader {
                return provider.item.type == .movie
                    || provider.item.type == .series
                    || provider.item.type == .program
                    || provider.item.type == .liveTvProgram
            }

            return provider.item.type != .person && provider.item.type != .season

        case .simple:
            return false
        }
    }

    private var contentGroups: [any ContentGroup] {
        // Hearth Watch (order CLB): a series' page carries its own head (render series-page-head-3)
        if HearthSeriesPage.isSeries(provider.item) {
            return viewModel.groups
        }

        let header: any ContentGroup = switch (isEnhanced, isEnhanced ? usesCompactEnhancedHeader : isCompact) {
        case (true, true):
            CompactEnhancedHeaderContentGroup(provider: provider)
        case (true, false):
            RegularEnhancedHeaderContentGroup(provider: provider)
        case (false, true):
            CompactSimpleHeaderContentGroup(provider: provider)
        case (false, false):
            RegularSimpleHeaderContentGroup(provider: provider)
        }

        return [header] + viewModel.groups
    }

    @ViewBuilder
    private var content: some View {
        if isEnhanced, !viewLayout.isLarge {
            BlurredNavigationBarScrollView(groups: contentGroups)
        } else {
            ContentGroupScrollView(
                provider: provider,
                groups: contentGroups,
                isEnhanced: isEnhanced
            )
        }
    }

    var body: some View {
        let (_, overflow, menu) = buttonConfiguration.resolvedButtons(for: provider)

        GeometryReader { proxy in
            let safeArea = frameForParentView[.navigationStack]?.safeAreaInsets ?? proxy.safeAreaInsets
            let horizontalInsets = EdgeInsets(
                top: 0,
                leading: viewLayout.isLarge ? 0 : safeArea.leading,
                bottom: 0,
                trailing: viewLayout.isLarge ? 0 : safeArea.trailing
            )

            ZStack {
                switch viewModel.state {
                case .content:
                    // Hearth Watch (order EDV): a live channel's page left open closes to line 29's sentence
                    if hearthCloses {
                        HearthHiddenPage(itemID: provider.item.id, live: true) { content }
                    } else {
                        content
                    }

                case .error:
                    // Hearth Watch (order CGI): a kept film's page while the house is unreachable (Play greyed)
                    if HearthKept.showsKeptPage(provider.item) {
                        content
                    } else {
                        // Hearth Watch (order CGK): in Family mode a page that did not load names nothing
                        HearthHiddenPage(itemID: provider.item.id) { // order CPV: a channel's own line
                            viewModel.error.map(ErrorView.init)
                        }
                    }

                case .initial, .refreshing:
                    ProgressView()
                }
            }
            .layoutContainer(size: CGSize(
                width: max(0, proxy.size.width - horizontalInsets.leading - horizontalInsets.trailing),
                height: proxy.size.height
            ))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(horizontalInsets)
            .frame(width: proxy.size.width, height: proxy.size.height)
            .animation(
                viewLayout.isLarge ? nil : .smooth(duration: 0.35),
                value: horizontalInsets
            )
        }
        .ignoresSafeArea(.container, edges: viewLayout.isLarge ? [] : .horizontal)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.linear(duration: 0.2), value: viewModel.state)
        .animation(.linear(duration: 0.2), value: viewModel.background.states)
        .toolbarTitleDisplayMode(.inline)
        // Hearth Watch (order CKB): the hidden page's bar names nothing
        .navigationTitle(HearthHiddenBar.title(
            HearthSeriesPage.barTitle(provider.item), // order CLB: a series' bar holds the back control only
            pageFailed: viewModel.state == .error || hearthCloses,
            kept: HearthKept.showsKeptPage(provider.item)
        ))
        .refreshable {
            await viewModel.background.refresh()
        }
        .onFirstAppear {
            viewModel.refresh()
        }
        // Hearth Watch (order EDV, step 221): Family came while the page is open: ask the house again
        .onChange(of: hearthSwitch.generation) {
            if HearthLiveRule.askPageAgain(family: hearthSwitch.reading?.family ?? false) {
                viewModel.refresh()
            }
        }
        .environmentObject(focusCoordinator)
        .confirmationDialog(
            L10n.deleteItemConfirmationMessage,
            isPresented: $provider.isPresentingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button(
                L10n.confirm,
                role: .destructive,
                action: deleteViewModel.delete
            )

            Button(L10n.cancel, role: .cancel) {}
        }
        .onChange(of: provider.$item.value == nil) { _, isUnavailable in
            if isUnavailable {
                router.dismiss()
            }
        }
        .errorMessage($deleteViewModel.error)
        .errorMessage($provider.actionError)
        #if os(tvOS)
        .toolbarVisibility(.hidden, for: .navigationBar)
        #else
        .toolbarBackground(isEnhanced ? .hidden : .automatic, for: .navigationBar)
        .toolbar {
            if isEnhanced {
                ToolbarItem(placement: .principal) {
                    Color.clear.frame(width: 0, height: 0)
                }
            }
        }
        .navigationBarMenuButton(
            isLoading: viewModel.background.is(.refreshing),
            isHidden: (overflow.isEmpty && menu.isEmpty) || hearthCloses
        ) {
            ItemActionButtons.MenuContent(
                provider: provider,
                buttons: overflow,
                menuButtons: menu
            )
        }
        #endif
    }
}
