<?php
/**
 * Public side: [rentacuenta_pagar] and the "Pagar renta" block (the tenant pay experience), and
 * [rentacuenta_reporte] (the lender report).
 *
 * @package RentaCuenta
 */

defined( 'ABSPATH' ) || exit;

/**
 * Shortcodes and block.
 */
class RentaCuenta_Frontend {

	/**
	 * Hooks.
	 */
	public static function init() {
		add_action( 'init', array( __CLASS__, 'register' ) );
		add_action( 'template_redirect', array( __CLASS__, 'private_page' ) );
		add_filter( 'wp_robots', array( __CLASS__, 'robots' ) );
	}

	/**
	 * Shortcodes, assets and the block.
	 */
	public static function register() {
		add_shortcode( 'rentacuenta_pagar', array( __CLASS__, 'shortcode_pagar' ) );
		add_shortcode( 'rentacuenta_reporte', array( __CLASS__, 'shortcode_reporte' ) );
		wp_register_style( 'rentacuenta-public', RENTACUENTA_URL . 'assets/css/public.css', array(), RENTACUENTA_VERSION );
		wp_register_script( 'rentacuenta-qr-lib', RENTACUENTA_URL . 'assets/vendor/qrcode.js', array(), '1.4.4', true );
		wp_register_script( 'rentacuenta-qr', RENTACUENTA_URL . 'assets/js/qr.js', array( 'rentacuenta-qr-lib' ), RENTACUENTA_VERSION, true );
		wp_register_script( 'rentacuenta-public', RENTACUENTA_URL . 'assets/js/public.js', array( 'rentacuenta-qr' ), RENTACUENTA_VERSION, true );
		wp_register_script( 'rentacuenta-pagar-editor', RENTACUENTA_URL . 'blocks/pagar/editor.js', array( 'wp-blocks', 'wp-element', 'wp-i18n', 'wp-block-editor', 'wp-components' ), RENTACUENTA_VERSION, true );
		register_block_type(
			RENTACUENTA_DIR . 'blocks/pagar',
			array(
				'render_callback' => array( __CLASS__, 'render_block_pagar' ),
			)
		);
	}

	/**
	 * Whether the current singular post has one of our shortcodes or blocks.
	 *
	 * @return bool
	 */
	private static function is_our_page() {
		if ( ! is_singular() ) {
			return false;
		}
		$post = get_post();
		if ( ! $post ) {
			return false;
		}
		return has_shortcode( $post->post_content, 'rentacuenta_pagar' )
			|| has_shortcode( $post->post_content, 'rentacuenta_reporte' )
			|| has_block( 'rentacuenta/pagar', $post );
	}

	/**
	 * These pages show a private link's content: never cache them.
	 */
	public static function private_page() {
		if ( self::is_our_page() ) {
			if ( ! defined( 'DONOTCACHEPAGE' ) ) {
				define( 'DONOTCACHEPAGE', true );
			}
			nocache_headers();
		}
	}

	/**
	 * And keep them out of search engines.
	 *
	 * @param array $robots Robots directives.
	 * @return array
	 */
	public static function robots( $robots ) {
		if ( self::is_our_page() ) {
			$robots['noindex']  = true;
			$robots['nofollow'] = true;
			unset( $robots['max-image-preview'] );
		}
		return $robots;
	}

	/**
	 * A link token from the URL (?t= or ?r=), already reduced to the token itself.
	 *
	 * @param string $param Query parameter.
	 * @return string
	 */
	private static function token_from_request( $param ) {
		// phpcs:ignore WordPress.Security.NonceVerification.Recommended -- a public, read-only link parameter.
		$raw = isset( $_GET[ $param ] ) ? sanitize_text_field( wp_unslash( $_GET[ $param ] ) ) : '';
		return rentacuenta_extract_token( $raw );
	}

	/**
	 * A GET form that takes a pasted link and reloads the page with the token.
	 *
	 * @param string $param t or r.
	 * @param string $label Field label.
	 * @param string $button Button text.
	 * @return string HTML (escaped).
	 */
	private static function paste_form( $param, $label, $button ) {
		$id = 'rentacuenta-' . $param . '-' . wp_unique_id();
		return '<form class="rentacuenta-paste" method="get" action="' . esc_url( get_permalink() ) . '">'
			. '<label for="' . esc_attr( $id ) . '">' . esc_html( $label ) . '</label>'
			. '<input id="' . esc_attr( $id ) . '" type="text" name="' . esc_attr( $param ) . '" inputmode="url" autocomplete="off" required>'
			. '<button type="submit" class="rentacuenta-button rentacuenta-button-primary">' . esc_html( $button ) . '</button>'
			. '</form>';
	}

