import CoreText
import SwiftUI

/// A spectrum coloured by degrees, today's range outlined on it, the historic
/// average in a hand-drawn bracket, and “temperature now” in that temperature's colour.
public struct TemperatureRangeGauge: View {
    public var data: TemperatureRangeData
    public var style: TemperatureGaugeStyle
    public var unit: UnitTemperature
    public var weatherBackground: Color
    public var ink: Ink
    public var seed: TemperatureGaugeSeed

    public init(
        data: TemperatureRangeData,
        style: TemperatureGaugeStyle = .hero,
        unit: UnitTemperature = .celsius,
        weatherBackground: Color,
        ink: Ink = .chalk,
        seed: TemperatureGaugeSeed = TemperatureGaugeSeed(locationID: "", day: "")
    ) {
        self.data = data
        self.style = style
        self.unit = unit
        self.weatherBackground = weatherBackground
        self.ink = ink
        self.seed = seed
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.gaugeIncreasedContrast) private var gaugeIncreasedContrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.gaugePreviewReduceMotion) private var gaugePreviewReduceMotion
    @State private var grown = true
    @State private var inkTrim: CGFloat = 1

    public enum Ink: Equatable {
        case chalk
        case highlighter

        var color: Color {
            switch self {
            case .chalk: return .white
            case .highlighter: return Color(red: 0xD6 / 255, green: 0xF2 / 255, blue: 0x5C / 255)
            }
        }
    }

    public var body: some View {
        // Report the width the parent offers. The old 320pt layout width
        // became the view's minimum and pushed the watch page past the screen.
        // The height is a method, not a closure in this view builder: a
        // closure here is built as a View and does not return a CGFloat.
        OfferedWidth(height: offeredHeight) {
            GeometryReader { geo in
                let placement = placed(width: max(geo.size.width, 1))
                canvas(placement, width: geo.size.width)
                    .frame(width: geo.size.width, height: placement.height, alignment: .topLeading)
            }
        }
        .onAppear { playIntro() }
        .onChange(of: seed) { _, _ in playIntro() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(TemperatureRangeLayout.voiceOver(data, unit: unit))
    }

    private func offeredHeight(_ width: CGFloat) -> CGFloat {
        placed(width: width).height
    }

    private func placed(width: CGFloat) -> GaugePlacement {
        TemperatureRangeLayout.placement(
            data: data,
            style: style,
            unit: unit,
            width: width,
            seed: seed,
            stackedLabels: dynamicTypeSize.isAccessibilitySize)
    }

    private var strongContrast: Bool { contrast == .increased || gaugeIncreasedContrast }

    private var suppressesMotion: Bool { reduceMotion || gaugePreviewReduceMotion }

    private func markerFont(width: Double) -> Font {
        let size = TemperatureRangeLayout.markerFontSize(for: width, compact: style.compactNotes)
        // The watch notes are drawn into a box sized for this exact point size.
        // `relativeTo` would scale them with the watch's text size and overflow it.
        // The phone keeps scaling with the title style.
        if style.compactNotes {
            return CedarvilleFont.font(size: size, relativeTo: nil)
        }
        return CedarvilleFont.font(size: size, relativeTo: .title3)
    }

    private func temperatureColor(_ celsius: Double) -> Color {
        let rgb = TemperatureColorScale.color(celsius: celsius)
        return Color(red: rgb.red, green: rgb.green, blue: rgb.blue)
    }

    private func canvas(_ placement: GaugePlacement, width: CGFloat) -> some View {
        let markerStroke = style.drawsHandwriting
        let dash: [CGFloat] = markerStroke || strongContrast ? [] : [6, 5]
        let stroke: CGFloat = markerStroke
            ? (strongContrast ? (style.compactNotes ? 1.75 : 2.2) : (style.compactNotes ? 1.25 : 1.6))
            : (strongContrast ? 3 : 2.2)
        let shown = grown ? (placement.barEnd - placement.barStart) : 0
        let shownStart = (placement.barStart + placement.barEnd) / 2 - shown / 2
        let outlinePad = style.compactNotes ? 3.0 : 5.0
        return ZStack(alignment: .topLeading) {
            Capsule()
                .fill(LinearGradient(
                    stops: domainGradient(placement),
                    startPoint: .leading,
                    endPoint: .trailing))
                .frame(width: placement.usableWidth, height: style.trackHeight)
                .offset(x: placement.inset, y: placement.trackTop)

            Capsule()
                .stroke(Color.white.opacity(strongContrast ? 1 : 0.94), lineWidth: style.compactNotes ? 1.6 : 2.2)
                .frame(
                    width: max(shown + outlinePad, style.trackHeight),
                    height: style.trackHeight + outlinePad)
                .offset(x: shownStart - outlinePad / 2, y: placement.trackTop - outlinePad / 2)

            if let dot = placement.dot {
                dotMark(ring: data.current.map(temperatureColor) ?? .white)
                    .position(x: dot.x, y: dot.y)
                    .animation(animatesDot ? .spring(duration: 0.45) : nil, value: dot.x)
            }

            GaugeAnnotations(
                placement: placement,
                ink: ink.color,
                hand: style.drawsHandwriting ? markerFont(width: Double(max(width, 1))) : .body,
                dash: dash,
                stroke: stroke,
                trim: inkTrim,
                lowColor: temperatureColor(data.todayLow),
                highColor: temperatureColor(data.todayHigh),
                nowColor: data.current.map(temperatureColor) ?? ink.color,
                rotation: placement.labelRotationDegrees)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func dotMark(ring: Color) -> some View {
        ZStack {
            Circle()
                .fill(ring)
                .frame(width: style.dotDiameter + TemperatureRangeLayout.ringWidth * 2,
                       height: style.dotDiameter + TemperatureRangeLayout.ringWidth * 2)
            Circle()
                .fill(Color.white)
                .frame(width: style.dotDiameter, height: style.dotDiameter)
        }
    }

    private var animatesDot: Bool {
        style != .widget && !suppressesMotion
    }

    /// The whole track is coloured by the degrees under it. A cold domain stays
    /// blue. A hot domain stays red. A wide domain runs through yellow.
    private func domainGradient(_ placement: GaugePlacement) -> [Gradient.Stop] {
        TemperatureColorScale.gradientStops(domain: placement.domain).map { stop in
            Gradient.Stop(
                color: Color(red: stop.color.red, green: stop.color.green, blue: stop.color.blue),
                location: CGFloat(stop.location))
        }
    }

    private func playIntro() {
        let skip = suppressesMotion || style == .widget || UserDefaults.standard.bool(forKey: playedKey)
        if skip {
            grown = true
            inkTrim = 1
            return
        }
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
            grown = false
            inkTrim = 0
        }
        withAnimation(.spring(duration: 0.4)) { grown = true }
        withAnimation(.easeInOut(duration: 0.5).delay(0.4)) { inkTrim = 1 }
        UserDefaults.standard.set(true, forKey: playedKey)
    }

    private var playedKey: String {
        "temperatureRangeGauge.intro.\(seed.locationID).\(seed.day)"
    }
}

/// Cursive historic label, hand-drawn bracket, and the current-temperature note.
struct GaugeAnnotations: View {
    let placement: GaugePlacement
    let ink: Color
    let hand: Font
    let dash: [CGFloat]
    let stroke: CGFloat
    let trim: CGFloat
    let lowColor: Color
    let highColor: Color
    let nowColor: Color
    let rotation: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            if !placement.bracketCurves.isEmpty {
                GaugeCurves(curves: placement.bracketCurves)
                    .trim(from: 0, to: trim)
                    .stroke(
                        ink,
                        style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round, dash: dash))
            }
            if let label = placement.historicLabel, let text = placement.historicText {
                handwritten(text, in: label, bias: placement.historicBias)
            }
            if let label = placement.nowLabel, let text = placement.nowText {
                handwritten(text, in: label, color: nowColor, bias: placement.nowBias)
            }
            if !placement.nowArrow.isEmpty {
                GaugeCurves(curves: placement.nowArrow)
                    .stroke(
                        nowColor,
                        style: StrokeStyle(lineWidth: 1.15, lineCap: .round, lineJoin: .round))
            }
            valueLabels
        }
    }

    @ViewBuilder
    private var valueLabels: some View {
        if let combined = placement.combinedLabel {
            value("\(placement.lowText)–\(placement.highText)", in: combined, color: lowColor)
        } else {
            if let low = placement.lowLabel {
                value(placement.lowText, in: low, color: lowColor)
            }
            if let high = placement.highLabel {
                value(placement.highText, in: high, color: highColor)
            }
        }
    }

    private func handwritten(_ text: String, in rect: GaugeRect, color: Color? = nil, bias: Double = 0) -> some View {
        Text(text)
            .font(hand)
            .foregroundStyle(color ?? ink)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: rect.width, height: rect.height)
            .rotationEffect(.degrees(rotation))
            .position(x: rect.midX, y: rect.midY + bias)
    }

    private func value(_ text: String, in rect: GaugeRect, color: Color) -> some View {
        Text(text)
            .font(.body.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(color)
            .position(x: rect.midX, y: rect.midY)
    }
}

