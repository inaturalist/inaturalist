# frozen_string_literal: true

require "spec_helper"

describe Ratatosk::NameProviders::ColNameProvider do
  let( :provider ) { Ratatosk::NameProviders::ColNameProvider.new }
  let( :search_url ) { "#{ChecklistBank::ENDPOINT}/dataset/#{ChecklistBank::DATASET}/nameusage/search" }

  # spec_helper allows live HTTP, so an unstubbed request would reach the real API
  around do | example |
    WebMock.disable_net_connect!( allow_localhost: true, allow: /host\.docker\.internal/ )
    example.run
    WebMock.allow_net_connect!
  end

  def stub_search( name, fixture )
    stub_request( :get, search_url ).with( query: hash_including( q: name ) ).to_return(
      status: 200,
      body: File.read( Rails.root.join( "spec/fixtures/checklist_bank/#{fixture}.json" ) )
    )
  end

  describe "find" do
    it "makes no request for a blank name" do
      expect( provider.find( " " ) ).to eq []
    end

    it "returns an accepted name as a valid scientific name with its taxon" do
      stub_search( "Ariophanta sisparica", "search_ariophanta_sisparica" )
      name = provider.find( "Ariophanta sisparica" ).first
      expect( name.name ).to eq "Ariophanta sisparica"
      expect( name.lexicon ).to eq TaxonName::LEXICONS[:SCIENTIFIC_NAMES]
      expect( name.is_valid ).to be true
      expect( name.source_identifier ).to eq "GMWY"
      expect( name.name_provider ).to eq "ColNameProvider"
      expect( name.taxon.name ).to eq "Ariophanta sisparica"
      expect( name.taxon.rank ).to eq Taxon::SPECIES
      expect( name.taxon.source_identifier ).to eq "GMWY"
      expect( name.taxon.source_url ).to eq "https://www.catalogueoflife.org/data/taxon/GMWY"
      expect( name.taxon.name_provider ).to eq "ColNameProvider"
    end

    it "returns a synonym as an invalid name of its accepted taxon" do
      stub_search( "Felis concolor", "search_felis_concolor" )
      name = provider.find( "Felis concolor" ).first
      expect( name.name ).to eq "Felis concolor"
      expect( name.is_valid ).to be false
      expect( name.source_identifier ).to eq "3DXV5"
      expect( name.taxon.name ).to eq "Puma concolor"
      expect( name.taxon.source_identifier ).to eq "4QHKG"
    end

    it "leaves the rank marker out of an infraspecific name" do
      stub_search( "Quercus agrifolia oxyadenia", "search_quercus_agrifolia_oxyadenia" )
      name = provider.find( "Quercus agrifolia oxyadenia" ).first
      expect( name.name ).to eq "Quercus agrifolia oxyadenia"
      expect( name.taxon.name ).to eq "Quercus agrifolia oxyadenia"
      expect( name.taxon.rank ).to eq Taxon::VARIETY
    end

    it "skips ambiguous synonyms" do
      stub_search( "Aaroniella badonneli", "search_aaroniella_badonneli" )
      names = provider.find( "Aaroniella badonneli" )
      expect( names.map( &:source_identifier ) ).to eq ["8HDV"]
    end

    it "skips ranks that grafting cannot place" do
      stub_search( "Ficus", "search_ficus" )
      names = provider.find( "Ficus" )
      expect( names.map {| name | name.taxon.rank } ).to eq [Taxon::GENUS, Taxon::GENUS]
    end

    it "skips hybrids" do
      stub_search( "Mentha × piperita", "search_mentha_piperita" )
      expect( provider.find( "Mentha × piperita" ) ).to eq []
    end

    it "raises a NameProviderError with a translated message when ChecklistBank fails" do
      stub_request( :get, search_url ).with( query: hash_including( q: "Morus" ) ).to_return( status: 503 )
      expect { provider.find( "Morus" ) }.to raise_error(
        NameProviderError,
        I18n.t( :name_provider_request_failed, name_provider: "Catalogue of Life" )
      )
    end

    it "raises a Timeout::Error with a translated message when ChecklistBank times out" do
      stub_request( :get, search_url ).with( query: hash_including( q: "Morus" ) ).to_timeout
      expect { provider.find( "Morus" ) }.to raise_error(
        Timeout::Error,
        I18n.t( :name_provider_request_failed, name_provider: "Catalogue of Life" )
      )
    end
  end

  describe "get_phylum_for" do
    it "tells homonyms apart without another request" do
      stub_search( "Morus", "search_morus" )
      names = provider.find( "Morus" )
      phyla = names.map {| name | provider.get_phylum_for( name.taxon ).name }
      expect( phyla ).to eq %w(Chordata Tracheophyta)
    end
  end
end
