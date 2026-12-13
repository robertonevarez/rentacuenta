<?php
/**
 * Pure helpers. They use no WordPress functions except the translation function, so they can be
 * unit-tested without WordPress (tests/test-helpers.php defines a stub for it).
 *
 * Every rule here mirrors convex/lib/validation.ts and convex/lib/time.ts of the RentaCuenta backend.
 *
 * @package RentaCuenta
 */

defined( 'ABSPATH' ) || exit;

/**
 * CLABE check digit for the first 17 digits (weights 3, 7, 1).
 *
 * @param string $first17 First 17 digits.
 * @return int
 */
function rentacuenta_clabe_check_digit( $first17 ) {
	$weights = array( 3, 7, 1 );
	$sum     = 0;
	for ( $i = 0; $i < 17; $i++ ) {
		$sum += ( (int) $first17[ $i ] * $weights[ $i % 3 ] ) % 10;
	}
	return ( 10 - ( $sum % 10 ) ) % 10;
}

/**
 * Whether the string is an 18-digit CLABE with a valid check digit.
 *
 * @param string $clabe CLABE.
 * @return bool
 */
function rentacuenta_is_valid_clabe( $clabe ) {
	if ( ! is_string( $clabe ) || ! preg_match( '/^[0-9]{18}$/', $clabe ) ) {
		return false;
	}
	return rentacuenta_clabe_check_digit( substr( $clabe, 0, 17 ) ) === (int) $clabe[17];
}

/**
 * Valid Mexican national number: 10 digits, never starting with 0 or 1.
 *
 * @param string $phone Phone.
 * @return bool
 */
function rentacuenta_is_valid_phone( $phone ) {
	return is_string( $phone ) && (bool) preg_match( '/^[2-9][0-9]{9}$/', $phone );
}

/**
 * The 10-digit national number inside the text, ignoring +52, +52 1, 00 52, 044, 045 and 01
 * prefixes. When there is none, returns only the digits (which rentacuenta_is_valid_phone rejects).
 *
 * @param string $text Raw input.
 * @return string
 */
function rentacuenta_normalize_phone( $text ) {
	$digits = preg_replace( '/\D/', '', (string) $text );
	if ( strlen( $digits ) > 12 && 0 === strpos( $digits, '00' ) ) {
		$digits = substr( $digits, 2 );
	}
	foreach ( array( '521', '52', '044', '045', '01' ) as $prefix ) {
		if ( strlen( $digits ) === 10 + strlen( $prefix ) && 0 === strpos( $digits, $prefix ) ) {
			$national = substr( $digits, strlen( $prefix ) );
			if ( rentacuenta_is_valid_phone( $national ) ) {
				return $national;
			}
		}
	}
	return $digits;
}

/**
 * A code of 6 digits typed by a person (spaces and dashes ignored), or an empty string.
 *
 * @param string $text Raw input.
 * @return string
 */
function rentacuenta_normalize_sms_code( $text ) {
	$digits = preg_replace( '/\D/', '', (string) $text );
	return 6 === strlen( $digits ) ? $digits : '';
}

/**
 * Format integer centavos as "$12,500.00" (the amount shown everywhere, never with decimals lost).
 *
 * @param int|float|string $centavos Amount in centavos.
 * @param bool             $with_currency Append " MXN".
 * @return string
 */
function rentacuenta_format_money( $centavos, $with_currency = false ) {
	$centavos = (int) $centavos;
	$sign     = $centavos < 0 ? '-' : '';
	$abs      = abs( $centavos );
	$text     = $sign . '$' . number_format( intdiv( $abs, 100 ), 0, '.', ',' ) . '.' . str_pad( (string) ( $abs % 100 ), 2, '0', STR_PAD_LEFT );
	return $with_currency ? $text . ' MXN' : $text;
}

/**
 * Parse a pesos amount typed by a person ("12,500.50", "$ 800") into integer centavos.
 * Returns null when invalid, zero or negative, with more than two decimals, or over one million pesos
 * (the ceiling the backend accepts for rent).
 *
 * @param string $text Raw input.
 * @return int|null
 */
function rentacuenta_pesos_to_centavos( $text ) {
	$text = trim( str_ireplace( array( '$', ',', ' ', 'MXN' ), '', (string) $text ) );
	if ( ! preg_match( '/^([0-9]{1,9})(?:\.([0-9]{1,2}))?$/', $text, $m ) ) {
		return null;
	}
	$decimals = isset( $m[2] ) ? str_pad( $m[2], 2, '0' ) : '00';
	$centavos = ( (int) $m[1] ) * 100 + (int) $decimals;
	return ( $centavos > 0 && $centavos <= 100000000 ) ? $centavos : null;
}

