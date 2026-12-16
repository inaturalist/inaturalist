import React from "react";
import { render } from "react-dom";
import BlogPostList from "./components/BlogPostList";
import { BlogPostListProps } from "./types";

interface BlogPayload extends Omit<BlogPostListProps, "initialPosts"> {
  posts: BlogPostListProps["initialPosts"];
}

declare const SERVER_PAYLOAD: BlogPayload;

const el = document.querySelector( "#BlogPostList" );
if ( el ) {
  const payload = SERVER_PAYLOAD;
  render(
    <BlogPostList
      initialPosts={payload.posts}
      totalEntries={payload.totalEntries}
      page={payload.page}
      perPage={payload.perPage}
      categories={payload.categories}
      category={payload.category}
      q={payload.q}
      tag={payload.tag}
      exclude={payload.exclude}
      syncUrl={payload.syncUrl}
      showLayoutToggle={payload.showLayoutToggle}
      defaultLayout={payload.defaultLayout}
      showSearch={payload.showSearch}
      showCount={payload.showCount}
      title={payload.title}
      browseCategories={payload.browseCategories}
    />,
    el
  );
}
