import RentacuentaCore
import SwiftUI

/// The "Puntaje" tab, for everyone. With a score: the centered hero (the score on its gauge, the
/// tier as the verdict, the one next step), then how it changed as its own left-aligned section,
/// then three rows (what a bank sees, how it is calculated, the links) and "Compartir con un banco o
/// una financiera" pinned at the bottom. Before the first counted month, the same shape with
/// "En construcción" under an empty gauge; for someone who pays no rent, what the score is with the
/// sample as its picture. Every state keeps one rhythm: `heroSectionBreak` after the hero,
/// `rowsBreak` after the chart.
struct PuntajeView: View {
  @Environment(AppModel.self) private var model
  let session: SessionContext
  @State private var vm: ScoreViewModel
  @State private var invites = false
  @State private var creates = false
  /// The scores the gauges last drew this session, so the fill and count-up play once and then only
  /// on a change (see `ScoreHero`).
  @State private var shownScore: Double?
  @State private var shownSample: Double?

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
      firstMonth
    case .score:
      if let score = vm.score { scoreList(score) }
    }
  }

  // MARK: Someone who pays no rent

  private var explainer: some View {
    List {
      Section {
        VStack(spacing: Spacing.heroLeadGap) {
          ScreenHeader(
            title: "Tu renta puede ser tu historial",
            message: "Cada mes que pagas con CoDi suma a un puntaje de 0 a 100 que puedes compartir con un banco o una financiera.",
            titleFont: Typography.title
          )
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("score.explainer")
          if let sample = vm.sample {
            ScoreHero(
              eyebrow: "Ejemplo", score: sample.score, tier: sample.tier,
              footnote: "\(sample.tenantName) · \(sample.monthsCounted) meses verificados con CoDi",
              lastShown: $shownSample
            )
            .accessibilityIdentifier("score.sample")
          }
        }
        .canvasBlock(bottom: Spacing.heroSectionBreak)
      }
      Section {
        sampleReportRow
        calculationRow(components: [])
      }
      errorSection
    }
    .canvasList()
    .refreshable { restart() }
    .tabBottomAction {
      Button { invites = true } label: {
        Text("Pago una renta").foregroundStyle(Palette.onInk)
      }
      .primaryActionStyle()
      .accessibilityIdentifier("score.invite")
    }
  }

  // MARK: Rentals, no counted month yet

  private var firstMonth: some View {
    List {
      if let progress = vm.progress {
        Section {
          ScoreHero(
            score: nil, nextStep: vm.nextStepLine, progressText: progress.text,
            footnote: "Solo cuentan los pagos con CoDi", lastShown: $shownScore
          )
          .accessibilityIdentifier("score.building")
          .canvasBlock(bottom: Spacing.heroSectionBreak)
        }
      }
      Section {
        calculationRow(components: [])
        sampleReportRow
      }
      errorSection
    }
    .canvasList()
    .refreshable { restart() }
  }

  // MARK: With a score

  private func scoreList(_ score: MyScore) -> some View {
    List {
      Section {
        ScoreHero(
          score: score.score, tier: score.tier, nextStep: vm.nextStepLine, progressText: score.progress.text,
          footnote: score.verifiedText, lastShown: $shownScore
        )
        .accessibilityIdentifier("score.summary")
        .canvasBlock(bottom: Spacing.heroSectionBreak)
      }
      if score.showsChart {
        Section {
          ScoreTrendChart(points: score.chartPoints, summary: score.chartSummary)
            .canvasBlock(top: 0, bottom: Spacing.rowsBreak)
        }
      }
      Section {
        NavigationLink {
          if let report = vm.reportPreview(tenantName: model.me?.user.name ?? "") {
            ReportPreviewView(report: report)
          }
        } label: {
          Text("Lo que ve el banco")
        }
        .accessibilityIdentifier("score.preview")
        .canvasRows()
        calculationRow(components: score.components)
        if vm.showsLinksRow {
          NavigationLink {
            ShareLinksView(session: session)
          } label: {
            LabeledContent("Enlaces", value: vm.linksValue ?? "")
          }
          .accessibilityIdentifier("score.links")
          .canvasRows()
        }
      }
      errorSection
    }
    .canvasList()
    .refreshable { restart() }
    .tabBottomAction {
      Button { creates = true } label: {
        Text("Compartir con un banco o una financiera").foregroundStyle(Palette.onInk)
      }
      .primaryActionStyle()
      .disabled(!vm.canShare)
      .accessibilityIdentifier("score.share")
    }
  }

  // MARK: Rows

  /// "Cómo se calcula": the person's four components, or with none yet, what each is worth.
  private func calculationRow(components: [ScoreComponent]) -> some View {
    NavigationLink {
      ScoreCalculationView(components: components)
    } label: {
      Text("Cómo se calcula")
    }
    .accessibilityIdentifier("score.calculation")
    .canvasRows()
  }

  @ViewBuilder private var sampleReportRow: some View {
    if let sample = vm.sample {
      NavigationLink {
        ReportPreviewView(report: sample)
      } label: {
        Text("Lo que ve el banco")
      }
      .accessibilityIdentifier("score.sampleReport")
      .canvasRows()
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

/// "Cómo se calcula": the four components with their points, a thin bar and the explanation; before
/// there is a score, what each one is worth. The tiers in the footer.
struct ScoreCalculationView: View {
  let components: [ScoreComponent]

  var body: some View {
    List {
      Section {
        Text("Cuatro partes suman un puntaje de 0 a 100.")
          .font(Typography.body)
          .foregroundStyle(Palette.inkSecondary)
          .canvasBlock()
      }
      Section {
        if components.isEmpty {
          ForEach(ScoreExplainer.rows) { row in
            ScoreComponentRow(label: row.label, value: row.maxText, detail: row.detail).canvasRows()
          }
        } else {
          ForEach(components) { component in
            ScoreComponentRow(
              label: component.label, value: component.pointsText, fraction: component.fraction,
              detail: component.explanation
            )
            .canvasRows()
          }
        }
      } footer: {
        HelpText(ScoreExplainer.tiersText)
      }
    }
    .canvasList()
    .background(Palette.canvas)
    .navigationTitle("Cómo se calcula")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier("score.calculation.screen")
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
            ScoreComponentRow(
              label: component.label, value: component.pointsText, fraction: component.fraction,
              detail: component.explanation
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
