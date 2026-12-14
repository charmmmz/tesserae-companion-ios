import SwiftUI
import UIKit

// Each navigation stack owns its endpoints. Keep weak references so a scrolled-out
// cell, a previous connection or a dismissed page cannot supply an old image.
@MainActor
final class PreviewTransition {
    private var sources: [AnyHashable: WeakAnchor] = [:]
    fileprivate weak var destination: Anchor?
    fileprivate weak var activeOverlay: UIView?

    struct ArtworkFrame {
        let rect: CGRect
        let radius: CGFloat

        init(size: CGSize, bounds: CGRect, fill: Bool, radius: CGFloat) {
            rect = PreviewTransition.imageRect(size, in: bounds, fill: fill)
            let touchesCorners = abs(rect.width - bounds.width) < 1 && abs(rect.height - bounds.height) < 1
            self.radius = touchesCorners ? radius : 0
        }
    }

    func source(for id: AnyHashable) -> Anchor? {
        sources[id]?.view
    }

    private struct WeakAnchor {
        weak var view: Anchor?
    }

    final class Anchor: UIView {
        private weak var owner: PreviewTransition?
        private var id: AnyHashable?
        var image: UIImage?
        var data: Data?
        var fills = false
        var artworkRadius: CGFloat = 0

        func bind(to owner: PreviewTransition, id: AnyHashable?) {
            // An outgoing grid cell can update after its replacement has registered.
            // Refresh its artwork without reclaiming the new cell's source ID.
            guard self.owner !== owner || self.id != id else { return }
            unregister()
            self.owner = owner
            self.id = id
            if let id {
                owner.sources[id] = WeakAnchor(view: self)
            } else {
                owner.destination = self
            }
        }

        func artworkFrame(for image: UIImage, in page: UIView) -> ArtworkFrame? {
            guard isDescendant(of: page) else { return nil }
            let frame = ArtworkFrame(size: image.size, bounds: convert(bounds, to: page),
                                     fill: fills, radius: artworkRadius)
            return PreviewTransition.isVisible(frame.rect, in: page) ? frame : nil
        }

        func unregister() {
            if let id, owner?.sources[id]?.view === self {
                owner?.sources[id] = nil
            }
            if owner?.destination === self { owner?.destination = nil }
            owner = nil
            id = nil
        }
    }

    static func isVisible(_ rect: CGRect, in page: UIView) -> Bool {
        let visible = page.bounds.inset(by: page.safeAreaInsets)
        return !rect.isEmpty && visible.contains(CGPoint(x: rect.midX, y: rect.midY))
    }

    nonisolated static func imageRect(_ size: CGSize, in rect: CGRect, fill: Bool) -> CGRect {
        guard !rect.isEmpty, size.width > 0, size.height > 0 else { return .zero }
        if fill { return rect }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
    }
}

