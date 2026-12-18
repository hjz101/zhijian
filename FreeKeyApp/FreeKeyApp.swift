import KeyboardCore
import SwiftUI

@main
struct FreeKeyApp: App {
    @State private var galleryStore = PresetGalleryStore()

    var body: some Scene {
        WindowGroup {
            GalleryView(store: galleryStore)
                .onOpenURL { url in
                    _ = try? galleryStore.importKBPack(from: url)
                }
        }
    }
}
