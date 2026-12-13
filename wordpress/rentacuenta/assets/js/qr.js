/* RentaCuenta: draws a QR in the browser from the CoDi® string. Uses the vendored qrcode-generator (MIT). */
( function ( window ) {
	'use strict';
	window.RentaCuentaQR = {
		/**
		 * @param {HTMLElement} container Element to fill.
		 * @param {string}      text      The QR string from the API.
		 * @param {string}      alt       Accessible description.
		 */
		render: function ( container, text, alt ) {
			while ( container.firstChild ) {
				container.removeChild( container.firstChild );
			}
			if ( ! text || typeof window.qrcode !== 'function' ) {
				return;
			}
			var qr = window.qrcode( 0, 'M' );
			qr.addData( String( text ) );
			qr.make();
			var img = document.createElement( 'img' );
			img.src = qr.createDataURL( 6, 4 );
			img.alt = alt || '';
			img.width = 280;
			img.height = 280;
			container.appendChild( img );
		},
	};
} )( window );
