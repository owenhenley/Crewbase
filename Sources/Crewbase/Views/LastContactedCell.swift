import AppKit
import Foundation
import SwiftUI

struct LastContactedCell: View {
    let model: ContactListViewModel
    let contactID: UUID
    let date: Date?
    let identifier: String
    @State private var isPickerPresented = false
    @State private var presentationTask: Task<Void, Never>?
    private let isPickerPresentedOverride: Binding<Bool>?

    init(
        model: ContactListViewModel,
        contactID: UUID,
        date: Date?,
        identifier: String,
        isPickerPresentedOverride: Binding<Bool>? = nil
    ) {
        self.model = model
        self.contactID = contactID
        self.date = date
        self.identifier = identifier
        self.isPickerPresentedOverride = isPickerPresentedOverride
    }

    private var pickerBinding: Binding<Bool> {
        isPickerPresentedOverride ?? $isPickerPresented
    }

    var body: some View {
        Button {
            presentPicker()
        } label: {
            if let date {
                PillView(
                    text: date.formatted(.dateTime.day().month(.abbreviated).year()),
                    tint: .secondary,
                    foreground: .primary,
                    backgroundOpacity: 0.12
                )
                .lineLimit(1)
            } else {
                PillView(
                    text: "Never",
                    tint: .secondary,
                    foreground: .secondary,
                    backgroundOpacity: 0.12
                )
                .lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .accessibilityIdentifier(identifier)
        .help(date == nil ? "Set the last contacted date" : "Change the last contacted date")
        .inspectablePopover(isPresented: pickerBinding, arrowEdge: .top) {
            LastContactedPopover(
                now: model.now,
                date: date,
                calendar: model.calendar,
                onSelect: { newDate in
                    model.setLastContacted(newDate, for: contactID)
                    pickerBinding.wrappedValue = false
                },
                onClear: {
                    model.setLastContacted(nil, for: contactID)
                    pickerBinding.wrappedValue = false
                }
            )
        }
        .onDisappear {
            presentationTask?.cancel()
        }
    }

    private func presentPicker() {
        let binding = pickerBinding
        presentationTask?.cancel()
        presentationTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled else { return }
            binding.wrappedValue = true
        }
    }
}

struct InspectablePopover<Popover: View>: ViewModifier {
    let isPresented: Binding<Bool>
    let attachmentAnchor: PopoverAttachmentAnchor
    let arrowEdge: Edge
    let popupBuilder: () -> Popover

    func body(content: Content) -> some View {
        content.popover(
            isPresented: isPresented,
            attachmentAnchor: attachmentAnchor,
            arrowEdge: arrowEdge,
            content: popupBuilder
        )
    }
}

extension View {
    func inspectablePopover<Popover: View>(
        isPresented: Binding<Bool>,
        attachmentAnchor: PopoverAttachmentAnchor = .rect(.bounds),
        arrowEdge: Edge = .top,
        @ViewBuilder content: @escaping () -> Popover
    ) -> some View {
        modifier(InspectablePopover(
            isPresented: isPresented,
            attachmentAnchor: attachmentAnchor,
            arrowEdge: arrowEdge,
            popupBuilder: content
        ))
    }
}

struct LastContactedPopover: View {
    let now: Date
    let date: Date?
    let calendar: Calendar
    let onSelect: (Date) -> Void
    let onClear: () -> Void

    @State private var displayedMonth: Date

    private static let weekdaySymbols = ["SUN", "MON", "TUE", "WED", "THU", "FRI", "SAT"]

    init(
        now: Date,
        date: Date?,
        calendar: Calendar,
        onSelect: @escaping (Date) -> Void,
        onClear: @escaping () -> Void
    ) {
        self.now = now
        self.date = date
        self.calendar = calendar
        self.onSelect = onSelect
        self.onClear = onClear
        var displayCalendar = calendar
        displayCalendar.firstWeekday = 1
        let base = date ?? now
        let components = displayCalendar.dateComponents([.year, .month], from: base)
        _displayedMonth = State(
            initialValue: displayCalendar.date(from: components) ?? base
        )
    }

    private var displayCalendar: Calendar {
        var displayCalendar = calendar
        displayCalendar.firstWeekday = 1
        return displayCalendar
    }

    private var selectedDateText: String {
        guard let date else { return "Never" }
        let formatter = DateFormatter()
        formatter.calendar = displayCalendar
        formatter.timeZone = displayCalendar.timeZone
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate("MMMM d, yyyy")
        return formatter.string(from: date)
    }

