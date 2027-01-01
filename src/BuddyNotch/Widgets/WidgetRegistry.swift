import SwiftUI

/// Everything the island needs to know about one kind of widget.
/// Adding a widget: one file with its views, an `extension HomeCard` id, an `extension WidgetSpec`
/// value, and one line in `WidgetRegistry.all`.
struct WidgetSpec {
    struct Look { let style: WidgetStyle; let width: CGFloat }
    let card: HomeCard
    let title: String
    let looks: [Look]                                   // first one is the standard look
    let view: (IslandModel, WidgetStyle) -> AnyView     // card on the home row (height 112)
    let detail: (IslandModel) -> AnyView                // full page opened by a click

    init(_ card: HomeCard, _ title: String, looks: [(WidgetStyle, CGFloat)],
         view: @escaping (IslandModel, WidgetStyle) -> AnyView, detail: @escaping (IslandModel) -> AnyView) {
        self.card = card; self.title = title
        self.looks = looks.map { Look(style: $0.0, width: $0.1) }
        self.view = view; self.detail = detail
    }
    func width(_ style: WidgetStyle) -> CGFloat { looks.first { $0.style == style }?.width ?? looks.first?.width ?? 150 }
}

enum WidgetRegistry {
    /// Order of the editor's widget list.
    static let all: [WidgetSpec] = [.agents, .music, .weather, .agenda, .reminders, .note, .pomodoro, .yazio, .github, .hevy, .clock,
                                         .devices, .countdown, .stocks, .system, .mirror, .ci, .aiUsage, .hydration, .devServers, .dayRecap]
    private static let byID = Dictionary(uniqueKeysWithValues: all.map { ($0.card.rawValue, $0) })
    static var cards: [HomeCard] { all.map(\.card) }
    static func spec(_ card: HomeCard) -> WidgetSpec? { byID[card.rawValue] }
}

/// Card of any widget, from the registry.
struct WidgetView: View {
    @ObservedObject var m: IslandModel
    let widget: HomeWidget
    var body: some View { widget.card.spec?.view(m, widget.style) ?? AnyView(EmptyView()) }
}
