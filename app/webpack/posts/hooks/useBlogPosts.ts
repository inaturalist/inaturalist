import { useRef, useState } from "react";
import { BlogFilters, BlogPost } from "../types";

interface BlogPostsState {
  posts: BlogPost[];
  total: number;
  page: number;
  filters: BlogFilters;
}

const blogUrl = ( filters: BlogFilters, page: number, perPage: number ) => {
  const params = new URLSearchParams(
    Object.entries( filters ).filter( ( [, value] ) => value && value !== "all" )
  );
  params.set( "page", String( page ) );
  params.set( "per_page", String( perPage ) );
  params.set( "skip_body", "true" );
  return `/blog.json?${params}`;
};

const newPosts = ( loaded: BlogPost[], incoming: BlogPost[] ) => incoming
  .filter( post => !loaded.some( seen => seen.id === post.id ) );

const useBlogPosts = ( initial: BlogPostsState, perPage: number ) => {
  const [state, setState] = useState( initial );
  const [loading, setLoading] = useState<"filter" | "more" | null>( null );
  const [error, setError] = useState( false );
  const latestRequest = useRef( 0 );

  const fetchPage = async ( filters: BlogFilters, page: number ) => {
    latestRequest.current += 1;
    const request = latestRequest.current;
    setLoading( page === 1 ? "filter" : "more" );
    setError( false );
    try {
      const response = await fetch( blogUrl( filters, page, perPage ), {
        headers: { Accept: "application/json" },
        credentials: "same-origin"
      } );
      if ( !response.ok ) throw new Error( `Blog request failed: ${response.status}` );
      const posts: BlogPost[] = await response.json( );
      if ( request !== latestRequest.current ) return;
      setState( prev => ( {
        posts: page === 1 ? posts : [...prev.posts, ...newPosts( prev.posts, posts )],
        total: Number( response.headers.get( "X-Total-Entries" ) ),
        page,
        filters
      } ) );
    } catch {
      if ( request === latestRequest.current ) setError( true );
    } finally {
      if ( request === latestRequest.current ) setLoading( null );
    }
  };

  const reset = ( ) => {
    latestRequest.current += 1;
    setLoading( null );
    setState( prev => ( {
      ...prev, posts: [], total: 0, page: 1
    } ) );
  };

  return {
    ...state,
    loading,
    error,
    filter: ( filters: BlogFilters ) => fetchPage( filters, 1 ),
    loadMore: ( ) => fetchPage( state.filters, state.page + 1 ),
    reset
  };
};

export default useBlogPosts;
