//
// Copyright 2026 BillEase.
//
// SPDX-License-Identifier: AGPL-3.0-only.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import Foundation
import Testing

struct SearchScreenFiltersTests {
    @Test
    func queryRequiresEveryWordAndAnyChosenSender() {
        var filters = SearchScreenFilters()
        filters.senders = ["@ana:fdfc.io", "@ben:fdfc.io"]
        let query = SearchScreenQueryBuilder.query(term: "Payroll final", filters: filters, calendar: utcCalendar)
        #expect(query == "+\"payroll\" +\"final\" +(sender:\"@ana:fdfc.io\" sender:\"@ben:fdfc.io\")")
    }

    @Test
    func queryDropsParserSyntaxFromWords() {
        #expect(SearchScreenQueryBuilder.words(in: "re: (q4) \"budget\"*") == ["re", "q4", "budget"])
    }

    @Test
    func queryTurnsDatesIntoRanges() {
        var filters = SearchScreenFilters()
        filters.dates = [.init(dateOperator: .after, day: day(2026, 12, 1)),
                         .init(dateOperator: .before, day: day(2026, 12, 15))]
        let query = SearchScreenQueryBuilder.query(term: "", filters: filters, calendar: utcCalendar)
        #expect(query == "+date:[2026-12-02T00:00:00Z TO 2100-01-01T00:00:00Z} +date:[1970-01-01T00:00:00Z TO 2026-12-15T00:00:00Z}")
    }

    @Test
    func queryMatchesEverythingWithOnlyResultChecks() {
        var filters = SearchScreenFilters()
        filters.roomIDs = ["!a:fdfc.io"]
        #expect(SearchScreenQueryBuilder.query(term: "", filters: filters, calendar: utcCalendar)
            == "+date:[1970-01-01T00:00:00Z TO 2100-01-01T00:00:00Z}")
    }

    @Test
    func resultChecksApplyInHasAndMentions() {
        var filters = SearchScreenFilters()
        filters.roomIDs = ["!a"]
        filters.has = [.link]
        filters.mentions = ["@ana:fdfc.io"]
        let html = "<a href=\"https://matrix.to/#/@ana:fdfc.io\">Ana</a> see <a href=\"https://billiechat.com\">this</a>"
        #expect(SearchScreenResultFilter.matches(roomID: "!a", body: "Ana see https://billiechat.com", formattedBodyHTML: html, isMedia: false, filters: filters))
        #expect(!SearchScreenResultFilter.matches(roomID: "!b", body: "Ana see https://billiechat.com", formattedBodyHTML: html, isMedia: false, filters: filters))
        #expect(!SearchScreenResultFilter.matches(roomID: "!a", body: "Ana see", formattedBodyHTML: "<a href=\"https://matrix.to/#/@ana:fdfc.io\">Ana</a>", isMedia: false, filters: filters))
    }

    @Test
    func embedIgnoresLinksInCode() {
        #expect(!SearchScreenResultFilter.matches(.embed, body: "`https://x.test`", formattedBodyHTML: "<code>https://x.test</code>", isMedia: false))
        #expect(SearchScreenResultFilter.matches(.link, body: "`https://x.test`", formattedBodyHTML: "<code>https://x.test</code>", isMedia: false))
    }

    @Test
    func mediaDatesFollowBeforeAfterAndOn() {
        let ons: [SearchScreenDateFilter] = [.init(dateOperator: .on, day: day(2026, 12, 1)), .init(dateOperator: .on, day: day(2026, 12, 3))]
        #expect(SearchScreenMediaSearch.matchesDates(day(2026, 12, 3, hour: 23), dates: ons, calendar: utcCalendar))
        #expect(!SearchScreenMediaSearch.matchesDates(day(2026, 12, 2), dates: ons, calendar: utcCalendar))
        #expect(!SearchScreenMediaSearch.matchesDates(day(2026, 12, 1, hour: 12), dates: [.init(dateOperator: .after, day: day(2026, 12, 1))], calendar: utcCalendar))
    }

    // MARK: - Helpers

    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 10) -> Date {
        utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }
}
