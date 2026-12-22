# frozen_string_literal: true

# Notifying runs synchronously; toggling Delayed::Worker.delay_jobs would race parallel e2e workers.
opts = command_options.transform_keys( &:to_sym )
user = User.find( opts[:user_id] )
observation = Observation.make!( user: user )
opts[:comments].to_i.times do
  Comment.notify_subscribers_with( Comment.make!( parent: observation ), :parent )
end
opts[:identifications].to_i.times do
  Identification.notify_subscribers_with( Identification.make!( observation: observation ), :observation )
end
UpdateAction.__elasticsearch__.refresh_index!
[observation.id]
