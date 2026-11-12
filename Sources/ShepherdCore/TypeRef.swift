import Foundation
import UniformTypeIdentifiers

/// A reference to a file type, written the same way duti does:
/// a leading dot means a filename extension (`.md`), anything else is a UTI (`public.jpeg`).
/// A bare word without any dot (`md`) is treated as an extension.
public struct TypeRef: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    public let raw: String

    public init?(_ string: String) {
        var value = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains(where: { $0.isWhitespace || $0 == "/" }) else { return nil }
        if value.hasPrefix(".") {
            value = value.lowercased()
            guard value.count > 1, !value.dropFirst().hasPrefix(".") else { return nil }
        } else if !value.contains(".") {
            value = "." + value.lowercased()
        }
        raw = value
    }

    public var isExtension: Bool { raw.hasPrefix(".") }

    /// The extension without its leading dot, or nil for UTIs.
    public var fileExtension: String? { isExtension ? String(raw.dropFirst()) : nil }

    /// The resolved uniform type. Unknown extensions resolve to a dynamic (`dyn.…`) type;
    /// unknown UTIs resolve to nil.
    public var utType: UTType? {
        if let ext = fileExtension { return UTType(filenameExtension: ext) }
        return UTType(raw)
    }

    /// The UTI identifier this reference resolves to, if any.
    public var resolvedIdentifier: String? { utType?.identifier }

    public var isDynamic: Bool { resolvedIdentifier?.hasPrefix("dyn.") ?? false }

    public var description: String { raw }

    public static func < (lhs: TypeRef, rhs: TypeRef) -> Bool { lhs.raw < rhs.raw }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        guard let ref = TypeRef(string) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid type reference '\(string)'")
        }
        self = ref
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(raw)
    }
}

/// URL schemes whose change makes macOS show a confirmation dialog.
public enum URLSchemes {
    public static let requiringConfirmation: Set<String> = ["http", "https"]

    public static func normalize(_ scheme: String) -> String? {
        var value = scheme.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value.hasSuffix("://") { value.removeLast(3) } else if value.hasSuffix(":") { value.removeLast() }
        guard let first = value.first, first.isLetter,
              value.allSatisfy({ $0.isLetter || $0.isNumber || "+-.".contains($0) }) else { return nil }
        return value
    }
}
