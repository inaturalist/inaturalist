import React from "react";
import { render, screen } from "@testing-library/react";
import FlashMessages from "./flash_messages";

describe( "FlashMessages", ( ) => {
  it( "links the spam notice to the site's moderation address", ( ) => {
    global.RAILS_FLASH = {};
    global.SITE = { help_email: "help@example.com", moderation_email: "moderation@example.com" };
    jest.spyOn( I18n, "t" ).mockImplementation( ( key, opts ) => (
      key === "item_flagged_notice_html"
        ? `<a href="mailto:${opts.help_email}">contact us</a>`
        : key
    ) );
    render( <FlashMessages config={{}} item={{ flags: [{ flag: "spam", resolved: false }] }} /> );
    expect( screen.getByRole( "link", { name: "contact us" } ) )
      .toHaveAttribute( "href", "mailto:moderation@example.com" );
  } );
} );
