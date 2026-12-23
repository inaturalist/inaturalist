# frozen_string_literal: true

# Registers the response the Rails server gets when it asks iNaturalistAPI for a path, ignoring
# the query string. See E2eNodeApiStubs in e2e_helper.rb.
#
#   app( "stub_node_api", { path: "/taxa/1", body: { results: [{ id: 1 }] } } )
E2eNodeApiStubs::RESPONSES[command_options["path"]] = command_options["body"].to_json
[command_options["path"]]
