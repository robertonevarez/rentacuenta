import Charts
import RentacuentaCore
import SwiftUI

// Puntaje's score is the second centered moment of the signed-in app (docs/design-system.md,
// "Layout: centered"): one number on its gauge, not a ledger to scan.

/// The center of Puntaje: an optional quiet label ("Ejemplo"), the half-circle gauge with the score
/// (`scoreHero`) and the tier in its bowl ("En construcción" in `title` when there is no score yet,
/// over an empty track), then the line toward the next tier and a small footnote, all centered and
/// read by VoiceOver as one element. At accessibility text sizes the score and tier move under the
/// arc and the tier words on the gauge hide.
///
/// Motion: the first time a score shows this session the arc fills from 0 and the number counts up;
/// a later change animates from the last score shown, and a rise plays the success haptic (see
/// `ScoreGaugeMotion`). `lastShown` is that memory, kept by the screen so switching tabs or scrolling
/// the hero away never replays it. A change while the hero is off screen plays when it comes back.
/// Reduce Motion draws the new score at once with no haptic.
struct ScoreHero: View {
  var eyebrow: String?
  let score: Double?
  var word: String
  var tier: String?
  var progressText: String?
  let footnote: String
  @Binding var lastShown: Double?

  @State private var drawn: Double
  @State private var visible = false
  @State private var rises = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  static let fill = Animation.smooth(duration: 0.9)

  init(
    eyebrow: String? = nil, score: Double?, word: String = "En construcción", tier: String? = nil,
    progressText: String? = nil, footnote: String, lastShown: Binding<Double?>
  ) {
    self.eyebrow = eyebrow
    self.score = score
    self.word = word
    self.tier = tier
    self.progressText = progressText
    self.footnote = footnote
    _lastShown = lastShown
    _drawn = State(initialValue: lastShown.wrappedValue ?? 0)
  }

  var body: some View {
    let large = dynamicTypeSize.isAccessibilitySize
    VStack(spacing: Spacing.stackRegular) {
      if let eyebrow {
        Text(eyebrow).font(Typography.eyebrow).foregroundStyle(Palette.inkSecondary)
      }
      ScoreGauge(fraction: ScoreGaugeGeometry.fraction(score == nil ? nil : drawn), labels: !large, centerBelow: large) {
        VStack(spacing: Spacing.stackTight) {
          if score != nil {
            ScoreNumber(value: drawn)
              .serifFont(Typography.scoreHero)
              .monospacedDigit()
              .foregroundStyle(Palette.ink)
              .lineLimit(1)
              .minimumScaleFactor(0.5)
          } else {
            Text(word).serifFont(Typography.title).foregroundStyle(Palette.ink)
          }
          if let tier {
            Text(tier).font(Typography.headline).foregroundStyle(Palette.ink)
          }
        }
        .multilineTextAlignment(.center)
      }
      VStack(spacing: Spacing.stackTight) {
        if let progressText {
          Text(progressText).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
        }
        Text(footnote).font(Typography.footnote).foregroundStyle(Palette.inkSecondary)
      }
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .fixedSize(horizontal: false, vertical: true)
    .onAppear {
      visible = true
      show()
    }
    .onDisappear { visible = false }
    .onChange(of: score) {
      if visible { show() }
    }
    .sensoryFeedback(.success, trigger: rises)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      [eyebrow, score.map { "\(ScoreFormat.score($0)) de 100" } ?? word, tier, progressText, footnote]
        .compactMap { $0 }.joined(separator: ". "))
  }

  private func show() {
    let motion = ScoreGaugeMotion(from: lastShown, to: score, reduceMotion: reduceMotion)
    let target = score ?? 0
    if motion.animated {
      withAnimation(Self.fill) { drawn = target }
    } else {
      var transaction = Transaction(animation: nil)
      transaction.disablesAnimations = true
      withTransaction(transaction) { drawn = target }
    }
    lastShown = score
    if motion.haptic { rises += 1 }
  }
}

/// The score as text, counting through the values in between while it animates.
private struct ScoreNumber: View, Animatable {
  var value: Double

  nonisolated var animatableData: Double {
    get { value }
    set { value = newValue }
  }

  var body: some View {
    Text(ScoreFormat.score(value))
  }
}

/// A 180° arc over the bowl: the quiet `fill` track, the ink value from the left foot to
/// `fraction` (score / 100), round caps, and hairline ticks at 60 and 80 crossing the arc with
/// "Bueno" and "Excelente" outside it, so the tier never depends on color. `center` sits in the bowl
/// (or under the arc with `centerBelow`). Its widest is `scoreGaugeWidth`, scaled with the score's
/// text size; a narrower column fits it. The tier words show only when they fit beside the gauge at
/// that size; otherwise the gauge keeps its full width without them.
struct ScoreGauge<Center: View>: View {
  let fraction: Double
  var labels = true
  var centerBelow = false
  @ViewBuilder let center: () -> Center

