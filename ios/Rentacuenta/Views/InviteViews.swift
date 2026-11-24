import RentacuentaCore
import SwiftUI

/// A tenant invites the landlord who doesn't use the app yet: celular, optional name, the unit,
/// the rent, the pay day and the start date, one question per screen. The last screen hands over
/// the invite link to share.
struct InviteLandlordView: View {
  @State private var vm: InviteLandlordViewModel
  @Environment(\.dismiss) private var dismiss

  init(session: SessionContext, ownPhone: String?) {
    _vm = State(initialValue: InviteLandlordViewModel(session: session, ownPhone: ownPhone))
  }

  var body: some View {
    QuestionSheet(isBusy: vm.isSaving) {
      if let created = vm.created {
        LinkReadyView(
          title: "Invitación lista",
          message: "Mándasela a tu arrendador. Cuando la acepte, tu renta aparece en Inicio y empieza tu historial. Vence el \(MXDate.short(MXDate.string(from: created.expiresAt))).",
          url: created.url, shareItem: InviteLandlordViewModel.shareText(url: created.url),
          identifier: "invite.ready")
      } else {
        flow
      }
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  private var flow: some View {
    @Bindable var vm = vm
    return QuestionFlow(steps: InviteLandlordViewModel.Step.allCases) { step, next in
      switch step {
      case .phone:
        QuestionStep(
          title: "¿Cuál es el celular de tu arrendador?",
          message: "Con este celular tu arrendador entra a la app y acepta tu invitación.",
          actionTitle: "Continuar", canContinue: vm.canContinue(.phone), identifier: "invite.phone.next",
          action: next
        ) { focus in
          TextField("Celular", text: $vm.phone.phoneFormatted(), prompt: Text("55 1234 5678"))
            .keyboardType(.numberPad)
            .textContentType(.telephoneNumber)
            .focused(focus)
            .accessibilityIdentifier("invite.phone")
        } footer: {
          FooterStack {
            ErrorText(message: vm.phoneHint, identifier: "invite.phoneHint")
            ErrorText(message: vm.footerError(for: .phone))
          }
        }
      case .name:
        QuestionStep(
          title: "¿Cómo se llama tu arrendador?", message: "Opcional.",
          actionTitle: "Continuar", canContinue: vm.canContinue(.name), identifier: "invite.name.next",
          action: next
        ) { focus in
          TextField("Nombre", text: $vm.landlordName, prompt: Text("Nombre y apellidos"))
            .textContentType(.name)
            .textInputAutocapitalization(.words)
            .autocorrectionDisabled()
            .focused(focus)
            .accessibilityIdentifier("invite.name")
        } footer: {
          ErrorText(message: vm.nameHint)
        }
      case .unit:
        QuestionStep(
          title: "¿Cómo se llama la propiedad?", message: "Por ejemplo, Depto 3 o Casa Coyoacán.",
          actionTitle: "Continuar", canContinue: vm.canContinue(.unit), identifier: "invite.unit.next",
          action: next
        ) { focus in
          TextField("Propiedad", text: $vm.unitLabel, prompt: Text("Nombre de la propiedad"))
            .autocorrectionDisabled()
            .focused(focus)
            .accessibilityIdentifier("invite.unit")
        } footer: {
          FooterStack {
            ErrorText(message: vm.unitHint)
            ErrorText(message: vm.footerError(for: .unit))
          }
        }
      case .rent:
        QuestionStep(
          title: "¿Cuánto pagas al mes?", message: "En pesos.",
          actionTitle: "Continuar", canContinue: vm.canContinue(.rent), identifier: "invite.rent.next",
          action: next
        ) { focus in
          HStack {
            Text("$").foregroundStyle(Palette.inkSecondary).accessibilityHidden(true)
            TextField("Renta mensual", text: $vm.rentText, prompt: Text("12500"))
              .keyboardType(.decimalPad)
              .focused(focus)
              .accessibilityIdentifier("invite.rent")
          }
        } footer: {
          FooterStack {
            if let rent = vm.rentCentavos {
              HelpText("Pagarás \(Money.short(centavos: rent)) cada mes.").accessibilityIdentifier("invite.rentPreview")
            }
            ErrorText(message: vm.rentHint, identifier: "invite.rentHint")
          }
        }
      case .dueDay:
        QuestionStep(
          title: "¿Qué día pagas?", message: "Tienes 3 días de tolerancia.",
          actionTitle: "Continuar", canContinue: vm.canContinue(.dueDay), identifier: "invite.dueDay.next",
          action: next
        ) { _ in
          Picker("Día de pago", selection: $vm.dueDay) {
            ForEach(1...31, id: \.self) { Text("Día \($0)").tag($0) }
          }
          .pickerStyle(.wheel)
          .labelsHidden()
          .accessibilityIdentifier("invite.dueDay")
        } footer: {
          HelpText(vm.firstChargeText).accessibilityIdentifier("invite.firstCharge")
        }
      case .startDate:
        QuestionStep(
          title: "¿Desde cuándo corre tu renta?", message: "Entre \(MXDate.short(vm.earliestStart)) y \(MXDate.short(vm.latestStart)).",
          actionTitle: "Crear invitación", isLoading: vm.isSaving,
          canContinue: vm.canContinue(.startDate), identifier: "invite.create", action: create
        ) { _ in
          DatePicker(
            "Fecha de inicio",
            selection: startBinding,
            in: (MXDate.pickerDate(from: vm.earliestStart) ?? .distantPast)...(MXDate.pickerDate(from: vm.latestStart) ?? .distantFuture),
            displayedComponents: .date
          )
          .labelsHidden()
          .accessibilityIdentifier("invite.startDate")
        } footer: {
          FooterStack {
            HelpText(vm.firstChargeText)
            ErrorText(message: vm.footerError(for: .startDate))
          }
        }
      }
    }
  }

  private var startBinding: Binding<Date> {
    Binding(
      get: { MXDate.pickerDate(from: vm.startDate) ?? Date() },
      set: { vm.startDate = MXDate.string(fromPicker: $0) })
  }

  private func create() {
    Task { _ = await vm.save() }
  }
}

/// The invites the tenant sent, newest first, with "Compartir enlace" and "Cancelar invitación" on
/// the pending ones.
struct SentInvitesView: View {
  @Environment(AppModel.self) private var model
  @State private var vm: SentInvitesViewModel
  @State private var revokeTarget: SentInvite?
  @State private var invitesLandlord = false
  private let session: SessionContext

  init(session: SessionContext) {
    self.session = session
    _vm = State(initialValue: SentInvitesViewModel(session: session))
  }

  var body: some View {
    content
      .canvasBackground()
      .navigationTitle("Invitaciones")
      .navigationBarTitleDisplayMode(.inline)
      .confirmationDialog("¿Cancelar esta invitación?", isPresented: revokeDialog, titleVisibility: .visible) {
        if let invite = revokeTarget {
          Button("Cancelar invitación", role: .destructive) {
            Task {
              _ = await vm.revoke(invite.id)
              revokeTarget = nil
            }
          }
          .accessibilityIdentifier("invites.revoke.confirm")
        }
        Button("No cancelar", role: .cancel) { revokeTarget = nil }
      } message: {
        Text("El enlace deja de funcionar y tu arrendador ya no podrá aceptarla.")
      }
      .sheet(isPresented: $invitesLandlord) {
        InviteLandlordView(session: session, ownPhone: model.me?.user.phone)
      }
      .task { vm.start() }
      .onDisappear { vm.stop() }
  }

  /// Dismissing the dialog any way (swipe, tap outside) clears the target.
  private var revokeDialog: Binding<Bool> {
    Binding(get: { revokeTarget != nil }, set: { if !$0 { revokeTarget = nil } })
  }

  @ViewBuilder private var content: some View {
    if let invites = vm.invites {
      if invites.isEmpty {
        EmptyState(
          title: "Todavía no has invitado a tu arrendador",
          message: "Invítalo con su celular y cuando acepte, pagas tu renta con CoDi.",
          identifier: "invites.empty"
        ) {
          ChoiceButton(
            icon: .userPlus, title: "Invitar a mi arrendador",
            detail: "Le mandas un enlace para que cobre tu renta con CoDi.", identifier: "invites.empty.invite"
          ) { invitesLandlord = true }
          if let message = vm.errorMessage { ErrorText(message: message).canvasBlock() }
        }
      } else {
        list(invites)
      }
    } else if let message = vm.errorMessage {
      LoadFailedState(message: message, identifier: "invites.retry") {
        vm.stop()
        vm.start()
      }
    } else {
      LoadingState()
    }
  }

  private func list(_ invites: [SentInvite]) -> some View {
    List {
      Section {
        ForEach(invites) { invite in
          row(invite)
        }
      }
      if let message = vm.errorMessage {
        Section { ErrorText(message: message).canvasBlock() }
      }
    }
    .canvasList()
  }

  private func row(_ invite: SentInvite) -> some View {
    VStack(alignment: .leading, spacing: Spacing.stackRegular) {
      StatusRow(
        title: invite.title,
        detail: "\(invite.detail) · \(Money.short(centavos: invite.rentCentavos))",
        status: invite.status.label, tone: invite.status.tone)
      if invite.status == .pending {
        HStack(spacing: Spacing.inlineGap) {
          ShareLink(item: InviteLandlordViewModel.shareText(url: invite.url)) { Text("Compartir enlace") }
            .buttonFont()
            .accessibilityIdentifier("invites.share")
          Button("Cancelar invitación", role: .destructive) { revokeTarget = invite }
            .destructiveButtonFont()
            .disabled(vm.revokingId != nil)
            .accessibilityIdentifier("invites.revoke")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("invites.row")
    .canvasRows()
  }
}
