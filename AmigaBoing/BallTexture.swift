import UIKit

/// Programmatic textures for the boing ball and its soft drop shadow.
enum BallTexture {
    /// Red/white checkerboard, mapped equirectangularly onto the sphere:
    /// 16 longitude segments x 8 latitude bands, just like the 1984 demo.
    static func checker(columns: Int = 16, rows: Int = 8, cellSize: CGFloat = 64) -> UIImage {
        let size = CGSize(width: CGFloat(columns) * cellSize, height: CGFloat(rows) * cellSize)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            let c = ctx.cgContext
            let red = UIColor(red: 0.93, green: 0.07, blue: 0.07, alpha: 1).cgColor
            let white = UIColor.white.cgColor
            for row in 0..<rows {
                for col in 0..<columns {
                    c.setFillColor((row + col) % 2 == 0 ? red : white)
                    c.fill(CGRect(x: CGFloat(col) * cellSize,
                                  y: CGFloat(row) * cellSize,
                                  width: cellSize,
                                  height: cellSize))
                }
            }
        }
    }

    /// Soft radial shadow blob, dark center fading to clear.
    static func shadow(diameter: CGFloat = 256) -> UIImage {
        let size = CGSize(width: diameter, height: diameter)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { ctx in
            let c = ctx.cgContext
            let colors = [UIColor.black.withAlphaComponent(0.5).cgColor,
                          UIColor.black.withAlphaComponent(0.0).cgColor] as CFArray
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors,
                                      locations: [0.0, 1.0])!
            let center = CGPoint(x: diameter / 2, y: diameter / 2)
            c.drawRadialGradient(gradient,
                                 startCenter: center, startRadius: 0,
                                 endCenter: center, endRadius: diameter / 2,
                                 options: [])
        }
    }
}
