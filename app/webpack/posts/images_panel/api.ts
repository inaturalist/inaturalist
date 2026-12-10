import { PostImage } from "./types";

const csrfToken = ( ) => document
  .querySelector<HTMLMetaElement>( "meta[name='csrf-token']" )?.content || "";

// PostImagesController answers { errors: [...] } for validation and rate
// limit failures; signed out, Devise answers { error: "..." }
const errorMessage = async ( response: Response ) => {
  try {
    const json = await response.json( );
    if ( Array.isArray( json.errors ) && json.errors.length > 0 ) {
      // Paperclip repeats an attachment error once per style
      return json.errors
        .filter( ( message: string, i: number ) => json.errors.indexOf( message ) === i )
        .join( "; " );
    }
    if ( typeof json.error === "string" ) return json.error;
  } catch {
    // Not JSON, e.g. a proxy's error page
  }
  return I18n.t( "doh_something_went_wrong" );
};

const uploadPostImage = async ( file: File ): Promise<PostImage> => {
  const body = new FormData( );
  body.append( "authenticity_token", csrfToken( ) );
  body.append( "file", file );
  let response: Response;
  try {
    response = await fetch( "/post_images.json", {
      method: "POST",
      headers: { Accept: "application/json" },
      credentials: "same-origin",
      body
    } );
  } catch {
    throw new Error( I18n.t( "doh_something_went_wrong" ) );
  }
  if ( !response.ok ) throw new Error( await errorMessage( response ) );
  return response.json( );
};

export default uploadPostImage;
