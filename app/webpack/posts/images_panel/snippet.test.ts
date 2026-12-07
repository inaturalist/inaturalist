import buildSnippet from "./snippet";
import { ImageFields, PostImage } from "./types";

const image: PostImage = {
  id: 123,
  width: 2048,
  height: 1366,
  dimensions: {
    original: { width: 2048, height: 1366 },
    large: { width: 1024, height: 683 }
  },
  caption: null,
  attribution: null,
  alt: null,
  original_url: "https://static.inaturalist.org/post_images/123/original.jpg",
  large_url: "https://static.inaturalist.org/post_images/123/large.jpg",
  medium_url: "https://static.inaturalist.org/post_images/123/medium.jpg",
  small_url: "https://static.inaturalist.org/post_images/123/small.jpg"
};

const fields = ( overrides: Partial<ImageFields> = {} ): ImageFields => ( {
  caption: "", credit: "", alt: "", ...overrides
} );

const IMG = "<img src=\"https://static.inaturalist.org/post_images/123/large.jpg\"";

describe( "buildSnippet", ( ) => {
  it( "builds the figure with the large image, its size, caption and credit", ( ) => {
    expect( buildSnippet( image, fields( {
      caption: "Riverweed on a river rock.",
      credit: "Photo © riverwatcher, CC BY-NC",
      alt: "Flat green riverweed on a boulder"
    } ) ) ).toBe(
      `<div class="post-figure">${IMG} alt="Flat green riverweed on a boulder" width="1024" height="683">`
      + "<p class=\"post-caption\">Riverweed on a river rock. "
      + "<small class=\"post-credit\">Photo © riverwatcher, CC BY-NC</small></p></div>"
    );
  } );

  it( "leaves out the caption paragraph when caption and credit are empty", ( ) => {
    expect( buildSnippet( image, fields( { caption: "  ", alt: "A heron" } ) ) ).toBe(
      `<div class="post-figure">${IMG} alt="A heron" width="1024" height="683"></div>`
    );
  } );

  it( "keeps the paragraph for a caption without a credit", ( ) => {
    expect( buildSnippet( image, fields( { caption: "A heron" } ) ) )
      .toContain( "<p class=\"post-caption\">A heron</p></div>" );
  } );

  it( "keeps the paragraph for a credit without a caption", ( ) => {
    expect( buildSnippet( image, fields( { credit: "Photo © someone" } ) ) )
      .toContain( "<p class=\"post-caption\"><small class=\"post-credit\">Photo © someone</small></p></div>" );
  } );

  it( "always writes an alt attribute", ( ) => {
    expect( buildSnippet( image, fields( ) ) ).toContain( " alt=\"\" " );
  } );

  it( "escapes HTML in the caption and credit", ( ) => {
    const snippet = buildSnippet( image, fields( {
      caption: "<b>Bold</b> & <script>alert( 1 )</script>",
      credit: "<a href=\"#\">me</a>"
    } ) );
    expect( snippet ).toContain( "&lt;b&gt;Bold&lt;/b&gt; &amp; &lt;script&gt;alert( 1 )&lt;/script&gt;" );
    expect( snippet ).toContain( "<small class=\"post-credit\">&lt;a href=\"#\"&gt;me&lt;/a&gt;</small>" );
  } );

  it( "keeps em in the caption, for taxon names", ( ) => {
    expect( buildSnippet( image, fields( { caption: "Riverweed (<em>Marathrum</em>)" } ) ) )
      .toContain( "<p class=\"post-caption\">Riverweed (<em>Marathrum</em>)</p>" );
  } );

  it( "escapes em tags that aren't paired", ( ) => {
    expect( buildSnippet( image, fields( { caption: "Riverweed <em>Marathrum" } ) ) )
      .toContain( "<p class=\"post-caption\">Riverweed &lt;em&gt;Marathrum</p>" );
  } );

  it( "doesn't keep em in the credit", ( ) => {
    expect( buildSnippet( image, fields( { credit: "<em>me</em>" } ) ) )
      .toContain( "&lt;em&gt;me&lt;/em&gt;" );
  } );

  it( "escapes quotes, tags and @ in the alt text", ( ) => {
    // The server links @mentions without looking at attributes, so a bare @
    // in the alt text would put a link inside it
    expect( buildSnippet( image, fields( { alt: "Heron by @kueda \"wading\" & it's <big>" } ) ) )
      .toContain( " alt=\"Heron by &#64;kueda &quot;wading&quot; &amp; it&#39;s &lt;big&gt;\" " );
  } );

  it( "puts everything on one line", ( ) => {
    const snippet = buildSnippet( image, fields( {
      caption: "Line one\nline two", credit: "Photo\n© someone", alt: "A\nheron"
    } ) );
    expect( snippet ).not.toContain( "\n" );
    expect( snippet ).toContain( "Line one line two" );
    expect( snippet ).toContain( "alt=\"A heron\"" );
  } );

  it( "leaves out the size when the large size is unknown", ( ) => {
    expect( buildSnippet( { ...image, dimensions: {} }, fields( { alt: "A heron" } ) ) ).toBe(
      `<div class="post-figure">${IMG} alt="A heron"></div>`
    );
  } );
} );
