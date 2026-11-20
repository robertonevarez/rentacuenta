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
    case "CUENTA_NO_VALIDA": return "Esa CLABE no se puede usar. Agrega otra."
    case "INQUILINO_EXISTE": return "Ya tienes un inquilino con ese celular."
    case "TELEFONO_PROPIO": return ownPhone
    case "UNIDAD_OCUPADA": return "Esa propiedad ya tiene una renta activa."
    case "YA_PAGADO": return "Esta renta ya está pagada."
    case "SOLICITUD_PENDIENTE": return "Ya hay una solicitud en camino. Espera a que venza."
    case "CELULAR_NO_PERMITIDO": return "Por ahora solo se puede cobrar a celulares de prueba."
    case "MONTO_NO_PERMITIDO": return "Por ahora solo se pueden cobrar montos de prueba."
    case "RENTA_TERMINADA": return "Esta renta ya terminó."
    case "CONSENTIMIENTO_REQUERIDO": return "Para crear el enlace, acepta la autorización."
    case "SIN_HISTORIAL": return noHistory
    case "NO_DECLARADO": return "Este mes no está marcado como pagado sin CoDi."
    case "INVITACION_NO_DISPONIBLE": return "Esta invitación ya no está disponible."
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
  public static let ownPhone = "Ese es tu celular. Escribe el de tu inquilino."
  public static let ownPhoneLandlord = "Ese es tu celular. Escribe el de tu arrendador."
  public static let noHistory =
    "Todavía no tienes meses en tu historial. Podrás compartirlo cuando pagues tu primera renta con CoDi."
  public static let clabeValidation = "CoDi valida tu CLABE en hasta 5 días hábiles."
  public static let clabeRejected = "CoDi no aceptó esta CLABE."
  public static let codiUnavailable = "CoDi no está disponible. Intenta de nuevo."

  /// Why a CoDi request failed. Pey's own messages are never shown.
  public static func attemptFailure(_ failureCode: String?) -> String {
    failureCode == "GUARD_ACCOUNT_NOT_ACTIVE" ? clabeRejected : codiUnavailable
  }

  /// Under a celular field while it is incomplete or impossible; nil when it is fine or empty.
  public static func phoneHint(for phone: String) -> String? {
    guard !phone.isEmpty, !Phone.isValid(phone) else { return nil }
    if phone.count == Phone.length { return "Los números de México no empiezan con 0 ni 1." }
    return "El celular lleva 10 dígitos. Llevas \(phone.count)."
  }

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
