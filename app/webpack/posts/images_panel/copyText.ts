// navigator.clipboard only exists on https pages, so fall back to copying a
// selection
const copySelection = ( text: string ) => {
  if ( typeof document.execCommand !== "function" ) return false;
  const focused = document.activeElement as HTMLElement | null;
  const textarea = document.createElement( "textarea" );
  textarea.value = text;
  textarea.setAttribute( "readonly", "" );
  textarea.style.position = "fixed";
  textarea.style.opacity = "0";
  document.body.appendChild( textarea );
  textarea.focus( );
  textarea.select( );
  let copied = false;
  try {
    copied = document.execCommand( "copy" );
  } catch {
    copied = false;
  }
  document.body.removeChild( textarea );
  focused?.focus( );
  return copied;
};

const copyText = async ( text: string ) => {
  if ( navigator.clipboard?.writeText ) {
    try {
      await navigator.clipboard.writeText( text );
      return true;
    } catch {
      // Permission denied; try the selection
    }
  }
  return copySelection( text );
};

export default copyText;
