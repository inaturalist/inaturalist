import { useEffect, useRef } from "react";

export interface Flusher {
  // Something still has to be saved before the form can be submitted
  pending: ( ) => boolean;
  // Saves it; false when it couldn't be saved
  flush: ( ) => Promise<boolean>;
}

const SUBMIT_BUTTONS = "input[type='submit'], button[type='submit'], button:not([type])";

// Holds a submit of the form until the flusher has saved, then submits again
// with the same button.
//
// The listener is on document in the capture phase so it runs before the
// form's own handlers and jquery-ujs, which disables the submit buttons 13 ms
// after any submit it sees. A disabled button doesn't send its `commit`
// value, and PostsController uses that to tell Publish from Save draft. The
// submit is replayed with a click for the same reason.
const useSubmitFlush = ( form: HTMLFormElement | null, flusher: Flusher ) => {
  const latest = useRef( flusher );
  latest.current = flusher;

  useEffect( ( ) => {
    let lastClicked: HTMLElement | null = null;
    let replaying = false;

    const onClick = ( e: MouseEvent ) => {
      const clicked = ( e.target as Element | null )?.closest<HTMLElement>( SUBMIT_BUTTONS );
      if ( clicked && form?.contains( clicked ) ) lastClicked = clicked;
    };

    const onSubmit = ( e: Event ) => {
      if ( !form || e.target !== form || replaying || !latest.current.pending( ) ) return;
      e.preventDefault( );
      e.stopImmediatePropagation( );
      const submitter = ( e as SubmitEvent ).submitter
        || lastClicked
        || form.querySelector<HTMLElement>( SUBMIT_BUTTONS );
      latest.current.flush( ).then( saved => {
        if ( !saved || !submitter ) return;
        replaying = true;
        try {
          submitter.click( );
        } finally {
          replaying = false;
        }
      } );
    };

    document.addEventListener( "click", onClick, true );
    document.addEventListener( "submit", onSubmit, true );
    return ( ) => {
      document.removeEventListener( "click", onClick, true );
      document.removeEventListener( "submit", onSubmit, true );
    };
  }, [form] );
};

export default useSubmitFlush;
