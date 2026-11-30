import SwiftUI

struct GamesView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        NavigationStack(path: $model.path) {
            List {
                if let error = model.errorMessage {
                    Section {
                        Label(error, systemImage: "wifi.exclamationmark").foregroundStyle(.orange)
                        Text("Check the server address in Settings.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if model.leagueGames.isEmpty && model.errorMessage == nil {
                    Text("No games on the scoreboard for this league right now.").foregroundStyle(.secondary)
                }
                ForEach(model.leagueGames) { game in
                    NavigationLink(value: game.id) {
                        VStack(alignment: .leading, spacing: 6) {
                            BugView(attrs: game.attributes, state: game.state, recipe: model.recipe, scale: 0.9)
                            if let detail = game.attributes.detailLine(game.state) {
                                Text(detail).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
                            }
                            if model.activeGameIds.contains(game.id) {
                                Label("On your Lock Screen", systemImage: "lock.iphone").font(.caption).foregroundStyle(.green)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(Color(hex: "#14181F"))
                }
            }
            .navigationTitle("Games")
            .navigationDestination(for: String.self) { GameDetailView(gameId: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Picker("League", selection: $model.selectedLeague) {
                        ForEach(model.leagues) { Text($0.name).tag($0.key) }
                    }
                }
            }
            .onChange(of: model.selectedLeague) { _, _ in
                Task { await model.refresh() }
            }
            .refreshable { await model.refresh() }
        }
    }
}

struct GameDetailView: View {
    @EnvironmentObject private var model: AppModel
    let gameId: String

    var body: some View {
        ScrollView {
            if let game = model.games[gameId] {
                VStack(spacing: 20) {
                    BugView(attrs: game.attributes, state: game.state, recipe: model.recipe, scale: 1.3)
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 22).fill(Color(hex: "#14181F")))
                        .animation(.snappy, value: game.state)

                    GameDetails(game: game)

                    let active = model.activeGameIds.contains(game.id)
                    Button {
                        model.toggleActivity(for: game)
                    } label: {
                        Label(active ? "Remove from Lock Screen" : "Put on Lock Screen",
                              systemImage: active ? "xmark.circle" : "lock.iphone")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(active ? .gray : .blue)
                    .disabled(game.state.status == "post" && !active)

                    if !model.activities.enabled {
                        Text("Live Activities are turned off for Score Bug. Turn them on in Settings > Score Bug.")
                            .font(.footnote).foregroundStyle(.orange)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Bug").font(.headline)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack {
                                ForEach(BugRecipe.presets + [model.customRecipe]) { recipe in
                                    Button(recipe.name) { model.choose(recipe) }
                                        .buttonStyle(.bordered)
                                        .tint(recipe.id == model.recipe.id ? .blue : .gray)
                                }
                            }
                        }
                    }
                }
                .padding()
            } else {
                ContentUnavailableView("Game not on today's scoreboard", systemImage: "sportscourt")
                    .padding(.top, 80)
            }
        }
        .navigationTitle(model.games[gameId].map { "\($0.away.abbr) at \($0.home.abbr)" } ?? "Game")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Everything the feed knows beyond the bug itself: score by period, scorers, last play.
struct GameDetails: View {
    let game: Game

    var body: some View {
        let attrs = game.attributes
        let rows = attrs.lineup(game.state)
        VStack(alignment: .leading, spacing: 12) {
            if rows.contains(where: { !($0.line ?? []).isEmpty }) {
                ScrollView(.horizontal, showsIndicators: false) {
                    Grid(horizontalSpacing: 12, verticalSpacing: 6) {
                        let periods = rows.map { ($0.line ?? []).count }.max() ?? 0
                        GridRow {
                            Text("").gridColumnAlignment(.leading)
                            ForEach(0..<periods, id: \.self) { Text("\($0 + 1)").foregroundStyle(.secondary) }
                            Text("T").foregroundStyle(.secondary)
                        }
                        ForEach(rows) { row in
                            GridRow {
                                Text(row.team.abbr).fontWeight(.bold)
                                ForEach(0..<periods, id: \.self) { i in
                                    Text(i < (row.line ?? []).count ? "\(row.line![i])" : "–")
                                }
                                Text("\(row.score)").fontWeight(.bold)
                            }
                        }
                    }
                    .font(.system(.footnote, design: .monospaced))
                    .monospacedDigit()
                }
            }
            ForEach(rows) { row in
                if let note = row.note {
                    Label("\(row.team.abbr): \(note)", systemImage: "soccerball").font(.footnote)
                }
            }
            if let matchup = game.state.matchup {
                Label(matchup, systemImage: "figure.baseball").font(.footnote)
            }
            if let play = game.state.lastPlay, game.state.status == "in" {
                Label(play, systemImage: "text.bubble").font(.footnote)
            }
            HStack(spacing: 14) {
                ForEach(rows) { row in
                    if let record = row.team.record { Text("\(row.team.abbr) \(record)") }
                }
                if let tv = game.tv { Label(tv, systemImage: "tv") }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
