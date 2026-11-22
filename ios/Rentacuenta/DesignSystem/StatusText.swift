import RentacuentaCore
import SwiftUI

/// A status as colored words, never a pill: `Typography.status` in the tone's text color. The word
/// always carries the meaning, not the color.
struct StatusText: View {
  let text: String
  let tone: StatusTone

  var body: some View {
    Self.text(text, tone: tone)
  }

  static func text(_ text: String, tone: StatusTone) -> Text {
    Text(text).font(Typography.status).foregroundStyle(tone.foreground)
  }
}

/// The status, then the detail, as one line of text that wraps: "Activo · Vence el 12 dic". Rows
/// stack it under their title instead of putting the status in a column of its own.
struct StatusLine: View {
  let status: String
  let tone: StatusTone
  var detail: String?

  var body: some View {
    let detailText = detail.map {
      Text(" · \($0)").font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
    }
    Text("\(StatusText.text(status, tone: tone))\(detailText ?? Text(""))")
      .fixedSize(horizontal: false, vertical: true)
  }
}
