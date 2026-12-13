import CoreImage
import CoreImage.CIFilterBuiltins
import RentacuentaCore
import SwiftUI

// The "Cobrar ahora" and "Pagar renta" sheets are the one centered screen of the signed-in app
// (docs/design-system.md, "Payment moment"): the header and the middle area sit on one centered
// column, like Apple Pay, instead of the left-aligned ledger.

/// The payment sheet's page: the header at the top, the phase's content centered in the room left
/// under it, scrolling only when Dynamic Type makes it taller than the screen. The header keeps its
/// place whatever the middle shows.
struct PaymentLayout<Header: View, Middle: View>: View {
  @ViewBuilder let header: () -> Header
  @ViewBuilder let middle: () -> Middle
  @State private var visibleHeight: CGFloat = 0

  var body: some View {
    ScrollView {
      VStack(spacing: Spacing.sectionGap) {
        header()
        Spacer(minLength: 0)
        middle()
        Spacer(minLength: 0)
      }
      .frame(maxWidth: .infinity)
      .scenePadding(.horizontal)
      .padding(.vertical, Spacing.sectionGap)
      // A nil height proposal (the scroll axis) is replaced by the ideal height, so the spacers can
      // fill the visible area; taller content still grows past it and scrolls.
      .frame(minHeight: visibleHeight, idealHeight: visibleHeight, alignment: .top)
    }
    .scrollBounceBehavior(.basedOnSize)
    .onScrollGeometryChange(for: CGFloat.self) { geometry in
      max(0, geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom)
    } action: { _, height in
      visibleHeight = height
    }
    .canvasBackground()
  }
}

/// The top of every payment phase: "Renta de noviembre · Depto 3", the amount (`hero`) and the other
/// person ("De Ana López", "Para Carlos Ramírez"), centered and read by VoiceOver as one sentence.
struct PaymentHeader: View {
  let context: String
  let amount: String
  let counterpart: String?
  let accessibilityText: String

  var body: some View {
    VStack(spacing: Spacing.stackTight) {
      Text(context)
        .font(Typography.subheadline)
        .foregroundStyle(Palette.inkSecondary)
      Text(amount)
        .serifFont(Typography.hero)
        .foregroundStyle(Palette.ink)
        .minimumScaleFactor(0.6)
        .lineLimit(1)
      if let counterpart {
        Text(counterpart)
          .font(Typography.body)
          .foregroundStyle(Palette.ink)
      }
    }
    .multilineTextAlignment(.center)
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(accessibilityText)
    .accessibilityAddTraits(.isHeader)
  }
}

/// The landlord's two ways to collect, under a section label: `ChoiceRow`s with a divider between.
struct PaymentChoices<Rows: View>: View {
  let label: String
  @ViewBuilder let rows: () -> Rows

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      SectionLabel(label)
      VStack(spacing: 0) {
        Group(subviews: rows()) { subviews in
          ForEach(subviews.indices, id: \.self) { index in
            if index > 0 { Divider().overlay(Palette.separator) }
            subviews[index]
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// One way to collect inside `PaymentChoices`.
struct PaymentChoice: View {
  let icon: IconName
  let title: String
  let detail: String
  let identifier: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      ChoiceRow(icon: icon, title: title, detail: detail)
        .padding(.vertical, Spacing.space3)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityIdentifier(identifier)
  }
}

/// The large mark above a phase's message: a quiet circle with the celular (or QR) gently pulsing
/// while the request waits, and an ink circle with a check that springs in once it is paid. Reduce
/// Motion drops the pulse and the spring.
struct PaymentMark: View {
  enum Kind: Equatable {
    case waiting(IconName)
    case paid
  }

  let kind: Kind
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ScaledMetric(relativeTo: .largeTitle) private var size = Spacing.paymentMarkSize
  @State private var appeared = false

  private var isPaid: Bool { kind == .paid }

  var body: some View {
    ZStack {
      Circle().fill(isPaid ? Palette.primary : Palette.fill)
      switch kind {
      case .paid:
        IconImage(.check, size: Spacing.paymentMarkIcon, relativeTo: .largeTitle)
      case .waiting(let icon):
        if reduceMotion {
          IconImage(icon, size: Spacing.paymentMarkIcon, relativeTo: .largeTitle)
        } else {
          IconImage(icon, size: Spacing.paymentMarkIcon, relativeTo: .largeTitle)
            .phaseAnimator([false, true]) { content, dimmed in
              content.opacity(dimmed ? 0.35 : 1)
            } animation: { _ in
              .easeInOut(duration: 1.2)
            }
        }
      }
    }
    .foregroundStyle(isPaid ? Palette.onPrimary : Palette.ink)
    .frame(width: size, height: size)
    .scaleEffect(isPaid && !appeared && !reduceMotion ? 0.5 : 1)
    .opacity(isPaid && !appeared ? 0 : 1)
    .onAppear {
      withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.4)) { appeared = true }
    }
    .accessibilityHidden(true)
  }
}

/// A phase's message, centered: a title ("Pagado" and "La solicitud venció." in the serif `title`,
/// "Esperando el pago…" in `headline`) and one quiet line under it.
struct PaymentMessage: View {
  let title: String
  var detail: String?
  var isSerif = false

