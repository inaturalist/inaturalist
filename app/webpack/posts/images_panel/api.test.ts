import uploadPostImage from "./api";

const uploaded = { id: 123, large_url: "https://static.inaturalist.org/post_images/123/large.jpg" };

const respondWith = ( response: Partial<Response> ) => {
  global.fetch = jest.fn( ( ) => Promise.resolve( response ) ) as unknown as typeof fetch;
};

const lastCall = ( ) => ( global.fetch as jest.Mock ).mock.calls[0] as [string, RequestInit];

describe( "post images api", ( ) => {
  beforeEach( ( ) => {
    document.head.innerHTML = "<meta name=\"csrf-token\" content=\"token123\">";
    respondWith( { ok: true, json: ( ) => Promise.resolve( uploaded ) } );
  } );

  describe( "uploadPostImage", ( ) => {
    const file = new File( ["x"], "heron.jpg", { type: "image/jpeg" } );

    it( "posts the file with the CSRF token and returns the image", async ( ) => {
      await expect( uploadPostImage( file ) ).resolves.toEqual( uploaded );
      const [url, options] = lastCall( );
      expect( url ).toBe( "/post_images.json" );
      expect( options.method ).toBe( "POST" );
      expect( options.credentials ).toBe( "same-origin" );
      const body = options.body as FormData;
      expect( body.get( "file" ) ).toBe( file );
      expect( body.get( "authenticity_token" ) ).toBe( "token123" );
    } );

    it( "rejects with the server's distinct error messages", async ( ) => {
      respondWith( {
        ok: false,
        status: 422,
        json: ( ) => Promise.resolve( {
          errors: ["File is too big", "File is not an image", "File is too big", "File is not an image"]
        } )
      } );
      await expect( uploadPostImage( file ) ).rejects.toThrow( /^File is too big; File is not an image$/ );
    } );

    it( "rejects with the server's single error", async ( ) => {
      respondWith( {
        ok: false,
        status: 401,
        json: ( ) => Promise.resolve( { error: "You need to sign in" } )
      } );
      await expect( uploadPostImage( file ) ).rejects.toThrow( "You need to sign in" );
    } );

    it( "rejects with a general message when the response isn't JSON", async ( ) => {
      respondWith( { ok: false, status: 500, json: ( ) => Promise.reject( new SyntaxError( "not JSON" ) ) } );
      await expect( uploadPostImage( file ) ).rejects.toThrow( "doh_something_went_wrong" );
    } );

    it( "rejects with a general message when the request fails", async ( ) => {
      global.fetch = jest.fn( ( ) => Promise.reject( new TypeError( "offline" ) ) ) as unknown as typeof fetch;
      await expect( uploadPostImage( file ) ).rejects.toThrow( "doh_something_went_wrong" );
    } );
  } );
} );
