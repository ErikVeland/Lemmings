import CoreGraphics
import CoreImage
import Foundation
import NxlvKit

/// Support actions and links for platforms that can open them.
public enum GameSupport {
    public static let coffeeURL = URL(string: "https://coff.ee/generik")!
    public static var menuAction: GameFrontEnd.Action { .init("donate", L10n.text("Donate")) }
    public static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    public static let privacyURL = URL(string: "https://lemmings.glasscode.academy/privacy")!

    public static func purchaseAction(earned: Bool, subscriber: Bool) -> GameFrontEnd.Action {
        if subscriber {
            return .init("support.open", L10n.text("Monthly postcard"), icon: .postcard)
        }
        return .init("support.open", earned ? L10n.text("Supporter mug") : L10n.text("Support"),
                     icon: .coffee(earned: earned))
    }

    public static func televisionRewardsAction(earned: Bool, subscriber: Bool) -> GameFrontEnd.Action {
        if earned || subscriber { return purchaseAction(earned: earned, subscriber: subscriber) }
        return .init("support.restoreFromAbout", L10n.text("Restore purchases"))
    }

    public static var page: GameFrontEnd.Page {
        var page = GameFrontEnd.Page(title: L10n.text("Buy me a coffee"), details: ["coff.ee/generik"],
              footer: [.init("settings", L10n.text("Back"))], preview: true)
        page.previewFitsImage = true
        return page
    }

    /// Keep the code and Back visible together on short screens.
    public static func fittedScale(_ preferred: CGFloat, page: GameFrontEnd.Page, width: CGFloat, height: CGFloat) -> CGFloat {
        for value in stride(from: max(1, Int(preferred)), through: 1, by: -1) {
            let scale = CGFloat(value)
            let layout = GameFrontEnd.layout(page, width: width / scale, minimumHeight: height / scale)
            if layout.size.height <= height / scale { return scale }
        }
        return 1
    }

    public static let qrCode: CGImage? = qrCode(for: coffeeURL)

    public static func qrCode(for url: URL) -> CGImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator", parameters: [
            "inputMessage": Data(url.absoluteString.utf8), "inputCorrectionLevel": "M"]),
              let output = filter.outputImage,
              let image = output.cgImage ?? CIContext(options: [.useSoftwareRenderer: true]).createCGImage(output, from: output.extent),
              let context = CGContext(data: nil, width: image.width + 8, height: image.height + 8,
                bitsPerComponent: 8, bytesPerRow: (image.width + 8) * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 4, y: 4, width: image.width, height: image.height))
        return context.makeImage()
    }
}
