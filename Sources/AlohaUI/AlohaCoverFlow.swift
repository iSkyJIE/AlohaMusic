import QuartzCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

// Cover Flow ported from Coda 0.1.6 (iSkyJIE/Coda):
// geometry CoverFlowView.swift:8-83, row/drag/spring :94-261,
// stage :340-383, cover/reflection :387-476, caption
// CoverFlowFlip.swift:540-564, play button
// CoverFlowPlayback.swift:77-118, overlay/title/empty
// PhoneCoverFlow.swift:82-85,174-183,272-360,512-543.
// Only colour is Aloha's: floor/caption ride the colour theme
// (ThemeBackdrop + themeAccent) instead of Coda's black/white
// floor. Gaps: no Core Animation flip picture between rows
// (CoverFlowFlip) — entry is a slide; no playlist/album
// target playback loading state; iPhone landscape only
// (no iPad/Mac wide switch, Aloha is iPhone/Duo).

struct AlohaCoverFlowGeometry: Equatable {
    static let reflectionRatio: CGFloat = 0.42
    private static let sideAngle: Double = 66
    private static let sideScale: CGFloat = 0.9
    private static let firstGap: CGFloat = 0.62
    private static let step: CGFloat = 0.25
    private static let perspective: CGFloat = 0.24

    let side: CGFloat
    let center: CGPoint
    let reach: Int

    init(size: CGSize) {
        side = min(400, max(60, min(size.height * 0.66, size.width * 0.46)))
        center = CGPoint(x: size.width / 2, y: max(side / 2 + 8, size.height * 0.46))
        let slots = (size.width / 2 / side - Self.firstGap) / Self.step
        reach = max(2, Int(slots.rounded(.up)) + 2)
    }

    func x(_ distance: CGFloat) -> CGFloat {
        let near = min(1, max(-1, distance))
        return (near * Self.firstGap + (distance - near) * Self.step) * side
    }

    var dragStep: CGFloat { side * 0.42 }

    func dimming(_ distance: CGFloat) -> Double {
        let distance = abs(distance)
        return Double(min(0.6, min(1, distance) * 0.16 + max(0, distance - 1) * 0.05))
    }

    func pose(_ distance: CGFloat, flip: CGFloat = 0) -> CATransform3D {
        let near = min(1, max(-1, distance))
        let centered = 1 - abs(near)
        let lift = 1 + 0.12 * abs(sin(flip * .pi / 2)) * centered
        let scale = (1 - abs(near) * (1 - Self.sideScale)) * lift
        let angle = Double(flip * centered) * 90 - Double(near) * Self.sideAngle
        var turn = CATransform3DIdentity
        turn.m34 = -Self.perspective / side
        turn = CATransform3DRotate(turn, angle * .pi / 180, 0, 1, 0)
        return CATransform3DScale(turn, scale, scale, 1)
    }

    func transform(_ distance: CGFloat) -> CATransform3D {
        let toOrigin = CATransform3DMakeTranslation(-side / 2, -side / 2, 0)
        let back = CATransform3DMakeTranslation(side / 2, side / 2, 0)
        return CATransform3DConcat(CATransform3DConcat(toOrigin, pose(distance)), back)
    }

    func visible(around position: CGFloat, count: Int) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let middle = min(count - 1, max(0, Int(position.rounded())))
        return max(0, middle - reach)..<min(count, middle + reach + 1)
    }
}

struct AlohaCoverFlowItem: Identifiable, Equatable {
    let id: String
    let coverURL: URL?
    let title: String
    let subtitle: String
}

extension View {
    /// iPhone landscape auto Cover Flow over a song-list page
    /// (PhoneCoverFlow.swift:82-85,174-183: width > height).
    func alohaPhoneCoverFlow(title: String, items: [AlohaCoverFlowItem],
                             isLoading: Bool, accent: Color,
                             onPlay: @escaping (Int) -> Void,
                             onOpen: ((Int) -> Void)? = nil) -> some View {
        modifier(AlohaCoverFlowModifier(title: title, items: items,
                                        isLoading: isLoading, accent: accent,
                                        onPlay: onPlay, onOpen: onOpen ?? onPlay))
    }
}

