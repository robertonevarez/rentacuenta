import RentacuentaCore
import SwiftUI

/// One invite to collect a tenant's rent: who sent it, the terms, "Aceptar" with the CLABE the
/// rent goes to, and "Rechazar". Once accepted, `onAccepted` gets the new rental to open.
struct ReceivedInviteView: View {
  @Environment(AppModel.self) private var model
  @State private var vm: ReceivedInviteViewModel
  @State private var confirmDecline = false
  @State private var addsClabe = false
  @State private var accountPicks = 0
  @Environment(\.dismiss) private var dismiss
  private let session: SessionContext
  private let onAccepted: (RentalRoute) -> Void

  init(session: SessionContext, inviteId: String, onAccepted: @escaping (RentalRoute) -> Void) {
    self.session = session
    self.onAccepted = onAccepted
    _vm = State(initialValue: ReceivedInviteViewModel(session: session, inviteId: inviteId))
  }

  var body: some View {
    Group {
      if let invite = vm.invite {
        detail(invite)
      } else if vm.isGone {
        EmptyState(
          title: "Esta invitación ya no está disponible",
          message: "Quizá la cancelaron o ya venció.",
          identifier: "invite.gone"
        ) {
          ChoiceButton(
            icon: .house, title: "Volver a Inicio", detail: "Regresa a tu pantalla de inicio.",
            identifier: "invite.gone.back"
          ) { dismiss() }
        }
      } else if let message = vm.loadFailedMessage {
        LoadFailedState(message: message, identifier: "invite.retry") {
          vm.stop()
          vm.start()
        }
      } else {
        LoadingState()
      }
    }
    .navigationTitle("Invitación")
    .navigationBarTitleDisplayMode(.inline)
    .canvasBackground()
    .sheet(isPresented: $addsClabe) {
      AddClabeView(session: session, holderName: model.me?.user.name ?? "")
    }
    // Accepting starts collecting this rent: the money haptic, as the sheet closes on the new rental.
    .haptic(trigger: vm.acceptedLeaseId) { old, new in old == nil && new != nil ? .money : nil }
    .submitHaptics(vm.outcomes, confirms: false)
    .onChange(of: vm.acceptedLeaseId) { _, leaseId in
      guard let leaseId else { return }
      onAccepted(
        RentalRoute(leaseId: leaseId, title: vm.invite?.fromName ?? "", subtitle: vm.invite?.unitLabel ?? ""))
    }
    .onChange(of: vm.didDecline) { _, declined in
      if declined { dismiss() }
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  private func detail(_ invite: ReceivedInvite) -> some View {
    List {
      Section {
        LeadingHeader(
          title: "\(invite.fromName) te invita a cobrar su renta",
          message: "Al aceptar se crea la renta y tu inquilino puede pagarte con CoDi®.")
        .canvasBlock()
      }
      CanvasSection("La renta") {
        if !invite.fromPhone.isEmpty {
          LabeledContent("Celular", value: Phone.display(invite.fromPhone))
            .accessibilityIdentifier("invite.fromPhone")
            .canvasRows()
        }
        LabeledContent("Propiedad", value: invite.unitLabel).canvasRows()
        LabeledContent("Renta", value: Money.short(centavos: invite.rentCentavos)).canvasRows()
        LabeledContent("Día de pago", value: "Día \(invite.dueDay)").canvasRows()
        LabeledContent("Empieza", value: vm.startText).canvasRows()
      }
      accountSection
      Section {
        Button("Rechazar", role: .destructive) { confirmDecline = true }
          .destructiveButtonFont()
          .disabled(vm.isBusy)
          .accessibilityIdentifier("invite.decline")
          .canvasRows()
      }
      if let message = vm.otherErrorMessage {
        Section { ErrorText(message: message).canvasBlock() }
      }
    }
    .canvasList()
    .haptic(.selection, trigger: accountPicks)
    .alert("¿Rechazar esta invitación?", isPresented: $confirmDecline) {
      Button("Rechazar", role: .destructive) {
        Task { _ = await vm.decline() }
      }
      .accessibilityIdentifier("invite.decline.confirm")
      Button("Cancelar", role: .cancel) {}
    } message: {
      Text("\(invite.fromName) verá que la rechazaste y tendrá que mandarte otra.")
    }
    .bottomAction {
      if !vm.needsAccount {
        Button { Task { _ = await vm.accept() } } label: {
          PrimaryButtonLabel(title: "Aceptar", isLoading: vm.isAccepting)
        }
        .primaryActionStyle()
        .disabled(!vm.canAccept)
        .accessibilityIdentifier("invite.accept")
      }
    }
  }

  @ViewBuilder private var accountSection: some View {
    CanvasSection("Cuenta para cobrar") {
      ForEach(vm.usableAccounts) { account in
        Button {
          guard vm.bankAccountId != account.id else { return }
          vm.bankAccountId = account.id
          accountPicks += 1
        } label: {
          HStack(spacing: Spacing.inlineGap) {
            BankAccountRow(account: account)
            if vm.bankAccountId == account.id {
              IconImage(.check, size: Spacing.iconSmall)
                .foregroundStyle(Palette.ink)
            }
          }
        }
        .accessibilityAddTraits(vm.bankAccountId == account.id ? .isSelected : [])
        .accessibilityIdentifier("invite.account")
        .canvasRows()
      }
      if vm.needsAccount {
        Button("Agregar CLABE") { addsClabe = true }
          .buttonFont()
          .accessibilityIdentifier("invite.addClabe")
          .canvasRows()
      }
    } footer: {
      if vm.needsAccount {
        HelpText("Para aceptar, agrega la CLABE donde quieres recibir la renta.")
      } else if let message = vm.accountErrorMessage {
        ErrorText(message: message, identifier: "invite.accountError")
      }
    }
  }
}
