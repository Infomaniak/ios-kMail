/*
 Infomaniak Mail - iOS App
 Copyright (C) 2024 Infomaniak Network SA

 This program is free software: you can redistribute it and/or modify
 it under the terms of the GNU General Public License as published by
 the Free Software Foundation, either version 3 of the License, or
 (at your option) any later version.

 This program is distributed in the hope that it will be useful,
 but WITHOUT ANY WARRANTY; without even the implied warranty of
 MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
 GNU General Public License for more details.

 You should have received a copy of the GNU General Public License
 along with this program. If not, see <http://www.gnu.org/licenses/>.
 */

import InfomaniakOnboarding
import Lottie
import MailCore
import MailResources
import SwiftUI

struct WaveView<BottomView: View>: View {
    @AppStorage(UserDefaults.shared.key(.accentColor)) private var accentColor = DefaultPreferences.accentColor

    @Environment(\.colorScheme) private var colorScheme

    @Binding var selectedSlide: Int

    let isScrollEnabled: Bool
    let isPageIndicatorHidden: Bool
    let slides: [Slide]
    let headerImage: Image?

    let dismissHandler: (() -> Void)?

    let shouldAnimateBottomViewForIndex: (Int) -> Bool
    @ViewBuilder var bottomView: (Int) -> BottomView

    private var backgroundTintColor: Color {
        colorScheme == .dark ? MailResourcesAsset.backgroundSecondaryColor.swiftUIColor : accentColor.secondary.swiftUIColor
    }

    private var themedSlides: [Slide] {
        slides.map { slide in
            Slide(
                backgroundImage: slide.backgroundImage,
                backgroundImageTintColor: backgroundTintColor,
                content: themedContent(slide.content),
                bottomView: slide.bottomView
            )
        }
    }

    init(
        slides: [Slide],
        selectedSlide: Binding<Int>,
        isScrollEnabled: Bool = true,
        isPageIndicatorHidden: Bool = false,
        headerImage: Image? = MailResourcesAsset.logoText.swiftUIImage,
        dismissHandler: (() -> Void)? = nil,
        shouldAnimateBottomViewForIndex: @escaping (Int) -> Bool = { _ in return false },
        @ViewBuilder bottomView: @escaping (Int) -> BottomView
    ) {
        self.slides = slides
        self.headerImage = headerImage
        _selectedSlide = selectedSlide
        self.isScrollEnabled = isScrollEnabled
        self.dismissHandler = dismissHandler
        self.shouldAnimateBottomViewForIndex = shouldAnimateBottomViewForIndex
        self.bottomView = bottomView
        self.isPageIndicatorHidden = isPageIndicatorHidden
    }

    var body: some View {
        OnboardingCarouselView(
            configuration: OnboardingConfiguration(
                headerImage: headerImage,
                slides: themedSlides,
                pageIndicatorColor: accentColor.primary.swiftUIColor,
                isScrollEnabled: isScrollEnabled,
                dismissHandler: dismissHandler,
                isPageIndicatorHidden: isPageIndicatorHidden
            ),
            selectedSlide: $selectedSlide,
            shouldAnimateBottomViewForIndex: shouldAnimateBottomViewForIndex,
            bottomView: bottomView
        )
    }

    private func themedContent(_ content: SlideContent) -> SlideContent {
        guard case .animation(let configuration) = content else { return content }
        return .animation(IKLottieConfiguration(
            id: configuration.id,
            filename: configuration.filename,
            bundle: configuration.bundle,
            animationType: configuration.animationType,
            loopMode: configuration.loopMode,
            contentMode: configuration.contentMode,
            loopFrameStart: configuration.loopFrameStart,
            loopFrameEnd: configuration.loopFrameEnd,
            lottieConfiguration: configuration.lottieConfiguration
        ) { animationView in
            animationView.traitCollection.performAsCurrent {
                animationView.applyOnboardingColors(configuration: configuration)
            }
        })
    }
}
