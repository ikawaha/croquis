import CoreGraphics
import Testing

@testable import CroquisCore

private func w(_ name: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> ScreenWindow {
    ScreenWindow(name: name, bounds: CGRect(x: x, y: y, width: width, height: height))
}

@Test func aPartInOneWindowIsNamedByIt() {
    let windows = [w("kirei – main.scss", 0, 0, 800, 600), w("Finder", 100, 100, 800, 600)]
    #expect(CaptureTitle.make(windows: windows, in: CGRect(x: 10, y: 10, width: 300, height: 200)) == "kirei – main.scss")
}

@Test func twoWindowsSeenAreJoinedFrontFirst() {
    // The part taken spans the two, side by side.
    let windows = [w("Cursor", 0, 0, 500, 600), w("sudachi", 500, 0, 500, 600)]
    #expect(CaptureTitle.make(windows: windows, in: CGRect(x: 400, y: 100, width: 200, height: 100)) == "Cursor と sudachi")
}

@Test func aWindowHiddenBehindIsNotNamed() {
    let windows = [
        w("前", 0, 0, 500, 600), w("隠れている", 100, 100, 200, 200), w("右", 500, 0, 500, 600),
    ]
    #expect(CaptureTitle.make(windows: windows, in: CGRect(x: 50, y: 50, width: 600, height: 300)) == "前 と 右")
}

@Test func windowsWithoutTitlesHideButAreNotNamed() {
    // A window with no title in front hides the one behind.
    let windows = [w("", 0, 0, 1000, 1000), w("後ろ", 0, 0, 1000, 1000)]
    #expect(CaptureTitle.make(windows: windows, in: CGRect(x: 10, y: 10, width: 100, height: 100)) == nil)
}

@Test func aPointIsNamedByTheWindowUnderIt() {
    let windows = [w("小さい窓", 200, 200, 100, 100), w("大きい窓", 0, 0, 1000, 1000)]
    #expect(CaptureTitle.make(windows: windows, in: CGRect(x: 250, y: 250, width: 0, height: 0)) == "小さい窓")
}

@Test func titlesAreTidied() {
    #expect(CaptureTitle.tidy("  a\nb\t c  ") == "ab c")
    #expect(CaptureTitle.tidy(" \n ") == nil)
    #expect(CaptureTitle.tidy(String(repeating: "あ", count: 300))?.count == 255)
}

@Test func whatIsNotCoveredIsKept() {
    let parts = CaptureTitle.subtract(CGRect(x: 0, y: 0, width: 50, height: 100), from: CGRect(x: 0, y: 0, width: 100, height: 100))
    #expect(parts.reduce(0) { $0 + $1.width * $1.height } == 5000)
    #expect(CaptureTitle.subtract(CGRect(x: 200, y: 0, width: 50, height: 50), from: CGRect(x: 0, y: 0, width: 100, height: 100))
        == [CGRect(x: 0, y: 0, width: 100, height: 100)])
}

@Test func aWindowTakenWholeIsFoundByItsSize() {
    let windows = [w("", 0, 0, 1512, 948), w("Herdr", 0, 34, 1512, 948), w("Preview", 226, 111, 1060, 781)]
    // A picture of 3024×1896 pixels is Herdr at 2x, though a window with no
    // title of the same size is in front of it.
    #expect(CaptureTitle.window(sized: CGSize(width: 3024, height: 1896), scales: [2], at: CGPoint(x: 500, y: 500), windows: windows) == "Herdr")
    #expect(CaptureTitle.window(sized: CGSize(width: 2120, height: 1562), scales: [1, 2], at: nil, windows: windows) == "Preview")
    #expect(CaptureTitle.window(sized: CGSize(width: 100, height: 100), scales: [2], at: nil, windows: windows) == nil)
}
