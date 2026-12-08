import React, { useEffect, useState } from "react";
import copyText from "../copyText";
import buildSnippet from "../snippet";
import { CoverSave, ImageFields, PanelRow } from "../types";

const COPIED_MS = 2000;

interface ImageRowProps {
  row: PanelRow;
  // The N of a draft's [image N] marker; only uploaded images have one
  number?: number;
  isCover: boolean;
  coverSave: CoverSave;
  onChange: ( field: keyof ImageFields, value: string ) => void;
  onFieldBlur: ( ) => void;
  onInsert: ( snippet: string ) => void;
  onToggleCover: ( ) => void;
  onRemove: ( ) => void;
}

const fieldLabels = ( ): [keyof ImageFields, string][] => [
  ["caption", I18n.t( "views.posts.images_panel.caption" )],
  ["credit", I18n.t( "views.posts.images_panel.credit" )],
  ["alt", I18n.t( "views.posts.images_panel.alt_text" )]
];

const ImageRow = ( {
  row, number, isCover, coverSave, onChange, onFieldBlur, onInsert, onToggleCover, onRemove
}: ImageRowProps ) => {
  const [copied, setCopied] = useState( false );

  useEffect( ( ) => {
    const timer = copied ? setTimeout( ( ) => setCopied( false ), COPIED_MS ) : undefined;
    return ( ) => clearTimeout( timer );
  }, [copied] );

  const { image } = row;
  const removeButton = (
    <button type="button" className="btn btn-link btn-xs" onClick={onRemove}>
      { I18n.t( "remove" ) }
    </button>
  );

  if ( !image ) {
    return (
      <li className="post-images-panel__row post-images-panel__row--pending">
        <span className="post-images-panel__name">{ row.name }</span>
        { row.status === "uploading" && (
          <span className="post-images-panel__status">
            { I18n.t( "views.posts.images_panel.uploading" ) }
          </span>
        ) }
        { row.status === "error" && (
          <>
            <span role="alert" className="post-images-panel__error">{ row.error }</span>
            { removeButton }
          </>
        ) }
      </li>
    );
  }

  const snippet = ( ) => buildSnippet( image, row.fields );
  const copySnippet = async ( ) => setCopied( await copyText( snippet( ) ) );

  return (
    <li className={`post-images-panel__row${isCover ? " post-images-panel__row--cover" : ""}`}>
      <div className="post-images-panel__thumbnail">
        <img src={image.small_url} alt={row.fields.alt} />
        <span className="post-images-panel__number">
          { I18n.t( "views.posts.images_panel.image_number", { number } ) }
        </span>
        { isCover && (
          <span className="label label-success">{ I18n.t( "views.posts.images_panel.cover" ) }</span>
        ) }
      </div>
      <div className="post-images-panel__fields">
        { fieldLabels( ).map( ( [field, label] ) => (
          <label key={field} htmlFor={`post-image-${row.key}-${field}`}>
            <span className="post-images-panel__label">{ label }</span>
            <input
              id={`post-image-${row.key}-${field}`}
              type="text"
              className="form-control input-sm"
              value={row.fields[field]}
              onChange={e => onChange( field, e.target.value )}
              onBlur={onFieldBlur}
              onKeyDown={e => {
                // Enter would submit the post form the panel sits in
                if ( e.key !== "Enter" ) return;
                e.preventDefault( );
                e.currentTarget.blur( );
              }}
            />
          </label>
        ) ) }
        <p className="post-images-panel__hint">
          { I18n.t( "views.posts.images_panel.caption_hint" ) }
          { isCover && ` ${I18n.t( "views.posts.images_panel.cover_alt_hint" )}` }
        </p>
        { /* Always there on the cover, so the form doesn't move when a field
          is saved on blur: a click on Publish that moved it would be lost */ }
        { isCover && (
          <div className="post-images-panel__cover-save">
            { coverSave.state === "saving" && (
              <span className="post-images-panel__status">{ I18n.t( "saving" ) }</span>
            ) }
            { coverSave.state === "saved" && (
              <span className="post-images-panel__status">{ I18n.t( "saved" ) }</span>
            ) }
            { coverSave.state === "error" && (
              <span role="alert" className="post-images-panel__error">{ coverSave.message }</span>
            ) }
          </div>
        ) }
      </div>
      <div className="post-images-panel__actions">
        <button type="button" className="btn btn-default btn-xs" onClick={( ) => onInsert( snippet( ) )}>
          { I18n.t( "views.posts.images_panel.insert_at_cursor" ) }
        </button>
        <button type="button" className="btn btn-default btn-xs" onClick={copySnippet}>
          { I18n.t( "views.posts.images_panel.copy_snippet" ) }
        </button>
        <button type="button" className="btn btn-default btn-xs" onClick={onToggleCover}>
          { isCover
            ? I18n.t( "views.posts.images_panel.remove_cover" )
            : I18n.t( "views.posts.images_panel.use_as_cover" ) }
        </button>
        { !image.claimed && removeButton }
        { copied && (
          <span role="status" className="post-images-panel__status">{ I18n.t( "copied!" ) }</span>
        ) }
      </div>
    </li>
  );
};

export default ImageRow;
