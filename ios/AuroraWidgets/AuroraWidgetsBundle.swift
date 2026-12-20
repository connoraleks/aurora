import SwiftUI
import WidgetKit

/// Aurora's Home Screen and Lock Screen widgets. They read the snapshot the app writes to the
/// shared App Group (see `WidgetSync` in the app) and never touch the network.
@main
struct AuroraWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ContinueReadingWidget()
        BookStatsWidget()
        CoverWidget()
        TodayRingsWidget()
        CoverPosterWidget()
        YearShelfWidget()
        AuroraSkyWidget()
        ReadingGoalWidget()
        ReadingStreakWidget()
        ReadingTimerLiveActivity()
    }
}
