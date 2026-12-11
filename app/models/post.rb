# frozen_string_literal: true

class Post < ApplicationRecord
  BLOG_V2_ATTRIBUTES = %w(cover_image_id featured_at mobile_featured_at locale blog_category_id).freeze
  IMAGE_FIELDS = %w(caption attribution alt).freeze
  POSTS_JSON_PRELOADS = [
    { user: :site },
    :stored_preferences,
    :parent,
    :tags,
    :cover_image,
    :blog_category
  ].freeze

  acts_as_elastic_model

  acts_as_spammable fields: [:title, :body],
    comment_type: "blog-post"
  acts_as_taggable
  include ActsAsUUIDable
  before_validation :set_uuid
  def set_uuid
    self.uuid ||= SecureRandom.uuid
    self.uuid = uuid.downcase
    true
  end

  has_subscribers to: {
    comments: { notification: "activity", include_owner: true }
  }
  notifies_subscribers_of :parent, {
    on: [:update, :create],
    unless: lambda {| post |
      post.draft? || !post.saved_change_to_published_at?
    },
    if: lambda {| post, project, subscription |
      return true unless post.parent_type == "Project"

      project_user = project.project_users.where( user_id: subscription.user_id ).first
      # as it stands right now, collection/umbrella projects don't necessarily
      # create ProjectUsers, so only check preferences if one exists
      return true unless project_user

      project_user.prefers_updates?
    },
    notification: "created_post",
    include_notifier: true
  }
  notifies_users :mentioned_users,
    on: :save,
    delay: false,
    notification: "mention",
    if: ->( u ) { u.prefers_receive_mentions? }
  belongs_to :parent, polymorphic: true
  belongs_to :user
  has_many :comments, as: :parent, dependent: :destroy
  has_and_belongs_to_many :observations, -> { distinct }
  has_many :post_images, dependent: :destroy
  # autosave: the cover's image_fields are saved with the post
  belongs_to :cover_image, class_name: "PostImage", optional: true, autosave: true
  belongs_to :blog_category, optional: true

  # The user saving the post, set by the controller; the author when nothing
  # sets it (console, scripts). Only their unclaimed PostImages can be claimed
  # by the post (see sync_post_images).
  attr_writer :editor

  validates_length_of :title, in: 1..2000
  validates_length_of :body, in: 1..1_000_000
  validates_presence_of :parent
  validates :locale, inclusion: { in: I18N_SUPPORTED_LOCALES }, allow_blank: true
  validate :user_must_be_on_site_long_enough
  validate :blog_fields_only_on_blog_v2_sites
  validate :blog_category_on_post_site
  validate :cover_image_belongs_to_post
  validate :cover_image_alt_to_publish
  validate :tag_list_length

  before_validation :assign_cover_image_fields
  before_save :skip_update_for_draft
  after_save :update_user_counter_cache
  after_save :destroy_updates_if_unpublished
  after_save :sync_post_images
  after_save do
    @image_fields = nil
    @removed_image_ids = nil
  end
  after_destroy :update_user_counter_cache

  scope :published, -> { where( "published_at IS NOT NULL" ) }
  scope :unpublished, -> { where( "published_at IS NULL" ) }
  # SQL search for PostsController#search while blog_v2_search is off
  scope :dbsearch, lambda {| parent, q |
    where( parent: parent ).where( "posts.title ILIKE ? OR posts.body ILIKE ?", "%#{q}%", "%#{q}%" )
  }
  scope :featured, -> { where( parent_type: "Site" ).where.not( featured_at: nil ).order( featured_at: :desc ) }
  scope :mobile_featured, lambda {
    where( parent_type: "Site" ).where.not( mobile_featured_at: nil ).order( mobile_featured_at: :desc )
  }
  scope :in_category, ->( slug ) { joins( :blog_category ).where( blog_categories: { slug: slug } ) }

  FORMATTING_SIMPLE = "simple"
  FORMATTING_NONE = "none"
  preference :formatting, :string, default: FORMATTING_SIMPLE

  preference :no_comments, :boolean, default: false

  ALLOWED_TAGS = %w(
    a
    abbr
    acronym
    audio
    b
    blockquote
    br
    cite
    code
    del
    div
    dl
    dt
    dt
    em
    embed
    h1
    h2
    h3
    h4
    h5
    h6
    hr
    i
    iframe
    img
    ins
    li
    object
    ol
    p
    param
    pre
    s
    small
    source
    strike
    strong
    sub
    sup
    table
    td
    tfoot
    th
    thead
    tr
    ul
  ).freeze

  ALLOWED_ATTRIBUTES = %w(
    abbr
    align
    alt
    cite
    class
    controls
    frameborder
    frameBorder
    height
    href
    name
    preload
    rel
    seamless
    src
    style
    target
    title
    value
    width
    xml:lang
  ).freeze

  def featured
    featured_at.present?
  end

  def featured=( value )
    checked = ActiveModel::Type::Boolean.new.cast( value )
    self.featured_at = checked ? ( featured_at || Time.now ) : nil
  end

  def mobile_featured
    mobile_featured_at.present?
  end

  def mobile_featured=( value )
    checked = ActiveModel::Type::Boolean.new.cast( value )
    self.mobile_featured_at = checked ? ( mobile_featured_at || Time.now ) : nil
  end

  def fallback_cover_url
    parent.shareable_image.url if parent.is_a?( Site ) && parent.shareable_image?
  end

  def user_must_be_on_site_long_enough
    return unless !is_a?( Trip ) && published? && user.created_at > 24.hours.ago

    errors.add( :user, :must_be_on_site_long_enough )
  end

  def blog_fields_only_on_blog_v2_sites
    return if parent.is_a?( Site ) && parent.blog_v2?

    %i[featured_at mobile_featured_at blog_category_id].select {| attr | send( attr ).present? }.each do | attr |
      errors.add( attr, :not_available_on_this_post )
    end
  end

  def blog_category_on_post_site
    return unless parent_type == "Site" && blog_category && blog_category.site_id != parent_id

    errors.add( :blog_category, :must_belong_to_post_site )
  end

  def editor
    @editor || user
  end

  # { PostImage id => fields } from the images panel. Not nested attributes:
  # those take any PostImage column, and go to the previous cover when they
  # come before cover_image_id in the params
  def image_fields
    @image_fields || {}
  end

  # prevent overwriting the post's images
  # sync_post_images handles this
  def post_image_ids=( _ids ); end

  def referenced_image_ids
    ids = body.to_s.scan( PostImage::BODY_URL_ID ).flatten.map( &:to_i )
    ids << cover_image_id if cover_image_id
    ids.uniq
  end

  def image_fields=( fields )
    fields = fields.to_unsafe_h if fields.respond_to?( :to_unsafe_h )
    fields = {} unless fields.is_a?( Hash )
    @image_fields = fields.each_with_object( {} ) do | ( image_id, values ), memo |
      memo[image_id.to_i] = values.stringify_keys.slice( *IMAGE_FIELDS ) if values.is_a?( Hash )
    end
  end

  def removed_image_ids
    @removed_image_ids || []
  end

  def removed_image_ids=( ids )
    ids = [] unless ids.is_a?( Array )
    @removed_image_ids = ids.grep( String ).map( &:to_i ) + ids.grep( Integer )
  end

  # Before validation, so publishing sees an alt sent in the same save
  def assign_cover_image_fields
    return unless cover_image && ( fields = image_fields[cover_image.id] )

    cover_image.assign_attributes( fields )
  end

  def cover_image_belongs_to_post
    return if cover_image.nil? || ( id && cover_image.post_id == id ) || claimable?( cover_image )

    errors.add( :cover_image, :must_be_one_of_the_post_images )
  end

  # An unclaimed upload by whoever is saving the post, which sync_post_images
  # claims after save
  def claimable?( post_image )
    editor.present? && post_image.post_id.nil? && post_image.user_id == editor.id
  end

  # Claims the editor's unclaimed uploads used in the body or as the cover, and
  # releases the ones removed in the panel.
  def sync_post_images
    return unless editor

    in_use = referenced_image_ids
    PostImage.where( id: in_use, post_id: nil, user_id: editor.id ).update_all( post_id: id ) if in_use.any?
    if image_fields.any?
      post_images.where( id: image_fields.keys ).where.not( id: cover_image_id ).find_each do | image |
        image.update!( image_fields[image.id] )
      end
    end
    post_images.where( id: removed_image_ids - in_use ).update_all( post_id: nil ) if removed_image_ids.any?
    association( :cover_image ).reset
    association( :post_images ).reset
  end

  def cover_image_alt_to_publish
    return unless published? && cover_image && cover_image.alt.blank?

    errors.add( :cover_image, :needs_alt_text_to_publish )
  end

  def tag_list_length
    return unless tag_list.join( ", " ).length > 750

    errors.add( :tag_list, :too_long )
  end

  def skip_update_for_draft
    @skip_update = true if draft?
    true
  end

  def update_user_counter_cache
    if parent_type == "User" && ( saved_change_to_published_at? || destroyed? )
      User.where( id: user_id ).update_all( journal_posts_count: user.journal_posts.published.count )
    end
    true
  end

  def destroy_updates_if_unpublished
    return if published?

    UpdateAction.delete_and_purge( { notifier_type: "Post", notifier_id: id } )
  end

  # Overrides the acts_as_spammable callback, so it must stay below that call
  def flagged_with( flag, _options )
    evaluate_new_flag_for_spam( flag )
    flags.reload
    elastic_index!
  end

  def to_s
    "<Post #{id}: #{to_plain_s}>"
  end

  def to_plain_s( options = {} )
    s = title || ""
    s += ", by #{user.try( :login )}" unless options[:no_user]
    s
  end

  def to_param
    "#{id}-#{title.parameterize}"
  end

  def draft?
    published_at.blank?
  end

  def published?
    !published_at.blank? && errors[:published_at].blank?
  end

  def editable_by?( user )
    return false unless user.is_a?( User )
    return true if user_id == user.id
    return true if parent.journal_owned_by? user

    user_id == user.id
  end

  def mentioned_users
    return [] unless published? && body

    body.mentioned_users
  end
end
