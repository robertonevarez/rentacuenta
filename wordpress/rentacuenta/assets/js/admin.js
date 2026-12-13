/* RentaCuenta admin: Cobrar por CoDi® / Mostrar QR with polling, the simulated payment (test mode), and the tenant link. */
( function () {
	'use strict';
	var cfg = window.rentacuentaAdmin;
	if ( ! cfg ) {
		return;
	}
	var t = cfg.i18n;

	function post( op, id, kind ) {
		var body = new FormData();
		body.append( 'action', 'rentacuenta_admin' );
		body.append( 'nonce', cfg.nonce );
		body.append( 'op', op );
		body.append( 'id', id );
		if ( kind ) {
			body.append( 'kind', kind );
		}
		return fetch( cfg.ajaxUrl, { method: 'POST', credentials: 'same-origin', body: body } )
			.then( function ( r ) {
				return r.json();
			} )
			.catch( function () {
				return { success: false, data: { code: 'NET', message: t.generic } };
			} );
	}

	function errorText( res ) {
		if ( res && res.data && res.data.code === 'NO_AUTORIZADO' ) {
			return t.reconnect;
		}
		return res && res.data && res.data.message ? res.data.message : t.generic;
	}

	// ---- the payment dialog.
	var modal = document.getElementById( 'rentacuenta-modal' );
	if ( modal ) {
		var card = modal.querySelector( '.rentacuenta-modal-card' );
		var elTitle = document.getElementById( 'rentacuenta-modal-title' );
		var elAmount = document.getElementById( 'rentacuenta-modal-amount' );
		var elQr = document.getElementById( 'rentacuenta-modal-qr' );
		var elStatus = document.getElementById( 'rentacuenta-modal-status' );
		var elTimer = document.getElementById( 'rentacuenta-modal-timer' );
		var elError = document.getElementById( 'rentacuenta-modal-error' );
		var elSim = document.getElementById( 'rentacuenta-modal-sim' );
		var state = null;
		var opener = null;

		var stop = function () {
			if ( state ) {
				clearTimeout( state.poll );
				clearInterval( state.tick );
			}
		};
		var close = function () {
			var paid = state && state.paid;
			stop();
			state = null;
			modal.hidden = true;
			document.removeEventListener( 'keydown', onKey );
			if ( paid ) {
				window.location.reload();
			} else if ( opener ) {
				opener.focus();
			}
		};
		var onKey = function ( e ) {
			if ( e.key === 'Escape' ) {
				close();
			}
		};
		var showError = function ( message ) {
			elError.textContent = message;
			elError.hidden = ! message;
		};
		var countdown = function () {
			if ( ! state || ! state.expiresAt || state.done ) {
				elTimer.textContent = '';
				return;
			}
			var left = Math.max( 0, Math.round( ( state.expiresAt - Date.now() ) / 1000 ) );
			elTimer.textContent = t.expiresIn + ' ' + Math.floor( left / 60 ) + ':' + String( left % 60 ).padStart( 2, '0' );
		};
		var render = function ( a ) {
			var s = state;
			s.expiresAt = a.expiresAt || s.expiresAt;
			if ( a.status === 'paid' || a.chargeStatus === 'paid' ) {
				s.done = true;
				s.paid = true;
				elQr.hidden = true;
				elStatus.textContent = t.paid + ' · ' + t.paidNote;
				elStatus.className = 'rentacuenta-modal-status rentacuenta-paid';
				elSim.hidden = true;
			} else if ( a.status === 'expired' || ( s.expiresAt && s.expiresAt < Date.now() && a.status !== 'created' ) ) {
				s.done = true;
				elQr.hidden = true;
				elStatus.textContent = t.expired;
				elSim.hidden = true;
			} else if ( a.status === 'failed' ) {
				s.done = true;
				elQr.hidden = true;
				elStatus.textContent = a.failureCode === 'GUARD_ACCOUNT_NOT_ACTIVE' ? t.failedAcct : t.failed;
				elSim.hidden = true;
			} else if ( a.status === 'created' ) {
				elStatus.textContent = t.sending;
			} else if ( a.kind === 'qr' && a.qrString ) {
				elStatus.textContent = t.waitQr;
				if ( s.qrDrawn !== a.qrString ) {
					window.RentaCuentaQR.render( elQr, a.qrString, '' );
					s.qrDrawn = a.qrString;
				}
				elQr.hidden = false;
			} else {
				elStatus.textContent = a.kind === 'qr' ? t.sending : t.waitPush;
			}
			countdown();
		};
		var schedule = function ( s ) {
			// Every 2 s while the tab is visible; 10 s after 5 minutes without change (PORTING.md).
			var delay = Date.now() - s.lastChange > 300000 ? 10000 : 2000;
			s.poll = setTimeout( function () {
				poll( s );
			}, delay );
		};
		var poll = function ( s ) {
			if ( state !== s || s.done ) {
				return;
			}
			if ( document.hidden ) {
				schedule( s );
				return;
			}
			post( 'attempt', s.attemptId ).then( function ( res ) {
				if ( state !== s ) {
					return;
				}
				if ( ! res.success ) {
					if ( res.data && res.data.code === 'NO_AUTORIZADO' ) {
						showError( t.reconnect );
						return;
					}
					schedule( s );
					return;
				}
				var json = JSON.stringify( res.data );
				if ( json !== s.last ) {
					s.last = json;
					s.lastChange = Date.now();
					render( res.data );
				} else {
					countdown();
				}
				if ( ! s.done ) {
					schedule( s );
				}
			} );
		};

		document.addEventListener( 'visibilitychange', function () {
			if ( state && ! state.done && ! document.hidden ) {
				clearTimeout( state.poll );
				poll( state );
			}
		} );
		modal.querySelector( '.rentacuenta-modal-close' ).addEventListener( 'click', close );
		modal.addEventListener( 'click', function ( e ) {
			if ( e.target === modal ) {
				close();
			}
		} );
		modal.querySelector( '.rentacuenta-sim' ).addEventListener( 'click', function () {
			if ( ! state || ! state.attemptId ) {
				return;
			}
			var s = state;
			post( 'simulate', s.attemptId ).then( function ( res ) {
				if ( ! res.success ) {
					showError( errorText( res ) );
					return;
				}
				clearTimeout( s.poll );
				poll( s );
			} );
		} );

		document.querySelectorAll( '.rentacuenta-cobrar' ).forEach( function ( btn ) {
			btn.addEventListener( 'click', function () {
				stop();
				opener = btn;
				var kind = btn.getAttribute( 'data-kind' );
				state = { attemptId: null, last: '', lastChange: Date.now(), done: false, paid: false, qrDrawn: null };
				var s = state;
				elTitle.textContent = btn.getAttribute( 'data-label' ) || t.charge;
				elAmount.textContent = btn.getAttribute( 'data-amount' ) || '';
				elQr.hidden = true;
				elStatus.className = 'rentacuenta-modal-status';
				elStatus.textContent = t.sending;
				elTimer.textContent = '';
				showError( '' );
				elSim.hidden = ! cfg.fakePey;
				modal.hidden = false;
				document.addEventListener( 'keydown', onKey );
				card.focus();
				s.tick = setInterval( countdown, 1000 );
				post( 'cobrar', btn.getAttribute( 'data-charge' ), kind ).then( function ( res ) {
					if ( state !== s ) {
						return;
					}
					if ( ! res.success || ! res.data || ! res.data.attemptId ) {
						s.done = true;
						elStatus.textContent = '';
						elSim.hidden = true;
						showError( errorText( res ) );
						return;
					}
					s.attemptId = res.data.attemptId;
					poll( s );
				} );
			} );
		} );
	}

	// ---- the tenant link of a lease.
	function copyButton( input ) {
		var b = document.createElement( 'button' );
		b.type = 'button';
		b.className = 'button';
		b.textContent = t.copy;
		b.addEventListener( 'click', function () {
			input.select();
			var done = function () {
				b.textContent = t.copied;
				setTimeout( function () {
					b.textContent = t.copy;
				}, 1500 );
			};
			if ( navigator.clipboard && navigator.clipboard.writeText ) {
				navigator.clipboard.writeText( input.value ).then( done, function () {} );
			} else {
				document.execCommand( 'copy' );
				done();
			}
		} );
		return b;
	}
	function linkRow( label, url ) {
		var wrap = document.createElement( 'p' );
		var lab = document.createElement( 'label' );
		lab.textContent = label;
		var input = document.createElement( 'input' );
		input.type = 'text';
		input.readOnly = true;
		input.value = url;
		input.className = 'rentacuenta-link-input';
		wrap.appendChild( lab );
		wrap.appendChild( input );
		wrap.appendChild( copyButton( input ) );
		return wrap;
	}
	document.querySelectorAll( '.rentacuenta-link-btn' ).forEach( function ( btn ) {
		btn.addEventListener( 'click', function () {
			var out = btn.closest( '.rentacuenta-row' ).querySelector( '.rentacuenta-link-out' );
			out.hidden = false;
			out.textContent = t.loading;
			post( 'link', btn.getAttribute( 'data-lease' ) ).then( function ( res ) {
				out.textContent = '';
				if ( ! res.success ) {
					out.textContent = errorText( res );
					return;
				}
				if ( ! res.data || ! res.data.url ) {
					out.textContent = t.noLink;
					return;
				}
				if ( res.data.siteUrl ) {
					out.appendChild( linkRow( t.linkSite, res.data.siteUrl ) );
				}
				out.appendChild( linkRow( t.linkApp, res.data.url ) );
			} );
		} );
	} );
} )();
