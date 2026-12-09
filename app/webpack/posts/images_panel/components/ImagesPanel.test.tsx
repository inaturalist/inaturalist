import React from "react";
import {
  fireEvent, render, screen, waitFor, within
} from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import ImagesPanel from "./ImagesPanel";
import uploadPostImage from "../api";
import buildSnippet from "../snippet";
import { PostImage } from "../types";

jest.mock( "../api" );

const upload = uploadPostImage as jest.Mock;

const postImage = ( id: number, overrides: Partial<PostImage> = {} ): PostImage => ( {
  id,
  width: 2048,
  height: 1366,
  dimensions: { large: { width: 1024, height: 683 } },
  caption: null,
  attribution: null,
  alt: null,
  original_url: `https://static.inaturalist.org/post_images/${id}/original.jpg`,
  large_url: `https://static.inaturalist.org/post_images/${id}/large.jpg`,
  medium_url: `https://static.inaturalist.org/post_images/${id}/medium.jpg`,
  small_url: `https://static.inaturalist.org/post_images/${id}/small.jpg`,
  ...overrides
} );

const jpeg = ( name = "heron.jpg" ) => new File( ["x"], name, { type: "image/jpeg" } );

const deferred = <T, >( ) => {
  let resolve: ( value: T ) => void = ( ) => {};
  let reject: ( error: Error ) => void = ( ) => {};
  const promise = new Promise<T>( ( res, rej ) => {
    resolve = res;
    reject = rej;
  } );
  return { promise, resolve, reject };
};

const setUpForm = ( formatting = "none" ) => {
  document.body.innerHTML = `
    <form class="post_form">
      <textarea name="post[body]"></textarea>
      <input type="radio" name="post[preferred_formatting]" value="simple">
      <input type="radio" name="post[preferred_formatting]" value="none">
      <div id="PostImagesPanel"></div>
      <input type="submit" name="commit" value="Save draft" id="post_save">
      <input type="submit" name="commit" value="Publish">
    </form>`;
  const form = document.querySelector( "form" ) as HTMLFormElement;
  ( form.querySelector( `input[value="${formatting}"]` ) as HTMLInputElement ).checked = true;
  // What the page would do with a submit that reaches the form
  const onSubmit = jest.fn( ( e: Event ) => e.preventDefault( ) );
  form.addEventListener( "submit", onSubmit );
  return { form, onSubmit };
};

const renderPanel = (
  {
    images = [], coverImageId = null, removedImageIds = [], formatting = "none"
  }: {
    images?: PostImage[];
    coverImageId?: number | null;
    removedImageIds?: number[];
    formatting?: string;
  } = {}
) => {
  const { form, onSubmit } = setUpForm( formatting );
  render(
    <ImagesPanel
      images={images}
      coverImageId={coverImageId}
      removedImageIds={removedImageIds}
      form={form}
    />,
    { container: form.querySelector( "#PostImagesPanel" ) as HTMLElement }
  );
  return {
    form,
    onSubmit,
    body: form.querySelector( "textarea[name='post[body]']" ) as HTMLTextAreaElement,
    coverInput: ( ) => form.querySelector( "input[name='post[cover_image_id]']" ) as HTMLInputElement,
    // { id: [caption, attribution, alt] } as the form would submit them
    imageFields: ( ) => {
      const fields: Record<string, string[]> = {};
      new FormData( form ).forEach( ( value, name ) => {
        const match = name.match( /^post\[image_fields\]\[(\d+)\]\[(caption|attribution|alt)\]$/ );
        if ( !match ) return;
        fields[match[1]] = fields[match[1]] || [];
        fields[match[1]][["caption", "attribution", "alt"].indexOf( match[2] )] = value as string;
      } );
      return fields;
    },
    removedImageIds: ( ) => new FormData( form ).getAll( "post[removed_image_ids][]" )
  };
};

