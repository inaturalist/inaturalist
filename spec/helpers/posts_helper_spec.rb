# frozen_string_literal: true

require "spec_helper"

describe PostsHelper do
  describe "images_panel_payload" do
    let( :user ) { User.make! }
    let( :post ) { Post.make!( :draft, parent: Site.make!, user: user ) }

    def payload( record = post, extra_ids: nil )
      helper.images_panel_payload( record, user: user, extra_ids: extra_ids )
    end

    it "lists the post's images, whoever uploaded them, as claimed, and gives the cover's id" do
      own = PostImage.make!( post: post, user: user, alt: "A heron" )
      someone_elses = PostImage.make!( post: post )
      post.cover_image_id = own.id
      expect( payload[:images] ).to match [
        a_hash_including( own.upload_json.merge( claimed: true ) ),
        a_hash_including( id: someone_elses.id, claimed: true )
      ]
      expect( payload[:coverImageId] ).to eq own.id
    end

    it "lists the user's unclaimed uploads the form refers to, as unclaimed" do
      in_body = PostImage.make!( user: user )
      from_panel = PostImage.make!( user: user )
      cover = PostImage.make!( user: user )
      post.body = "<img src=\"#{in_body.absolute_url( :large )}\">"
      post.cover_image_id = cover.id
      result = payload( extra_ids: [from_panel.id.to_s] )
      expect( result[:images].map {| image | image.slice( :id, :claimed ) } ).to eq(
        [in_body, from_panel, cover].map {| image | { id: image.id, claimed: false } }
      )
      expect( result[:coverImageId] ).to eq cover.id
    end

    it "leaves out uploads the form doesn't refer to, other people's uploads and other posts' images" do
      PostImage.make!( user: user )
      someone_elses = PostImage.make!
      other_posts = PostImage.make!( post: Post.make!( parent: Site.make!, user: user ), user: user )
      post.body = "<img src=\"#{other_posts.absolute_url( :large )}\">"
      post.cover_image_id = someone_elses.id
      expect( payload( extra_ids: [someone_elses.id, other_posts.id] ) ).to eq( images: [], coverImageId: nil )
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

    it "works for a post that hasn't been saved" do
      upload = PostImage.make!( user: user )
      new_post = Post.new( parent: Site.make!, user: user, cover_image_id: upload.id )
      expect( payload( new_post )[:images].map {| image | image[:id] } ).to eq [upload.id]
    end

    it "ignores panel ids that aren't a list" do
      expect( payload( extra_ids: "1" )[:images] ).to be_empty
    end
  end
end
