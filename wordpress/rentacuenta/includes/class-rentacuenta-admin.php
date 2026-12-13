<?php
/**
 * Landlord admin: Cobros, Rentas, Cuentas and Ajustes (menu "RentaCuenta").
 *
 * Everything requires manage_options. Forms post to admin-post.php and the live parts (Cobrar por
 * CoDi®, QR, polling, simulated payment, tenant link) go through admin-ajax.php, both with nonces.
 * The browser never sees the landlord's session token.
 *
 * @package RentaCuenta
 */

defined( 'ABSPATH' ) || exit;

/**
 * Admin screens and handlers.
 */
class RentaCuenta_Admin {

	const CAP = 'manage_options';

	/**
	 * Hooks.
	 */
	public static function init() {
		add_action( 'admin_menu', array( __CLASS__, 'menu' ) );
		add_action( 'admin_enqueue_scripts', array( __CLASS__, 'assets' ) );
		$posts = array( 'save_settings', 'request_code', 'verify_code', 'complete_signup', 'disconnect', 'create_account', 'create_lease' );
		foreach ( $posts as $action ) {
			add_action( 'admin_post_rentacuenta_' . $action, array( __CLASS__, 'handle_' . $action ) );
		}
		add_action( 'wp_ajax_rentacuenta_admin', array( __CLASS__, 'ajax' ) );
	}

	/**
	 * Menu and submenus.
	 */
	public static function menu() {
		add_menu_page( __( 'RentaCuenta', 'rentacuenta' ), __( 'RentaCuenta', 'rentacuenta' ), self::CAP, 'rentacuenta', array( __CLASS__, 'page_cobros' ), 'dashicons-money-alt', 58 );
		add_submenu_page( 'rentacuenta', __( 'Cobros', 'rentacuenta' ), __( 'Cobros', 'rentacuenta' ), self::CAP, 'rentacuenta', array( __CLASS__, 'page_cobros' ) );
		add_submenu_page( 'rentacuenta', __( 'Rentas', 'rentacuenta' ), __( 'Rentas', 'rentacuenta' ), self::CAP, 'rentacuenta-rentas', array( __CLASS__, 'page_rentas' ) );
		add_submenu_page( 'rentacuenta', __( 'Cuentas', 'rentacuenta' ), __( 'Cuentas', 'rentacuenta' ), self::CAP, 'rentacuenta-cuentas', array( __CLASS__, 'page_cuentas' ) );
		add_submenu_page( 'rentacuenta', __( 'Ajustes', 'rentacuenta' ), __( 'Ajustes', 'rentacuenta' ), self::CAP, 'rentacuenta-ajustes', array( __CLASS__, 'page_ajustes' ) );
	}

	/**
	 * Styles and scripts, only on our screens.
	 *
	 * @param string $hook Admin page hook.
	 */
	public static function assets( $hook ) {
		if ( false === strpos( (string) $hook, 'rentacuenta' ) ) {
			return;
		}
		wp_enqueue_style( 'rentacuenta-admin', RENTACUENTA_URL . 'assets/css/admin.css', array(), RENTACUENTA_VERSION );
		wp_enqueue_script( 'rentacuenta-qr-lib', RENTACUENTA_URL . 'assets/vendor/qrcode.js', array(), '1.4.4', true );
		wp_enqueue_script( 'rentacuenta-qr', RENTACUENTA_URL . 'assets/js/qr.js', array( 'rentacuenta-qr-lib' ), RENTACUENTA_VERSION, true );
		wp_enqueue_script( 'rentacuenta-admin', RENTACUENTA_URL . 'assets/js/admin.js', array( 'rentacuenta-qr' ), RENTACUENTA_VERSION, true );
		$me = RentaCuenta_Api::is_connected() ? RentaCuenta_Api::me() : null;
		wp_localize_script(
			'rentacuenta-admin',
			'rentacuentaAdmin',
			array(
				'ajaxUrl' => admin_url( 'admin-ajax.php' ),
				'nonce'   => wp_create_nonce( 'rentacuenta_admin' ),
				'fakePey' => is_array( $me ) && ! empty( $me['fakePey'] ),
				'i18n'    => array(
					'sending'    => __( 'Enviando la solicitud…', 'rentacuenta' ),
					'waitPush'   => __( 'Solicitud enviada. Tu inquilino debe aprobarla en la app de su banco.', 'rentacuenta' ),
					'waitQr'     => __( 'Muéstrale este código. Lo escanea con la app de su banco.', 'rentacuenta' ),
					'expiresIn'  => __( 'Vence en', 'rentacuenta' ),
					'paid'       => __( 'Pagado', 'rentacuenta' ),
					'paidNote'   => __( 'El banco confirmó el pago.', 'rentacuenta' ),
					'expired'    => __( 'La solicitud venció sin pago. Puedes enviar otra.', 'rentacuenta' ),
					'failed'     => __( 'CoDi® no está disponible. Intenta de nuevo.', 'rentacuenta' ),
					'failedAcct' => __( 'CoDi® no aceptó la cuenta de cobro. Revisa la pestaña Cuentas.', 'rentacuenta' ),
					'generic'    => __( 'Algo salió mal. Intenta de nuevo.', 'rentacuenta' ),
					'reconnect'  => __( 'Vuelve a conectar tu cuenta.', 'rentacuenta' ),
					'copied'     => __( 'Copiado', 'rentacuenta' ),
					'copy'       => __( 'Copiar', 'rentacuenta' ),
					'noLink'     => __( 'Esta renta no tiene un enlace activo.', 'rentacuenta' ),
					'linkSite'   => __( 'Enlace en tu sitio', 'rentacuenta' ),
					'linkApp'    => __( 'Enlace en rentacuenta.com', 'rentacuenta' ),
					'loading'    => __( 'Cargando…', 'rentacuenta' ),
					'charge'     => __( 'Cobro', 'rentacuenta' ),
				),
			)
		);
	}

	// ------------------------------------------------------------------ helpers.

	/**
	 * URL of one of our screens.
	 *
	 * @param string $screen cobros|rentas|cuentas|ajustes.
	 * @param array  $args Extra query args.
	 * @return string
	 */
	public static function url( $screen, array $args = array() ) {
		$slug = 'cobros' === $screen ? 'rentacuenta' : 'rentacuenta-' . $screen;
		return add_query_arg( $args, admin_url( 'admin.php?page=' . $slug ) );
	}

	/**
	 * Queue a notice for the next screen load.
	 *
	 * @param string $type success|error|info.
	 * @param string $message Plain text.
	 */
	private static function flash( $type, $message ) {
		set_transient(
			'rentacuenta_notice_' . get_current_user_id(),
			array(
				'type'    => $type,
				'message' => $message,
			),
			120
		);
	}

	/**
	 * Print and clear the queued notice.
	 */
	private static function print_notice() {
		$key    = 'rentacuenta_notice_' . get_current_user_id();
		$notice = get_transient( $key );
		if ( ! is_array( $notice ) ) {
			return;
		}
		delete_transient( $key );
		$type = in_array( $notice['type'], array( 'success', 'error', 'info' ), true ) ? $notice['type'] : 'info';
		printf( '<div class="notice notice-%1$s is-dismissible rentacuenta-notice"><p>%2$s</p></div>', esc_attr( $type ), esc_html( $notice['message'] ) );
	}

