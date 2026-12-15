import React from "react";
import { BlogPost, Layout } from "../types";

interface PostCardProps {
  post: BlogPost;
  variant?: Layout;
}

const PostCard = ( { post, variant = "grid" }: PostCardProps ) => (
  <a href={post.path} className={variant === "list" ? "post-card post-card--list" : "post-card"}>
    { post.cover_image_url
      ? (
        <img
          src={post.cover_image_url}
          alt={post.cover_image_alt || ""}
          className="post-card__img"
          loading="lazy"
        />
      )
      : (
        <span
          className="post-card__img post-card__img--empty"
          style={post.fallback_image_url ? { backgroundImage: `url("${post.fallback_image_url}")` } : undefined}
          aria-hidden="true"
        />
      ) }
    { post.blog_category && <span className="post-card__category">{ post.blog_category.label }</span> }
    <span className="post-card__title">{ post.title }</span>
    <span className="post-card__date">
      { I18n.localize( "date.formats.short_with_year", post.published_at ) }
    </span>
  </a>
);

export default PostCard;
