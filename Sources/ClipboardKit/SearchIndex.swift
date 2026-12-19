import Foundation

/// 历史搜索用的缓存：每条文本转成小写后的 UTF-8 字节，第一次被搜到时才生成。
/// 搜索是在字节上找子串（memmem），比逐条做区分语言环境的字符串比较快两个数量级。
/// 只在主线程使用。
final class SearchIndex {
    private var folded: [UUID: ContiguousArray<UInt8>] = [:]

    func removeAll() {
        folded.removeAll(keepingCapacity: false)
    }

    func filter(_ items: [ClipItem], query: String, kind: ClipItem.Kind?) -> [ClipItem] {
        let needle = ContiguousArray(query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().utf8)
        if needle.isEmpty {
            guard let kind else { return items }
            return items.filter { $0.kind == kind }
        }
        // 已经不在历史里的条目不再占着缓存。
        if folded.count > items.count + 64 {
            let alive = Set(items.map(\.id))
            folded = folded.filter { alive.contains($0.key) }
        }
        return items.filter { item in
            if let kind, item.kind != kind { return false }
            switch item.kind {
            case .text:
                return Self.contains(bytes(for: item), needle)
            case .image:
                // 图片只按来源应用的名字匹配，名字很短，不值得缓存。
                return Self.contains(ContiguousArray((item.sourceAppName ?? "").lowercased().utf8), needle)
            }
        }
    }

    private func bytes(for item: ClipItem) -> ContiguousArray<UInt8> {
        if let cached = folded[item.id] { return cached }
        let bytes = ContiguousArray((item.text ?? "").lowercased().utf8)
        folded[item.id] = bytes
        return bytes
    }

    private static func contains(_ haystack: ContiguousArray<UInt8>, _ needle: ContiguousArray<UInt8>) -> Bool {
        guard haystack.count >= needle.count else { return false }
        return haystack.withUnsafeBytes { h in
            needle.withUnsafeBytes { n in
                memmem(h.baseAddress, h.count, n.baseAddress, n.count) != nil
            }
        }
    }
}
