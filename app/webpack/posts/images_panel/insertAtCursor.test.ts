import insertAtCursor from "./insertAtCursor";

const textareaWith = ( value: string, start = 0, end = start ) => {
  const textarea = document.createElement( "textarea" );
  document.body.appendChild( textarea );
  textarea.value = value;
  textarea.setSelectionRange( start, end );
  return textarea;
};

describe( "insertAtCursor", ( ) => {
  afterEach( ( ) => {
    document.body.innerHTML = "";
  } );

  it( "inserts into an empty textarea, followed by a line break", ( ) => {
    const textarea = textareaWith( "" );
    insertAtCursor( textarea, "<div>snippet</div>" );
    expect( textarea.value ).toBe( "<div>snippet</div>\n" );
  } );

  it( "puts the text on its own line when the cursor is inside a line", ( ) => {
    const textarea = textareaWith( "<p>One</p><p>Two</p>", 10 );
    insertAtCursor( textarea, "<div>snippet</div>" );
    expect( textarea.value ).toBe( "<p>One</p>\n<div>snippet</div>\n<p>Two</p>" );
  } );

  it( "doesn't add line breaks that are already there", ( ) => {
    const textarea = textareaWith( "<p>One</p>\n\n<p>Two</p>", 11 );
    insertAtCursor( textarea, "<div>snippet</div>" );
    expect( textarea.value ).toBe( "<p>One</p>\n<div>snippet</div>\n<p>Two</p>" );
  } );

  it( "replaces the selection", ( ) => {
    const textarea = textareaWith( "<p>One</p>\n[image 1]\n<p>Two</p>", 11, 20 );
    insertAtCursor( textarea, "<div>snippet</div>" );
    expect( textarea.value ).toBe( "<p>One</p>\n<div>snippet</div>\n<p>Two</p>" );
  } );

  it( "leaves the cursor after the inserted text and focuses the textarea", ( ) => {
    const textarea = textareaWith( "<p>One</p>\n<p>Two</p>", 11 );
    insertAtCursor( textarea, "<div>snippet</div>" );
    expect( textarea.selectionStart ).toBe( "<p>One</p>\n<div>snippet</div>\n".length );
    expect( textarea.selectionEnd ).toBe( textarea.selectionStart );
    expect( document.activeElement ).toBe( textarea );
  } );

  it( "appends at the end when asked to, wherever the cursor is", ( ) => {
    const textarea = textareaWith( "<p>One</p>", 0 );
    insertAtCursor( textarea, "<div>snippet</div>", { atEnd: true } );
    expect( textarea.value ).toBe( "<p>One</p>\n<div>snippet</div>\n" );
  } );

  it( "fires an input event so other scripts see the change", ( ) => {
    const textarea = textareaWith( "" );
    const onInput = jest.fn( );
    textarea.addEventListener( "input", onInput );
    insertAtCursor( textarea, "<div>snippet</div>" );
    expect( onInput ).toHaveBeenCalledTimes( 1 );
  } );

  it( "inserts through the browser's own editing when it can, so undo works", ( ) => {
    const textarea = textareaWith( "<p>One</p>", 10 );
    const execCommand = jest.fn( ( ) => true );
    document.execCommand = execCommand;
    try {
      insertAtCursor( textarea, "<div>snippet</div>" );
      expect( execCommand ).toHaveBeenCalledWith( "insertText", false, "\n<div>snippet</div>\n" );
      // The mock doesn't edit; the fallback must not have run on top of it
      expect( textarea.value ).toBe( "<p>One</p>" );
    } finally {
      delete ( document as unknown as { execCommand?: unknown } ).execCommand;
    }
  } );
} );
