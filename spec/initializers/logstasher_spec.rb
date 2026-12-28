# frozen_string_literal: true

require "spec_helper"

describe "Logstasher" do
  before( :all ) do
    @test_host = "localhost"
  end

  it "creates a logger" do
    expect( Rails.env ).to receive( :test? ).and_return( false )
    expect( Logstasher.logger ).to be_a Logger
  end

  it "identified bots given a user agent" do
    bots = [
      "Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)",
      "Mozilla/5.0 (compatible; bingbot/2.0; +http://www.bing.com/bingbot.htm)",
      "Mozilla/5.0 (compatible; Yahoo! Slurp; http://help.yahoo.com/help/us/ysearch/slurp)",
      "Mozilla/5.0 (compatible; Baiduspider/2.0; +http://www.baidu.com/search/spider.html)",
      "Mozilla/5.0 (iPhone; CPU iPhone OS 6_0 like Mac OS X) AppleWebKit/536.26
        (KHTML, like Gecko) Version/6.0 Mobile/10A5376e Safari/8536.25
        (compatible; Googlebot/2.1; +http://www.google.com/bot.html)",
      "Lynx/2.8.5rel.1 libwww-FM/2.14 SSL-MM/1.4.1 OpenSSL/0.9.8i",
      "Mozilla/5.0 (compatible; YandexBot/3.0; +http://yandex.com/bots)",
      "Mozilla/5.0 (compatible; MegaIndex.ru/2.0; +http://megaindex.com/crawler)",
      "NewRelicPinger/1.0 (733677)",
      "Python-urllib/2.7",
      "Ruby",
      "http.rb/5.1.1 (Mastodon/4.2.1; +https://scicomm.xyz/)"
    ]
    not_bots = [
      "Mozilla/5.0 (Windows NT 6.1; WOW64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/41.0.2272.118 Safari/537.36",
      "Mozilla/5.0 (Windows NT 6.1; WOW64; Trident/7.0; rv:11.0) like Gecko",
      "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.10; rv:37.0) Gecko/20100101 Firefox/37.0",
      "Mozilla/5.0 (Windows NT 6.3; WOW64; rv:37.0) Gecko/20100101 Firefox/37.0"
    ]
    bots.each do | bot |
      expect( Logstasher.user_agent_a_bot?( bot ) ).to be( true ), "#{bot} should be a bot"
    end
    not_bots.each do | not_bot |
      expect( Logstasher.user_agent_a_bot?( not_bot ) ).to be false
    end
  end

  it "returns the original IP in a list of IPs" do
    expect( Logstasher.original_ip_in_list( nil ) ).to be nil
    expect( Logstasher.original_ip_in_list( 100 ) ).to be nil
    expect( Logstasher.original_ip_in_list( ["127.0.0.1"] ) ).to be nil
    expect( Logstasher.original_ip_in_list( "127.0.0.1" ) ).to eq "127.0.0.1"
    expect( Logstasher.original_ip_in_list( "127.0.0.1, 192.168.1.1" ) ).to eq "192.168.1.1"
  end

  it "cleans up multiple IPs and adds originals to new field" do
    expect( Logstasher.split_multiple_ips( {
      "REMOTE_ADDR" => "127.0.0.1, 192.168.1.1"
    } ) ).to eq( {
      "REMOTE_ADDR" => "192.168.1.1",
      "REMOTE_ADDR_ALL" => ["127.0.0.1", "192.168.1.1"]
    } )
  end

  describe "authorization_type" do
    it "returns the scheme without the credentials" do
      expect( Logstasher.authorization_type( "Bearer abc.def.ghi" ) ).to eq "Bearer"
      expect( Logstasher.authorization_type( "Basic dXNlcjpwYXNz" ) ).to eq "Basic"
    end

    it "normalizes the scheme capitalization" do
      expect( Logstasher.authorization_type( "bearer abc" ) ).to eq "Bearer"
      expect( Logstasher.authorization_type( "BASIC abc" ) ).to eq "Basic"
    end

    it "returns Unknown for unrecognized schemes and malformed values" do
      expect( Logstasher.authorization_type( "Token abc" ) ).to eq "Unknown"
      expect( Logstasher.authorization_type( "eyJabc garbage" ) ).to eq "Unknown"
    end

    it "returns JWT for a bare JWT" do
      expect( Logstasher.authorization_type( "eyJhbGciOiJIUzUxMiJ9.eyJ1c2VyX2lkIjoxfQ.a-b_c" ) ).to eq "JWT"
    end

    it "returns Unknown for other values without a scheme" do
      expect( Logstasher.authorization_type( "eyJhbGciOiJIUzUxMiJ9" ) ).to eq "Unknown"
      expect( Logstasher.authorization_type( "sometoken" ) ).to eq "Unknown"
      expect( Logstasher.authorization_type( "Bearer" ) ).to eq "Unknown"
    end
  end

  describe "payload_from_request" do
    it "logs only the authorization type" do
      request = ActionDispatch::TestRequest.create( "HTTP_AUTHORIZATION" => "Bearer secret-token" )
      payload = Logstasher.payload_from_request( request )
      expect( payload["HTTP_AUTHORIZATION"] ).to eq "Bearer"
    end

    it "omits the authorization field when the header is absent" do
      payload = Logstasher.payload_from_request( ActionDispatch::TestRequest.create )
      expect( payload ).not_to have_key( "HTTP_AUTHORIZATION" )
    end
  end

  describe "payload_from_session" do
    it "does not log the CSRF token" do
      store = double(
        load_session: ["abc123", { "_csrf_token" => "secret", "oauth_application_id" => 1 }],
        session_exists?: true
      )
      session = ActionDispatch::Request::Session.create( store, ActionDispatch::TestRequest.create, {} )
      payload = Logstasher.payload_from_session( session )
      expect( payload[:session] ).not_to have_key( "_csrf_token" )
      expect( payload[:session]["oauth_application_id"] ).to eq 1
    end
  end
end
