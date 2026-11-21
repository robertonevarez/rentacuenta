import Charts
import RentacuentaCore
import SwiftUI

/// "Cómo subir" under the score: the one next step in `headline`, then quiet lines (the tier it
/// reaches, what a late payment would cost), left-aligned on the canvas.
struct ScoreNextStepView: View {
  let title: String
  let lines: [String]

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackTight) {
      Text(title).font(Typography.headline).foregroundStyle(Palette.ink)
      ForEach(lines, id: \.self) { line in
        Text(line).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
    .accessibilityIdentifier("score.nextStep")
  }
}

/// The score month by month: an ink line with a point per counted month over two dashed hairlines at
/// the tier thresholds (Bueno 60, Excelente 80), labeled in words. VoiceOver reads a one-sentence
/// summary and offers the audio graph.
struct ScoreTrendChart: View {
  let points: [ScoreChartPoint]
  let summary: String

  @ScaledMetric(relativeTo: .body) private var height = Spacing.chartHeight

  /// The bottom of the scale: 50, or lower in steps of 10 when a point falls below it, so the
  /// thresholds stay in view and small changes still show.
  private var floor: Double {
    let lowest = points.map(\.score).min() ?? ScoreTier.goodMin
    return min(50, (lowest / 10).rounded(.down) * 10)
  }

  /// About four month labels, whatever the length of the history.
  private var monthStride: Int { max(1, Int((Double(points.count) / 4).rounded(.up))) }

  var body: some View {
    Chart {
      threshold(ScoreTier.excellentMin, label: "Excelente")
      threshold(ScoreTier.goodMin, label: "Bueno")
      ForEach(points) { point in
        LineMark(x: .value("Mes", point.date, unit: .month), y: .value("Puntaje", point.score))
          .foregroundStyle(Palette.ink)
          .lineStyle(StrokeStyle(lineWidth: Spacing.chartLineWidth, lineCap: .round, lineJoin: .round))
        PointMark(x: .value("Mes", point.date, unit: .month), y: .value("Puntaje", point.score))
          .foregroundStyle(Palette.ink)
          .symbolSize(Spacing.chartPointArea)
      }
    }
    .chartYScale(domain: floor...100)
    .chartYAxis {
      AxisMarks(position: .trailing, values: [floor, 100]) { _ in
        AxisValueLabel().font(Typography.footnote).foregroundStyle(Palette.inkSecondary)
      }
    }
    .chartXAxis {
      AxisMarks(values: .stride(by: .month, count: monthStride)) { value in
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

  @ChartContentBuilder private func threshold(_ value: Double, label: String) -> some ChartContent {
    RuleMark(y: .value(label, value))
      .foregroundStyle(Palette.inkTertiary)
      .lineStyle(StrokeStyle(lineWidth: Spacing.receiptHairline, dash: [Spacing.space1, Spacing.space1]))
      .annotation(position: .top, alignment: .leading) {
        Text(label).font(Typography.footnote).foregroundStyle(Palette.inkSecondary)
      }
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
