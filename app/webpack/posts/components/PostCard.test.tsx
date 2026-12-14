import React from "react";
import { render, screen } from "@testing-library/react";
import PostCard from "./PostCard";
import { BlogPost } from "../types";

const post: BlogPost = {
  id: 7,
  title: "Riverweeds",
  path: "/blog/7-riverweeds",
  published_at: "2026-05-04T12:00:00Z",
  cover_image_url: "/cover.jpg",
  cover_image_alt: "A riverweed",
  blog_category: { id: 1, label: "Stories", slug: "stories" }
};

describe( "PostCard", ( ) => {
  it( "links to the post with its cover, category, title and date", ( ) => {
    render( <PostCard post={post} /> );
    const link = screen.getByRole( "link" );
    expect( link ).toHaveAttribute( "href", "/blog/7-riverweeds" );
    expect( link ).toHaveClass( "post-card" );
    expect( link ).not.toHaveClass( "post-card--list" );
    expect( screen.getByAltText( "A riverweed" ) ).toHaveAttribute( "src", "/cover.jpg" );
    expect( screen.getByText( "Stories" ) ).toHaveClass( "post-card__category" );
    expect( screen.getByText( "Riverweeds" ) ).toHaveClass( "post-card__title" );
    expect( link.querySelector( ".post-card__date" ) ).not.toBeNull( );
  } );

  it( "adds the list modifier for the list variant", ( ) => {
    render( <PostCard post={post} variant="list" /> );
    expect( screen.getByRole( "link" ) ).toHaveClass( "post-card post-card--list" );
  } );

  it( "shows the empty image and no category when the post has neither", ( ) => {
    const { container } = render(
      <PostCard post={{ ...post, cover_image_url: null, blog_category: null }} />
    );
    expect( container.querySelector( ".post-card__img--empty" ) ).not.toBeNull( );
    expect( container.querySelector( ".post-card__category" ) ).toBeNull( );
  } );

  it( "tints the fallback image when the post has no cover", ( ) => {
    const { container } = render(
      <PostCard post={{ ...post, cover_image_url: null, fallback_image_url: "/share.jpg" }} />
    );
    expect( container.querySelector( "img" ) ).toBeNull( );
    expect( container.querySelector( ".post-card__img--empty" ) )
      .toHaveStyle( { backgroundImage: "url(/share.jpg)" } );
  } );
} );
