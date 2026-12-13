import Foundation

public enum Messages {
  public static let generic = "Algo salió mal. Intenta de nuevo."

  public static func forCode(_ code: String) -> String {
    switch code {
    case "NO_AUTORIZADO": return "Tu sesión terminó. Vuelve a iniciar sesión."
    case "NO_ENCONTRADO": return "No encontramos lo que buscas."
    case "DATOS_INVALIDOS": return "Revisa los datos e intenta de nuevo."
    case "TELEFONO_INVALIDO": return "El celular lleva 10 dígitos."
    case "TELEFONO_REGISTRADO": return "Ese celular ya tiene cuenta. Regresa al inicio para entrar."
    case "CODIGO_VENCIDO": return codeExpired
    case "DEMASIADOS_CODIGOS": return "Pediste demasiados códigos. Espera una hora e intenta de nuevo."
    case "SMS_NO_DISPONIBLE": return "Por ahora no podemos enviar SMS. Intenta más tarde."
    case "CLABE_INVALIDA": return "La CLABE no es válida. Revisa los 18 dígitos."
    case "CUENTA_NO_VALIDA": return "Esa CLABE no se puede usar. Agrega otra."
    case "CLABE_REPETIDA": return "Ya agregaste esta CLABE."
    case "CLABE_DE_PRUEBA": return "La CLABE de prueba solo acepta rentas de $0.01."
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
    case "NO_DECLARADO": return "Este mes no está marcado como pagado sin CoDi®."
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
  public static let tooManyAttempts = "Escribiste mal el código 5 veces. Pide uno nuevo."
  /// Invite codes don't arrive by SMS, so nothing here says one was sent.
  public static let inviteCodeExpired = "Toca \"Intentar de nuevo\" y escribe tu código."
  public static let inviteTooManyAttempts = "Fallaste 5 veces. Toca \"Intentar de nuevo\"."
  public static let codeResent = "Te mandamos un código nuevo."
  /// "Iniciar sesión" with a celular that has no account; the phone step then offers "Crear cuenta".
  public static let noAccount = "No hay una cuenta con este celular."
  /// On the name step, when the verified code is no longer good for creating the account.
  public static let signupExpired = "Pasó mucho tiempo desde el código. Regresa y pide uno nuevo."
  public static let sessionNotSaved =
    "No pudimos guardar tu sesión en este celular. La próxima vez que abras la app tendrás que volver a entrar."

  /// Under a rent field: why the amount can't be used; nil when it is fine or empty.
  public static func rentHint(_ text: String, max: Int) -> String? {
    guard !text.isEmpty else { return nil }
    guard let centavos = Money.parsePesos(text) else { return "Escribe la renta en pesos, por ejemplo 12500." }
    if centavos == 0 { return "La renta tiene que ser mayor a $0." }
    if centavos > max { return "La renta puede ser de hasta \(Money.short(centavos: max))." }
    return nil
  }
  /// Under the amount of "Nuevo cobro": why it can't be used; nil when it is fine or empty.
  public static func amountHint(_ text: String, max: Int) -> String? {
    guard !text.isEmpty else { return nil }
    guard let centavos = Money.parsePesos(text) else { return "Escribe el monto en pesos, por ejemplo 1500." }
    if centavos == 0 { return "El monto tiene que ser mayor a $0." }
    if centavos > max { return "El monto puede ser de hasta \(Money.short(centavos: max))." }
    return nil
  }
  public static let ownPhone = "Ese es tu celular. Escribe el de tu inquilino."
  public static let ownPhoneLandlord = "Ese es tu celular. Escribe el de tu arrendador."
  public static let noHistory =
    "Todavía no tienes meses en tu historial. Podrás compartirlo cuando pagues tu primera renta con CoDi®."
  public static let clabeValidation = "CoDi® valida tu CLABE en hasta 5 días hábiles."
  public static let clabeRejected = "CoDi® no aceptó esta CLABE."
  public static let codiUnavailable = "CoDi® no está disponible. Intenta de nuevo."

  /// Why an account can't be used, from its `failureCode`. Pey's own messages are never shown.
  public static func accountFailure(_ failure: BankAccountFailure?) -> String {
    switch failure {
    case .noAnswer?: return "No pudimos agregar esta CLABE. Agrégala de nuevo."
    case .testMode?: return "Esta CLABE se agregó en modo de prueba. Agrégala de nuevo."
    case .rejected?, nil: return clabeRejected
    }
  }

  /// Why a CoDi® request failed. Pey's own messages are never shown.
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
