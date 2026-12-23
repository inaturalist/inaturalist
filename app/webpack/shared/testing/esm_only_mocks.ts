/* eslint-env jest */

// Import this before the page under test. These packages publish only ES
// modules, which jest's CommonJS runtime can't load without transpiling them,
// so page-level tests get stand-ins instead.

// Image decoder that shared/util imports; no page calls it while rendering.
jest.mock( "heic-to", ( ) => ( { heicTo: jest.fn( ) } ) );

jest.mock( "uuid", ( ) => ( {
  v4: ( ) => jest.requireActual( "crypto" ).randomUUID( ),
  validate: ( value: string ) => (
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test( value )
  )
} ) );

// d3's exports map hides its UMD build, which is the same library, so load
// that file by path.
jest.mock( "d3", ( ) => jest.requireActual( "../../../../node_modules/d3/dist/d3.min.js" ) );

// Stands in for drag and drop: each decorated component gets the props its
// own collect function asks for, with connectors that return the element as is
// and a monitor that reports nothing being dragged.
jest.mock( "react-dnd-html5-backend", ( ) => ( { __esModule: true, default: { } } ) );
jest.mock( "react-dnd", ( ) => {
  const { createElement } = jest.requireActual( "react" );
  const asIs = ( ) => ( element: unknown ) => element;
  const connect = { dragSource: asIs, dragPreview: asIs, dropTarget: asIs };
  const monitor = new Proxy( { }, { get: ( ) => ( ) => false } );
  const decorate = (
    _type: unknown,
    _spec: unknown,
    collect: ( c: object, m: object ) => object
  ) => (
    ( component: string ) => ( props: object ) => (
      createElement( component, { ...props, ...collect( connect, monitor ) } )
    )
  );
  return {
    DragDropContext: ( ) => ( component: unknown ) => component,
    DragSource: decorate,
    DropTarget: decorate
  };
} );
