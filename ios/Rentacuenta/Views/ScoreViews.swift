import RentacuentaCore
import SwiftUI

/// "Tu puntaje": the score, its four components and the months that count, with the way to share
/// it with a bank or a lender.
struct ScoreView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext
  @State private var vm: ScoreViewModel
  @State private var invites = false
  @State private var shares = false

  init(session: SessionContext) {
    self.session = session
    _vm = State(initialValue: ScoreViewModel(session: session))
  }

  var body: some View {
    content
      .navigationTitle("Tu puntaje")
      .background(Palette.canvas)
      .navigationDestination(isPresented: $shares) { ShareLinksView(session: session) }
      .sheet(isPresented: $invites) { InviteLandlordView(session: session, ownPhone: model.me?.user.phone) }
      .task { vm.start() }
      .onDisappear { vm.stop() }
  }

  @ViewBuilder private var content: some View {
    switch vm.content {
    case .loading:
      if let message = vm.errorMessage {
        LoadFailedState(message: message, identifier: "score.retry") {
          vm.stop()
          vm.start()
        }
      } else {
        LoadingState()
      }
    case .noRentals:
      EmptyState(
        title: "Todavía no tienes puntaje",
        message: "Se arma con las rentas que pagas con CoDi. Pídele a tu arrendador que te agregue con tu celular, o invítalo.",
        identifier: "score.empty"
      ) {
        ChoiceButton(
          icon: .userPlus, title: "Invitar a mi arrendador",
          detail: "Le mandas un enlace para que cobre tu renta con CoDi.", identifier: "score.invite"
        ) { invites = true }
      }
    case .noMonths:
      EmptyState(
        title: "Tu puntaje está en construcción",
        message: "Aparece cuando cuente tu primer mes: al pagar con CoDi, o cuando pasen los 3 días de tolerancia sin pago.",
        identifier: "score.building"
      ) {
        if let message = vm.errorMessage { ErrorText(message: message).canvasBlock() }
      }
    case .score:
      if let score = vm.score { scoreList(score) }
    }
  }

  private func scoreList(_ score: MyScore) -> some View {
    List {
      Section {
        ScoreSummary(score: score.scoreText ?? "", tier: score.tier, detail: score.monthsText).canvasBlock()
        Button { shares = true } label: {
          Text("Compartir con un banco o una financiera").foregroundStyle(Palette.onInk)
        }
        .primaryActionStyle()
        .accessibilityIdentifier("score.share")
        .canvasBlock()
      }
      Section {
        ForEach(score.components) { component in
          LedgerRow(
            name: component.label, detail: component.explanation, amount: component.pointsText, showsAvatar: false
          )
          .canvasRows()
        }
      } header: {
        SectionLabel("Cómo se calcula")
      }
      Section {
        ForEach(Array(score.months.enumerated()), id: \.offset) { _, month in
          LedgerRow(
            name: month.title, detail: month.statusText, amount: Money.short(centavos: month.amountCentavos),
            isLate: !month.onTime, isPaid: month.paid, showsAvatar: false
          )
          .canvasRows()
        }
      } header: {
        SectionLabel("Meses que cuentan")
      } footer: {
        HelpText(
          "Solo cuentan los pagos verificados con CoDi. Los meses que tu arrendador marca como pagados sin CoDi no suman ni restan."
        )
      }
      if let message = vm.errorMessage {
        Section { ErrorText(message: message).canvasBlock() }
      }
    }
    .canvasList()
  }
}

/// "Compartir con un banco o una financiera": the lender links, active first, and "Crear enlace".
struct ShareLinksView: View {
  let session: SessionContext
  @State private var vm: ShareLinksViewModel
  @State private var creates = false

  init(session: SessionContext) {
    self.session = session
    _vm = State(initialValue: ShareLinksViewModel(session: session))
  }

