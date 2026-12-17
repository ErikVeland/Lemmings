import NxlvKit

/// The preview belongs to one player, one saved layout and one controller.
public struct MobileControllerEditor: Sendable {
    public typealias Button = ControllerBindings.Button
    public struct Device: Equatable, Sendable {
        public let names: [Button: String]
        public let unavailable: Set<Button>
        public let hasTouchpad: Bool

        public init(names: [Button: String] = [:], unavailable: Set<Button> = [], hasTouchpad: Bool = false) {
            self.names = names
            self.unavailable = unavailable
            self.hasTouchpad = hasTouchpad
        }
    }

    public private(set) var device: Device
    public private(set) var physical: Button?
    public private(set) var role: Button?
    public private(set) var mapping: [String: String]
    public private(set) var previous: [String: String]?
    public private(set) var focus: String?
    private let player: String

    public init(mapping: [String: String] = [:], player: String = "", device: Device = .init()) {
        self.mapping = ControllerBindings.validatedMapping(mapping)
        self.player = player
        self.device = device
    }

    public mutating func refresh(mapping: [String: String], player: String, device: Device) {
        if self.player != player || self.mapping != mapping {
            self = Self(mapping: mapping, player: player, device: device)
        } else if self.device != device {
            self.device = device
            // A different pad may lack the button in the pending exchange.
            physical = nil
            role = nil
            focus = nil
        }
    }

    public var effective: [String: String] {
        ControllerBindings.effectiveMapping(mapping, unavailable: device.unavailable)
    }

    public func assigned(to physical: Button) -> Button {
        effective[physical.rawValue].flatMap(Button.init(rawValue:)) ?? physical
    }

    public var displaced: Button? {
        guard let role else { return nil }
        let current = effective
        return Button.allCases.first { (current[$0.rawValue] ?? $0.rawValue) == role.rawValue }
    }

    /// Only Apply, Reset and Restore can change the saved bindings.
    @discardableResult
    public mutating func handle(_ id: String) -> Bool {
        if id.hasPrefix("mapping."), physical == nil, let button = Button(rawValue: String(id.dropFirst(8))),
           !device.unavailable.contains(button) {
            physical = button
            focus = "role." + assigned(to: button).rawValue
        } else if id.hasPrefix("role."), let physical, role == nil,
                  let choice = Button(rawValue: String(id.dropFirst(5))), !device.unavailable.contains(choice) {
            if assigned(to: physical) == choice {
                self.physical = nil
                focus = "mapping." + physical.rawValue
            } else {
                role = choice
                focus = "navigation.back"
            }
        } else if id == "mappingCancel", let physical {
            if let role {
                self.role = nil
                focus = "role." + role.rawValue
            } else {
                self.physical = nil
                focus = "mapping." + physical.rawValue
            }
        } else if id == "mappingApply", let physical, let displaced {
            previous = mapping
            // Exchange the two physical inputs. Keep any absent buttons in the saved layout.
            let savedRole = mapping[displaced.rawValue].flatMap(Button.init(rawValue:)) ?? displaced
            mapping = ControllerBindings.swapping(mapping, physical: physical, role: savedRole)
            focus = "mapping." + physical.rawValue
            self.physical = nil
            role = nil
        } else if id == "mappingReset", physical == nil, !mapping.isEmpty {
            previous = mapping
            mapping = [:]
            focus = "mappingUndo"
        } else if id == "mappingUndo", physical == nil, let previous {
            mapping = previous
            self.previous = nil
            focus = "mapping.a"
        } else { return false }
        return true
    }
}
