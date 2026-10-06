import KeeneticKit
import SwiftUI

/// One device row of the Devices tab (§15.4): star, presence dot, inline
/// editable name over an `IP · MAC` caption, policy picker on the right.
struct DeviceSettingsRowView: View {
    let device: Device
    let policies: [Policy]
    let isUpdating: Bool
    let isFavorite: Bool
    let onPolicyChange: (String) -> Void
    let onFavoriteToggle: () -> Void
    let onRename: (String) -> Void

    @State private var nameText: String
    @FocusState private var nameFocused: Bool

    init(
        device: Device,
        policies: [Policy],
        isUpdating: Bool,
        isFavorite: Bool,
        onPolicyChange: @escaping (String) -> Void,
        onFavoriteToggle: @escaping () -> Void,
        onRename: @escaping (String) -> Void
    ) {
        self.device = device
        self.policies = policies
        self.isUpdating = isUpdating
        self.isFavorite = isFavorite
        self.onPolicyChange = onPolicyChange
        self.onFavoriteToggle = onFavoriteToggle
        self.onRename = onRename
        _nameText = State(initialValue: device.displayName)
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onFavoriteToggle) {
                Image(systemName: isFavorite ? "star.fill" : "star")
                    .foregroundStyle(isFavorite ? .yellow : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFavorite ? "Remove from favorites" : "Add to favorites")

            Circle()
                .fill(device.online ? Color.green : Color.secondary)
                .frame(width: 9, height: 9)
                .accessibilityLabel(device.online ? "Online" : "Offline")

            VStack(alignment: .leading, spacing: 2) {
                // The title is only for accessibility: a Form row would
                // otherwise render it as a label column, pushing the name
                // into the value column (§15.4: the name is the primary text).
                TextField("Device name", text: $nameText)
                    .labelsHidden()
                    // Borderless until focused; the focus ring is the system's.
                    .textFieldStyle(.plain)
                    .focused($nameFocused)
                    .onSubmit(commitName)
                    .onChange(of: nameFocused) { _, focused in
                        if !focused { commitName() }
                    }
                Text(caption)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if isUpdating {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Updating…").foregroundStyle(.secondary)
                }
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
                .frame(width: 128)
            }
        }
        .padding(.vertical, 2)
        // Whole row, so no control in it (name field, picker) gets a Form
        // label column.
        .labelsHidden()
        // Follow router-side changes (reload, rollback after a failed rename)
        // unless the user is typing.
        .onChange(of: device.displayName) { _, new in
            if !nameFocused { nameText = new }
        }
    }

    /// `Offline · MAC` for offline hosts, whose IP is meaningless (§15.4).
    private var caption: String {
        guard device.online else { return "Offline · \(device.mac)" }
        if let ip = device.displayIP { return "\(ip) · \(device.mac)" }
        return device.mac
    }

    /// Enter or focus loss. The core rejects a blank name with an alert and
    /// skips unchanged ones, so only reset the field here.
    private func commitName() {
        if nameText != device.displayName { onRename(nameText) }
        // A rejected/failed rename leaves device.displayName as it was:
        // show that rather than the discarded text.
        if nameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            nameText = device.displayName
        }
    }
}
