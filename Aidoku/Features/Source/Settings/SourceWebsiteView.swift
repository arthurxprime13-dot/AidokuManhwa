import AidokuRunner
import SwiftUI

/// A source's website in the source's own session, for the checks only a person should pass.
struct SourceWebsiteView: View {
    struct Page {
        let title: String
        let url: URL
    }

    let page: Page
    let sourceKey: String
    let close: () -> Void

    @State private var reload = false

    /// The page behind a source's web login setting. Before iOS 17 the source can't use that session.
    static func page(for source: AidokuRunner.Source?) -> Page? {
        guard #available(iOS 17.0, *), let source else { return nil }
        for setting in source.staticSettings {
            guard case let .group(group) = setting.value else { continue }
            for item in group.items {
                guard case let .login(login) = item.value, login.method == .web,
                      let link = login.url, let url = URL(string: link), url.scheme == "https" else { continue }
                return Page(title: item.title, url: url)
            }
        }
        return nil
    }

    var body: some View {
        PlatformNavigationStack {
            WebView(page.url, key: sourceKey, reloadToggle: $reload)
                .edgesIgnoringSafeArea(.bottom)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        CloseButton(action: close)
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            reload = true
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
                .navigationTitle(page.title)
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}
