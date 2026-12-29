import React from "react";
import { render, screen } from "@testing-library/react";
import ActivityItemMenu from "./activity_item_menu";

const admin = { id: 2, roles: ["admin"], canNominateIdentification: ( ) => false };
const hide = { id: 1, action: "hide", created_at: "2026-12-28T00:00:00Z" };

describe( "ActivityItemMenu", ( ) => {
  it.each( [
    ["comment", {}],
    ["identification", { taxon: { id: 3 } }]
  ] )( "offers admins to unhide a %s only when a moderator hid it", ( _type, attrs ) => {
    const item = {
      uuid: "abc", hidden: true, user: { id: 1 }, ...attrs
    };
    const { rerender } = render(
      <ActivityItemMenu item={item} config={{ currentUser: admin }} />
    );
    expect( screen.queryByText( "unhide_content" ) ).not.toBeInTheDocument( );
    rerender(
      <ActivityItemMenu
        item={{ ...item, moderator_actions: [hide] }}
        config={{ currentUser: admin }}
      />
    );
    expect( screen.getByText( "unhide_content" ) ).toBeInTheDocument( );
  } );
} );
