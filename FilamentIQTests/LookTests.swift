import Foundation
import Testing
import UIKit
@testable import FilamentIQ

@MainActor
@Suite struct LookTests {
    @Test func everySpoolPictureIsInTheApp() {
        for technology in [PrintTechnology.fdm, .resin] {
            for step in 0...10 {
                for part in ["base", "light"] {
                    for isLarge in [true, false] {
                        let name = SpoolPicture.fileName(technology, level: Double(step) / 10, part: part, isLarge: isLarge)
                        #expect(UIImage(named: name) != nil, "\(name)")
                    }
                }
            }
        }
    }

    @Test func namesGiveAColorWhenNoneWasPicked() {
        #expect(ColorWords.hex(in: "Matte Black") == 0x141416)
        #expect(ColorWords.hex(in: "orange red") == 0xC8202B)
        #expect(ColorWords.hex(in: "Galaxy") == nil)
        #expect(ColorWords.hex(in: "Predator") == nil, "Only whole words count")
    }

    @Test func aNearlyEmptySpoolIsNotShownEmpty() {
        func step(_ level: Double) -> String { SpoolPicture.fileName(.fdm, level: level, part: "base", isLarge: true) }
        #expect(step(0) == "spool-base-0.jpg")
        #expect(step(0.01) == "spool-base-1.jpg")
        #expect(step(0.86) == "spool-base-9.jpg")
        #expect(step(3) == "spool-base-10.jpg")
        #expect(SpoolPicture.fileName(.resin, level: 0.5, part: "light", isLarge: false) == "bottle-light-5-small.jpg")
    }
}
