import Foundation

public enum Messages {
  public static let generic = "Algo salió mal. Intenta de nuevo."
  public static let forgotPin = "Para cambiar tu PIN, contacta al equipo de rentacuenta."

  public static func forCode(_ code: String) -> String {
    switch code {
    case "NO_AUTORIZADO": return "Tu sesión terminó. Vuelve a entrar."
    case "NO_ENCONTRADO": return "No encontramos lo que buscas."
    case "DATOS_INVALIDOS": return "Revisa los datos e intenta de nuevo."
    case "TELEFONO_INVALIDO": return "El teléfono debe tener 10 dígitos."
    case "PIN_INVALIDO": return "El PIN debe tener 6 dígitos."
    case "TELEFONO_REGISTRADO": return "Ese teléfono ya tiene cuenta. Inicia sesión."
    case "CLABE_INVALIDA": return "La CLABE no es válida. Revisa los 18 dígitos."
    case "CUENTA_NO_VALIDA": return "Esa cuenta CLABE no se puede usar. Registra otra."
    case "INQUILINO_EXISTE": return "Ya tienes un inquilino con ese teléfono."
    case "UNIDAD_OCUPADA": return "Esa unidad ya tiene un contrato activo."
    default: return generic
    }
  }

  public static func forError(_ error: Error) -> String {
    guard let api = error as? APIError else { return generic }
    switch api {
    case .app(let code): return forCode(code)
    case .notConfigured: return "La app no tiene servidor configurado."
    case .server, .decoding: return generic
    }
  }

  public static func login(_ outcome: LoginOutcome, now: Date = Date()) -> String? {
    switch outcome {
    case .success: return nil
    case .wrongPin(let left):
      if left == 1 { return "PIN incorrecto. Te queda 1 intento antes de bloquear tu cuenta." }
      return "PIN incorrecto. Te quedan \(left) intentos."
    case .locked(let until): return "Tu cuenta está bloqueada por seguridad. Intenta de nuevo en \(waitText(until: until, now: now))."
    case .noAccount: return "No encontramos una cuenta con ese teléfono. Crea una cuenta."
    case .unknown: return generic
    }
  }

  /// Rounds up so a lock never reads "0 minutos".
  public static func waitText(until: Date, now: Date) -> String {
    let seconds = max(0, until.timeIntervalSince(now))
    let minutes = Int((seconds / 60).rounded(.up))
    if minutes <= 1 { return "1 minuto" }
    if minutes < 60 { return "\(minutes) minutos" }
    let hours = Int((Double(minutes) / 60).rounded(.up))
    return hours == 1 ? "1 hora" : "\(hours) horas"
  }
}
