// Modified by ohadza1 for PocketGlide from JuanQuenga/skydive-ios (1f6c41b). See MODIFICATIONS.md.
import SwiftUI

/// Static fallback and Live Activity badge.
struct SkydiveEmblem: View {
    let size: CGFloat
    var compact = false

    var body: some View {
        Image(compact ? "PocketGlideIcon" : "PocketGlideHero")
            .resizable()
            .frame(width:size,height:size)
            .scaleEffect(compact ? 1 : 1.265)
            .clipShape(Circle())
            .accessibilityLabel("PocketGlide")
    }
}