  var body: some View {
    VStack(spacing: Spacing.stackTight) {
      if isSerif {
        Text(title).serifFont(Typography.title)
      } else {
        Text(title).font(Typography.headline)
      }
      if let detail {
        Text(detail)
          .font(Typography.subheadline)
          .foregroundStyle(Palette.inkSecondary)
      }
    }
    .foregroundStyle(Palette.ink)
    .multilineTextAlignment(.center)
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .combine)
  }
}

/// The lines under a waiting request: the countdown ("Vence en 9:42", tabular digits that roll as
/// they change) and a quiet reassurance.
struct PaymentWaitingNote: View {
  let countdown: String?
  let note: String

  var body: some View {
    VStack(spacing: Spacing.stackTight) {
      if let countdown {
        Text(countdown)
          .font(Typography.subheadline)
          .monospacedDigit()
          .foregroundStyle(Palette.ink)
          .contentTransition(.numericText(countsDown: true))
          .animation(.default, value: countdown)
      }
      Text(note)
        .font(Typography.footnote)
        .foregroundStyle(Palette.inkSecondary)
    }
    .multilineTextAlignment(.center)
    .fixedSize(horizontal: false, vertical: true)
    .frame(maxWidth: .infinity)
  }
}

/// A CoDi® QR code, drawn module for module so it stays crisp at any size: as wide as the column
/// allows, up to `qrCodeSize`. The code is always dark on white with its quiet zone baked into the
/// image: bank apps can't read it inverted, so it does not follow dark mode.
struct QRCodeImage: View {
  let payload: String
  @State private var image: CGImage?

  var body: some View {
    Group {
      if let image {
        Image(decorative: image, scale: 1)
          .interpolation(.none)
          .resizable()
          .scaledToFit()
      } else {
        Color.clear
      }
    }
    .aspectRatio(1, contentMode: .fit)
    .frame(maxWidth: Spacing.qrCodeSize)
    .frame(maxWidth: .infinity)
    .accessibilityElement()
    .accessibilityLabel("Código QR de CoDi®")
    .accessibilityIdentifier("payment.qr")
    .task(id: payload) { image = Self.render(payload) }
  }

  /// Modules of white margin around the code; QR readers need at least four.
  private static let quietZone: CGFloat = 4
  /// Pixels per module before SwiftUI scales the image (without interpolation) to its frame.
  private static let pixelsPerModule: CGFloat = 8

  static func render(_ payload: String) -> CGImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(payload.utf8)
    filter.correctionLevel = "M"
    guard let code = filter.outputImage else { return nil }
    let extent = code.extent.insetBy(dx: -quietZone, dy: -quietZone)
    let framed = code.composited(over: CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: extent))
    let scaled = framed.samplingNearest()
      .transformed(by: CGAffineTransform(scaleX: pixelsPerModule, y: pixelsPerModule))
    return CIContext().createCGImage(scaled, from: scaled.extent)
  }
}

/// Work in progress inside a sheet ("Enviando la solicitud…"), centered, in secondary ink.
struct ProgressLine: View {
  let text: String

  var body: some View {
    HStack(spacing: Spacing.inlineGap) {
      ProgressView()
      Text(text).font(Typography.body)
    }
    .foregroundStyle(Palette.inkSecondary)
    .frame(maxWidth: .infinity)
    .accessibilityElement(children: .combine)
  }
}
