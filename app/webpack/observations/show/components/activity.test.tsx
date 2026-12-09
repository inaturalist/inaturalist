import React from "react";
import { fireEvent, render, screen } from "@testing-library/react";

// Stub children and shared modules that transitively load browser-only deps
jest.mock( "../../../shared/util", ( ) => ( {
  addImplicitDisagreementsToActivity: ( activity: unknown[] ) => activity
} ) );
jest.mock( "../../../shared/components/user_image", ( ) => ( {
  __esModule: true,
  default: ( ) => null
} ) );
jest.mock( "./activity_item", ( ) => ( {
  __esModule: true,
  default: ( ) => null
} ) );
jest.mock( "../containers/activity_create_panel_container", ( ) => ( {
  __esModule: true,
  default: ( ) => null
} ) );

// eslint-disable-next-line import/first
import Activity from "./activity";

const taxon = { id: 161150, name: "Crotalaria spectabilis" };

// jQuery: the Done button reads the chosen taxon from the taxon autocomplete
// input, and checks which tab is visible
const mockJQuery = ( autocompleteItem: unknown ) => {
  const uiAutocomplete = { selectedItem: null };
  const element = {
    is: ( ) => false,
    get: ( ) => null,
    val: jest.fn( ),
    trigger: jest.fn( ),
    data: ( key: string ) => (
      key === "autocomplete-item" ? autocompleteItem : uiAutocomplete
    )
  };
  ( global as unknown as { $: unknown } ).$ = jest.fn( ).mockReturnValue( element );
  return element;
};

const renderActivity = ( addID: jest.Mock ) => render(
  <Activity
    observation={{ id: 1, identifications: [], comments: [] }}
    config={{ currentUser: { id: 1 } }}
    content="tell us why"
    addID={addID}
    addComment={jest.fn( )}
    updateEditorContent={jest.fn( )}
    setNominateOnSubmit={jest.fn( )}
  />
);

describe( "Activity", ( ) => {
  describe( "Done button on the identification tab", ( ) => {
    it( "adds an ID when uiAutocomplete has lost its selectedItem", ( ) => {
      const input = mockJQuery( taxon );
      const addID = jest.fn( );
      renderActivity( addID );
      fireEvent.click( screen.getByRole( "button", { name: "done" } ) );
      expect( addID ).toHaveBeenCalledWith(
        taxon,
        expect.objectContaining( { body: "tell us why" } )
      );
      expect( input.trigger ).toHaveBeenCalledWith( "resetSelection" );
    } );

    it( "does not add an ID when no taxon is selected", ( ) => {
      mockJQuery( null );
      const addID = jest.fn( );
      renderActivity( addID );
      fireEvent.click( screen.getByRole( "button", { name: "done" } ) );
      expect( addID ).not.toHaveBeenCalled( );
    } );
  } );
} );
