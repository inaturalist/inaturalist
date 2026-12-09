# frozen_string_literal: true

require "spec_helper"

describe PostsHelper do
  describe "images_panel_payload" do
    let( :user ) { User.make! }
    let( :post ) { Post.make!( :draft, parent: Site.make!, user: user ) }

    def payload( record = post, extra_ids: nil )
      helper.images_panel_payload( record, user: user, extra_ids: extra_ids )
    end

    def image_ids( ... )
      payload( ... )[:images].map {| image | image[:id] }
    end

    it "lists the post's images, whoever uploaded them, as claimed" do
      own = PostImage.make!( post: post, user: user )
      someone_elses = PostImage.make!( post: post )
      expect( image_ids ).to eq [own.id, someone_elses.id]
      expect( payload[:images].map {| image | image[:claimed] } ).to eq [true, true]
    end

    it "gives each image its upload JSON" do
      image = PostImage.make!( post: post, user: user, alt: "A heron" )
      expect( payload[:images].first ).to include( image.upload_json )
    end

    it "lists the user's unclaimed uploads used in the body, as unclaimed" do
      upload = PostImage.make!( user: user )
      post.body = "<img src=\"#{upload.absolute_url( :large )}\">"
      expect( image_ids ).to eq [upload.id]
      expect( payload[:images].first[:claimed] ).to be false
    end

    it "lists the user's unclaimed uploads the panel sent with the form" do
      upload = PostImage.make!( user: user )
      expect( image_ids( extra_ids: [upload.id.to_s] ) ).to eq [upload.id]
    end

    it "lists the user's unclaimed upload chosen as the cover, and gives its id" do
      upload = PostImage.make!( user: user )
      post.cover_image_id = upload.id
      expect( image_ids ).to eq [upload.id]
      expect( payload[:coverImageId] ).to eq upload.id
    end

    it "gives the id of a cover that is one of the post's images" do
      cover = PostImage.make!( post: post, alt: "A heron" )
      post.cover_image_id = cover.id
      expect( payload[:coverImageId] ).to eq cover.id
    end

    it "gives the cover the fields the form sent, which may not be saved yet" do
      cover = PostImage.make!( post: post, user: user, alt: "An egret", caption: "Saved caption" )
      body_image = PostImage.make!( post: post, user: user, alt: "A rock" )
      post.attributes = { cover_image_id: cover.id, cover_image_fields: { "alt" => "A heron", "caption" => "" } }
      expect( payload[:images].map {| image | image.slice( :id, :alt, :caption ) } ).to eq [
        { id: cover.id, alt: "A heron", caption: "" },
        { id: body_image.id, alt: "A rock", caption: nil }
      ]
    end

    it "has no cover id without a cover" do
      expect( payload[:coverImageId] ).to be_nil
    end

    it "leaves out the user's unclaimed uploads the form doesn't refer to" do
      PostImage.make!( user: user )
      expect( image_ids ).to be_empty
    end

    it "leaves out other people's unclaimed uploads, even as the cover" do
      someone_elses = PostImage.make!
      post.body = "<img src=\"#{someone_elses.absolute_url( :large )}\">"
      post.cover_image_id = someone_elses.id
      expect( image_ids( extra_ids: [someone_elses.id] ) ).to be_empty
      expect( payload[:coverImageId] ).to be_nil
    end

    it "leaves out another post's images" do
      other_posts = PostImage.make!( post: Post.make!( parent: Site.make!, user: user ), user: user )
      post.body = "<img src=\"#{other_posts.absolute_url( :large )}\">"
      expect( image_ids( extra_ids: [other_posts.id] ) ).to be_empty
    end

    it "works for a post that hasn't been saved" do
      upload = PostImage.make!( user: user )
      PostImage.make!( post: post )
      new_post = Post.new( parent: Site.make!, user: user, cover_image_id: upload.id )
      expect( image_ids( new_post ) ).to eq [upload.id]
    end

    it "ignores extra ids that aren't a list" do
      expect( image_ids( extra_ids: "1" ) ).to be_empty
    end
  end
end
