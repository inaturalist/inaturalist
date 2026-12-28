# frozen_string_literal: true

require "spec_helper"

describe ApplicationHelper do
  describe "hyperlink_mentions" do
    it "links known user mentions in text" do
      User.make!( login: "testmention" )
      str = "Hello @testmention!"
      expect( hyperlink_mentions( str ) ).to eq(
        "Hello <a href=\"http://test.host/people/testmention\">@testmention</a>!"
      )
    end

    it "does not link unknown logins" do
      str = "Hello @testmention!"
      expect( hyperlink_mentions( str ) ).to eq str
    end

    it "links mentions at the start and end of strings" do
      User.make!( login: "alpha" )
      User.make!( login: "beta" )
      str = "@alpha, @beta"
      expect( hyperlink_mentions( str ) ).to eq(
        "<a href=\"http://test.host/people/alpha\">@alpha</a>, " \
          "<a href=\"http://test.host/people/beta\">@beta</a>"
      )
    end

    it "properly links logins that are substrings of each other" do
      User.make!( login: "alpha" )
      User.make!( login: "alphabeta" )
      User.make!( login: "alphabetagamma" )
      str = "Hello @alpha, @alphabeta, @alphabetagamma"
      expect( hyperlink_mentions( str ) ).to eq(
        "Hello <a href=\"http://test.host/people/alpha\">@alpha</a>, " \
          "<a href=\"http://test.host/people/alphabeta\">@alphabeta</a>, " \
          "<a href=\"http://test.host/people/alphabetagamma\">@alphabetagamma</a>"
      )
    end

    it "ignores links that look like mentions" do
      user = create :user
      txt = <<~TXT
        Hey, it's <a rel="me" href="https://foo.bar/@#{user.login}">me</a>
      TXT
      expect( hyperlink_mentions( txt ) ).to eq txt
    end
  end

  describe "formatted_user_text" do
    describe "attribute filtering" do
      it "removes target" do
        formatted = formatted_user_text( '<a target="_blank" href="https://www.inaturalist.org">foo</a>' )
        expect( formatted ).not_to include "target"
        expect( formatted ).not_to include "_blank"
      end
    end
    describe "rel insertion" do
      let( :parsed_formatted_link ) do
        txt = '<a target="_blank" href="https://www.inaturalist.org">foo</a>'
        formatted = formatted_user_text( txt )
        Nokogiri::HTML( formatted ).at( "a" )
      end
      it "adds noopener" do
        expect( parsed_formatted_link[:rel] ).to include "noopener"
      end
      it "adds nofollow" do
        expect( parsed_formatted_link[:rel] ).to include "nofollow"
      end
    end
    describe "mentions" do
      let( :user ) { User.make!( login: "with__extra__underscores" ) }
      it "preserves user logins in mentions" do
        expect( formatted_user_text( "@#{user.login}" ) ).to include( ">@#{user.login}</a>" )
        expect( formatted_user_text( "<p>@#{user.login}</p>" ) ).to include( ">@#{user.login}</a>" )
      end
    end
    describe "post images panel snippet" do
      let( :user ) { User.make!( login: "riverwatcher" ) }
      let( :snippet ) do
        "<div class=\"post-figure\"><img src=\"https://static.inaturalist.org/post_images/123/large.jpg\" " \
          "alt=\"Heron by &#64;#{user.login} &quot;wading&quot;\" width=\"1024\" height=\"683\">" \
          "<p class=\"post-caption\">Riverweed (<em>Marathrum</em>). " \
          "<small class=\"post-credit\">Photo © @#{user.login}</small></p></div>"
      end
      let( :figure ) do
        Nokogiri::HTML( formatted_user_text( snippet, skip_simple_format: true ) ).at( "div.post-figure" )
      end

      it "keeps the image, its alt text and size, and the caption markup" do
        img = figure.at( "img" )
        expect( img[:src] ).to eq "https://static.inaturalist.org/post_images/123/large.jpg"
        expect( img[:alt] ).to eq "Heron by @riverwatcher \"wading\""
        expect( img[:width] ).to eq "1024"
        expect( img[:height] ).to eq "683"
        expect( figure.at( "p.post-caption em" ).text ).to eq "Marathrum"
        expect( figure.at( "p.post-caption small.post-credit" ) ).not_to be_nil
      end

      it "links a mention in the credit but not in the alt text" do
        expect( figure.css( "a" ).map( &:text ) ).to eq ["@riverwatcher"]
        expect( figure.at( "small.post-credit a" ) ).not_to be_nil
      end
    end
    it "should not break with nested lists" do
      expect(
        formatted_user_text( "<ul><li><ul><li>foo</li></ul></li></ul>" )
      ).to eq "<ul><li><ul><li>foo</li></ul></li></ul>"
    end
    it "should format text between lists" do
      txt = <<~TESTTEXT
        List 1
        1. point 1a
        2. point 2a

        In between Paragraph 1

        In between Paragraph 2

        List 2
        1. point 2a
        1. point 2b

        Extra paragraph 1

        Extra paragraph 2
      TESTTEXT
      expected_output_txt = <<~TESTTEXT
        <p>List 1</p>

        <ol>
        <li>point 1a</li>
        <li>point 2a</li>
        </ol>

        <p>In between Paragraph 1</p>

        <p>In between Paragraph 2</p>

        <p>List 2</p>

        <ol>
        <li>point 2a</li>
        <li>point 2b</li>
        </ol>

        <p>Extra paragraph 1</p>

        <p>Extra paragraph 2</p>
      TESTTEXT
      expect( formatted_user_text( txt ) ).to eq expected_output_txt.strip
    end
    it "should not add extranous tags to HTML" do
      html = <<~HTML
        <table>
          <tr>
            <th>Sambucus nigra (sensu stricto)</th>
            <th>Sambucus canadensis</th>
          </tr>
          <tr>
            <td>Larger, can be a small tree up to 10 m tall</td>
            <td>Smaller, shrub up to 2.5 m tall</td>
          </tr>
          <tr>
            <td>Branchlets with abundant lenticels</td>
            <td>Branchlets with sparse lenticels</td>
          </tr>
          <tr>
            <td>etc</td>
            <td>etc</td>
          </tr>
        </table>
      HTML
      formatted_html = <<~HTML
        <table class="table">
          <tr>
            <th>Sambucus nigra (sensu stricto)</th>
            <th>Sambucus canadensis</th>
          </tr>
          <tr>
            <td>Larger, can be a small tree up to 10 m tall</td>
            <td>Smaller, shrub up to 2.5 m tall</td>
          </tr>
          <tr>
            <td>Branchlets with abundant lenticels</td>
            <td>Branchlets with sparse lenticels</td>
          </tr>
          <tr>
            <td>etc</td>
            <td>etc</td>
          </tr>
        </table>
      HTML
      expect( formatted_user_text( html ) ).to eq formatted_html.strip
      expect( formatted_user_text( html, skip_simple_formatting: true ) ).to eq formatted_html.strip
    end
    it "should add the table class to tables" do
      expect(
        formatted_user_text( "<table><tr><td>foo</td></tr></table>" )
      ).to eq( '<table class="table"><tr><td>foo</td></tr></table>' )
    end
    it "should return valid HTML from poorly-indented markdown" do
      bad_markdown = <<~MKDN
        - foo
        bar
         - baz
      MKDN
      formatted = formatted_user_text( bad_markdown )
      expected_html = <<~HTML
        <ul>
        <li>foo
        bar

        <ul>
        <li>baz</li>
        </ul>
        </li>
        </ul>
      HTML
      expect( formatted ).to eq expected_html.strip
    end
    it "should handle nested lists in html" do
      text = <<~HTML
        <ul>
           <li>Foo</li>
           <li>Bar
             <ul>
               <li>Baz</li>
            </ul>
           </li>
        </ul>
      HTML
      expected_html = <<~HTML
        <ul>
           <li>Foo</li>
           <li>Bar
             <ul>
               <li>Baz</li>
            </ul>
           </li>
        </ul>
      HTML
      expect( formatted_user_text( text ) ).to eq expected_html.strip
    end

    it "should handle nested lists in markdown" do
      text = <<~MKDN
        - Foo
        - Bar
          - Baz
      MKDN
      expected_html = <<~HTML
        <ul>
        <li>Foo</li>
        <li>Bar

        <ul>
        <li>Baz</li>
        </ul>
        </li>
        </ul>
      HTML
      expect( formatted_user_text( text ) ).to eq expected_html.strip
    end

    it "should insert linebreaks for newlines" do
      text = <<~MKDN
        this
        is my
        poem
      MKDN
      expected = <<~HTML
        <p>this<br>
        is my<br>
        poem</p>
      HTML
      expect( formatted_user_text( text ) ).to eq expected.strip
    end

    it "should not insert linebreaks inside of img tags" do
      text = <<~MKDN
        <img
        src="https://some.where/nice.jpg"
        width="500">
      MKDN
      expect( formatted_user_text( text ) ).not_to match( /<br/ )
    end
  end

  describe "#image_url" do
    subject { image_url source, options }

    let( :source ) { "/" }
    let( :options ) { {} }
    let( :assigned_site ) { build :site, url: "https://site-example.org" }
    let( :base_url ) { "http://option-example.org" }

    context "when source is path" do
      let( :source ) { "/source_path" }

      context "with optional base_url" do
        let( :options ) { { base_url: base_url } }

        it do
          is_expected.to eq URI.join(base_url, source).to_s
        end
      end

      context "with site assigned" do
        before { @site = assigned_site }

        it { is_expected.to eq URI.join( assigned_site.url, source ).to_s }
      end

      context "with neither base or site" do
        before { controller.request.host = UrlHelper.root_url }

        it { is_expected.to eq URI.join(UrlHelper.root_url, source).to_s }
      end
    end

    context "when source is whitelisted asset" do
      let( :source ) { "bird.png" }

      context "with optional base_url" do
        let( :options ) { { base_url: base_url } }

        it { is_expected.to eq URI.join( base_url, "/assets/#{source}" ).to_s }
      end

      context "with site assigned" do
        before { @site = assigned_site }

        it { is_expected.to eq URI.join( assigned_site.url, "/assets/#{source}" ).to_s }
      end

      context "with neither base or site" do
        before { controller.request.host = UrlHelper.root_url }

        it { is_expected.to eq URI.join( UrlHelper.root_url, "/assets/#{source}" ).to_s }
      end
    end

    context "when source is asset" do
      let( :source ) { "example_asset.jpg" }

      context "with optional base_url" do
        let( :options ) { { base_url: base_url } }

        it { is_expected.to eq URI.join( base_url, source ).to_s }
      end

      context "with site assigned" do
        before { @site = assigned_site }

        it { is_expected.to eq URI.join( assigned_site.url, source ).to_s }
      end

      context "with neither base or site" do
        before { controller.request.host = UrlHelper.root_url }

        it { is_expected.to eq URI.join( UrlHelper.root_url, source ).to_s }
      end
    end

    context "when source is url" do
      let( :source ) { "http://example.org/asset_path.jpg" }

      context "with optional base_url" do
        let( :options ) { { base_url: base_url } }

        it { is_expected.to eq URI.join( base_url, source ).to_s }
      end

      context "with site assigned" do
        before { @site = assigned_site }

        it { is_expected.to eq URI.join( assigned_site.url, source ).to_s }
      end

      context "with neither base or site" do
        before { controller.request.host = UrlHelper.root_url }

        it { is_expected.to eq URI.join( UrlHelper.root_url, source ).to_s }
      end
    end
  end

  describe "commas_and" do
    describe "default" do
      it "should use commas as separators" do
        expect( commas_and( %w(foo bar baz) ) ).to include( "foo, bar" )
      end
      it "should use and before the last item" do
        expect( commas_and( %w(foo bar baz) ) ).to include( "and baz" )
      end
    end
    # describe "in Hebrew" do
    #   it "should work" do
    #     I18n.with_locale( :es ) do
    #       expect( commas_and( %w(foo bar baz) ) ).to eq( "foo, bar y baz" )
    #     end
    #   end
    # end
  end

  describe "update_tagline_for" do
    include UsersHelper
    before { enable_has_subscribers }
    after { disable_has_subscribers }

    it "states an observation field value was added" do
      without_delay do
        o = Observation.make!
        ofv = ObservationFieldValue.make!( observation: o, user: User.make! )
        expect( update_tagline_for( UpdateAction.last, skip_links: true ) ).to match(
          "#{ofv.user.login} added a value for .* to an observation by #{o.user.login}"
        )
      end
    end

    it "states an observation field value was updated" do
      without_delay do
        o = Observation.make!
        ofv = ObservationFieldValue.make!( observation: o, user: o.user )
        ofv.updater = User.make!
        ofv.save
        expect( update_tagline_for( UpdateAction.last, skip_links: true ) ).to match(
          "#{ofv.updater.login} updated a value for .* on an observation by #{o.user.login}"
        )
      end
    end
  end

  describe "update_tagline_for with bold_logins" do
    include UsersHelper

    let( :observation ) { Observation.make! }
    let( :options ) { { skip_links: true, bold_logins: true } }

    def bold( user )
      "<strong>#{user.login}</strong>"
    end

    it "bolds the commenter and the observation owner" do
      comment = Comment.make!( parent: observation )
      update = UpdateAction.new( notification: "activity", resource: observation, notifier: comment,
        resource_owner: observation.user )
      tagline = update_tagline_for( update, options )
      expect( tagline ).to be_html_safe
      expect( tagline ).to include( bold( comment.user ), bold( observation.user ) )
    end

    it "bolds the mentioning user" do
      comment = Comment.make!( parent: observation )
      update = UpdateAction.new( notification: "mention", resource: observation, notifier: comment )
      expect( update_tagline_for( update, options ) ).to include( bold( comment.user ) )
    end

    it "bolds both users for observation field values" do
      ofv = ObservationFieldValue.make!( observation: observation, user: User.make! )
      update = UpdateAction.new( notification: "activity", resource: observation, notifier: ofv )
      expect( update_tagline_for( update, options ) ).to include( bold( ofv.user ), bold( observation.user ) )
    end

    it "bolds the inviter and escapes the project title" do
      invitation = ProjectUserInvitation.make!( project: Project.make!( title: "Moths <i>& more" ) )
      update = UpdateAction.new( notification: "invited", resource: invitation, notifier: invitation )
      tagline = update_tagline_for( update, options )
      expect( tagline ).to be_html_safe
      expect( tagline ).to include( bold( invitation.user ), "Moths &lt;i&gt;&amp; more" )
    end

    it "does not bold logins by default" do
      comment = Comment.make!( parent: observation )
      update = UpdateAction.new( notification: "activity", resource: observation, notifier: comment )
      expect( update_tagline_for( update, skip_links: true ) ).not_to include( "<strong>" )
    end
  end

  describe "notification_url_for" do
    let( :observation ) { Observation.make! }
    let( :comment ) { Comment.make!( parent: observation ) }

    it "links activity to the resource, anchored at the comment" do
      update = UpdateAction.new( notification: "activity", resource: observation, notifier: comment )
      expect( notification_url_for( update ) ).to end_with(
        "/observations/#{observation.id}#activity_comment_#{comment.uuid}"
      )
    end

    it "links activity to the resource, anchored at the identification" do
      identification = Identification.make!( observation: observation )
      update = UpdateAction.new( notification: "activity", resource: observation, notifier: identification )
      expect( notification_url_for( update ) ).to end_with(
        "/observations/#{observation.id}#activity_identification_#{identification.uuid}"
      )
    end

    it "links a mention to the notifier" do
      update = UpdateAction.new( notification: "mention", resource: observation, notifier: comment )
      expect( notification_url_for( update ) ).to end_with( "/comments/#{comment.id}#activity_comment_#{comment.uuid}" )
    end
  end

  describe "create_announcement_impression" do
    let( :ip ) { "127.0.0.1" }
    let( :request ) do
      double(
        "request",
        env: { "REMOTE_ADDR" => ip }
      )
    end

    it "creates announcement impressions for the logged-in user" do
      user = User.make!
      allow_any_instance_of( ApplicationHelper ).to receive( :user_signed_in? ).and_return( true )
      allow_any_instance_of( ApplicationHelper ).to receive( :current_user ).and_return( user )
      allow_any_instance_of( ApplicationHelper ).to receive( :request ).and_return( request )

      announcement = Announcement.make!
      expect( AnnouncementImpression.count ).to eq 0
      create_announcement_impression( announcement )

      expect( AnnouncementImpression.count ).to eq 1
      impression = AnnouncementImpression.first
      expect( impression.announcement ).to eq announcement
      expect( impression.user ).to eq user
      expect( impression.request_ip ).to eq ip
      expect( impression.impressions_count ).to eq 1
    end

    it "creates announcement impressions for the request_ip" do
      allow_any_instance_of( ApplicationHelper ).to receive( :user_signed_in? ).and_return( false )
      allow_any_instance_of( ApplicationHelper ).to receive( :current_user ).and_return( nil )
      allow_any_instance_of( ApplicationHelper ).to receive( :request ).and_return( request )

      announcement = Announcement.make!
      expect( AnnouncementImpression.count ).to eq 0
      create_announcement_impression( announcement )

      expect( AnnouncementImpression.count ).to eq 1
      impression = AnnouncementImpression.first
      expect( impression.announcement ).to eq announcement
      expect( impression.user ).to be_nil
      expect( impression.request_ip ).to eq ip
      expect( impression.impressions_count ).to eq 1
    end
  end

  describe "t_with_fallback" do
    it "returns the new key translation when both keys exist" do
      allow( I18n ).to receive( :has_t? ).with( :old_key ).and_return( true )
      allow( I18n ).to receive( :has_t? ).with( :new_key ).and_return( true )
      allow( I18n ).to receive( :t ).with( :new_key ).and_return( "new translation" )
      expect( t_with_fallback( :new_key, :old_key ) ).to eq "new translation"
    end

    it "returns the old key translation when only the old key exists" do
      allow( I18n ).to receive( :has_t? ).with( :old_key ).and_return( true )
      allow( I18n ).to receive( :has_t? ).with( :new_key ).and_return( false )
      allow( I18n ).to receive( :t ).with( :old_key ).and_return( "old translation" )
      expect( t_with_fallback( :new_key, :old_key ) ).to eq "old translation"
    end

    it "returns the new key translation when neither key exists" do
      allow( I18n ).to receive( :has_t? ).with( :old_key ).and_return( false )
      allow( I18n ).to receive( :has_t? ).with( :new_key ).and_return( false )
      allow( I18n ).to receive( :t ).with( :new_key ).and_return( "translation missing: en.new_key" )
      expect( t_with_fallback( :new_key, :old_key ) ).to eq "translation missing: en.new_key"
    end

    it "returns the new key translation when only the new key exists" do
      allow( I18n ).to receive( :has_t? ).with( :old_key ).and_return( false )
      allow( I18n ).to receive( :has_t? ).with( :new_key ).and_return( true )
      allow( I18n ).to receive( :t ).with( :new_key ).and_return( "new translation" )
      expect( t_with_fallback( :new_key, :old_key ) ).to eq "new translation"
    end
  end

  describe "absolute_url_or_relative_to_site" do
    let( :site ) do
      Site.make!
    end

    it "returns absolute urls" do
      url = "https://help.inaturalist.org/en/support/home"
      expect( absolute_url_or_relative_to_site( site: site, url: url ) ).to eq url
    end

    it "generates urls with paths relative to site url" do
      path = "/pages/terms"
      expect( absolute_url_or_relative_to_site( site: site, url: path ) ).to eq(
        URI.join( site.url.to_s, path ).to_s
      )
    end
  end

  describe "#user_image" do
    let( :user ) { User.make! }

    it "includes a size class" do
      html = user_image( user, size: "thumb" )
      expect( html ).to include( "user_image--thumb" )
    end

    it "includes inline dimensions by default" do
      html = user_image( user, size: "thumb" )
      expect( html ).to include( "width:" )
      expect( html ).to include( "height:" )
      expect( html ).to include( "max-width:" )
    end

    it "omits inline dimensions when no_inline_dimensions is true" do
      html = user_image( user, size: "thumb", no_inline_dimensions: true )
      expect( html ).not_to include( "width:" )
      expect( html ).not_to include( "height:" )
      expect( html ).not_to include( "max-width:" )
    end

    it "still sets background-image when no_inline_dimensions is true" do
      html = user_image( user, size: "thumb", no_inline_dimensions: true )
      expect( html ).to include( "background-image:" )
    end
  end

  describe "masked_email" do
    context "with a typical email address" do
      it "keeps the first character, adds three stars, and keeps the full domain" do
        expect( masked_email( "user10@example.org" ) ).to eq( "u***@example.org" )
      end

      it "keeps subdomains and multi-part suffixes intact" do
        expect( masked_email( "jane@mail.example.co.uk" ) ).to eq( "j***@mail.example.co.uk" )
      end

      it "preserves the case of the original address" do
        expect( masked_email( "Jane.Doe@Example.org" ) ).to eq( "J***@Example.org" )
      end

      it "does not reveal the rest of the local part" do
        expect( masked_email( "secretname@example.org" ) ).not_to include( "ecretname" )
      end
    end

    context "with local parts of different lengths" do
      it "uses a fixed number of stars regardless of length" do
        short = masked_email( "ab@example.org" )
        long = masked_email( "abcdefghijklmnop@example.org" )

        expect( short ).to eq( "a***@example.org" )
        expect( long ).to eq( "a***@example.org" )
      end

      it "handles a single-character local part" do
        expect( masked_email( "a@x.com" ) ).to eq( "a***@x.com" )
      end
    end

    context "with unusual but valid input" do
      it "strips surrounding whitespace" do
        expect( masked_email( "  user@example.org\n" ) ).to eq( "u***@example.org" )
      end

      it "splits on the last @ when the local part contains one" do
        expect( masked_email( '"a@b"@example.org' ) ).to eq( '"***@example.org' )
      end

      it "handles a multibyte first character" do
        expect( masked_email( "émile@example.fr" ) ).to eq( "é***@example.fr" )
      end
    end

    context "with invalid input" do
      it "returns a generic mask when there is no @" do
        expect( masked_email( "not-an-email" ) ).to eq( "***" )
      end

      it "returns a generic mask when the local part is empty" do
        expect( masked_email( "@example.org" ) ).to eq( "***" )
      end

      it "returns a generic mask for an empty string" do
        expect( masked_email( "" ) ).to eq( "***" )
      end

      it "returns a generic mask for nil" do
        expect( masked_email( nil ) ).to eq( "***" )
      end

      it "documents current behavior when the domain is missing" do
        expect( masked_email( "user@" ) ).to eq( "u***@" )
      end
    end
  end
end
