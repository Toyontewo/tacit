import SwiftUI

struct PermissionsList: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        GroupedCard {
            ForEach(PermissionKind.allCases) { kind in
                PermissionRow(kind: kind, status: model.permissions.status(kind)) {
                    Task { await model.permissions.request(kind) }
                } openSettings: {
                    model.permissions.openSettings(for: kind)
                }
            }
        }
    }
}

private struct PermissionRow: View {
    let kind: PermissionKind
    let status: PermissionStatus
    let request: () -> Void
    let openSettings: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(kind.title).font(Tacit.rowTitle).foregroundStyle(Tacit.ink)
                    if !kind.isRequired { TagChip(text: "Optional") }
                }
                Text(kind.explanation)
                    .font(Tacit.body)
                    .foregroundStyle(Tacit.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(status.label)
                    .font(Tacit.label)
                    .foregroundStyle(tint)
            }

            Spacer(minLength: 12)

            switch status {
            case .granted:
                EmptyView()
            case .askedOnFirstUse:
                VStack(alignment: .trailing, spacing: 6) {
                    Button("Ask Now", action: request).buttonStyle(.tacitSecondary)
                    Button("Open Settings", action: openSettings)
                        .buttonStyle(.plain)
                        .font(Tacit.meta.weight(.medium))
                        .foregroundStyle(Tacit.blue)
                }
            case .denied:
                Button("Open Settings", action: openSettings).buttonStyle(.tacitSecondary)
            case .notDetermined:
                Button("Allow", action: request).buttonStyle(.tacitPrimaryCompact)
            }
        }
    }

    private var icon: String {
        switch status {
        case .granted: "checkmark.circle.fill"
        case .denied: "xmark.octagon.fill"
        case .notDetermined: "circle.dashed"
        case .askedOnFirstUse: "info.circle"
        }
    }

    private var tint: Color {
        switch status {
        case .granted: Tacit.done
        case .denied: Tacit.danger
        case .notDetermined, .askedOnFirstUse: Tacit.ink3
        }
    }
}
