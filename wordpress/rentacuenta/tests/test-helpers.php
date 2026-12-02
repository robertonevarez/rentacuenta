<?php
/**
 * Plain PHP tests for the pure helpers. Run: php tests/test-helpers.php
 *
 * @package RentaCuenta
 */

// phpcs:disable WordPress.Security.EscapeOutput, WordPress.PHP.DevelopmentFunctions -- a CLI test script, not served by WordPress.
define( 'ABSPATH', __DIR__ . '/' );

if ( ! function_exists( '__' ) ) {
	/**
	 * Translation stub.
	 *
	 * @param string $text Text.
	 * @return string
	 */
	function __( $text ) {
		return $text;
	}
}

require dirname( __DIR__ ) . '/includes/helpers.php';

$failures = 0;
$count    = 0;

/**
 * Assert equality.
 *
 * @param mixed  $expected Expected.
 * @param mixed  $actual Actual.
 * @param string $label Label.
 */
function rentacuenta_assert( $expected, $actual, $label ) {
	global $failures, $count;
	++$count;
	if ( $expected !== $actual ) {
		++$failures;
		echo 'FAIL: ' . $label . ' expected ' . var_export( $expected, true ) . ' got ' . var_export( $actual, true ) . "\n";
	}
}

// CLABE (same cases as convex/lib/validation.test.ts).
rentacuenta_assert( true, rentacuenta_is_valid_clabe( '012180015826225713' ), 'Pey test CLABE valid' );
rentacuenta_assert( false, rentacuenta_is_valid_clabe( '012180015826225714' ), 'bad check digit' );
rentacuenta_assert( false, rentacuenta_is_valid_clabe( '01218001582622571' ), '17 digits' );
rentacuenta_assert( false, rentacuenta_is_valid_clabe( '01218001582622571A' ), 'letters' );
rentacuenta_assert( false, rentacuenta_is_valid_clabe( '' ), 'empty' );
rentacuenta_assert( true, rentacuenta_is_valid_clabe( '002010077777777771' ), 'Banamex sample CLABE' );
rentacuenta_assert( 3, rentacuenta_clabe_check_digit( '01218001582622571' ), 'check digit' );

// Phone.
rentacuenta_assert( '5512345678', rentacuenta_normalize_phone( '55 1234 5678' ), 'spaces' );
rentacuenta_assert( '5512345678', rentacuenta_normalize_phone( '+52 1 55 1234 5678' ), '+52 1' );
rentacuenta_assert( '5512345678', rentacuenta_normalize_phone( '+52 (55) 1234-5678' ), '+52' );
rentacuenta_assert( '5512345678', rentacuenta_normalize_phone( '044 55 1234 5678' ), '044' );
rentacuenta_assert( '5512345678', rentacuenta_normalize_phone( '0052 1 5512345678' ), '00 52 1' );
rentacuenta_assert( '123', rentacuenta_normalize_phone( 'abc123' ), 'short stays digits' );
rentacuenta_assert( true, rentacuenta_is_valid_phone( '5512345678' ), 'valid phone' );
rentacuenta_assert( false, rentacuenta_is_valid_phone( '0512345678' ), 'starts with 0' );
rentacuenta_assert( false, rentacuenta_is_valid_phone( '1512345678' ), 'starts with 1' );
rentacuenta_assert( false, rentacuenta_is_valid_phone( '551234567' ), '9 digits' );
rentacuenta_assert( '123456', rentacuenta_normalize_sms_code( '123 456' ), 'sms code' );
rentacuenta_assert( '', rentacuenta_normalize_sms_code( '12345' ), 'sms code short' );

