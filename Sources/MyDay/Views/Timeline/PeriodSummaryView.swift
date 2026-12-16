import SwiftUI
import Charts
import ImageIO
import CryptoKit

enum SummaryPeriod: String, CaseIterable, Sendable {
    case day = "День", week = "Неделя", month = "Месяц"

    func range(_ date: Date) -> DateInterval {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar.dateInterval(of: self == .day ? .day : self == .week ? .weekOfYear : .month, for: date)!
    }

    func label(_ range: DateInterval) -> String {
        let formatter = DateIntervalFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateTemplate = self == .month ? "MMMM yyyy" : "d MMMM yyyy"
        return formatter.string(from: range.start, to: range.end.addingTimeInterval(-1))
    }
}

struct Moment: Identifiable, Sendable {
    let card: TimelineCard
    let image: CGImage
    var id: UUID { card.id }
}

private struct DayPoint: Identifiable, Sendable {
    let id: Date
    let stats: ActivityStats
}

private struct Report: Sendable {
    let days: [DayPoint]
    let stats: ActivityStats
    let moments: [Moment]

    static func load(_ range: DateInterval, limit: Int) async throws -> Report {
        let cards = DatabaseManager.shared.fetchCards(in: range)
        let calendar = Calendar.current
        let groups = Dictionary(grouping: cards) { calendar.startOfDay(for: $0.startTime) }
        var days = [DayPoint]()
        var date = range.start
        while date < range.end {
            try Task.checkCancellation()
            days.append(DayPoint(id: date, stats: ActivityStats(groups[date] ?? [])))
            date = calendar.date(byAdding: .day, value: 1, to: date)!
        }
        let moments = try Moment.select(cards, limit: limit)
        return Report(days: days, stats: ActivityStats(cards), moments: moments)
    }
}

extension Moment {
    static func select(_ cards: [TimelineCard], limit: Int) throws -> [Moment] {
        let calendar = Calendar.current
        var hashes = Set<SHA256.Digest>()
        var candidates = cards.filter { $0.keyframePath != nil }
        var moments = [Moment]()
        var paths = Set<String>()
        var seenDays = Set<Date>()
        var apps = Set<String>()
        var categories = Set<ActivityCategory>()
        func score(_ card: TimelineCard) -> Double {
            let fresh = !seenDays.contains(calendar.startOfDay(for: card.startTime))
            return min(card.duration, 86400) * (apps.contains(card.primaryApp) ? 1 : 2)
                * (categories.contains(card.category) ? 1 : 1.5) + (fresh ? 300000 : 0)
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1440
        ]
        while moments.count < limit && !candidates.isEmpty {
            try Task.checkCancellation()
            let ranked = candidates.map { ($0, score($0)) }.sorted { $0.1 > $1.1 }
            var selected: TimelineCard?
            for (card, _) in ranked {
                try Task.checkCancellation()
                guard let path = card.keyframePath, paths.insert(path).inserted,
                      let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe),
                      hashes.insert(SHA256.hash(data: data)).inserted,
                      let source = CGImageSourceCreateWithData(data as CFData, nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { continue }
                moments.append(Moment(card: card, image: image))
                selected = card
                break
            }
            guard let card = selected else { break }
            seenDays.insert(calendar.startOfDay(for: card.startTime))
            apps.insert(card.primaryApp)
            categories.insert(card.category)
            candidates.removeAll { paths.contains($0.keyframePath ?? "") }
        }
        return moments.sorted { $0.card.startTime < $1.card.startTime }
    }
}

struct PeriodSummaryView: View {
    @ObservedObject var appState: AppState
    let period: SummaryPeriod
    let range: DateInterval
    private final class Selection: ObservableObject {
        @Published var report: Report?
        @Published var index = 0
        @Published var hover: Date?
    }
    @StateObject private var ui = Selection()

    var body: some View {
        Group {
            if let report = ui.report {
                if report.stats.totalDuration == 0 {
                    ContentUnavailableView("Нет активности за этот период", systemImage: "calendar")
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            gallery(report.moments)
                            metrics(report)
                            graph(report.days)
                            breakdown(report.stats)
                        }.padding(22)
                    }
                }
            } else { ProgressView() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task {
            let worker = Task.detached(priority: .userInitiated) {
                try await Report.load(range, limit: period == .week ? 7 : 12)
            }
            await withTaskCancellationHandler {
                ui.report = try? await worker.value
            } onCancel: { worker.cancel() }
        }
    }

