import UIKit

enum PhotoFrameRenderer {
    static func render(
        image: UIImage,
        style: PhotoFrameStyle,
        enabled: Bool,
        signature: String,
        zoom: Double,
        planTitle: String?,
        photographerName: String?
    ) -> UIImage {
        guard enabled, style != .none else { return image }

        let w = image.size.width
        let h = image.size.height
        let brand = signature.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Lumina" : signature
        let focalEq = Int(round(24.0 * zoom))

        switch style {
        case .darkGallery:
            let padSide = round(w * 0.025)
            let padTop = round(w * 0.025)
            let padBottom = round(w * 0.095)
            let totalSize = CGSize(width: w + padSide * 2, height: h + padTop + padBottom)

            let renderer = UIGraphicsImageRenderer(size: totalSize)
            return renderer.image { ctx in
                UIColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: totalSize))

                let photoRect = CGRect(x: padSide, y: padTop, width: w, height: h)
                image.draw(in: photoRect)

                UIColor.white.withAlphaComponent(0.08).setStroke()
                let borderPath = UIBezierPath(rect: photoRect)
                borderPath.lineWidth = max(1, w * 0.0015)
                borderPath.stroke()

                let centerY = padTop + h + padBottom * 0.52
                let smallFont = UIFont.systemFont(ofSize: max(14, w * 0.021), weight: .medium)
                let brandFont = UIFont(name: "Georgia-BoldItalic", size: max(20, w * 0.034))
                    ?? UIFont.italicSystemFont(ofSize: max(20, w * 0.034))

                let attr = NSMutableAttributedString(
                    string: "SHOT ON  ",
                    attributes: [
                        .font: smallFont,
                        .foregroundColor: UIColor.white.withAlphaComponent(0.62),
                    ]
                )
                attr.append(
                    NSAttributedString(
                        string: brand,
                        attributes: [
                            .font: brandFont,
                            .foregroundColor: UIColor.white.withAlphaComponent(0.95),
                        ]
                    )
                )
                let textSize = attr.size()
                attr.draw(at: CGPoint(x: (totalSize.width - textSize.width) / 2, y: centerY - textSize.height / 2))

                let metaFont = UIFont.monospacedSystemFont(ofSize: max(12, w * 0.017), weight: .regular)
                let metaStr = NSAttributedString(
                    string: "\(focalEq)mm · \(String(format: "%.1fx", zoom))",
                    attributes: [
                        .font: metaFont,
                        .foregroundColor: UIColor.white.withAlphaComponent(0.36),
                    ]
                )
                let metaSize = metaStr.size()
                metaStr.draw(at: CGPoint(x: totalSize.width - padSide - metaSize.width - 4, y: centerY - metaSize.height / 2))
            }

        case .classicPolaroid:
            let padSide = round(w * 0.055)
            let padTop = round(w * 0.055)
            let padBottom = round(w * 0.16)
            let totalSize = CGSize(width: w + padSide * 2, height: h + padTop + padBottom)

            let renderer = UIGraphicsImageRenderer(size: totalSize)
            return renderer.image { ctx in
                UIColor(red: 0.968, green: 0.96, blue: 0.941, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: totalSize))

                image.draw(in: CGRect(x: padSide, y: padTop, width: w, height: h))

                let brandFont = UIFont(name: "Georgia-BoldItalic", size: max(22, w * 0.036))
                    ?? UIFont.italicSystemFont(ofSize: max(22, w * 0.036))
                let subFont = UIFont.systemFont(ofSize: max(13, w * 0.019), weight: .regular)

                let titleStr = NSAttributedString(
                    string: "SHOT ON \(brand)",
                    attributes: [.font: brandFont, .foregroundColor: UIColor(white: 0.1, alpha: 1)]
                )
                let lineY = padTop + h + padBottom * 0.28
                titleStr.draw(at: CGPoint(x: padSide, y: lineY))

                let parts = [planTitle, "\(focalEq)mm", photographerName.map { "AI · \($0)" }]
                    .compactMap { $0 }
                    .joined(separator: "  ·  ")
                let subStr = NSAttributedString(
                    string: parts,
                    attributes: [.font: subFont, .foregroundColor: UIColor(white: 0.45, alpha: 1)]
                )
                subStr.draw(at: CGPoint(x: padSide, y: lineY + titleStr.size().height + 6))
            }

        case .none:
            return image
        }
    }
}
