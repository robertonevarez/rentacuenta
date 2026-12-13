import QuickLook
import RentacuentaCore
import SwiftUI

/// Where a landlord's charge row leads: the charge's month and unit, so the detail shows them
/// before it loads.
struct ChargeRoute: Hashable {
  let chargeId: String
  var title = ""
  var subtitle = ""
}

/// One month of rent or one extra, for its landlord: amount and status, the CoDi® request or receipt,
/// the "Pagado sin CoDi®" declaration (make it, see it, undo it) and, for an unpaid extra, "Eliminar
/// cobro".
struct ChargeDetailView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var vm: ChargeDetailViewModel
  @State private var declares = false
  @State private var confirmUndo = false
  @State private var confirmDelete = false
  @State private var paymentTarget: PaymentTarget?
  @State private var receiptURL: URL?
  private let session: SessionContext
  private let route: ChargeRoute

  init(session: SessionContext, route: ChargeRoute) {
    self.session = session
    self.route = route
    _vm = State(initialValue: ChargeDetailViewModel(session: session, chargeId: route.chargeId))
  }

  private var titles: (title: String, subtitle: String) {
    if let row = vm.row {
      return (row.title, "\(row.tenantName) · \(row.unitLabel)")
    }
    return (route.title, route.subtitle)
  }

  var body: some View {
    Group {
      if vm.detail != nil {
        content
      } else if let message = vm.errorMessage {
        LoadFailedState(message: message, identifier: "charge.retry") {
          vm.stop()
          vm.start()
        }
      } else {
        LoadingState()
      }
    }
    .navigationTitle(titles.title)
    .navigationSubtitle(titles.subtitle)
    .canvasBackground()
    .sheet(isPresented: $declares) {
      DeclarePaymentView(vm: vm)
    }
    .sheet(item: $paymentTarget) { target in
      PaymentSheet(session: session, role: .collect, target: target, fakePey: model.me?.fakePey ?? false)
    }
    .quickLookPreview($receiptURL)
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  private var content: some View {
    List {
      Section {
        RentDueSummary(
          title: vm.isExtra ? (vm.title ?? "") : "Renta",
          amountCentavos: vm.row?.amountCentavos ?? 0,
          status: vm.statusText,
          detail: vm.dueLine,
          isLate: vm.row?.status == .late,
          isPaid: vm.detail?.isPaid ?? false,
          identifier: "charge.summary"
        )
        .canvasBlock()
        if let note = vm.leaseEndedNote {
          HelpText(note).accessibilityIdentifier("charge.leaseEnded").canvasBlock()
        }
      }
      if let declaration = vm.detail?.declared {
        declarationSection(declaration)
      } else if vm.isPaidWithCoDi {
        Section {
          Button { showReceipt() } label: {
            LedgerRow(
              name: "Recibo", detail: vm.receiptLoading ? "Preparando recibo…" : "Comprobante del pago con CoDi®",
              amount: "", showsAvatar: false)
          }
          .accessibilityHint("Abre el recibo")
          .accessibilityIdentifier("charge.receipt")
          .canvasRows()
        }
      }
      actionSection
      if let message = vm.errorMessage {
        Section { ErrorText(message: message).canvasBlock() }
      }
    }
    .canvasList()
    // Pushed inside a tab, so the tab bar stays under the button.
    .tabBottomAction {
      if vm.canCollect, let target = vm.paymentTarget {
        Button { paymentTarget = target } label: {
          Text("Cobrar ahora").foregroundStyle(Palette.onPrimary)
        }
        .primaryActionStyle()
        .accessibilityIdentifier("charge.collect")
      }
    }
  }

  private func declarationSection(_ declaration: Declaration) -> some View {
    CanvasSection("Pagado · sin CoDi®") {
      LabeledContent("Fecha de pago", value: MXDate.long(declaration.paidDate)).canvasRows()
      LabeledContent("Método", value: declaration.method.label).canvasRows()
      if let note = declaration.note, !note.isEmpty {
        LabeledContent("Nota", value: note).canvasRows()
      }
      LabeledContent("Marcado", value: MXDate.dayAndTime(declaration.declaredAt)).canvasRows()
      Button("Deshacer", role: .destructive) { confirmUndo = true }
        .destructiveButtonFont()
        .disabled(vm.isUndoing)
        .accessibilityIdentifier("charge.undo")
        .canvasRows()
    } footer: {
      HelpText(
        vm.isExtra
          ? "Si fue un error, deshazlo."
          : "Este mes no cuenta para el puntaje de tu inquilino. Si fue un error, deshazlo.")
    }
    .alert("¿Deshacer el pago sin CoDi®?", isPresented: $confirmUndo) {
      Button("Deshacer", role: .destructive) {
        Task { _ = await vm.undo() }
      }
      .accessibilityIdentifier("charge.undo.confirm")
      Button("Cancelar", role: .cancel) {}
    } message: {
      Text(vm.isExtra ? "El cobro vuelve a estar pendiente de pago." : "El mes vuelve a estar pendiente de pago.")
    }
  }

  @ViewBuilder private var actionSection: some View {
    if vm.canDeclare || vm.hasOpenRequest || vm.canDelete {
      CanvasSection {
        if vm.canDeclare {
          Button {
            vm.resetDeclaration()
            declares = true
          } label: {
            Text("Marcar como pagado sin CoDi®")
          }
          .buttonFont()
          .accessibilityIdentifier("charge.declare")
          .canvasRows()
        }
        if vm.hasOpenRequest, !vm.detail!.isPaid {
          HelpText(
            vm.isExtra
              ? "Hay una solicitud de CoDi® en camino. Podrás marcar el pago sin CoDi® o eliminar el cobro cuando venza."
              : "Hay una solicitud de CoDi® en camino. Podrás marcar el pago sin CoDi® cuando venza."
          )
          .accessibilityIdentifier("charge.openRequest")
          .canvasBlock()
        }
        if vm.canDelete {
          Button("Eliminar cobro", role: .destructive) { confirmDelete = true }
            .destructiveButtonFont()
            .disabled(vm.isDeleting)
            .accessibilityIdentifier("charge.delete")
            .canvasRows()
        }
      } footer: {
        if vm.canDeclare {
          HelpText("Úsalo cuando tu inquilino te pagó en efectivo o por transferencia, fuera de CoDi®.")
        }
      }
      .alert("¿Eliminar este cobro?", isPresented: $confirmDelete) {
        Button("Eliminar cobro", role: .destructive) {
          Task { if await vm.delete() { dismiss() } }
        }
        .accessibilityIdentifier("charge.delete.confirm")
        Button("Cancelar", role: .cancel) {}
      } message: {
        Text("Tu inquilino ya no lo verá ni podrá pagarlo.")
      }
    }
  }

  private func showReceipt() {
    Task {
      guard let receipt = await vm.receipt() else { return }
      receiptURL = try? ReceiptPDF.write(receipt)
    }
  }
}

