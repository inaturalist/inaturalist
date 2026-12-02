import React, {
  useState, useEffect, useRef, useCallback
} from "react";
import css from "./carousel.module.css";

const ITEM_GAP_SIZE = 5; // px

export interface CarouselProps {
  items: React.ReactElement[];
  finalItem?: React.ReactElement;
  title?: string;
  url?: string;
  description?: string | React.ReactNode;
  noContent?: string;
  className?: string;
  titleClassName?: string;
  descriptionClassName?: string;
  linkClassName?: string;
}

const Carousel = ( {
  title,
  items,
  finalItem,
  url,
  description,
  noContent,
  className = "",
  titleClassName = "",
  descriptionClassName = "",
  linkClassName = ""
}: CarouselProps ) => {
  const [activeIndex, setActiveIndex] = useState( 0 );
  const [trackWidth, setTrackWidth] = useState( 0 );
  const [itemWidth, setItemWidth] = useState( 0 );
  const [scrollEdges, setScrollEdges] = useState( { atStart: true, atEnd: false } );
  const trackRef = useRef<HTMLDivElement>( null );
  const allItems = finalItem ? [...items, finalItem] : items;

  const measureItemWidth = useCallback( () => {
    if ( !trackRef.current ) return;
    const children = Array.from( trackRef.current.children ) as HTMLElement[];
    const child = children.find( el => !el.style.width && el.getBoundingClientRect().width > 0 );
    if ( child ) {
      const w = child.getBoundingClientRect().width;
      setItemWidth( prev => ( prev !== w ? w : prev ) );
    }
  }, [] );

  const scrollToIndex = useCallback( ( idx: number ) => {
    const track = trackRef.current;
    if ( !track ) return;
    const item = track.children[idx] as HTMLElement;
    if ( !item ) return;
    const { left, width } = item.getBoundingClientRect();
    const itemLeft = left - track.getBoundingClientRect().left;
    const inset = parseFloat( getComputedStyle( track ).paddingLeft );
    const target = idx === 0 ? 0 : track.scrollLeft + itemLeft - inset + width / 2;
    track.scrollTo( { left: target, behavior: "smooth" } );
  }, [] );

  useEffect( () => {
    const track = trackRef.current;
    if ( !track ) return () => {};
    const resizeObserver = new ResizeObserver( ( [entry] ) => {
      const currentTrackWidth = entry.contentRect.width;
      if ( currentTrackWidth > 0 ) {
        setTrackWidth( prev => ( prev !== currentTrackWidth ? currentTrackWidth : prev ) );
      }
      measureItemWidth();
    } );
    resizeObserver.observe( track );
    return () => resizeObserver.disconnect();
  }, [measureItemWidth] );

  useEffect( () => {
    measureItemWidth();
  }, [measureItemWidth, items] );

  useEffect( () => {
    const track = trackRef.current;
    const stride = itemWidth ? itemWidth + ITEM_GAP_SIZE : 0;
    let raf: number;
    const handleScroll = () => {
      cancelAnimationFrame( raf );
      raf = requestAnimationFrame( () => {
        if ( !track ) return;
        const atStart = track.scrollLeft <= 1;
        const atEnd = track.scrollLeft + track.clientWidth >= track.scrollWidth - 1;
        setScrollEdges( prev => (
          prev.atStart === atStart && prev.atEnd === atEnd ? prev : { atStart, atEnd }
        ) );
        if ( !stride ) return;
        const idx = Math.round( ( track.scrollLeft - itemWidth / 2 ) / stride );
        setActiveIndex( Math.min( Math.max( idx, 0 ), allItems.length - 1 ) );
      } );
    };
    if ( track ) track.addEventListener( "scroll", handleScroll, { passive: true } );
    return ( ) => {
      if ( track ) track.removeEventListener( "scroll", handleScroll );
      cancelAnimationFrame( raf );
    };
  }, [itemWidth, allItems.length] );

  // Until the carousel has been measured, render only a couple items so off-screen
  // elements don't mount and fire network requests on first paint. After ResizeObserver
  // measures the track, visibleCount switches to the real value and placeholders get sized.
  const INITIAL_VISIBLE = 2;
  const visibleCount = trackWidth && itemWidth
    ? Math.ceil( trackWidth / ( itemWidth + ITEM_GAP_SIZE ) )
    : INITIAL_VISIBLE;
  const allItemsVisible = allItems.length < visibleCount;
  const renderedItems = allItems.map( ( item, index ) => {
    const distFromActive = Math.abs( index - activeIndex );
    return (
      <div
        key={String( item.key )}
        className={css.item}
        style={distFromActive > visibleCount && itemWidth
          ? { width: itemWidth }
          : undefined}
      >
        { distFromActive <= visibleCount && item }
      </div>
    );
  } );

  const link = url && (
    <a href={url} className={[css.readmore, linkClassName].filter( Boolean ).join( " " )}>
      { I18n.t( "view_all_caps" ) }
    </a>
  );

  return (
    <div className={`${css.carousel}${className ? ` ${className}` : ""}`}>
      { title && (
        <div className={[css.title, titleClassName].filter( Boolean ).join( " " )}>
          { title }
          { link }
        </div>
      ) }
      { description && (
        <p className={[css.description, descriptionClassName].filter( Boolean ).join( " " )}>
          { description }
        </p>
      ) }
      { allItems.length === 0 && (
        <p className="text-muted text-center">{ noContent }</p>
      ) }
      <div className={css.body}>
        { allItems.length > 0 && !allItemsVisible && (
          <button
            type="button"
            className={`btn ${css.navbtn} ${css.prev}`}
            disabled={activeIndex === 0}
            onClick={( ) => scrollToIndex( activeIndex - 1 )}
            title={I18n.t( "previous_taxon_short" )}
          >
            ❮
          </button>
        ) }
        <div
          className={allItemsVisible ? css.statictrack : [
            css.track,
            !scrollEdges.atStart && css.fadeStart,
            !scrollEdges.atEnd && css.fadeEnd
          ].filter( Boolean ).join( " " )}
          style={{ "--item-half": `${itemWidth / 2}px` } as React.CSSProperties}
          ref={trackRef}
        >
          { renderedItems }
        </div>
        { allItems.length > 0 && !allItemsVisible && (
          <button
            type="button"
            className={`btn ${css.navbtn} ${css.next}`}
            disabled={activeIndex >= allItems.length - 1}
            onClick={( ) => scrollToIndex( activeIndex + 1 )}
            title={I18n.t( "next_taxon_short" )}
          >
            ❯
          </button>
        ) }
      </div>
    </div>
  );
};

export default Carousel;
