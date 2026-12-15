import UIKit

// The brim follows the arc of the avatar. Render once at screen scale for the entire list.
let avatarHolidayHat: UIImage = {
    let size = CGSize(width: 38, height: 24)
    return UIGraphicsImageRenderer(size: size).image { renderer in
        let context = renderer.cgContext
        context.setShadow(offset: CGSize(width: 0, height: 0.6), blur: 1.4, color: UIColor.black.withAlphaComponent(0.35).cgColor)
        let crown = UIBezierPath()
        crown.move(to: CGPoint(x: 4, y: 17))
        crown.addCurve(to: CGPoint(x: 21, y: 2), controlPoint1: CGPoint(x: 9, y: 9), controlPoint2: CGPoint(x: 13, y: 1))
        crown.addQuadCurve(to: CGPoint(x: 33, y: 13), controlPoint: CGPoint(x: 31, y: 3))
        crown.addQuadCurve(to: CGPoint(x: 24, y: 9), controlPoint: CGPoint(x: 29, y: 10))
        crown.addLine(to: CGPoint(x: 24, y: 16))
        crown.close()
        UIColor(red: 0.92, green: 0.12, blue: 0.18, alpha: 1).setFill()
        crown.fill()

        let fold = UIBezierPath()
        fold.move(to: CGPoint(x: 24, y: 9))
        fold.addQuadCurve(to: CGPoint(x: 18, y: 14), controlPoint: CGPoint(x: 20, y: 9))
        fold.addLine(to: CGPoint(x: 24, y: 14))
        UIColor(red: 0.7, green: 0.03, blue: 0.12, alpha: 1).setFill()
        fold.fill()

        let brim = UIBezierPath()
        brim.move(to: CGPoint(x: 5, y: 19))
        brim.addQuadCurve(to: CGPoint(x: 25, y: 14), controlPoint: CGPoint(x: 14, y: 13))
        brim.lineWidth = 5
        brim.lineCapStyle = .round
        UIColor.white.setStroke()
        brim.stroke()
        UIColor.white.setFill()
        context.fillEllipse(in: CGRect(x: 29, y: 10, width: 7, height: 7))
    }
}()
