import React, {
  useEffect, useRef, useState
} from "react";
import ImageRow from "./ImageRow";
import { updatePostImage, uploadPostImage } from "../api";
import claudeExport from "../claudeExport";
import copyText from "../copyText";
import useSubmitFlush from "../hooks/useSubmitFlush";
import insertAtCursor from "../insertAtCursor";
import {
  CoverSave, ImageFields, PanelRow, PostImage
} from "../types";

// PostImage's own limits, checked here so a writer hears before uploading
const MAX_MEGABYTES = 20;
const ACCEPTED_TYPES = ["image/jpeg", "image/png", "image/gif", "image/webp"];
const COPIED_MS = 2000;
// Post::FORMATTING_NONE
const FORMATTING_NONE = "none";

const BLANK: ImageFields = { caption: "", credit: "", alt: "" };

const savedFieldsOf = ( image: PostImage ): ImageFields => ( {
  caption: image.caption || "",
  credit: image.attribution || "",
  alt: image.alt || ""
} );

const sameFields = ( a: ImageFields, b: ImageFields ) => a.caption === b.caption
  && a.credit === b.credit
  && a.alt === b.alt;

const usesSimpleFormatting = ( form: HTMLFormElement | null ) => {
  const checked = form?.querySelector<HTMLInputElement>(
    "input[name='post[preferred_formatting]']:checked"
  );
  return !!checked && checked.value !== FORMATTING_NONE;
};

interface ImagesPanelProps {
  // The post's images and the editor's unclaimed uploads, from the server
  images: PostImage[];
  coverImageId: number | null;
  // The post form the panel is mounted in
  form: HTMLFormElement | null;
}

