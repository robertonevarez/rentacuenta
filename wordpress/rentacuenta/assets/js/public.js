/* RentaCuenta: the tenant pay experience. Talks only to this site's REST routes (rentacuenta/v1), never to the API directly. */
( function () {
	'use strict';

	var SHORT_MONTHS = [ 'ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic' ];

	function money( centavos ) {
		var n = Math.abs( Math.round( Number( centavos ) || 0 ) );
		var pesos = Math.floor( n / 100 ).toString().replace( /\B(?=(\d{3})+(?!\d))/g, ',' );
		return ( centavos < 0 ? '-' : '' ) + '$' + pesos + '.' + String( n % 100 ).padStart( 2, '0' );
	}
	function dateText( d ) {
		var m = /^(\d{4})-(\d{2})-(\d{2})$/.exec( d || '' );
		return m ? Number( m[ 3 ] ) + ' ' + SHORT_MONTHS[ Number( m[ 2 ] ) - 1 ] + ' ' + m[ 1 ] : '';
	}
	function h( tag, props, children ) {
		var node = document.createElement( tag );
		Object.keys( props || {} ).forEach( function ( k ) {
			if ( k === 'text' ) {
				node.textContent = props[ k ];
			} else if ( k === 'class' ) {
				node.className = props[ k ];
			} else if ( k.indexOf( 'on' ) === 0 ) {
				node.addEventListener( k.slice( 2 ), props[ k ] );
			} else {
				node.setAttribute( k, props[ k ] );
			}
		} );
		( children || [] ).forEach( function ( c ) {
			if ( c ) {
				node.appendChild( c );
			}
		} );
		return node;
	}
	function stateOf( c ) {
		if ( c.status === 'paid' ) {
			return c.paidVia === 'declared' ? 'declared' : 'paid';
		}
		return c.status === 'late' ? 'late' : 'pending';
	}

	function init( root ) {
		var cfg;
		try {
			cfg = JSON.parse( root.getAttribute( 'data-config' ) );
		} catch ( e ) {
			return;
		}
		var t = cfg.i18n;
		var current = null; // The running payment: { chargeId, kind, attemptId, ... }.

		function api( route, body ) {
			return fetch( cfg.rest + '/' + route, {
				method: 'POST',
				credentials: 'same-origin',
				headers: { 'Content-Type': 'application/json', 'X-WP-Nonce': cfg.nonce },
				body: JSON.stringify( body ),
			} )
				.then( function ( r ) {
					return r.json().catch( function () {
						return {};
					} );
				} )
				.then( function ( json ) {
					if ( json && json.ok === true ) {
						return json;
					}
					return { ok: false, code: json && json.code, message: json && json.message ? json.message : t.generic };
				} )
				.catch( function () {
					return { ok: false, message: t.generic };
				} );
		}
		function show( nodes ) {
			stopPolling();
			while ( root.firstChild ) {
				root.removeChild( root.firstChild );
			}
			nodes.forEach( function ( n ) {
				root.appendChild( n );
			} );
		}
		function stopPolling() {
			if ( current ) {
				clearTimeout( current.poll );
				clearInterval( current.tick );
			}
		}

		// ---- the page.
		function load() {
			show( [ h( 'p', { class: 'rentacuenta-muted', text: t.loading } ) ] );
			current = null;
			api( 'tenant', { token: cfg.token } ).then( function ( res ) {
				if ( ! res.ok ) {
					show( [ h( 'p', { class: 'rentacuenta-error', role: 'alert', text: res.message } ) ] );
					return;
				}
				var d = res.value;
				if ( ! d || d.status !== 'ok' ) {
					show( [ h( 'p', { class: 'rentacuenta-error', role: 'alert', text: t.unavailable } ) ] );
					return;
				}
				renderPage( d );
			} );
		}

		function payButtons( chargeId, amount, label ) {
			return h( 'div', { class: 'rentacuenta-actions' }, [
				h( 'button', {
					type: 'button',
					class: 'rentacuenta-button rentacuenta-button-primary',
					text: t.payCodi,
					onclick: function () {
						startPayment( chargeId, 'push', amount, label );
					},
				} ),
				h( 'button', {
					type: 'button',
					class: 'rentacuenta-button rentacuenta-button-secondary',
					text: t.payQr,
					onclick: function () {
						startPayment( chargeId, 'qr', amount, label );
					},
				} ),
			] );
		}

		function renderPage( d ) {
			var nodes = [];
			var intro = t.hello + ', ' + d.tenantFirstName;
			nodes.push( h( 'p', { class: 'rentacuenta-eyebrow', text: intro } ) );
			nodes.push( h( 'p', { class: 'rentacuenta-muted', text: t.for.replace( '%1$s', d.unitLabel ).replace( '%2$s', d.landlordFirstName ) } ) );
			var c = d.currentCharge;
			if ( c ) {
				var label = c.periodLabel;
				var open = c.latestAttempt && ( c.latestAttempt.status === 'created' || c.latestAttempt.status === 'pending' ) && c.payable;
				var box = h( 'div', { class: 'rentacuenta-charge' }, [
					h( 'p', { class: 'rentacuenta-muted', text: label } ),
					h( 'p', { class: 'rentacuenta-amount-xl', text: money( c.amountCentavos ) } ),
					h( 'p', { class: 'rentacuenta-state rentacuenta-state-' + stateOf( c ), text: t.states[ stateOf( c ) ] + ' · ' + t.dueOn + ' ' + dateText( c.dueDate ) } ),
				] );
				if ( c.payable && c.status !== 'paid' ) {
					box.appendChild( payButtons( c._id, money( c.amountCentavos ), label ) );
					box.appendChild( h( 'p', { class: 'rentacuenta-fine', text: t.hintPush } ) );
				} else if ( c.status !== 'paid' ) {
					box.appendChild( h( 'p', { class: 'rentacuenta-fine', text: t.ended } ) );
				}
				nodes.push( box );
				if ( open ) {
					// Resume a request that is already on its way.
					nodes = null;
					resume( c, label, c.latestAttempt );
					return;
				}
			}
			if ( d.extras && d.extras.length ) {
				nodes.push( h( 'h3', { class: 'rentacuenta-section', text: t.otherCharges } ) );
				var list = h( 'ul', { class: 'rentacuenta-list' } );
				d.extras.forEach( function ( x ) {
					var li = h( 'li', {}, [
						h( 'div', { class: 'rentacuenta-row-main' }, [
							h( 'strong', { text: x.label } ),
							h( 'span', { class: 'rentacuenta-muted', text: t.dueOn + ' ' + dateText( x.dueDate ) } ),
						] ),
						h( 'span', { class: 'rentacuenta-amount', text: money( x.amountCentavos ) } ),
					] );
					li.appendChild( payButtons( x._id, money( x.amountCentavos ), x.label ) );
					list.appendChild( li );
				} );
				nodes.push( list );
			}
			nodes.push( h( 'h3', { class: 'rentacuenta-section', text: t.history } ) );
			if ( d.history && d.history.length ) {
				var hist = h( 'ul', { class: 'rentacuenta-list' } );
				d.history.forEach( function ( x ) {
					hist.appendChild(
						h( 'li', {}, [
							h( 'div', { class: 'rentacuenta-row-main' }, [
								h( 'span', { text: x.kind === 'rent' ? x.periodLabel : x.label || x.periodLabel } ),
								h( 'span', { class: 'rentacuenta-state rentacuenta-state-' + stateOf( x ), text: t.states[ stateOf( x ) ] } ),
							] ),
							h( 'span', { class: 'rentacuenta-amount', text: money( x.amountCentavos ) } ),
						] )
					);
				} );
				nodes.push( hist );
			} else {
				nodes.push( h( 'p', { class: 'rentacuenta-muted', text: t.noHistory } ) );
			}
			show( nodes );
		}

		// ---- a payment in progress (push or QR).
		function startPayment( chargeId, kind, amount, label ) {
			show( [ h( 'p', { class: 'rentacuenta-muted', text: t.sending } ) ] );
			api( 'pay', { token: cfg.token, chargeId: chargeId, kind: kind } ).then( function ( res ) {
				if ( ! res.ok ) {
					show( [
						h( 'p', { class: 'rentacuenta-error', role: 'alert', text: res.message } ),
						h( 'button', { type: 'button', class: 'rentacuenta-button rentacuenta-button-secondary', text: t.close, onclick: load } ),
					] );
					return;
				}
				attemptView( { chargeId: chargeId, kind: kind, amount: amount, label: label, attemptId: res.value.attemptId } );
			} );
		}
		function resume( charge, label, attempt ) {
			attemptView( { chargeId: charge._id, kind: attempt.kind, amount: money( charge.amountCentavos ), label: label, attemptId: attempt._id, expiresAt: attempt.expiresAt, qrString: attempt.qrString } );
		}
		function attemptView( p ) {
			var mark = h( 'div', { class: 'rentacuenta-mark', hidden: 'hidden', 'aria-hidden': 'true', text: '✓' } );
			var qr = h( 'div', { class: 'rentacuenta-qr', hidden: 'hidden' } );
			var status = h( 'p', { class: 'rentacuenta-modal-status', 'aria-live': 'polite', text: t.sending } );
			var timer = h( 'p', { class: 'rentacuenta-muted' } );
			var actions = h( 'div', { class: 'rentacuenta-actions' } );
			show( [
				h( 'div', { class: 'rentacuenta-charge' }, [
					h( 'p', { class: 'rentacuenta-muted', text: p.label } ),
					h( 'p', { class: 'rentacuenta-amount-xl', text: p.amount } ),
					mark,
					qr,
					status,
					timer,
					actions,
				] ),
			] );
			var s = { poll: null, tick: null, last: '', lastChange: Date.now(), done: false, expiresAt: p.expiresAt || null, qrDrawn: null };
			current = s;
			function finish( text, retry ) {
				s.done = true;
				qr.hidden = true;
				timer.textContent = '';
				status.textContent = text;
				actions.appendChild( h( 'button', { type: 'button', class: 'rentacuenta-button rentacuenta-button-' + ( retry ? 'primary' : 'secondary' ), text: retry ? t.retry : t.close, onclick: load } ) );
			}
			function countdown() {
				if ( ! s.expiresAt || s.done ) {
					return;
				}
				var left = Math.max( 0, Math.round( ( s.expiresAt - Date.now() ) / 1000 ) );
				timer.textContent = t.expiresIn + ' ' + Math.floor( left / 60 ) + ':' + String( left % 60 ).padStart( 2, '0' );
			}
			function render( a ) {
				s.expiresAt = a.expiresAt || s.expiresAt;
				if ( a.status === 'paid' || a.chargeStatus === 'paid' ) {
					s.done = true;
					qr.hidden = true;
					timer.textContent = '';
					mark.hidden = false;
					status.textContent = t.paid + ' · ' + t.paidNote;
					status.className = 'rentacuenta-modal-status rentacuenta-paid';
					actions.appendChild( h( 'button', { type: 'button', class: 'rentacuenta-button rentacuenta-button-secondary', text: t.close, onclick: load } ) );
				} else if ( a.status === 'expired' || ( s.expiresAt && s.expiresAt < Date.now() && a.status !== 'created' ) ) {
					finish( t.expired, true );
				} else if ( a.status === 'failed' ) {
					finish( a.failureCode === 'GUARD_ACCOUNT_NOT_ACTIVE' ? t.failedAcct : t.failed, true );
				} else if ( a.kind === 'qr' && a.qrString ) {
					status.textContent = t.waitQr;
					if ( s.qrDrawn !== a.qrString ) {
						window.RentaCuentaQR.render( qr, a.qrString, t.payQr );
						s.qrDrawn = a.qrString;
					}
					qr.hidden = false;
				} else {
					status.textContent = a.kind === 'qr' ? t.sending : t.waitPush;
				}
				countdown();
			}
			function schedule() {
				var delay = Date.now() - s.lastChange > 300000 ? 10000 : 2000;
				s.poll = setTimeout( poll, delay );
			}
			function poll() {
				if ( current !== s || s.done ) {
					return;
				}
				if ( document.hidden ) {
					schedule();
					return;
				}
				api( 'attempt', { token: cfg.token, attemptId: p.attemptId } ).then( function ( res ) {
					if ( current !== s ) {
						return;
					}
					if ( ! res.ok ) {
						schedule();
						return;
					}
					if ( res.value === null ) {
						finish( t.unavailable, false );
						return;
					}
					var json = JSON.stringify( res.value );
					if ( json !== s.last ) {
						s.last = json;
						s.lastChange = Date.now();
						render( res.value );
					}
					if ( ! s.done ) {
						schedule();
					}
				} );
			}
			s.tick = setInterval( countdown, 1000 );
			document.addEventListener( 'visibilitychange', function onVis() {
				if ( current !== s ) {
					document.removeEventListener( 'visibilitychange', onVis );
				} else if ( ! s.done && ! document.hidden ) {
					clearTimeout( s.poll );
					poll();
				}
			} );
			poll();
		}

		load();
	}

	document.querySelectorAll( '.rentacuenta-app[data-config]' ).forEach( init );
} )();