/**
 * Whether a string is a valid YYYY-MM-DD calendar date.
 *
 * @param string $date Date.
 * @return bool
 */
function rentacuenta_is_valid_date( $date ) {
	if ( ! is_string( $date ) || ! preg_match( '/^(\d{4})-(\d{2})-(\d{2})$/', $date, $m ) ) {
		return false;
	}
	return checkdate( (int) $m[2], (int) $m[3], (int) $m[1] );
}

/**
 * Month names in Spanish, lowercase, as in the app ("noviembre 2026").
 *
 * @return string[]
 */
function rentacuenta_month_names() {
	return array( 'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre' );
}

/**
 * "2026-11" to "Noviembre 2026".
 *
 * @param string $period YYYY-MM.
 * @return string
 */
function rentacuenta_period_label( $period ) {
	if ( ! is_string( $period ) || ! preg_match( '/^(\d{4})-(\d{2})$/', $period, $m ) ) {
		return '';
	}
	$names = rentacuenta_month_names();
	$index = (int) $m[2] - 1;
	if ( ! isset( $names[ $index ] ) ) {
		return '';
	}
	return ucfirst( $names[ $index ] ) . ' ' . $m[1];
}

/**
 * "2026-12-05" to "5 dic 2026".
 *
 * @param string $date YYYY-MM-DD.
 * @return string
 */
function rentacuenta_format_date( $date ) {
	if ( ! rentacuenta_is_valid_date( $date ) ) {
		return '';
	}
	$short = array( 'ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic' );
	return (int) substr( $date, 8, 2 ) . ' ' . $short[ (int) substr( $date, 5, 2 ) - 1 ] . ' ' . substr( $date, 0, 4 );
}

/**
 * The due date of a period with the pay day clamped to the month's last day.
 *
 * @param string $period YYYY-MM.
 * @param int    $due_day 1-31.
 * @return string
 */
function rentacuenta_due_date_for( $period, $due_day ) {
	$year  = (int) substr( $period, 0, 4 );
	$month = (int) substr( $period, 5, 2 );
	$last  = (int) gmdate( 't', gmmktime( 0, 0, 0, $month, 1, $year ) );
	return sprintf( '%s-%02d', $period, min( (int) $due_day, $last ) );
}

/**
 * The only start date a new lease may have (convex/lib/charges.ts leaseStartDateFor): today, unless
 * this month's pay day has already passed, then the 1st of next month.
 *
 * @param string $today YYYY-MM-DD (the server's date from auth:me).
 * @param int    $due_day 1-31.
 * @return string
 */
function rentacuenta_lease_start_date_for( $today, $due_day ) {
	$period = substr( $today, 0, 7 );
	if ( rentacuenta_due_date_for( $period, $due_day ) >= $today ) {
		return $today;
	}
	$year  = (int) substr( $period, 0, 4 );
	$month = (int) substr( $period, 5, 2 );
	return 12 === $month ? sprintf( '%04d-01-01', $year + 1 ) : sprintf( '%04d-%02d-01', $year, $month + 1 );
}

/**
 * A backend document id (a ULID or similar): letters, digits, "_" and "-" only.
 *
 * @param mixed $id Candidate.
 * @return bool
 */
function rentacuenta_is_valid_id( $id ) {
	return is_string( $id ) && (bool) preg_match( '/^[A-Za-z0-9_-]{8,64}$/', $id );
}

/**
 * The link token in what a person pasted: a bare token, a rentacuenta link (".../t/<token>",
 * ".../r/<token>") or a WordPress page link with "?t=<token>" / "?r=<token>". Returns '' when none.
 *
 * @param string $text Raw input.
 * @return string
 */
function rentacuenta_extract_token( $text ) {
	$text = trim( (string) $text );
	if ( '' === $text || strlen( $text ) > 2048 ) {
		return '';
	}
	if ( preg_match( '/^[A-Za-z0-9_-]{6,128}$/', $text ) ) {
		return $text;
	}
	if ( preg_match( '/[?&][tr]=([A-Za-z0-9_-]{6,128})(?:[&#]|$)/', $text, $m ) ) {
		return $m[1];
	}
	if ( preg_match( '#/[tr]/([A-Za-z0-9_-]{6,128})/?(?:[?\#]|$)#', $text, $m ) ) {
		return $m[1];
	}
	return '';
}

/**
 * User-facing state key for a charge badge: paid | declared | late | pending.
 *
 * @param array $charge Charge from the API (status and paidVia).
 * @return string
 */
function rentacuenta_charge_state( $charge ) {
	$status = isset( $charge['status'] ) ? $charge['status'] : '';
	if ( 'paid' === $status ) {
		return ( isset( $charge['paidVia'] ) && 'declared' === $charge['paidVia'] ) ? 'declared' : 'paid';
	}
	return 'late' === $status ? 'late' : 'pending';
}

