import NotchModuleKit
import Observation
import Services
import SwiftUI

/// Quick look at yourself before a call. The camera is on only while this page is open.
@MainActor
@Observable
public final class MirrorModule: NotchModule {
    public static let descriptor = ModuleDescriptor(
        id: "app.ultinotch.mirror",
        name: "Mirror",
        summary: "Check yourself before a call. The camera runs only while the page is open.",
        symbolName: "camera.fill",
        surfaces: [.expanded],
        permissions: [PermissionRequirement(.camera, reason: "Show your camera in the notch. Nothing is recorded.", isRequired: false)],
        enabledByDefault: true
    )

    public static var registration: ModuleRegistration {
        ModuleRegistration(descriptor: descriptor) { MirrorModule() }
    }

    public private(set) var hasAccess = CameraMirror.hasAccess

    public init() {}
    public func activate(context: ModuleContext) async throws {}
    public func deactivate() async {}

    func requestAccess() { Task { hasAccess = await CameraMirror.requestAccess() } }

    public func expandedView() -> AnyView? { AnyView(MirrorView(module: self)) }
}

struct MirrorView: View {
    let module: MirrorModule
    @State private var isOn = false

    var body: some View {
        Group {
            if module.hasAccess && isOn {
                CameraMirror().clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                Button {
                    isOn = true
                    if !module.hasAccess { module.requestAccess() }
                } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "person.crop.circle").font(.system(size: 28, weight: .light))
                        Text("Turn on mirror").font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.07)))
                }
                .buttonStyle(PressableStyle())
            }
        }
        .frame(maxWidth: 260, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
    }
}
