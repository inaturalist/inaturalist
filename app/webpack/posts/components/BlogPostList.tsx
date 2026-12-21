import React, { useEffect, useRef, useState } from "react";
import PostCard from "./PostCard";
import useBlogPosts from "../hooks/useBlogPosts";
import { BlogPostListProps, Layout } from "../types";

const SEARCH_DELAY_MS = 300;
interface LayoutOption {
  value: Layout;
  label: string;
  name: string;
  icon: string;
}

const layoutOptions = ( ): LayoutOption[] => [
  {
    value: "grid", label: I18n.t( "grid" ), name: I18n.t( "grid_tooltip" ), icon: "fa-th-large"
  },
  {
    value: "list", label: I18n.t( "list" ), name: I18n.t( "list_tooltip" ), icon: "fa-list"
  }
];

const replaceUrl = ( path: string ) => window.history.replaceState( window.history.state, "", path );

const searchPath = ( query: string, tag?: string ) => {
  const search = new URLSearchParams(
    Object.entries( { q: query, tag } ).filter( ( [, value] ) => value ) as [string, string][]
  ).toString( );
  return search ? `${window.location.pathname}?${search}` : window.location.pathname;
};

const pagePath = ( page: number ) => {
  const url = new URL( window.location.href );
  url.searchParams.set( "page", String( page ) );
  return `${url.pathname}${url.search}`;
};

const BlogPostList = ( {
  initialPosts,
  totalEntries,
  page = 1,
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
  title,
  browseCategories
}: BlogPostListProps ) => {
  const [selectedCategory, setSelectedCategory] = useState( category );
  const [query, setQuery] = useState( q );
  const [layout, setLayout] = useState( defaultLayout );
  const searchedQuery = useRef( q );
  const focusIndex = useRef<number | null>( null );
  const listRef = useRef<HTMLUListElement>( null );
  const browsing = !query && !tag && !!browseCategories;
  const unfilteredOnly = ( slug: string, search: string ) => (
    slug === "all" && !search ? exclude : undefined
  );
  const {
    posts, total, page: loadedPage, loading, error, filter, loadMore, reset
  } = useBlogPosts( {
    posts: initialPosts,
    total: totalEntries,
    page,
    filters: {
      category, q, tag, exclude
    }
  }, perPage );
  const searching = query !== searchedQuery.current || loading === "filter";
  const noResults = total === 0 && !searching && !error;

  useEffect( ( ) => {
    if ( syncUrl && loadedPage > 1 ) replaceUrl( pagePath( loadedPage ) );
  }, [loadedPage] );

  useEffect( ( ) => {
    if ( focusIndex.current === null ) return;
    listRef.current?.querySelectorAll<HTMLAnchorElement>( ".post-card" )[focusIndex.current]?.focus( );
    focusIndex.current = null;
  }, [posts] );

  useEffect( ( ) => {
    if ( error ) focusIndex.current = null;
  }, [error] );

  useEffect( ( ) => {
    if ( browsing ) reset( );
    const timer = setTimeout( ( ) => {
      if ( query === searchedQuery.current ) return;
      searchedQuery.current = query;
      if ( !browsing ) {
        filter( {
          category: selectedCategory,
          q: query,
          tag,
          exclude: unfilteredOnly( selectedCategory, query )
        } );
      }
      if ( syncUrl === "search" ) replaceUrl( searchPath( query, tag ) );
    }, SEARCH_DELAY_MS );
    return ( ) => clearTimeout( timer );
  }, [query] );

  const pickCategory = ( slug: string ) => {
    setSelectedCategory( slug );
    filter( {
      category: slug,
      q: searchedQuery.current,
      tag,
      exclude: unfilteredOnly( slug, searchedQuery.current )
    } );
    if ( syncUrl === "category" ) replaceUrl( `/blog/category/${slug}` );
  };

  const pickLayout = ( value: Layout ) => {
    setLayout( value );
    document.cookie = `blog_post_list_layout=${value}; path=/; max-age=31536000; samesite=lax`;
  };

  const onLoadMore = ( ) => {
    focusIndex.current = posts.length;
    loadMore( );
  };

  const chips = [
    { slug: "all", label: I18n.t( "all" ) },
    ...categories
  ];
  const categoryTitle = selectedCategory === "all"
    ? I18n.t( "views.posts.blog_category.all_posts" )
    : categories.find( chip => chip.slug === selectedCategory )?.label;
  const heading = syncUrl === "category" ? categoryTitle || title : title;

  useEffect( ( ) => {
    if ( document.title === heading ) return;

    document.title = heading || "Blog Categories";
  }, [heading] );

  const toggle = showLayoutToggle && (
    <div role="group" aria-label={I18n.t( "view" )} className="post-list-toggle">
      { layoutOptions( ).map( option => (
        <button
          key={option.value}
          type="button"
          className="post-list-toggle__button"
          aria-pressed={layout === option.value}
          aria-label={option.name}
          onClick={( ) => pickLayout( option.value )}
        >
          <i className={`fa ${option.icon}`} aria-hidden="true" />
          <span className="post-list-toggle__text" aria-hidden="true">{ option.label }</span>
        </button>
      ) ) }
    </div>
  );

  return (
    <div className="post-list-island">
      { ( heading || toggle ) && (
        <div className="post-list-header">
          { heading && <h1 className="post-list-header__title">{ heading }</h1> }
          { toggle }
        </div>
      ) }
      { showSearch && (
        <form role="search" className="post-list-search" onSubmit={e => e.preventDefault( )}>
          <label htmlFor="post-list-search-input" className="post-list-search__label">
            { I18n.t( "views.posts.blog_list.search_label_2" ) }
          </label>
          <i className="fa fa-search post-list-search__icon" aria-hidden="true" />
          <input
            id="post-list-search-input"
            type="search"
            className="inat-input post-list-search__input"
            placeholder={I18n.t( "views.posts.blog_list.search_label_2" )}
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
      { browsing ? (
        <section className="blog-search__browse" aria-labelledby="blog-search-browse">
          <h2 id="blog-search-browse" className="blog-search__browse-heading">
            { I18n.t( "views.posts.blog_search.browse_by_category" ) }
          </h2>
          <nav className="post-list-chips" aria-label={I18n.t( "views.posts.blog_search.browse_by_category" )}>
            { browseCategories.map( browseCategory => (
              <a
                key={browseCategory.slug}
                className="post-list-chips__chip"
                href={`/blog/category/${browseCategory.slug}`}
              >
                { browseCategory.label }
              </a>
            ) ) }
          </nav>
        </section>
      ) : (
        <>
          { showCount && ( total > 0 || noResults ) && (
          <p className="post-list-count" role="status" aria-live="polite">
            { tag
              ? I18n.t( "views.posts.blog_list.count_tagged", { count: total, tag } )
              : I18n.t( "views.posts.blog_list.count", { count: total } ) }
          </p>
          ) }
          { noResults && (
          <p className="post-list-empty">
            { searchedQuery.current || tag
              ? I18n.t( "views.posts.blog_list.no_posts_match", { query: searchedQuery.current || tag } )
              : I18n.t( "no_results_found" ) }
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
          <button type="button" className="inat-button inat-button--neutral post-list-more" disabled={loading !== null} onClick={onLoadMore}>
            { I18n.t( "views.posts.blog_list.load_more" ) }
            { loading === "more" && <span className="loading_spinner" aria-hidden="true" /> }
          </button>
          ) }
        </>
      ) }
    </div>
  );
};

export default BlogPostList;
