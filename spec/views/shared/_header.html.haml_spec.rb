# frozen_string_literal: true

require "spec_helper"

describe "shared/_header" do
  before do
    assign( :site, Site.default )
    allow( view ).to receive( :current_user ).and_return( nil )
    allow( view ).to receive( :logged_in? ).and_return( false )
  end

  it "links to the blog just above journal posts in both community menus" do
    render partial: "shared/header"
    journal_links = Nokogiri::HTML( rendered ).css( "#header li > a[href='#{journals_path}']" )
    expect( journal_links.size ).to eq 2
    journal_links.each do | link |
      blog_link = link.parent.previous_element.at_css( "> a" )
      expect( blog_link.text.strip ).to eq "Blog"
      expect( blog_link["href"] ).to eq site_posts_path
    end
  end
end