  @ScaledMetric(relativeTo: .largeTitle) private var diameter = Spacing.scoreGaugeWidth

  var body: some View {
    if labels {
      ViewThatFits(in: .horizontal) {
        gauge(withLabels: true)
        gauge(withLabels: false)
      }
    } else {
      gauge(withLabels: false)
    }
  }

  private func gauge(withLabels: Bool) -> some View {
    ScoreGaugeLayout(
      diameter: diameter, stroke: Spacing.scoreGaugeStroke,
      labelGap: Spacing.scoreGaugeTickOverhang + Spacing.scoreGaugeLabelGap, centerGap: Spacing.stackRegular,
      centerBelow: centerBelow
    ) {
      ScoreGaugeArc(fraction: fraction).layoutValue(key: ScoreGaugePartKey.self, value: .arc)
      center().layoutValue(key: ScoreGaugePartKey.self, value: .center)
      if withLabels {
        ForEach(ScoreGaugeGeometry.ticks) { tick in
          Text(tick.label)
            .font(Typography.footnote)
            .foregroundStyle(Palette.inkSecondary)
            .fixedSize()
            .accessibilityHidden(true)
            .layoutValue(key: ScoreGaugePartKey.self, value: .label(fraction: tick.fraction))
        }
      }
    }
  }
}

private struct ScoreGaugeArc: View {
  let fraction: Double

  var body: some View {
    let style = StrokeStyle(lineWidth: Spacing.scoreGaugeStroke, lineCap: .round)
    let halfStroke = Spacing.scoreGaugeStroke / 2
    ZStack {
      Group {
        Circle().trim(from: 0.5, to: 1).stroke(Palette.fill, style: style)
        // A circle's path starts at its right edge and runs clockwise on screen, so 0.5...1 is the
        // top half from the left foot. An empty trim draws nothing, so no score leaves no dot.
        Circle().trim(from: 0.5, to: 0.5 + min(1, max(0, fraction)) / 2).stroke(Palette.ink, style: style)
      }
      .padding(halfStroke)
      ScoreGaugeTicks().stroke(Palette.inkSecondary, lineWidth: Spacing.scoreGaugeTickWidth)
    }
    .accessibilityHidden(true)
  }
}

/// The tier thresholds as short radial lines across the arc, a little past each edge.
private struct ScoreGaugeTicks: Shape {
  func path(in rect: CGRect) -> Path {
    let radius = min(rect.width, rect.height) / 2
    let inner = Double(radius - Spacing.scoreGaugeStroke - Spacing.scoreGaugeTickOverhang)
    let outer = Double(radius + Spacing.scoreGaugeTickOverhang)
    var path = Path()
    for tick in ScoreGaugeGeometry.ticks {
      let a = ScoreGaugeGeometry.point(forFraction: tick.fraction, radius: inner)
      let b = ScoreGaugeGeometry.point(forFraction: tick.fraction, radius: outer)
      path.move(to: CGPoint(x: rect.midX + a.x, y: rect.midY + a.y))
      path.addLine(to: CGPoint(x: rect.midX + b.x, y: rect.midY + b.y))
    }
    return path
  }
}

private enum ScoreGaugePart {
  case arc
  case center
  case label(fraction: Double)
}

private struct ScoreGaugePartKey: LayoutValueKey {
  static let defaultValue = ScoreGaugePart.center
}

/// Places the arc (a full-circle box whose top half is drawn), the bowl content and the tier words
/// around one circle center. The outer diameter is `diameter`, narrowed to the proposed width and to
/// what leaves room for each tier word beside the arc. The bowl content's bottom sits on the arc's
/// feet and it is offered the bowl's inner width, so the score shrinks rather than touch the curve.
/// The circle stays centered in the column; the size's height is everything drawn.
private struct ScoreGaugeLayout: Layout {
  let diameter: CGFloat
  let stroke: CGFloat
  let labelGap: CGFloat
  let centerGap: CGFloat
  let centerBelow: Bool

