import Charts
import RentacuentaCore
import SwiftUI

// Puntaje's score is the second centered moment of the signed-in app (docs/design-system.md,
// "Layout: centered"): one number and its way to the next tier, not a ledger to scan.

/// The center of Puntaje: an optional quiet label ("Ejemplo"), the score (`scoreHero`) or a word
/// ("En construcción", `display`), the tier, the bar to the next tier with one line under it, and a
/// small footnote, all centered and read by VoiceOver as one element. The number shrinks rather than
/// truncate at the largest text sizes; every line wraps.
struct ScoreHero: View {
  var eyebrow: String?
  let value: String
  /// A number out of 100; false for a word in its place.
  var isScore = true
  var tier: String?
  let progress: Double
  var progressText: String?
  let footnote: String

  @ScaledMetric(relativeTo: .body) private var barWidth = Spacing.scoreBarWidth

  var body: some View {
    VStack(spacing: Spacing.stackRegular) {
      if let eyebrow {
        Text(eyebrow).font(Typography.eyebrow).foregroundStyle(Palette.inkSecondary)
      }
      VStack(spacing: Spacing.stackTight) {
        Text(value)
          .serifFont(isScore ? Typography.scoreHero : Typography.display)
          .foregroundStyle(Palette.ink)
          .lineLimit(isScore ? 1 : nil)
          .minimumScaleFactor(isScore ? 0.5 : 1)
        if let tier {
          Text(tier).font(Typography.headline).foregroundStyle(Palette.ink)
        }
      }
      VStack(spacing: Spacing.stackRegular) {
        ScoreBar(fraction: progress).frame(maxWidth: barWidth)
        if let progressText {
          Text(progressText).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
        }
      }
      .padding(.top, Spacing.stackRegular)
      Text(footnote).font(Typography.footnote).foregroundStyle(Palette.inkSecondary)
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .fixedSize(horizontal: false, vertical: true)
    .padding(.vertical, Spacing.sectionGap)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      [eyebrow, isScore ? "\(value) de 100" : value, tier, progressText, footnote].compactMap { $0 }.joined(separator: ". "))
  }
}

/// A capsule on the quiet fill with an ink part from the leading edge, like the Cobros
/// `SegmentedBar`: the way to the next tier, or one score component.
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

/// The score month by month from the third counted month: one ink line, a point only on the latest
/// month, the y range fitted to the data and no y labels, about four month labels. The tier lives in
/// the hero's bar, so there are no threshold lines. VoiceOver reads a one-sentence summary and
/// offers the audio graph.
struct ScoreTrendChart: View {
  let points: [ScoreChartPoint]
  let summary: String

  @ScaledMetric(relativeTo: .body) private var height = Spacing.chartHeight

  var body: some View {
    Chart {
      ForEach(points) { point in
        LineMark(x: .value("Mes", point.date, unit: .month), y: .value("Puntaje", point.score))
          .foregroundStyle(Palette.ink)
          .lineStyle(StrokeStyle(lineWidth: Spacing.chartLineWidth, lineCap: .round, lineJoin: .round))
      }
      if let last = points.last {
        PointMark(x: .value("Mes", last.date, unit: .month), y: .value("Puntaje", last.score))
          .foregroundStyle(Palette.ink)
          .symbolSize(Spacing.chartPointArea)
      }
    }
    .chartYScale(domain: ScoreChartScale.domain(points.map(\.score)))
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
