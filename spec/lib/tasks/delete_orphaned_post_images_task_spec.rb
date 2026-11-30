# frozen_string_literal: true

require "spec_helper"
require "rake"

describe "inaturalist:delete_orphaned_post_images" do
  before( :all ) do
    Rake.application = Rake::Application.new
    Rake.application.rake_require( "tasks/inaturalist", ["#{Rails.root}/lib"], [] )
    Rake::Task.define_task( :environment )
  end

  let( :task ) { Rake::Task["inaturalist:delete_orphaned_post_images"] }

  before do
    task.reenable
  end

  it "deletes images never claimed by a post 24 hours after upload" do
    orphan = PostImage.make!( post: nil, created_at: 25.hours.ago )
    task.invoke
    expect( PostImage.find_by_id( orphan.id ) ).to be_nil
  end

  it "deletes the orphan's files" do
    orphan = PostImage.make!( post: nil, created_at: 25.hours.ago )
    expect_any_instance_of( Paperclip::Attachment ).to receive( :queue_all_for_delete ).and_call_original
    task.invoke
    expect( PostImage.find_by_id( orphan.id ) ).to be_nil
  end

  it "keeps unclaimed images younger than 24 hours" do
    recent = PostImage.make!( post: nil, created_at: 23.hours.ago )
    task.invoke
    expect( PostImage.find_by_id( recent.id ) ).not_to be_nil
  end

  it "keeps claimed images" do
    claimed = PostImage.make!( post: Post.make!( parent: Site.make! ), created_at: 1.week.ago )
    task.invoke
    expect( PostImage.find_by_id( claimed.id ) ).not_to be_nil
  end

  describe "task logging" do
    let( :task_logger ) { instance_double( TaskLogger, start: nil, info: nil, error: nil, end: nil ) }

    it "logs how many images were deleted" do
      allow( TaskLogger ).to receive( :new ).and_return( task_logger )
      PostImage.make!( post: nil, created_at: 25.hours.ago )
      expect( task_logger ).to receive( :info ).with( "Deleted 1 orphaned post images" )
      task.invoke
    end

    it "logs the start and end under the task's own name by default" do
      expect( TaskLogger ).to receive( :new ).
        with( "delete_orphaned_post_images", nil, "cleanup" ).and_return( task_logger )
      expect( task_logger ).to receive( :start ).ordered
      expect( task_logger ).to receive( :end ).ordered
      task.invoke
    end

    it "logs under the given log_task_name" do
      expect( TaskLogger ).to receive( :new ).
        with( "custom_task_name", nil, "cleanup" ).and_return( task_logger )
      task.invoke( "custom_task_name" )
    end

    it "logs each failed delete as an error and carries on" do
      allow( TaskLogger ).to receive( :new ).and_return( task_logger )
      orphans = [26, 25].map {| hours | PostImage.make!( post: nil, created_at: hours.hours.ago ) }
      allow_any_instance_of( PostImage ).to receive( :destroy ).and_raise( "storage is down" )
      expect( Rails.logger ).not_to receive( :error )
      orphans.each do | orphan |
        expect( task_logger ).to receive( :error ).with( "PostImage #{orphan.id}: storage is down" )
      end
      expect( task_logger ).to receive( :info ).with( "Deleted 0 orphaned post images" )
      task.invoke
    end
  end
end
