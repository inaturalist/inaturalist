/* global attachUpdateHoverCards */

const dialog = document.querySelector<HTMLDialogElement>( "[data-notifications-confirm]" );

document.querySelector( "[data-notifications-open-confirm]" )
  ?.addEventListener( "click", ( ) => dialog?.showModal( ) );

attachUpdateHoverCards( document.querySelector( ".notifications-page__list" ) );
