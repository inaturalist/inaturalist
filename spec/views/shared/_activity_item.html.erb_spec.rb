# frozen_string_literal: true

require "spec_helper"

describe "shared/_activity_item" do
  let( :comment ) { Comment.make!( body: "verify your account" ) }

  before { comment.user.update( content_hidden_at: Time.now ) }

  def render_for( viewer )
    sign_in viewer
    # Nested, as pages render it: an early return makes the partial nil, which a top-level render rejects
    render inline: "<%= render partial: 'shared/activity_item', object: comment %>", locals: { comment: comment }
  end

  it "renders nothing for a comment by a content-hidden account" do
    render_for( User.make! )
    expect( rendered ).to be_blank
  end

  it "shows curators the comment, marked as hidden because of the account" do
    render_for( make_curator )
    expect( rendered ).to include "verify your account"
    expect( rendered ).to include I18n.t( :content_hidden )
    expect( rendered ).to include I18n.t( :content_hidden_because_account_marked_as_spam )
  end
end
