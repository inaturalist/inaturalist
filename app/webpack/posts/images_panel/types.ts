export type ImageStyle = "original" | "large" | "medium" | "small";

export interface StyleSize {
  width: number;
  height: number;
}

// PostImage#upload_json
export interface PostImage {
  id: number;
  width: number | null;
  height: number | null;
  dimensions: Partial<Record<ImageStyle, StyleSize>>;
  caption: string | null;
  attribution: string | null;
  alt: string | null;
  original_url: string;
  large_url: string;
  medium_url: string;
  small_url: string;
}

// What the writer types for an image. Saved to the PostImage (credit as
// attribution) only for the cover; body images keep theirs in the snippet.
export interface ImageFields {
  caption: string;
  credit: string;
  alt: string;
}

export interface DescribedImage {
  image: PostImage;
  fields: ImageFields;
}