	/**
	 * Common check of an admin-post handler: capability and nonce.
	 *
	 * @param string $action Action name without prefix.
	 */
	private static function guard( $action ) {
		if ( ! current_user_can( self::CAP ) ) {
			wp_die( esc_html__( 'No tienes permiso para hacer esto.', 'rentacuenta' ), '', array( 'response' => 403 ) );
		}
		check_admin_referer( 'rentacuenta_' . $action );
	}

	/**
	 * A trimmed, unslashed text field of $_POST (the nonce was checked by guard()).
	 *
	 * @param string $key Field name.
	 * @return string
	 */
	private static function post( $key ) {
		// phpcs:ignore WordPress.Security.NonceVerification.Missing -- guard() verified the nonce.
		return isset( $_POST[ $key ] ) ? trim( sanitize_text_field( wp_unslash( $_POST[ $key ] ) ) ) : '';
	}

	/**
	 * Redirect to a screen and stop.
	 *
	 * @param string $screen Screen.
	 */
	private static function back( $screen ) {
		wp_safe_redirect( self::url( $screen ) );
		exit;
	}

	/**
	 * Flash a WP_Error as an error notice, and redirect.
	 *
	 * @param WP_Error $error Error.
	 * @param string   $screen Screen.
	 */
	private static function fail( $error, $screen ) {
		self::flash( 'error', $error->get_error_message() );
		self::back( $screen );
	}

	/**
	 * Header with the tabs. Returns the connected account (auth:me) or null.
	 *
	 * @param string $current Current screen.
	 * @return array|null
	 */
	private static function header( $current ) {
		$tabs = array(
			'cobros'  => __( 'Cobros', 'rentacuenta' ),
			'rentas'  => __( 'Rentas', 'rentacuenta' ),
			'cuentas' => __( 'Cuentas', 'rentacuenta' ),
			'ajustes' => __( 'Ajustes', 'rentacuenta' ),
		);
		$me   = RentaCuenta_Api::is_connected() ? RentaCuenta_Api::me() : null;
		if ( is_wp_error( $me ) ) {
			$me = null;
		}
		echo '<div class="wrap rentacuenta-wrap"><h1 class="rentacuenta-title">' . esc_html__( 'RentaCuenta', 'rentacuenta' );
		if ( is_array( $me ) && ! empty( $me['fakePey'] ) ) {
			echo ' <span class="rentacuenta-test-badge">' . esc_html__( 'Modo prueba', 'rentacuenta' ) . '</span>';
		}
		echo '</h1><nav class="nav-tab-wrapper rentacuenta-tabs" aria-label="' . esc_attr__( 'Secciones', 'rentacuenta' ) . '">';
		foreach ( $tabs as $key => $label ) {
			printf(
				'<a class="nav-tab%1$s" href="%2$s"%3$s>%4$s</a>',
				$key === $current ? ' nav-tab-active' : '',
				esc_url( self::url( $key ) ),
				$key === $current ? ' aria-current="page"' : '',
				esc_html( $label )
			);
		}
		echo '</nav>';
		self::print_notice();
		if ( is_array( $me ) && ! empty( $me['fakePey'] ) ) {
			echo '<p class="rentacuenta-muted">' . esc_html__( 'Modo prueba: los pagos son simulados y no mueven dinero real.', 'rentacuenta' ) . '</p>';
		}
		return $me;
	}

	/**
	 * Shown on screens that need a connected account.
	 */
	private static function connect_prompt() {
		echo '<div class="rentacuenta-empty"><h2>' . esc_html__( 'Conecta tu cuenta de arrendador', 'rentacuenta' ) . '</h2>';
		echo '<p>' . esc_html__( 'Para cobrar rentas desde WordPress, conecta tu cuenta de RentaCuenta con tu celular.', 'rentacuenta' ) . '</p>';
		echo '<p><a class="button button-primary rentacuenta-primary" href="' . esc_url( self::url( 'ajustes' ) ) . '">' . esc_html__( 'Conectar mi cuenta de arrendador', 'rentacuenta' ) . '</a></p></div></div>';
	}

	/**
	 * Print an API error on a screen (and a connect prompt when the session is gone).
	 *
	 * @param WP_Error $error Error.
	 */
	private static function api_error( $error ) {
		if ( 'NO_AUTORIZADO' === $error->get_error_code() ) {
			echo '<div class="notice notice-warning inline"><p>' . esc_html( rentacuenta_error_message( 'NO_AUTORIZADO' ) ) . '</p></div>';
			self::connect_prompt();
			return;
		}
		echo '<div class="notice notice-error inline"><p>' . esc_html( $error->get_error_message() ) . '</p></div></div>';
	}

	// ------------------------------------------------------------------ Cobros.

	/**
	 * Screen: charges of a month.
	 */
	public static function page_cobros() {
		if ( ! current_user_can( self::CAP ) ) {
			return;
		}
		$me = self::header( 'cobros' );
		if ( ! RentaCuenta_Api::is_connected() ) {
			self::connect_prompt();
			return;
		}
		// phpcs:ignore WordPress.Security.NonceVerification.Recommended -- a read-only month filter.
		$period = isset( $_GET['periodo'] ) ? sanitize_text_field( wp_unslash( $_GET['periodo'] ) ) : '';
		$args   = preg_match( '/^\d{4}-(0[1-9]|1[0-2])$/', $period ) ? array( 'period' => $period ) : array();
		$data   = RentaCuenta_Api::call_as_landlord( 'charges:listForLandlord', $args );
		if ( is_wp_error( $data ) ) {
			self::api_error( $data );
			return;
		}
		$period   = isset( $data['period'] ) ? (string) $data['period'] : $period;
		$rows     = isset( $data['rows'] ) && is_array( $data['rows'] ) ? $data['rows'] : array();
		$overdue  = isset( $data['overdue'] ) && is_array( $data['overdue'] ) ? $data['overdue'] : array();
		$due      = 0;
		$paid_sum = 0;
		foreach ( $rows as $row ) {
			$due += (int) $row['amountCentavos'];
			if ( 'paid' === ( isset( $row['status'] ) ? $row['status'] : '' ) ) {
				$paid_sum += (int) $row['amountCentavos'];
			}
		}
		$prev = gmdate( 'Y-m', strtotime( $period . '-01 -1 month' ) );
		$next = gmdate( 'Y-m', strtotime( $period . '-01 +1 month' ) );

		echo '<div class="rentacuenta-month"><a class="rentacuenta-month-nav" href="' . esc_url( self::url( 'cobros', array( 'periodo' => $prev ) ) ) . '" aria-label="' . esc_attr__( 'Mes anterior', 'rentacuenta' ) . '">&larr;</a>';
		echo '<h2>' . esc_html( rentacuenta_period_label( $period ) ) . '</h2>';
		echo '<a class="rentacuenta-month-nav" href="' . esc_url( self::url( 'cobros', array( 'periodo' => $next ) ) ) . '" aria-label="' . esc_attr__( 'Mes siguiente', 'rentacuenta' ) . '">&rarr;</a></div>';
		if ( $rows ) {
			echo '<p class="rentacuenta-summary"><span class="rentacuenta-amount-lg">' . esc_html( rentacuenta_format_money( $paid_sum ) ) . '</span> ';
			/* translators: %s: total amount to collect this month, like $25,000.00 */
			echo esc_html( sprintf( __( 'cobrado de %s', 'rentacuenta' ), rentacuenta_format_money( $due ) ) ) . '</p>';
		}
		if ( $overdue ) {
			echo '<h3 class="rentacuenta-section">' . esc_html__( 'Meses anteriores sin pagar', 'rentacuenta' ) . '</h3>';
			self::charge_rows( $overdue );
		}
		echo '<h3 class="rentacuenta-section">' . esc_html__( 'Este mes', 'rentacuenta' ) . '</h3>';
		if ( $rows ) {
			self::charge_rows( $rows );
		} else {
			echo '<p class="rentacuenta-muted">' . esc_html__( 'No hay cobros en este mes. Crea una renta en la pestaña Rentas y su cobro aparecerá aquí.', 'rentacuenta' ) . '</p>';
		}
		self::payment_modal();
		echo '</div>';
	}

