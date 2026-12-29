# frozen_string_literal: true

require "rubygems"
require "optimist"

$stdout.sync = true

OPTS = Optimist.options do
  banner <<~HELP
    One-time removal of tags that contain coordinates (e.g. geo:lat=51.5072,
    imported from photo keywords) from observations that are obscured or private,
    by the observer or because of the taxon. New saves already remove these tags.
    Prints observation IDs, never the tags. Removed tags cannot be restored. Safe
    to rerun.

    Usage:

      rails runner tools/remove_protected_coordinate_tags.rb --dry-run

    where [options] are:
  HELP
  opt :dry_run, "List the affected observations without changing them", type: :boolean, short: "-d"
end

# Everything CoordinateTags matches has a decimal or a degree sign
candidate_ids = ActsAsTaggableOn::Tagging.
  joins( :tag ).
  where( taggable_type: "Observation", context: "tags" ).
  where( "tags.name ~ ?", "[0-9]\\.[0-9]|[°º]" ).
  distinct.pluck( :taggable_id ).sort
puts "#{candidate_ids.size} observations with possible coordinate tags"

total = 0
candidate_ids.each_slice( 500 ) do | ids |
  scope = Observation.where( id: ids )
  observations = scope.where( geoprivacy: Observation::GEOPRIVACIES ).
    or( scope.where( taxon_geoprivacy: Observation::GEOPRIVACIES ) ).
    includes( :tags ).to_a
  affected = if OPTS.dry_run
    observations.select {| o | o.coordinate_tags_to_remove( o.tags.map( &:name ) ).any? }
  else
    Observation.remove_coordinate_tags_from( observations )
  end
  next if affected.empty?

  affected_ids = affected.map( &:id )
  Observation.elastic_index!( ids: affected_ids ) unless OPTS.dry_run
  total += affected.size
  puts affected_ids.join( ", " )
end

puts "#{OPTS.dry_run ? 'Would remove' : 'Removed'} coordinate tags from #{total} observations"
