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

  it.each( [
    ["no caption paragraph without a caption or credit", { caption: "  " }, ""],
    ["a caption without a credit", { caption: "A heron" }, "<p class=\"post-caption\">A heron</p>"],
    ["a credit without a caption", { credit: "Photo © someone" },
      "<p class=\"post-caption\"><small class=\"post-credit\">Photo © someone</small></p>"]
  ] )( "writes %s", ( _, overrides, paragraph ) => {
    expect( buildSnippet( image, fields( { ...overrides, alt: "A heron" } ) ) ).toBe(
      `<div class="post-figure">${IMG} alt="A heron" width="1024" height="683">${paragraph}</div>`
    );
  } );

  it( "escapes HTML in the caption and credit, em too when it's unpaired or in the credit", ( ) => {
    const snippet = buildSnippet( image, fields( {
      caption: "<b>Bold</b> & <script>alert( 1 )</script> <em>Marathrum",
      credit: "<a href=\"#\"><em>me</em></a>"
    } ) );
    expect( snippet ).toContain(
      "&lt;b&gt;Bold&lt;/b&gt; &amp; &lt;script&gt;alert( 1 )&lt;/script&gt; &lt;em&gt;Marathrum"
    );
    expect( snippet ).toContain(
      "<small class=\"post-credit\">&lt;a href=\"#\"&gt;&lt;em&gt;me&lt;/em&gt;&lt;/a&gt;</small>"
    );
  } );

  it( "keeps em in the caption, for taxon names", ( ) => {
    expect( buildSnippet( image, fields( { caption: "Riverweed (<em>Marathrum</em>)" } ) ) )
      .toContain( "<p class=\"post-caption\">Riverweed (<em>Marathrum</em>)</p>" );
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

  it( "leaves out the size when the large size is unknown, and always writes an alt", ( ) => {
    expect( buildSnippet( { ...image, dimensions: {} }, fields( ) ) ).toBe(
      `<div class="post-figure">${IMG} alt=""></div>`
    );
  } );
} );
