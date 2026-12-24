import AppKit
import SwiftUI

/// croquis's pictures, the Icons of the design system "croquis": Phosphor Icons,
/// weight bold (MIT, @phosphor-icons/core 2.1.1, see LICENSE-phosphor.txt),
/// and five drawn for croquis in the same weight (rounded rectangle, ellipse,
/// mosaic, drag and drop, the menu bar). Drawn on a grid of 256 with lines of 24: at 24pt the line is
/// `Theme.Stroke.icon`. They are templates: the colour comes from where they
/// are used (`Theme.inkIcon`, or `Theme.accent` when chosen).
enum Icon: String, CaseIterable {
    case toolSelect = "tool-select"
    case toolArrow = "tool-arrow"
    case toolText = "tool-text"
    case toolRectangle = "tool-rectangle"
    case toolRoundedRectangle = "tool-rounded-rectangle"
    case toolEllipse = "tool-ellipse"
    case toolLine = "tool-line"
    case toolPen = "tool-pen"
    case toolHighlighter = "tool-highlighter"
    case toolStamp = "tool-stamp"
    case toolMosaic = "tool-mosaic"
    case toolCrop = "tool-crop"
    case toolResize = "tool-resize"
    case pin
    case pinFill = "pin-fill"
    case captureArea = "capture-area"
    case captureWindow = "capture-window"
    case captureFullScreen = "capture-full-screen"
    case captureTimer = "capture-timer"
    case captureClipboard = "capture-clipboard"
    case captureOpen = "capture-open"
    case actionUndo = "action-undo"
    case actionCopy = "action-copy"
    case actionSave = "action-save"
    case actionShare = "action-share"
    case actionTrash = "action-trash"
    case actionApply = "action-apply"
    case actionCancel = "action-cancel"
    case actionMinus = "action-minus"
    case actionPlus = "action-plus"
    case chevronDown = "chevron-down"
    case dragHandle = "drag-handle"
    /// Drawn for croquis: a dashed square with the pointer on its corner.
    case dragDrop = "drag-drop"
    /// Drawn for croquis: the corners of a frame with a pencil in it, to take
    /// a picture and draw on it. croquis's icon in the menu bar.
    case menuBar = "menu-bar"

    /// The picture as a template image of `size` points.
    @MainActor
    func image(size: CGFloat = 24) -> NSImage {
        let key = "\(rawValue)@\(size)"
        if let cached = Self.cache[key] { return cached }
        let image = NSImage(data: Data(svg.utf8)) ?? NSImage()
        image.size = NSSize(width: size, height: size)
        image.isTemplate = true
        Self.cache[key] = image
        return image
    }

    @MainActor private static var cache: [String: NSImage] = [:]

    private var svg: String {
        let open = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" fill="black">"#
        let stroked =
            #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" fill="none" stroke="black" stroke-width="24" stroke-linecap="round" stroke-linejoin="round">"#
        switch self {
        case .toolRoundedRectangle:
            return stroked + #"<rect x="32" y="56" width="192" height="144" rx="48"/></svg>"#
        case .toolEllipse:
            return stroked + #"<ellipse cx="128" cy="128" rx="96" ry="72"/></svg>"#
        case .dragDrop:
            // The corners of the square in dashes, open where the pointer
            // (Phosphor's cursor, smaller) lies on it.
            return #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256">"#
                + #"<path d="M104 28H44a16 16 0 0 0-16 16v60M28 136v20M28 156v12a16 16 0 0 0 16 16h28M136 28h20M168 28h12a16 16 0 0 1 16 16v28" fill="none" stroke="black" stroke-width="24" stroke-linecap="round" stroke-linejoin="round"/>"#
                + #"<path transform="translate(104 104) scale(0.6)" d=""# + Icon.toolSelect.path + #""/></svg>"#
        case .menuBar:
            return stroked
                + #"<path d="M28 92V60a8 8 0 0 1 8-8h32M188 52h32a8 8 0 0 1 8 8v32M228 164v32a8 8 0 0 1-8 8h-32M68 204H36a8 8 0 0 1-8-8v-32"/>"#
                + #"<path d="M92 172l12-36 64-64 24 24-64 64z"/></svg>"#
        case .toolMosaic:
            // Light and dark squares in a frame: hidden, but not black.
            let shades: [Double] = [
                0.55, 0.12, 0.35, 0.20, 0.20, 0.45, 0.08, 0.50,
                0.40, 0.10, 0.55, 0.25, 0.12, 0.50, 0.22, 0.42,
            ]
            var s = #"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256">"#
            for (i, a) in shades.enumerated() {
                let x = 52 + 38 * (i % 4), y = 52 + 38 * (i / 4)
                s += #"<rect x="\#(x)" y="\#(y)" width="38" height="38" fill="black" fill-opacity="\#(a)"/>"#
            }
            return s
                + #"<rect x="40" y="40" width="176" height="176" rx="8" fill="none" stroke="black" stroke-width="24"/></svg>"#
        default:
            return open + #"<path d=""# + path + #""/></svg>"#
        }
    }