  var body: some View {
    List {
      Section {
        LeadingHeader(
          title: "Compartir con un banco o una financiera",
          message: "Crea un enlace para que vean tu puntaje y tus pagos verificados con CoDi. Dura 30 días y lo puedes desactivar cuando quieras."
        )
        .canvasBlock()
      }
      if vm.score != nil && !vm.hasHistory {
        Section { HelpText(Messages.noHistory).canvasBlock() }
      } else if vm.links?.isEmpty == true {
        Section { HelpText("Todavía no has creado enlaces.").accessibilityIdentifier("share.none").canvasBlock() }
      }
      if !vm.activeLinks.isEmpty {
        Section {
          ForEach(vm.activeLinks) { link in row(link) }
        } header: {
          SectionLabel("Activos")
        }
      }
      if !vm.pastLinks.isEmpty {
        Section {
          ForEach(vm.pastLinks) { link in row(link) }
        } header: {
          SectionLabel("Anteriores")
        }
      }
      if let message = vm.errorMessage {
        Section { ErrorText(message: message).canvasBlock() }
      }
    }
    .canvasList()
    .background(Palette.canvas)
    // The header names the screen; the title stays for VoiceOver and the back menu.
    .navigationTitle("Compartir con un banco o una financiera")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(removing: .title)
    .bottomAction {
      Button { creates = true } label: {
        Text("Crear enlace").foregroundStyle(Palette.onInk)
      }
      .primaryActionStyle()
      .disabled(!vm.hasHistory)
      .accessibilityIdentifier("share.create")
    }
    .sheet(isPresented: $creates) { NewShareLinkView(session: session) }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  private func row(_ link: ShareLinkItem) -> some View {
    NavigationLink {
      ShareLinkDetailView(vm: vm, linkId: link.id)
    } label: {
      StatusRow(title: link.title, detail: link.detail, badge: link.status.label, tone: link.status.tone)
    }
    .accessibilityIdentifier("share.row")
    .canvasRows()
  }
}

/// One lender link: its state and views, and while active, share, copy and "Desactivar enlace".
struct ShareLinkDetailView: View {
  let vm: ShareLinksViewModel
  let linkId: String
  @State private var confirmRevoke = false

  var body: some View {
    if let link = vm.link(id: linkId) {
      List {
        Section {
          LeadingHeader(title: link.title).canvasBlock()
          LinkText(url: link.url).canvasBlock()
        }
        Section {
          LabeledContent("Estado") { StatusBadge(text: link.status.label, tone: link.status.tone) }.canvasRows()
          LabeledContent("Creado", value: MXDate.dayAndTime(link.createdAt)).canvasRows()
          LabeledContent(
            link.status == .expired ? "Venció" : "Vence", value: MXDate.short(MXDate.string(from: link.expiresAt))
          )
          .canvasRows()
          if let revokedAt = link.revokedAt {
            LabeledContent("Desactivado", value: MXDate.dayAndTime(revokedAt)).canvasRows()
          }
          LabeledContent("Vistas", value: "\(link.viewCount)").canvasRows()
          if let lastViewedAt = link.lastViewedAt {
            LabeledContent("Última vista", value: MXDate.dayAndTime(lastViewedAt)).canvasRows()
          }
        } header: {
          SectionLabel("Detalles")
        }
        if link.status == .active {
          Section {
            ShareLink(item: link.url) { Text("Compartir enlace") }
              .buttonFont()
              .accessibilityIdentifier("share.detail.share")
              .canvasRows()
            CopyLinkButton(url: link.url, identifier: "share.detail.copy").buttonFont().canvasRows()
            Button("Desactivar enlace", role: .destructive) { confirmRevoke = true }
              .buttonFont()
              .disabled(vm.revokingId != nil)
              .accessibilityIdentifier("share.revoke")
              .canvasRows()
          } footer: {
            HelpText(
              "Quien tenga el enlace ve tu nombre, tu puntaje y tus pagos verificados con CoDi. No ve tu celular, tu dirección ni los datos de tu arrendador."
            )
          }
        }
        if let message = vm.errorMessage {
          Section { ErrorText(message: message).canvasBlock() }
        }
      }
      .canvasList()
      .background(Palette.canvas)
      .navigationTitle(link.title)
      .navigationBarTitleDisplayMode(.inline)
      .confirmationDialog("¿Desactivar este enlace?", isPresented: $confirmRevoke, titleVisibility: .visible) {
        Button("Desactivar enlace", role: .destructive) {
          Task { _ = await vm.revoke(linkId) }
        }
        .accessibilityIdentifier("share.revoke.confirm")
        Button("Cancelar", role: .cancel) {}
      } message: {
        Text("Quien lo tenga ya no podrá ver tu historial. No se puede volver a activar.")
      }
    } else {
      LoadingState()
    }
  }
}

/// A new lender link: an optional label, then the consent text with an explicit "Acepto", then the
/// link to share or copy.
struct NewShareLinkView: View {
  @State private var vm: NewShareLinkViewModel
  @Environment(\.dismiss) private var dismiss