  private struct Geometry {
    var frames: [CGRect]
    var bounds: CGRect
  }

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width.flatMap { $0.isFinite ? $0 : nil }
    let geometry = geometry(width: width, subviews: subviews)
    let half = max(abs(geometry.bounds.minX), abs(geometry.bounds.maxX))
    return CGSize(width: width ?? half * 2, height: geometry.bounds.height)
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let geometry = geometry(width: bounds.width, subviews: subviews)
    let center = CGPoint(x: bounds.midX, y: bounds.minY - geometry.bounds.minY)
    for (subview, frame) in zip(subviews, geometry.frames) {
      subview.place(
        at: CGPoint(x: center.x + frame.minX, y: center.y + frame.minY), anchor: .topLeading,
        proposal: ProposedViewSize(frame.size))
    }
  }

  private func geometry(width: CGFloat?, subviews: Subviews) -> Geometry {
    var outer = diameter
    if let width {
      outer = min(outer, width)
      for subview in subviews {
        if case .label(let fraction) = subview[ScoreGaugePartKey.self] {
          outer = min(outer, widest(fraction: fraction, size: subview.sizeThatFits(.unspecified), width: width))
        }
      }
    }
    outer = max(outer, stroke * 4)
    let radius = outer / 2
    var frames = [CGRect]()
    var bounds = CGRect(x: -radius, y: -radius, width: outer, height: radius + stroke / 2)
    for subview in subviews {
      let frame: CGRect
      switch subview[ScoreGaugePartKey.self] {
      case .arc:
        frames.append(CGRect(x: -radius, y: -radius, width: outer, height: outer))
        continue
      case .label(let fraction):
        let size = subview.sizeThatFits(.unspecified)
        let point = ScoreGaugeGeometry.point(forFraction: fraction, radius: Double(radius + labelGap))
        let anchor = ScoreGaugeGeometry.labelAnchor(forFraction: fraction)
        frame = CGRect(
          x: point.x - anchor.x * size.width, y: point.y - anchor.y * size.height, width: size.width,
          height: size.height)
      case .center:
        let room = centerBelow ? (width ?? outer) : max(0, radius - stroke) * 2 * Spacing.scoreGaugeBowlShare
        let size = subview.sizeThatFits(ProposedViewSize(width: room, height: nil))
        let top = centerBelow ? stroke / 2 + centerGap : stroke / 2 - size.height
        frame = CGRect(x: -size.width / 2, y: top, width: size.width, height: size.height)
      }
      frames.append(frame)
      bounds = bounds.union(frame)
    }
    return Geometry(frames: frames, bounds: bounds)
  }

  /// The largest outer diameter that keeps the word at `fraction` inside `width` with the circle
  /// centered.
  private func widest(fraction: Double, size: CGSize, width: CGFloat) -> CGFloat {
    let unit = ScoreGaugeGeometry.point(forFraction: fraction, radius: 1)
    let anchor = ScoreGaugeGeometry.labelAnchor(forFraction: fraction)
    let reach = CGFloat(abs(unit.x))
    guard reach > 0.01 else { return .infinity }
    let beyond = unit.x > 0 ? (1 - anchor.x) * size.width : anchor.x * size.width
    return 2 * ((width / 2 - beyond) / reach - labelGap)
  }
}

/// A capsule on the quiet fill with an ink part from the leading edge, like the Cobros
/// `SegmentedBar`: one score component in "Cómo se calcula" and the report preview.
struct ScoreBar: View {
  let fraction: Double
  var height = Spacing.barHeight

  var body: some View {
    Capsule()
      .fill(Palette.fill)
      .overlay(alignment: .leading) {
        GeometryReader { proxy in
          let part = min(max(fraction, 0), 1)
          // A sliver narrower than the bar is tall would draw as a dot, so it starts at a circle.
          Capsule()
            .fill(Palette.ink)
            .frame(width: part > 0 ? max(height, proxy.size.width * part) : 0)
        }
      }
      .frame(height: height)
      .accessibilityHidden(true)
  }
}

/// The one next step under the score, centered on one line ("Paga hoy y llegas a 83.0"); it wraps
/// instead of truncating at large text sizes.
struct ScoreNextStepLine: View {
  let text: String

  var body: some View {
    Text(text)
      .font(Typography.body)
      .foregroundStyle(Palette.ink)
      .multilineTextAlignment(.center)
      .frame(maxWidth: .infinity)
      .fixedSize(horizontal: false, vertical: true)
      .accessibilityIdentifier("score.nextStep")
  }
}

/// One way the score is made, in "Cómo se calcula" and the report preview: the label with its
/// points ("36.9 de 40", or "hasta 40" before there is a score) on one line, a thin bar when there
/// are points, and the explanation wrapped under it. The points move under the label at
/// accessibility text sizes.
struct ScoreComponentRow: View {
  let label: String
  let value: String
  var fraction: Double?
  let detail: String

  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      let layout =
        dynamicTypeSize.isAccessibilitySize
        ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.stackTight))
        : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Spacing.inlineGap))
      layout {
        Text(label)
          .font(Typography.headline)
          .foregroundStyle(Palette.ink)
          .frame(maxWidth: .infinity, alignment: .leading)
        Text(value)
          .font(Typography.subheadline)
          .foregroundStyle(Palette.inkSecondary)
          .monospacedDigit()
      }
      if let fraction {
        ScoreBar(fraction: fraction, height: Spacing.thinBarHeight)
      }
      Text(detail)
        .font(Typography.subheadline)
        .foregroundStyle(Palette.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(label), \(value). \(detail)")
  }
}