const rows = ( ) => screen.queryAllByRole( "listitem" );
const fileInput = ( ) => document.querySelector( "input[type='file']" ) as HTMLInputElement;
const button = ( name: string, row?: HTMLElement ) => ( row ? within( row ) : screen )
  .getByRole( "button", { name } );
const field = ( row: HTMLElement, name: string ) => within( row ).getByLabelText( name );

const T = "views.posts.images_panel";

describe( "ImagesPanel", ( ) => {
  let writeText: jest.Mock;

  beforeEach( ( ) => {
    // Show interpolation values, so the tests can tell which were passed
    ( global as unknown as { I18n: { t: unknown } } ).I18n.t = (
      key: string,
      opts?: Record<string, unknown>
    ) => ( opts ? `${key} ${JSON.stringify( opts )}` : key );
    writeText = jest.fn( ( ) => Promise.resolve( ) );
    Object.defineProperty( navigator, "clipboard", { value: { writeText }, configurable: true } );
    upload.mockImplementation( ( ) => Promise.resolve( postImage( 200 ) ) );
  } );

  describe( "with the post's images", ( ) => {
    const images = [
      postImage( 101 ),
      postImage( 102, { caption: "A <em>heron</em>", attribution: "Photo © someone", alt: "A heron" } )
    ];

    it( "lists them with their saved fields, and submits the cover and every image's fields", ( ) => {
      const { coverInput, imageFields } = renderPanel( { images, coverImageId: 102 } );
      expect( rows( ) ).toHaveLength( 2 );
      expect( within( rows( )[0] ).getByText( `${T}.image_number {"number":1}` ) ).toBeInTheDocument( );
      expect( field( rows( )[0], `${T}.alt_text` ) ).toHaveValue( "" );
      expect( field( rows( )[1], `${T}.caption` ) ).toHaveValue( "A <em>heron</em>" );
      expect( field( rows( )[1], `${T}.credit` ) ).toHaveValue( "Photo © someone" );
      expect( field( rows( )[1], `${T}.alt_text` ) ).toHaveValue( "A heron" );
      expect( within( rows( )[1] ).getByText( `${T}.cover` ) ).toBeInTheDocument( );
      expect( within( rows( )[0] ).queryByText( `${T}.cover` ) ).toBeNull( );
      expect( coverInput( ) ).toHaveValue( "102" );
      expect( imageFields( ) ).toEqual( {
        101: ["", "", ""],
        102: ["A <em>heron</em>", "Photo © someone", "A heron"]
      } );
    } );

    it( "submits a blank cover when there is none, so a removed cover is cleared", ( ) => {
      const { coverInput } = renderPanel( { images } );
      expect( coverInput( ) ).toHaveValue( "" );
    } );

    it( "submits fields as they're typed", async ( ) => {
      const { imageFields } = renderPanel( { images } );
      await userEvent.type( field( rows( )[0], `${T}.caption` ), "Wading" );
      await userEvent.type( field( rows( )[0], `${T}.credit` ), "Photo © someone" );
      await userEvent.type( field( rows( )[0], `${T}.alt_text` ), "A heron" );
      await userEvent.clear( field( rows( )[1], `${T}.alt_text` ) );
      expect( imageFields( ) ).toEqual( {
        101: ["Wading", "Photo © someone", "A heron"],
        102: ["A <em>heron</em>", "Photo © someone", ""]
      } );
    } );

    it( "submits removed images' ids, including ones removed before a preview, so saving releases them", async ( ) => {
      const { imageFields, removedImageIds } = renderPanel( { images, removedImageIds: [100] } );
      await userEvent.click( button( "remove", rows( )[0] ) );
      expect( rows( ) ).toHaveLength( 1 );
      expect( Object.keys( imageFields( ) ) ).toEqual( ["102"] );
      expect( removedImageIds( ) ).toEqual( ["100", "101"] );
    } );
  } );

  describe( "uploading", ( ) => {
    it( "uploads the chosen files one at a time and lists each when it's done", async ( ) => {
      const first = deferred<PostImage>( );
      upload.mockImplementationOnce( ( ) => first.promise );
      upload.mockImplementationOnce( ( ) => Promise.resolve( postImage( 202 ) ) );
      const { imageFields } = renderPanel( );
      await userEvent.upload( fileInput( ), [jpeg( "one.jpg" ), jpeg( "two.jpg" )] );
      expect( within( rows( )[0] ).getByText( `${T}.uploading` ) ).toBeInTheDocument( );
      expect( within( rows( )[0] ).getByText( "one.jpg" ) ).toBeInTheDocument( );
      expect( within( rows( )[1] ).getByText( "two.jpg" ) ).toBeInTheDocument( );
      expect( upload ).toHaveBeenCalledTimes( 1 );
      first.resolve( postImage( 201 ) );
      await waitFor( ( ) => expect( Object.keys( imageFields( ) ) ).toEqual( ["201", "202"] ) );
      expect( upload ).toHaveBeenCalledTimes( 2 );
      expect( within( rows( )[0] ).getByRole( "img" ) )
        .toHaveAttribute( "src", "https://static.inaturalist.org/post_images/201/small.jpg" );
    } );

    it( "shows the server's error for a failed upload and carries on with the next file", async ( ) => {
      upload.mockImplementationOnce( ( ) => Promise.reject( new Error( "File is not an image" ) ) );
      upload.mockImplementationOnce( ( ) => Promise.resolve( postImage( 202 ) ) );
      const { imageFields } = renderPanel( );
      await userEvent.upload( fileInput( ), [jpeg( "one.jpg" ), jpeg( "two.jpg" )] );
      await waitFor( ( ) => expect( Object.keys( imageFields( ) ) ).toEqual( ["202"] ) );
      expect( within( rows( )[0] ).getByRole( "alert" ) ).toHaveTextContent( "File is not an image" );
      await userEvent.click( button( "remove", rows( )[0] ) );
      expect( rows( ) ).toHaveLength( 1 );
    } );

    it( "uploads dropped files", async ( ) => {
      const { imageFields } = renderPanel( );
      fireEvent.drop( screen.getByText( `${T}.drop_hint {"megabytes":20}` ), {
        dataTransfer: { files: [jpeg( )] }
      } );
      await waitFor( ( ) => expect( Object.keys( imageFields( ) ) ).toEqual( ["200"] ) );
    } );

    const tooBig = jpeg( "big.jpg" );
    Object.defineProperty( tooBig, "size", { value: ( 20 * 1024 * 1024 ) + 1 } );

    it.each( [
      ["isn't a JPEG, PNG, GIF or WebP", new File( ["x"], "notes.heic", { type: "image/heic" } ),
        `${T}.unsupported_file_type`],
      ["is over 20 MB", tooBig, "uploader.errors.file_too_big {\"megabytes\":20}"]
    ] )( "refuses a file that %s, without uploading it", ( _, file, error ) => {
      renderPanel( );
      fireEvent.change( fileInput( ), { target: { files: [file] } } );
      expect( upload ).not.toHaveBeenCalled( );
      expect( within( rows( )[0] ).getByText( file.name ) ).toBeInTheDocument( );
      expect( within( rows( )[0] ).getByRole( "alert" ) ).toHaveTextContent( error );
    } );
  } );

  describe( "snippets", ( ) => {
    const image = postImage( 101 );
    const fields = { caption: "A <em>heron</em>", credit: "Photo © someone", alt: "A heron" };

    const describeImage = async ( row: HTMLElement ) => {
      await userEvent.type( field( row, `${T}.caption` ), fields.caption );
      await userEvent.type( field( row, `${T}.credit` ), fields.credit );
      await userEvent.type( field( row, `${T}.alt_text` ), fields.alt );
    };

    it( "inserts the snippet at the cursor in the post body", async ( ) => {
      const { body } = renderPanel( { images: [image] } );
      body.value = "<p>One</p>\n<p>Two</p>";
      body.focus( );
      body.setSelectionRange( 11, 11 );
      await describeImage( rows( )[0] );
      await userEvent.click( button( `${T}.insert_at_cursor`, rows( )[0] ) );
      expect( body.value ).toBe( `<p>One</p>\n${buildSnippet( image, fields )}\n<p>Two</p>` );
    } );

    it( "inserts at the end of a body that was never focused", async ( ) => {
      const { body } = renderPanel( { images: [image] } );
      body.value = "<p>One</p>";
      await userEvent.click( button( `${T}.insert_at_cursor`, rows( )[0] ) );
      expect( body.value ).toBe( `<p>One</p>\n${buildSnippet( image, { caption: "", credit: "", alt: "" } )}\n` );
    } );

    it( "copies the snippet", async ( ) => {
      renderPanel( { images: [image] } );
      await describeImage( rows( )[0] );
      await userEvent.click( button( `${T}.copy_snippet`, rows( )[0] ) );
      expect( writeText ).toHaveBeenCalledWith( buildSnippet( image, fields ) );
      await waitFor( ( ) => expect( within( rows( )[0] ).getByText( "copied!" ) ).toBeInTheDocument( ) );
    } );

    it( "copies every uploaded image for Claude as JSON, skipping unfinished uploads", async ( ) => {
      upload.mockImplementationOnce( ( ) => Promise.reject( new Error( "Nope" ) ) );
      upload.mockImplementationOnce( ( ) => new Promise( ( ) => {} ) );
      renderPanel( { images: [image, postImage( 102 )] } );
      await userEvent.upload( fileInput( ), [jpeg( "failed.jpg" ), jpeg( "pending.jpg" )] );
      await waitFor( ( ) => expect( upload ).toHaveBeenCalledTimes( 2 ) );
      await describeImage( rows( )[0] );
      await userEvent.click( button( `${T}.copy_for_claude` ) );
      const copied = JSON.parse( writeText.mock.calls[0][0] );
      expect( copied.map( ( entry: { image: number; id: number } ) => [entry.image, entry.id] ) )
        .toEqual( [[1, 101], [2, 102]] );
      expect( copied[0] ).toMatchObject( { ...fields, html: buildSnippet( image, fields ) } );
    } );
  } );

  describe( "cover", ( ) => {
    const images = [postImage( 101 ), postImage( 102 )];

    it( "moves the cover to another image, and removes it", async ( ) => {
      const { coverInput } = renderPanel( { images, coverImageId: 101 } );
      await userEvent.click( button( `${T}.use_as_cover`, rows( )[1] ) );
      expect( coverInput( ) ).toHaveValue( "102" );
      expect( within( rows( )[0] ).queryByText( `${T}.cover` ) ).toBeNull( );
      await userEvent.click( button( `${T}.remove_cover`, rows( )[1] ) );
      expect( coverInput( ) ).toHaveValue( "" );
      expect( rows( ) ).toHaveLength( 2 );
    } );

    it( "clears the cover when its image is removed from the panel", async ( ) => {
      const { coverInput } = renderPanel( { images, coverImageId: 101 } );
      await userEvent.click( button( "remove", rows( )[0] ) );
      expect( coverInput( ) ).toHaveValue( "" );
    } );
  } );

  it( "shows the formatting hint while the post uses simple formatting", async ( ) => {
    const { form } = renderPanel( { formatting: "simple" } );
    expect( screen.getByText( `${T}.simple_formatting_hint {"formatting":"none"}` ) ).toBeInTheDocument( );
    await userEvent.click( form.querySelector( "input[value='none']" ) as HTMLInputElement );
    expect( screen.queryByText( `${T}.simple_formatting_hint {"formatting":"none"}` ) ).toBeNull( );
  } );

  it( "doesn't submit the post form on Enter in a panel field", async ( ) => {
    const { onSubmit } = renderPanel( { images: [postImage( 102 )] } );
    await userEvent.type( field( rows( )[0], `${T}.caption` ), "Wading{Enter}" );
    expect( onSubmit ).not.toHaveBeenCalled( );
  } );
} );
