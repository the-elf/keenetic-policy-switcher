import KeeneticKit
import SwiftUI

struct DeviceRowView: View {
    let device: Device
    let policies: [Policy]
    let isUpdating: Bool
    let isFavorite: Bool
    let onPolicyChange: (String) -> Void
    let onFavoriteToggle: () -> Void
    let onRename: (String) -> Void

    @State private var showRenameAlert = false
    @State private var renameText = ""

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onFavoriteToggle) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .foregroundStyle(isFavorite ? .yellow : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")

            Image(systemName: device.online ? "wifi" : "wifi.slash")
                .foregroundStyle(device.online ? .green : .secondary)
                .imageScale(.large)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(device.displayName)
                    .font(.body)
                    .foregroundStyle(device.online ? .primary : .secondary)

                Text(secondLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            .contextMenu {
                Button {
                    renameText = device.displayName
                    showRenameAlert = true
                } label: {
                    Label("Rename", systemImage: "pencil")
                }
            }

            Spacer()

            if isUpdating {
                ProgressView()
            } else {
                Picker("Policy", selection: Binding(
                    get: { device.policyID },
                    set: { onPolicyChange($0) }
                )) {
                    ForEach(policies) { policy in
                        Text(policy.name).tag(policy.id)
                    }
                }
                .labelsHidden()
            }
        }
        .padding(.vertical, 4)
        .alert("Rename Device", isPresented: $showRenameAlert) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Rename") { onRename(renameText) }
        }
    }

    private var secondLine: String {
        if let ip = device.displayIP {
            return "\(ip) · \(device.mac)"
        }
        return device.mac
    }
}

#Preview {
    List {
        DeviceRowView(
            device: Device(mac: "a4:c3:65:12:34:8f", name: "Ilya-Laptop", hostname: "MacBook-Pro", ip: "192.168.1.42", online: true, policyID: "Policy0"),
            policies: [.defaultPolicy, Policy(id: "Policy0", name: "With VPN")],
            isUpdating: false,
            isFavorite: true,
            onPolicyChange: { _ in },
            onFavoriteToggle: {},
            onRename: { _ in }
        )
        DeviceRowView(
            device: Device(mac: "5c:1b:2c:3d:4e:52", name: "5c:1b:2c:3d:4e:52", hostname: "", ip: "0.0.0.0", online: false, policyID: "default"),
            policies: [.defaultPolicy],
            isUpdating: false,
            isFavorite: false,
            onPolicyChange: { _ in },
            onFavoriteToggle: {},
            onRename: { _ in }
        )
    }
}
