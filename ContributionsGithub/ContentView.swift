import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Contributions", systemImage: "square.grid.3x3.fill")
                .font(.title2.bold())

            Text("This app is only used to install the GitHub contribution chart widget.")

            VStack(alignment: .leading, spacing: 6) {
                Text("1. Right-click on the desktop → Edit widget")
                Text("2. Search for ‘GitHub Contributions’ and drag it onto your desktop")
                Text("3. Right-click on the widget → Edit widget → enter your username")
            }
            .foregroundStyle(.secondary)

            Text("You can close this window: the widget will continue to work.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
        }
        .padding(24)
        .frame(width: 440, alignment: .leading)
    }
}

#Preview {
    ContentView()
}

