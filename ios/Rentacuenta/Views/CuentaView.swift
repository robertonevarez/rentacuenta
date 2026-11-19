import RentacuentaCore
import SwiftUI

struct CuentaView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var confirmLogout = false

  var body: some View {
    NavigationStack {
      List {
        if let user = model.me?.user {
          Section {
            VStack(alignment: .leading, spacing: Spacing.stackTight) {
              Text(user.name).font(Typography.headline)
              Text(Phone.display(user.phone)).font(Typography.subheadline).foregroundStyle(Palette.inkSecondary)
            }
            .accessibilityElement(children: .combine)
          }
          .warmRows()
        }
        Section {
          Picker("Modo", selection: modeBinding) {
            Text("Casero").tag(AppMode.landlord)
            Text("Inquilino").tag(AppMode.tenant)
          }
          .pickerStyle(.segmented)
          .accessibilityIdentifier("cuenta.mode")
        } header: {
          Text("¿Cómo quieres usar la app?")
        } footer: {
          Text("Como casero ves tus Cobros. Como inquilino ves Mi renta.")
        }
        .warmRows()
        Section {
          Button("Cerrar sesión", role: .destructive) { confirmLogout = true }
            .accessibilityIdentifier("cuenta.logout")
        }
        .warmRows()
        Section {
          LabeledContent("Versión", value: Self.version)
        } footer: {
          if model.isDemo { Text("Modo demo: los datos se borran al cerrar la app.") }
        }
        .warmRows()
      }
      .listStyle(.insetGrouped)
      .warmGroupedBackground()
      .navigationTitle("Cuenta")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button(role: .close) { dismiss() }.accessibilityIdentifier("cuenta.done")
        }
      }
      .confirmationDialog("¿Cerrar sesión?", isPresented: $confirmLogout, titleVisibility: .visible) {
        Button("Cerrar sesión", role: .destructive) {
          dismiss()
          Task { await model.logOut() }
        }
        .accessibilityIdentifier("cuenta.logout.confirm")
        Button("Cancelar", role: .cancel) {}
      }
    }
    .tint(Palette.ink)
    .presentationDetents([.medium, .large])
  }

  private var modeBinding: Binding<AppMode> {
    Binding(
      get: { model.mode },
      set: { newMode in
        guard newMode != model.mode else { return }
        dismiss()
        Task { await model.switchMode(to: newMode) }
      })
  }

  private static var version: String {
    let info = Bundle.main.infoDictionary
    let short = info?["CFBundleShortVersionString"] as? String ?? "?"
    let build = info?["CFBundleVersion"] as? String ?? "?"
    return "\(short) (\(build))"
  }
}

struct MiRentaView: View {
  var body: some View {
    NavigationStack {
      ContentUnavailableView {
        Label("Mi renta", systemImage: "house")
          .font(Typography.title)
      } description: {
        Text("Muy pronto verás aquí tu renta, tus pagos y tu puntaje.")
      }
      .accessibilityElement(children: .combine)
      .accessibilityIdentifier("mirenta.placeholder")
      .navigationTitle("Mi renta")
      .warmBackground()
      .toolbar {
        ToolbarItem(placement: .topBarLeading) { CuentaToolbarButton() }
      }
    }
  }
}
