import RentacuentaCore
import SwiftUI

/// Bank account alias over its status and masked CLABE ("Activa · CLABE •••• 1234"), and optionally
/// what the status means (an error line when CoDi® rejected it). Levels, no status column.
struct BankAccountRow: View {
  let account: BankAccount
  var showsExplanation = false

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.stackTight) {
      Text(account.alias).font(Typography.headline)
      StatusLine(
        status: account.status.label, tone: account.status.tone, detail: "CLABE \(CLABE.masked(account.clabe))")
      if showsExplanation {
        if account.status.isUsable {
          HelpText(account.explanation)
        } else {
          ErrorText(message: account.explanation)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .combine)
  }
}
