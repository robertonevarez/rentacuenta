<?php
/**
 * Client of the RentaCuenta RPC API (POST {API_URL}/rpc), the same functions the iOS app calls.
 *
 * The landlord's session token lives in wp_options and is added here, on the server. It is never
 * printed into a page or sent to the browser.
 *
 * @package RentaCuenta
 */

defined( 'ABSPATH' ) || exit;

/**
 * RPC client.
 */
class RentaCuenta_Api {

	const OPTION_URL     = 'rentacuenta_api_url';
	const OPTION_SESSION = 'rentacuenta_session_token';
	const OPTION_PAGE    = 'rentacuenta_pay_page_id';
	const DEFAULT_URL    = 'https://rentacuenta.com/api';

	/**
	 * The API base URL without a trailing slash.
	 *
	 * @return string
	 */
	public static function base_url() {
		$url = (string) get_option( self::OPTION_URL, self::DEFAULT_URL );
		if ( '' === $url || ! wp_http_validate_url( $url ) ) {
			$url = self::DEFAULT_URL;
		}
		return untrailingslashit( $url );
	}

	/**
	 * Whether a landlord account is connected.
	 *
	 * @return bool
	 */
	public static function is_connected() {
		return '' !== self::session_token();
	}

	/**
	 * The stored session token (server side only).
	 *
	 * @return string
	 */
	public static function session_token() {
		$token = get_option( self::OPTION_SESSION, '' );
		return is_string( $token ) ? $token : '';
	}

	/**
	 * Store or clear the session token.
	 *
	 * @param string $token Token, or '' to disconnect.
	 */
	public static function set_session_token( $token ) {
		if ( '' === $token ) {
			delete_option( self::OPTION_SESSION );
			return;
		}
		// Not autoloaded: it is read only by admin screens and admin-ajax, never on every request.
		update_option( self::OPTION_SESSION, $token, false );
	}

	/**
	 * Calls a function with no session (public ones: auth:requestCode, tenantPage:get, reports:byToken...).
	 *
	 * @param string $path Function path such as "tenantPage:get".
	 * @param array  $args Arguments.
	 * @return mixed|WP_Error The value, or a WP_Error whose code is the backend error code.
	 */
	public static function call( $path, array $args = array() ) {
		$url = self::base_url() . '/rpc';
		// An empty args array must be encoded as {} and not [].
		$body     = wp_json_encode(
			array(
				'path' => $path,
				'args' => (object) $args,
			)
		);
		$response = wp_remote_post(
			$url,
			array(
				'timeout'     => 15,
				'redirection' => 0,
				'headers'     => array(
					'Content-Type' => 'application/json',
					'Accept'       => 'application/json',
					'User-Agent'   => 'RentaCuenta-WordPress/' . RENTACUENTA_VERSION,
				),
				'body'        => $body,
			)
		);
		if ( is_wp_error( $response ) ) {
			$parsed = rentacuenta_parse_rpc( 0, null );
		} else {
			$decoded = json_decode( wp_remote_retrieve_body( $response ), true );
			$parsed  = rentacuenta_parse_rpc( (int) wp_remote_retrieve_response_code( $response ), is_array( $decoded ) ? $decoded : null );
		}
		if ( $parsed['ok'] ) {
			return $parsed['value'];
		}
		return new WP_Error( $parsed['code'], rentacuenta_error_message( $parsed['code'] ) );
	}

	/**
	 * Calls a function as the connected landlord. A NO_AUTORIZADO answer drops the stored token so
	 * the screens ask to connect again.
	 *
	 * @param string $path Function path.
	 * @param array  $args Arguments (sessionToken is added here).
	 * @return mixed|WP_Error
	 */
	public static function call_as_landlord( $path, array $args = array() ) {
		$token = self::session_token();
		if ( '' === $token ) {
			return new WP_Error( 'NO_CONECTADO', rentacuenta_error_message( 'NO_CONECTADO' ) );
		}
		$args['sessionToken'] = $token;
		$result               = self::call( $path, $args );
		if ( is_wp_error( $result ) && 'NO_AUTORIZADO' === $result->get_error_code() ) {
			self::set_session_token( '' );
		}
		return $result;
	}

	/**
	 * The connected account (auth:me), cached for a short time because every admin screen needs it.
	 *
	 * @param bool $refresh Skip the cache.
	 * @return array|WP_Error
	 */
	public static function me( $refresh = false ) {
		if ( ! self::is_connected() ) {
			return new WP_Error( 'NO_CONECTADO', rentacuenta_error_message( 'NO_CONECTADO' ) );
		}
		$key = 'rentacuenta_me_' . md5( self::session_token() );
		if ( ! $refresh ) {
			$cached = get_transient( $key );
			if ( is_array( $cached ) ) {
				return $cached;
			}
		}
		$me = self::call_as_landlord( 'auth:me' );
		if ( is_array( $me ) ) {
			set_transient( $key, $me, 60 );
		}
		return $me;
	}

	/**
	 * Forget the cached auth:me.
	 */
	public static function forget_me() {
		delete_transient( 'rentacuenta_me_' . md5( self::session_token() ) );
	}

	/**
	 * The public tenant link for a token on this site when a pay page is chosen, else the one on rentacuenta.com.
	 *
	 * @param string $token Tenant link token.
	 * @return string
	 */
	public static function site_pay_url( $token ) {
		$page_id = (int) get_option( self::OPTION_PAGE, 0 );
		$url     = $page_id ? get_permalink( $page_id ) : '';
		return $url ? add_query_arg( 't', rawurlencode( $token ), $url ) : '';
	}
}