	/**
	 * [rentacuenta_pagar token=""]
	 *
	 * @param array|string $atts Attributes.
	 * @return string
	 */
	public static function shortcode_pagar( $atts ) {
		$atts = shortcode_atts(
			array(
				'token'  => '',
				'titulo' => '',
			),
			$atts,
			'rentacuenta_pagar'
		);
		return self::render_pagar( rentacuenta_extract_token( $atts['token'] ), sanitize_text_field( $atts['titulo'] ) );
	}

	/**
	 * Block render callback.
	 *
	 * @param array $attributes Block attributes.
	 * @return string
	 */
	public static function render_block_pagar( $attributes ) {
		$title = isset( $attributes['titulo'] ) ? sanitize_text_field( $attributes['titulo'] ) : '';
		return self::render_pagar( '', $title );
	}

	/**
	 * The tenant pay experience. The page JS draws it from the REST proxy.
	 *
	 * @param string $fixed_token A token set by the site owner (shortcode attribute), else the URL's.
	 * @param string $title Heading, empty for none.
	 * @return string
	 */
	private static function render_pagar( $fixed_token, $title ) {
		$token = '' !== $fixed_token ? $fixed_token : self::token_from_request( 't' );
		wp_enqueue_style( 'rentacuenta-public' );
		$out = '<div class="rentacuenta rentacuenta-pagar">';
		if ( '' !== $title ) {
			$out .= '<h2 class="rentacuenta-heading">' . esc_html( $title ) . '</h2>';
		}
		if ( '' === $token ) {
			$out .= '<p class="rentacuenta-muted">' . esc_html__( 'Pega el enlace de pago que te compartió tu arrendador.', 'rentacuenta' ) . '</p>';
			$out .= self::paste_form( 't', __( 'Enlace de pago', 'rentacuenta' ), __( 'Continuar', 'rentacuenta' ) );
			return $out . '</div>';
		}
		wp_enqueue_script( 'rentacuenta-public' );
		$config = array(
			'rest'  => esc_url_raw( rest_url( RentaCuenta_Rest::NAMESPACE_ ) ),
			'nonce' => wp_create_nonce( 'wp_rest' ),
			'token' => $token,
			'i18n'  => array(
				'loading'      => __( 'Cargando…', 'rentacuenta' ),
				'hello'        => __( 'Hola', 'rentacuenta' ),
				/* translators: 1: property name, 2: landlord first name */
				'for'          => __( '%1$s · para %2$s', 'rentacuenta' ),
				'dueOn'        => __( 'Vence el', 'rentacuenta' ),
				'payCodi'      => __( 'Pagar con CoDi®', 'rentacuenta' ),
				'payQr'        => __( 'Pagar con QR', 'rentacuenta' ),
				'hintPush'     => __( 'Te llega una solicitud de CoDi® a tu celular y la apruebas en la app de tu banco.', 'rentacuenta' ),
				'sending'      => __( 'Enviando la solicitud…', 'rentacuenta' ),
				'waitPush'     => __( 'Solicitud enviada a tu celular. Apruébala en la app de tu banco.', 'rentacuenta' ),
				'waitQr'       => __( 'Escanea este código con la app de tu banco.', 'rentacuenta' ),
				'expiresIn'    => __( 'Vence en', 'rentacuenta' ),
				'paid'         => __( 'Pagado', 'rentacuenta' ),
				'paidNote'     => __( 'Tu banco confirmó el pago. Gracias.', 'rentacuenta' ),
				'expired'      => __( 'La solicitud venció sin pago. Puedes pedir otra.', 'rentacuenta' ),
				'retry'        => __( 'Intentar de nuevo', 'rentacuenta' ),
				'close'        => __( 'Volver', 'rentacuenta' ),
				'unavailable'  => __( 'Este enlace ya no está disponible. Pídele a tu arrendador el enlace más reciente.', 'rentacuenta' ),
				'generic'      => __( 'Algo salió mal. Intenta de nuevo.', 'rentacuenta' ),
				'otherCharges' => __( 'Otros cobros', 'rentacuenta' ),
				'history'      => __( 'Historial', 'rentacuenta' ),
				'noHistory'    => __( 'Todavía no hay pagos.', 'rentacuenta' ),
				'failedAcct'   => rentacuenta_attempt_failure_message( 'GUARD_ACCOUNT_NOT_ACTIVE' ),
				'failed'       => rentacuenta_attempt_failure_message( '' ),
				'ended'        => __( 'Esta renta ya terminó.', 'rentacuenta' ),
				'states'       => array(
					'paid'     => rentacuenta_state_label( 'paid' ),
					'declared' => rentacuenta_state_label( 'declared' ),
					'late'     => rentacuenta_state_label( 'late' ),
					'pending'  => rentacuenta_state_label( 'pending' ),
				),
			),
		);
		$out   .= '<div class="rentacuenta-app" data-config="' . esc_attr( wp_json_encode( $config ) ) . '"><p class="rentacuenta-muted">' . esc_html__( 'Cargando…', 'rentacuenta' ) . '</p></div>';
		$out   .= '<noscript><p>' . esc_html__( 'Necesitas activar JavaScript para pagar desde esta página.', 'rentacuenta' ) . '</p></noscript>';
		return $out . '</div>';
	}

