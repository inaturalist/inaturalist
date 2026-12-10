# frozen_string_literal: true

module PostsHelper
  # Lists the post's images and the user's unclaimed uploads the form refers
  # to, with the form's unsaved fields and removals, so a preview or a failed
  # save keeps them
  def images_panel_payload( post, user: current_user )
    referenced_ids = post.referenced_image_ids + post.image_fields.keys
    images = PostImage.where( post_id: nil, user_id: user.id, id: referenced_ids )
    images = images.or( PostImage.where( post_id: post.id ) ) if post.persisted?
    images = images.where.not( id: post.removed_image_ids ).order( :id ).to_a
    {
      images: images.map do | image |
        image.upload_json.merge( post.image_fields.fetch( image.id, {} ).symbolize_keys )
      end,
      # Not a cover the post can't have, e.g. someone else's unclaimed upload
      coverImageId: images.find {| image | image.id == post.cover_image_id }&.id,
      removedImageIds: post.removed_image_ids
    }
  end
end