	/**
	 * Rows of charges as a ledger.
	 *
	 * @param array $rows Rows of charges:listForLandlord.
	 */
	private static function charge_rows( array $rows ) {
		echo '<ul class="rentacuenta-ledger">';
		foreach ( $rows as $row ) {
			$state   = rentacuenta_charge_state( $row );
			$is_rent = ! isset( $row['kind'] ) || 'rent' === $row['kind'];
			$what    = $is_rent ? rentacuenta_period_label( isset( $row['period'] ) ? $row['period'] : '' ) : ( isset( $row['label'] ) ? (string) $row['label'] : __( 'Cobro', 'rentacuenta' ) );
			$unit    = isset( $row['unitLabel'] ) ? (string) $row['unitLabel'] : '';
			$tenant  = isset( $row['tenantName'] ) ? (string) $row['tenantName'] : '';
			$due     = isset( $row['dueDate'] ) ? rentacuenta_format_date( $row['dueDate'] ) : '';
			$can_ask = 'paid' !== ( isset( $row['status'] ) ? $row['status'] : '' ) && empty( $row['leaseEnded'] ) && ! empty( $row['_id'] ) && rentacuenta_is_valid_id( $row['_id'] );
			echo '<li class="rentacuenta-row rentacuenta-state-' . esc_attr( $state ) . '"><div class="rentacuenta-row-main">';
			echo '<strong>' . esc_html( $tenant ) . '</strong>';
			/* translators: 1: property name, 2: what is charged (month or concept), 3: due date */
			echo '<span class="rentacuenta-muted">' . esc_html( sprintf( __( '%1$s · %2$s · vence el %3$s', 'rentacuenta' ), $unit, $what, $due ) ) . '</span>';
			echo '<span class="rentacuenta-status">' . esc_html( rentacuenta_state_label( $state ) ) . '</span>';
			echo '</div><div class="rentacuenta-row-side"><span class="rentacuenta-amount">' . esc_html( rentacuenta_format_money( isset( $row['amountCentavos'] ) ? $row['amountCentavos'] : 0 ) ) . '</span>';
			if ( $can_ask ) {
				$label = $tenant . ' · ' . $what;
				printf(
					'<button type="button" class="button button-primary rentacuenta-primary rentacuenta-cobrar" data-charge="%1$s" data-kind="push" data-label="%3$s" data-amount="%4$s">%2$s</button> ',
					esc_attr( $row['_id'] ),
					esc_html__( 'Cobrar por CoDi®', 'rentacuenta' ),
					esc_attr( $label ),
					esc_attr( rentacuenta_format_money( $row['amountCentavos'] ) )
				);
				printf(
					'<button type="button" class="button rentacuenta-cobrar" data-charge="%1$s" data-kind="qr" data-label="%3$s" data-amount="%4$s">%2$s</button>',
					esc_attr( $row['_id'] ),
					esc_html__( 'Mostrar QR', 'rentacuenta' ),
					esc_attr( $label ),
					esc_attr( rentacuenta_format_money( $row['amountCentavos'] ) )
				);
			}
			echo '</div></li>';
		}
		echo '</ul>';
	}

	/**
	 * The dialog the buttons fill in (filled by admin.js; text set with textContent).
	 */
	private static function payment_modal() {
		?>
		<div id="rentacuenta-modal" class="rentacuenta-modal" hidden>
			<div class="rentacuenta-modal-card" role="dialog" aria-modal="true" aria-labelledby="rentacuenta-modal-title" tabindex="-1">
				<button type="button" class="rentacuenta-modal-close" aria-label="<?php esc_attr_e( 'Cerrar', 'rentacuenta' ); ?>">&times;</button>
				<p class="rentacuenta-muted" id="rentacuenta-modal-title"></p>
				<p class="rentacuenta-amount-xl" id="rentacuenta-modal-amount"></p>
				<div id="rentacuenta-modal-qr" class="rentacuenta-qr" hidden></div>
				<p id="rentacuenta-modal-status" class="rentacuenta-modal-status" aria-live="polite"></p>
				<p id="rentacuenta-modal-timer" class="rentacuenta-muted"></p>
				<p id="rentacuenta-modal-error" class="rentacuenta-error" role="alert" hidden></p>
				<p id="rentacuenta-modal-sim" hidden>
					<button type="button" class="button-link rentacuenta-sim"><?php esc_html_e( 'Simular pago (prueba)', 'rentacuenta' ); ?></button>
					<span class="rentacuenta-muted"><?php esc_html_e( 'Solo modo prueba: no mueve dinero real.', 'rentacuenta' ); ?></span>
				</p>
			</div>
		</div>
		<?php
	}

	// ------------------------------------------------------------------ Rentas.

