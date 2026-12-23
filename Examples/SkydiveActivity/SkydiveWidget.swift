// Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
import ActivityKit
import SwiftUI
import WidgetKit

private struct Badge: View {
    let size: CGFloat
    var body: some View {
        SkydiveEmblem(size:size,compact:true)
    }
}

@main struct SkydiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for:SkydiveAttributes.self) { context in
            HStack(spacing:14) {
                Badge(size:48)
                VStack(alignment:.leading,spacing:3) {
                    Text("PocketGlide").font(.headline)
                    Text(context.state.phase.title).font(.subheadline).foregroundStyle(.secondary)
                    if let detail = context.state.phase.detail { Text(detail).font(.caption) }
                }
                Spacer()
                Image(systemName:"chevron.right").foregroundStyle(.secondary)
            }.padding(18)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Badge(size:40) }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing:3) {
                        Text("PocketGlide").font(.headline)
                        Text(context.state.phase.title).font(.caption).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let detail = context.state.phase.detail {
                        Text(detail).font(.caption).padding(.horizontal,8)
                    } else if let text = context.state.reply {
                        Text(verbatim:text).font(.subheadline).lineLimit(4)
                            .id(context.state.replyNumber)
                            .frame(maxWidth:.infinity,alignment:.leading).privacySensitive()
                            .padding(.horizontal,8)
                    }
                }
            } compactLeading: {
                if let number = context.state.replyNumber {
                    HStack(spacing:3) {
                        Badge(size:18)
                        Text(verbatim:String(number)).font(.caption2.monospacedDigit().bold()).foregroundStyle(.cyan)
                    }.accessibilityLabel("Reply \(number)")
                } else { Badge(size:22) }
            } compactTrailing: {
                if context.state.phase == .dataOff || context.state.phase == .dataOn {
                    Text(context.state.phase == .dataOff ? "Data off" : "Data on")
                        .font(.caption2.bold()).foregroundStyle(.orange).lineLimit(1).minimumScaleFactor(0.7)
                        .accessibilityLabel(context.state.phase.title)
                } else if context.state.phase == .finding || context.state.phase == .connecting || context.state.phase.detail != nil {
                    Image(systemName:context.state.phase == .finding ? "iphone.radiowaves.left.and.right" : "ellipsis")
                        .foregroundStyle(.cyan).accessibilityLabel(context.state.phase.title)
                } else if let text = context.state.reply {
                    Text(verbatim:text).font(.caption2.weight(.medium))
                        .lineLimit(1).truncationMode(.tail).frame(maxWidth:72,alignment:.leading)
                        .privacySensitive().id(context.state.replyNumber)
                } else if context.state.phase == .sharing {
                    Circle().fill(.cyan).frame(width:8,height:8).accessibilityLabel("Sharing")
                } else {
                    Image(systemName:"pause.fill").font(.caption2).foregroundStyle(.secondary)
                }
            } minimal: {
                if let number = context.state.replyNumber {
                    Text(verbatim:String(number)).font(.caption.monospacedDigit().bold())
                        .foregroundStyle(.cyan).id(number).accessibilityLabel("Reply \(number)")
                } else { Badge(size:22) }
            }
        }
    }
}
