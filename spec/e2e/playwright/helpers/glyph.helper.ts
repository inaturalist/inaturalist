import { expect, Page } from "@playwright/test";

// Icon fonts map their glyphs to private-use code points, which no other font
// covers. Each one the page would paint, as text or as ::before/::after
// content, is drawn to a canvas in its element's own font and compared with a
// code point no font defines. Identical pixels mean the browser shows its
// missing-glyph box there. Hidden elements are scanned too.
export async function findMissingGlyphs( page: Page ): Promise<string[]> {
  return page.evaluate( async () => {
    const UNDEFINED_CHARACTER = "\u{10FFFD}";
    const SIZE = 48;
    const canvas = document.createElement( "canvas" );
    canvas.width = SIZE;
    canvas.height = SIZE;
    const context = canvas.getContext( "2d", { willReadFrequently: true } )!;
    const draw = ( font: string, character: string ) => {
      context.clearRect( 0, 0, SIZE, SIZE );
      context.font = font;
      context.textBaseline = "middle";
      context.fillText( character, 8, SIZE / 2 );
      return context.getImageData( 0, 0, SIZE, SIZE ).data.join( "" );
    };
    const isPrivateUse = ( character: string ) => {
      const codePoint = character.codePointAt( 0 )!;
      return ( codePoint >= 0xE000 && codePoint <= 0xF8FF ) || codePoint >= 0xF0000;
    };

    const glyphIsMissing = new Map<string, boolean>();
    const missing: string[] = [];
    const check = async ( element: Element, pseudo: string | null, text: string ) => {
      for ( const character of text ) {
        if ( !isPrivateUse( character ) ) continue;
        const style = getComputedStyle( element, pseudo );
        const font = `${style.fontStyle} ${style.fontWeight} 32px ${style.fontFamily}`;
        const key = `${font}|${character}`;
        if ( !glyphIsMissing.has( key ) ) {
          // A web font used only by hidden elements has not been downloaded yet.
          await document.fonts.load( font, character ).catch( () => null );
          glyphIsMissing.set( key, draw( font, character ) === draw( font, UNDEFINED_CHARACTER ) );
        }
        if ( glyphIsMissing.get( key ) ) {
          const tag = ( element.cloneNode( false ) as Element ).outerHTML.replace( /<\/[^>]+>$/, "" );
          const codePoint = character.codePointAt( 0 )!.toString( 16 ).toUpperCase();
          missing.push( `${tag} ${pseudo || "text"} U+${codePoint} in ${style.fontFamily}` );
        }
      }
    };

    for ( const element of document.querySelectorAll( "body *" ) ) {
      for ( const pseudo of ["::before", "::after"] ) {
        const { content } = getComputedStyle( element, pseudo );
        if ( content !== "none" && content !== "normal" ) {
          await check( element, pseudo, content.replace( /^"|"$/g, "" ) );
        }
      }
      for ( const node of element.childNodes ) {
        if ( node.nodeType === Node.TEXT_NODE ) {
          await check( element, null, node.textContent || "" );
        }
      }
    }
    return missing;
  } );
}

export async function expectNoMissingGlyphs( page: Page ): Promise<void> {
  expect(
    await findMissingGlyphs( page ),
    "icons the browser would show as a missing-glyph box"
  ).toEqual( [] );
}
