import ReadiumNavigator
import ReadiumShared
import SwiftData
import SwiftUI
import XCTest

@testable import AIReader

@MainActor
final class EPUBAppearanceTests: XCTestCase {
    func testAllPresetsInLight() throws { try checkPresets(in: .light) }
    func testAllPresetsInDark() throws { try checkPresets(in: .dark) }

    private func checkPresets(in scheme: ColorScheme) throws {
        let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
        for theme in ReaderTheme.allCases {
            let label = "\(theme) / \(scheme)"
            let expected: ReadiumNavigator.Theme = switch theme {
            case .quiet: .dark
            case .calm: .sepia
            case .focus: .light
            case .original, .paper, .bold: scheme == .dark ? .dark : .light
            }
            let preferences = theme.readiumAppearance(in: scheme)
            let paper = try XCTUnwrap(ReadiumNavigator.Color(uiColor: theme.backgroundUIColor.resolvedColor(with: traits)))
            let ink = try XCTUnwrap(ReadiumNavigator.Color(uiColor: theme.foregroundUIColor.resolvedColor(with: traits)))
            XCTAssertEqual(preferences.theme, expected, label)
            XCTAssertEqual(preferences.backgroundColor, paper, label)
            XCTAssertEqual(preferences.textColor, ink, label)
            XCTAssertEqual(theme.chromeColorScheme ?? scheme, expected == .dark ? .dark : .light, label)
            XCTAssertNil(preferences.imageFilter, label)
        }
    }
}

extension EPUBAppearanceTests {
    /// 直接提供内存出版物，保留阅读页 → SwiftUI 桥接 → Readium → WebKit 的完整外观更新路径。
    func testOpenReaderTracksSystemAppearanceWithoutReplacingNavigator() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let defaultsName = "EPUBAppearanceTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: defaultsName))
        defer {
            window.isHidden = true
            window.rootViewController = nil
            defaults.removePersistentDomain(forName: defaultsName)
        }
        defaults.set(ReaderTheme.paper.rawValue, forKey: "reader.theme")
        let book = Book(title: "外观测试", format: .epub, storedFileName: "\(UUID()).epub")
        let store = try ModelContainer(
            for: Book.self, ReadingProgress.self, ListeningProgress.self, ReadingBookmark.self, ProcessingTask.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        store.mainContext.insert(book)
        let page = ReadiumShared.Link(href: "sample.xhtml", mediaType: .xhtml)
        let html = """
        <html xmlns="http://www.w3.org/1999/xhtml" lang="zh"><head><title>样本</title>
        <style>body { background: white; color: black; }</style></head>
        <body><p id="sample">切换外观时不应更换阅读页。</p></body></html>
        """
        let publication = Publication(
            manifest: Manifest(readingOrder: [page]),
            container: SingleResourceContainer(resource: DataResource(string: html), at: page.url())
        )
        // 模拟异步开书时拿到旧外观，挂载时系统已经切换到深色。
        let initial = ReaderTheme.paper.readiumAppearance(in: .light)
        let navigator = try EPUBNavigatorViewController(
            publication: publication, initialLocation: nil, config: .init(preferences: initial)
        )
        let container = ReaderEPUBNavigatorContainer(navigator: navigator)
        container.appliedPreferences = initial
        let reader = BookReaderView(book: book, epubContainer: container, epubNavigator: navigator, isLoading: false)
            .modelContainer(store)
            .defaultAppStorage(defaults)
            .environmentObject(ReadingPlaybackController(preferencesStore: SpeechPreferencesStore(defaults: defaults)))
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = UIHostingController(rootView: reader)
        window.isHidden = false

        var firstDocument: Double?
        let changes: [(ReaderTheme, ColorScheme)] = [(.paper, .dark), (.paper, .light), (.paper, .dark)]
            + ReaderTheme.allCases.filter { $0 != .paper }.flatMap { [($0, ColorScheme.dark), ($0, .light)] }
        for (theme, scheme) in changes {
            defaults.set(theme.rawValue, forKey: "reader.theme")
            window.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
            let expected = theme.readiumAppearance(in: scheme)
            let paper = try XCTUnwrap(expected.backgroundColor)
            let ink = try XCTUnwrap(expected.textColor)
            let script = """
            (() => {
                const p = document.getElementById('sample');
                if (!p) return false;
                const matches = getComputedStyle(document.documentElement).backgroundColor === '\(rgb(paper))'
                    && getComputedStyle(document.body).backgroundColor === 'rgba(0, 0, 0, 0)'
                    && getComputedStyle(p).color === '\(rgb(ink))';
                return matches ? performance.timeOrigin : null;
            })()
            """
            var document: Double?
            for _ in 0..<100 {
                if navigator.settings.theme == expected.theme,
                   let result = try? await navigator.evaluateJavaScript(script).get(),
                   let origin = result as? Double, origin > 0 {
                    document = origin
                    break
                }
                try await Task.sleep(for: .milliseconds(50))
            }
            let origin = try XCTUnwrap(document, "\(theme) / \(scheme) 下 WebKit 正文颜色未同步")
            if let firstDocument {
                XCTAssertEqual(origin, firstDocument, "外观改变不应重新加载 HTML")
            } else {
                firstDocument = origin
            }
            XCTAssertTrue(navigator.view.window === window)
            XCTAssertEqual(navigator.settings.effectiveBackgroundColor, paper)
            XCTAssertEqual(navigator.settings.textColor, ink)
            XCTAssertEqual(navigator.settings.publisherStyles, false)
            XCTAssertEqual(navigator.view.backgroundColor, paper.uiColor)
        }

        // 与外观共用原位提交路径，排版变化不应漏交或丢失之前的颜色。
        let originalSize = navigator.settings.fontSize
        let originalInk = navigator.settings.textColor
        defaults.set(1.25, forKey: "reader.fontScale")
        for _ in 0..<50 {
            if navigator.settings.fontSize != originalSize { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        XCTAssertEqual(navigator.settings.fontSize, originalSize * 1.25, accuracy: 0.001)
        XCTAssertEqual(navigator.settings.textColor, originalInk)
    }

    private func rgb(_ color: ReadiumNavigator.Color) -> String {
        let value = color.rawValue
        return "rgb(\(value >> 16), \((value >> 8) & 255), \(value & 255))"
    }
}
