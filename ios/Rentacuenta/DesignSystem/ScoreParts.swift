import Charts
import RentacuentaCore
import SwiftUI

// Puntaje's score is the second centered moment of the signed-in app (docs/design-system.md,
// "Layout: centered"): one number, not a ledger to scan.

/// The center of Puntaje, number-first like a credit score: an optional quiet label ("Ejemplo"), the
/// score in `scoreHero` with a small "de 100" for scale (or "En construcción" in the number's place),
/// then the tier as a serif `title` and one plain sentence (the next step when there is one,
/// otherwise the line toward the next tier, never both). Only the sample carries an attribution
/// footnote. Everything is centered and VoiceOver reads the hero as one element; accessibility text
/// sizes simply grow the vertical stack.
///
/// Motion: the first time a score shows this session the number counts up from 0; a later change
/// animates from the last score shown, and a rise plays the success haptic (see `ScoreGaugeMotion`).
/// `lastShown` is that memory, kept by the screen so switching tabs or scrolling the hero away never
/// replays it. A change while the hero is off screen plays when it comes back. Reduce Motion draws
/// the new score at once with no haptic.
struct ScoreHero: View {
  var eyebrow: String?
  let score: Double?
  var tier: String
  var nextStep: String?
  var progressText: String?
  var footnote: String?
  @Binding var lastShown: Double?

  @State private var drawn: Double
  @State private var visible = false
  @State private var rises = 0
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  static let fill = Animation.smooth(duration: 0.9)

  init(
    eyebrow: String? = nil, score: Double?, tier: String = "En construcción", nextStep: String? = nil,
    progressText: String? = nil, footnote: String? = nil, lastShown: Binding<Double?>
  ) {
    self.eyebrow = eyebrow
    self.score = score
    self.tier = tier
    self.nextStep = nextStep
    self.progressText = progressText
    self.footnote = footnote
    _lastShown = lastShown
    _drawn = State(initialValue: lastShown.wrappedValue ?? 0)
  }

  var body: some View {
    VStack(spacing: 0) {
      if let eyebrow {
        Text(eyebrow)
          .font(Typography.eyebrow)
          .foregroundStyle(Palette.inkSecondary)
          .padding(.bottom, Spacing.stackRegular)
      }
      VStack(spacing: Spacing.stackTight) {
        Group {
          if score != nil {
            ScoreNumber(value: drawn)
          } else {
            Text(tier)
          }
        }
        .serifFont(Typography.scoreHero)
        .monospacedDigit()
        .foregroundStyle(Palette.ink)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        if score != nil {
          Text("de 100").font(Typography.footnote).foregroundStyle(Palette.inkSecondary)
        }
      }
      VStack(spacing: Spacing.stackRegular) {
        if score != nil {
          Text(tier).serifFont(Typography.title).foregroundStyle(Palette.ink)
        }
        VStack(spacing: Spacing.stackTight) {
          if let nextStep {
            sentence(nextStep).accessibilityIdentifier("score.nextStep")
          } else if let progressText {
            sentence(progressText)
          }
          if let footnote {
            Text(footnote).font(Typography.footnote).foregroundStyle(Palette.inkSecondary)
          }
        }
      }
      .padding(.top, Spacing.heroVerdictGap)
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
      [
        eyebrow, score.map { "\(ScoreFormat.score($0)) de 100" } ?? tier,
        score == nil ? nil : tier, nextStep ?? progressText, footnote,
      ]
      .compactMap { $0 }.joined(separator: ". "))
  }

  /// The one plain sentence under the verdict; it wraps instead of truncating at large text sizes.
  private func sentence(_ text: String) -> some View {
    Text(text)
      .font(Typography.body)
      .foregroundStyle(Palette.ink)
      .fixedSize(horizontal: false, vertical: true)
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

/// The score month by month from the third counted month, its own left-aligned section under a quiet
/// "Cómo ha cambiado": one ink line over a soft ink fade, a point only on the latest month with its
/// score beside it, the y range fitted to the data and no y labels, about four month labels. The
/// tier is the hero's verdict, so there are no threshold lines. VoiceOver reads a one-sentence
/// summary and offers the audio graph.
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
    .frame(maxWidth: .infinity, alignment: .leading)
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
