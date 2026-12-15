import React from "react";
import { render } from "react-dom";
import ImagesPanel from "./components/ImagesPanel";
import { PostImage } from "./types";

interface Payload {
  images?: PostImage[];
  coverImageId?: number | null;
  removedImageIds?: number[];
}

const el = document.querySelector<HTMLElement>( "#PostImagesPanel" );
if ( el ) {
  const payload: Payload = JSON.parse( el.dataset.payload || "{}" );
  render(
    <ImagesPanel
      images={payload.images || []}
      coverImageId={payload.coverImageId ?? null}
      removedImageIds={payload.removedImageIds || []}
      form={el.closest( "form" )}
    />,
    el
  );
}
