import SwiftUI

/// The forecast line under the session ring and on the weekly card. The
/// session names only the time, as its window lasts five hours; the week
/// names the day as well.
struct UsageForecastLabel: View {
    let forecast: UsageForecast
    var showsWeekday = false

    var body: some View {
        switch forecast {
        case .runsOut(let date):
            if showsWeekday {
                Text("Aufgebraucht voraussichtlich \(date, format: .dateTime.weekday(.abbreviated).hour().minute())")
            } else {
                Text("Limit voraussichtlich um \(date, format: .dateTime.hour().minute())")
            }
        case .lastsUntilReset:
            Text("Reicht bis zum Reset")
        }
    }
}
