import React from "react";
import { render, screen } from "@testing-library/react";
import TaxonPageTabs from "./taxon_page_tabs";

jest.mock( "react-lazy-load", ( ) => ( { __esModule: true, default: ( ) => null } ) );
jest.mock( "./status_tab", ( ) => ( { __esModule: true, default: ( ) => null } ) );
jest.mock( "../containers/taxon_page_map_container", ( ) => ( { __esModule: true, default: ( ) => null } ) );
jest.mock( "../containers/taxonomy_tab_container", ( ) => ( { __esModule: true, default: ( ) => null } ) );
jest.mock( "../containers/articles_tab_container", ( ) => ( { __esModule: true, default: ( ) => null } ) );
jest.mock( "../containers/interactions_tab_container", ( ) => ( { __esModule: true, default: ( ) => null } ) );
jest.mock( "../containers/highlights_tab_container", ( ) => ( { __esModule: true, default: ( ) => null } ) );
jest.mock( "../containers/similar_tab_container", ( ) => ( { __esModule: true, default: ( ) => null } ) );
jest.mock( "../containers/identifications_tab_container", ( ) => ( { __esModule: true, default: ( ) => null } ) );
jest.mock( "../containers/recent_observations_container", ( ) => ( { __esModule: true, default: ( ) => null } ) );
jest.mock( "../../shared/util", ( ) => ( {
  isCuratorOrAdmin: ( ) => true
} ) );

describe( "TaxonPageTabs curation items", ( ) => {
  beforeAll( ( ) => {
    ( global as unknown as Record<string, unknown> ).$ = {
      deparam: { querystring: ( ) => ( {} ) }
    };
  } );

  it( "gives the icon its Font Awesome base class in the drawer and in the dropdown", ( ) => {
    const props = {
      taxon: { id: 1, rank_level: 10 },
      currentUser: { id: 1, roles: [], privilegedWith: ( ) => true },
      loadDataForTab: jest.fn( ),
      choseTab: jest.fn( ),
      showPhotoChooserModal: jest.fn( )
    } as unknown as React.ComponentProps<typeof TaxonPageTabs>;
    render( <TaxonPageTabs {...props} /> );

    const icons = screen.getAllByText( "flag_for_curation" )
      .map( label => label.closest( "a" )?.querySelector( "i" ) );
    expect( icons ).toHaveLength( 2 );
    icons.forEach( icon => expect( icon ).toHaveClass( "fa", "fa-flag" ) );
  } );
} );
