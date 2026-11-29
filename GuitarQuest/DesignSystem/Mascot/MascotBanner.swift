import SwiftUI

/// Content for the bottom feedback banner (the "correct / incorrect" sheet).
struct BannerContent: Identifiable, Equatable {
    enum Kind { case success, info, warning, failure }

    let id = UUID()
    var kind: Kind
    var title: String
    var message: String?
    var buttonTitle: String?

    static func == (lhs: BannerContent, rhs: BannerContent) -> Bool { lhs.id == rhs.id }
}

extension BannerContent.Kind {
    var tone: Tone {
        switch self {
        case .success: .green
        case .info:    .blue
        case .warning: .orange
        case .failure: .coral
        }
    }

    var mood: MascotMood {
        switch self {
        case .success: .ecstatic
        case .info:    .encouraging
        case .warning: .worried
        case .failure: .sad
        }
    }

    var systemImage: String {
        switch self {
        case .success: "checkmark.circle.fill"
        case .info:    "lightbulb.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .failure: "xmark.circle.fill"
        }
    }
}

/// Bottom panel: Picky + title + message + big tactile button, tinted by outcome.
struct MascotBanner: View {
    let content: BannerContent
    var onContinue: () -> Void = {}

    var body: some View {
        let tone = content.kind.tone
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                MascotView(mood: content.kind.mood, size: 64, reactionTrigger: 1)
                VStack(alignment: .leading, spacing: 4) {
                    Label(content.title, systemImage: content.kind.systemImage)
                        .font(AppFont.title)
                        .foregroundStyle(tone.shadow)
                    if let message = content.message {
                        Text(message)
                            .font(AppFont.body)
                            .foregroundStyle(tone.shadow.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            if let buttonTitle = content.buttonTitle {
                Button(buttonTitle, action: onContinue)
                    .buttonStyle(.tactile(tone))
            }
        }
        .padding(20)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(tone.tint.ignoresSafeArea(edges: .bottom))
        .onAppear {
            switch content.kind {
            case .success: Haptics.success()
            case .failure: Haptics.error()
            case .warning: Haptics.warning()
            case .info:    break
            }
        }
    }
}

/// Speech-bubble variant for tips (lesson intros, tuner hints).
struct MascotSpeechBubble: View {
    let text: String
    var mood: MascotMood = .encouraging
    var mascotSize: CGFloat = 72

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            MascotView(mood: mood, size: mascotSize)
            HStack(spacing: 0) {
                Triangle()
                    .fill(Palette.surface)
                    .overlay { Triangle().stroke(Palette.border, lineWidth: 2) }
                    .frame(width: 14, height: 12)
                    .rotationEffect(.degrees(90))
                    .offset(x: 3)
                    .zIndex(1)
                Text(text)
                    .font(AppFont.body)
                    .foregroundStyle(Palette.ink)
                    .padding(14)
                    .background {
                        RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous)
                            .fill(Palette.surface)
                            .overlay {
                                RoundedRectangle(cornerRadius: Metrics.corner, style: .continuous)
                                    .strokeBorder(Palette.border, lineWidth: 2)
                            }
                    }
            }
        }
    }
}

extension View {
    /// Slides a `MascotBanner` up from the bottom while `item` is non-nil.
    func mascotBanner(item: Binding<BannerContent?>, onContinue: @escaping (BannerContent) -> Void = { _ in }) -> some View {
        overlay(alignment: .bottom) {
            if let content = item.wrappedValue {
                MascotBanner(content: content) {
                    onContinue(content)
                    item.wrappedValue = nil
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.82), value: item.wrappedValue)
    }
}
