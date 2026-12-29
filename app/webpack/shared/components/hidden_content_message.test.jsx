import React from "react";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import HiddenContentMessage from "./hidden_content_message";

// $ is a Rails-injected global; the popover asks it for its container
global.$ = ( ) => ( { get: ( ) => document.body } );

const curator = { id: 2, roles: ["curator"] };

describe( "HiddenContentMessage", ( ) => {
  it( "explains a hide that comes from the author's account, which has no moderator action", async ( ) => {
    const item = { uuid: "abc", hidden: true, user: { id: 1 } };
    render(
      <HiddenContentMessage item={item} itemType="comments" config={{ currentUser: curator }} />
    );
    await userEvent.click( screen.getByText( "content_hidden" ) );
    expect(
      screen.getByText( "content_hidden_because_account_marked_as_spam" )
    ).toBeInTheDocument( );
  } );
} );
