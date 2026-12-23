import fs from "fs";
import path from "path";

// The stylesheet is the source of truth: a class with a `:before` glyph rule
// only shows its icon when `.fa` supplies the icon font. Classes like fa-stack
// have no glyph rule and need no base class.
const stylesheet = fs.readFileSync(
  path.join( __dirname, "../../../assets/stylesheets/font-awesome.scss" ),
  "utf8"
);
const glyphClasses = new Set(
  Array.from( stylesheet.matchAll( /\.(fa-[a-z0-9-]+):before/g ), match => match[1] )
);

// Returns the opening tag of every element under root that has a Font Awesome
// glyph class without the `fa` base class. Pass document.body to include
// content rendered through portals.
const iconsMissingFontAwesomeBase = ( root: Element ): string[] => (
  Array.from( root.querySelectorAll( "[class*='fa-']" ) )
    .filter( el => (
      !el.classList.contains( "fa" )
      && Array.from( el.classList ).some( name => glyphClasses.has( name ) )
    ) )
    .map( el => ( el.cloneNode( false ) as Element ).outerHTML.replace( /<\/[^>]+>$/, "" ) )
);

export default iconsMissingFontAwesomeBase;
