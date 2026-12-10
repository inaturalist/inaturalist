import { ImageFields, PostImage } from "./types";

// One line, so the snippet stays one block whatever the post's formatting
export const cleanText = ( text: string ) => text.replace( /\s+/g, " " ).trim( );

const escapeText = ( text: string ) => text
  .replace( /&/g, "&amp;" )
  .replace( /</g, "&lt;" )
  .replace( />/g, "&gt;" );

// @ is encoded because the server links @mentions without looking at
// attributes, which would put a link inside the alt text
const escapeAttribute = ( text: string ) => escapeText( text )
  .replace( /"/g, "&quot;" )
  .replace( /'/g, "&#39;" )
  .replace( /@/g, "&#64;" );

// The caption allows em only, for taxon names
const captionHtml = ( caption: string ) => {
  const escaped = escapeText( caption );
  const opened = ( escaped.match( /&lt;em&gt;/g ) || [] ).length;
  const closed = ( escaped.match( /&lt;\/em&gt;/g ) || [] ).length;
  if ( opened !== closed ) return escaped;
  return escaped.replace( /&lt;(\/?)em&gt;/g, "<$1em>" );
};

// Markup within Post::ALLOWED_TAGS and ALLOWED_ATTRIBUTES: no figure,
// figcaption, span, loading or srcset
const buildSnippet = ( image: PostImage, fields: ImageFields ) => {
  const caption = cleanText( fields.caption );
  const credit = cleanText( fields.credit );
  const size = image.dimensions.large;
  const sizeAttributes = size ? ` width="${size.width}" height="${size.height}"` : "";
  const img = `<img src="${escapeAttribute( image.large_url )}"`
    + ` alt="${escapeAttribute( cleanText( fields.alt ) )}"${sizeAttributes}>`;
  const captionParts = [
    caption && captionHtml( caption ),
    credit && `<small class="post-credit">${escapeText( credit )}</small>`
  ].filter( Boolean );
  const captionParagraph = captionParts.length > 0
    ? `<p class="post-caption">${captionParts.join( " " )}</p>`
    : "";
  return `<div class="post-figure">${img}${captionParagraph}</div>`;
};

export default buildSnippet;