// Money.
rentacuenta_assert( '$12,500.00', rentacuenta_format_money( 1250000 ), 'money 12,500' );
rentacuenta_assert( '$12,500.00 MXN', rentacuenta_format_money( 1250000, true ), 'money with currency' );
rentacuenta_assert( '$0.05', rentacuenta_format_money( 5 ), 'money 5 centavos' );
rentacuenta_assert( '$0.01', rentacuenta_format_money( 1 ), 'money 1 centavo' );
rentacuenta_assert( '$1,234,567.89', rentacuenta_format_money( 123456789 ), 'money big' );
rentacuenta_assert( '-$1.50', rentacuenta_format_money( -150 ), 'money negative' );
rentacuenta_assert( '$0.00', rentacuenta_format_money( 0 ), 'money zero' );
rentacuenta_assert( 1250050, rentacuenta_pesos_to_centavos( '12,500.50' ), 'parse pesos' );
rentacuenta_assert( 80000, rentacuenta_pesos_to_centavos( '$ 800' ), 'parse $800' );
rentacuenta_assert( 1010, rentacuenta_pesos_to_centavos( '10.1' ), 'parse one decimal' );
rentacuenta_assert( null, rentacuenta_pesos_to_centavos( '10.123' ), 'three decimals' );
rentacuenta_assert( null, rentacuenta_pesos_to_centavos( '0' ), 'zero' );
rentacuenta_assert( null, rentacuenta_pesos_to_centavos( '-5' ), 'negative' );
rentacuenta_assert( null, rentacuenta_pesos_to_centavos( 'abc' ), 'garbage' );
rentacuenta_assert( 100000000, rentacuenta_pesos_to_centavos( '1,000,000' ), 'one million is the ceiling' );
rentacuenta_assert( null, rentacuenta_pesos_to_centavos( '1000001' ), 'over the ceiling' );

// Dates.
rentacuenta_assert( true, rentacuenta_is_valid_date( '2026-12-02' ), 'date ok' );
rentacuenta_assert( false, rentacuenta_is_valid_date( '2026-02-30' ), 'date bad' );
rentacuenta_assert( 'Noviembre 2026', rentacuenta_period_label( '2026-11' ), 'period label' );
rentacuenta_assert( '', rentacuenta_period_label( '2026-13' ), 'period label bad' );
rentacuenta_assert( '5 dic 2026', rentacuenta_format_date( '2026-12-05' ), 'format date' );
rentacuenta_assert( '2026-02-28', rentacuenta_due_date_for( '2026-02', 31 ), 'due day clamped' );
rentacuenta_assert( '2026-12-02', rentacuenta_lease_start_date_for( '2026-12-02', 5 ), 'lease starts today' );
rentacuenta_assert( '2027-01-01', rentacuenta_lease_start_date_for( '2026-12-10', 5 ), 'pay day passed: next month, across the year' );
rentacuenta_assert( '2026-12-01', rentacuenta_lease_start_date_for( '2026-11-20', 1 ), 'pay day passed: next month' );

// Ids and tokens.
rentacuenta_assert( true, rentacuenta_is_valid_id( '01JABCDEFGHJKMNPQRSTVWXYZ0' ), 'ulid id' );
rentacuenta_assert( false, rentacuenta_is_valid_id( "abc'; drop" ), 'id with junk' );
rentacuenta_assert( false, rentacuenta_is_valid_id( 'short' ), 'id too short' );
rentacuenta_assert( 'abcDEF_123-xyz', rentacuenta_extract_token( 'abcDEF_123-xyz' ), 'bare token' );
rentacuenta_assert( 'abcDEF_123-xyz', rentacuenta_extract_token( 'https://rentacuenta.com/t/abcDEF_123-xyz' ), 'tenant link' );
rentacuenta_assert( 'abcDEF_123-xyz', rentacuenta_extract_token( 'https://rentacuenta.com/r/abcDEF_123-xyz?x=1' ), 'report link' );
rentacuenta_assert( 'abcDEF_123-xyz', rentacuenta_extract_token( 'https://sitio.mx/pagar/?t=abcDEF_123-xyz&utm=1' ), 'wp link' );
rentacuenta_assert( 'ejemplo', rentacuenta_extract_token( 'https://rentacuenta.com/r/ejemplo' ), 'sample link' );
rentacuenta_assert( '', rentacuenta_extract_token( '<script>alert(1)</script>' ), 'script rejected' );
rentacuenta_assert( '', rentacuenta_extract_token( '' ), 'empty token' );