	/**
	 * [rentacuenta_reporte token=""]: the lender report, rendered on the server.
	 *
	 * @param array|string $atts Attributes.
	 * @return string
	 */
	public static function shortcode_reporte( $atts ) {
		$atts = shortcode_atts( array( 'token' => '' ), $atts, 'rentacuenta_reporte' );
		wp_enqueue_style( 'rentacuenta-public' );
		$token = rentacuenta_extract_token( $atts['token'] );
		if ( '' === $token ) {
			$token = self::token_from_request( 'r' );
		}
		$out = '<div class="rentacuenta rentacuenta-reporte">';
		if ( '' === $token ) {
			$out .= '<p class="rentacuenta-muted">' . esc_html__( 'Pega el enlace del reporte que te compartió la persona inquilina.', 'rentacuenta' ) . '</p>';
			$out .= self::paste_form( 'r', __( 'Enlace del reporte', 'rentacuenta' ), __( 'Ver reporte', 'rentacuenta' ) );
			$out .= '<p><a href="' . esc_url( add_query_arg( 'r', 'ejemplo', get_permalink() ) ) . '">' . esc_html__( 'Ver un reporte de ejemplo', 'rentacuenta' ) . '</a></p>';
			return $out . '</div>';
		}
		if ( ! RentaCuenta_Rest::allow( 'report', 30, MINUTE_IN_SECONDS ) ) {
			return $out . '<p class="rentacuenta-error">' . esc_html( rentacuenta_error_message( 'DEMASIADAS_SOLICITUDES' ) ) . '</p></div>';
		}
		$report = 'ejemplo' === $token
			? RentaCuenta_Api::call( 'reports:sample' )
			: RentaCuenta_Api::call( 'reports:byToken', array( 'token' => $token ) );
		if ( is_wp_error( $report ) ) {
			return $out . '<p class="rentacuenta-error">' . esc_html( rentacuenta_public_error_message( $report->get_error_code() ) ) . '</p></div>';
		}
		if ( ! is_array( $report ) || ! isset( $report['status'] ) || 'ok' !== $report['status'] ) {
			return $out . '<p class="rentacuenta-error">' . esc_html__( 'Este reporte ya no está disponible. Pide un enlace nuevo a la persona inquilina.', 'rentacuenta' ) . '</p></div>';
		}
		return $out . self::report_html( $report, 'ejemplo' === $token ) . '</div>';
	}