    private var monthTitle: String {
        let formatter = DateFormatter()
        formatter.calendar = displayCalendar
        formatter.timeZone = displayCalendar.timeZone
        formatter.locale = Locale.current
        formatter.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        return formatter.string(from: displayedMonth)
    }

    private var startOfCurrentMonth: Date {
        let displayCalendar = displayCalendar
        let components = displayCalendar.dateComponents([.year, .month], from: now)
        return displayCalendar.date(from: components) ?? now
    }

    private var canGoToNextMonth: Bool {
        displayCalendar.compare(
            displayedMonth,
            to: startOfCurrentMonth,
            toGranularity: .month
        ) == .orderedAscending
    }

    private var monthDays: [Date?] {
        let displayCalendar = displayCalendar
        guard let interval = displayCalendar.dateInterval(of: .month, for: displayedMonth) else {
            return []
        }
        let firstDay = interval.start
        let dayRange = displayCalendar.range(of: .day, in: .month, for: displayedMonth) ?? 1..<1
        let firstWeekday = displayCalendar.component(.weekday, from: firstDay)
        let leadingBlanks = (firstWeekday - displayCalendar.firstWeekday + 7) % 7
        var days: [Date?] = Array(repeating: nil, count: leadingBlanks)
        for offset in 0..<dayRange.count {
            if let day = displayCalendar.date(byAdding: .day, value: offset, to: firstDay) {
                days.append(day)
            }
        }
        return days
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Text("Date")
                    .font(.system(size: 13, weight: .medium))
                Spacer(minLength: 0)
                Text(selectedDateText)
                    .font(.system(size: 13))
                    .foregroundStyle(date == nil ? Color.secondary : Color.accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
                    .contextMenu {
                        if date != nil {
                            Button("Clear Date") {
                                onClear()
                            }
                        }
                    }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 1)
                    }
            )

            VStack(spacing: 8) {
                HStack(spacing: 3) {
                    Text(monthTitle)
                        .font(.system(size: 15, weight: .semibold))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Spacer(minLength: 0)
                    HStack(spacing: 14) {
                        Button {
                            moveMonth(by: -1)
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentColor)
                        .accessibilityIdentifier("previousMonth")
                        .help("Show previous month")

                        Button {
                            moveMonth(by: 1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .frame(width: 18, height: 18)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(
                            canGoToNextMonth
                                ? Color.accentColor
                                : Color.secondary.opacity(0.3)
                        )
                        .disabled(!canGoToNextMonth)
                        .accessibilityIdentifier("nextMonth")
                        .help("Show next month")
                    }
                }

                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7),
                    spacing: 2
                ) {
                    ForEach(Array(Self.weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                        Text(symbol)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }

                    ForEach(Array(monthDays.enumerated()), id: \.offset) { _, day in
                        if let day {
                            dayButton(day)
                        } else {
                            Color.clear
                                .frame(height: 27)
                        }
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 11)
            .padding(.bottom, 13)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.35), lineWidth: 1)
                    }
                    .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            )
            .accessibilityIdentifier("lastContactedDatePicker")
            .help("Choose the most recent contact date")
        }
        .padding(10)
        .frame(width: 300)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func dayButton(_ day: Date) -> some View {
        let displayCalendar = displayCalendar
        let isSelected = date.map { displayCalendar.isDate($0, inSameDayAs: day) } ?? false
        let isToday = displayCalendar.isDate(day, inSameDayAs: now)
        let isFuture = displayCalendar.startOfDay(for: day) > displayCalendar.startOfDay(for: now)
        let components = displayCalendar.dateComponents([.year, .month, .day], from: day)
        let identifier = String(
            format: "lastContactedDay.%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
        return Button {
            onSelect(day)
        } label: {
            Text("\(components.day ?? 0)")
                .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(
                    isSelected || isToday
                        ? Color.accentColor
                        : Color.primary
                )
                .frame(width: 27, height: 27)
                .background {
                    if isSelected {
                        Circle()
                            .fill(Color.accentColor.opacity(0.16))
                    }
                }
        }
        .buttonStyle(.plain)
        .opacity(isFuture ? 0.25 : 1)
        .disabled(isFuture)
        .accessibilityIdentifier(identifier)
        .help(isFuture ? "Future dates cannot be selected" : "Set last contacted to this date")
    }

    private func moveMonth(by offset: Int) {
        let displayCalendar = displayCalendar
        guard let newMonth = displayCalendar.date(
            byAdding: .month,
            value: offset,
            to: displayedMonth
        ) else { return }
        displayedMonth = newMonth
    }
}
