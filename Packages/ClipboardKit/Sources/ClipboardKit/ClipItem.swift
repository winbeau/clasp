import Foundation

/// 一条剪贴板历史。文本项的内容在 `text` 里；图片项的内容是 store 目录下 images/ 里的 PNG 文件。
public struct ClipItem: Identifiable, Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case text, image }

    public let id: UUID
    public let kind: Kind
    /// 文本项的全文；图片项为 nil。
    public var text: String?
    /// 图片项在 images/ 目录下的文件名（<uuid>.png）；文本项为 nil。
    public var imageFile: String?
    /// 图片像素尺寸；文本项为 0。
    public var pixelWidth: Int
    public var pixelHeight: Int
    /// 内容字节数（文本按 UTF-8，图片按 PNG 文件大小）。
    public var byteSize: Int
    /// 内容的 SHA-256 十六进制串，用于去重。
    public var contentHash: String
    public var sourceBundleID: String?
    public var sourceAppName: String?
    /// 最近一次被复制/使用的时间。
    public var date: Date
    /// 置顶项排在最前，且不受数量上限和「清空」影响。
    public var isPinned: Bool

    public init(id: UUID = UUID(), kind: Kind, text: String? = nil, imageFile: String? = nil,
                pixelWidth: Int = 0, pixelHeight: Int = 0, byteSize: Int, contentHash: String,
                sourceBundleID: String? = nil, sourceAppName: String? = nil,
                date: Date = Date(), isPinned: Bool = false) {
        self.id = id
        self.kind = kind
        self.text = text
        self.imageFile = imageFile
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.byteSize = byteSize
        self.contentHash = contentHash
        self.sourceBundleID = sourceBundleID
        self.sourceAppName = sourceAppName
        self.date = date
        self.isPinned = isPinned
    }
}
