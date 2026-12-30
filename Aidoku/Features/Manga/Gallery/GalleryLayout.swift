import UIKit

/// The two ways gallery lists are drawn, named after the website's own views.
enum GalleryLayout: String, CaseIterable {
    /// Two columns of covers with the title and main details below.
    case thumbnail
    /// One gallery per row, with its tags.
    case extended

    static let key = "Gallery.layout"

    /// The sources whose lists are galleries with the details these views need.
    static func isUsed(by sourceKey: String) -> Bool {
        sourceKey == FavoriteSite.source || sourceKey == "multi.koakuma"
    }

    static var current: GalleryLayout {
        UserDefaults.standard.string(forKey: key).flatMap { GalleryLayout(rawValue: $0) } ?? .thumbnail
    }

    var title: String {
        switch self {
            case .thumbnail: "Thumbnail"
            case .extended: "Extended"
        }
    }

    var symbol: String {
        switch self {
            case .thumbnail: "square.grid.2x2"
            case .extended: "rectangle.grid.1x2"
        }
    }

    func select() {
        UserDefaults.standard.set(rawValue, forKey: Self.key)
        NotificationCenter.default.post(name: Notification.Name(Self.key), object: nil)
    }
}

/// The navigation bar button that switches between the two views.
final class GalleryLayoutButton: UIBarButtonItem {
    /// Only the covers of E-Hentai and ExHentai are small enough to need sharpening.
    init(sharpens: Bool) {
        super.init()
        title = "View"
        menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { completion in
                completion(Self.items(sharpens: sharpens))
            }
        ])
        showCurrent()
        NotificationCenter.default.addObserver(
            self, selector: #selector(showCurrent), name: Notification.Name(GalleryLayout.key), object: nil
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func showCurrent() {
        image = UIImage(systemName: GalleryLayout.current.symbol)
    }

    private static func items(sharpens showsSharpen: Bool) -> [UIMenuElement] {
        let current = GalleryLayout.current
        let layouts = GalleryLayout.allCases.map { layout in
            UIAction(
                title: layout.title,
                image: UIImage(systemName: layout.symbol),
                state: layout == current ? .on : .off
            ) { _ in
                layout.select()
            }
        }
        let menu = UIMenu(options: [.displayInline, .singleSelection], children: layouts)
        guard showsSharpen else { return [menu] }
        let sharpens = FavoriteCoverLoader.sharpens
        let covers = UIAction(
            title: "Sharpen Covers",
            image: UIImage(systemName: "wand.and.stars"),
            state: sharpens ? .on : .off
        ) { _ in
            FavoriteCoverLoader.setSharpens(!sharpens)
        }
        return [menu, UIMenu(options: .displayInline, children: [covers])]
    }
}
