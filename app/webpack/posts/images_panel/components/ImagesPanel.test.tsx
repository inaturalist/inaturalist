import React from "react";
import {
  fireEvent, render, screen, waitFor, within
} from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import ImagesPanel from "./ImagesPanel";
import { updatePostImage, uploadPostImage } from "../api";
import buildSnippet from "../snippet";
import { PostImage } from "../types";

jest.mock( "../api" );

const upload = uploadPostImage as jest.Mock;
const update = updatePostImage as jest.Mock;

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

// The post form the panel is mounted in, as posts/_post_form renders it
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
  { images = [], coverImageId = null, formatting = "none" }: {
    images?: PostImage[]; coverImageId?: number | null; formatting?: string;
  } = {}
) => {
  const { form, onSubmit } = setUpForm( formatting );
  render(
    <ImagesPanel images={images} coverImageId={coverImageId} form={form} />,
    { container: form.querySelector( "#PostImagesPanel" ) as HTMLElement }
  );
  return {
    form,
    onSubmit,
    body: form.querySelector( "textarea[name='post[body]']" ) as HTMLTextAreaElement,
    coverInput: ( ) => form.querySelector( "input[name='post[cover_image_id]']" ) as HTMLInputElement,
    panelImageIds: ( ) => Array.from(
      form.querySelectorAll<HTMLInputElement>( "input[name='panel_image_ids[]']" )
    ).map( input => input.value )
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
    update.mockImplementation( ( id: number ) => Promise.resolve( postImage( id ) ) );
  } );

  describe( "with the post's images", ( ) => {
    const images = [
      postImage( 101 ),
      postImage( 102, { caption: "A <em>heron</em>", attribution: "Photo © someone", alt: "A heron" } )
    ];

    it( "lists them, numbered, with the saved fields filled in", ( ) => {
      renderPanel( { images, coverImageId: 102 } );
      expect( rows( ) ).toHaveLength( 2 );
      expect( within( rows( )[0] ).getByText( `${T}.image_number {"number":1}` ) ).toBeInTheDocument( );
      expect( field( rows( )[0], `${T}.alt_text` ) ).toHaveValue( "" );
      expect( field( rows( )[1], `${T}.caption` ) ).toHaveValue( "A <em>heron</em>" );
      expect( field( rows( )[1], `${T}.credit` ) ).toHaveValue( "Photo © someone" );
      expect( field( rows( )[1], `${T}.alt_text` ) ).toHaveValue( "A heron" );
    } );

    it( "marks the cover and submits its id and the listed images with the form", ( ) => {
      const { coverInput, panelImageIds } = renderPanel( { images, coverImageId: 102 } );
      expect( within( rows( )[1] ).getByText( `${T}.cover` ) ).toBeInTheDocument( );
      expect( within( rows( )[0] ).queryByText( `${T}.cover` ) ).toBeNull( );
      expect( coverInput( ) ).toHaveValue( "102" );
      expect( panelImageIds( ) ).toEqual( ["101", "102"] );
    } );

    it( "submits a blank cover when there is none, so a removed cover is cleared", ( ) => {
      const { coverInput } = renderPanel( { images } );
      expect( coverInput( ) ).toHaveValue( "" );
    } );

    it( "doesn't offer to remove images the post has claimed", ( ) => {
      renderPanel( { images: [postImage( 101, { claimed: true } ), postImage( 102 )] } );
      expect( within( rows( )[0] ).queryByRole( "button", { name: "remove" } ) ).toBeNull( );
      expect( button( "remove", rows( )[1] ) ).toBeInTheDocument( );
    } );
  } );

  describe( "uploading", ( ) => {
    it( "uploads the chosen files one at a time and lists each when it's done", async ( ) => {
      const first = deferred<PostImage>( );
      upload.mockImplementationOnce( ( ) => first.promise );
      upload.mockImplementationOnce( ( ) => Promise.resolve( postImage( 202 ) ) );
      const { panelImageIds } = renderPanel( );
      await userEvent.upload( fileInput( ), [jpeg( "one.jpg" ), jpeg( "two.jpg" )] );
      expect( within( rows( )[0] ).getByText( `${T}.uploading` ) ).toBeInTheDocument( );
      expect( within( rows( )[0] ).getByText( "one.jpg" ) ).toBeInTheDocument( );
      expect( within( rows( )[1] ).getByText( "two.jpg" ) ).toBeInTheDocument( );
      // One at a time, so the server numbers the images in the order chosen
      // and the list keeps that order when the form is shown again
      expect( upload ).toHaveBeenCalledTimes( 1 );
      first.resolve( postImage( 201 ) );
      await waitFor( ( ) => expect( panelImageIds( ) ).toEqual( ["201", "202"] ) );
      expect( upload ).toHaveBeenCalledTimes( 2 );
      expect( within( rows( )[0] ).getByRole( "img" ) )
        .toHaveAttribute( "src", "https://static.inaturalist.org/post_images/201/small.jpg" );
    } );

    it( "carries on with the next file when an upload fails", async ( ) => {
      upload.mockImplementationOnce( ( ) => Promise.reject( new Error( "Nope" ) ) );
      upload.mockImplementationOnce( ( ) => Promise.resolve( postImage( 202 ) ) );
      const { panelImageIds } = renderPanel( );
      await userEvent.upload( fileInput( ), [jpeg( "one.jpg" ), jpeg( "two.jpg" )] );
      await waitFor( ( ) => expect( panelImageIds( ) ).toEqual( ["202"] ) );
    } );

    it( "uploads dropped files", async ( ) => {
      const { panelImageIds } = renderPanel( );
      fireEvent.drop( screen.getByText( `${T}.drop_hint {"megabytes":20}` ), {
        dataTransfer: { files: [jpeg( )] }
      } );
      await waitFor( ( ) => expect( panelImageIds( ) ).toEqual( ["200"] ) );
    } );

    it( "refuses a file that isn't a JPEG, PNG, GIF or WebP without uploading it", ( ) => {
      renderPanel( );
      fireEvent.change( fileInput( ), {
        target: { files: [new File( ["x"], "notes.heic", { type: "image/heic" } )] }
      } );
      expect( upload ).not.toHaveBeenCalled( );
      expect( within( rows( )[0] ).getByText( "notes.heic" ) ).toBeInTheDocument( );
      expect( within( rows( )[0] ).getByRole( "alert" ) )
        .toHaveTextContent( `${T}.unsupported_file_type` );
    } );

    it( "refuses a file over 20 MB without uploading it", ( ) => {
      renderPanel( );
      const big = jpeg( "big.jpg" );
      Object.defineProperty( big, "size", { value: ( 20 * 1024 * 1024 ) + 1 } );
      fireEvent.change( fileInput( ), { target: { files: [big] } } );
      expect( upload ).not.toHaveBeenCalled( );
      expect( within( rows( )[0] ).getByRole( "alert" ) )
        .toHaveTextContent( "uploader.errors.file_too_big {\"megabytes\":20}" );
    } );

    it( "shows the server's error for a failed upload, which can be removed", async ( ) => {
      upload.mockImplementation( ( ) => Promise.reject( new Error( "File is not an image" ) ) );
      const { panelImageIds } = renderPanel( );
      await userEvent.upload( fileInput( ), jpeg( ) );
      await waitFor( ( ) => expect( within( rows( )[0] ).getByRole( "alert" ) )
        .toHaveTextContent( "File is not an image" ) );
      expect( panelImageIds( ) ).toEqual( [] );
      await userEvent.click( button( "remove", rows( )[0] ) );
      expect( rows( ) ).toHaveLength( 0 );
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

    it( "doesn't save the fields of an image that isn't the cover", async ( ) => {
      renderPanel( { images: [image] } );
      await describeImage( rows( )[0] );
      await userEvent.tab( );
      expect( update ).not.toHaveBeenCalled( );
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

    it( "doesn't offer to copy for Claude without an uploaded image", ( ) => {
      renderPanel( );
      expect( screen.queryByRole( "button", { name: `${T}.copy_for_claude` } ) ).toBeNull( );
    } );
  } );

  describe( "cover", ( ) => {
    const images = [postImage( 101 ), postImage( 102 )];

    it( "makes an image the cover and saves its caption, credit and alt", async ( ) => {
      const { coverInput } = renderPanel( { images } );
      await userEvent.type( field( rows( )[1], `${T}.alt_text` ), "A heron" );
      await userEvent.click( button( `${T}.use_as_cover`, rows( )[1] ) );
      expect( coverInput( ) ).toHaveValue( "102" );
      expect( update ).toHaveBeenCalledWith( 102, { caption: "", credit: "", alt: "A heron" } );
      await waitFor( ( ) => expect( within( rows( )[1] ).getByText( "saved" ) ).toBeInTheDocument( ) );
    } );

    it( "saves the cover's fields again when they change", async ( ) => {
      renderPanel( { images: [images[0], postImage( 102, { alt: "A heron" } )], coverImageId: 102 } );
      await userEvent.type( field( rows( )[1], `${T}.caption` ), "Wading" );
      expect( update ).not.toHaveBeenCalled( );
      await userEvent.tab( );
      expect( update ).toHaveBeenCalledTimes( 1 );
      expect( update ).toHaveBeenCalledWith( 102, { caption: "Wading", credit: "", alt: "A heron" } );
    } );

    it( "doesn't save a cover whose fields haven't changed", async ( ) => {
      renderPanel( { images: [postImage( 102, { alt: "A heron" } )], coverImageId: 102 } );
      await userEvent.click( field( rows( )[0], `${T}.alt_text` ) );
      await userEvent.tab( );
      expect( update ).not.toHaveBeenCalled( );
    } );

    it( "shows the server's error when the cover can't be saved", async ( ) => {
      update.mockImplementation( ( ) => Promise.reject( new Error( "Alt can't be blank" ) ) );
      renderPanel( { images: [postImage( 102, { alt: "A heron" } )], coverImageId: 102 } );
      await userEvent.clear( field( rows( )[0], `${T}.alt_text` ) );
      await userEvent.tab( );
      await waitFor( ( ) => expect( within( rows( )[0] ).getByRole( "alert" ) )
        .toHaveTextContent( "Alt can't be blank" ) );
    } );

    it( "moves the cover to another image", async ( ) => {
      const { coverInput } = renderPanel( { images, coverImageId: 101 } );
      await userEvent.click( button( `${T}.use_as_cover`, rows( )[1] ) );
      expect( coverInput( ) ).toHaveValue( "102" );
      expect( within( rows( )[0] ).queryByText( `${T}.cover` ) ).toBeNull( );
      expect( button( `${T}.use_as_cover`, rows( )[0] ) ).toBeInTheDocument( );
    } );

    it( "removes the cover", async ( ) => {
      const { coverInput } = renderPanel( { images, coverImageId: 101 } );
      await userEvent.click( button( `${T}.remove_cover`, rows( )[0] ) );
      expect( coverInput( ) ).toHaveValue( "" );
      expect( rows( ) ).toHaveLength( 2 );
    } );

    it( "clears the cover when its image is removed from the panel", async ( ) => {
      const { coverInput } = renderPanel( { images, coverImageId: 101 } );
      await userEvent.click( button( "remove", rows( )[0] ) );
      expect( coverInput( ) ).toHaveValue( "" );
    } );
  } );

  describe( "formatting hint", ( ) => {
    it( "shows while the post uses simple formatting", async ( ) => {
      const { form } = renderPanel( { formatting: "simple" } );
      expect( screen.getByText( `${T}.simple_formatting_hint {"formatting":"none"}` ) ).toBeInTheDocument( );
      await userEvent.click( form.querySelector( "input[value='none']" ) as HTMLInputElement );
      expect( screen.queryByText( `${T}.simple_formatting_hint {"formatting":"none"}` ) ).toBeNull( );
    } );

    it( "is hidden for a post with no formatting", ( ) => {
      renderPanel( );
      expect( screen.queryByText( `${T}.simple_formatting_hint {"formatting":"none"}` ) ).toBeNull( );
    } );
  } );

  describe( "submitting the post form", ( ) => {
    const images = [postImage( 102, { alt: "A heron" } )];

    it( "isn't triggered by Enter in a panel field", async ( ) => {
      const { onSubmit } = renderPanel( { images } );
      await userEvent.type( field( rows( )[0], `${T}.caption` ), "Wading{Enter}" );
      expect( onSubmit ).not.toHaveBeenCalled( );
    } );

    it( "goes straight through when the cover has nothing to save", async ( ) => {
      const { onSubmit } = renderPanel( { images, coverImageId: 102 } );
      await userEvent.click( screen.getByDisplayValue( "Publish" ) );
      expect( onSubmit ).toHaveBeenCalledTimes( 1 );
      expect( update ).not.toHaveBeenCalled( );
    } );

    it( "waits for the cover's fields to be saved, then submits with the same button", async ( ) => {
      const save = deferred<PostImage>( );
      update.mockImplementation( ( ) => save.promise );
      const { onSubmit } = renderPanel( { images, coverImageId: 102 } );
      const publish = screen.getByDisplayValue( "Publish" );
      const clicked = jest.fn( );
      publish.addEventListener( "click", clicked );
      await userEvent.type( field( rows( )[0], `${T}.caption` ), "Wading" );
      await userEvent.click( publish );
      expect( update ).toHaveBeenCalledWith( 102, { caption: "Wading", credit: "", alt: "A heron" } );
      expect( onSubmit ).not.toHaveBeenCalled( );
      save.resolve( postImage( 102 ) );
      await waitFor( ( ) => expect( onSubmit ).toHaveBeenCalledTimes( 1 ) );
      // Clicked again rather than form.submit(), so the commit value is sent
      expect( clicked ).toHaveBeenCalledTimes( 2 );
      expect( update ).toHaveBeenCalledTimes( 1 );
    } );

    it( "doesn't submit when the cover can't be saved, but lets a second try through", async ( ) => {
      update.mockImplementation( ( ) => Promise.reject( new Error( "Alt can't be blank" ) ) );
      const { onSubmit } = renderPanel( { images, coverImageId: 102 } );
      const publish = screen.getByDisplayValue( "Publish" );
      await userEvent.clear( field( rows( )[0], `${T}.alt_text` ) );
      await userEvent.click( publish );
      await waitFor( ( ) => expect( within( rows( )[0] ).getByRole( "alert" ) )
        .toHaveTextContent( "Alt can't be blank" ) );
      expect( onSubmit ).not.toHaveBeenCalled( );
      await userEvent.click( publish );
      expect( onSubmit ).toHaveBeenCalledTimes( 1 );
    } );
  } );
} );