	/**
	 * Screen: leases, the tenant link of each, and the new lease form.
	 */
	public static function page_rentas() {
		if ( ! current_user_can( self::CAP ) ) {
			return;
		}
		self::header( 'rentas' );
		if ( ! RentaCuenta_Api::is_connected() ) {
			self::connect_prompt();
			return;
		}
		$leases = RentaCuenta_Api::call_as_landlord( 'leases:list' );
		if ( is_wp_error( $leases ) ) {
			self::api_error( $leases );
			return;
		}
		echo '<h2>' . esc_html__( 'Tus rentas', 'rentacuenta' ) . '</h2>';
		if ( ! $leases ) {
			echo '<p class="rentacuenta-muted">' . esc_html__( 'Todavía no tienes rentas. Agrega la primera abajo.', 'rentacuenta' ) . '</p>';
		} else {
			echo '<ul class="rentacuenta-ledger">';
			foreach ( $leases as $lease ) {
				$active = isset( $lease['status'] ) && 'active' === $lease['status'];
				echo '<li class="rentacuenta-row"><div class="rentacuenta-row-main"><strong>' . esc_html( isset( $lease['tenantName'] ) ? $lease['tenantName'] : '' ) . '</strong>';
				/* translators: 1: property name, 2: pay day of the month */
				echo '<span class="rentacuenta-muted">' . esc_html( sprintf( __( '%1$s · día %2$d de cada mes', 'rentacuenta' ), isset( $lease['unitLabel'] ) ? $lease['unitLabel'] : '', isset( $lease['dueDay'] ) ? (int) $lease['dueDay'] : 0 ) ) . '</span>';
				/* translators: 1: account alias, 2: account status word */
				echo '<span class="rentacuenta-muted">' . esc_html( sprintf( __( 'Cobra en %1$s · %2$s', 'rentacuenta' ), isset( $lease['bankAccountAlias'] ) ? $lease['bankAccountAlias'] : '', rentacuenta_account_status_label( isset( $lease['bankAccountStatus'] ) ? $lease['bankAccountStatus'] : '' ) ) ) . '</span>';
				echo '<span class="rentacuenta-status">' . esc_html( $active ? __( 'Activa', 'rentacuenta' ) : __( 'Terminada', 'rentacuenta' ) ) . '</span>';
				echo '</div><div class="rentacuenta-row-side"><span class="rentacuenta-amount">' . esc_html( rentacuenta_format_money( isset( $lease['rentCentavos'] ) ? $lease['rentCentavos'] : 0 ) ) . '</span>';
				if ( $active && ! empty( $lease['_id'] ) && rentacuenta_is_valid_id( $lease['_id'] ) ) {
					printf(
						'<button type="button" class="button rentacuenta-link-btn" data-lease="%1$s">%2$s</button>',
						esc_attr( $lease['_id'] ),
						esc_html__( 'Enlace para el inquilino', 'rentacuenta' )
					);
				}
				echo '</div><div class="rentacuenta-link-out" hidden></div></li>';
			}
			echo '</ul>';
		}
		self::lease_form();
		echo '</div>';
	}

	/**
	 * The "Nueva renta" form.
	 */
	private static function lease_form() {
		$units    = RentaCuenta_Api::call_as_landlord( 'units:list' );
		$tenants  = RentaCuenta_Api::call_as_landlord( 'tenants:list' );
		$accounts = RentaCuenta_Api::call_as_landlord( 'bankAccounts:listMine' );
		if ( is_wp_error( $units ) || is_wp_error( $tenants ) || is_wp_error( $accounts ) ) {
			echo '<p class="rentacuenta-error">' . esc_html__( 'No pudimos cargar tus propiedades, inquilinos y cuentas. Recarga la página.', 'rentacuenta' ) . '</p>';
			return;
		}
		$usable = array_filter(
			$accounts,
			static function ( $a ) {
				return isset( $a['status'] ) && ! in_array( $a['status'], array( 'REGISTER_FAILED', 'ERROR' ), true );
			}
		);
		echo '<h2>' . esc_html__( 'Nueva renta', 'rentacuenta' ) . '</h2>';
		if ( ! $usable ) {
			echo '<p class="rentacuenta-muted">' . esc_html__( 'Antes de crear una renta, registra la CLABE donde quieres cobrar en la pestaña Cuentas.', 'rentacuenta' ) . '</p>';
			return;
		}
		echo '<form class="rentacuenta-form" method="post" action="' . esc_url( admin_url( 'admin-post.php' ) ) . '">';
		wp_nonce_field( 'rentacuenta_create_lease' );
		echo '<input type="hidden" name="action" value="rentacuenta_create_lease">';

		echo '<p><label for="rc-unit">' . esc_html__( 'Propiedad', 'rentacuenta' ) . '</label><select id="rc-unit" name="unit_id"><option value="">' . esc_html__( 'Otra propiedad (nueva)', 'rentacuenta' ) . '</option>';
		foreach ( $units as $unit ) {
			if ( ! empty( $unit['activeLeaseId'] ) || ! empty( $unit['archivedAt'] ) ) {
				continue;
			}
			echo '<option value="' . esc_attr( $unit['_id'] ) . '">' . esc_html( $unit['label'] ) . '</option>';
		}
		echo '</select></p>';
		echo '<p><label for="rc-unit-label">' . esc_html__( 'Nombre de la propiedad nueva', 'rentacuenta' ) . '</label><input id="rc-unit-label" type="text" name="unit_label" maxlength="80" placeholder="' . esc_attr__( 'Depto 3', 'rentacuenta' ) . '"></p>';

		echo '<p><label for="rc-tenant">' . esc_html__( 'Inquilino', 'rentacuenta' ) . '</label><select id="rc-tenant" name="tenant_id"><option value="">' . esc_html__( 'Otro inquilino (nuevo)', 'rentacuenta' ) . '</option>';
		foreach ( $tenants as $tenant ) {
			echo '<option value="' . esc_attr( $tenant['_id'] ) . '">' . esc_html( $tenant['name'] ) . '</option>';
		}
		echo '</select></p>';
		echo '<p class="rentacuenta-two"><span><label for="rc-tenant-name">' . esc_html__( 'Nombre del inquilino nuevo', 'rentacuenta' ) . '</label><input id="rc-tenant-name" type="text" name="tenant_name" maxlength="120" autocomplete="off"></span>';
		echo '<span><label for="rc-tenant-phone">' . esc_html__( 'Celular del inquilino nuevo', 'rentacuenta' ) . '</label><input id="rc-tenant-phone" type="tel" name="tenant_phone" inputmode="tel" autocomplete="off" placeholder="55 1234 5678"></span></p>';

		echo '<p><label for="rc-account">' . esc_html__( 'Cuenta donde cobras', 'rentacuenta' ) . '</label><select id="rc-account" name="bank_account_id" required>';
		foreach ( $usable as $account ) {
			/* translators: 1: account alias, 2: status word like Activa */
			echo '<option value="' . esc_attr( $account['_id'] ) . '">' . esc_html( sprintf( __( '%1$s · %2$s', 'rentacuenta' ), $account['alias'], rentacuenta_account_status_label( $account['status'] ) ) ) . '</option>';
		}
		echo '</select></p>';

		echo '<p class="rentacuenta-two"><span><label for="rc-rent">' . esc_html__( 'Renta mensual (pesos)', 'rentacuenta' ) . '</label><input id="rc-rent" type="text" name="rent" inputmode="decimal" required placeholder="12,500.00"></span>';
		echo '<span><label for="rc-day">' . esc_html__( 'Día de pago', 'rentacuenta' ) . '</label><input id="rc-day" type="number" name="due_day" min="1" max="31" value="1" required></span></p>';
		echo '<p><label for="rc-end">' . esc_html__( 'Fecha de fin (opcional)', 'rentacuenta' ) . '</label><input id="rc-end" type="date" name="end_date"></p>';
		echo '<p class="rentacuenta-muted">' . esc_html__( 'La renta empieza hoy, o el día 1 del mes siguiente si el día de pago de este mes ya pasó.', 'rentacuenta' ) . '</p>';
		echo '<p><button type="submit" class="button button-primary rentacuenta-primary">' . esc_html__( 'Crear renta', 'rentacuenta' ) . '</button></p></form>';
	}

