import RentacuentaCore
import SwiftUI

struct CuentaView: View {
  @Environment(AppModel.self) private var model
  @Environment(\.dismiss) private var dismiss
  @State private var confirmLogout = false

  var body: some View {
    NavigationStack {
      ScreenContainer {
        if let user = model.me?.user {
          Card {
            Text(user.name).font(Typography.headline)
            Text(Phone.display(user.phone)).font(Typography.subheadline).foregroundStyle(.secondary)
          }
          .accessibilityElement(children: .combine)
        }
        FormField("¿Cómo quieres usar la app?", framed: false) {
          Picker("Modo", selection: modeBinding) {
            Text("Casero").tag(AppMode.landlord)
            Text("Inquilino").tag(AppMode.tenant)
          }
          .pickerStyle(.segmented)
          .accessibilityIdentifier("cuenta.mode")
        } footer: {
          FieldHelp("Como casero ves tus Cobros. Como inquilino ves Mi renta.")
        }
        Button("Cerrar sesión", role: .destructive) { confirmLogout = true }
          .buttonStyle(.secondary)
          .accessibilityIdentifier("cuenta.logout")
        Card {
          LabeledContent("Versión", value: Self.version)
            .font(Typography.body)
          if model.isDemo { FieldHelp("Modo demo: los datos se borran al cerrar la app.") }
        }
      }
      .navigationTitle("Cuenta")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("Listo") { dismiss() }.accessibilityIdentifier("cuenta.done")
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
      ScreenContainer {
        EmptyState(title: "Mi renta", message: "Muy pronto verás aquí tu renta, tus pagos y tu puntaje.")
          .accessibilityIdentifier("mirenta.placeholder")
      }
      .navigationTitle("Mi renta")
      .toolbar {
        ToolbarItem(placement: .topBarLeading) { CuentaToolbarButton() }
      }
    }
  }
}
