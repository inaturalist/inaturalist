const OPEN = "blog-landing-search--open";

const enhanceLandingSearch = ( form: HTMLFormElement ) => {
  const input = form.querySelector<HTMLInputElement>( "input[name=q]" );
  const button = form.querySelector<HTMLButtonElement>( "button[type=submit]" );
  if ( !input || !button ) return;

  const setOpen = ( open: boolean ) => {
    form.classList.toggle( OPEN, open );
    button.setAttribute( "aria-expanded", String( open ) );
  };

  form.classList.add( "blog-landing-search--collapsible" );
  button.setAttribute( "aria-controls", input.id );
  setOpen( false );

  form.addEventListener( "submit", e => {
    if ( input.value.trim( ) ) return;
    e.preventDefault( );
    setOpen( true );
    input.focus( );
  } );

  form.addEventListener( "keydown", e => {
    if ( e.key !== "Escape" ) return;
    setOpen( false );
    button.focus( );
  } );

  form.addEventListener( "mouseenter", ( ) => setOpen( true ) );

  form.addEventListener( "mouseleave", ( ) => {
    if ( form.contains( document.activeElement ) || input.value.trim( ) ) return;
    setOpen( false );
  } );

  form.addEventListener( "focusout", e => {
    if ( form.contains( e.relatedTarget as Node | null ) || input.value.trim( ) ) return;
    setOpen( false );
  } );
};

export default enhanceLandingSearch;
