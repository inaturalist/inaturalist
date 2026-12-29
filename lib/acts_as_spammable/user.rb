module ActsAsSpammable::User

  extend ActiveSupport::Concern

  included do
    before_save :set_content_hidden_on_spammer_change
    # Stays ahead of suspend_if_spammer, whose nested save replaces the saved changes this reads
    after_save :queue_content_hidden_cleanup
    after_save :suspend_if_spammer
  end

  class_methods do
    # Repairs what is derived from the account's content after content_hidden_at
    # is set or cleared. Works from the current state, so it can run again at any time.
    def update_content_after_hidden_change( user_id )
      user = User.find_by_id( user_id )
      return unless user

      if user.content_hidden_at?
        UpdateAction.delete_and_purge( notifier_type: "Comment", notifier_id: user.comments.select( :id ) )
        UpdateAction.delete_and_purge(
          notifier_type: "Identification", notifier_id: user.identifications.select( :id )
        )
      end

      # The account's own observations are hidden as a whole, so their taxa are left alone
      user.identifications.current.joins( :observation ).
        where( "observations.user_id != ?", user.id ).find_each do | identification |
        identification.skip_indexing = true
        identification.update_observation
        identification.update_obs_stats
        identification.update_categories
      end

      # Saving recomputes whether each one is active, which depends on its identification being hidden
      user.exemplar_identifications.find_each( &:save )

      identified_ids = user.identifications.select( :observation_id )
      commented_ids = user.comments.where( parent_type: "Observation" ).select( :parent_id )
      Observation.elastic_index!(
        scope: Observation.where( user_id: user.id ).
          or( Observation.where( id: identified_ids ) ).
          or( Observation.where( id: commented_ids ) )
      )
      Identification.elastic_index!( scope: Identification.where( observation_id: identified_ids ) )
    end
  end

  SPAMMER_COUNT_THRESHOLD = 3
  SPAM_RESEARCH_COUNT_THRESHOLD = 3
  DELETE_SPAM_AFTER = 7.days
  CONTENT_HIDE_MAX_ITEMS = 1_000

  def set_content_hidden_on_spammer_change
    return unless will_save_change_to_spammer?

    if spammer?
      self.content_hidden_at ||= Time.current if eligible_for_automatic_content_hide?
    elsif known_non_spammer?
      self.content_hidden_at = nil
      self.content_hidden_by_user_id = nil
    end
    # A nil spammer leaves the hide in place: resolving one of three spam
    # flags makes a still-suspended spammer unknown again
  end

  # Staff confirmation for a spammer the automatic rule left visible
  def hide_content!( confirmed_by: )
    return false unless spammer? && !content_hidden_at?

    update( content_hidden_at: Time.current, content_hidden_by_user_id: confirmed_by.id )
  end

  def queue_content_hidden_cleanup
    return unless saved_change_to_content_hidden_at?

    # No unique_hash: a reversal has to queue its own run while an earlier one is still working
    User.delay( priority: USER_INTEGRITY_PRIORITY ).update_content_after_hidden_change( id )
  end

  def eligible_for_automatic_content_hide?
    research_grade_observations = observations.has_quality_grade( Observation::RESEARCH_GRADE )
    return false if research_grade_observations.limit( SPAM_RESEARCH_COUNT_THRESHOLD ).count >=
      SPAM_RESEARCH_COUNT_THRESHOLD

    # Counts stop just past the cap so a prolific account is not counted in full
    item_count = [observations, identifications, comments].sum do | items |
      items.limit( CONTENT_HIDE_MAX_ITEMS + 1 ).count
    end
    item_count <= CONTENT_HIDE_MAX_ITEMS
  end

  def suspend_if_spammer
    if self.saved_change_to_spammer? && self.spammer?
      self.suspend!
    end
  end

  # TODO - what to do when the content is deleted? The spam count will go
  # down and the user will no longer look like a spammer.
  def update_spam_count
    self.spam_count = content_flagged_as_spam.length
    unless self.known_non_spammer?
      self.flags.reload
      if self.spam_count >= User::SPAMMER_COUNT_THRESHOLD || self.flags.detect{|f| f.flag == Flag::SPAM}
        # anyone with a high spam count is a spammer, except the good eggs
        self.spammer = true
      else
        # spammer === false represents known non-spammers. We want to make
        # sure to maintain that info and set the rest to nil (=unknown)
        self.spammer = nil
      end
    end
    self.save
  end

  def content_flagged_as_spam
    # The FlagsController is apparently the place to check for what
    # models use the acts_as_flaggable module
    Rakismet.spammable_models.map{ |klass|
      # User model is a "spammable" model, but users are not content
      next if klass == User
      # classes have different ways of getting to user, so just do
      # a join and enforce the user_id with a where clause
      klass.joins(:user).where(users: { id: self.id }).
        joins(:flags).where({ flags: { flag: Flag::SPAM, resolved: false } })
    }.compact.flatten.uniq
  end

  def flags_on_spam_content
    content_flagged_as_spam.map do |content|
      content.flags.where(flag: Flag::SPAM)
    end.flatten
  end

  def known_non_spammer?
    # it is important to use spammer and not spammer? since we are allowing
    # nil values to mean unknown, and false to mean non-spammer
    spammer == false
  end

  def set_as_non_spammer_if_meets_criteria
    return if known_non_spammer? || spammer?
    count_research_grade_observations =
      observations.has_quality_grade(Observation::RESEARCH_GRADE).count
    if count_research_grade_observations >= User::SPAM_RESEARCH_COUNT_THRESHOLD
      self.spammer = false
      self.save
    end
  end
end
