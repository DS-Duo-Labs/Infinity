import RealityKit
import SwiftUI

/// The PBR 3D cat on the pet page and in the floating overlay. Shows the
/// pixel cat while the model loads or if it cannot load.
struct DesktopPetModelView: View {
    enum Framing {
        /// The pet page: a large view the user can turn by dragging.
        case page
        /// The floating overlay: drags move the overlay, so the cat stays turned.
        case overlay
    }

    let state: DesktopPetState
    var framing: Framing = .page
    var yaw: Binding<Float>?

    @State private var cat: Entity?
    @State private var failed = false

    init(state: DesktopPetState, framing: Framing = .page, yaw: Binding<Float>? = nil) {
        self.state = state
        self.framing = framing
        self.yaw = yaw
    }

    var body: some View {
        if let cat {
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                // `Date()` rather than the timeline date, so feeding and petting
                // show at once instead of at the next tick.
                DesktopPetModelScene(
                    cat: cat,
                    pose: state.pose(at: Date()),
                    pettedAt: state.lastPettedAt,
                    framing: framing,
                    yaw: yaw
                )
            }
        } else {
            DesktopPetAnimatedCat(state: state, frameInterval: 1.0 / 30)
                .frame(maxWidth: framing == .page ? 260 : nil)
                .overlay(alignment: .bottom) {
                    if !failed && framing == .page { ProgressView() }
                }
                .task {
                    do {
                        cat = try await DesktopPetModel.makeCat()
                    } catch {
                        failed = true
                    }
                }
        }
    }
}

private struct DesktopPetModelScene: View {
    let cat: Entity
    let pose: DesktopPetPose
    let pettedAt: Date?
    let framing: DesktopPetModelView.Framing
    let yaw: Binding<Float>?

    /// Turned a little so the cat shows its side as well as its face.
    @State private var localYaw: Float = -0.6
    @State private var dragStartYaw: Float?
    /// Turned by the drag. The cat keeps its own rotation, which stands the
    /// Z-up USD file upright.
    @State private var turntable = Entity()
    @State private var playback: DesktopPetPlaybackCoordinator

    init(
        cat: Entity,
        pose: DesktopPetPose,
        pettedAt: Date?,
        framing: DesktopPetModelView.Framing,
        yaw: Binding<Float>?
    ) {
        self.cat = cat
        self.pose = pose
        self.pettedAt = pettedAt
        self.framing = framing
        self.yaw = yaw
        _playback = State(initialValue: DesktopPetPlaybackCoordinator(pose: pose))
    }

    private var currentYaw: Float { yaw?.wrappedValue ?? localYaw }

    private func setYaw(_ value: Float) {
        if let yaw {
            yaw.wrappedValue = value
        } else {
            localYaw = value
        }
    }

    var body: some View {
        RealityView { content in
            let camera = PerspectiveCamera()
            switch framing {
            case .page: camera.look(at: [0, 0.6, 0], from: [0, 0.95, 3.1], relativeTo: nil)
            case .overlay: camera.look(at: [0, 0.55, 0], from: [0, 0.85, 3.1], relativeTo: nil)
            }
            content.add(camera)
            turntable.addChild(cat)
            content.add(turntable)
        } update: { _ in
            turntable.orientation = simd_quatf(angle: currentYaw, axis: [0, 1, 0])
        }
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    let start = dragStartYaw ?? currentYaw
                    dragStartYaw = start
                    setYaw(start + Float(value.translation.width) / 120)
                }
                .onEnded { _ in dragStartYaw = nil },
            isEnabled: framing == .page
        )
        .task(id: playback.request) {
            let request = playback.request
            switch request {
            case .idle(let pose):
                await DesktopPetModel.performIdle(pose, on: cat)
            case .interaction(let date):
                await DesktopPetModel.performInteraction(on: cat)
                guard !Task.isCancelled else { return }
                playback.interactionFinished(for: date)
            }
        }
        .onChange(of: pose, initial: true) { _, pose in
            playback.poseChanged(to: pose)
        }
        .onChange(of: pettedAt) { oldValue, newValue in
            guard let newValue, newValue != oldValue else { return }
            playback.petted(at: newValue)
        }
    }
}