extension View {
    func previewSource<ID: Hashable>(
        _ id: ID, in transition: PreviewTransition, image: UIImage? = nil, data: Data? = nil, fill: Bool = false
    ) -> some View {
        overlay {
            PreviewAnchor(owner: transition, id: id, image: image, data: data, fill: fill)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    func previewDestination(photoID: String? = nil, image: UIImage? = nil, cornerRadius: CGFloat = 9) -> some View {
        modifier(PreviewDestination(photoID: photoID, image: image, cornerRadius: cornerRadius))
    }

    func previewNavigationTransition<ID: Hashable & Sendable>(
        sourceID: ID?, in transition: PreviewTransition
    ) -> some View {
        modifier(PreviewNavigationTransition(owner: transition, sourceID: sourceID.map(AnyHashable.init)))
    }
}

private struct PreviewLanding {
    let owner: PreviewTransition
    let id: AnyHashable
}

private extension EnvironmentValues {
    @Entry var previewLanding: PreviewLanding?
}

private struct PreviewNavigationTransition: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let owner: PreviewTransition
    let sourceID: AnyHashable?

    func body(content: Content) -> some View {
        let landing = reduceMotion ? nil : sourceID.map { PreviewLanding(owner: owner, id: $0) }
        content
            .environment(\.previewLanding, landing)
            .overlay {
                if let landing {
                    PreviewNavigationObserver(landing: landing)
                        .ignoresSafeArea()
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}

private struct PreviewDestination: ViewModifier {
    @Environment(\.previewLanding) private var landing
    let photoID: String?
    let image: UIImage?
    let cornerRadius: CGFloat

    func body(content: Content) -> some View {
        content.overlay {
            if let landing, photoID == nil || landing.id == photoID.map(AnyHashable.init) {
                PreviewAnchor(owner: landing.owner, id: nil, image: image, cornerRadius: cornerRadius)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

private struct PreviewAnchor: UIViewRepresentable {
    let owner: PreviewTransition
    let id: AnyHashable?
    var image: UIImage?
    var data: Data?
    var fill = false
    var cornerRadius: CGFloat = 9

    func makeUIView(context: Context) -> PreviewTransition.Anchor {
        let anchor = PreviewTransition.Anchor()
        anchor.isUserInteractionEnabled = false
        return anchor
    }

    func updateUIView(_ anchor: PreviewTransition.Anchor, context: Context) {
        anchor.bind(to: owner, id: id)
        anchor.image = image
        anchor.data = data
        anchor.fills = fill
        anchor.artworkRadius = fill ? 0 : cornerRadius
    }

    static func dismantleUIView(_ anchor: PreviewTransition.Anchor, coordinator: ()) {
        anchor.unregister()
    }
}

// Join the system navigation animation, including interactive cancellation.
// Only an image travels between the two endpoints. Neither page is scaled.
private struct PreviewNavigationObserver: UIViewControllerRepresentable {
    let landing: PreviewLanding

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.landing = landing
    }

    final class Controller: UIViewController {
        var landing: PreviewLanding?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            coordinate(entering: true)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            coordinate(entering: false)
        }

        private func coordinate(entering: Bool) {
            guard let landing, let transition = transitionCoordinator, transition.isAnimated,
                  let detail = transition.viewController(forKey: entering ? .to : .from),
                  let list = transition.viewController(forKey: entering ? .from : .to),
                  let navigation = detail.navigationController,
                  list.navigationController === navigation else { return }
            var page = parent
            while let current = page, current !== detail { page = current.parent }
            guard page === detail, landing.owner.activeOverlay == nil else { return }

            var handoff: PreviewHandoff?
            transition.animate(alongsideTransition: { context in
                guard let source = landing.owner.source(for: landing.id),
                      let target = landing.owner.destination,
                      let thumbnail = source.image ?? source.data.flatMap(UIImage.init(data:)) else { return }
                let image = entering ? thumbnail : target.image ?? thumbnail
                guard let small = source.artworkFrame(for: image, in: list.view),
                      let large = target.artworkFrame(for: image, in: detail.view),
                      let previous = navigation.view.snapshotView(afterScreenUpdates: false) else { return }

                let start = entering ? small : large
                let incoming: UIView = entering ? detail.view : list.view
                let preview = PreviewHandoff(previous: previous, image: image)
                handoff = preview
                landing.owner.activeOverlay = preview.overlay
                preview.install(in: navigation.view, at: start)

                let duration = context.transitionDuration
                if context.isInteractive {
                    // Register inside the coordinator so the gesture drives and reverses all tracks.
                    let end = entering ? large : small
                    preview.followGesture(to: end, duration: duration)
                    preview.capture(incoming, at: end, after: 0)
                } else {
                    // Wait for the large title to collapse before measuring the landing point.
                    DispatchQueue.main.async {
                        guard preview.overlay.superview != nil else { return }
                        let anchor = entering ? landing.owner.destination : landing.owner.source(for: landing.id)
                        guard let settled = anchor?.artworkFrame(for: image, in: incoming) else {
                            preview.overlay.removeFromSuperview()
                            return
                        }
                        preview.animate(to: settled, duration: duration)
                        preview.capture(incoming, at: settled, after: duration * 0.21)
                    }
                }
            }, completion: { context in
                guard let handoff else { return }
                landing.owner.activeOverlay = nil
                handoff.finish(cancelled: context.isCancelled)
            })
        }
    }
}

// The native stack still owns navigation, draft protection and the edge gesture.
// Its pages slide in different containers. Fade stationary snapshots above both
// (including the outgoing search bar), leaving the live views untouched.
@MainActor
private final class PreviewHandoff {
    let overlay = UIView()
    private let outgoing: UIView
    private let incoming = UIView()
    private let artwork: UIImageView

    init(previous: UIView, image: UIImage) {
        outgoing = previous
        artwork = UIImageView(image: image)
        artwork.contentMode = .scaleAspectFill
        artwork.clipsToBounds = true
        artwork.layer.cornerCurve = .continuous
        overlay.isUserInteractionEnabled = false
        overlay.accessibilityElementsHidden = true
        overlay.backgroundColor = UIColor(TesseraeTheme.background)
    }

    func install(in host: UIView, at start: PreviewTransition.ArtworkFrame) {
        // UIKit is already animating here. Pin the initial frame before joining it.
        UIView.performWithoutAnimation {
            overlay.frame = host.bounds
            outgoing.frame = overlay.bounds
            incoming.frame = overlay.bounds
            incoming.alpha = 0
            cover(start, in: outgoing)
            move(to: start)
            overlay.addSubview(outgoing)
            overlay.addSubview(incoming)
            overlay.addSubview(artwork)
            host.addSubview(overlay)
        }
    }

    private func cover(_ frame: PreviewTransition.ArtworkFrame, in snapshot: UIView) {
        // The fitted image can have square corners inside a rounded portrait panel.
        let cover = UIView(frame: frame.rect.integral)
        cover.backgroundColor = UIColor(TesseraeTheme.surfaceInset)
        cover.layer.cornerCurve = .continuous
        cover.layer.cornerRadius = max(0, frame.radius - 1)
        snapshot.addSubview(cover)
    }

    func capture(_ page: UIView, at end: PreviewTransition.ArtworkFrame, after delay: TimeInterval) {
        // Capture once, after layout but before the page becomes visible. Never
        // snapshot the live navigation bar partway through its own animation.
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, overlay.superview != nil,
                  let snapshot = page.snapshotView(afterScreenUpdates: true) else { return }
            snapshot.frame = incoming.bounds
            cover(end, in: snapshot)
            incoming.addSubview(snapshot)
        }
    }

    func animate(to end: PreviewTransition.ArtworkFrame, duration: TimeInterval) {
        UIView.animate(withDuration: duration * 0.55) { self.outgoing.alpha = 0 }
        UIView.animate(withDuration: duration * 0.52, delay: duration * 0.30) { self.incoming.alpha = 1 }
        UIView.animate(withDuration: duration * 0.70) { self.move(to: end) }
    }

    func followGesture(to end: PreviewTransition.ArtworkFrame, duration: TimeInterval) {
        UIView.animateKeyframes(withDuration: duration, delay: 0) {
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.56) { self.outgoing.alpha = 0 }
            UIView.addKeyframe(withRelativeStartTime: 0.36, relativeDuration: 0.48) { self.incoming.alpha = 1 }
        }
        move(to: end)
    }

    private func move(to end: PreviewTransition.ArtworkFrame) {
        artwork.frame = end.rect
        artwork.layer.cornerRadius = end.radius
    }

    func finish(cancelled: Bool) {
        // Revealing the underlying page even a few frames before UIKit finishes
        // the slide produces a second, horizontally offset copy of its labels.
        guard !cancelled, overlay.superview != nil else {
            overlay.removeFromSuperview()
            return
        }
        UIView.animate(withDuration: 0.08, delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.overlay.alpha = 0
        } completion: { _ in
            self.overlay.removeFromSuperview()
        }
    }
}

@MainActor
final class PreviewImageCache {
    static let shared = PreviewImageCache()

    private let images = NSCache<NSData, UIImage>()

    private init() {
        images.countLimit = 48
    }

    func image(for data: Data?) -> UIImage? {
        guard let data else { return nil }
        let key = data as NSData
        if let cached = images.object(forKey: key) {
            return cached
        }
        guard let image = UIImage(data: data) else { return nil }
        images.setObject(image, forKey: key)
        return image
    }
}

struct PreviewArtwork: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let state: PreviewImageState?
    let placeholderSystemName: String
    let placeholderLabel: String
    let imageLabel: String
    let accessibilityIdentifier: String
    var placeholderDetail: String?
    var contentMode: ContentMode = .fit
    var cachesDecodedImage = true
    var decodedImage: UIImage?

    var body: some View {
        ZStack {
            TesseraeTheme.surfaceInset

            if let image {
                previewImage(image)
            } else {
                VStack(spacing: 4) {
                    Image(systemName: placeholderSystemName)
                        .font(.headline)
                    if let placeholderDetail {
                        Text(placeholderDetail)
                            .font(.caption2.monospaced())
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.68)
                    }
                }
                .padding(5)
                .foregroundStyle(TesseraeTheme.accent)
            }

            if state?.showsProgress == true {
                ProgressView()
                    .tint(TesseraeTheme.info)
                    .controlSize(.small)
                    .padding(8)
                    .background(.thinMaterial, in: Circle())
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityIdentifier(accessibilityIdentifier)
        .accessibilityLabel(image == nil ? placeholderLabel : imageLabel)
    }

    private var image: UIImage? {
        if let decodedImage { return decodedImage }
        guard cachesDecodedImage else { return state?.data.flatMap { UIImage(data: $0) } }
        return PreviewImageCache.shared.image(for: state?.data)
    }

    @ViewBuilder
    private func previewImage(_ image: UIImage) -> some View {
        if contentMode == .fill {
            Image(uiImage: image)
                .resizable()
                .interpolation(.none)
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        } else {
            Image(uiImage: image)
                .resizable()
                .interpolation(.none)
                .scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
