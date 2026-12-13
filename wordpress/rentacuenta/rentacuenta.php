<?php
/**
 * Plugin Name:       RentaCuenta para WordPress
 * Plugin URI:        https://rentacuenta.com
 * Description:       Cobra la renta por CoDi® desde WordPress, deja que tus inquilinos paguen desde tu sitio y comparte un reporte de historial de renta con un banco o una financiera. Tu renta cuenta.
 * Version:           1.0.0
 * Requires at least: 6.4
 * Requires PHP:      8.0
 * Author:            RentaCuenta
 * Author URI:        https://rentacuenta.com
 * License:           GPLv2 or later
 * License URI:       https://www.gnu.org/licenses/gpl-2.0.html
 * Text Domain:       rentacuenta
 * Domain Path:       /languages
 *
 * @package RentaCuenta
 */

defined( 'ABSPATH' ) || exit;

define( 'RENTACUENTA_VERSION', '1.0.0' );
define( 'RENTACUENTA_FILE', __FILE__ );
define( 'RENTACUENTA_DIR', plugin_dir_path( __FILE__ ) );
define( 'RENTACUENTA_URL', plugin_dir_url( __FILE__ ) );

require_once RENTACUENTA_DIR . 'includes/helpers.php';
require_once RENTACUENTA_DIR . 'includes/class-rentacuenta-api.php';
require_once RENTACUENTA_DIR . 'includes/class-rentacuenta-rest.php';
require_once RENTACUENTA_DIR . 'includes/class-rentacuenta-frontend.php';

RentaCuenta_Rest::init();
RentaCuenta_Frontend::init();

if ( is_admin() ) {
	require_once RENTACUENTA_DIR . 'includes/class-rentacuenta-admin.php';
	RentaCuenta_Admin::init();
}
