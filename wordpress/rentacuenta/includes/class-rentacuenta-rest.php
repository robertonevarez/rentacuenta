<?php
/**
 * Public REST routes (namespace rentacuenta/v1) for the tenant pay experience.
 *
 * The browser calls these; they call the RentaCuenta API server-side with the tenant link token.
 * They never use the landlord's session. Each call needs the REST nonce and is rate limited per IP.
 *
 * @package RentaCuenta
 */

defined( 'ABSPATH' ) || exit;

/**
 * REST proxy.
 */
class RentaCuenta_Rest {

	const NAMESPACE_ = 'rentacuenta/v1';

	/**
	 * Hooks.
	 */
	public static function init() {
		add_action( 'rest_api_init', array( __CLASS__, 'routes' ) );
	}

	/**
	 * Register the routes.
	 */
	public static function routes() {
		$token = array(
			'required'          => true,
			'type'              => 'string',
			'sanitize_callback' => 'rentacuenta_extract_token',
			'validate_callback' => static function ( $value ) {
				return '' !== rentacuenta_extract_token( $value );
			},
		);
		$id    = array(
			'required'          => true,
			'type'              => 'string',
			'validate_callback' => 'rentacuenta_is_valid_id',
		);
		$route = static function ( $path, $callback, $args ) {
			register_rest_route(
				self::NAMESPACE_,
				$path,
				array(
					'methods'             => 'POST',
					'callback'            => $callback,
					'permission_callback' => array( __CLASS__, 'permission' ),
					'args'                => $args,
				)
			);
		};
		$route( '/tenant', array( __CLASS__, 'tenant' ), array( 'token' => $token ) );
		$route(
			'/pay',
			array( __CLASS__, 'pay' ),
			array(
				'token'    => $token,
				'chargeId' => $id,
				'kind'     => array(
					'required'          => true,
					'type'              => 'string',
					'validate_callback' => static function ( $value ) {
						return in_array( $value, array( 'push', 'qr' ), true );
					},
				),
			)
		);
		$route(
			'/attempt',
			array( __CLASS__, 'attempt' ),
			array(
				'token'     => $token,
				'attemptId' => $id,
			)
		);
	}

	/**
	 * Nonce check (the page prints a wp_rest nonce) and a generous per-IP limit for everything.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return true|WP_Error
	 */
	public static function permission( $request ) {
		$nonce = $request->get_header( 'X-WP-Nonce' );
		if ( ! $nonce || ! wp_verify_nonce( $nonce, 'wp_rest' ) ) {
			return new WP_Error( 'rentacuenta_nonce', __( 'La página caducó. Recárgala e intenta de nuevo.', 'rentacuenta' ), array( 'status' => 403 ) );
		}
		if ( ! self::allow( 'all', 240, MINUTE_IN_SECONDS ) ) {
			return new WP_Error( 'DEMASIADAS_SOLICITUDES', rentacuenta_error_message( 'DEMASIADAS_SOLICITUDES' ), array( 'status' => 429 ) );
		}
		return true;
	}

	/**
	 * The client IP. REMOTE_ADDR only; sites behind a proxy filter it.
	 *
	 * @return string
	 */
	public static function client_ip() {
		$ip = isset( $_SERVER['REMOTE_ADDR'] ) ? sanitize_text_field( wp_unslash( $_SERVER['REMOTE_ADDR'] ) ) : '';
		/**
		 * Filters the client IP used for rate limiting (for sites behind a trusted proxy).
		 *
		 * @param string $ip IP address.
		 */
		return (string) apply_filters( 'rentacuenta_client_ip', $ip );
	}

	/**
	 * Fixed-window counter in a transient. Returns false once $limit calls were made in $window seconds.
	 *
	 * @param string $bucket Name of the counter.
	 * @param int    $limit Calls allowed.
	 * @param int    $window Seconds.
	 * @return bool
	 */
	public static function allow( $bucket, $limit, $window ) {
		$key   = 'rentacuenta_rl_' . $bucket . '_' . md5( self::client_ip() );
		$state = get_transient( $key );
		$now   = time();
		if ( ! is_array( $state ) || ! isset( $state[0], $state[1] ) || $state[1] <= $now ) {
			$state = array( 0, $now + $window );
		}
		if ( $state[0] >= $limit ) {
			return false;
		}
		++$state[0];
		// The window is fixed at the first call: the expiry is what is left of it.
		set_transient( $key, $state, max( 1, $state[1] - $now ) );
		return true;
	}

	/**
	 * Turn a WP_Error of the API into a REST response with a Spanish message for tenants.
	 *
	 * @param WP_Error $error Error.
	 * @return WP_REST_Response
	 */
	private static function error_response( $error ) {
		$code   = $error->get_error_code();
		$status = 400;
		if ( 'NO_ENCONTRADO' === $code ) {
			$status = 404;
		} elseif ( 'DEMASIADAS_SOLICITUDES' === $code ) {
			$status = 429;
		}
		return new WP_REST_Response(
			array(
				'ok'      => false,
				'code'    => $code,
				'message' => rentacuenta_public_error_message( $code ),
			),
			$status
		);
	}

	/**
	 * Wrap a successful value.
	 *
	 * @param mixed $value Value.
	 * @return WP_REST_Response
	 */
	private static function ok( $value ) {
		return new WP_REST_Response(
			array(
				'ok'    => true,
				'value' => $value,
			),
			200
		);
	}

	/**
	 * Tenant page data: tenantPage:get.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response
	 */
	public static function tenant( $request ) {
		if ( ! self::allow( 'tenant', 60, MINUTE_IN_SECONDS ) ) {
			return self::error_response( new WP_Error( 'DEMASIADAS_SOLICITUDES' ) );
		}
		$result = RentaCuenta_Api::call( 'tenantPage:get', array( 'token' => $request['token'] ) );
		return is_wp_error( $result ) ? self::error_response( $result ) : self::ok( $result );
	}

	/**
	 * Start a payment: tenantPage:pagarPush or tenantPage:pagarQr.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response
	 */
	public static function pay( $request ) {
		if ( ! self::allow( 'pay', 10, 5 * MINUTE_IN_SECONDS ) ) {
			return self::error_response( new WP_Error( 'DEMASIADAS_SOLICITUDES' ) );
		}
		$path   = 'qr' === $request['kind'] ? 'tenantPage:pagarQr' : 'tenantPage:pagarPush';
		$result = RentaCuenta_Api::call(
			$path,
			array(
				'token'    => $request['token'],
				'chargeId' => $request['chargeId'],
			)
		);
		return is_wp_error( $result ) ? self::error_response( $result ) : self::ok( $result );
	}

	/**
	 * Poll one attempt: tenantPage:attempt.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response
	 */
	public static function attempt( $request ) {
		if ( ! self::allow( 'attempt', 90, MINUTE_IN_SECONDS ) ) {
			return self::error_response( new WP_Error( 'DEMASIADAS_SOLICITUDES' ) );
		}
		$result = RentaCuenta_Api::call(
			'tenantPage:attempt',
			array(
				'token'     => $request['token'],
				'attemptId' => $request['attemptId'],
			)
		);
		return is_wp_error( $result ) ? self::error_response( $result ) : self::ok( $result );
	}
}
