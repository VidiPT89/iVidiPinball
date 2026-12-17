import CoreGraphics
@testable import iVidiPinball

extension TableLayout {

    static func contains(_ point: CGPoint) -> Bool {
        point.x >= 0 && point.x <= width && point.y >= -0.05 && point.y <= height
    }

    /// Every interactive element centre, used by the layout tests to prove that
    /// nothing was placed off the table or on top of something else.
    static var allElementCentres: [(name: String, point: CGPoint, radius: CGFloat)] {
        var result: [(String, CGPoint, CGFloat)] = []
        bumpers.forEach { result.append(("bumper\($0.index)", $0.center, $0.radius)) }
        dropTargets.forEach { result.append(("drop\($0.index)", $0.center, $0.size.width / 2)) }
        standupTargets.forEach { result.append(("standup\($0.index)", $0.center, $0.size.width / 2)) }
        rollovers.forEach { result.append(("rollover\($0.index)", $0.center, $0.radius)) }
        saucers.forEach { result.append(("saucer-\($0.side.rawValue)", $0.center, $0.radius)) }
        return result
    }
}