  init(session: SessionContext) {
    _vm = State(initialValue: NewShareLinkViewModel(session: session))
  }

  var body: some View {
    QuestionSheet(isBusy: vm.isCreating) {
      if let created = vm.created {
        LinkReadyView(
          title: "Enlace listo",
          message: "Mándalo al banco o a la financiera. Vence el \(MXDate.short(MXDate.string(from: created.expiresAt))) y lo puedes desactivar cuando quieras.",
          url: created.url, shareItem: created.url, identifier: "share.ready")
      } else if let consent = vm.consent {
        flow(consent)
      } else if let message = vm.loadFailedMessage {
        LoadFailedState(message: message, identifier: "share.retry") {
          vm.stop()
          vm.start()
        }
        .toolbar { CloseButton { dismiss() } }
      } else {
        LoadingState()
          .toolbar { CloseButton { dismiss() } }
      }
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  private func flow(_ consent: ShareConsent) -> some View {
    @Bindable var vm = vm
    return QuestionFlow(steps: NewShareLinkViewModel.Step.allCases) { step, next in
      switch step {
      case .label:
        QuestionStep(
          title: "¿Con quién lo vas a compartir?",
          message: "Opcional. Solo tú ves este nombre, para reconocer el enlace.", actionTitle: "Continuar",
          canContinue: vm.canContinue(.label), identifier: "share.label.next", action: next
        ) { focus in
          TextField("Nombre", text: $vm.label, prompt: Text("Por ejemplo, Banco Azteca"))
            .autocorrectionDisabled()
            .focused(focus)
            .accessibilityIdentifier("share.label")
        } footer: {
          FooterStack {
            ErrorText(message: vm.labelHint, identifier: "share.labelHint")
            ErrorText(message: vm.footerError(for: .label))
          }
        }
      case .consent:
        QuestionStep(
          title: "¿Autorizas compartir tu historial?", actionTitle: "Crear enlace", isLoading: vm.isCreating,
          canContinue: vm.canContinue(.consent), identifier: "share.create.confirm", action: create
        ) { _ in
          Text(consent.text)
            .font(Typography.body)
            .accessibilityIdentifier("share.consentText")
          Toggle("Acepto", isOn: $vm.accepted)
            .font(Typography.headline)
            .accessibilityIdentifier("share.consent")
        } footer: {
          ErrorText(message: vm.footerError(for: .consent))
        }
      }
    }
  }

  private func create() {
    Task { _ = await vm.create() }
  }
}

/// The last screen of a flow that makes a link (lender link, invite): the link in full, "Compartir
/// enlace" and "Copiar enlace".
struct LinkReadyView: View {
  let title: String
  let message: String
  let url: String
  /// What the share sheet sends: the link, or a message that ends with it.
  let shareItem: String
  let identifier: String
  @Environment(\.closeSheet) private var closeSheet

  var body: some View {
    List {
      Section {
        LeadingHeader(title: title, message: message).canvasBlock()
      }
      Section {
        LinkText(url: url).canvasRows()
      }
    }
    .canvasList()
    .navigationTitle(title)
    .navigationBarTitleDisplayMode(.inline)
    .toolbar(removing: .title)
    .toolbar {
      if let closeSheet { CloseButton(identifier: "\(identifier).close", action: closeSheet) }
    }
    .bottomAction {
      VStack(spacing: Spacing.buttonStackGap) {
        ShareLink(item: shareItem) {
          Text("Compartir enlace").foregroundStyle(Palette.onInk)
        }
        .primaryActionStyle()
        .accessibilityIdentifier("\(identifier).share")
        CopyLinkButton(url: url, identifier: "\(identifier).copy").secondaryActionStyle()
      }
    }
    .accessibilityIdentifier(identifier)
  }
}
