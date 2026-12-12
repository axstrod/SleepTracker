import Foundation

/// Where a record came from.
public enum Provenance: String, Codable, Sendable, Hashable, CaseIterable {
    /// Read live from HealthKit.
    case healthKit
    /// Parsed from an Apple Health `export.xml` file.
    case healthExport
    /// Estimated by this app from the iPhone's motion sensor (and optionally sound).
    case iPhoneEstimate

    public var isMeasuredByWearable: Bool { self != .iPhoneEstimate }

    public var displayName: String {
        switch self {
        case .healthKit: "Apple Health (live)"
        case .healthExport: "Apple Health export"
        case .iPhoneEstimate: "iPhone estimate"
        }
    }
}

/// The app or device that wrote a record.
public struct SourceInfo: Codable, Sendable, Hashable {
    public var name: String
    public var bundleIdentifier: String?
    /// Hardware identifier such as "Watch7,1" when known.
    public var productType: String?
    public var provenance: Provenance

    public init(name: String, bundleIdentifier: String? = nil, productType: String? = nil, provenance: Provenance) {
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.productType = productType
        self.provenance = provenance
    }

    /// Stable identifier used for source preferences. Live and exported copies of the same
    /// source share a key so a preference applies to both.
    public var preferenceKey: String { bundleIdentifier ?? name }

    public var isAppleWatch: Bool {
        if let productType, productType.hasPrefix("Watch") { return true }
        return name.localizedCaseInsensitiveContains("watch") && (bundleIdentifier?.hasPrefix("com.apple") ?? true)
    }

    /// Two records come from the same source when name, bundle and provenance match. The hardware
    /// identifier is descriptive only: exports omit it on some records, and it must not split a night.
    public static func == (lhs: SourceInfo, rhs: SourceInfo) -> Bool {
        lhs.name == rhs.name && lhs.bundleIdentifier == rhs.bundleIdentifier && lhs.provenance == rhs.provenance
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(name)
        hasher.combine(bundleIdentifier)
        hasher.combine(provenance)
    }

    public static let iPhoneEstimate = SourceInfo(
        name: "This iPhone (estimated)",
        bundleIdentifier: "local.sleeptracker.estimate",
        productType: nil,
        provenance: .iPhoneEstimate
    )
}
