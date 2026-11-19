import Foundation

public enum Messages {
  public static let generic = "Algo salió mal. Intenta de nuevo."

  public static func forCode(_ code: String) -> String {
    switch code {
    case "NO_AUTORIZADO": return "Tu sesión terminó. Vuelve a entrar."
    case "NO_ENCONTRADO": return "No encontramos lo que buscas."
    case "DATOS_INVALIDOS": return "Revisa los datos e intenta de nuevo."
    case "TELEFONO_INVALIDO": return "El celular lleva 10 dígitos."
    case "TELEFONO_REGISTRADO": return "Ese celular ya tiene cuenta. Regresa al inicio para entrar."
    case "CODIGO_VENCIDO": return codeExpired
    case "DEMASIADOS_CODIGOS": return "Pediste demasiados códigos. Espera una hora e intenta de nuevo."
    case "SMS_NO_DISPONIBLE": return "Por ahora no podemos enviar SMS. Intenta más tarde."
    case "CLABE_INVALIDA": return "La CLABE no es válida. Revisa los 18 dígitos."
    case "CUENTA_NO_VALIDA": return "Esa cuenta CLABE no se puede usar. Registra otra."
    case "INQUILINO_EXISTE": return "Ya tienes un inquilino con ese celular."
    case "UNIDAD_OCUPADA": return "Esa propiedad ya tiene un contrato activo."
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

  public static let codeExpired = "El código venció. Pide uno nuevo."

  public static func verify(_ outcome: VerifyOutcome) -> String? {
    switch outcome {
    case .signedIn, .needsName: return nil
    case .wrongCode(let left):
      if left == 1 { return "Código incorrecto. Te queda 1 intento." }
      return "Código incorrecto. Te quedan \(left) intentos."
    case .expired: return codeExpired
    case .unknown: return generic
    }
  }
}
