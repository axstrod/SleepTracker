import SleepKit
import SwiftUI

/// Log factors for a night (caffeine, alcohol, …). Workout tags are added automatically from Apple Health.
struct HabitTagsCard: View {
    let night: NightID
    var title = "Tags"
    var subtitle: String?
    @Environment(SleepDataStore.self) private var store
    @Environment(AppPreferences.self) private var preferences
    @State private var addingTag = false
    @State private var newTagName = ""

    private var manual: Set<String> { store.manualTags[night] ?? [] }
    private var automatic: Set<String> { (store.tagsByNight[night] ?? []).subtracting(manual) }

    var body: some View {
        Card(title: title, symbol: "tag.fill") {
            Button { addingTag = true } label: { Image(systemName: "plus") }
                .accessibilityLabel("Add a custom tag")
        } content: {
            if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary) }
            FlowLayout(spacing: 8) {
                ForEach(preferences.allTags.filter { !$0.isAutomatic }) { tag in
                    let on = manual.contains(tag.id)
                    Button {
                        var updated = manual
                        if on { updated.remove(tag.id) } else { updated.insert(tag.id) }
                        Task { await store.setTags(updated, for: night) }
                    } label: {
                        Label(tag.name, systemImage: tag.symbol)
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(on ? Theme.accent : Color(.tertiarySystemFill), in: Capsule())
                            .foregroundStyle(on ? .white : .primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
                ForEach(preferences.allTags.filter { automatic.contains($0.id) }) { tag in
                    Label(tag.name, systemImage: tag.symbol)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color.green.opacity(0.15), in: Capsule())
                        .foregroundStyle(.green)
                        .accessibilityLabel("\(tag.name), added automatically from Apple Health")
                }
            }
            Text("Tags feed the \"What affects your sleep\" comparisons in Trends. Green tags come from workouts in Apple Health.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .alert("New tag", isPresented: $addingTag) {
            TextField("Name", text: $newTagName)
            Button("Add") {
                let name = newTagName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty {
                    preferences.customTags.append(HabitTag(id: "custom-\(UUID().uuidString.prefix(8))", name: name, symbol: "tag"))
                }
                newTagName = ""
            }
            Button("Cancel", role: .cancel) { newTagName = "" }
        }
    }
}

/// Wraps chips onto as many lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
