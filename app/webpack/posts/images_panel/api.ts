import { ImageFields, PostImage } from "./types";

const csrfToken = ( ) => document
  .querySelector<HTMLMetaElement>( "meta[name='csrf-token']" )?.content || "";

// PostImagesController answers { errors: [...] } for validation and rate
// limit failures and { error: "..." } for 403 and 404
const errorMessage = async ( response: Response ) => {
  try {
    const json = await response.json( );
    if ( Array.isArray( json.errors ) && json.errors.length > 0 ) return json.errors.join( " " );
    if ( typeof json.error === "string" ) return json.error;
  } catch {
    // Not JSON, e.g. a proxy's error page
  }
  return I18n.t( "doh_something_went_wrong" );
};

const request = async ( url: string, options: RequestInit ): Promise<PostImage> => {
  let response: Response;
  try {
    response = await fetch( url, { ...options, credentials: "same-origin" } );
  } catch {
    throw new Error( I18n.t( "doh_something_went_wrong" ) );
  }
  if ( !response.ok ) throw new Error( await errorMessage( response ) );
  return response.json( );
};

export const uploadPostImage = ( file: File ) => {
  const body = new FormData( );
  body.append( "authenticity_token", csrfToken( ) );
  body.append( "file", file );
  return request( "/post_images.json", {
    method: "POST",
    headers: { Accept: "application/json" },
    body
  } );
};

export const updatePostImage = ( id: number, fields: ImageFields ) => request(
  `/post_images/${id}.json`,
  {
    method: "PATCH",
    headers: {
      Accept: "application/json",
      "Content-Type": "application/json",
      "X-CSRF-Token": csrfToken( )
    },
    body: JSON.stringify( {
      post_image: { caption: fields.caption, attribution: fields.credit, alt: fields.alt }
    } )
  }
);