	/**
	 * Create a lease (creating the property and the tenant first when new).
	 */
	public static function handle_create_lease() {
		self::guard( 'create_lease' );
		$me = RentaCuenta_Api::me( true );
		if ( is_wp_error( $me ) ) {
			self::fail( $me, 'rentas' );
		}
		$unit_id    = self::post( 'unit_id' );
		$tenant_id  = self::post( 'tenant_id' );
		$account_id = self::post( 'bank_account_id' );
		$rent       = rentacuenta_pesos_to_centavos( self::post( 'rent' ) );
		$due_day    = (int) self::post( 'due_day' );
		$end        = self::post( 'end_date' );
		$invalid    = new WP_Error( 'DATOS_INVALIDOS', rentacuenta_error_message( 'DATOS_INVALIDOS' ) );
		if ( null === $rent || $due_day < 1 || $due_day > 31 || ! rentacuenta_is_valid_id( $account_id ) ) {
			self::fail( $invalid, 'rentas' );
		}
		if ( '' !== $end && ! rentacuenta_is_valid_date( $end ) ) {
			self::fail( $invalid, 'rentas' );
		}
		if ( '' === $unit_id ) {
			$label = self::post( 'unit_label' );
			if ( '' === $label || strlen( $label ) > 80 ) {
				self::fail( $invalid, 'rentas' );
			}
			$unit_id = RentaCuenta_Api::call_as_landlord( 'units:create', array( 'label' => $label ) );
			if ( is_wp_error( $unit_id ) ) {
				self::fail( $unit_id, 'rentas' );
			}
		} elseif ( ! rentacuenta_is_valid_id( $unit_id ) ) {
			self::fail( $invalid, 'rentas' );
		}
		if ( '' === $tenant_id ) {
			$name  = self::post( 'tenant_name' );
			$phone = rentacuenta_normalize_phone( self::post( 'tenant_phone' ) );
			if ( '' === $name || strlen( $name ) > 120 ) {
				self::fail( $invalid, 'rentas' );
			}
			if ( ! rentacuenta_is_valid_phone( $phone ) ) {
				self::fail( new WP_Error( 'TELEFONO_INVALIDO', rentacuenta_error_message( 'TELEFONO_INVALIDO' ) ), 'rentas' );
			}
			$tenant_id = RentaCuenta_Api::call_as_landlord(
				'tenants:create',
				array(
					'name'  => $name,
					'phone' => $phone,
				)
			);
			if ( is_wp_error( $tenant_id ) ) {
				self::fail( $tenant_id, 'rentas' );
			}
		} elseif ( ! rentacuenta_is_valid_id( $tenant_id ) ) {
			self::fail( $invalid, 'rentas' );
		}
		$today = isset( $me['today'] ) && rentacuenta_is_valid_date( $me['today'] ) ? $me['today'] : gmdate( 'Y-m-d' );
		$args  = array(
			'unitId'        => $unit_id,
			'tenantId'      => $tenant_id,
			'bankAccountId' => $account_id,
			'rentCentavos'  => $rent,
			'dueDay'        => $due_day,
			'startDate'     => rentacuenta_lease_start_date_for( $today, $due_day ),
		);
		if ( '' !== $end ) {
			$args['endDate'] = $end;
		}
		$lease = RentaCuenta_Api::call_as_landlord( 'leases:create', $args );
		if ( is_wp_error( $lease ) ) {
			self::fail( $lease, 'rentas' );
		}
		self::flash( 'success', __( 'Renta creada. Abre "Enlace para el inquilino" para compartir el enlace de pago.', 'rentacuenta' ) );
		self::back( 'rentas' );
	}

	// ------------------------------------------------------------------ Cuentas.

	/**
	 * Screen: bank accounts (CLABEs).
	 */
	public static function page_cuentas() {
		if ( ! current_user_can( self::CAP ) ) {
			return;
		}
		self::header( 'cuentas' );
		if ( ! RentaCuenta_Api::is_connected() ) {
			self::connect_prompt();
			return;
		}
		$accounts = RentaCuenta_Api::call_as_landlord( 'bankAccounts:listMine' );
		if ( is_wp_error( $accounts ) ) {
			self::api_error( $accounts );
			return;
		}
		echo '<h2>' . esc_html__( 'Cuentas para cobrar', 'rentacuenta' ) . '</h2>';
		echo '<p class="rentacuenta-muted">' . esc_html__( 'La renta llega directo a tu CLABE; RentaCuenta nunca guarda tu dinero. Después de registrar una CLABE, Banxico puede tardar hasta 5 días hábiles en activarla para CoDi®.', 'rentacuenta' ) . '</p>';
		if ( ! $accounts ) {
			echo '<p class="rentacuenta-muted">' . esc_html__( 'Todavía no registras una CLABE.', 'rentacuenta' ) . '</p>';
		} else {
			echo '<ul class="rentacuenta-ledger">';
			foreach ( $accounts as $account ) {
				$status = isset( $account['status'] ) ? $account['status'] : '';
				echo '<li class="rentacuenta-row"><div class="rentacuenta-row-main"><strong>' . esc_html( $account['alias'] ) . '</strong>';
				/* translators: 1: holder name, 2: CLABE */
				echo '<span class="rentacuenta-muted">' . esc_html( sprintf( __( '%1$s · CLABE %2$s', 'rentacuenta' ), $account['holderName'], $account['clabe'] ) ) . '</span>';
				echo '<span class="rentacuenta-status rentacuenta-acct-' . esc_attr( 'ACTIVE' === $status ? 'ok' : 'wait' ) . '">' . esc_html( rentacuenta_account_status_label( $status ) ) . '</span>';
				echo '<span class="rentacuenta-muted">' . esc_html( self::account_explanation( $account ) ) . '</span>';
				echo '</div></li>';
			}
			echo '</ul>';
		}
		echo '<h2>' . esc_html__( 'Agregar CLABE', 'rentacuenta' ) . '</h2>';
		echo '<form class="rentacuenta-form" method="post" action="' . esc_url( admin_url( 'admin-post.php' ) ) . '">';
		wp_nonce_field( 'rentacuenta_create_account' );
		echo '<input type="hidden" name="action" value="rentacuenta_create_account">';
		echo '<p><label for="rc-alias">' . esc_html__( 'Nombre de la cuenta', 'rentacuenta' ) . '</label><input id="rc-alias" type="text" name="alias" maxlength="255" required placeholder="' . esc_attr__( 'Mi cuenta de rentas', 'rentacuenta' ) . '"></p>';
		echo '<p><label for="rc-holder">' . esc_html__( 'Titular (como aparece en el banco)', 'rentacuenta' ) . '</label><input id="rc-holder" type="text" name="holder_name" maxlength="255" required autocomplete="name"></p>';
		echo '<p><label for="rc-clabe">' . esc_html__( 'CLABE de 18 dígitos', 'rentacuenta' ) . '</label><input id="rc-clabe" type="text" name="clabe" inputmode="numeric" pattern="[0-9 ]{18,24}" maxlength="24" required autocomplete="off"></p>';
		echo '<p><label for="rc-entity">' . esc_html__( 'Tipo de titular', 'rentacuenta' ) . '</label><select id="rc-entity" name="entity"><option value="PERSON">' . esc_html__( 'Persona física', 'rentacuenta' ) . '</option><option value="BUSINESS">' . esc_html__( 'Empresa', 'rentacuenta' ) . '</option></select></p>';
		echo '<p><button type="submit" class="button button-primary rentacuenta-primary">' . esc_html__( 'Registrar CLABE', 'rentacuenta' ) . '</button></p></form></div>';
	}

