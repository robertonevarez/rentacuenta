/* RentaCuenta: editor script of the dynamic "Pagar renta" block (no build step; the front end is rendered by PHP). */
( function ( wp ) {
	var el = wp.element.createElement;
	var __ = wp.i18n.__;
	wp.blocks.registerBlockType( 'rentacuenta/pagar', {
		edit: function ( props ) {
			var blockProps = wp.blockEditor.useBlockProps( { className: 'rentacuenta-editor-preview' } );
			return el(
				wp.element.Fragment,
				null,
				el(
					wp.blockEditor.InspectorControls,
					null,
					el(
						wp.components.PanelBody,
						{ title: __( 'Ajustes', 'rentacuenta' ) },
						el( wp.components.TextControl, {
							label: __( 'Título (opcional)', 'rentacuenta' ),
							value: props.attributes.titulo,
							onChange: function ( value ) {
								props.setAttributes( { titulo: value } );
							},
						} )
					)
				),
				el(
					'div',
					blockProps,
					props.attributes.titulo ? el( 'strong', null, props.attributes.titulo ) : null,
					el( 'p', null, __( 'Pagar renta con CoDi®', 'rentacuenta' ) ),
					el( 'p', null, __( 'Tu inquilino abre esta página con el enlace que le compartiste (?t=…) y paga con CoDi® o con QR.', 'rentacuenta' ) )
				)
			);
		},
		save: function () {
			return null;
		},
	} );
} )( window.wp );
