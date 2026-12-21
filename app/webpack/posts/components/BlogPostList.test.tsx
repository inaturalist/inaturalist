import React from "react";
import {
  act, fireEvent, render, screen, waitFor
} from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import BlogPostList from "./BlogPostList";
import { BlogPost, BlogPostListProps } from "../types";

const makePosts = ( count: number, start = 1 ): BlogPost[] => Array.from(
  { length: count },
  ( _v, i ) => ( {
    id: start + i,
    title: `Post ${start + i}`,
    path: `/blog/${start + i}-post`,
    published_at: "2026-05-04T12:00:00Z"
  } )
);

const categories = [
  { id: 1, label: "Stories", slug: "stories" },
  { id: 2, label: "Science", slug: "science" }
];

const mockFetch = ( posts: BlogPost[], total: number ) => {
  global.fetch = jest.fn( ( ) => Promise.resolve( {
    ok: true,
    json: ( ) => Promise.resolve( posts ),
    headers: { get: ( ) => String( total ) }
  } ) ) as unknown as typeof fetch;
};

const mockFailedFetch = ( ) => {
  global.fetch = jest.fn( ( ) => Promise.resolve( {
    ok: false,
    status: 500,
    json: ( ) => Promise.reject( new SyntaxError( "Unexpected token <" ) ),
    headers: { get: ( ) => null }
  } ) ) as unknown as typeof fetch;
};

const mockPendingFetch = ( ) => {
  global.fetch = jest.fn( ( ) => new Promise( ( ) => {} ) ) as unknown as typeof fetch;
};

const fetchedParams = ( call = 0 ) => new URLSearchParams(
  ( global.fetch as jest.Mock ).mock.calls[call][0].split( "?" )[1]
);

const renderList = ( props: Partial<BlogPostListProps> = {} ) => render(
  <BlogPostList
    initialPosts={makePosts( 9 )}
    totalEntries={9}
    categories={categories}
    {...props}
  />
);

const cardTitles = ( ) => Array.from( document.querySelectorAll( ".post-card__title" ) )
  .map( el => el.textContent );