/// "Marcar como pagado sin CoDi®": the date, the method and an optional note, one question per screen.
struct DeclarePaymentView: View {
  @Bindable var vm: ChargeDetailViewModel
  @State private var methodPicks = 0
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    QuestionSheet(isBusy: vm.isDeclaring) {
      QuestionFlow(steps: ChargeDetailViewModel.DeclareStep.allCases) { step, next in
        switch step {
        case .date:
          QuestionStep(
            title: "¿Qué día te pagó?", actionTitle: "Continuar",
            canContinue: vm.canContinue(.date), identifier: "declare.date.next", action: next
          ) { _ in
            DatePicker(
              "Fecha de pago",
              selection: dateBinding,
              in: (MXDate.pickerDate(from: vm.earliestPaidDate) ?? .distantPast)...(MXDate.pickerDate(from: vm.today) ?? Date()),
              displayedComponents: .date
            )
            .labelsHidden()
            .accessibilityIdentifier("declare.date")
          }
        case .method:
          QuestionStep(
            title: "¿Cómo te pagó?", actionTitle: "Continuar",
            canContinue: vm.canContinue(.method), identifier: "declare.method.next", action: next
          ) { _ in
            Picker("Método", selection: $vm.method.onPick { methodPicks += 1 }) {
              ForEach(DeclaredMethod.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            .accessibilityIdentifier("declare.method")
          }
          .haptic(.selection, trigger: methodPicks)
        case .note:
          QuestionStep(
            title: "¿Quieres dejar una nota?", message: "Opcional. Solo tú la ves.",
            actionTitle: "Guardar", isLoading: vm.isDeclaring,
            canContinue: vm.canContinue(.note), identifier: "declare.save", action: save
          ) { focus in
            TextField("Nota", text: $vm.note, prompt: Text("Por ejemplo, Me pagó en la oficina"), axis: .vertical)
              .autocorrectionDisabled()
              .focused(focus)
              .accessibilityIdentifier("declare.note")
          } footer: {
            FooterStack {
              ErrorText(message: vm.noteHint, identifier: "declare.noteHint")
              ErrorText(message: vm.declareFooterError(for: .note))
            }
          }
        }
      }
    }
    // The confirm plays here, not as Cobros or the rental sees the charge turn paid: a payment marked
    // without CoDi® never plays the money haptic.
    .submitHaptics(vm.declareOutcomes)
    .onChange(of: vm.detail?.isDeclared == true) { _, declared in
      if declared { dismiss() }
    }
  }

  private var dateBinding: Binding<Date> {
    Binding(
      get: { MXDate.pickerDate(from: vm.paidDate) ?? Date() },
      set: { vm.paidDate = MXDate.string(fromPicker: $0) })
  }

  private func save() {
    Task { if await vm.declare() { dismiss() } }
  }
}

/// "Editar inquilino": name and celular, from the rental's "Detalles".
struct EditTenantView: View {
  @State private var vm: EditTenantViewModel
  @Environment(\.dismiss) private var dismiss

