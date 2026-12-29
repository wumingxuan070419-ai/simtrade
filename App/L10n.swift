import Foundation

/// 全 App 中英双语，跟随手机系统语言。
/// 静态文案走 en.lproj/Localizable.strings（SwiftUI 自动本地化）；
/// 动态拼出来的消息（toast/提醒/成交记录等）用这里按模板翻译：
/// 先精确匹配，再按带 {X} 占位的模板匹配，把数字/币种原样填回去。
/// 中文系统原样返回，内部逻辑字符串（止盈/强平判断等）不改。
enum L10n {
    static var isChinese: Bool { CoinInfoStore.isChineseSystem }

    static func t(_ text: String) -> String {
        if isChinese || text.isEmpty { return text }
        if let exact = table[text] { return exact }
        for (regex, template) in templates {
            guard let match = regex.firstMatch(
                    in: text, range: NSRange(text.startIndex..., in: text))
            else { continue }
            var result = template
            for i in 1..<match.numberOfRanges {
                guard let range = Range(match.range(at: i), in: text) else { continue }
                if let slot = result.range(of: "{X}") {
                    result.replaceSubrange(slot, with: String(text[range]))
                }
            }
            return result
        }
        return text
    }

    /// 英文表从 Localizable.strings 读（key 是中文原文，{X} 模板同理）。
    private static let table: [String: String] = {
        guard let path = Bundle.main.path(
                forResource: "Localizable", ofType: "strings",
                inDirectory: nil, forLocalization: "en"),
              let dict = NSDictionary(contentsOfFile: path)
                as? [String: String] else { return [:] }
        return dict
    }()

    private static let templates: [(NSRegularExpression, String)] = {
        table.filter { $0.key.contains("{X}") }
            .sorted { $0.key.count > $1.key.count }
            .compactMap { key, value in
                let pattern = "^" + key
                    .components(separatedBy: "{X}")
                    .map { NSRegularExpression.escapedPattern(for: $0) }
                    .joined(separator: "(.+?)") + "$"
                guard let regex = try? NSRegularExpression(pattern: pattern)
                else { return nil }
                return (regex, value)
            }
    }()
}