private struct AlohaCoverFlowModifier: ViewModifier {
    let title: String
    let items: [AlohaCoverFlowItem]
    let isLoading: Bool
    let accent: Color
    let onPlay: (Int) -> Void
    let onOpen: (Int) -> Void
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        GeometryReader { proxy in
            ZStack {
                content
                if proxy.size.width > proxy.size.height, proxy.size.width > 0 {
                    overlay(size: proxy.size)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.easeInOut(duration: 0.3), value: proxy.size.width > proxy.size.height)
        }
    }

    @ViewBuilder
    private func overlay(size: CGSize) -> some View {
        ZStack {
            // Theme floor instead of Coda black/white.
            Rectangle().fill(accent.opacity(colorScheme == .dark ? 0.16 : 0.10))
                .background(.ultraThinMaterial)
            if items.isEmpty {
                if isLoading {
                    ProgressView().controlSize(.large)
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "music.note.list")
                            .font(.system(size: 40, weight: .regular))
                            .foregroundStyle(.secondary)
                        Text(L.string("coda.noSongs"))
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                AlohaCoverFlowView(items: items, accent: accent,
                                   onPlay: onPlay, onOpen: onOpen)
            }
            Text(title)
                .font(.system(size: 17, weight: .semibold))
                .lineLimit(1).truncationMode(.tail)
                .padding(.horizontal, 112).padding(.top, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .allowsHitTesting(false)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .ignoresSafeArea()
    }
}

struct AlohaCoverFlowView: View {
    let items: [AlohaCoverFlowItem]
    let accent: Color
    let onPlay: (Int) -> Void
    let onOpen: (Int) -> Void

    @State private var position: CGFloat = 0
    @State private var dragOrigin: CGFloat?
    @GestureState private var isTouching = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(iOS)
    @State private var feedback = UISelectionFeedbackGenerator()
    @State private var lastTickIndex = 0
    @State private var lastTick: CFTimeInterval = 0
    #endif

    private var lastIndex: CGFloat { CGFloat(max(0, items.count - 1)) }

    var body: some View {
        GeometryReader { proxy in
            let geometry = AlohaCoverFlowGeometry(size: proxy.size)
            ZStack(alignment: .top) {
                stage(geometry)
                    .frame(width: proxy.size.width, height: proxy.size.height,
                           alignment: .topLeading)
                caption
                    .frame(maxWidth: max(0, proxy.size.width - 160))
                    .padding(.top, geometry.center.y + geometry.side / 2 + 14)
                    .allowsHitTesting(false)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .contentShape(Rectangle())
            .gesture(drag(geometry))
        }
        .clipped()
        .onChange(of: isTouching) { touching in
            guard !touching, dragOrigin != nil else { return }
            DispatchQueue.main.async {
                guard dragOrigin != nil else { return }
                dragOrigin = nil
                settle(velocity: 0)
            }
        }
        .onChange(of: items) { _ in
            position = min(lastIndex, max(0, position.rounded()))
        }
        .accessibilityElement(children: .contain)
        .accessibilityAdjustableAction { direction in
            move(to: position.rounded() + (direction == .increment ? 1 : -1))
        }
    }

    private var caption: some View {
        AlohaCoverFlowCaption(position: position, items: items)
            .accessibilityElement(children: .combine)
    }

    private func stage(_ geometry: AlohaCoverFlowGeometry) -> some View {
        let range = geometry.visible(around: position, count: items.count)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(range), id: \.self) { index in
                let distance = CGFloat(index) - position
                AlohaCoverFlowCover(item: items[index], side: geometry.side, accent: accent)
                    .overlay(Color.black.opacity(geometry.dimming(distance) * 0.6)
                        .allowsHitTesting(false))
                    .contentShape(Rectangle())
                    .onTapGesture { tap(index) }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "\(items[index].title), \(items[index].subtitle)"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { tap(index) }
                    .overlay(alignment: .topTrailing) {
                        if abs(distance) < 0.5 {
                            AlohaCoverFlowPlayButton(side: geometry.side, accent: accent) {
                                onPlay(index)
                            }
                            .opacity(Double(1 - abs(distance) * 2))
                        }
                    }
                    .projectionEffect(ProjectionTransform(geometry.transform(distance)))
                    .offset(x: geometry.center.x - geometry.side / 2 + geometry.x(distance),
                            y: geometry.center.y - geometry.side / 2)
                    .zIndex(-Double(abs(distance)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func tap(_ index: Int) {
        guard items.indices.contains(index) else { return }
        if abs(position - CGFloat(index)) < 0.5 { onOpen(index) }
        else { move(to: CGFloat(index)) }
    }

    private func drag(_ geometry: AlohaCoverFlowGeometry) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .updating($isTouching) { _, touching, _ in touching = true }
            .onChanged { value in
                let origin = dragOrigin ?? position
                if dragOrigin == nil {
                    #if os(iOS)
                    feedback.prepare()
                    #endif
                }
                dragOrigin = origin
                follow(origin - value.translation.width / geometry.dragStep)
            }
            .onEnded { value in
                dragOrigin = nil
                settle(velocity: -(value.predictedEndTranslation.width
                    - value.translation.width) / geometry.dragStep / 0.25)
            }
    }

    private func follow(_ next: CGFloat) {
        let bounded = min(lastIndex, max(0, next))
        let target = bounded + (next - bounded) * 0.25
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { position = target }
        tick(target)
    }

    private func settle(velocity: CGFloat) {
        move(to: (position + velocity * 0.22).rounded(), velocity: velocity)
    }

    private func move(to target: CGFloat, velocity: CGFloat = 0) {
        let target = min(lastIndex, max(0, target))
        let from = position
        if reduceMotion { follow(target); return }
        let distance = target - from
        guard distance != 0 else { position = target; return }
        let frequency: Double = abs(distance) > 4 ? 7 : 10
        let initial = max(-frequency, min(frequency, Double(velocity / distance)))
        withAnimation(.interpolatingSpring(mass: 1, stiffness: frequency * frequency,
                                           damping: 2 * frequency,
                                           initialVelocity: initial)) {
            position = target
        }
    }

    private func tick(_ position: CGFloat) {
        #if os(iOS)
        guard items.count > 0, abs(position - CGFloat(lastTickIndex)) > 0.55 else { return }
        let next = min(items.count - 1, max(0, Int(position.rounded())))
        guard next != lastTickIndex else { return }
        lastTickIndex = next
        let now = CACurrentMediaTime()
        guard now - lastTick > 0.035 else { return }
        lastTick = now
        feedback.selectionChanged()
        feedback.prepare()
        #endif
    }
}

private struct AlohaCoverFlowCaption: View, Animatable {
    var position: CGFloat
    let items: [AlohaCoverFlowItem]

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        if !items.isEmpty {
            let item = items[min(items.count - 1, max(0, Int(position.rounded())))]
            VStack(spacing: 3) {
                Text(item.title).font(.system(size: 17, weight: .semibold))
                Text(item.subtitle).font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .shadow(color: .black.opacity(0.2), radius: 4)
        }
    }
}

private struct AlohaCoverFlowCover: View {
    let item: AlohaCoverFlowItem
    let side: CGFloat
    let accent: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 1) {
            face
            Rectangle()
                .fill(accent.opacity(colorScheme == .dark ? 0.16 : 0.10))
                .frame(width: side, height: side * AlohaCoverFlowGeometry.reflectionRatio)
                .overlay(alignment: .top) { face.scaleEffect(x: 1, y: -1) }
                .overlay {
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: accent.opacity(0.55), location: 0.55),
                        .init(color: accent.opacity(0.95), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                    .opacity(0.35)
                }
                .clipped()
                .allowsHitTesting(false)
        }
        .frame(width: side)
    }

    @ViewBuilder
    private var face: some View {
        Group {
            if let url = item.coverURL {
                CachedCoverImage(url: url) { $0.resizable().scaledToFill() }
                    placeholder: { placeholder }
            } else {
                placeholder
            }
        }
        .frame(width: side, height: side)
        .clipped()
    }

    private var placeholder: some View {
        ZStack {
            accent.opacity(0.18)
            Image(systemName: "music.note")
                .font(.system(size: side * 0.2, weight: .medium))
                .foregroundStyle(accent.opacity(0.6))
        }
    }
}

private struct AlohaCoverFlowPlayButton: View {
    let side: CGFloat
    let accent: Color
    let onPlay: () -> Void

    private var size: CGFloat { max(36, min(48, side * 0.17)) }

    var body: some View {
        Button(action: onPlay) {
            ZStack {
                Circle().fill(accent.opacity(0.9))
                Circle().strokeBorder(.white.opacity(0.25), lineWidth: 0.5)
                Image(systemName: "play.fill")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.white)
                    .offset(x: size * 0.03)
            }
            .frame(width: size, height: size)
            .padding(8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.string("coda.playAll"))
        .accessibilityIdentifier("coverFlowPlay")
    }
}
