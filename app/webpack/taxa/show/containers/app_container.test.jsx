import React from "react";
import { render } from "@testing-library/react";
import { Provider } from "react-redux";
import { applyMiddleware, combineReducers, createStore } from "redux";
import thunkMiddleware from "redux-thunk";
import inatjs from "inaturalistjs";
import jquery from "jquery";
import "../../../shared/testing/esm_only_mocks";
import config, { setCurrentUser } from "../../../shared/ducks/config";
import taxon, { setTaxon } from "../../shared/ducks/taxon";
import photoModal from "../../shared/ducks/photo_modal";
import observations from "../ducks/observations";
import leaders from "../ducks/leaders";
import AppContainer from "./app_container";
import iconsMissingFontAwesomeBase from "../../../shared/testing/font_awesome";

// Charts need SVG layout, which jsdom doesn't implement.
jest.mock( "billboard.js", ( ) => ( {
  __esModule: true,
  default: { generate: ( ) => ( { zoom: ( ) => undefined, destroy: ( ) => undefined } ) },
  areaSpline: ( ) => "area-spline",
  spline: ( ) => "spline",
  zoom: ( ) => undefined
} ) );

describe( "taxon page", ( ) => {
  beforeAll( ( ) => {
    // On the real page jQuery and these plugins come from the Rails asset
    // pipeline, not from webpack.
    Object.assign( jquery, { deparam: { querystring: ( ) => ( {} ) } } );
    Object.assign( jquery.fn, { taxonAutocomplete: ( ) => undefined, taxonMap: ( ) => undefined } );
    Object.assign( global, { $: jquery } );
  } );

  it( "gives every Font Awesome icon its base class", ( ) => {
    const store = createStore(
      combineReducers( {
        config, taxon, observations, leaders, photoModal
      } ),
      applyMiddleware( thunkMiddleware )
    );
    store.dispatch( setCurrentUser( {
      id: 1, login: "curator", roles: ["curator"], privileges: ["interaction"]
    } ) );
    store.dispatch( setTaxon( new inatjs.Taxon( {
      id: 1,
      name: "Branta canadensis",
      rank: "species",
      rank_level: 10,
      is_active: true,
      atlas_id: 1,
      flag_counts: { resolved: 1, unresolved: 1 }
    } ) ) );

    render( <Provider store={store}><AppContainer /></Provider> );

    expect( iconsMissingFontAwesomeBase( document.body ) ).toEqual( [] );
  } );
} );
