# frozen_string_literal: true

require "spec_helper"

describe ChecklistBank do
  let( :search_url ) { "#{ChecklistBank::ENDPOINT}/dataset/#{ChecklistBank::DATASET}/nameusage/search" }
  let( :fixtures ) { Rails.root.join( "spec/fixtures/checklist_bank" ) }

  # spec_helper allows live HTTP, so an unstubbed request would reach the real API
  around do | example |
    WebMock.disable_net_connect!( allow_localhost: true, allow: /host\.docker\.internal/ )
    example.run
    WebMock.allow_net_connect!
  end

  describe "search" do
    it "asks for exact scientific name matches in the latest release" do
      stub = stub_request( :get, search_url ).with(
        query: { q: "Ariophanta sisparica", content: "SCIENTIFIC_NAME", type: "EXACT", limit: "50" }
      ).to_return( status: 200, body: File.read( fixtures.join( "search_ariophanta_sisparica.json" ) ) )
      results = ChecklistBank.new.search( "Ariophanta sisparica" )
      expect( stub ).to have_been_requested
      expect( results.map {| r | r["id"] } ).to eq ["GMWY"]
    end

    it "returns no results when the response has no result key" do
      stub_request( :get, search_url ).with( query: hash_including( q: "Zzzzqqq nonexistens" ) ).
        to_return( status: 200, body: File.read( fixtures.join( "search_no_results.json" ) ) )
      expect( ChecklistBank.new.search( "Zzzzqqq nonexistens" ) ).to eq []
    end

    it "raises ChecklistBank::Error for a response that is not a 200" do
      stub_request( :get, search_url ).with( query: hash_including( q: "Morus" ) ).
        to_return( status: 503, body: "Service Unavailable" )
      expect { ChecklistBank.new.search( "Morus" ) }.to raise_error( ChecklistBank::Error )
    end

    it "raises ChecklistBank::Error when the connection fails" do
      stub_request( :get, search_url ).with( query: hash_including( q: "Morus" ) ).
        to_raise( SocketError )
      expect { ChecklistBank.new.search( "Morus" ) }.to raise_error( ChecklistBank::Error )
    end

    it "raises Timeout::Error when the request times out" do
      stub_request( :get, search_url ).with( query: hash_including( q: "Morus" ) ).to_timeout
      expect { ChecklistBank.new.search( "Morus" ) }.to raise_error( Timeout::Error )
    end
  end

  describe "classification" do
    it "returns a taxon's ancestors from the root down to its parent" do
      stub = stub_request(
        :get,
        "#{ChecklistBank::ENDPOINT}/dataset/#{ChecklistBank::DATASET}/taxon/GMWY/classification"
      ).to_return( status: 200, body: File.read( fixtures.join( "classification_gmwy.json" ) ) )
      ancestors = ChecklistBank.new.classification( "GMWY" )
      expect( stub ).to have_been_requested
      expect( ancestors.first["name"] ).to eq "Eukaryota"
      expect( ancestors.last["name"] ).to eq "Ariophanta"
    end
  end

  describe "dataset" do
    it "returns a dataset's metadata" do
      stub_request( :get, "#{ChecklistBank::ENDPOINT}/dataset/317052" ).
        to_return( status: 200, body: File.read( fixtures.join( "dataset_317052.json" ) ) )
      expect( ChecklistBank.new.dataset( 317_052 )["version"] ).to eq "2026 Base"
    end
  end
end
