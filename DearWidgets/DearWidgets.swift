import AppIntents
import SwiftUI
import WidgetKit

@main
struct DearWidgets: WidgetBundle {
    var body: some Widget {
        QuickCaptureControl()
        QuickCaptureWidget()
    }
}

enum WidgetKinds {
    static let captureControl = "com.levensailor.dear.quick-capture"
    static let captureWidget = "com.levensailor.dear.capture"
}

/// A Control Center, Lock Screen, and Action button control that opens Dear to a blank capture.
struct QuickCaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKinds.captureControl) {
            ControlWidgetButton(action: QuickCaptureIntent()) {
                Label("Quick Capture", systemImage: "square.and.pencil")
            }
        }
        .displayName("Dear Quick Capture")
        .description("Write a note that saves to Inbox. On-device intelligence names it when that is on.")
    }
}

struct CaptureEntry: TimelineEntry {
    let date: Date
}

struct CaptureProvider: TimelineProvider {
    func placeholder(in context: Context) -> CaptureEntry { CaptureEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (CaptureEntry) -> Void) {
        completion(CaptureEntry(date: .now))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CaptureEntry>) -> Void) {
        completion(Timeline(entries: [CaptureEntry(date: .now)], policy: .never))
    }
}

/// Lock Screen widgets that open the capture sheet.
struct QuickCaptureWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKinds.captureWidget, provider: CaptureProvider()) { _ in
            CaptureWidgetView()
        }
        .configurationDisplayName("Quick Capture")
        .description("Tap to write a note in Dear.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct CaptureWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .widgetURL(AppRequest.captureURL)
            .containerBackground(for: .widget) { Color.clear }
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryRectangular:
            HStack(spacing: 8) {
                Image(systemName: "square.and.pencil").font(.title2.weight(.semibold))
                VStack(alignment: .leading, spacing: 0) {
                    Text("DEAR").font(.headline.weight(.black))
                    Text("Quick capture").font(.caption)
                }
                Spacer(minLength: 0)
            }
        case .accessoryInline:
            Label("Capture in Dear", systemImage: "square.and.pencil")
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "square.and.pencil").font(.title2.weight(.semibold))
            }
        }
    }
}
