import AppKit
import CmdThatCore
import SwiftUI

// MARK: Overview (cmd+`)

struct OverviewViewState {
    struct Card: Identifiable {
        let id: CGWindowID
        let title: String
        let isMinimized: Bool
        let thumbnail: NSImage?
        let mark: WindowMark?
        /// Its place in the tile layout (T), from 1.
        let tile: Int?
        /// The pin slot (1–9) it is pinned to.
        let pin: Int?
    }

    var appName = ""
    var appIcon: NSImage?
    var cards: [Card] = []
    /// The selected card; nil when the pointer rests on the backdrop and nothing is selected.
    var selected: Int?
    var columns: Int = 1
    var cardWidth: CGFloat = 280
    var quitApp = false
    var tilePreview: TilePreview?
}

struct OverviewView: View {
    var state: OverviewViewState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if state.cards.isEmpty {
                Text("No windows on this Space")
                    .foregroundStyle(.secondary)
                    .frame(width: 320, height: 80)
            } else {
                grid
            }
            if let preview = state.tilePreview, !state.quitApp {
                TilePreviewView(preview: preview)
            }
            footer
        }
        .padding(16)
        .fixedSize()
    }

    private var header: some View {
        HStack(spacing: 8) {
            if let icon = state.appIcon {
                Image(nsImage: icon).resizable().frame(width: 22, height: 22)
            }
            Text(state.appName).font(.system(size: 14, weight: .semibold))
            Spacer(minLength: 20)
            if state.quitApp {
                Label("Quits on release", systemImage: "power")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Capsule().fill(Color.red.opacity(0.85)))
                    .foregroundStyle(.white)
            }
        }
    }

    private var grid: some View {
        let rows = stride(from: 0, to: state.cards.count, by: state.columns).map {
            Array(state.cards.indices[$0..<min($0 + state.columns, state.cards.count)])
        }
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(rows, id: \.first) { row in
                HStack(alignment: .top, spacing: 10) {
                    ForEach(row, id: \.self) { card(state.cards[$0], selected: $0 == state.selected) }
                }
                // Keep the gap above each row hoverable only as far as its last card.
                .padding(.top, row.first == 0 ? 0 : 10)
                .pointerRegion(.group)
            }
        }
        .opacity(state.quitApp ? 0.45 : 1)
    }

    private func card(_ card: OverviewViewState.Card, selected: Bool) -> some View {
        let w = state.cardWidth
        let h = (w * 0.625).rounded()
        return VStack(alignment: .leading, spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.black.opacity(0.25))
                if let image = card.thumbnail {
                    Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit).padding(4)
                } else if let icon = state.appIcon {
                    Image(nsImage: icon).resizable().frame(width: h * 0.4, height: h * 0.4).opacity(0.7)
                }
                if card.isMinimized && card.mark == nil {
                    Image(systemName: "minus.rectangle.fill")
                        .font(.system(size: 14))
                        .padding(6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .foregroundStyle(.white.opacity(0.85))
                }
            }
            .frame(width: w, height: h)
            .opacity(card.mark != nil ? 0.35 : (card.isMinimized ? 0.7 : 1))
            .overlay {
                if let mark = card.mark { badge(mark) }
            }
            .overlay(alignment: .topLeading) {
                if let n = card.tile { TileBadge(number: n, scale: 1.15).padding(8) }
            }
            .overlay(alignment: .bottomLeading) {
                if let n = card.pin { PinBadge(slot: n, scale: 1.15).padding(8) }
            }
            Text(card.title.isEmpty ? "Untitled window" : card.title)
                .font(.system(size: 12, weight: selected ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: w, alignment: .leading)
                .strikethrough(card.mark == .close)
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 3)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(selected ? Color.white.opacity(0.12) : .clear))
        )
        .pointerRegion(.item(.window(card.id)))
    }

    private func badge(_ mark: WindowMark) -> some View {
        let (text, symbol, color): (String, String, Color) = switch mark {
        case .minimize: ("Minimize", "minus.circle.fill", .orange)
        case .close: ("Close", "xmark.circle.fill", .red)
        }
        return Label(text, systemImage: symbol)
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(color.opacity(0.9)))
            .foregroundStyle(.white)
    }

    private var footer: some View {
        Text("←→↑↓ / hjkl select   M minimize   W close   T tile   1–9 pin   Q quit app   esc cancel   release ⌘ to apply")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
    }
}
