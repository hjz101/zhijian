import KeyboardCore
import SwiftUI

@main
struct FreeKeyApp: App {
    @State private var galleryStore = PresetGalleryStore()

    var body: some Scene {
        WindowGroup {
            GalleryView(store: galleryStore)
                .onOpenURL { url in
                    if url.pathExtension.lowercased() == "freekeybackup" {
                        galleryStore.pendingBackupURL = url
                    } else {
                        _ = try? galleryStore.importKBPack(from: url)
                    }
                }
        }
    }
}