	/**
	 * What a status means, in Spanish.
	 *
	 * @param array $account Account from listMine.
	 * @return string
	 */
	private static function account_explanation( array $account ) {
		$status = isset( $account['status'] ) ? $account['status'] : '';
		if ( 'ACTIVE' === $status ) {
			return __( 'Lista para recibir pagos con CoDi®.', 'rentacuenta' );
		}
		if ( in_array( $status, array( 'REGISTERING', 'PENDING', 'PROCESSING' ), true ) ) {
			return __( 'Banxico está activando esta CLABE para CoDi®. Puede tardar hasta 5 días hábiles.', 'rentacuenta' );
		}
		$code = isset( $account['failureCode'] ) ? $account['failureCode'] : '';
		if ( 'SIN_RESPUESTA' === $code ) {
			return __( 'No pudimos registrarla por un problema de conexión. Vuelve a agregarla.', 'rentacuenta' );
		}
		if ( 'MODO_PRUEBA' === $code ) {
			return __( 'Se registró en modo prueba y no llegó a ningún banco. Agrégala de nuevo.', 'rentacuenta' );
		}
		return __( 'CoDi® no aceptó esta CLABE. Revisa que sea correcta y agrégala de nuevo.', 'rentacuenta' );
	}

	/**
	 * Register a CLABE (local check digit first).
	 */
	public static function handle_create_account() {
		self::guard( 'create_account' );
		$alias  = self::post( 'alias' );
		$holder = self::post( 'holder_name' );
		$clabe  = preg_replace( '/\s+/', '', self::post( 'clabe' ) );
		$entity = self::post( 'entity' );
		if ( '' === $alias || '' === $holder || strlen( $alias ) > 255 || strlen( $holder ) > 255 || ! in_array( $entity, array( 'PERSON', 'BUSINESS' ), true ) ) {
			self::fail( new WP_Error( 'DATOS_INVALIDOS', rentacuenta_error_message( 'DATOS_INVALIDOS' ) ), 'cuentas' );
		}
		if ( ! rentacuenta_is_valid_clabe( $clabe ) ) {
			self::fail( new WP_Error( 'CLABE_INVALIDA', rentacuenta_error_message( 'CLABE_INVALIDA' ) ), 'cuentas' );
		}
		$result = RentaCuenta_Api::call_as_landlord(
			'bankAccounts:register',
			array(
				'alias'      => $alias,
				'holderName' => $holder,
				'clabe'      => $clabe,
				'entity'     => $entity,
			)
		);
		if ( is_wp_error( $result ) ) {
			self::fail( $result, 'cuentas' );
		}
		self::flash( 'success', __( 'Registramos tu CLABE. Banxico puede tardar hasta 5 días hábiles en activarla para CoDi®.', 'rentacuenta' ) );
		self::back( 'cuentas' );
	}

	// ------------------------------------------------------------------ Ajustes (connect).

	/**
	 * Screen: connect the account, API URL, pay page.
	 */
	public static function page_ajustes() {
		if ( ! current_user_can( self::CAP ) ) {
			return;
		}
		// phpcs:ignore WordPress.Security.NonceVerification.Recommended -- the nonce is checked on the next line.
		if ( isset( $_GET['rcreset'], $_GET['_wpnonce'] ) && wp_verify_nonce( sanitize_text_field( wp_unslash( $_GET['_wpnonce'] ) ), 'rentacuenta_reset' ) ) {
			delete_transient( 'rentacuenta_login_' . get_current_user_id() );
		}
		$me = self::header( 'ajustes' );
		echo '<h2>' . esc_html__( 'Tu cuenta de arrendador', 'rentacuenta' ) . '</h2>';
		if ( RentaCuenta_Api::is_connected() && is_array( $me ) && isset( $me['user']['name'] ) ) {
			/* translators: %s: the landlord's name */
			echo '<p class="rentacuenta-connected">' . esc_html( sprintf( __( 'Conectado como %s.', 'rentacuenta' ), $me['user']['name'] ) ) . '</p>';
			if ( ! empty( $me['fakePey'] ) ) {
				echo '<p><span class="rentacuenta-test-badge">' . esc_html__( 'Modo prueba', 'rentacuenta' ) . '</span> <span class="rentacuenta-muted">' . esc_html__( 'Los pagos son simulados y no mueven dinero real.', 'rentacuenta' ) . '</span></p>';
			}
			echo '<form method="post" action="' . esc_url( admin_url( 'admin-post.php' ) ) . '">';
			wp_nonce_field( 'rentacuenta_disconnect' );
			echo '<input type="hidden" name="action" value="rentacuenta_disconnect"><button type="submit" class="button">' . esc_html__( 'Desconectar', 'rentacuenta' ) . '</button></form>';
		} else {
			if ( RentaCuenta_Api::is_connected() ) {
				echo '<div class="notice notice-warning inline"><p>' . esc_html( rentacuenta_error_message( 'SIN_CONEXION' ) ) . '</p></div>';
			}
			self::connect_form();
		}
		self::settings_form();
		echo '</div>';
	}

	/**
	 * The connect flow: celular, then code, then (new numbers only) name.
	 */
	private static function connect_form() {
		$state = get_transient( 'rentacuenta_login_' . get_current_user_id() );
		$step  = is_array( $state ) && isset( $state['step'] ) ? $state['step'] : 'phone';
		echo '<form class="rentacuenta-form" method="post" action="' . esc_url( admin_url( 'admin-post.php' ) ) . '">';
		if ( 'code' === $step ) {
			wp_nonce_field( 'rentacuenta_verify_code' );
			echo '<input type="hidden" name="action" value="rentacuenta_verify_code">';
			/* translators: %s: the phone number the code was sent to */
			echo '<p>' . esc_html( sprintf( __( 'Escribe el código de 6 dígitos que enviamos al %s.', 'rentacuenta' ), $state['phone'] ) ) . '</p>';
			echo '<p><label for="rc-code">' . esc_html__( 'Código', 'rentacuenta' ) . '</label><input id="rc-code" type="text" name="code" inputmode="numeric" autocomplete="one-time-code" maxlength="10" required></p>';
			echo '<p><button type="submit" class="button button-primary rentacuenta-primary">' . esc_html__( 'Verificar código', 'rentacuenta' ) . '</button> <a href="' . esc_url( wp_nonce_url( self::url( 'ajustes', array( 'rcreset' => 1 ) ), 'rentacuenta_reset' ) ) . '">' . esc_html__( 'Usar otro celular', 'rentacuenta' ) . '</a></p>';
		} elseif ( 'name' === $step ) {
			wp_nonce_field( 'rentacuenta_complete_signup' );
			echo '<input type="hidden" name="action" value="rentacuenta_complete_signup">';
			echo '<p>' . esc_html__( 'Es tu primera vez en RentaCuenta. ¿Cómo te llamas?', 'rentacuenta' ) . '</p>';
			echo '<p><label for="rc-name">' . esc_html__( 'Tu nombre', 'rentacuenta' ) . '</label><input id="rc-name" type="text" name="name" maxlength="120" autocomplete="name" required></p>';
			echo '<p><button type="submit" class="button button-primary rentacuenta-primary">' . esc_html__( 'Crear mi cuenta', 'rentacuenta' ) . '</button></p>';
		} else {
			wp_nonce_field( 'rentacuenta_request_code' );
			echo '<input type="hidden" name="action" value="rentacuenta_request_code">';
			echo '<p>' . esc_html__( 'Conecta tu cuenta con tu celular para cobrar rentas desde WordPress. Te enviamos un código por SMS.', 'rentacuenta' ) . '</p>';
			echo '<p><label for="rc-phone">' . esc_html__( 'Celular', 'rentacuenta' ) . '</label><input id="rc-phone" type="tel" name="phone" inputmode="tel" autocomplete="tel" placeholder="55 1234 5678" required></p>';
			echo '<p><button type="submit" class="button button-primary rentacuenta-primary">' . esc_html__( 'Conectar mi cuenta de arrendador', 'rentacuenta' ) . '</button></p>';
		}
		echo '</form>';
	}

