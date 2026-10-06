import AppKit

/// Turns a `MenuModel` into `NSMenuItem`s and makes no decisions (§10): what
/// to show, what is checked and what is disabled were all settled by
/// `MenuModelBuilder`. Standard items only — no custom views, no hardcoded
/// colors (§7.5, §15.5).
@MainActor
final class MenuRenderer: NSObject {
    private let onAction: (MenuModel.Action) -> Void
    private let onSelectPolicy: (_ mac: String, _ policyID: String) -> Void

    init(
        onAction: @escaping (MenuModel.Action) -> Void,
        onSelectPolicy: @escaping (_ mac: String, _ policyID: String) -> Void
    ) {
        self.onAction = onAction
        self.onSelectPolicy = onSelectPolicy
    }

    /// What `render` last applied to a given menu, so the next call can diff
    /// against it. Kept here (not in the controller) because only the renderer
    /// knows the items it built correspond 1:1 to the model's entries.
    private var applied: MenuModel?

    /// Updates `menu` for `model`. When the structure matches what was last
    /// applied (same entry kinds, same device MACs and policy ids) only the
    /// changed properties of the existing items are mutated, so a refresh that
    /// completes while a submenu is open doesn't tear it down (§9, "in place").
    /// Otherwise the menu is rebuilt. It only compares and applies — what to
    /// show was already decided by `MenuModelBuilder`.
    func render(_ model: MenuModel, into menu: NSMenu) {
        if let old = applied, Self.sameStructure(old, model), menu.items.count == model.entries.count {
            for (item, entry) in zip(menu.items, model.entries) {
                update(item, with: entry)
            }
        } else {
            menu.removeAllItems()
            for entry in model.entries {
                menu.addItem(item(for: entry))
            }
        }
        applied = model
    }

    // MARK: - Structure comparison

    private static func sameStructure(_ a: MenuModel, _ b: MenuModel) -> Bool {
        a.entries.count == b.entries.count && zip(a.entries, b.entries).allSatisfy(sameStructure)
    }

    private static func sameStructure(_ a: MenuModel.Entry, _ b: MenuModel.Entry) -> Bool {
        switch (a, b) {
        case (.separator, .separator), (.label, .label):
            return true
        case (.action(let x), .action(let y)):
            return x == y
        case (.device(let x), .device(let y)):
            return sameStructure(x, y)
        case (.submenu(_, let x), .submenu(_, let y)):
            return x.count == y.count && zip(x, y).allSatisfy(sameStructure)
        default:
            return false
        }
    }

    private static func sameStructure(_ a: MenuModel.DeviceEntry, _ b: MenuModel.DeviceEntry) -> Bool {
        a.mac == b.mac && a.policies.map(\.id) == b.policies.map(\.id)
    }

    // MARK: - In-place update

    private func update(_ item: NSMenuItem, with entry: MenuModel.Entry) {
        switch entry {
        case .separator, .action:
            break
        case .label(let text, let style):
            item.title = text
            item.attributedTitle = labelTitle(text, style)
        case .device(let device):
            update(item, with: device)
        case .submenu(let title, let devices):
            item.title = title
            item.submenu?.title = title
            if let submenu = item.submenu {
                for (deviceItem, device) in zip(submenu.items, devices) {
                    update(deviceItem, with: device)
                }
            }
        }
    }

    private func update(_ item: NSMenuItem, with device: MenuModel.DeviceEntry) {
        item.title = device.title
        item.attributedTitle = deviceTitle(device)
        guard let submenu = item.submenu else { return }
        submenu.title = device.title
        for (policyItem, policy) in zip(submenu.items, device.policies) {
            policyItem.title = policy.title
            policyItem.isEnabled = policy.isEnabled
            policyItem.state = policy.isCurrent ? .on : .off
        }
    }

    private func labelTitle(_ text: String, _ style: MenuModel.LabelStyle) -> NSAttributedString? {
        guard style == .errorDetail else { return nil }
        return NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 12),
            .foregroundColor: NSColor.secondaryLabelColor,
        ])
    }

    /// §15.2: one `attributedTitle`, two lines.
    private func deviceTitle(_ device: MenuModel.DeviceEntry) -> NSAttributedString {
        let title = NSMutableAttributedString(string: device.title, attributes: [
            .font: NSFont.menuFont(ofSize: 0),
            .foregroundColor: NSColor.labelColor,
        ])
        title.append(NSAttributedString(string: "\n" + device.subtitle, attributes: [
            .font: NSFont.systemFont(ofSize: 11),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]))
        title.addAttribute(
            .paragraphStyle,
            value: NSMutableParagraphStyle(),
            range: NSRange(location: 0, length: title.length)
        )
        return title
    }

    private func item(for entry: MenuModel.Entry) -> NSMenuItem {
        switch entry {
        case .separator:
            return .separator()
        case .label(let text, let style):
            let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.attributedTitle = labelTitle(text, style)
            return item
        case .action(let action):
            let item = NSMenuItem(
                title: action.title,
                action: #selector(performAction(_:)),
                keyEquivalent: action.keyEquivalent
            )
            item.target = self
            item.representedObject = ActionBox(action)
            return item
        case .device(let device):
            return deviceItem(device)
        case .submenu(let title, let devices):
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            submenu.autoenablesItems = false
            for device in devices { submenu.addItem(deviceItem(device)) }
            item.submenu = submenu
            return item
        }
    }

    private func deviceItem(_ device: MenuModel.DeviceEntry) -> NSMenuItem {
        let item = NSMenuItem(title: device.title, action: nil, keyEquivalent: "")
        item.attributedTitle = deviceTitle(device)

        let submenu = NSMenu(title: device.title)
        submenu.autoenablesItems = false
        for policy in device.policies {
            let policyItem = NSMenuItem(
                title: policy.title,
                action: #selector(selectPolicy(_:)),
                keyEquivalent: ""
            )
            policyItem.target = self
            policyItem.isEnabled = policy.isEnabled
            policyItem.state = policy.isCurrent ? .on : .off
            policyItem.representedObject = PolicyChoice(mac: device.mac, policyID: policy.id)
            submenu.addItem(policyItem)
        }
        item.submenu = submenu
        return item
    }

    @objc private func performAction(_ sender: NSMenuItem) {
        guard let box = sender.representedObject as? ActionBox else { return }
        onAction(box.action)
    }

    @objc private func selectPolicy(_ sender: NSMenuItem) {
        guard let choice = sender.representedObject as? PolicyChoice else { return }
        onSelectPolicy(choice.mac, choice.policyID)
    }
}

/// `representedObject` payloads. Immutable values, so Sendable is automatic.
private final class ActionBox: Sendable {
    let action: MenuModel.Action
    init(_ action: MenuModel.Action) { self.action = action }
}

private final class PolicyChoice: Sendable {
    let mac: String
    let policyID: String
    init(mac: String, policyID: String) {
        self.mac = mac
        self.policyID = policyID
    }
}
