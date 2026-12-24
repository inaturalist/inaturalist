# frozen_string_literal: true

#
# Client for the ChecklistBank API, which serves the Catalogue of Life.
# See https://api.checklistbank.org
#
class ChecklistBank
  class Error < StandardError; end

  ENDPOINT = "https://api.checklistbank.org"
  # ChecklistBank resolves this alias to the latest Catalogue of Life Base Release
  DATASET = "3LR"
  SEARCH_LIMIT = 50
  SERVICE_VERSION = 1

  attr_reader :timeout

  def initialize( timeout = 10 )
    @timeout = timeout
  end

  # Name usages whose scientific name is exactly the given name, ignoring case
  def search( name )
    json = request(
      "/dataset/#{DATASET}/nameusage/search",
      q: name,
      content: "SCIENTIFIC_NAME",
      type: "EXACT",
      limit: SEARCH_LIMIT
    )
    # ChecklistBank leaves the result key out when nothing matches
    json["result"] || []
  end

  # A taxon's ancestors, from the root down to its parent. Empty for an id
  # ChecklistBank does not have.
  def classification( id )
    request( "/dataset/#{DATASET}/taxon/#{ERB::Util.url_encode( id )}/classification" )
  end

  # A dataset's metadata, such as the version, creators and citation of a release
  def dataset( key )
    request( "/dataset/#{ERB::Util.url_encode( key )}" )
  end

  private

  # Timeouts are left to surface as Net::OpenTimeout and Net::ReadTimeout. Both
  # are Timeout::Errors, which callers of name providers already rescue.
  def request( path, params = {} )
    uri = URI.parse( "#{ENDPOINT}#{path}" )
    uri.query = URI.encode_www_form( params ) if params.any?
    http = Net::HTTP.new( uri.host, uri.port )
    http.use_ssl = true
    http.open_timeout = timeout
    http.read_timeout = timeout
    response = http.get( uri.request_uri, "User-Agent" => user_agent )
    raise Error, "ChecklistBank responded with #{response.code} for #{uri}" unless response.code == "200"

    JSON.parse( response.body )
  rescue JSON::ParserError, SocketError, SystemCallError, OpenSSL::SSL::SSLError, EOFError => e
    raise Error, "ChecklistBank request failed: #{e.class}: #{e.message}"
  end

  def user_agent
    "#{Site.default&.name || 'iNaturalist'}/#{self.class}/#{SERVICE_VERSION}"
  end
end