	/**
	 * API URL and pay page.
	 */
	private static function settings_form() {
		$pages   = get_pages( array( 'post_status' => 'publish' ) );
		$current = (int) get_option( RentaCuenta_Api::OPTION_PAGE, 0 );
		echo '<h2>' . esc_html__( 'Ajustes', 'rentacuenta' ) . '</h2>';
		echo '<form class="rentacuenta-form" method="post" action="' . esc_url( admin_url( 'admin-post.php' ) ) . '">';
		wp_nonce_field( 'rentacuenta_save_settings' );
		echo '<input type="hidden" name="action" value="rentacuenta_save_settings">';
		echo '<p><label for="rc-api">' . esc_html__( 'URL del API', 'rentacuenta' ) . '</label><input id="rc-api" type="url" name="api_url" value="' . esc_attr( RentaCuenta_Api::base_url() ) . '" required>';
		echo '<span class="rentacuenta-muted">' . esc_html__( 'Normalmente no necesitas cambiarla. Si la cambias, vuelve a conectar tu cuenta.', 'rentacuenta' ) . '</span></p>';
		echo '<p><label for="rc-page">' . esc_html__( 'Página donde pagan tus inquilinos', 'rentacuenta' ) . '</label><select id="rc-page" name="pay_page_id"><option value="0">' . esc_html__( '— Ninguna (usar rentacuenta.com) —', 'rentacuenta' ) . '</option>';
		foreach ( $pages as $page ) {
			printf( '<option value="%1$d"%2$s>%3$s</option>', (int) $page->ID, selected( $current, (int) $page->ID, false ), esc_html( get_the_title( $page ) ) );
		}
		echo '</select><span class="rentacuenta-muted">' . esc_html__( 'Una página con el shortcode [rentacuenta_pagar] o el bloque "Pagar renta". Con ella, el enlace del inquilino apunta a tu sitio.', 'rentacuenta' ) . '</span></p>';
		echo '<p><button type="submit" class="button">' . esc_html__( 'Guardar ajustes', 'rentacuenta' ) . '</button></p></form>';
		echo '<h2>' . esc_html__( 'Shortcodes', 'rentacuenta' ) . '</h2><ul class="rentacuenta-muted"><li><code>[rentacuenta_pagar]</code> ' . esc_html__( 'Página de pago del inquilino (usa ?t=enlace).', 'rentacuenta' ) . '</li><li><code>[rentacuenta_reporte]</code> ' . esc_html__( 'Reporte para un banco o financiera (usa ?r=enlace; prueba con ?r=ejemplo).', 'rentacuenta' ) . '</li></ul>';
	}

	/**
	 * Save settings; a changed API URL disconnects the account (its token belongs to the old API).
	 */
	public static function handle_save_settings() {
		self::guard( 'save_settings' );
		$url = esc_url_raw( self::post( 'api_url' ), array( 'http', 'https' ) );
		if ( '' === $url || ! wp_http_validate_url( $url ) ) {
			self::fail( new WP_Error( 'DATOS_INVALIDOS', __( 'La URL del API no es válida.', 'rentacuenta' ) ), 'ajustes' );
		}
		$url = untrailingslashit( $url );
		if ( RentaCuenta_Api::base_url() !== $url ) {
			RentaCuenta_Api::set_session_token( '' );
		}
		update_option( RentaCuenta_Api::OPTION_URL, $url );
		update_option( RentaCuenta_Api::OPTION_PAGE, absint( self::post( 'pay_page_id' ) ) );
		self::flash( 'success', __( 'Ajustes guardados.', 'rentacuenta' ) );
		self::back( 'ajustes' );
	}

	/**
	 * Step 1: auth:requestCode.
	 */
	public static function handle_request_code() {
		self::guard( 'request_code' );
		$phone = rentacuenta_normalize_phone( self::post( 'phone' ) );
		if ( ! rentacuenta_is_valid_phone( $phone ) ) {
			self::fail( new WP_Error( 'TELEFONO_INVALIDO', rentacuenta_error_message( 'TELEFONO_INVALIDO' ) ), 'ajustes' );
		}
		$result = RentaCuenta_Api::call( 'auth:requestCode', array( 'phone' => $phone ) );
		if ( is_wp_error( $result ) ) {
			self::fail( $result, 'ajustes' );
		}
		set_transient(
			'rentacuenta_login_' . get_current_user_id(),
			array(
				'step'  => 'code',
				'phone' => $phone,
			),
			15 * MINUTE_IN_SECONDS
		);
		self::flash( 'info', __( 'Te enviamos un código por SMS.', 'rentacuenta' ) );
		self::back( 'ajustes' );
	}

