# frozen_string_literal: true

require "spec_helper"

describe AdminController do
  let( :admin_user ) { make_admin }

  describe "user_content" do
    render_views

    it "should load correctly for the requested user id" do
      user = User.make!
      sign_in admin_user
      get :user_content, params: { id: user.id }
      expect( assigns( :display_user ) ).to eq user
      expect( response.body ).to match( /Manage content by.*#{user.login}/m )
    end
  end

  describe "content of spammers that was not hidden automatically" do
    let( :spammer ) do
      user = User.make!
      user.update_columns( spammer: true )
      user
    end

    describe "update_user" do
      it "lets staff hide all content from the account" do
        sign_in admin_user
        put :update_user, params: { id: spammer.id, hide_content: true }
        expect( spammer.reload.content_hidden_by_user_id ).to eq admin_user.id
      end

      it "does not let curators hide all content from the account" do
        sign_in make_curator
        # admin_required ends the request with a throw that a controller spec does not catch
        catch( :abort ) { put :update_user, params: { id: spammer.id, hide_content: true } }
        expect( spammer.reload.content_hidden_at ).to be_nil
      end
    end

    describe "user_detail" do
      render_views

      before do
        allow( INatAPIService ).to receive( :geoip_lookup ).and_return( nil )
        sign_in admin_user
      end

      it "offers to hide all content while it is visible" do
        get :user_detail, params: { id: spammer.id }
        expect( response.body ).to include I18n.t( :hide_all_content_from_this_account )
      end

      it "shows who confirmed the hide in place of the button" do
        confirmer = make_admin
        spammer.hide_content!( confirmed_by: confirmer )
        get :user_detail, params: { id: spammer.id }
        expect( response.body ).not_to include I18n.t( :hide_all_content_from_this_account )
        expect( response.body ).to include confirmer.login
      end
    end
  end
end