/// The score month by month from the third counted month, under a quiet "Cómo ha cambiado": one ink
/// line over a soft ink fade, a point only on the latest month with its score beside it, the y range
/// fitted to the data and no y labels, about four month labels. The tier lives on the hero's gauge,
/// so there are no threshold lines. VoiceOver reads a one-sentence summary and offers the audio graph.
struct ScoreTrendChart: View {
  let points: [ScoreChartPoint]
  let summary: String

  @ScaledMetric(relativeTo: .body) private var height = Spacing.chartHeight

  var body: some View {
    let domain = ScoreChartScale.domain(points.map(\.score))
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      // The chart's own label already says this to VoiceOver.
      SectionLabel("Cómo ha cambiado").accessibilityHidden(true)
      chart(domain: domain)
    }
  }

  private func chart(domain: ClosedRange<Double>) -> some View {
    Chart {
      ForEach(points) { point in
        AreaMark(
          x: .value("Mes", point.date, unit: .month), yStart: .value("Base", domain.lowerBound),
          yEnd: .value("Puntaje", point.score)
        )
        .foregroundStyle(
          LinearGradient(colors: [Palette.chartFadeTop, Palette.chartFadeBottom], startPoint: .top, endPoint: .bottom))
        LineMark(x: .value("Mes", point.date, unit: .month), y: .value("Puntaje", point.score))
          .foregroundStyle(Palette.ink)
          .lineStyle(StrokeStyle(lineWidth: Spacing.chartLineWidth, lineCap: .round, lineJoin: .round))
      }
      if let last = points.last {
        PointMark(x: .value("Mes", last.date, unit: .month), y: .value("Puntaje", last.score))
          .foregroundStyle(Palette.ink)
          .symbolSize(Spacing.chartPointArea)
          .annotation(
            position: .top, spacing: Spacing.stackTight,
            overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))
          ) {
            Text(ScoreFormat.score(last.score))
              .font(Typography.footnote)
              .foregroundStyle(Palette.ink)
              .monospacedDigit()
          }
      }
    }
    .chartYScale(domain: domain)
    .chartYAxis(.hidden)
    .chartXAxis {
      AxisMarks(values: ScoreChartScale.axisDates(points.map(\.date))) { value in
        AxisValueLabel {
          if let date = value.as(Date.self) {
            Text(ScoreFormat.shortMonth(date)).font(Typography.footnote).foregroundStyle(Palette.inkSecondary)
          }
        }
      }
    }
    .frame(height: height)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Cómo ha cambiado tu puntaje")
    .accessibilityValue(summary)
    .accessibilityChartDescriptor(ScoreChartDescriptor(points: points, summary: summary))
    .accessibilityIdentifier("score.chart")
  }
}

/// The audio graph of the score chart.
struct ScoreChartDescriptor: AXChartDescriptorRepresentable {
  let points: [ScoreChartPoint]
  let summary: String

  func makeChartDescriptor() -> AXChartDescriptor {
    let xAxis = AXCategoricalDataAxisDescriptor(title: "Mes", categoryOrder: points.map(\.title))
    let yAxis = AXNumericDataAxisDescriptor(
      title: "Puntaje", range: 0...100, gridlinePositions: [ScoreTier.goodMin, ScoreTier.excellentMin]
    ) { "\(ScoreFormat.score($0)) de 100" }
    let series = AXDataSeriesDescriptor(
      name: "Puntaje", isContinuous: true,
      dataPoints: points.map { AXDataPoint(x: $0.title, y: $0.score, additionalValues: [], label: $0.tier) })
    return AXChartDescriptor(
      title: "Cómo ha cambiado tu puntaje", summary: summary, xAxis: xAxis, yAxis: yAxis, additionalAxes: [],
      series: [series])
  }
}

/// The top of the lender report preview: what it is (eyebrow), the person's full name (serif
/// `title`) and "Verificado con CoDi" or "Datos de ejemplo" as a badge, left-aligned.
struct ReportHeader: View {
  let eyebrow: String
  let name: String
  let badge: String
  let tone: BadgeTone

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      Text(eyebrow).font(Typography.eyebrow).foregroundStyle(Palette.inkSecondary)
      Text(name).serifFont(Typography.title).foregroundStyle(Palette.ink)
      StatusBadge(text: badge, tone: tone)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isHeader)
  }
}
