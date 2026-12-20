import SwiftUI
import WidgetKit

/// What the watch draws outside its app: the next event, on the watch face
/// and in the Smart Stack.
///
/// The Live Activity's card in the Smart Stack is not here: the iPhone's
/// widget extension draws it, and the system carries it over.
@main struct EventrailWatchWidgets: WidgetBundle {
    var body: some Widget {
        NextEventComplication()
    }
}
