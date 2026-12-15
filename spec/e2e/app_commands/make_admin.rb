# frozen_string_literal: true

# Makes a user with the admin role, who can write posts on the site blog.
#
#   app( "make_admin", { password: "TestPass123!" } )
opts = command_options.is_a?( Hash ) ? command_options.transform_keys( &:to_sym ) : {}
user = User.make!( opts )
role = Role.find_by( name: Role::ADMIN ) || Role.create!( name: Role::ADMIN )
user.roles << role
user
