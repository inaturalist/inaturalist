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
  // Added by PostsHelper#images_panel_payload: the image belongs to the post
  claimed?: boolean;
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

export type RowStatus = "uploading" | "ready" | "error";

// A line in the panel: an upload in progress, a failed one, or an image
export interface PanelRow {
  key: string;
  name: string;
  status: RowStatus;
  image?: PostImage;
  fields: ImageFields;
  error?: string;
}

export type CoverSave =
  | { state: "idle" | "saving" | "saved" }
  | { state: "error"; message: string };
