import buildSnippet, { cleanText } from "./snippet";
import { DescribedImage } from "./types";

// What "Copy for Claude" puts on the clipboard. A draft's [image N] marker
// refers to `image`; `html` is the snippet to use for it, as is.
const claudeExport = ( images: DescribedImage[] ) => JSON.stringify(
  images.map( ( { image, fields }, index ) => ( {
    image: index + 1,
    id: image.id,
    src: image.large_url,
    width: image.dimensions.large?.width ?? null,
    height: image.dimensions.large?.height ?? null,
    alt: cleanText( fields.alt ),
    caption: cleanText( fields.caption ),
    credit: cleanText( fields.credit ),
    html: buildSnippet( image, fields )
  } ) ),
  null,
  2
);

export default claudeExport;
