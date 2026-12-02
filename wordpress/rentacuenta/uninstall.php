<?php
/**
 * Removes the plugin's data. The landlord's session token is deleted from this site; the account
 * itself stays in RentaCuenta (use "Desconectar" first to also close the session there).
 *
 * @package RentaCuenta
 */

defined( 'WP_UNINSTALL_PLUGIN' ) || exit;

delete_option( 'rentacuenta_api_url' );
delete_option( 'rentacuenta_session_token' );
delete_option( 'rentacuenta_pay_page_id' );

global $wpdb;
// Transients: notices, sign-in steps, cached account and rate limit counters.
$wpdb->query( "DELETE FROM {$wpdb->options} WHERE option_name LIKE '\_transient\_rentacuenta\_%' OR option_name LIKE '\_transient\_timeout\_rentacuenta\_%'" ); // phpcs:ignore WordPress.DB.DirectDatabaseQuery, WordPress.DB.PreparedSQL.InterpolatedNotPrepared
