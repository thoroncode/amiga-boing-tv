import UIKit

/// Draws a classic SMPTE broadcast color-bar test pattern (75% bars, reverse
/// castellation strip, -I/white/+Q/PLUGE bottom section) as a 1920x1080 image.
enum TestPattern {
    static func smpteColorBars(size: CGSize = CGSize(width: 1920, height: 1080)) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            let c = ctx.cgContext
            let w = size.width
            let h = size.height

            func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
                UIColor(red: r / 255, green: g / 255, blue: b / 255, alpha: 1).cgColor
            }

            let gray75 = rgb(191, 191, 191)
            let yellow = rgb(191, 191, 0)
            let cyan = rgb(0, 191, 191)
            let green = rgb(0, 191, 0)
            let magenta = rgb(191, 0, 191)
            let red = rgb(191, 0, 0)
            let blue = rgb(0, 0, 191)
            let black = rgb(16, 16, 16)
            let white100 = rgb(255, 255, 255)
            let minusI = rgb(0, 33, 76)
            let plusQ = rgb(50, 0, 106)
            let superBlack = rgb(6, 6, 6)
            let lightBlack = rgb(26, 26, 26)

            let barW = w / 7
            let topH = (h * 0.67).rounded()

            // Main 75% bars.
            for (i, color) in [gray75, yellow, cyan, green, magenta, red, blue].enumerated() {
                c.setFillColor(color)
                c.fill(CGRect(x: CGFloat(i) * barW, y: 0, width: barW + 1, height: topH))
            }

            // Castellation strip: reverse bars.
            let midH = (h * 0.08).rounded()
            for (i, color) in [blue, black, magenta, black, cyan, black, gray75].enumerated() {
                c.setFillColor(color)
                c.fill(CGRect(x: CGFloat(i) * barW, y: topH, width: barW + 1, height: midH))
            }

            // Bottom section: -I, 100% white, +Q, black, PLUGE, black.
            let botY = topH + midH
            let botH = h - botY
            let squareW = barW * 5 / 4
            var x: CGFloat = 0
            for color in [minusI, white100, plusQ, black] {
                c.setFillColor(color)
                c.fill(CGRect(x: x, y: botY, width: squareW + 1, height: botH))
                x += squareW
            }
            let plugeW = barW / 3
            for color in [superBlack, black, lightBlack] {
                c.setFillColor(color)
                c.fill(CGRect(x: x, y: botY, width: plugeW + 1, height: botH))
                x += plugeW
            }
            c.setFillColor(black)
            c.fill(CGRect(x: x, y: botY, width: w - x, height: botH))
        }
    }
}
