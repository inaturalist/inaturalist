interface InsertOptions {
  // Ignore the cursor and append: a textarea that was never focused reports
  // its cursor at the start
  atEnd?: boolean;
}

// Inserts text on its own line, replacing any selection
const insertAtCursor = (
  textarea: HTMLTextAreaElement,
  text: string,
  { atEnd = false }: InsertOptions = {}
) => {
  const { value } = textarea;
  const start = atEnd ? value.length : textarea.selectionStart;
  const end = atEnd ? value.length : textarea.selectionEnd;
  const before = value.slice( 0, start );
  const after = value.slice( end );
  const insertion = ( before === "" || before.endsWith( "\n" ) ? "" : "\n" )
    + text
    + ( after.startsWith( "\n" ) ? "" : "\n" );

  textarea.focus( );
  textarea.setSelectionRange( start, end );
  // execCommand is deprecated but is the only insertion the browser's undo
  // remembers. It fires its own input event.
  const inserted = typeof document.execCommand === "function"
    && document.execCommand( "insertText", false, insertion );
  if ( inserted ) return;

  textarea.setRangeText( insertion, start, end );
  const cursor = start + insertion.length;
  textarea.setSelectionRange( cursor, cursor );
  textarea.dispatchEvent( new Event( "input", { bubbles: true } ) );
};

export default insertAtCursor;