struct GaugeCurves: Shape {
    var curves: [GaugeCubic]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for curve in curves {
            path.move(to: CGPoint(x: curve.start.x, y: curve.start.y))
            path.addCurve(
                to: CGPoint(x: curve.end.x, y: curve.end.y),
                control1: CGPoint(x: curve.c1.x, y: curve.c1.y),
                control2: CGPoint(x: curve.c2.x, y: curve.c2.y))
        }
        return path
    }
}

/// Preview-only switch. `colorSchemeContrast` is read-only, so the gallery
/// cannot write it. The gauge still honours the system value.
private struct GaugeIncreasedContrastKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var gaugeIncreasedContrast: Bool {
        get { self[GaugeIncreasedContrastKey.self] }
        set { self[GaugeIncreasedContrastKey.self] = newValue }
    }
}

/// Preview-only switch. `accessibilityReduceMotion` is read-only, so the gallery
/// cannot write it. The gauge still honours the system value.
private struct GaugePreviewReduceMotionKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var gaugePreviewReduceMotion: Bool {
        get { self[GaugePreviewReduceMotionKey.self] }
        set { self[GaugePreviewReduceMotionKey.self] = newValue }
    }
}

/// Cedarville's PostScript name is `Cedarville-Cursive`. Asking for the
/// family name "Cedarville Cursive" resolves in the simulator and falls
/// back to the system font on a watch.
enum CedarvilleFont {
    private static let registerOnce: Void = {
        let bundle = Bundle.main
        let urls = [
            bundle.url(forResource: "Cedarville-Cursive", withExtension: "ttf", subdirectory: "Fonts"),
            bundle.url(forResource: "Cedarville-Cursive", withExtension: "ttf")
        ].compactMap { $0 }
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    static func font(size: CGFloat, relativeTo style: Font.TextStyle?) -> Font {
        _ = registerOnce
        if let style {
            return Font.custom("Cedarville-Cursive", size: size, relativeTo: style)
        }
        return Font.custom("Cedarville-Cursive", size: size)
    }
}

/// Sizes itself to the width it is offered, and to the height of a gauge
/// laid out at that width. The child's own ideal width is ignored, so a
/// 320pt drawing cannot make a watch page wider than the screen.
private struct OfferedWidth: Layout {
    var height: (CGFloat) -> CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        return CGSize(width: width, height: width > 1 ? height(width) : 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

#Preview("Temperature range gauge") {
    TemperatureRangeGallery()
}

/// Every edge case from the gauge spec, on a darkened weather background.
struct TemperatureRangeGallery: View {
    private let darkened = Color(red: 0x1B / 255, green: 0x24 / 255, blue: 0x33 / 255)
    private let midBlue = Color(red: 0x3F / 255, green: 0x72 / 255, blue: 0xB5 / 255)
    private let seed = TemperatureGaugeSeed(locationID: "london", day: "2026-11-15")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                card("Today inside the average", background: darkened, data: .init(
                    todayLow: 7, todayHigh: 10, current: 8, averageLow: 5, averageHigh: 12))
                card("Today wholly colder", background: darkened, data: .init(
                    todayLow: -4, todayHigh: 2, current: 0, averageLow: 6, averageHigh: 12))
                card("Today wholly warmer", background: darkened, data: .init(
                    todayLow: 24, todayHigh: 31, current: 27, averageLow: 14, averageHigh: 20))
                card("Shared end", background: darkened, data: .init(
                    todayLow: 3, todayHigh: 12, current: 8, averageLow: 6, averageHigh: 12))
                card("Very narrow range", background: darkened, data: .init(
                    todayLow: 9, todayHigh: 9.5, current: 9.2, averageLow: 8, averageHigh: 11))
                card("Current outside today's range", background: darkened, data: .init(
                    todayLow: 3, todayHigh: 12, current: 13, averageLow: 6, averageHigh: 12))
                card("No current temperature", background: darkened, data: .init(
                    todayLow: 7, todayHigh: 14, current: nil, averageLow: 6, averageHigh: 13))
                card("No historic average", background: darkened, data: .init(
                    todayLow: 4, todayHigh: 11, current: 7))
                card("Inverted input", background: darkened, data: .init(
                    todayLow: 12, todayHigh: 3, current: 8, averageLow: 12, averageHigh: 6))
                card("Extreme values", background: darkened, data: .init(
                    todayLow: -40, todayHigh: 50, current: 10, averageLow: 0, averageHigh: 15))
                card("Fahrenheit", background: darkened, unit: .fahrenheit, data: .init(
                    todayLow: 7, todayHigh: 10, current: 8, averageLow: 5, averageHigh: 12))
                card("Mid blue, chalk", background: midBlue, data: .init(
                    todayLow: 2, todayHigh: 8, current: 3, averageLow: 4, averageHigh: 12))
                card("Highlighter", background: darkened, ink: .highlighter, data: .init(
                    todayLow: 16, todayHigh: 24, current: 21, averageLow: 14, averageHigh: 20))
                card("List row", background: darkened, style: .row, data: .init(
                    todayLow: 7, todayHigh: 10, current: 8, averageLow: 5, averageHigh: 12,
                    scaleOverride: 0...30))
                card("Widget", background: darkened, style: .widget, data: .init(
                    todayLow: 7, todayHigh: 10, current: 8, averageLow: 5, averageHigh: 12))
                card("Increase contrast", background: darkened, data: .init(
                    todayLow: 7, todayHigh: 10, current: 8, averageLow: 5, averageHigh: 12))
                .environment(\.gaugeIncreasedContrast, true)
                card("Reduce motion", background: darkened, data: .init(
                    todayLow: 7, todayHigh: 10, current: 8, averageLow: 5, averageHigh: 12))
                .environment(\.gaugePreviewReduceMotion, true)
            }
            .padding(16)
        }
        .background(Color.black)
    }

    private func card(
        _ title: String,
        background: Color,
        style: TemperatureGaugeStyle = .hero,
        unit: UnitTemperature = .celsius,
        ink: TemperatureRangeGauge.Ink = .chalk,
        data: TemperatureRangeData
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.7))
            TemperatureRangeGauge(
                data: data, style: style, unit: unit, weatherBackground: background, ink: ink, seed: seed)
        }
        .padding(16)
        .background(background, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
