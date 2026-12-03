# frozen_string_literal: true

class PostImage < ApplicationRecord
  belongs_to :user, required: true
  belongs_to :post, optional: true

  # Finds PostImage ids in post bodies. Every storage path below contains
  # post_images/:id/, so this matches S3 and local URLs alike.
  BODY_URL_ID = %r{/post_images/(\d+)/}
  # Every style only shrinks to fit, so each one's size follows from the
  # original's (see dimensions)
  STYLE_GEOMETRIES = {
    original: "2048x2048>",
    large: "1024x1024>",
    medium: "500x500>",
    small: "240x240>"
  }.freeze
  STYLES = STYLE_GEOMETRIES.keys.freeze

  # Uploads start unclaimed (post_id NULL) until a post that uses them is
  # saved; ones never claimed are deleted by
  # inaturalist:delete_orphaned_post_images. A week, so a post left open
  # unsaved for a few days doesn't lose its images.
  scope :orphaned, -> { where( post_id: nil ).where( "created_at < ?", 7.days.ago ) }

  FILE_OPTIONS = {
    styles: proc {| attachment |
      fmt = { "image/gif" => :gif, "image/png" => :png, "image/webp" => :webp }.
        fetch( attachment.instance.file_content_type, :jpg )
      STYLE_GEOMETRIES.to_h do | style, geometry |
        resizer = ( style == :small ) ? :deanimator : :thumbnail
        [style, { geometry: geometry, format: fmt, processors: [resizer, :metadata_filter] }]
      end
    }
  }.freeze

  if CONFIG.usingS3
    has_attached_file :file, FILE_OPTIONS.merge(
      storage: :s3,
      s3_credentials: "#{Rails.root}/config/s3.yml",
      s3_protocol: CONFIG.s3_protocol || "https",
      s3_host_alias: CONFIG.s3_host || CONFIG.s3_bucket,
      s3_region: CONFIG.s3_region,
      bucket: CONFIG.s3_bucket,
      path: "post_images/:id/:style.:content_type_extension",
      url: ":s3_alias_url"
    )
    invalidate_cloudfront_caches :file, "post_images/:id/*"
  else
    has_attached_file :file, FILE_OPTIONS.merge(
      path: ":rails_root/public/attachments/post_images/:id/:style.:content_type_extension",
      url: "/attachments/post_images/:id/:style.:content_type_extension"
    )
  end

  validates_attachment :file,
    presence: true,
    content_type: { content_type: %w(image/jpeg image/png image/gif image/webp) },
    size: { less_than_or_equal_to: 20.megabytes }
  validate :alt_kept_on_published_cover

  # Must follow has_attached_file, which defines the post_process callbacks
  after_post_process :set_dimensions

  def absolute_url( style )
    url = file.url( style, timestamp: false )
    return url if url =~ %r{\Ahttps?://}

    UrlHelper.uri_join( UrlHelper.root_url, url )
  end

  # { style => { width:, height: } }, worked out from width and height (the
  # original style's size) with the same shrink-to-fit math Paperclip uses.
  # Empty when the original's size is unknown.
  def dimensions
    return {} unless width && height

    original = Paperclip::Geometry.new( width, height )
    STYLE_GEOMETRIES.transform_values do | geometry |
      resized = original.resize_to( geometry )
      # ImageMagick never writes a 0 px edge
      { width: [resized.width.to_i, 1].max, height: [resized.height.to_i, 1].max }
    end
  end

  def upload_json
    {
      id: id,
      width: width,
      height: height,
      dimensions: dimensions,
      caption: caption,
      attribution: attribution,
      alt: alt
    }.merge( STYLES.to_h {| style | [:"#{style}_url", absolute_url( style )] } )
  end

  # A post's cover_image in posts_json
  def cover_json
    upload_json.except( :id, :dimensions )
  end

  private

  # width and height are the original style's size; the other styles are
  # resized from it (see dimensions)
  def set_dimensions
    return unless ( staged = file.queued_for_write[:original] )

    self.width, self.height = FastImage.size( staged.path )
  end

  # Publishing requires alt text on the cover, so clearing it here would make
  # every later save of the post fail
  def alt_kept_on_published_cover
    return unless persisted? && will_save_change_to_alt? && alt.blank?
    return unless Post.published.where( cover_image_id: id ).exists?

    errors.add( :alt, :required_for_published_cover )
  end
end