    @ViewBuilder private func gallery(_ moments: [Moment]) -> some View {
        if moments.isEmpty {
            Label("За этот период нет сохранённых кадров", systemImage: "photo").foregroundStyle(.secondary)
        } else {
            let moment = moments[ui.index]
            let card = moment.card
            HStack {
                Text(period == .week ? "Моменты недели" : "Моменты месяца").font(.title2.bold())
                Spacer()
                Text("\(ui.index + 1) / \(moments.count)").monospacedDigit().foregroundStyle(.secondary)
            }
            VStack(spacing: 10) {
                Button {
                    appState.loadCards(for: card.startTime)
                    if let current = appState.cards.first(where: { $0.id == card.id }) { appState.selectCard(current) }
                    appState.isShowingDaySummary = false
                } label: {
                    ZStack {
                        Image(decorative: moment.image, scale: 1).resizable().scaledToFill()
                            .blur(radius: 36).opacity(0.35).frame(height: 310).clipped()
                        Image(decorative: moment.image, scale: 1).resizable().scaledToFit().frame(height: 310)
                    }
                    .frame(maxWidth: .infinity).background(.black.opacity(0.8))
                    .overlay(alignment: .bottomLeading) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text(card.title).font(.headline).lineLimit(1)
                            Text("\(card.primaryApp)  ·  \(stamp(card.startTime, time: true))  ·  \(card.durationFormatted)")
                                .font(.callout)
                        }.foregroundStyle(.white).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                            .background(LinearGradient(colors: [.clear, .black.opacity(0.95)], startPoint: .top, endPoint: .bottom))
                    }.clipShape(RoundedRectangle(cornerRadius: 16))
                }.buttonStyle(.plain).help("Открыть в журнале")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        ForEach(moments.indices, id: \.self) { i in
                            Button { ui.index = i } label: {
                                Image(decorative: moments[i].image, scale: 1).resizable().scaledToFill()
                                    .frame(width: 108, height: 62).clipShape(RoundedRectangle(cornerRadius: 8))
                                    .opacity(i == ui.index ? 1 : 0.65)
                                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(i == ui.index ? Color.accentColor : .clear, lineWidth: 3))
                            }.buttonStyle(.plain).help(moments[i].card.title)
                        }
                    }
                }
            }
        }
    }

    private func stamp(_ date: Date, time: Bool = false) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = time ? "d MMMM, HH:mm" : "d MMMM"
        return f.string(from: date)
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(.secondary)
            Text(value).font(.system(size: 21, weight: .bold, design: .rounded))
        }.panel()
    }

    private func metrics(_ report: Report) -> some View {
        let active = report.days.filter { $0.stats.totalDuration > 0 }
        let best = active.max { $0.stats.totalDuration < $1.stats.totalDuration }
        return HStack(spacing: 12) {
            metric("Активное время", DaySummaryViewModel.formatDuration(report.stats.totalDuration))
            metric("В среднем за активный день", DaySummaryViewModel.formatDuration(report.stats.totalDuration / Double(max(1, active.count))))
            metric("Активных дней", "\(active.count) из \(report.days.count)")
            metric("Самый насыщенный день", best.map { stamp($0.id) } ?? "—")
        }
    }

    private func graph(_ days: [DayPoint]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Активность по дням, ч").font(.headline)
                Spacer()
                if let hover = ui.hover, let day = days.first(where: { Calendar.current.isDate($0.id, inSameDayAs: hover) }) {
                    Text("\(stamp(day.id))  ·  \(DaySummaryViewModel.formatDuration(day.stats.totalDuration))")
                }
            }
            Chart(days) { day in
                ForEach(day.stats.categoryStats) { stat in
                    BarMark(x: .value("Дата", day.id, unit: .day), y: .value("Часы", stat.duration / 3600))
                        .foregroundStyle(Color(hex: stat.category.colorHex))
                        .accessibilityLabel(stat.category.displayName)
                }
            }
            .chartXScale(domain: range.start...range.end)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day)) {
                    AxisValueLabel(format: .dateTime.day())
                }
            }
            .chartXSelection(value: $ui.hover)
            .frame(height: 155)
        }.panel()
    }

    private func breakdown(_ stats: ActivityStats) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Распределение времени").font(.headline)
                HStack(spacing: 24) {
                    DonutChartView(stats: stats.categoryStats, totalDurationFormatted: DaySummaryViewModel.formatDuration(stats.totalDuration))
                    VStack(spacing: 8) {
                        ForEach(stats.categoryStats) { stat in
                            HStack {
                                Circle().fill(Color(hex: stat.category.colorHex)).frame(width: 8, height: 8)
                                Text(stat.category.displayName)
                                Spacer()
                                Text(DaySummaryViewModel.formatDuration(stat.duration)).monospacedDigit()
                            }
                        }
                    }
                }
            }.panel()
            VStack(alignment: .leading, spacing: 12) {
                Text("Топ приложений").font(.headline)
                ForEach(stats.topApps.prefix(5)) { app in
                    HStack {
                        AppIconView(bundleId: app.bundleId, appName: app.appName, size: 21)
                        Text(app.appName)
                        Spacer()
                        Text(DaySummaryViewModel.formatDuration(app.duration)).monospacedDigit()
                    }
                }
                if stats.topApps.isEmpty { Text("Нет данных о приложениях").foregroundStyle(.secondary) }
            }.panel()
        }
    }
}

private extension View {
    func panel() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.primary.opacity(0.08)))
    }
}
