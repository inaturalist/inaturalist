import React, { useEffect, useRef, useState } from "react";
import PostCard from "./PostCard";
import useBlogPosts from "../hooks/useBlogPosts";
import { BlogPostListProps, Layout } from "../types";

const SEARCH_DELAY_MS = 300;
interface LayoutOption {
  value: Layout;
  label: string;
  name: string;
  icon: React.ReactNode;
}

const layoutOptions = ( ): LayoutOption[] => [
  {
    value: "grid",
    label: I18n.t( "grid" ),
    name: I18n.t( "views.posts.blog_list.grid_view" ),
    icon: (
      <>
        <rect x="4" y="4" width="7" height="7" rx="1.5" />
        <rect x="13" y="4" width="7" height="7" rx="1.5" />
        <rect x="4" y="13" width="7" height="7" rx="1.5" />
        <rect x="13" y="13" width="7" height="7" rx="1.5" />
      </>
    )
  },
  {
    value: "list",
    label: I18n.t( "list" ),
    name: I18n.t( "views.posts.blog_list.list_view" ),
    icon: (
      <>
        <path d="M9 6h11M9 12h11M9 18h11" />
        <rect x="3.5" y="4.5" width="3" height="3" rx="0.5" />
        <rect x="3.5" y="10.5" width="3" height="3" rx="0.5" />
        <rect x="3.5" y="16.5" width="3" height="3" rx="0.5" />
      </>
    )
  }
];

const Icon = ( { children }: { children: React.ReactNode } ) => (
  <svg
    viewBox="0 0 24 24"
    width="18"
    height="18"
    fill="none"
    stroke="currentColor"
    strokeWidth="2.2"
    strokeLinecap="round"
    strokeLinejoin="round"
    aria-hidden="true"
    focusable="false"
  >
    { children }
  </svg>
);

const replaceUrl = ( path: string ) => window.history.replaceState( window.history.state, "", path );

const searchPath = ( query: string, tag?: string ) => {
  const search = new URLSearchParams(
    Object.entries( { q: query, tag } ).filter( ( [, value] ) => value ) as [string, string][]
  ).toString( );
  return search ? `${window.location.pathname}?${search}` : window.location.pathname;
};