// Charge states.
rentacuenta_assert( 'paid', rentacuenta_charge_state( array( 'status' => 'paid' ) ), 'state paid' );
rentacuenta_assert(
	'declared',
	rentacuenta_charge_state(
		array(
			'status'  => 'paid',
			'paidVia' => 'declared',
		)
	),
	'state declared'
);
rentacuenta_assert( 'late', rentacuenta_charge_state( array( 'status' => 'late' ) ), 'state late' );
rentacuenta_assert( 'pending', rentacuenta_charge_state( array( 'status' => 'sent' ) ), 'state pending' );
rentacuenta_assert( 'Pagado', rentacuenta_state_label( 'paid' ), 'label paid' );
rentacuenta_assert( 'Atrasado', rentacuenta_state_label( 'late' ), 'label late' );

// RPC wire protocol (aws/PORTING.md).
rentacuenta_assert(
	array(
		'ok'    => true,
		'value' => array( 'a' => 1 ),
	),
	rentacuenta_parse_rpc(
		200,
		array(
			'status' => 'success',
			'value'  => array( 'a' => 1 ),
		)
	),
	'rpc success'
);
rentacuenta_assert(
	array(
		'ok'    => true,
		'value' => null,
	),
	rentacuenta_parse_rpc(
		200,
		array(
			'status' => 'success',
			'value'  => null,
		)
	),
	'rpc success null'
);
rentacuenta_assert(
	array(
		'ok'   => false,
		'code' => 'NO_AUTORIZADO',
	),
	rentacuenta_parse_rpc(
		200,
		array(
			'status'       => 'error',
			'errorMessage' => 'NO_AUTORIZADO',
			'errorData'    => 'NO_AUTORIZADO',
		)
	),
	'rpc app error'
);
rentacuenta_assert(
	array(
		'ok'   => false,
		'code' => 'ERROR_SERVIDOR',
	),
	rentacuenta_parse_rpc(
		200,
		array(
			'status'       => 'error',
			'errorMessage' => 'Uncaught Error: <b>x</b>',
		)
	),
	'rpc non-code message is not passed through'
);
rentacuenta_assert(
	'DATOS_INVALIDOS',
	rentacuenta_parse_rpc(
		400,
		array(
			'status'       => 'error',
			'errorMessage' => 'bad',
		)
	)['code'],
	'rpc 400'
);
rentacuenta_assert( 'ERROR_SERVIDOR', rentacuenta_parse_rpc( 500, array( 'status' => 'error' ) )['code'], 'rpc 500' );
rentacuenta_assert( 'ERROR_SERVIDOR', rentacuenta_parse_rpc( 404, null )['code'], 'rpc 404' );
rentacuenta_assert( 'SIN_CONEXION', rentacuenta_parse_rpc( 0, null )['code'], 'rpc no connection' );

// Messages.
rentacuenta_assert( 'Vuelve a conectar tu cuenta.', rentacuenta_error_message( 'NO_AUTORIZADO' ), 'msg NO_AUTORIZADO' );
rentacuenta_assert( rentacuenta_error_message( 'ERROR_SERVIDOR' ), rentacuenta_error_message( 'CODIGO_RARO' ), 'msg unknown falls back' );
rentacuenta_assert( 'Esta renta ya está pagada.', rentacuenta_public_error_message( 'YA_PAGADO' ), 'public YA_PAGADO' );
rentacuenta_assert( 'Activa', rentacuenta_account_status_label( 'ACTIVE' ), 'account active' );
rentacuenta_assert( 'En activación', rentacuenta_account_status_label( 'PENDING' ), 'account pending' );
rentacuenta_assert( 'Con problema', rentacuenta_account_status_label( 'ERROR' ), 'account error' );

echo $count - $failures . '/' . $count . " passed\n";
exit( $failures ? 1 : 0 );
