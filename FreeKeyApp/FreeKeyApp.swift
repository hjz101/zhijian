import KeyboardCore
import SwiftUI

@main
struct FreeKeyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

private struct ContentView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "keyboard")
                .font(.system(size: 40))
                .foregroundStyle(.tint)
            Text("FreeKey")
                .font(.title2.bold())
            Text("请在「系统设置 → 通用 → 键盘 → 键盘」中添加 FreeKey")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
    }
}
