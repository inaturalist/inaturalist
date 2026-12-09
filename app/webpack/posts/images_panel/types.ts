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

// credit is saved as the PostImage's attribution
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

export interface PanelRow {
  key: string;
  name: string;
  status: RowStatus;
  image?: PostImage;
  fields: ImageFields;
  error?: string;
}
