# frozen_string_literal: true

module PostsHelper
  # Data for the images panel on the blog post form
  # (app/webpack/posts/images_panel): the post's own images, plus the user's
  # unclaimed uploads the form refers to in its body, as its cover, or in the
  # ids the panel sent (extra_ids), so they're still listed after a preview or
  # a failed save. Reads the post as it is in memory, saved or not.
  def images_panel_payload( post, user: current_user, extra_ids: params[:panel_image_ids] )
    referenced_ids = post.body.to_s.scan( PostImage::BODY_URL_ID ).flatten
    referenced_ids += extra_ids if extra_ids.is_a?( Array )
    referenced_ids << post.cover_image_id
    images = PostImage.where( post_id: nil, user_id: user.id, id: referenced_ids.compact.map( &:to_i ) )
    images = images.or( PostImage.where( post_id: post.id ) ) if post.persisted?
    images = images.order( :id ).to_a
    unsaved_cover_fields = ( post.cover_image_fields || {} ).symbolize_keys
    {
      images: images.map do | image |
        json = image.upload_json.merge( claimed: image.post_id.present? )
        # What the form sent for the cover, which a preview or a failed save hasn't saved
        ( image.id == post.cover_image_id ) ? json.merge( unsaved_cover_fields ) : json
      end,
      # Not a cover the post can't have, e.g. someone else's unclaimed upload
      coverImageId: images.find {| image | image.id == post.cover_image_id }&.id
    }
  end
end
