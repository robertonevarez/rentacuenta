import RentacuentaCore
import SwiftUI

/// The "Puntaje" tab, for everyone. With a score: the score, the next step, how it changed, sharing
/// with a bank or a lender, a preview of what they see, then how it is calculated and the months.
/// Before the first counted month, when the next rent is due; for someone who pays no rent, what the
/// score is and the sample report.
struct PuntajeView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext
  @State private var vm: ScoreViewModel
  @State private var invites = false
  @State private var creates = false

  init(session: SessionContext) {
    self.session = session
    _vm = State(initialValue: ScoreViewModel(session: session))
  }

  var body: some View {
    NavigationStack {
      content
        .navigationTitle("Puntaje")
        .background(Palette.canvas)
        .sheet(isPresented: $invites) { InviteLandlordView(session: session, ownPhone: model.me?.user.phone) }
        .sheet(isPresented: $creates) { NewShareLinkView(session: session) }
    }
    .task { vm.start() }
    .onDisappear { vm.stop() }
  }

  @ViewBuilder private var content: some View {
    switch vm.content {
    case .loading:
      if let message = vm.errorMessage {
        LoadFailedState(message: message, identifier: "score.retry") { restart() }
      } else {
        LoadingState()
      }
    case .noRentals:
      explainer
    case .noMonths:
      if let score = vm.score { firstMonth(score) }
    case .score:
      if let score = vm.score { scoreList(score) }
    }
  }

  // MARK: Someone who pays no rent

  private var explainer: some View {
    List {
      Section {
        LeadingHeader(
          title: "Tu renta puede ser tu historial",
          message: "Cada mes que pagas tu renta con CoDi suma a un puntaje de 0 a 100 que puedes compartir con un banco o una financiera."
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("score.explainer")
        .canvasBlock()
        Button { invites = true } label: {
          Text("Pago una renta").foregroundStyle(Palette.onInk)
        }
        .primaryActionStyle()
        .accessibilityIdentifier("score.invite")
        .canvasBlock()
      }
      howItWorks
      sampleSection
      errorSection
    }
    .canvasList()
    .refreshable { restart() }
  }

  // MARK: Rentals, no counted month yet

  private func firstMonth(_ score: MyScore) -> some View {
    List {
      Section {
        LeadingHeader(
          title: "Tu puntaje está en construcción", message: "Tu primer mes cuenta cuando pagues a tiempo con CoDi."
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("score.building")
        .canvasBlock()
      }
      if let due = vm.firstMonthDueText, let step = score.nextStep {
        Section {
          ScoreNextStepView(title: due, lines: [Money.short(centavos: step.amountCentavos)]).canvasBlock()
        } header: {
          SectionLabel("Tu próxima renta")
        }
      }
      howItWorks
      sampleSection
      errorSection
    }
    .canvasList()
    .refreshable { restart() }
  }

  /// The four components with their maximum points and the tiers, before there is a score.
  private var howItWorks: some View {
    Section {
      ForEach(ScoreExplainer.rows) { row in
        LedgerRow(name: row.label, detail: row.detail, amount: row.maxText, showsAvatar: false).canvasRows()
      }
    } header: {
      SectionLabel("Cómo se calcula")
    } footer: {
      HelpText(ScoreExplainer.tiersText)
    }
  }

  @ViewBuilder private var sampleSection: some View {
    if let sample = vm.sample {
      Section {
        ScoreSummary(
          title: "Ejemplo · \(sample.tenantName)", score: sample.scoreText, tier: sample.tier,
          detail: "\(sample.monthsCounted) meses verificados con CoDi"
        )
        .canvasBlock()
        NavigationLink {
          ReportPreviewView(report: sample)
        } label: {
          LedgerRow(
            name: "Ver lo que ve el banco", detail: "El reporte de ejemplo, como lo recibe un banco o una financiera.",
            amount: "", showsAvatar: false)
        }
        .accessibilityIdentifier("score.sampleReport")
        .canvasRows()
      } header: {
        SectionLabel("Ejemplo")
      }
    }
  }

  // MARK: With a score

  private func scoreList(_ score: MyScore) -> some View {
    List {
      Section {
        ScoreSummary(score: score.scoreText ?? "", tier: score.tier, detail: score.verifiedText).canvasBlock()
      }
      if let step = vm.nextStep {
        Section {
          ScoreNextStepView(title: step.title, lines: [step.tierChange, step.late].compactMap { $0 }).canvasBlock()
        } header: {
          SectionLabel("Cómo subir")
        }
      }
      if score.showsChart {
        Section {
          ScoreTrendChart(points: score.chartPoints, summary: score.chartSummary).canvasBlock()
        } header: {
          SectionLabel("Cómo ha cambiado")
        }
      }
      shareSection
      Section {
        NavigationLink {
          if let report = vm.reportPreview(tenantName: model.me?.user.name ?? "") {
            ReportPreviewView(report: report)
          }
        } label: {
          LedgerRow(
            name: "Ver lo que ve el banco", detail: "Una vista previa de tu reporte. No se comparte nada.", amount: "",
            showsAvatar: false)
        }
        .accessibilityIdentifier("score.preview")
        .canvasRows()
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
      errorSection
    }
    .canvasList()
    .refreshable { restart() }
  }

  /// The page's one primary action, then the links that work now; "Ver todos" opens every link.
  @ViewBuilder private var shareSection: some View {
    Section {
      Button { creates = true } label: {
        Text("Compartir con un banco o una financiera").foregroundStyle(Palette.onInk)
      }
      .primaryActionStyle()
      .disabled(!vm.canShare)
      .accessibilityIdentifier("score.share")
      .canvasBlock()
    }
    if !vm.activeLinks.isEmpty || vm.hasPastLinks {
      Section {
        ForEach(vm.activeLinks) { link in
          NavigationLink {
            ShareLinkDetailView(vm: vm.shares, linkId: link.id)
          } label: {
            StatusRow(title: link.title, detail: link.detail, badge: link.status.label, tone: link.status.tone)
          }
          .accessibilityIdentifier("score.link")
          .canvasRows()
        }
        if vm.hasPastLinks {
          NavigationLink {
            ShareLinksView(session: session)
          } label: {
            Text(vm.activeLinks.isEmpty ? "Ver enlaces anteriores" : "Ver todos").font(Typography.body)
          }
          .accessibilityIdentifier("score.links.all")
          .canvasRows()
        }
      } header: {
        SectionLabel(vm.activeLinks.isEmpty ? "Enlaces" : "Enlaces activos")
      }
    }
  }

  @ViewBuilder private var errorSection: some View {
    if let message = vm.errorMessage ?? vm.shares.errorMessage {
      Section { ErrorText(message: message).canvasBlock() }
    }
  }

  private func restart() {
    vm.stop()
    vm.start()
  }
}

/// The lender report as a bank or a lender will see it at `/r/<token>`, in the same formal "usted",
/// built on the phone: the person's own (from `score.mine` and the account name, nothing shared
/// until they make a link) or the sample (`reports.sample`).
struct ReportPreviewView: View {
  let report: LenderReport

  var body: some View {
    List {
      Section {
        HelpText(
          report.isSample
            ? "Este es un ejemplo con datos ficticios. Así ve un banco o una financiera el historial que un inquilino comparte desde rentacuenta."
            : "Vista previa. Así verá tu reporte un banco o una financiera cuando le mandes un enlace. No se comparte nada hasta que crees uno."
        )
        .accessibilityIdentifier("report.notice")
        .canvasBlock()
        ReportHeader(
          eyebrow: report.isSample ? "Reporte de ejemplo" : "Reporte de historial de renta", name: report.tenantName,
          badge: report.isSample ? "Datos de ejemplo" : report.verifiedNote,
          tone: report.isSample ? .neutral : .success
        )
        .canvasBlock()
        ScoreSummary(title: "Puntaje de renta", score: report.scoreText, tier: report.tier, detail: report.tierText)
          .canvasBlock()
      }
      Section {
        ForEach(report.stats) { stat in
          LabeledContent(stat.label, value: stat.value).canvasRows()
        }
      }
      if !report.components.isEmpty {
        Section {
          ForEach(report.components) { component in
            LedgerRow(
              name: component.label, detail: component.explanation, amount: component.pointsText, showsAvatar: false
            )
            .canvasRows()
          }
        } header: {
          SectionLabel("Cómo se forma el puntaje")
        }
      }
      Section {
        if report.months.isEmpty {
          HelpText("Todavía no hay meses verificados con CoDi.").canvasBlock()
        }
        ForEach(Array(report.months.enumerated()), id: \.offset) { _, month in
          let result = month.reportResult
          StatusRow(
            title: month.title, detail: "\(month.reportDetail) · \(Money.short(centavos: month.amountCentavos))",
            badge: result.label, tone: result.tone
          )
          .canvasRows()
        }
      } header: {
        SectionLabel("Pagos verificados")
      } footer: {
        if let period = report.periodText { HelpText(period) }
      }
      Section {
        VStack(alignment: .leading, spacing: Spacing.stackRegular) {
          ForEach(Self.meaning, id: \.self) { paragraph in
            Text(paragraph).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
          }
        }
        .canvasBlock()
      } header: {
        SectionLabel("Qué significa este reporte")
      } footer: {
        HelpText(report.generatedText)
      }
    }
    .canvasList()
    .background(Palette.canvas)
    .navigationTitle(report.isSample ? "Reporte de ejemplo" : "Lo que ve el banco")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier("report.preview")
  }

  /// The web report's "Qué significa este reporte", word for word.
  static let meaning = [
    "El puntaje de renta va de 0 a 100 y resume cuatro aspectos de los pagos: cuántos llegaron a tiempo, cuánto historial hay, la racha actual de pagos puntuales y los días de atraso. Un pago cuenta a tiempo si llegó a más tardar 3 días después de la fecha límite. 80 o más es Excelente y de 60 a 79 es Bueno; con menos de 60 puntos, o menos de 3 meses de historial, aparece En construcción.",
    "Cada mes de este reporte se pagó con CoDi, el sistema de cobros digitales de Banco de México: el banco confirmó el pago y rentacuenta registró esa confirmación. Los pagos que el arrendador registra a mano no aparecen ni cuentan.",
    "La persona compartió este reporte con su consentimiento. No incluye su celular, su dirección ni datos de su arrendador.",
    "Es un modelo de demostración. No es un puntaje de Buró de Crédito ni una calificación oficial.",
  ]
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