describe( "BlogPostList", ( ) => {
  beforeEach( ( ) => {
    window.history.replaceState( null, "", "/blog" );
    ( global as unknown as { I18n: { t: unknown } } ).I18n.t = (
      key: string,
      opts?: Record<string, unknown>
    ) => ( opts ? `${key} ${JSON.stringify( opts )}` : key );
  } );

  it( "renders the seeded posts without fetching", ( ) => {
    mockFetch( [], 0 );
    renderList( );
    expect( cardTitles( ) ).toHaveLength( 9 );
    expect( global.fetch ).not.toHaveBeenCalled( );
  } );

  describe( "category chips", ( ) => {
    it( "filters in place when a chip is picked", async ( ) => {
      mockFetch( makePosts( 2, 50 ), 2 );
      renderList( );
      const all = screen.getByRole( "button", { name: "all" } );
      const stories = screen.getByRole( "button", { name: "Stories" } );
      expect( all ).toHaveAttribute( "aria-pressed", "true" );
      await userEvent.click( stories );
      await waitFor( ( ) => expect( cardTitles( ) ).toEqual( ["Post 50", "Post 51"] ) );
      expect( stories ).toHaveAttribute( "aria-pressed", "true" );
      expect( all ).toHaveAttribute( "aria-pressed", "false" );
      expect( fetchedParams( ).get( "category" ) ).toEqual( "stories" );
      expect( fetchedParams( ).get( "page" ) ).toEqual( "1" );
      expect( fetchedParams( ).get( "per_page" ) ).toEqual( "9" );
      expect( fetchedParams( ).get( "skip_body" ) ).toEqual( "true" );
      expect( window.location.pathname ).toEqual( "/blog" );
    } );

    it( "keeps the category in the URL on category pages", async ( ) => {
      mockFetch( makePosts( 2, 50 ), 2 );
      renderList( { syncUrl: "category", category: "science" } );
      expect( screen.getByRole( "button", { name: "Science" } ) ).toHaveAttribute( "aria-pressed", "true" );
      await userEvent.click( screen.getByRole( "button", { name: "Stories" } ) );
      expect( window.location.pathname ).toEqual( "/blog/category/stories" );
      await userEvent.click( screen.getByRole( "button", { name: "all" } ) );
      expect( window.location.pathname ).toEqual( "/blog/category/all" );
      await waitFor( ( ) => expect( fetchedParams( 1 ).has( "category" ) ).toBe( false ) );
    } );

    it( "titles category pages after the picked chip", async ( ) => {
      mockFetch( makePosts( 2, 50 ), 2 );
      renderList( { syncUrl: "category", category: "science", title: "Science" } );
      await userEvent.click( screen.getByRole( "button", { name: "Stories" } ) );
      expect( screen.getByRole( "heading", { level: 1 } ) ).toHaveTextContent( "Stories" );
      await userEvent.click( screen.getByRole( "button", { name: "all" } ) );
      expect( screen.getByRole( "heading", { level: 1 } ) )
        .toHaveTextContent( "views.posts.blog_category.all_posts" );
    } );

    it( "keeps the title when chips only filter in place", async ( ) => {
      mockFetch( makePosts( 2, 50 ), 2 );
      renderList( { title: "Recent" } );
      await userEvent.click( screen.getByRole( "button", { name: "Stories" } ) );
      expect( screen.getByRole( "heading", { level: 1 } ) ).toHaveTextContent( "Recent" );
    } );

    it( "shows a generic empty state when a category has no posts", async ( ) => {
      mockFetch( [], 0 );
      renderList( );
      await userEvent.click( screen.getByRole( "button", { name: "Science" } ) );
      await waitFor( ( ) => expect( screen.getByText( "no_results_found" ) ).toBeInTheDocument( ) );
      expect( screen.queryByText( /no_results_for/ ) ).toBeNull( );
    } );

    it( "hides the chips when there are no categories", ( ) => {
      renderList( { categories: [] } );
      expect( screen.queryByRole( "button", { name: "all" } ) ).toBeNull( );
    } );
  } );

  describe( "loading", ( ) => {
    it( "dims the list behind a spinner while a category loads", async ( ) => {
      mockPendingFetch( );
      renderList( { totalEntries: 12 } );
      await userEvent.click( screen.getByRole( "button", { name: "Stories" } ) );
      expect( document.querySelector( ".post-list" ) ).toHaveAttribute( "aria-busy", "true" );
      expect( document.querySelector( ".post-list-loading .loading_spinner" ) ).not.toBeNull( );
      expect( document.querySelector( ".post-list-results--loading" ) ).not.toBeNull( );
      expect( screen.getByRole( "button", { name: "views.posts.blog_list.load_more" } )
        .querySelector( ".loading_spinner" ) ).toBeNull( );
    } );

    it( "removes the spinner once the category has loaded", async ( ) => {
      mockFetch( makePosts( 2, 50 ), 2 );
      renderList( );
      await userEvent.click( screen.getByRole( "button", { name: "Stories" } ) );
      await waitFor( ( ) => expect( cardTitles( ) ).toEqual( ["Post 50", "Post 51"] ) );
      expect( document.querySelector( ".post-list-loading" ) ).toBeNull( );
      expect( document.querySelector( ".post-list" ) ).toHaveAttribute( "aria-busy", "false" );
    } );
  } );

  describe( "load more", ( ) => {
    it( "appends the next page, moves focus to it and hides at the end", async ( ) => {
      mockFetch( makePosts( 3, 10 ), 12 );
      renderList( { totalEntries: 12, category: "stories" } );
      await userEvent.click( screen.getByRole( "button", { name: "views.posts.blog_list.load_more" } ) );
      await waitFor( ( ) => expect( cardTitles( ) ).toHaveLength( 12 ) );
      expect( fetchedParams( ).get( "page" ) ).toEqual( "2" );
      expect( fetchedParams( ).get( "category" ) ).toEqual( "stories" );
      expect( screen.getByRole( "link", { name: /Post 10/ } ) ).toHaveFocus( );
      expect( screen.queryByRole( "button", { name: "views.posts.blog_list.load_more" } ) ).toBeNull( );
    } );

    it( "continues from the page the server rendered", async ( ) => {
      mockFetch( makePosts( 3, 20 ), 30 );
      renderList( { totalEntries: 30, page: 2 } );
      await userEvent.click( screen.getByRole( "button", { name: "views.posts.blog_list.load_more" } ) );
      await waitFor( ( ) => expect( cardTitles( ) ).toHaveLength( 12 ) );
      expect( fetchedParams( ).get( "page" ) ).toEqual( "3" );
    } );

    it( "puts the loaded page in the search URL", async ( ) => {
      window.history.replaceState( null, "", "/blog/search?q=heron" );
      mockFetch( makePosts( 3, 10 ), 12 );
      renderList( { totalEntries: 12, q: "heron", syncUrl: "search" } );
      await userEvent.click( screen.getByRole( "button", { name: "views.posts.blog_list.load_more" } ) );
      await waitFor( ( ) => expect( window.location.search ).toEqual( "?q=heron&page=2" ) );
    } );

    it( "puts the loaded page in the category URL and drops it when picking a category", async ( ) => {
      window.history.replaceState( null, "", "/blog/category/science" );
      mockFetch( makePosts( 3, 10 ), 21 );
      renderList( { totalEntries: 21, category: "science", syncUrl: "category" } );
      await userEvent.click( screen.getByRole( "button", { name: "views.posts.blog_list.load_more" } ) );
      await waitFor( ( ) => expect( window.location.search ).toEqual( "?page=2" ) );
      expect( window.location.pathname ).toEqual( "/blog/category/science" );
      await userEvent.click( screen.getByRole( "button", { name: "Stories" } ) );
      expect( window.location.pathname + window.location.search ).toEqual( "/blog/category/stories" );
    } );

    it( "leaves the URL alone on pages that don't sync it", async ( ) => {
      mockFetch( makePosts( 3, 10 ), 12 );
      renderList( { totalEntries: 12 } );
      await userEvent.click( screen.getByRole( "button", { name: "views.posts.blog_list.load_more" } ) );
      await waitFor( ( ) => expect( cardTitles( ) ).toHaveLength( 12 ) );
      expect( window.location.pathname + window.location.search ).toEqual( "/blog" );
    } );

    it( "skips posts already in the list when newer posts shift the pages", async ( ) => {
      mockFetch( makePosts( 3, 9 ), 12 );
      renderList( { totalEntries: 12 } );
      await userEvent.click( screen.getByRole( "button", { name: "views.posts.blog_list.load_more" } ) );
      await waitFor( ( ) => expect( cardTitles( ) ).toHaveLength( 11 ) );
      expect( cardTitles( ).filter( title => title === "Post 9" ) ).toHaveLength( 1 );
    } );

    it( "shows a spinner in the button while the next page loads", async ( ) => {
      mockPendingFetch( );
      renderList( { totalEntries: 12 } );
      const loadMore = screen.getByRole( "button", { name: "views.posts.blog_list.load_more" } );
      await userEvent.click( loadMore );
      expect( loadMore ).toBeDisabled( );
      expect( loadMore.querySelector( ".loading_spinner" ) ).not.toBeNull( );
      expect( document.querySelector( ".post-list-loading" ) ).toBeNull( );
      expect( document.querySelector( ".post-list-results--loading" ) ).toBeNull( );
    } );

    it( "shows an error and keeps the posts when the request fails", async ( ) => {
      mockFailedFetch( );
      renderList( { totalEntries: 12 } );
      const loadMore = screen.getByRole( "button", { name: "views.posts.blog_list.load_more" } );
      await userEvent.click( loadMore );
      expect( await screen.findByRole( "alert" ) ).toHaveTextContent( "doh_something_went_wrong" );
      expect( cardTitles( ) ).toHaveLength( 9 );
      expect( loadMore ).toBeEnabled( );
    } );

    it( "clears the error and leaves focus alone when a later request succeeds", async ( ) => {
      mockFailedFetch( );
      renderList( { totalEntries: 12 } );
      await userEvent.click( screen.getByRole( "button", { name: "views.posts.blog_list.load_more" } ) );
      await screen.findByRole( "alert" );
      mockFetch( makePosts( 2, 50 ), 2 );
      const stories = screen.getByRole( "button", { name: "Stories" } );
      await userEvent.click( stories );
      await waitFor( ( ) => expect( cardTitles( ) ).toEqual( ["Post 50", "Post 51"] ) );
      expect( screen.queryByRole( "alert" ) ).toBeNull( );
      expect( stories ).toHaveFocus( );
    } );

    it( "isn't shown when every post is loaded", ( ) => {
      renderList( );
      expect( screen.queryByRole( "button", { name: "views.posts.blog_list.load_more" } ) ).toBeNull( );
    } );
  } );

  describe( "excluded posts", ( ) => {
    it( "stay excluded when loading more", async ( ) => {
      mockFetch( makePosts( 3, 10 ), 12 );
      renderList( { totalEntries: 12, exclude: "1,2,3" } );
      await userEvent.click( screen.getByRole( "button", { name: "views.posts.blog_list.load_more" } ) );
      await waitFor( ( ) => expect( global.fetch ).toHaveBeenCalled( ) );
      expect( fetchedParams( ).get( "exclude" ) ).toEqual( "1,2,3" );
    } );

    it( "are included when picking a category", async ( ) => {
      mockFetch( makePosts( 2, 50 ), 2 );
      renderList( { exclude: "1,2,3" } );
      await userEvent.click( screen.getByRole( "button", { name: "Stories" } ) );
      await waitFor( ( ) => expect( global.fetch ).toHaveBeenCalled( ) );
      expect( fetchedParams( ).get( "exclude" ) ).toBeNull( );
    } );

    it( "are excluded again when going back to all", async ( ) => {
      mockFetch( makePosts( 2, 50 ), 2 );
      renderList( { exclude: "1,2,3" } );
      await userEvent.click( screen.getByRole( "button", { name: "Stories" } ) );
      await userEvent.click( screen.getByRole( "button", { name: "all" } ) );
      await waitFor( ( ) => expect( global.fetch ).toHaveBeenCalledTimes( 2 ) );
      expect( fetchedParams( 1 ).get( "exclude" ) ).toEqual( "1,2,3" );
    } );

    it( "are included when searching", ( ) => {
      jest.useFakeTimers( );
      mockFetch( [], 0 );
      renderList( { exclude: "1,2,3", showSearch: true } );
      fireEvent.change( screen.getByRole( "searchbox" ), { target: { value: "heron" } } );
      act( ( ) => { jest.advanceTimersByTime( 300 ); } );
      jest.useRealTimers( );
      expect( fetchedParams( ).get( "exclude" ) ).toBeNull( );
    } );
  } );

  describe( "grid/list toggle", ( ) => {
    it( "switches the layout", async ( ) => {
      renderList( { showLayoutToggle: true } );
      const grid = screen.getByRole( "button", { name: "grid_tooltip" } );
      const list = screen.getByRole( "button", { name: "list_tooltip" } );
      expect( grid ).toHaveAttribute( "aria-pressed", "true" );
      expect( document.querySelector( ".post-list" ) ).toHaveClass( "post-list--grid" );
      await userEvent.click( list );
      expect( list ).toHaveAttribute( "aria-pressed", "true" );
      expect( grid ).toHaveAttribute( "aria-pressed", "false" );
      expect( document.querySelector( ".post-list" ) ).toHaveClass( "post-list--list" );
      expect( document.querySelectorAll( ".post-card--list" ) ).toHaveLength( 9 );
    } );

    it( "remembers the chosen layout in a site-wide cookie", async ( ) => {
      renderList( { showLayoutToggle: true } );
      await userEvent.click( screen.getByRole( "button", { name: "list_tooltip" } ) );
      expect( document.cookie ).toContain( "blog_post_list_layout=list" );
      await userEvent.click( screen.getByRole( "button", { name: "grid_tooltip" } ) );
      expect( document.cookie ).toContain( "blog_post_list_layout=grid" );
    } );

    it( "starts from the default layout", ( ) => {
      renderList( { showLayoutToggle: true, defaultLayout: "list" } );
      expect( screen.getByRole( "button", { name: "list_tooltip" } ) )
        .toHaveAttribute( "aria-pressed", "true" );
    } );

    it( "isn't shown unless asked for", ( ) => {
      renderList( );
      expect( screen.queryByRole( "button", { name: "grid_tooltip" } ) ).toBeNull( );
    } );

    it( "sits in the title row with the page heading", ( ) => {
      renderList( { showLayoutToggle: true, title: "Identifier Profiles" } );
      const heading = screen.getByRole( "heading", { level: 1, name: "Identifier Profiles" } );
      const toggle = screen.getByRole( "group", { name: "view" } );
      expect( heading.parentElement ).toBe( toggle.parentElement );
    } );
  } );

  it( "groups the chips as a category filter", ( ) => {
    renderList( );
    expect( screen.getByRole( "group", { name: "views.posts.blog_list.filter_by_category" } ) )
      .toContainElement( screen.getByRole( "button", { name: "Stories" } ) );
  } );

  it( "renders no heading without a title", ( ) => {
    renderList( { showLayoutToggle: true } );
    expect( screen.queryByRole( "heading" ) ).toBeNull( );
  } );

  describe( "search", ( ) => {
    beforeEach( ( ) => jest.useFakeTimers( ) );
    afterEach( ( ) => jest.useRealTimers( ) );

    const type = ( text: string ) => fireEvent.change( screen.getByRole( "searchbox" ), {
      target: { value: text }
    } );
    const wait = ( ms: number ) => act( ( ) => { jest.advanceTimersByTime( ms ); } );

    it( "fetches once typing pauses and syncs ?q=", async ( ) => {
      mockFetch( makePosts( 1, 70 ), 1 );
      renderList( { showSearch: true, syncUrl: "search", categories: [] } );
      expect( screen.getByRole( "search" ) ).toBeInTheDocument( );
      type( "her" );
      wait( 100 );
      type( "heron" );
      wait( 299 );
      expect( global.fetch ).not.toHaveBeenCalled( );
      wait( 1 );
      expect( global.fetch ).toHaveBeenCalledTimes( 1 );
      expect( fetchedParams( ).get( "q" ) ).toEqual( "heron" );
      expect( window.location.search ).toEqual( "?q=heron" );
      await waitFor( ( ) => expect( cardTitles( ) ).toEqual( ["Post 70"] ) );
    } );

    it( "keeps ?tag= alongside the query", async ( ) => {
      mockFetch( [], 0 );
      renderList( {
        showSearch: true, syncUrl: "search", categories: [], tag: "rivers"
      } );
      type( "weed" );
      wait( 300 );
      expect( fetchedParams( ).get( "tag" ) ).toEqual( "rivers" );
      expect( window.location.search ).toEqual( "?q=weed&tag=rivers" );
    } );

    it( "shows an empty state when nothing matches", async ( ) => {
      mockFetch( [], 0 );
      renderList( { showSearch: true, categories: [] } );
      type( "zzz" );
      wait( 300 );
      await waitFor( ( ) => expect(
        screen.getByText( "views.posts.blog_list.no_posts_match {\"query\":\"zzz\"}" )
      ).toBeInTheDocument( ) );
    } );

    it( "names the tag when nothing has it", ( ) => {
      renderList( {
        initialPosts: [], totalEntries: 0, categories: [], tag: "rivers"
      } );
      expect( screen.getByText( "views.posts.blog_list.no_posts_match {\"query\":\"rivers\"}" ) )
        .toBeInTheDocument( );
    } );
  } );

  describe( "browse categories", ( ) => {
    beforeEach( ( ) => jest.useFakeTimers( ) );
    afterEach( ( ) => jest.useRealTimers( ) );

    const type = ( text: string ) => fireEvent.change( screen.getByRole( "searchbox" ), {
      target: { value: text }
    } );
    const wait = ( ms: number ) => act( ( ) => { jest.advanceTimersByTime( ms ); } );
    const renderSearch = ( props: Partial<BlogPostListProps> = {} ) => {
      window.history.replaceState( null, "", "/blog/search" );
      return renderList( {
        initialPosts: [],
        totalEntries: 0,
        categories: [],
        browseCategories: categories,
        showSearch: true,
        showCount: true,
        syncUrl: "search",
        ...props
      } );
    };
    const browseLinks = ( ) => screen.queryAllByRole( "link" )
      .map( link => link.getAttribute( "href" ) );

    it( "links to each category instead of results when there's no query", ( ) => {
      mockFetch( [], 0 );
      renderSearch( );
      expect( screen.getByRole( "heading", { name: "views.posts.blog_search.browse_by_category" } ) )
        .toBeInTheDocument( );
      expect( browseLinks( ) ).toEqual( ["/blog/category/stories", "/blog/category/science"] );
      expect( screen.queryByRole( "status" ) ).toBeNull( );
      expect( document.querySelector( ".post-list-empty" ) ).toBeNull( );
      expect( global.fetch ).not.toHaveBeenCalled( );
    } );

    it( "shows results instead once there's a query", ( ) => {
      renderSearch( { q: "heron", initialPosts: makePosts( 1 ), totalEntries: 1 } );
      expect( browseLinks( ) ).toEqual( ["/blog/1-post"] );
      expect( screen.getByRole( "status" ) ).toBeInTheDocument( );
    } );

    it( "shows results for a tag without a query", ( ) => {
      renderSearch( { tag: "rivers", initialPosts: makePosts( 1 ), totalEntries: 1 } );
      expect( browseLinks( ) ).toEqual( ["/blog/1-post"] );
    } );

    it( "shows only the spinner while the first search is pending", ( ) => {
      mockPendingFetch( );
      renderSearch( );
      type( "heron" );
      expect( screen.queryByRole( "status" ) ).toBeNull( );
      expect( document.querySelector( ".post-list-empty" ) ).toBeNull( );
      wait( 300 );
      expect( screen.queryByRole( "status" ) ).toBeNull( );
      expect( document.querySelector( ".post-list-empty" ) ).toBeNull( );
      expect( document.querySelector( ".post-list-loading" ) ).not.toBeNull( );
    } );

    it( "says nothing matched once the search finds nothing", async ( ) => {
      mockFetch( [], 0 );
      renderSearch( );
      type( "heron" );
      wait( 300 );
      expect( await screen.findByText( /views.posts.blog_list.no_posts_match/ ) ).toBeInTheDocument( );
      expect( screen.getByRole( "status" ) ).toBeInTheDocument( );
    } );

    it( "shows only the error when the search request fails", async ( ) => {
      mockFailedFetch( );
      renderSearch( );
      type( "heron" );
      wait( 300 );
      expect( await screen.findByRole( "alert" ) ).toHaveTextContent( "doh_something_went_wrong" );
      expect( document.querySelector( ".post-list-empty" ) ).toBeNull( );
      expect( screen.queryByRole( "status" ) ).toBeNull( );
    } );

    it( "goes back to the categories without fetching when the query is cleared", async ( ) => {
      mockFetch( makePosts( 1, 70 ), 1 );
      renderSearch( );
      type( "heron" );
      wait( 300 );
      await waitFor( ( ) => expect( cardTitles( ) ).toEqual( ["Post 70"] ) );
      type( "" );
      expect( browseLinks( ) ).toEqual( ["/blog/category/stories", "/blog/category/science"] );
      wait( 300 );
      expect( global.fetch ).toHaveBeenCalledTimes( 1 );
      expect( window.location.pathname + window.location.search ).toEqual( "/blog/search" );
    } );

    it( "drops the old results when searching again after clearing the query", async ( ) => {
      mockFetch( makePosts( 5, 70 ), 5 );
      renderSearch( );
      type( "heron" );
      wait( 300 );
      await waitFor( ( ) => expect( cardTitles( ) ).toHaveLength( 5 ) );
      type( "" );
      mockPendingFetch( );
      type( "owl" );
      expect( cardTitles( ) ).toEqual( [] );
      expect( screen.queryByRole( "status" ) ).toBeNull( );
      wait( 300 );
      expect( cardTitles( ) ).toEqual( [] );
      expect( screen.queryByRole( "status" ) ).toBeNull( );
    } );
  } );

  describe( "count", ( ) => {
    it( "announces the total", ( ) => {
      renderList( { showCount: true, totalEntries: 42 } );
      const status = screen.getByRole( "status" );
      expect( status ).toHaveAttribute( "aria-live", "polite" );
      expect( status ).toHaveTextContent( "views.posts.blog_list.count {\"count\":42}" );
    } );

    it( "names the tag", ( ) => {
      renderList( { showCount: true, totalEntries: 3, tag: "rivers" } );
      expect( screen.getByRole( "status" ) )
        .toHaveTextContent( "views.posts.blog_list.count_tagged {\"count\":3,\"tag\":\"rivers\"}" );
    } );
  } );
} );