const ImagesPanel = ( { images, coverImageId, form }: ImagesPanelProps ) => {
  const [rows, setRows] = useState<PanelRow[]>( ( ) => images.map( image => ( {
    key: `image-${image.id}`,
    name: "",
    status: "ready",
    image,
    fields: savedFieldsOf( image )
  } ) ) );
  const [coverId, setCoverId] = useState( coverImageId );
  const [coverSave, setCoverSave] = useState<CoverSave>( { state: "idle" } );
  const [simpleFormatting, setSimpleFormatting] = useState( ( ) => usesSimpleFormatting( form ) );
  const [dragging, setDragging] = useState( false );
  const [copied, setCopied] = useState( false );

  // Read by the save and submit code, which runs outside of renders
  const rowsRef = useRef( rows );
  rowsRef.current = rows;
  const coverIdRef = useRef( coverId );
  coverIdRef.current = coverId;
  // What the server holds for each image's caption, credit and alt
  const saved = useRef( new Map( images.map( image => [image.id, savedFieldsOf( image )] ) ) );
  const saving = useRef<Promise<boolean> | null>( null );
  // After a failed save a second submit goes through, so a save that keeps
  // failing can't stop the writer from saving the post
  const submitAnyway = useRef( false );
  const bodyFocused = useRef( false );
  const uploadCount = useRef( 0 );
  // Uploads run one at a time so the server numbers the images in the order
  // they were chosen, which is the order it lists them in afterwards
  const uploads = useRef<Promise<void>>( Promise.resolve( ) );
  const fileInput = useRef<HTMLInputElement>( null );

  const body = ( ) => form?.querySelector<HTMLTextAreaElement>( "textarea[name='post[body]']" ) || null;

  useEffect( ( ) => {
    const onChange = ( ) => setSimpleFormatting( usesSimpleFormatting( form ) );
    const onFocus = ( e: Event ) => {
      if ( e.target === body( ) ) bodyFocused.current = true;
    };
    form?.addEventListener( "change", onChange );
    form?.addEventListener( "focusin", onFocus );
    return ( ) => {
      form?.removeEventListener( "change", onChange );
      form?.removeEventListener( "focusin", onFocus );
    };
  }, [form] );

  useEffect( ( ) => {
    const timer = copied ? setTimeout( ( ) => setCopied( false ), COPIED_MS ) : undefined;
    return ( ) => clearTimeout( timer );
  }, [copied] );

  const coverFields = ( ) => rowsRef.current
    .find( row => row.image?.id === coverIdRef.current )?.fields;

  const coverNeedsSaving = ( ) => {
    const fields = coverFields( );
    const id = coverIdRef.current;
    return !!fields && id !== null && !sameFields( fields, saved.current.get( id ) || BLANK );
  };

  // Only the cover's caption, credit and alt are stored on the PostImage
  const saveCover = ( ) => {
    const id = coverIdRef.current;
    const fields = coverFields( );
    if ( id === null || !fields ) return Promise.resolve( true );
    setCoverSave( { state: "saving" } );
    const request: Promise<boolean> = updatePostImage( id, fields ).then(
      ( ) => {
        saved.current.set( id, fields );
        if ( coverIdRef.current === id ) setCoverSave( { state: "saved" } );
        return true;
      },
      ( error: Error ) => {
        if ( coverIdRef.current === id ) setCoverSave( { state: "error", message: error.message } );
        return false;
      }
    ).then( ok => {
      if ( saving.current === request ) saving.current = null;
      return ok;
    } );
    saving.current = request;
    return request;
  };

  useSubmitFlush( form, {
    pending: ( ) => !submitAnyway.current && ( saving.current !== null || coverNeedsSaving( ) ),
    flush: async ( ) => {
      let ok = saving.current ? await saving.current : true;
      if ( ok && coverNeedsSaving( ) ) ok = await saveCover( );
      submitAnyway.current = !ok;
      return ok;
    }
  } );

  const updateRow = ( key: string, changes: Partial<PanelRow> ) => setRows(
    current => current.map( row => ( row.key === key ? { ...row, ...changes } : row ) )
  );

  const addFiles = ( files: File[] ) => {
    const added = files.map( ( file ): PanelRow => {
      uploadCount.current += 1;
      const row = { key: `upload-${uploadCount.current}`, name: file.name, fields: BLANK };
      if ( !ACCEPTED_TYPES.includes( file.type ) ) {
        return {
          ...row,
          status: "error",
          error: I18n.t( "views.posts.images_panel.unsupported_file_type" )
        };
      }
      if ( file.size > MAX_MEGABYTES * 1024 * 1024 ) {
        return {
          ...row,
          status: "error",
          error: I18n.t( "uploader.errors.file_too_big", { megabytes: MAX_MEGABYTES } )
        };
      }
      uploads.current = uploads.current.then( ( ) => uploadPostImage( file ) ).then(
        image => {
          saved.current.set( image.id, savedFieldsOf( image ) );
          updateRow( row.key, { status: "ready", image } );
        },
        ( error: Error ) => updateRow( row.key, { status: "error", error: error.message } )
      );
      return { ...row, status: "uploading" };
    } );
    setRows( current => [...current, ...added] );
  };

  const changeField = ( row: PanelRow, field: keyof ImageFields, value: string ) => {
    updateRow( row.key, { fields: { ...row.fields, [field]: value } } );
    if ( row.image?.id !== coverId ) return;
    submitAnyway.current = false;
    if ( coverSave.state !== "saving" ) setCoverSave( { state: "idle" } );
  };

  const toggleCover = ( row: PanelRow ) => {
    const id = row.image && row.image.id !== coverId ? row.image.id : null;
    coverIdRef.current = id;
    setCoverId( id );
    setCoverSave( { state: "idle" } );
    submitAnyway.current = false;
    if ( coverNeedsSaving( ) ) saveCover( );
  };

  const removeRow = ( row: PanelRow ) => {
    setRows( current => current.filter( other => other.key !== row.key ) );
    if ( row.image && row.image.id === coverId ) setCoverId( null );
  };

  const insert = ( snippet: string ) => {
    const textarea = body( );
    if ( textarea ) insertAtCursor( textarea, snippet, { atEnd: !bodyFocused.current } );
  };

  const uploaded = rows.filter( row => row.image );

  const copyForClaude = async ( ) => setCopied( await copyText( claudeExport(
    uploaded.map( row => ( { image: row.image as PostImage, fields: row.fields } ) )
  ) ) );

  return (
    <div className="post-images-panel">
      <label htmlFor="post-images-panel-files" className="post-images-panel__title">
        { I18n.t( "views.posts.images_panel.title" ) }
      </label>
      <div
        className={`post-images-panel__drop${dragging ? " post-images-panel__drop--over" : ""}`}
        onDragOver={e => {
          e.preventDefault( );
          setDragging( true );
        }}
        onDragLeave={( ) => setDragging( false )}
        onDrop={e => {
          e.preventDefault( );
          setDragging( false );
          addFiles( Array.from( e.dataTransfer.files ) );
        }}
      >
        <span>
          { I18n.t( "views.posts.images_panel.drop_hint", { megabytes: MAX_MEGABYTES } ) }
        </span>
        <button
          type="button"
          className="btn btn-default btn-sm"
          onClick={( ) => fileInput.current?.click( )}
        >
          { I18n.t( "choose_files" ) }
        </button>
        <input
          id="post-images-panel-files"
          ref={fileInput}
          type="file"
          multiple
          accept={ACCEPTED_TYPES.join( "," )}
          className="post-images-panel__file-input"
          onChange={e => {
            addFiles( Array.from( e.target.files || [] ) );
            // So choosing the same file again uploads it again
            e.target.value = "";
          }}
        />
      </div>
      { simpleFormatting && (
        <p className="post-images-panel__hint">
          { I18n.t( "views.posts.images_panel.simple_formatting_hint", { formatting: I18n.t( "none" ) } ) }
        </p>
      ) }
      { rows.length > 0 && (
        <ul className="post-images-panel__list">
          { rows.map( row => (
            <ImageRow
              key={row.key}
              row={row}
              number={row.image ? uploaded.indexOf( row ) + 1 : undefined}
              isCover={!!row.image && row.image.id === coverId}
              coverSave={coverSave}
              onChange={( field, value ) => changeField( row, field, value )}
              onFieldBlur={( ) => {
                if ( row.image?.id === coverId && coverNeedsSaving( ) ) saveCover( );
              }}
              onInsert={insert}
              onToggleCover={( ) => toggleCover( row )}
              onRemove={( ) => removeRow( row )}
            />
          ) ) }
        </ul>
      ) }
      { uploaded.length > 0 && (
        <div className="post-images-panel__footer">
          <button type="button" className="btn btn-default btn-sm" onClick={copyForClaude}>
            { I18n.t( "views.posts.images_panel.copy_for_claude" ) }
          </button>
          { copied && (
            <span role="status" className="post-images-panel__status">{ I18n.t( "copied!" ) }</span>
          ) }
        </div>
      ) }
      <input type="hidden" name="post[cover_image_id]" value={coverId === null ? "" : coverId} />
      { uploaded.map( row => (
        <input
          key={row.key}
          type="hidden"
          name="panel_image_ids[]"
          value={( row.image as PostImage ).id}
        />
      ) ) }
    </div>
  );
};

export default ImagesPanel;
