import React, { useEffect, useState } from "react";
import copyText from "../copyText";
import buildSnippet from "../snippet";
import { ImageFields, PanelRow } from "../types";

const COPIED_MS = 2000;

interface ImageRowProps {
  row: PanelRow;
  number?: number;
  isCover: boolean;
  onChange: ( field: keyof ImageFields, value: string ) => void;
  onInsert: ( snippet: string ) => void;
  onToggleCover: ( ) => void;
  onRemove: ( ) => void;
}

const FIELD_LABELS: [keyof ImageFields, string][] = [
  ["caption", "Caption"],
  ["credit", "Credit"],
  ["alt", "Alt text"]
];

const ImageRow = ( {
  row, number, isCover, onChange, onInsert, onToggleCover, onRemove
}: ImageRowProps ) => {
  const [copied, setCopied] = useState( false );

  useEffect( ( ) => {
    const timer = copied ? setTimeout( ( ) => setCopied( false ), COPIED_MS ) : undefined;
    return ( ) => clearTimeout( timer );
  }, [copied] );

  const { image } = row;
  const removeButton = (
    <button type="button" className="btn btn-default btn-xs btn-danger" onClick={onRemove}>
      { I18n.t( "remove" ) }
    </button>
  );

  if ( !image ) {
    return (
      <li className="post-images-panel__row post-images-panel__row--pending">
        <span className="post-images-panel__name">{ row.name }</span>
        { row.status === "uploading" && (
          <span className="post-images-panel__status">
            Uploading...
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
          { `Image ${number}` }
        </span>
        { isCover && (
          <span className="label label-success">Cover</span>
        ) }
      </div>
      <div className="post-images-panel__fields">
        { FIELD_LABELS.map( ( [field, label] ) => (
          <label key={field} htmlFor={`post-image-${row.key}-${field}`}>
            <span className="post-images-panel__label">{ label }</span>
            <input
              id={`post-image-${row.key}-${field}`}
              type="text"
              className="form-control input-sm"
              value={row.fields[field]}
              onChange={e => onChange( field, e.target.value )}
              onKeyDown={e => {
                // Enter would submit the post form the panel sits in
                if ( e.key === "Enter" ) e.preventDefault( );
              }}
            />
          </label>
        ) ) }
        <p className="post-images-panel__hint">
          { "Use <em> in the caption for scientific names." }
          { isCover && " A post with a cover image needs alt text to be published." }
        </p>
      </div>
      <div className="post-images-panel__actions">
        <button type="button" className="btn btn-default btn-xs" onClick={( ) => onInsert( snippet( ) )}>
          Insert at cursor
        </button>
        <button type="button" className="btn btn-default btn-xs" onClick={copySnippet}>
          Copy snippet
        </button>
        <button type="button" className="btn btn-default btn-xs" onClick={onToggleCover}>
          { isCover ? "Remove cover" : "Use as cover" }
        </button>
        { removeButton }
        { copied && (
          <span role="status" className="post-images-panel__status">{ I18n.t( "copied!" ) }</span>
        ) }
      </div>
    </li>
  );
};

export default ImageRow;
