import EdenCore
import SwiftUI

/// A month beside the timeline, or in a popover in a narrow pane.
/// Dots follow the current search, so every marked date leads somewhere.
struct HistoryCalendar: View {
    let active: Set<Date>
    let jump: (Date) -> Void
    @Binding var selected: Date?
    @Binding var month: Date
    @Environment(\.calendar) private var calendar

    private var start: Date {
        calendar.dateInterval(of: .month, for: month)?.start ?? calendar.startOfDay(for: month)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Text(start.formatted(.dateTime.month(.wide).year()))
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                step(-1)
                step(1).disabled(calendar.isDate(month, equalTo: Date(), toGranularity: .month))
            }
            grid
            Button("Today") {
                month = Date()
                jump(calendar.startOfDay(for: month))
            }
            .foregroundStyle(Palette.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Palette.ink)
        .font(.system(size: 12))
    }

    private func step(_ amount: Int) -> some View {
        Button {
            if let next = calendar.date(byAdding: .month, value: amount, to: start) { month = next }
        } label: {
            Image(systemName: amount < 0 ? "chevron.backward" : "chevron.forward")
                .frame(width: 22, height: 22).contentShape(Rectangle())
        }
        .accessibilityLabel(amount < 0 ? "Previous month" : "Next month")
    }

    private var grid: some View {
        let labels = calendar.veryShortStandaloneWeekdaySymbols
        let count = labels.count
        let blanks = (calendar.component(.weekday, from: start) - calendar.firstWeekday + count) % count
        let length = calendar.range(of: .day, in: .month, for: start)?.count ?? 0
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: count), spacing: 2) {
            ForEach(0..<count, id: \.self) { i in
                Text(labels[(calendar.firstWeekday - 1 + i) % count])
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(Palette.muted)
                    .frame(height: 20).accessibilityHidden(true)
            }
            ForEach(0..<(blanks + length), id: \.self) { i in
                if i < blanks {
                    Color.clear.frame(height: 28)
                } else if let day = calendar.date(byAdding: .day, value: i - blanks, to: start) {
                    cell(day)
                }
            }
        }
    }

    private func cell(_ day: Date) -> some View {
        let chosen = day == selected
        let today = calendar.isDateInToday(day)
        return Button { jump(day) } label: {
            Text(day.formatted(.dateTime.day()))
                .foregroundStyle(chosen ? Palette.ground : Palette.ink)
                .frame(width: 28, height: 28)
                .background(Circle().fill(chosen ? Palette.ink : today ? Palette.wash : .clear))
                .overlay(alignment: .bottom) {
                    if active.contains(day) {
                        Circle().fill(chosen ? Palette.ground : Palette.muted)
                            .frame(width: 3, height: 3).padding(.bottom, 2)
                    }
                }
                .contentShape(Circle())
        }
        .disabled(day > Date())
        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
        .accessibilityValue(active.contains(day) ? "Visits" : "No visits")
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
