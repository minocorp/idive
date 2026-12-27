import CoreGraphics
import Testing
@testable import iDive

struct ScreenTests {
    @Test func `a screen is shrunk without losing its shape`() throws {
        let screen = try #require(Screen(Picture.png(width: 1206, height: 2622)))
        #expect(screen.size.height == 1280)
        #expect(abs(screen.size.width / screen.size.height - 1206 / 2622) < 0.002)
    }

    @Test func `the Dynamic Island isn't a new screen`() throws {
        let small = try #require(Screen(Picture.png(drawing: CGRect(x: 366, y: 2466, width: 474, height: 114))))
        let wide = try #require(Screen(Picture.png(drawing: CGRect(x: 160, y: 2466, width: 886, height: 114))))
        #expect(wide.looksLike(small))
    }

    @Test func `a blinking cursor isn't a new screen, a sheet is`() throws {
        let empty = try #require(Screen(Picture.png()))
        let cursor = try #require(Screen(Picture.png(drawing: CGRect(x: 300, y: 1200, width: 6, height: 60))))
        let sheet = try #require(Screen(Picture.png(drawing: CGRect(x: 0, y: 0, width: 1206, height: 1300))))
        #expect(cursor.looksLike(empty))
        #expect(!sheet.looksLike(empty))
    }
}
