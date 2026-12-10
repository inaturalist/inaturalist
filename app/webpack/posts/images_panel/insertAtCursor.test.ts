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

  it.each( [
    ["into an empty textarea, followed by a line break", "", 0, "<div>snippet</div>\n"],
    ["on its own line when the cursor is inside a line", "<p>One</p><p>Two</p>", 10,
      "<p>One</p>\n<div>snippet</div>\n<p>Two</p>"],
    ["without adding line breaks that are already there", "<p>One</p>\n\n<p>Two</p>", 11,
      "<p>One</p>\n<div>snippet</div>\n<p>Two</p>"]
  ] )( "inserts %s", ( _, value, cursor, expected ) => {
    const textarea = textareaWith( value, cursor );
    insertAtCursor( textarea, "<div>snippet</div>" );
    expect( textarea.value ).toBe( expected );
  } );

  it( "replaces the selection", ( ) => {
    const textarea = textareaWith( "<p>One</p>\n[image 1]\n<p>Two</p>", 11, 20 );
    insertAtCursor( textarea, "<div>snippet</div>" );
    expect( textarea.value ).toBe( "<p>One</p>\n<div>snippet</div>\n<p>Two</p>" );
  } );

  it( "leaves the cursor after the inserted text, focuses the textarea and fires an input event", ( ) => {
    const textarea = textareaWith( "<p>One</p>\n<p>Two</p>", 11 );
    const onInput = jest.fn( );
    textarea.addEventListener( "input", onInput );
    insertAtCursor( textarea, "<div>snippet</div>" );
    expect( textarea.selectionStart ).toBe( "<p>One</p>\n<div>snippet</div>\n".length );
    expect( textarea.selectionEnd ).toBe( textarea.selectionStart );
    expect( document.activeElement ).toBe( textarea );
    expect( onInput ).toHaveBeenCalledTimes( 1 );
  } );

  it( "appends at the end when asked to, wherever the cursor is", ( ) => {
    const textarea = textareaWith( "<p>One</p>", 0 );
    insertAtCursor( textarea, "<div>snippet</div>", { atEnd: true } );
    expect( textarea.value ).toBe( "<p>One</p>\n<div>snippet</div>\n" );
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
