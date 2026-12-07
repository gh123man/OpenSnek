import AppKit
import OpenSnekCore
import SwiftUI

/// Resolves a binding's physical source independently of the action assigned to it.
enum MouseBindingIcon {
    static func position(for slot: Int, profile: DeviceProfileID?) -> String? {
        if profile?.isBasiliskV4HyperspeedFamily == true {
            switch slot {
            case 4: return "side-trailing"
            case 5: return "side-middle"
            case 14: return "base-button"
            case 57: return "thumb-paddle"
            case 128: return "side-leading"
            default: break
            }
        }
        if ButtonBindingSupport.isBasiliskV3Family(profile) {
            switch slot {
            case 14: return "center-front"
            case 15: return "thumb-trigger"
            case 96: return "center-rear"
            case 106: return "base-button"
            default: break
            }
        }
        switch (profile, slot) {
        case (.basiliskMobile, 4): return "side-middle"
        case (.basiliskMobile, 5): return "side-leading"
        case (.basiliskMobile, 128): return "side-trailing"
        case (.basiliskV3XHyperspeed, 6), (.basiliskV3XHyperspeed, 57): return "thumb-trigger"
        case (.nagaPro, 11), (.nagaV2Pro, 96), (.nagaV3Pro, 128): return "center-rear"
        case (.nagaPro, 12), (.nagaV2Pro, 109), (.nagaV3Pro, 106): return "center-front"
        case (.nagaV2Hyperspeed, 11): return "center-front"
        case (.nagaV2Hyperspeed, 12): return "center-rear"
        case (.nagaV3Pro, 11): return "index-front"
        case (.nagaV3Pro, 12): return "index-rear"
        case (.nagaV3Pro, 57): return "pinky"
        default: break
        }
        if profile?.isNagaFamily == true {
            switch slot {
            case 14: return "base-button"
            case 64...75: return "plate-12-key-\(slot - 63)"
            case 80...85: return "plate-6-key-\(slot - 79)"
            default: break
            }
        }
        switch slot {
        case 1: return "left-button"
        case 2: return "right-button"
        case 3: return "wheel-press"
        case 4: return "thumb-rear"
        case 5: return "thumb-front"
        case 9: return "wheel-up"
        case 10: return "wheel-down"
        case 52: return "wheel-left"
        case 53: return "wheel-right"
        case 96: return "top-center"
        default: return nil
        }
    }

    static func action(for kind: ButtonBindingKind) -> String? {
        switch kind {
        case .leftClick: "left-button"
        case .rightClick: "right-button"
        case .middleClick: "wheel-press"
        case .mouseBack: "thumb-rear"
        case .mouseForward: "thumb-front"
        case .scrollUp: "wheel-up"
        case .scrollDown: "wheel-down"
        case .scrollLeft: "wheel-left"
        case .scrollRight: "wheel-right"
        case .dpiCycle: "top-center"
        case .dpiClutch: "thumb-trigger"
        case .default, .keyboardSimple, .clearLayer: nil
        }
    }

    @MainActor private static var images: [String: NSImage] = [:]

    @MainActor static func image(named name: String?) -> NSImage? {
        guard let name else { return nil }
        if let image = images[name] { return image }
        guard let url = resourceDirectory?.appendingPathComponent(name + ".svg"), let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        images[name] = image
        return image
    }

    // Xcode and the staged SwiftPM app carry this directory in their main bundle.
    private static let resourceDirectory: URL? = {
        if let directory = Bundle.main.url(forResource: "MouseBindings", withExtension: nil) { return directory }
        #if SWIFT_PACKAGE
            return Bundle.module.url(forResource: "MouseBindings", withExtension: nil)
        #else
            return nil
        #endif
    }()
}

/// Keeps the binding text accessible in both SwiftUI rows and native picker menus.
struct MouseBindingLabel: View {
    let text: String
    let icon: String?
    var size: CGFloat? = 24

    var body: some View {
        if let image = MouseBindingIcon.image(named: icon) {
            Label {
                Text(text)
            } icon: {
                if let size {
                    Image(nsImage: image).renderingMode(.template).resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
                } else {
                    // Native menus use the template image’s intrinsic size.
                    Image(nsImage: image)
                }
            }.labelStyle(.titleAndIcon)
        } else {
            Text(text)
        }
    }
}
