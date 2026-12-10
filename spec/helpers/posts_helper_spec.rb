# frozen_string_literal: true

require "spec_helper"

describe PostsHelper do
  describe "images_panel_payload" do
    let( :user ) { User.make! }
    let( :post ) { Post.make!( :draft, parent: Site.make!, user: user ) }

    def payload( record = post )
      helper.images_panel_payload( record, user: user )
    end

    it "lists the post's images, whoever uploaded them, and gives the cover's id" do
      own = PostImage.make!( post: post, user: user, alt: "A heron" )
      someone_elses = PostImage.make!( post: post )
      post.cover_image_id = own.id
      expect( payload[:images] ).to match [
        a_hash_including( own.upload_json ),
        a_hash_including( id: someone_elses.id )
      ]
      expect( payload[:coverImageId] ).to eq own.id
    end

    it "lists the user's unclaimed uploads the form refers to" do
      in_body = PostImage.make!( user: user )
      from_panel = PostImage.make!( user: user )
      cover = PostImage.make!( user: user )
      post.body = "<img src=\"#{in_body.absolute_url( :large )}\">"
      post.attributes = { cover_image_id: cover.id, image_fields: { from_panel.id.to_s => { "alt" => "" } } }
      result = payload
      expect( result[:images].map {| image | image[:id] } ).to eq [in_body, from_panel, cover].map( &:id )
      expect( result[:coverImageId] ).to eq cover.id
    end

    it "leaves out uploads the form doesn't refer to, other people's uploads and other posts' images" do
      PostImage.make!( user: user )
      someone_elses = PostImage.make!
      other_posts = PostImage.make!( post: Post.make!( parent: Site.make!, user: user ), user: user )
      post.body = "<img src=\"#{other_posts.absolute_url( :large )}\">"
      post.attributes = { cover_image_id: someone_elses.id, image_fields: { other_posts.id => { "alt" => "" } } }
      expect( payload ).to eq( images: [], coverImageId: nil, removedImageIds: [] )
    end

    it "leaves out images removed in the form, and gives their ids so the next save still removes them" do
      removed = PostImage.make!( post: post, user: user )
      kept = PostImage.make!( post: post, user: user )
      post.removed_image_ids = [removed.id.to_s]
      expect( payload[:images].map {| image | image[:id] } ).to eq [kept.id]
      expect( payload[:removedImageIds] ).to eq [removed.id]
    end

    it "gives images the fields the form sent, which may not be saved yet" do
      cover = PostImage.make!( post: post, user: user, alt: "An egret", caption: "Saved caption" )
      body_image = PostImage.make!( post: post, user: user, alt: "A rock" )
      untouched = PostImage.make!( post: post, user: user, alt: "A log" )
      post.attributes = {
        cover_image_id: cover.id,
        image_fields: {
          cover.id.to_s => { "alt" => "A heron", "caption" => "" },
          body_image.id.to_s => { "alt" => "A pebble" }
        }
      }
      expect( payload[:images].map {| image | image.slice( :id, :alt, :caption ) } ).to eq [
        { id: cover.id, alt: "A heron", caption: "" },
        { id: body_image.id, alt: "A pebble", caption: nil },
        { id: untouched.id, alt: "A log", caption: nil }
      ]
    end

    it "works for a post that hasn't been saved" do
      upload = PostImage.make!( user: user )
      new_post = Post.new( parent: Site.make!, user: user, cover_image_id: upload.id )
      expect( payload( new_post )[:images].map {| image | image[:id] } ).to eq [upload.id]
    end
  end
end
