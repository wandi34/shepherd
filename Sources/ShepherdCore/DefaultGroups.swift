import Foundation

public enum DefaultGroups {
    public static func make() -> [FileGroup] {
        func group(_ name: String, _ symbol: String, _ items: [String]) -> FileGroup {
            FileGroup(name: name, symbol: symbol, items: items.compactMap(TypeRef.init))
        }
        return [
            group("Images", "photo", [".jpg", ".jpeg", ".png", ".gif", ".heic", ".webp", ".tiff", ".bmp", ".svg"]),
            group("Video", "film", [".mp4", ".mov", ".m4v", ".mkv", ".avi", ".webm"]),
            group("Audio", "music.note", [".mp3", ".m4a", ".wav", ".aiff", ".flac", ".ogg"]),
            group("Text & Markdown", "doc.plaintext", [".txt", ".md", ".markdown", ".log"]),
            group("Source Code", "chevron.left.forwardslash.chevron.right", [
                ".swift", ".py", ".js", ".ts", ".json", ".yaml", ".yml", ".toml", ".sh",
                ".c", ".h", ".cpp", ".go", ".rs", ".rb", ".java", ".xml", ".css",
            ]),
            group("Documents", "doc.richtext", [".pdf", ".rtf", ".doc", ".docx", ".odt", ".pages"]),
            group("Spreadsheets & Slides", "tablecells", [".csv", ".xls", ".xlsx", ".numbers", ".ppt", ".pptx", ".key"]),
            group("Archives", "archivebox", [".zip", ".tar", ".gz", ".tgz", ".bz2", ".xz", ".7z", ".rar"]),
            group("Web Documents", "globe", [".html", ".htm"]),
        ]
    }

    /// SF Symbols offered when editing a group.
    public static let symbols = [
        "folder", "photo", "film", "music.note", "doc.plaintext", "doc.richtext",
        "chevron.left.forwardslash.chevron.right", "tablecells", "archivebox", "globe",
        "book", "paintbrush", "cube", "terminal", "gearshape", "star",
    ]
}
