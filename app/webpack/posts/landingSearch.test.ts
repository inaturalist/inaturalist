import enhanceLandingSearch from "./landingSearch";

const setup = ( ) => {
  document.body.innerHTML = `
    <form class="blog-landing-search" action="/blog/search" method="get">
      <label for="q">Search</label>
      <input id="q" name="q" type="search">
      <button type="submit">Search</button>
    </form>
    <a href="/elsewhere">Elsewhere</a>
  `;
  const form = document.querySelector( "form" ) as HTMLFormElement;
  const input = form.querySelector( "input" ) as HTMLInputElement;
  const button = form.querySelector( "button" ) as HTMLButtonElement;
  enhanceLandingSearch( form );
  const submitted = jest.fn( );
  form.addEventListener( "submit", e => {
    if ( !e.defaultPrevented ) submitted( );
    e.preventDefault( );
  } );
  return {
    form, input, button, submitted
  };
};

const isOpen = ( form: HTMLFormElement ) => form.classList.contains( "blog-landing-search--open" );

describe( "enhanceLandingSearch", ( ) => {
  it( "starts collapsed", ( ) => {
    const { form, button } = setup( );
    expect( form.classList ).toContain( "blog-landing-search--collapsible" );
    expect( isOpen( form ) ).toBe( false );
    expect( button.getAttribute( "aria-expanded" ) ).toBe( "false" );
    expect( button.getAttribute( "aria-controls" ) ).toBe( "q" );
  } );

  it( "opens and focuses the input instead of submitting when empty", ( ) => {
    const {
      form, input, button, submitted
    } = setup( );
    button.click( );
    expect( submitted ).not.toHaveBeenCalled( );
    expect( isOpen( form ) ).toBe( true );
    expect( button.getAttribute( "aria-expanded" ) ).toBe( "true" );
    expect( document.activeElement ).toBe( input );
  } );

  it( "submits once there's a search phrase", ( ) => {
    const { input, button, submitted } = setup( );
    button.click( );
    input.value = "frogs";
    button.click( );
    expect( submitted ).toHaveBeenCalledTimes( 1 );
  } );

  it( "keeps a blank phrase from submitting", ( ) => {
    const { input, button, submitted } = setup( );
    button.click( );
    input.value = "   ";
    button.click( );
    expect( submitted ).not.toHaveBeenCalled( );
  } );

  it( "collapses on Escape and returns focus to the button", ( ) => {
    const { form, input, button } = setup( );
    button.click( );
    input.dispatchEvent( new KeyboardEvent( "keydown", { key: "Escape", bubbles: true } ) );
    expect( isOpen( form ) ).toBe( false );
    expect( document.activeElement ).toBe( button );
  } );

  it( "collapses when focus leaves an empty field", ( ) => {
    const { form, button } = setup( );
    button.click( );
    ( document.querySelector( "a" ) as HTMLAnchorElement ).focus( );
    expect( isOpen( form ) ).toBe( false );
  } );

  it( "stays open when focus leaves a field with a phrase in it", ( ) => {
    const { form, input, button } = setup( );
    button.click( );
    input.value = "frogs";
    ( document.querySelector( "a" ) as HTMLAnchorElement ).focus( );
    expect( isOpen( form ) ).toBe( true );
  } );

  it( "opens on hover without taking focus", ( ) => {
    const { form, button } = setup( );
    form.dispatchEvent( new MouseEvent( "mouseenter" ) );
    expect( isOpen( form ) ).toBe( true );
    expect( button.getAttribute( "aria-expanded" ) ).toBe( "true" );
    expect( document.activeElement ).toBe( document.body );
  } );

  it( "closes when the pointer leaves an empty, unfocused field", ( ) => {
    const { form } = setup( );
    form.dispatchEvent( new MouseEvent( "mouseenter" ) );
    form.dispatchEvent( new MouseEvent( "mouseleave" ) );
    expect( isOpen( form ) ).toBe( false );
  } );

  it( "stays open when the pointer leaves while the field has focus", ( ) => {
    const { form, input } = setup( );
    form.dispatchEvent( new MouseEvent( "mouseenter" ) );
    input.focus( );
    form.dispatchEvent( new MouseEvent( "mouseleave" ) );
    expect( isOpen( form ) ).toBe( true );
  } );

  it( "stays open when the pointer leaves a field with a phrase in it", ( ) => {
    const { form, input } = setup( );
    form.dispatchEvent( new MouseEvent( "mouseenter" ) );
    input.value = "frogs";
    form.dispatchEvent( new MouseEvent( "mouseleave" ) );
    expect( isOpen( form ) ).toBe( true );
  } );

  it( "stays open when focus moves from the input to the button", ( ) => {
    const { form, button } = setup( );
    button.click( );
    button.focus( );
    expect( isOpen( form ) ).toBe( true );
  } );
} );
