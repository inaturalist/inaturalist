require "spec_helper"

describe User, "spam" do

  it "flags users with a high spam count as spammers" do
    u = User.make!
    expect(u.spammer?).to be false
    3.times{ Flag.make!(flaggable: Observation.make!(user: u), flag: Flag::SPAM) }
    u.reload
    expect(u.spammer?).to be true
  end

  it "suspends spammers" do
    u = User.make!
    expect(u.suspended_at).to be_nil
    3.times{ Flag.make!(flaggable: Observation.make!(user: u), flag: Flag::SPAM) }
    u.reload
    expect(u.suspended_at).to_not be_nil
  end

  it "knows what content has been flagged as spam" do
    u = User.make!
    expect(u.content_flagged_as_spam.count).to be 0
    3.times{ Flag.make!(flaggable: Observation.make!(user: u), flag: Flag::SPAM) }
    expect(u.content_flagged_as_spam.count).to be 3
  end

  it "doesn't count resolved flags toward spam content" do
    u = User.make!
    expect(u.content_flagged_as_spam.count).to be 0
    3.times{ Flag.make!(flaggable: Observation.make!(user: u), flag: Flag::SPAM) }
    expect(u.content_flagged_as_spam.count).to be 3
    Flag.last.update_column(:resolved, true)
    expect(u.content_flagged_as_spam.count).to be 2
  end

  it "updates spam count when content is flagged" do
    u = User.make!
    expect(u.spam_count).to be 0
    3.times{ Flag.make!(flaggable: Observation.make!(user: u), flag: Flag::SPAM) }
    u.reload
    expect(u.spam_count).to be 3
  end

  it "decrements spam count when flags are resolved" do
    u = User.make!
    expect(u.spam_count).to be 0
    3.times{ Flag.make!(flaggable: Observation.make!(user: u), flag: Flag::SPAM) }
    u.reload
    expect(u.spam_count).to be 3
    Flag.last.update(resolved: true, resolver: u)
    u.reload
    expect(u.content_flagged_as_spam.count).to be 2
  end

  it "knows all the spam flags on a users content" do
    u = User.make!
    expect(u.flags_on_spam_content.count).to eq 0
    3.times do
      obs = Observation.make!(user: u)
      Flag.make!(flaggable: obs, flag: Flag::SPAM)
      Flag.make!(flaggable: obs, flag: "something else")
    end
    expect(u.flags_on_spam_content.count).to eq 3
  end

  it "does not consider spam flags on a user a flag on another users content" do
    u = User.make!
    u2 = User.make!
    Flag.make!(flaggable: u2, flag: Flag::SPAM)
    expect(u.flags_on_spam_content.count).to eq 0
  end

  it "does not check for spam if description is blank" do
    u = User.make(email: 'foo+bar20150301@inaturalist.org')
    expect(u.description).to be_blank
    expect(u).to_not receive(:spam?)
    u.save
    expect(u).not_to be_flagged_as_spam
    expect(u).not_to be_suspended
    expect(u).not_to be_spammer
  end

  describe "set_as_non_spammer_if_meets_criteria" do
    it "should set spammer to false after 3 research grade observations" do
      u = User.make!
      make_research_grade_observation( user: u )
      expect( u.spammer ).to be nil
      make_research_grade_observation( user: u )
      expect( u.spammer ).to be nil
      make_research_grade_observation( user: u )
      u.reload
      expect( u.spammer ).to be false
    end
  end

  describe "set_content_hidden_on_spammer_change" do
    it "hides content when three items are flagged as spam" do
      u = User.make!
      3.times { Flag.make!( flaggable: Comment.make!( user: u ), flag: Flag::SPAM ) }
      u.reload
      expect( u.content_hidden_at ).not_to be_nil
      expect( u.content_hidden_by_user_id ).to be_nil
    end

    it "hides content with 2 research grade observations but not with 3" do
      hidden = User.make!
      2.times { make_research_grade_observation( user: hidden ) }
      hidden.update( spammer: true )
      expect( hidden.content_hidden_at ).not_to be_nil

      visible = User.make!
      3.times { make_research_grade_observation( user: visible ) }
      visible.update( spammer: true )
      expect( visible.content_hidden_at ).to be_nil
    end

    it "hides content at the item cap but not above it" do
      stub_const( "ActsAsSpammable::User::CONTENT_HIDE_MAX_ITEMS", 3 )
      at_cap = User.make!
      Observation.make!( user: at_cap )
      Identification.make!( user: at_cap )
      Comment.make!( user: at_cap )
      at_cap.update( spammer: true )
      expect( at_cap.content_hidden_at ).not_to be_nil

      over_cap = User.make!
      Observation.make!( user: over_cap )
      Identification.make!( user: over_cap )
      2.times { Comment.make!( user: over_cap ) }
      over_cap.update( spammer: true )
      expect( over_cap.content_hidden_at ).to be_nil
    end

    it "does not hide content when the account is suspended for another reason" do
      u = User.make!
      u.suspend!
      expect( u.content_hidden_at ).to be_nil
    end

    it "unhides content when the account is marked as a non-spammer" do
      u = User.make!
      u.update( spammer: true, content_hidden_by_user_id: User.make!.id )
      expect( u.content_hidden_at ).not_to be_nil
      u.unsuspend!
      expect( u.content_hidden_at ).to be_nil
      expect( u.content_hidden_by_user_id ).to be_nil
    end

    it "keeps content hidden when resolving a flag leaves the spammer status unknown" do
      u = User.make!
      flags = 3.times.map { Flag.make!( flaggable: Comment.make!( user: u ), flag: Flag::SPAM ) }
      flags.last.update( resolved: true, resolver: make_curator )
      u.reload
      expect( u.spammer ).to be_nil
      expect( u.content_hidden_at ).not_to be_nil
    end
  end

  describe "hide_content!" do
    let( :staff ) { make_admin }

    it "hides the content of a spammer and records who confirmed it" do
      u = User.make!
      u.update_columns( spammer: true )
      u.hide_content!( confirmed_by: staff )
      u.reload
      expect( u.content_hidden_at ).not_to be_nil
      expect( u.content_hidden_by_user_id ).to eq staff.id
    end

    it "does nothing for an account that is not a spammer" do
      u = User.make!
      u.hide_content!( confirmed_by: staff )
      expect( u.reload.content_hidden_at ).to be_nil
    end
  end

  describe "queue_content_hidden_cleanup" do
    it "queues the cleanup when content is hidden and again when it is unhidden" do
      cleanup_jobs = Delayed::Job.where( "handler LIKE '%update_content_after_hidden_change%'" )
      u = User.make!
      u.update( spammer: true )
      expect( cleanup_jobs.count ).to eq 1
      u.unsuspend!
      expect( cleanup_jobs.count ).to eq 2
    end
  end

  describe "update_content_after_hidden_change" do
    let( :spammer ) { User.make! }

    def change_content_hidden_at( value )
      spammer.update( content_hidden_at: value )
      User.update_content_after_hidden_change( spammer.id )
    end

    it "recomputes the community taxon of observations the account identified" do
      o = Observation.make!
      agreed = Identification.make!( observation: o )
      Identification.make!( observation: o, taxon: agreed.taxon, user: spammer )
      expect( o.reload.community_taxon ).to eq agreed.taxon
      change_content_hidden_at( Time.now )
      expect( o.reload.community_taxon ).to be_nil
      change_content_hidden_at( nil )
      expect( o.reload.community_taxon ).to eq agreed.taxon
    end

    it "leaves the account's own observations as they are" do
      o = Observation.make!( user: spammer, taxon: Taxon.make! )
      change_content_hidden_at( Time.now )
      expect( o.reload.taxon ).not_to be_nil
    end

    it "deactivates the account's exemplar identifications while content is hidden" do
      # Another identifier keeps the observation's taxon in place, which would otherwise reassess exemplars
      agreed = Identification.make!( taxon: Taxon.make!( :species ) )
      identification = Identification.make!(
        observation: agreed.observation, taxon: agreed.taxon, user: spammer, body: "the body"
      )
      exemplar = identification.exemplar_identification
      expect( exemplar.active ).to be true
      change_content_hidden_at( Time.now )
      expect( exemplar.reload.active ).to be false
      change_content_hidden_at( nil )
      expect( exemplar.reload.active ).to be true
    end

    it "reindexes the observations and identifications the account contributed to" do
      commented = Observation.make!
      Comment.make!( parent: commented, user: spammer )
      identification = Identification.make!( user: spammer )
      change_content_hidden_at( Time.now )
      es_observation = Observation.elastic_search( where: { id: commented.id } ).results.results.first
      es_identification = Identification.elastic_search( where: { id: identification.id } ).results.results.first
      expect( es_observation.comments.first.hidden ).to be true
      expect( es_identification.hidden ).to be true
    end

    it "deletes notifications from the account's comments and identifications once content is hidden" do
      comment = Comment.make!( user: spammer )
      identification = Identification.make!( user: spammer )
      from_spammer = [
        UpdateAction.make!( resource: comment.parent, notifier: comment ),
        UpdateAction.make!( resource: identification.observation, notifier: identification )
      ]
      other_comment = Comment.make!
      from_other = UpdateAction.make!( resource: other_comment.parent, notifier: other_comment )
      User.update_content_after_hidden_change( spammer.id )
      expect( UpdateAction.where( id: from_spammer ).count ).to eq 2
      change_content_hidden_at( Time.now )
      expect( UpdateAction.where( id: from_spammer ).count ).to eq 0
      expect( UpdateAction.where( id: from_other ).count ).to eq 1
    end
  end
end