  init(session: SessionContext, lease: LeaseItem, ownPhone: String?) {
    _vm = State(
      initialValue: EditTenantViewModel(
        session: session, tenantId: lease.tenantId, name: lease.tenantName, phone: lease.tenantPhone,
        ownPhone: ownPhone))
  }

  var body: some View {
    @Bindable var vm = vm
    QuestionSheet(isBusy: vm.isSaving) {
      QuestionFlow(steps: EditTenantViewModel.Step.allCases) { step, next in
        switch step {
        case .name:
          QuestionStep(
            title: "¿Cómo se llama tu inquilino?", actionTitle: "Continuar",
            canContinue: vm.canContinue(.name), identifier: "editTenant.name.next", action: next
          ) { focus in
            TextField("Nombre", text: $vm.name, prompt: Text("Nombre y apellidos"))
              .textContentType(.name)
              .textInputAutocapitalization(.words)
              .autocorrectionDisabled()
              .focused(focus)
              .accessibilityIdentifier("editTenant.name")
          } footer: {
            FooterStack {
              ErrorText(message: vm.nameHint)
              ErrorText(message: vm.footerError(for: .name))
            }
          }
        case .phone:
          QuestionStep(
            title: "¿Cuál es su celular?", actionTitle: "Guardar",
            isLoading: vm.isSaving, canContinue: vm.canContinue(.phone), identifier: "editTenant.save", action: save
          ) { focus in
            TextField("Celular", text: $vm.phone.phoneFormatted(), prompt: Text("55 1234 5678"))
              .keyboardType(.numberPad)
              .textContentType(.telephoneNumber)
              .focused(focus)
              .accessibilityIdentifier("editTenant.phone")
          } footer: {
            FooterStack {
              ErrorText(message: vm.phoneHint, identifier: "editTenant.phoneHint")
              if let note = vm.phoneChangeNote {
                HelpText(note).accessibilityIdentifier("editTenant.phoneNote")
              }
              ErrorText(message: vm.footerError(for: .phone))
            }
          }
        }
      }
    }
    .submitHaptics(vm.outcomes)
  }

  private func save() {
    Task { if await vm.save() { dismiss() } }
  }
}
