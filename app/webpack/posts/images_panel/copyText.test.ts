import copyText from "./copyText";

const setClipboard = ( clipboard: unknown ) => Object.defineProperty(
  navigator,
  "clipboard",
  { value: clipboard, configurable: true }
);

describe( "copyText", ( ) => {
  afterEach( ( ) => {
    setClipboard( undefined );
    delete ( document as unknown as { execCommand?: unknown } ).execCommand;
  } );

  it( "writes to the clipboard", async ( ) => {
    const writeText = jest.fn( ( ) => Promise.resolve( ) );
    setClipboard( { writeText } );
    await expect( copyText( "snippet" ) ).resolves.toBe( true );
    expect( writeText ).toHaveBeenCalledWith( "snippet" );
  } );

  // navigator.clipboard only exists on https pages
  it( "copies a selection when there is no clipboard API", async ( ) => {
    let selected = "";
    document.execCommand = jest.fn( ( ) => {
      selected = ( document.activeElement as HTMLTextAreaElement ).value;
      return true;
    } );
    await expect( copyText( "snippet" ) ).resolves.toBe( true );
    expect( document.execCommand ).toHaveBeenCalledWith( "copy" );
    expect( selected ).toBe( "snippet" );
    expect( document.querySelector( "textarea" ) ).toBeNull( );
  } );

  it( "copies a selection when the clipboard refuses", async ( ) => {
    setClipboard( { writeText: jest.fn( ( ) => Promise.reject( new Error( "denied" ) ) ) } );
    document.execCommand = jest.fn( ( ) => true );
    await expect( copyText( "snippet" ) ).resolves.toBe( true );
  } );

  it( "reports when nothing could be copied", async ( ) => {
    await expect( copyText( "snippet" ) ).resolves.toBe( false );
  } );
} );
