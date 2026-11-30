import ActivityKit
import Foundation

struct TeamInfo: Codable, Hashable, Identifiable {
    var id: String
    var abbr: String
    var name: String
    var color: String
    var record: String?
}

/// The Live Activity contract. `ContentState` is the JSON the server pushes as
/// `content-state`; keep its keys in sync with server/src/normalize.js.
/// Times are Unix seconds (not `Date`) so the push JSON decodes without a custom strategy.
struct ScoreBugAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var status: String  // "pre" | "in" | "post"
        var homeScore: Int
        var awayScore: Int
        var periodLabel: String
        var clockSeconds: Double?
        var clockRunning: Bool
        var clockAsOf: Double
        var situation: String?
        var bases: [Bool]?  // first, second, third
        var possession: String?  // "home" | "away"
        // Extra detail. All optional so older and newer builds read each other's pushes.
        var homeTimeouts: Int?
        var awayTimeouts: Int?
        var redZone: Bool?
        var ballSpot: String?  // football, e.g. "BUF 34"
        var matchup: String?  // baseball, e.g. "P G. Cole · AB R. Devers"
        var homeNote: String?  // soccer scorers
        var awayNote: String?
        var homeReds: Int?
        var awayReds: Int?
        var lastPlay: String?
        var homeLine: [Int]?  // score by period
        var awayLine: [Int]?
    }

    var gameId: String
    var league: String
    var leagueName: String
    var sport: String
    var startTime: Double
    var tv: String?
    var home: TeamInfo
    var away: TeamInfo
}

typealias GameState = ScoreBugAttributes.ContentState

struct LineupRow: Identifiable {
    let team: TeamInfo
    let score: Int
    let side: String
    var timeouts: Int? = nil
    var reds: Int? = nil
    var note: String? = nil
    var line: [Int]? = nil
    var id: String { side }
}

extension ScoreBugAttributes {
    /// Display order: away on top for North American sports, home first for soccer.
    func lineup(_ state: GameState) -> [LineupRow] {
        let h = LineupRow(team: home, score: state.homeScore, side: "home", timeouts: state.homeTimeouts,
                          reds: state.homeReds, note: state.homeNote, line: state.homeLine)
        let a = LineupRow(team: away, score: state.awayScore, side: "away", timeouts: state.awayTimeouts,
                          reds: state.awayReds, note: state.awayNote, line: state.awayLine)
        return sport == "soccer" ? [h, a] : [a, h]
    }

    /// One line of extra context for under the bug: the baseball matchup, soccer
    /// scorers, or the last play, whichever this game has.
    func detailLine(_ state: GameState) -> String? {
        guard state.status != "pre" else { return nil }
        if let matchup = state.matchup, !matchup.isEmpty { return matchup }
        let notes = lineup(state).compactMap { row in row.note.map { "\(row.team.abbr): \($0)" } }
        if !notes.isEmpty { return notes.joined(separator: "  ") }
        if let play = state.lastPlay, !play.isEmpty, state.status == "in" { return play }
        return nil
    }

    var startDate: Date { Date(timeIntervalSince1970: startTime) }
    var deepLink: URL? { URL(string: "scorebug://game/\(gameId)") }
}
