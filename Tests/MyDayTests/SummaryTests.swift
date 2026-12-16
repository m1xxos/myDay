import Foundation
import Testing
@testable import MyDay

struct SummaryTests {
    @Test func nestedBlocks() {
        let start = Date(timeIntervalSince1970: 0)
        let outer = TimelineCard(startTime: start, endTime: start.addingTimeInterval(600),
            title: "", summary: "", category: .work,
            appUsages: [AppUsageSlice(appName: "A", bundleId: "", durationSeconds: 600, windowTitles: [])])
        let inner = TimelineCard(startTime: start.addingTimeInterval(60), endTime: start.addingTimeInterval(240),
            title: "", summary: "", category: .writing)
        let stats = ActivityStats([inner, outer])
        #expect(stats.totalDuration == 600)
        #expect(stats.topApps.first?.duration == 420)
        #expect(stats.categoryStats.first { $0.category == .writing }?.duration == 180)
        #expect(ActivityStats([]).totalDuration == 0)
        let later = TimelineCard(startTime: start.addingTimeInterval(86400), endTime: start.addingTimeInterval(86500), title: "", summary: "")
        #expect(ActivityStats([outer, inner, later]).totalDuration == stats.totalDuration + ActivityStats([later]).totalDuration)
    }

    @Test func calendarBoundaries() throws {
        let cal = Calendar.current
        let date = try #require(cal.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let week = SummaryPeriod.week.range(date)
        #expect(cal.component(.weekday, from: week.start) == 2)
        #expect(cal.component(.year, from: week.start) == 2025)
        #expect(cal.dateComponents([.day], from: week.start, to: week.end).day == 7)
        let leap = try #require(cal.date(from: DateComponents(year: 2024, month: 2, day: 15)))
        let month = SummaryPeriod.month.range(leap)
        #expect(cal.dateComponents([.day], from: month.start, to: month.end).day == 29)
    }
}

import CoreGraphics
import ImageIO

extension SummaryTests {
    @Test func skipsMissingAndDuplicateFrames() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("frame.png")
        let copy = folder.appendingPathComponent("copy.png")
        let ctx = try #require(CGContext(data: nil, width: 10, height: 10, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let image = try #require(ctx.makeImage())
        let output = try #require(CGImageDestinationCreateWithURL(file as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(output, image, nil)
        #expect(CGImageDestinationFinalize(output))
        try FileManager.default.copyItem(at: file, to: copy)
        let cards = [folder.appendingPathComponent("missing"), file, copy].map {
            TimelineCard(startTime: Date(), endTime: Date().addingTimeInterval(60),
                         title: "", summary: "", keyframePath: $0.path)
        }
        let results = try Moment.select(cards, limit: 7)
        #expect(results.count == 1)
        #expect(results.first?.id != cards[0].id)
    }
}
