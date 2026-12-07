import claudeExport from "./claudeExport";
import buildSnippet from "./snippet";
import { DescribedImage, PostImage } from "./types";

const postImage = ( id: number, dimensions: PostImage["dimensions"] ): PostImage => ( {
  id,
  width: 2048,
  height: 1366,
  dimensions,
  caption: null,
  attribution: null,
  alt: null,
  original_url: `https://static.inaturalist.org/post_images/${id}/original.jpg`,
  large_url: `https://static.inaturalist.org/post_images/${id}/large.jpg`,
  medium_url: `https://static.inaturalist.org/post_images/${id}/medium.jpg`,
  small_url: `https://static.inaturalist.org/post_images/${id}/small.jpg`
} );

const described: DescribedImage[] = [
  {
    image: postImage( 123, { large: { width: 1024, height: 683 } } ),
    fields: {
      caption: " Riverweed (<em>Marathrum</em>) on a river rock. ",
      credit: "Photo © riverwatcher, CC BY-NC",
      alt: "Flat green riverweed \"clinging\" to a boulder"
    }
  },
  {
    image: postImage( 124, {} ),
    fields: { caption: "", credit: "", alt: "" }
  }
];

describe( "claudeExport", ( ) => {
  it( "is a JSON list of the images, numbered in order", ( ) => {
    expect( JSON.parse( claudeExport( described ) ) ).toEqual( [
      {
        image: 1,
        id: 123,
        src: "https://static.inaturalist.org/post_images/123/large.jpg",
        width: 1024,
        height: 683,
        alt: "Flat green riverweed \"clinging\" to a boulder",
        caption: "Riverweed (<em>Marathrum</em>) on a river rock.",
        credit: "Photo © riverwatcher, CC BY-NC",
        html: buildSnippet( described[0].image, described[0].fields )
      },
      {
        image: 2,
        id: 124,
        src: "https://static.inaturalist.org/post_images/124/large.jpg",
        width: null,
        height: null,
        alt: "",
        caption: "",
        credit: "",
        html: buildSnippet( described[1].image, described[1].fields )
      }
    ] );
  } );

  it( "is indented so a person can read it", ( ) => {
    expect( claudeExport( described ) ).toContain( "\n  {\n    \"image\": 1,\n" );
  } );

  it( "is an empty list without images", ( ) => {
    expect( claudeExport( [] ) ).toBe( "[]" );
  } );
} );
