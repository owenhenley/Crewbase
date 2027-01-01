import AppKit
import Foundation
import SwiftUI

struct PillView: View {
    let text: String
    let tint: Color
    let foreground: Color
    let backgroundOpacity: Double

    init(
        text: String,
        tint: Color,
        foreground: Color? = nil,
        backgroundOpacity: Double = 0.15
    ) {
        self.text = text
        self.tint = tint
        self.foreground = foreground ?? tint
        self.backgroundOpacity = backgroundOpacity
    }

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .foregroundStyle(foreground)
            .background(tint.opacity(backgroundOpacity), in: Capsule())
    }
}

struct StyleChipsView: View {
    let styles: [String]

    var body: some View {
        if styles.isEmpty {
            Text("—")
                .foregroundStyle(.secondary)
        } else {
            HStack(spacing: 4) {
                ForEach(styles, id: \.self) { style in
                    PillView(
                        text: style,
                        tint: .secondary,
                        foreground: Color(nsColor: .labelColor),
                        backgroundOpacity: 0.12
                    )
                }
            }
            .lineLimit(1)
        }
    }
}

struct PriorityMenu: View {
    @Bindable var model: ContactListViewModel
    let contactID: UUID
    let priority: Priority
    let identifier: String

    var body: some View {
        Menu {
            ForEach(Priority.allCases) { option in
                Button {
                    model.setPriority(option, for: contactID)
                } label: {
                    if option == priority {
                        Label(option.rawValue, systemImage: "checkmark")
                    } else {
                        Text(option.rawValue)
                    }
                }
                .accessibilityIdentifier("priorityMenu.option.\(option.rawValue)")
                .help("Set priority to \(option.rawValue)")
            }
        } label: {
            HStack(spacing: 4) {
                PillView(text: priority.rawValue, tint: priorityTint(priority))
                Image(systemName: "chevron.down")
                    .font(.caption2)
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityIdentifier(identifier)
        .help("Change contact priority")
    }
}

struct ContactInstagramCell: View {
    let handle: String?
    let identifier: String
    private let onOpen: () -> Void

    init(
        handle: String?,
        identifier: String,
        onOpen: @escaping () -> Void
    ) {
        self.handle = handle
        self.identifier = identifier
        self.onOpen = onOpen
    }

    var body: some View {
        Button {
            onOpen()
        } label: {
            if let handle {
                PillView(
                    text: "@\(handle)",
                    tint: .secondary,
                    foreground: .primary,
                    backgroundOpacity: 0.12
                )
                .lineLimit(1)
            } else {
                Text("—")
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .disabled(handle == nil)
        .help(handle == nil
            ? "No Instagram handle"
            : "Open this Instagram profile in your browser")
        .accessibilityIdentifier(identifier)
    }
}

@MainActor
final class DoubleClickTracker {
    private static var doubleClickWindow: TimeInterval {
        min(NSEvent.doubleClickInterval, 0.5)
    }

    private var lastClickUptime: TimeInterval = -1

    func registerClick() -> Bool {
        let uptime = ProcessInfo.processInfo.systemUptime
        if uptime - lastClickUptime < Self.doubleClickWindow {
            lastClickUptime = -1
            return true
        }
        lastClickUptime = uptime
        return false
    }
}

struct ContactStatusCell: View {
    let status: FollowUpStatus
    let identifier: String
    private let tint: Color?
    private let onDoubleClick: () -> Void
    @State private var clickTracker: DoubleClickTracker

    init(
        status: FollowUpStatus,
        identifier: String,
        tint: Color? = nil,
        onDoubleClick: @escaping () -> Void,
        clickTracker: DoubleClickTracker? = nil
    ) {
        self.status = status
        self.identifier = identifier
        self.tint = tint
        self.onDoubleClick = onDoubleClick
        _clickTracker = State(initialValue: clickTracker ?? DoubleClickTracker())
    }

    var body: some View {
        Button {
            if clickTracker.registerClick() {
                onDoubleClick()
            }
        } label: {
            PillView(
                text: status.label,
                tint: tint ?? (status.isOverdue ? .red : .secondary)
            )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .help("Double-click to mark this contact as contacted today")
        .accessibilityAction(named: "Mark contacted today") {
            onDoubleClick()
        }
        .accessibilityIdentifier(identifier)
    }
}

func priorityTint(_ priority: Priority) -> Color {
    switch priority {
    case .high: .red
    case .medium: .orange
    case .low: Color(nsColor: .secondaryLabelColor)
    }
}