@MainActor
private enum DesktopPetModel {
    /// Loaded once per launch; every view gets a clone that shares the mesh.
    private static var template: Task<Entity, Error>?

    static func makeCat() async throws -> Entity {
        let task = template ?? Task {
            let start = Date()
            let entity = try await Entity(named: "DesktopPetCat", in: .main)
            let seconds = String(format: "%.1f", Date().timeIntervalSince(start))
            DiagnosticLogger.shared.log(.lifecycle, "3D 小猫加载完成，用时 \(seconds) 秒")
            return entity
        }
        template = task
        do {
            return try await task.value.clone(recursive: true)
        } catch {
            template = nil
            DiagnosticLogger.shared.log(.lifecycle, "3D 小猫加载失败：\(error)", level: .error)
            throw error
        }
    }

    private static let transition: TimeInterval = 0.6

    /// Runs until the pose, interaction trigger, or view changes and cancels it.
    static func performIdle(_ pose: DesktopPetPose, on cat: Entity) async {
        guard let source = cat.availableAnimations.first?.definition else {
            DiagnosticLogger.shared.log(.lifecycle, "3D 小猫没有可播放的动作", level: .error)
            return
        }
        do {
            var previousID: String?
            while true {
                let clip = DesktopPetAnimationPolicy.nextIdle(
                    for: pose,
                    excluding: previousID,
                    choice: Int.random(in: Int.min...Int.max)
                )
                if clip.repeatsDuringIdle {
                    play(clip, from: source, on: cat)
                } else {
                    try await playOnce(clip, from: source, on: cat)
                    play(DesktopPetAnimationPolicy.baseLoop(for: pose), from: source, on: cat)
                }
                previousID = clip.id
                try await Task.sleep(
                    for: .seconds(Double.random(in: DesktopPetAnimationPolicy.idleDelayRange))
                )
            }
        } catch {
            // Cancelled: the pose changed or the view went away.
        }
    }

    static func performInteraction(on cat: Entity) async {
        guard let source = cat.availableAnimations.first?.definition else {
            DiagnosticLogger.shared.log(.lifecycle, "3D 小猫没有可播放的动作", level: .error)
            return
        }
        do {
            try await playOnce(DesktopPetAnimationPolicy.interactionClip, from: source, on: cat)
        } catch {
            // Cancelled by a newer touch or because the view went away.
        }
    }

    private static func play(_ clip: DesktopPetAnimationClip, from source: AnimationDefinition, on cat: Entity) {
        guard let resource = resource(clip, from: source) else { return }
        cat.playAnimation(resource.repeat(), transitionDuration: transition)
    }

    /// Returns a little before the clip ends, so the next animation blends in.
    private static func playOnce(
        _ clip: DesktopPetAnimationClip,
        from source: AnimationDefinition,
        on cat: Entity
    ) async throws {
        guard let resource = resource(clip, from: source) else { return }
        cat.playAnimation(resource, transitionDuration: transition)
        try await Task.sleep(for: .seconds(max(0, clip.duration - transition)))
    }

    private static func resource(
        _ clip: DesktopPetAnimationClip,
        from source: AnimationDefinition
    ) -> AnimationResource? {
        let view = AnimationView(
            source: source,
            trimStart: clip.frames.lowerBound / 30,
            trimEnd: clip.frames.upperBound / 30,
            speed: clip.speed
        )
        do {
            return try AnimationResource.generate(with: view)
        } catch {
            DiagnosticLogger.shared.log(.lifecycle, "3D 小猫动作生成失败：\(error)", level: .error)
            return nil
        }
    }
}
