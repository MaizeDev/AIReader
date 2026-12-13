import Foundation

/// 出版物的目录条目（EPUB 的 nav / NCX 目录）。
///
/// 只保存可 `Sendable` 的字符串与层级：Readium 的 `Locator` 以 JSON 往返，
/// 直接存字符串既能跨任务传递，也能在跳转时还原，不必把非 Sendable 对象带出服务层。
struct PublicationContentsItem: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    /// 缩进层级，0 为顶层。过深的目录在手机上无法阅读，统一夹到 4 层。
    let depth: Int
    /// Readium locator 的 JSON 表示；nil 表示这条目录项定位失败。
    let locatorJSON: String?

    init(id: UUID = UUID(), title: String, depth: Int, locatorJSON: String?) {
        self.id = id
        self.title = title
        self.depth = min(max(depth, 0), 4)
        self.locatorJSON = locatorJSON
    }

    /// 层级对应的前导缩进，供列表排版使用。
    var indentation: Int { depth * 14 }
}

/// 目录树的中间表示。
///
/// Readium 的 `Link` 不是 `Sendable`，服务层先把需要的字段摘成这棵树，
/// 再由 `PublicationContentsFlattener` 摊平——摊平规则是纯函数，便于单元测试。
struct ContentsNode: Equatable, Sendable {
    let title: String
    let locatorJSON: String?
    var children: [ContentsNode] = []
}

enum PublicationContentsFlattener {
    static let defaultMaximumItems = 500
    static let defaultMaximumDepth = 4

    /// 深度优先摊平目录树。
    ///
    /// - 没有标题的分组节点不入列表，但它的子项照常挂在原来的层级上，
    ///   否则「第一部 → 第一章」会整体多缩进一级。
    /// - 条目数达到上限后直接停止，避免病态 NCX 把列表撑爆。
    static func flatten(
        _ nodes: [ContentsNode],
        maximumItems: Int = defaultMaximumItems,
        maximumDepth: Int = defaultMaximumDepth
    ) -> [PublicationContentsItem] {
        var items: [PublicationContentsItem] = []

        func walk(_ nodes: [ContentsNode], depth: Int) {
            for node in nodes {
                guard items.count < maximumItems else { return }
                let title = node.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if title.isEmpty {
                    walk(node.children, depth: depth)
                    continue
                }
                items.append(PublicationContentsItem(
                    title: title,
                    depth: min(depth, maximumDepth),
                    locatorJSON: node.locatorJSON
                ))
                walk(node.children, depth: depth + 1)
            }
        }

        walk(nodes, depth: 0)
        return items
    }
}
