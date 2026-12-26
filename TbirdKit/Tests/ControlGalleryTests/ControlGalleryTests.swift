import AppKit
import SwiftUI
import Testing
@testable import ControlGallery

@MainActor
@Test(arguments: GalleryPage.allCases)
func everyPageShowsSomething(page: GalleryPage) {
    let view = NSHostingView(rootView: VStack { page.content }.frame(width: 700))
    #expect(view.fittingSize.height > 200)
    #expect(NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil) != nil)
}
