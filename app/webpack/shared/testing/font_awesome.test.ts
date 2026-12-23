import iconsMissingFontAwesomeBase from "./font_awesome";

describe( "iconsMissingFontAwesomeBase", ( ) => {
  it( "returns only the elements with a glyph class and no fa base class", ( ) => {
    const root = document.createElement( "div" );
    root.innerHTML = `
      <i class="fa-flag extra"></i>
      <i class="fa fa-flag"></i>
      <span class="fa-stack"><i class="fa fa-circle fa-stack-2x"></i></span>
    `;
    expect( iconsMissingFontAwesomeBase( root ) ).toEqual( ["<i class=\"fa-flag extra\">"] );
  } );
} );