	/**
	 * The report (every value escaped).
	 *
	 * @param array $r Report from reports:byToken.
	 * @param bool  $is_sample Whether it is the sample report.
	 * @return string
	 */
	private static function report_html( array $r, $is_sample ) {
		$score  = isset( $r['score'] ) && is_numeric( $r['score'] ) ? number_format( (float) $r['score'], 1, '.', '' ) : '—';
		$tier   = isset( $r['tier'] ) ? (string) $r['tier'] : '';
		$months = isset( $r['monthsCounted'] ) ? (int) $r['monthsCounted'] : 0;
		$h      = '';
		if ( $is_sample ) {
			$h .= '<p class="rentacuenta-notice">' . esc_html__( 'Reporte de ejemplo con datos ficticios.', 'rentacuenta' ) . '</p>';
		}
		$h .= '<p class="rentacuenta-eyebrow">' . esc_html__( 'Historial de renta', 'rentacuenta' ) . '</p>';
		$h .= '<h2 class="rentacuenta-heading">' . esc_html( isset( $r['tenantName'] ) ? $r['tenantName'] : '' ) . '</h2>';
		$h .= '<p class="rentacuenta-score"><span class="rentacuenta-score-number">' . esc_html( $score ) . '</span><span class="rentacuenta-score-max">/100</span></p>';
		$h .= '<p class="rentacuenta-tier">' . esc_html( $tier ) . '</p>';
		/* translators: 1: verification note like "Verificado con CoDi®", 2: number of months */
		$h .= '<p class="rentacuenta-muted">' . esc_html( sprintf( _n( '%1$s · %2$d mes', '%1$s · %2$d meses', $months, 'rentacuenta' ), isset( $r['verifiedNote'] ) ? $r['verifiedNote'] : __( 'Verificado con CoDi®', 'rentacuenta' ), $months ) ) . '</p>';

		$h .= '<ul class="rentacuenta-facts">';
		/* translators: 1: months paid on time, 2: months counted */
		$h .= '<li>' . esc_html( sprintf( __( '%1$d de %2$d pagos a tiempo', 'rentacuenta' ), isset( $r['onTimeMonths'] ) ? (int) $r['onTimeMonths'] : 0, $months ) ) . '</li>';
		/* translators: %d: months in a row */
		$h .= '<li>' . esc_html( sprintf( _n( 'Racha actual: %d mes', 'Racha actual: %d meses', isset( $r['streakMonths'] ) ? (int) $r['streakMonths'] : 0, 'rentacuenta' ), isset( $r['streakMonths'] ) ? (int) $r['streakMonths'] : 0 ) ) . '</li>';
		/* translators: %d: total days late */
		$h .= '<li>' . esc_html( sprintf( _n( '%d día de retraso en total', '%d días de retraso en total', isset( $r['totalDaysLate'] ) ? (int) $r['totalDaysLate'] : 0, 'rentacuenta' ), isset( $r['totalDaysLate'] ) ? (int) $r['totalDaysLate'] : 0 ) ) . '</li>';
		$h .= '</ul>';

		if ( ! empty( $r['components'] ) && is_array( $r['components'] ) ) {
			$h .= '<h3 class="rentacuenta-section">' . esc_html__( 'Cómo se calcula', 'rentacuenta' ) . '</h3><ul class="rentacuenta-components">';
			foreach ( $r['components'] as $c ) {
				$points = isset( $c['points'] ) ? (float) $c['points'] : 0;
				$max    = isset( $c['maxPoints'] ) ? (float) $c['maxPoints'] : 0;
				$h     .= '<li><div class="rentacuenta-component-head"><strong>' . esc_html( isset( $c['label'] ) ? $c['label'] : '' ) . '</strong>';
				/* translators: 1: points earned, 2: maximum points */
				$h .= '<span>' . esc_html( sprintf( __( '%1$s de %2$s', 'rentacuenta' ), number_format( $points, 1, '.', '' ), number_format( $max, 0, '.', '' ) ) ) . '</span></div>';
				$h .= '<progress max="' . esc_attr( (string) $max ) . '" value="' . esc_attr( (string) $points ) . '"></progress>';
				$h .= '<p class="rentacuenta-muted">' . esc_html( isset( $c['explanation'] ) ? $c['explanation'] : '' ) . '</p></li>';
			}
			$h .= '</ul>';
		}

		if ( ! empty( $r['months'] ) && is_array( $r['months'] ) ) {
			$h .= '<h3 class="rentacuenta-section">' . esc_html__( 'Pagos mes a mes', 'rentacuenta' ) . '</h3><ul class="rentacuenta-months">';
			foreach ( $r['months'] as $m ) {
				$late = isset( $m['daysLate'] ) ? (int) $m['daysLate'] : 0;
				if ( empty( $m['paid'] ) ) {
					$word = __( 'Sin pagar', 'rentacuenta' );
				} elseif ( ! empty( $m['onTime'] ) ) {
					$word = __( 'A tiempo', 'rentacuenta' );
				} else {
					/* translators: %d: days late */
					$word = sprintf( _n( '%d día tarde', '%d días tarde', $late, 'rentacuenta' ), $late );
				}
				$h .= '<li><span>' . esc_html( isset( $m['periodLabel'] ) ? $m['periodLabel'] : rentacuenta_period_label( isset( $m['period'] ) ? $m['period'] : '' ) ) . '</span>';
				$h .= '<span class="rentacuenta-muted">' . esc_html( $word ) . '</span>';
				$h .= '<span>' . esc_html( rentacuenta_format_money( isset( $m['amountCentavos'] ) ? $m['amountCentavos'] : 0 ) ) . '</span></li>';
			}
			$h .= '</ul>';
		}

		$date = isset( $r['generatedDate'] ) ? rentacuenta_format_date( $r['generatedDate'] ) : '';
		$h   .= '<p class="rentacuenta-fine">' . esc_html__( 'Solo cuenta pagos de renta confirmados por el banco con CoDi®. La persona inquilina autorizó compartir este reporte. No es un reporte de buró de crédito.', 'rentacuenta' );
		if ( '' !== $date ) {
			/* translators: %s: date like 5 dic 2026 */
			$h .= ' ' . esc_html( sprintf( __( 'Generado el %s.', 'rentacuenta' ), $date ) );
		}
		return $h . '</p>';
	}
}