const BlogPostList = ( {
  initialPosts,
  totalEntries,
  perPage = 9,
  categories = [],
  category = "all",
  q = "",
  tag,
  exclude,
  syncUrl,
  showLayoutToggle,
  defaultLayout = "grid",
  showSearch,
  showCount,
  title
}: BlogPostListProps ) => {
  const [selectedCategory, setSelectedCategory] = useState( category );
  const [query, setQuery] = useState( q );
  const [layout, setLayout] = useState( defaultLayout );
  const searchedQuery = useRef( q );
  const focusIndex = useRef<number | null>( null );
  const listRef = useRef<HTMLUListElement>( null );
  const {
    posts, total, loading, error, filter, loadMore
  } = useBlogPosts( {
    posts: initialPosts,
    total: totalEntries,
    page: 1,
    filters: {
      category, q, tag, exclude
    }
  }, perPage );

  useEffect( ( ) => {
    if ( focusIndex.current === null ) return;
    listRef.current?.querySelectorAll<HTMLAnchorElement>( ".post-card" )[focusIndex.current]?.focus( );
    focusIndex.current = null;
  }, [posts] );

  useEffect( ( ) => {
    if ( error ) focusIndex.current = null;
  }, [error] );

  useEffect( ( ) => {
    const timer = setTimeout( ( ) => {
      if ( query === searchedQuery.current ) return;
      searchedQuery.current = query;
      filter( {
        category: selectedCategory, q: query, tag, exclude
      } );
      if ( syncUrl === "search" ) replaceUrl( searchPath( query, tag ) );
    }, SEARCH_DELAY_MS );
    return ( ) => clearTimeout( timer );
  }, [query] );

  const pickCategory = ( slug: string ) => {
    setSelectedCategory( slug );
    filter( {
      category: slug, q: searchedQuery.current, tag, exclude
    } );
    if ( syncUrl === "category" ) replaceUrl( `/blog/category/${slug}` );
  };

  const onLoadMore = ( ) => {
    focusIndex.current = posts.length;
    loadMore( );
  };

  const chips = [
    { slug: "all", label: I18n.t( "all" ) },
    ...categories
  ];

  const toggle = showLayoutToggle && (
    <div role="group" aria-label={I18n.t( "view" )} className="post-list-toggle">
      { layoutOptions( ).map( option => (
        <button
          key={option.value}
          type="button"
          className="post-list-toggle__button"
          aria-pressed={layout === option.value}
          aria-label={option.name}
          onClick={( ) => setLayout( option.value )}
        >
          <Icon>{ option.icon }</Icon>
          <span className="post-list-toggle__text" aria-hidden="true">{ option.label }</span>
        </button>
      ) ) }
    </div>
  );

  return (
    <div className={showLayoutToggle ? "post-list-island post-list-island--page" : "post-list-island"}>
      { ( title || toggle ) && (
        <div className="post-list-header">
          { title && <h1 className="post-list-header__title">{ title }</h1> }
          { toggle }
        </div>
      ) }
      { showSearch && (
        <form role="search" className="post-list-search" onSubmit={e => e.preventDefault( )}>
          <label htmlFor="post-list-search-input" className="post-list-search__label">
            { I18n.t( "views.posts.blog_list.search_label" ) }
          </label>
          <span className="post-list-search__icon">
            <Icon>
              <circle cx="11" cy="11" r="7" />
              <path d="M20 20l-4-4" />
            </Icon>
          </span>
          <input
            id="post-list-search-input"
            type="search"
            className="post-list-search__input"
            placeholder={I18n.t( "views.posts.blog_list.search_placeholder" )}
            value={query}
            onChange={e => setQuery( e.target.value )}
          />
        </form>
      ) }
      { categories.length > 0 && (
        <div
          role="group"
          aria-label={I18n.t( "views.posts.blog_list.filter_by_category" )}
          className="post-list-chips"
        >
          { chips.map( chip => (
            <button
              key={chip.slug}
              type="button"
              className="post-list-chips__chip"
              aria-pressed={selectedCategory === chip.slug}
              onClick={( ) => pickCategory( chip.slug )}
            >
              { chip.label }
            </button>
          ) ) }
        </div>
      ) }
      { showCount && (
        <p className="post-list-count" role="status" aria-live="polite">
          { tag
            ? I18n.t( "views.posts.blog_list.count_tagged", { count: total, tag } )
            : I18n.t( "views.posts.blog_list.count", { count: total } ) }
        </p>
      ) }
      { total === 0 && searchedQuery.current && (
        <p className="post-list-empty">
          { I18n.t( "views.posts.blog_list.no_results", { query: searchedQuery.current } ) }
        </p>
      ) }
      <div className={loading === "filter" ? "post-list-results post-list-results--loading" : "post-list-results"}>
        <ul ref={listRef} className={`post-list post-list--${layout}`} aria-busy={loading !== null}>
          { posts.map( post => (
            <li key={post.id}><PostCard post={post} variant={layout} /></li>
          ) ) }
        </ul>
        { loading === "filter" && (
          <div className="post-list-loading" aria-hidden="true">
            <span className="loading_spinner" />
          </div>
        ) }
      </div>
      { error && (
        <p className="post-list-error" role="alert">
          { I18n.t( "doh_something_went_wrong" ) }
        </p>
      ) }
      { posts.length < total && (
        <button type="button" className="post-list-more" disabled={loading !== null} onClick={onLoadMore}>
          { I18n.t( "views.posts.blog_list.load_more" ) }
          { loading === "more" && <span className="loading_spinner" aria-hidden="true" /> }
        </button>
      ) }
    </div>
  );
};

export default BlogPostList;