/**
 * The word for a state (status is always said in words, never by color alone).
 *
 * @param string $state paid | declared | late | pending.
 * @return string
 */
function rentacuenta_state_label( $state ) {
	switch ( $state ) {
		case 'paid':
			return __( 'Pagado', 'rentacuenta' );
		case 'declared':
			return __( 'Pagado · sin CoDi®', 'rentacuenta' );
		case 'late':
			return __( 'Atrasado', 'rentacuenta' );
		default:
			return __( 'Pendiente', 'rentacuenta' );
	}
}

/**
 * Interprets an RPC response (PORTING.md "Wire protocol").
 *
 * @param int        $http HTTP status code (0 when the request failed).
 * @param array|null $body Decoded JSON body, or null when it was not JSON.
 * @return array {ok: true, value: mixed} or {ok: false, code: string}.
 */
function rentacuenta_parse_rpc( $http, $body ) {
	if ( 0 === (int) $http ) {
		return array(
			'ok'   => false,
			'code' => 'SIN_CONEXION',
		);
	}
	if ( 200 === (int) $http && is_array( $body ) && isset( $body['status'] ) ) {
		if ( 'success' === $body['status'] ) {
			return array(
				'ok'    => true,
				'value' => array_key_exists( 'value', $body ) ? $body['value'] : null,
			);
		}
		$code = '';
		if ( isset( $body['errorData'] ) && is_string( $body['errorData'] ) ) {
			$code = $body['errorData'];
		} elseif ( isset( $body['errorMessage'] ) && is_string( $body['errorMessage'] ) ) {
			$code = $body['errorMessage'];
		}
		return array(
			'ok'   => false,
			'code' => preg_match( '/^[A-Z_]{3,40}$/', $code ) ? $code : 'ERROR_SERVIDOR',
		);
	}
	if ( 400 === (int) $http ) {
		return array(
			'ok'   => false,
			'code' => 'DATOS_INVALIDOS',
		);
	}
	return array(
		'ok'   => false,
		'code' => 'ERROR_SERVIDOR',
	);
}

/**
 * Spanish message for an error code of the backend (convex/lib/errors.ts) or of this plugin.
 * NO_AUTORIZADO is "Vuelve a conectar tu cuenta" for the landlord's admin calls.
 *
 * @param string $code Error code.
 * @return string
 */
function rentacuenta_error_message( $code ) {
	$messages = array(
		'NO_AUTORIZADO'            => __( 'Vuelve a conectar tu cuenta.', 'rentacuenta' ),
		'NO_ENCONTRADO'            => __( 'No encontramos eso. Puede que ya no esté disponible.', 'rentacuenta' ),
		'DATOS_INVALIDOS'          => __( 'Revisa los datos e intenta de nuevo.', 'rentacuenta' ),
		'TELEFONO_INVALIDO'        => __( 'Escribe un celular de 10 dígitos.', 'rentacuenta' ),
		'TELEFONO_REGISTRADO'      => __( 'Ese celular ya tiene una cuenta.', 'rentacuenta' ),
		'CODIGO_VENCIDO'           => __( 'El código venció. Pide uno nuevo.', 'rentacuenta' ),
		'CODIGO_INCORRECTO'        => __( 'El código no es correcto.', 'rentacuenta' ),
		'DEMASIADOS_CODIGOS'       => __( 'Pediste demasiados códigos. Espera una hora e intenta de nuevo.', 'rentacuenta' ),
		'SMS_NO_DISPONIBLE'        => __( 'Por ahora no podemos enviar códigos por SMS.', 'rentacuenta' ),
		'CLABE_INVALIDA'           => __( 'La CLABE no es válida. Debe tener 18 dígitos.', 'rentacuenta' ),
		'CLABE_REPETIDA'           => __( 'Ya registraste esa CLABE.', 'rentacuenta' ),
		'CLABE_DE_PRUEBA'          => __( 'La CLABE de prueba solo sirve para rentas de $0.01.', 'rentacuenta' ),
		'CUENTA_NO_VALIDA'         => __( 'Esa cuenta no está lista para recibir pagos con CoDi®.', 'rentacuenta' ),
		'INQUILINO_EXISTE'         => __( 'Ya tienes un inquilino con ese celular.', 'rentacuenta' ),
		'TELEFONO_PROPIO'          => __( 'Ese es tu propio celular.', 'rentacuenta' ),
		'UNIDAD_OCUPADA'           => __( 'Esa propiedad ya tiene una renta activa.', 'rentacuenta' ),
		'SOLO_MODO_FAKE'           => __( 'Simular pagos solo está disponible en modo prueba.', 'rentacuenta' ),
		'YA_PAGADO'                => __( 'Este cobro ya está pagado.', 'rentacuenta' ),
		'SOLICITUD_PENDIENTE'      => __( 'Ya hay una solicitud en camino. Debe aprobarse en la app del banco o esperar a que venza.', 'rentacuenta' ),
		'CELULAR_NO_PERMITIDO'     => __( 'Por ahora solo se puede cobrar a celulares de prueba.', 'rentacuenta' ),
		'MONTO_NO_PERMITIDO'       => __( 'Por ahora solo se pueden cobrar montos de prueba.', 'rentacuenta' ),
		'RENTA_TERMINADA'          => __( 'Esta renta terminó, así que ya no se puede cobrar aquí.', 'rentacuenta' ),
		'CONSENTIMIENTO_REQUERIDO' => __( 'Falta el consentimiento de la persona inquilina.', 'rentacuenta' ),
		'SIN_HISTORIAL'            => __( 'Todavía no hay historial de pagos.', 'rentacuenta' ),
		'NO_DECLARADO'             => __( 'Ese pago no fue declarado.', 'rentacuenta' ),
		'INVITACION_NO_DISPONIBLE' => __( 'Esa invitación ya no está disponible.', 'rentacuenta' ),
		'SIN_CONEXION'             => __( 'No pudimos conectar con RentaCuenta. Intenta de nuevo en unos minutos.', 'rentacuenta' ),
		'ERROR_SERVIDOR'           => __( 'Algo salió mal en RentaCuenta. Intenta de nuevo.', 'rentacuenta' ),
		'DEMASIADAS_SOLICITUDES'   => __( 'Demasiados intentos. Espera un momento e intenta de nuevo.', 'rentacuenta' ),
		'NO_CONECTADO'             => __( 'Conecta tu cuenta de arrendador en Ajustes.', 'rentacuenta' ),
	);
	return isset( $messages[ $code ] ) ? $messages[ $code ] : $messages['ERROR_SERVIDOR'];
}