    /// Phosphor's path of the picture (weight bold).
    private var path: String {
        switch self {
        case .toolSelect:  // cursor
            "M224.15,179.17l-46.83-46.82,37.930-13.51.76-.3a20,20,0,0,0-1.76-37.27L54.16,29A20,20,0,0,0,29,54.16L81.27,214.24A20,20,0,0,0,118.54,216c.11-.25.21-.5.3-.76l13.51-37.92,46.83,46.82a20,20,0,0,0,28.28,0l16.69-16.68A20,20,0,0,0,224.150,179.17Zm-30.83,25.17-48.48-48.48A20,20,0,0,0,130.7,150a20.66,20.66,0,0,0-3.74.35A20,20,0,0,0,112.35,162c-.11.25-.21.5-.3.76L100.4,195.5,54.29,54.29l141.21,46.1-32.71,11.66c-.26.09-.51.19-.76.3a20,20,0,0,0-6.17,32.48h0l48.490,48.48Z"
        case .toolArrow:  // arrow-up-right
            "M204,64V168a12,12,0,0,1-24,0V93L72.49,200.49a12,12,0,0,1-17-17L163,76H88a12,12,0,0,1,0-24H192A12,12,0,0,1,204,64Z"
        case .toolText:  // text-t
            "M212,56V88a12,12,0,0,1-24,0V68H140V188h20a12,12,0,0,1,0,24H96a12,12,0,0,1,0-24h20V68H68V88a12,12,0,0,1-24,0V56A12,12,0,0,1,56,44H200A12,12,0,0,1,212,56Z"
        case .toolRectangle:  // rectangle
            "M216,36H40A20,20,0,0,0,20,56V200a20,20,0,0,0,20,20H216a20,20,0,0,0,20-20V56A20,20,0,0,0,216,36Zm-4,160H44V60H212Z"
        case .toolLine:  // line-segment
            "M217.47,38.530a36,36,0,0,0-57.95,41l-80,80a36.07,36.07,0,0,0-41,7h0a36,36,0,1,0,58,9.95l80-80a36,36,0,0,0,41-57.95Zm-145,162a12,12,0,1,1,0-17A12,12,0,0,1,72.48,200.5Zm128-128a12,12,0,0,1-17,0h0a12,12,0,1,1,17,0Z"
        case .toolPen:  // pencil-simple
            "M230.14,70.54,185.46,25.85a20,20,0,0,0-28.29,0L33.86,149.17A19.85,19.85,0,0,0,28,163.31V208a20,20,0,0,0,20,20H92.69a19.86,19.86,0,0,0,14.140-5.86L230.14,98.82a20,20,0,0,0,0-28.28ZM91,204H52V165l84-84,39,39ZM192,103,153,64l18.34-18.34,39,39Z"
        case .toolHighlighter:  // highlighter
            "M252.49,107.51a12,12,0,0,0-17,0L192,151,113,72l43.52-43.51a12,12,0,0,0-17-17L93.17,57.86a20,20,0,0,0-4.72,20.72L69.17,97.86a20,20,0,0,0,0,28.28L71,128,15.51,183.51a12,12,0,0,0,4.7,19.87l72,24A11.8,11.8,0,0,0,96,228a12,12,0,0,0,8.490-3.52L136,193l1.86,1.86a20,20,0,0,0,28.28,0l19.27-19.27a20.27,20.27,0,0,0,6.59,1.13,19.86,19.86,0,0,0,14.14-5.86l46.35-46.34A12,12,0,0,0,252.49,107.51ZM92.76,202.27,46.21,186.76,88,145l31,31ZM152,175,96.49,119.52h0L89,112l15-15,63,63Z"
        case .toolStamp:  // check-circle
            "M176.49,95.51a12,12,0,0,1,0,17l-56,56a12,12,0,0,1-17,0l-24-24a12,12,0,1,1,17-17L112,143l47.51-47.52A12,12,0,0,1,176.49,95.51ZM236,128A108,108,0,1,1,128,20,108.12,108.12,0,0,1,236,128Zm-24,0a84,84,0,1,0-84,84A84.09,84.09,0,0,0,212,128Z"
        case .toolCrop:  // crop
            "M244,192a12,12,0,0,1-12,12H204v28a12,12,0,0,1-24,0V204H64a12,12,0,0,1-12-12V76H24a12,12,0,0,1,0-24H52V24a12,12,0,0,1,24,0V180H232A12,12,0,0,1,244,192ZM104,76h76v76a12,12,0,0,0,24,0V64a12,12,0,0,0-12-12H104a12,12,0,0,0,0,24Z"
        case .toolResize:  // arrows-out-simple
            "M220,48V96a12,12,0,0,1-24,0V77l-39.51,39.52a12,12,0,0,1-17-17L179,60H160a12,12,0,0,1,0-24h48A12,12,0,0,1,220,48ZM99.51,139.51,60,179V160a12,12,0,0,0-24,0v48a12,12,0,0,0,12,12H96a12,12,0,0,0,0-24H77l39.52-39.51a12,12,0,0,0-17-17Z"
        case .pin:  // push-pin
            "M238.15,78.54,177.46,17.86a20,20,0,0,0-28.3,0L97.2,70c-12.43-3.33-36.68-5.72-61.74,14.5a20,20,0,0,0-1.6,29.73l45.46,45.47-39.8,39.8a12,12,0,0,0,17,17l39.8-39.81,45.47,45.46A20,20,0,0,0,155.91,228c.46,0,.93,0,1.4-.05A20,20,0,0,0,171.87,220c4.69-6.23,11-16.13,14.44-28s3.45-22.88.16-33.4l51.7-51.87A20,20,0,0,0,238.15,78.54Zm-74.26,68.79a12,12,0,0,0-2.23,13.84c3.43,6.86,6.9,21-6.28,40.65L54.08,100.53c21.090-14.59,39.53-6.64,41-6a11.67,11.67,0,0,0,13.81-2.29l54.43-54.61,55,55Z"
        case .pinFill:  // push-pin, fill
            "M235.33,104l-53.47,53.65c4.56,12.67,6.45,33.89-13.19,60A15.93,15.93,0,0,1,157,224c-.38,0-.75,0-1.13,0a16,16,0,0,1-11.32-4.69L96.29,171,53.66,213.66a8,8,0,0,1-11.32-11.32L85,159.71l-48.3-48.3A16,16,0,0,1,38,87.63c25.42-20.51,49.75-16.48,60.4-13.14L152,20.7a16,16,0,0,1,22.63,0l60.69,60.68A16,16,0,0,1,235.33,104Z"
        case .captureArea:  // frame-corners
            "M140,88a12,12,0,0,1,12-12h32a12,12,0,0,1,12,12v32a12,12,0,0,1-24,0V100H152A12,12,0,0,1,140,88ZM72,180h32a12,12,0,0,0,0-24H84V136a12,12,0,0,0-24,0v32A12,12,0,0,0,72,180ZM236,56V200a20,20,0,0,1-20,20H40a20,20,0,0,1-20-20V56A20,20,0,0,1,40,36H216A20,20,0,0,1,236,56Zm-24,4H44V196H212Z"
        case .captureWindow:  // app-window
            "M216,36H40A20,20,0,0,0,20,56V200a20,20,0,0,0,20,20H216a20,20,0,0,0,20-20V56A20,20,0,0,0,216,36Zm-4,160H44V60H212ZM60,92a16,16,0,1,1,16,16A16,16,0,0,1,60,92Zm48,0a16,16,0,1,1,16,16A16,16,0,0,1,108,92Z"
        case .captureFullScreen:  // monitor
            "M208,36H48A28,28,0,0,0,20,64V176a28,28,0,0,0,28,28H208a28,28,0,0,0,28-28V64A28,28,0,0,0,208,36Zm4,140a4,4,0,0,1-4,4H48a4,4,0,0,1-4-4V64a4,4,0,0,1,4-4H208a4,4,0,0,1,4,4Zm-40,52a12,12,0,0,1-12,12H96a12,12,0,0,1,0-24h64A12,12,0,0,1,172,228Z"
        case .captureTimer:  // timer
            "M128,44a96,96,0,1,0,96,96A96.11,96.11,0,0,0,128,44Zm0,168a72,72,0,1,1,72-72A72.08,72.08,0,0,1,128,212ZM164.49,99.51a12,12,0,0,1,0,17l-28,28a12,12,0,0,1-17-17l28-28A12,12,0,0,1,164.49,99.51ZM92,16A12,12,0,0,1,104,4h48a12,12,0,0,1,0,24H104A12,12,0,0,1,92,16Z"
        case .captureClipboard:  // clipboard
            "M200,28H165.47a51.88,51.88,0,0,0-74.94,0H56A20,20,0,0,0,36,48V216a20,20,0,0,0,20,20H200a20,20,0,0,0,20-20V48A20,20,0,0,0,200,28ZM155.71,60H100.29a28,28,0,0,1,55.42,0ZM196,212H60V52H77.41A52.13,52.13,0,0,0,76,64v8A12,12,0,0,0,88,84h80a12,12,0,0,0,12-12V64a52.13,52.13,0,0,0-1.41-12H196Z"
        case .captureOpen:  // folder-open
            "M248.23,112.31A20,20,0,0,0,232,104H220V88a20,20,0,0,0-20-20H132L105.34,48a20.12,20.12,0,0,0-12-4H40A20,20,0,0,0,20,64V208a12,12,0,0,0,12,12H211.1a12,12,0,0,0,11.33-8l28.49-81.47.06-.17A20,20,0,0,0,248.23,112.31ZM92,68l28.8,21.6A12,12,0,0,0,128,92h68v12H69.77a20,20,0,0,0-18.94,13.58L44,137.15V68ZM202.59,196H48.89l23.72-68H226.37Z"
        case .actionUndo:  // arrow-u-up-left
            "M236,144a68.07,68.07,0,0,1-68,68H80a12,12,0,0,1,0-24h88a44,44,0,0,0,0-88H61l27.52,27.51a12,12,0,0,1-17,17l-48-48a12,12,0,0,1,0-17l48-48a12,12,0,1,1,17,17L61,76H168A68.08,68.08,0,0,1,236,144Z"
        case .actionCopy:  // copy
            "M216,28H88A12,12,0,0,0,76,40V76H40A12,12,0,0,0,28,88V216a12,12,0,0,0,12,12H168a12,12,0,0,0,12-12V180h36a12,12,0,0,0,12-12V40A12,12,0,0,0,216,28ZM156,204H52V100H156Zm48-48H180V88a12,12,0,0,0-12-12H100V52H204Z"
        case .actionSave:  // download-simple
            "M228,144v64a12,12,0,0,1-12,12H40a12,12,0,0,1-12-12V144a12,12,0,0,1,24,0v52H204V144a12,12,0,0,1,24,0Zm-108.49,8.49a12,12,0,0,0,17,0l40-40a12,12,0,0,0-17-17L140,115V32a12,12,0,0,0-24,0v83L96.49,95.51a12,12,0,0,0-17,17Z"
        case .actionShare:  // export
            "M220,112v96a20,20,0,0,1-20,20H56a20,20,0,0,1-20-20V112A20,20,0,0,1,56,92H76a12,12,0,0,1,0,24H60v88H196V116H180a12,12,0,0,1,0-24h20A20,20,0,0,1,220,112ZM96.49,72.49,116,53v83a12,12,0,0,0,24,0V53l19.51,19.52a12,12,0,1,0,17-17l-40-40a12,12,0,0,0-17,0l-40,40a12,12,0,1,0,17,17Z"
        case .actionTrash:  // trash
            "M216,48H180V36A28,28,0,0,0,152,8H104A28,28,0,0,0,76,36V48H40a12,12,0,0,0,0,24h4V208a20,20,0,0,0,20,20H192a20,20,0,0,0,20-20V72h4a12,12,0,0,0,0-24ZM100,36a4,4,0,0,1,4-4h48a4,4,0,0,1,4,4V48H100Zm88,168H68V72H188ZM116,104v64a12,12,0,0,1-24,0V104a12,12,0,0,1,24,0Zm48,0v64a12,12,0,0,1-24,0V104a12,12,0,0,1,24,0Z"
        case .actionApply:  // check
            "M232.49,80.49l-128,128a12,12,0,0,1-17,0l-56-56a12,12,0,1,1,17-17L96,183,215.51,63.51a12,12,0,0,1,17,17Z"
        case .actionCancel:  // x
            "M208.49,191.51a12,12,0,0,1-17,17L128,145,64.49,208.49a12,12,0,0,1-17-17L111,128,47.51,64.49a12,12,0,0,1,17-17L128,111l63.51-63.52a12,12,0,0,1,17,17L145,128Z"
        case .actionMinus:  // minus
            "M228,128a12,12,0,0,1-12,12H40a12,12,0,0,1,0-24H216A12,12,0,0,1,228,128Z"
        case .actionPlus:  // plus
            "M228,128a12,12,0,0,1-12,12H140v76a12,12,0,0,1-24,0V140H40a12,12,0,0,1,0-24h76V40a12,12,0,0,1,24,0v76h76A12,12,0,0,1,228,128Z"
        case .chevronDown:  // caret-down
            "M216.49,104.49l-80,80a12,12,0,0,1-17,0l-80-80a12,12,0,0,1,17-17L128,159l71.51-71.52a12,12,0,0,1,17,17Z"
        case .dragHandle:  // dots-six
            "M76,92A16,16,0,1,1,60,76,16,16,0,0,1,76,92Zm52-16a16,16,0,1,0,16,16A16,16,0,0,0,128,76Zm68,32a16,16,0,1,0-16-16A16,16,0,0,0,196,108ZM60,148a16,16,0,1,0,16,16A16,16,0,0,0,60,148Zm68,0a16,16,0,1,0,16,16A16,16,0,0,0,128,148Zm68,0a16,16,0,1,0,16,16A16,16,0,0,0,196,148Z"
        case .toolRoundedRectangle, .toolEllipse, .toolMosaic, .dragDrop, .menuBar: ""
        }
    }
}

/// A picture of `Icon`, `size` points square, in the colour of the place
/// (`foregroundStyle`).
struct IconImage: View {
    let icon: Icon
    var size: CGFloat = 24

    init(_ icon: Icon, size: CGFloat = 24) {
        self.icon = icon
        self.size = size
    }

    var body: some View {
        Image(nsImage: icon.image(size: size))
            .renderingMode(.template)
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The buttons of pictures only at the top right (ActionBar): 30pt square,
/// `accentSoft` while pressed. (Lit under the pointer would need a state of
/// the view, and SwiftUI's @State cannot be built here.)
struct IconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Look(configuration: configuration)
    }

    struct Look: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .foregroundStyle(Theme.inkIcon)
                .opacity(enabled ? 1 : 0.35)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.sm)
                        .fill(configuration.isPressed ? Theme.accentSoft : .clear))
                .contentShape(Rectangle())
        }
    }
}