	/**
	 * Step 2: auth:verifyCode (signed in, or a name is needed).
	 */
	public static function handle_verify_code() {
		self::guard( 'verify_code' );
		$state = get_transient( 'rentacuenta_login_' . get_current_user_id() );
		if ( ! is_array( $state ) || empty( $state['phone'] ) ) {
			self::back( 'ajustes' );
		}
		$code = rentacuenta_normalize_sms_code( self::post( 'code' ) );
		if ( '' === $code ) {
			self::fail( new WP_Error( 'CODIGO_INCORRECTO', rentacuenta_error_message( 'CODIGO_INCORRECTO' ) ), 'ajustes' );
		}
		$result = RentaCuenta_Api::call(
			'auth:verifyCode',
			array(
				'phone'       => $state['phone'],
				'code'        => $code,
				'deviceLabel' => 'WordPress ' . wp_parse_url( home_url(), PHP_URL_HOST ),
			)
		);
		if ( is_wp_error( $result ) ) {
			self::fail( $result, 'ajustes' );
		}
		if ( empty( $result['ok'] ) ) {
			$reason = isset( $result['reason'] ) ? (string) $result['reason'] : 'CODIGO_INCORRECTO';
			if ( 'CODIGO_VENCIDO' === $reason ) {
				delete_transient( 'rentacuenta_login_' . get_current_user_id() );
			}
			$message = rentacuenta_error_message( $reason );
			if ( 'CODIGO_INCORRECTO' === $reason && isset( $result['attemptsLeft'] ) ) {
				/* translators: %d: tries left */
				$message .= ' ' . sprintf( _n( 'Te queda %d intento.', 'Te quedan %d intentos.', (int) $result['attemptsLeft'], 'rentacuenta' ), (int) $result['attemptsLeft'] );
			}
			self::fail( new WP_Error( $reason, $message ), 'ajustes' );
		}
		if ( isset( $result['status'] ) && 'needsName' === $result['status'] && ! empty( $result['signupToken'] ) ) {
			set_transient(
				'rentacuenta_login_' . get_current_user_id(),
				array(
					'step'   => 'name',
					'phone'  => $state['phone'],
					'signup' => (string) $result['signupToken'],
				),
				15 * MINUTE_IN_SECONDS
			);
			self::back( 'ajustes' );
		}
		self::finish_login( $result );
	}

	/**
	 * Step 3 (new numbers only): auth:completeSignUp.
	 */
	public static function handle_complete_signup() {
		self::guard( 'complete_signup' );
		$state = get_transient( 'rentacuenta_login_' . get_current_user_id() );
		$name  = self::post( 'name' );
		if ( ! is_array( $state ) || empty( $state['signup'] ) ) {
			self::back( 'ajustes' );
		}
		if ( '' === $name || strlen( $name ) > 120 ) {
			self::fail( new WP_Error( 'DATOS_INVALIDOS', rentacuenta_error_message( 'DATOS_INVALIDOS' ) ), 'ajustes' );
		}
		$result = RentaCuenta_Api::call(
			'auth:completeSignUp',
			array(
				'signupToken' => $state['signup'],
				'name'        => $name,
				'deviceLabel' => 'WordPress ' . wp_parse_url( home_url(), PHP_URL_HOST ),
			)
		);
		if ( is_wp_error( $result ) ) {
			self::fail( $result, 'ajustes' );
		}
		self::finish_login( $result );
	}

	/**
	 * Store the session token and go to Cobros.
	 *
	 * @param array $result Result with sessionToken.
	 */
	private static function finish_login( $result ) {
		delete_transient( 'rentacuenta_login_' . get_current_user_id() );
		if ( empty( $result['sessionToken'] ) || ! is_string( $result['sessionToken'] ) ) {
			self::fail( new WP_Error( 'ERROR_SERVIDOR', rentacuenta_error_message( 'ERROR_SERVIDOR' ) ), 'ajustes' );
		}
		RentaCuenta_Api::set_session_token( $result['sessionToken'] );
		RentaCuenta_Api::forget_me();
		self::flash( 'success', __( 'Cuenta conectada.', 'rentacuenta' ) );
		self::back( 'cobros' );
	}

	/**
	 * Disconnect: auth:logOut, then forget the token even when the call fails.
	 */
	public static function handle_disconnect() {
		self::guard( 'disconnect' );
		RentaCuenta_Api::call_as_landlord( 'auth:logOut' );
		RentaCuenta_Api::forget_me();
		RentaCuenta_Api::set_session_token( '' );
		delete_transient( 'rentacuenta_login_' . get_current_user_id() );
		self::flash( 'success', __( 'Cuenta desconectada.', 'rentacuenta' ) );
		self::back( 'ajustes' );
	}

	// ------------------------------------------------------------------ admin-ajax.

	/**
	 * One endpoint, a whitelist of operations. Always JSON.
	 */
	public static function ajax() {
		if ( ! current_user_can( self::CAP ) ) {
			wp_send_json_error(
				array(
					'code'    => 'FORBIDDEN',
					'message' => __( 'No tienes permiso para hacer esto.', 'rentacuenta' ),
				),
				403
			);
		}
		check_ajax_referer( 'rentacuenta_admin', 'nonce' );
		// phpcs:ignore WordPress.Security.NonceVerification.Missing -- verified just above.
		$op = isset( $_POST['op'] ) ? sanitize_key( wp_unslash( $_POST['op'] ) ) : '';
		// phpcs:ignore WordPress.Security.NonceVerification.Missing -- verified just above.
		$id = isset( $_POST['id'] ) ? sanitize_text_field( wp_unslash( $_POST['id'] ) ) : '';
		// phpcs:ignore WordPress.Security.NonceVerification.Missing -- verified just above.
		$kind = isset( $_POST['kind'] ) ? sanitize_key( wp_unslash( $_POST['kind'] ) ) : '';
		if ( ! rentacuenta_is_valid_id( $id ) ) {
			wp_send_json_error(
				array(
					'code'    => 'DATOS_INVALIDOS',
					'message' => rentacuenta_error_message( 'DATOS_INVALIDOS' ),
				),
				400
			);
		}
		switch ( $op ) {
			case 'cobrar':
				if ( ! in_array( $kind, array( 'push', 'qr' ), true ) ) {
					wp_send_json_error(
						array(
							'code'    => 'DATOS_INVALIDOS',
							'message' => rentacuenta_error_message( 'DATOS_INVALIDOS' ),
						),
						400
					);
				}
				$result = RentaCuenta_Api::call_as_landlord(
					'payments:cobrarAhora',
					array(
						'chargeId' => $id,
						'kind'     => $kind,
					)
				);
				break;
			case 'attempt':
				$result = RentaCuenta_Api::call_as_landlord( 'attempts:get', array( 'attemptId' => $id ) );
				break;
			case 'simulate':
				$me = RentaCuenta_Api::me( true );
				if ( ! is_wp_error( $me ) && empty( $me['fakePey'] ) ) {
					$result = new WP_Error( 'SOLO_MODO_FAKE', rentacuenta_error_message( 'SOLO_MODO_FAKE' ) );
				} else {
					$result = is_wp_error( $me ) ? $me : RentaCuenta_Api::call_as_landlord( 'devtools:simulatePayment', array( 'attemptId' => $id ) );
				}
				break;
			case 'link':
				$result = RentaCuenta_Api::call_as_landlord( 'tenantLinks:getForLease', array( 'leaseId' => $id ) );
				if ( is_array( $result ) && ! empty( $result['token'] ) ) {
					$result['siteUrl'] = RentaCuenta_Api::site_pay_url( (string) $result['token'] );
				}
				break;
			default:
				wp_send_json_error(
					array(
						'code'    => 'DATOS_INVALIDOS',
						'message' => rentacuenta_error_message( 'DATOS_INVALIDOS' ),
					),
					400
				);
		}
		if ( is_wp_error( $result ) ) {
			wp_send_json_error(
				array(
					'code'    => $result->get_error_code(),
					'message' => $result->get_error_message(),
				)
			);
		}
		wp_send_json_success( $result );
	}
}