/**
 * What a tenant sees for an error of the public pages. The tenant is not the landlord, so a missing
 * link says "link no disponible" and the landlord's session problems say "avísale".
 *
 * @param string $code Error code.
 * @return string
 */
function rentacuenta_public_error_message( $code ) {
	switch ( $code ) {
		case 'NO_ENCONTRADO':
			return __( 'Este enlace ya no está disponible. Pídele a tu arrendador el enlace más reciente.', 'rentacuenta' );
		case 'RENTA_TERMINADA':
			return __( 'Esta renta terminó antes de este cobro, así que ya no se puede pagar aquí.', 'rentacuenta' );
		case 'YA_PAGADO':
			return __( 'Esta renta ya está pagada.', 'rentacuenta' );
		case 'CUENTA_NO_VALIDA':
			return __( 'Por ahora no se puede pagar: la cuenta de tu arrendador no está lista para recibir pagos con CoDi®. Avísale.', 'rentacuenta' );
		case 'SOLICITUD_PENDIENTE':
			return __( 'Ya hay una solicitud en camino a tu celular. Apruébala en la app de tu banco o espera a que venza.', 'rentacuenta' );
		case 'CELULAR_NO_PERMITIDO':
			return __( 'Por ahora solo se puede pagar desde celulares de prueba.', 'rentacuenta' );
		case 'MONTO_NO_PERMITIDO':
			return __( 'Por ahora solo se pueden pagar montos de prueba.', 'rentacuenta' );
		case 'NO_AUTORIZADO':
			return __( 'Este sitio no puede mostrar eso ahora. Avisa a tu arrendador.', 'rentacuenta' );
		default:
			return rentacuenta_error_message( $code );
	}
}

/**
 * Why a CoDi® request failed, from the attempt's failureCode. Pey's own messages are never shown.
 *
 * @param string|null $failure_code Failure code.
 * @return string
 */
function rentacuenta_attempt_failure_message( $failure_code ) {
	if ( 'GUARD_ACCOUNT_NOT_ACTIVE' === $failure_code ) {
		return __( 'CoDi® no aceptó la cuenta del arrendador. Avísale.', 'rentacuenta' );
	}
	return __( 'CoDi® no está disponible. Intenta de nuevo.', 'rentacuenta' );
}

/**
 * Explains each bank account status in Spanish (Banxico can take up to 5 business days to activate).
 *
 * @param string $status Status from bankAccounts:listMine.
 * @return string
 */
function rentacuenta_account_status_label( $status ) {
	switch ( $status ) {
		case 'ACTIVE':
			return __( 'Activa', 'rentacuenta' );
		case 'REGISTERING':
		case 'PENDING':
		case 'PROCESSING':
			return __( 'En activación', 'rentacuenta' );
		default:
			return __( 'Con problema', 'rentacuenta' );
	}
}
