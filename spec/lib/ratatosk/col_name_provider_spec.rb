# frozen_string_literal: true

require "spec_helper"

describe Ratatosk::NameProviders::ColNameProvider do
  let( :provider ) { Ratatosk::NameProviders::ColNameProvider.new }
  let( :search_url ) { "#{ChecklistBank::ENDPOINT}/dataset/#{ChecklistBank::DATASET}/nameusage/search" }
  let( :release_url ) { "#{ChecklistBank::ENDPOINT}/dataset/317052" }

  # spec_helper allows live HTTP, so an unstubbed request would reach the real API
  around do | example |
    WebMock.disable_net_connect!( allow_localhost: true, allow: /host\.docker\.internal/ )
    example.run
    WebMock.allow_net_connect!
  end

  # Every search fixture is a result from release 317052
  before do
    stub_request( :get, release_url ).to_return(
      status: 200,
      body: File.read( Rails.root.join( "spec/fixtures/checklist_bank/dataset_317052.json" ) )
    )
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

    it "credits the Catalogue of Life release a result came from" do
      stub_search( "Ariophanta sisparica", "search_ariophanta_sisparica" )
      name = provider.find( "Ariophanta sisparica" ).first
      expect( name.source ).to have_attributes(
        title: "Catalogue of Life: 2026 Base",
        in_text: "Bánki et al., 2026",
        url: "https://www.checklistbank.org/dataset/317052"
      )
      expect( name.source.citation ).to start_with "Bánki, O., Roskov, Y., Hernández Robles, D. R.,"
      expect( name.source.citation ).to include "et al. (2026). Catalogue of Life (2026 Base). Catalogue of Life"
      expect( name.taxon.source ).to eq name.source
    end

    it "uses the source a release already has, without asking ChecklistBank for the release" do
      source = Source.make!( url: "https://www.checklistbank.org/dataset/317052" )
      stub_search( "Ariophanta sisparica", "search_ariophanta_sisparica" )
      expect( provider.find( "Ariophanta sisparica" ).first.source ).to eq source
      expect( a_request( :get, release_url ) ).not_to have_been_made
    end

    it "raises a NameProviderError when ChecklistBank fails to return the release" do
      stub_search( "Ariophanta sisparica", "search_ariophanta_sisparica" )
      stub_request( :get, release_url ).to_return( status: 503 )
      expect { provider.find( "Ariophanta sisparica" ) }.to raise_error( NameProviderError )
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

  describe "with iNat's own taxonomy" do
    before( :all ) { load_test_taxa( iconic: true ) }

    def stub_classification( id, fixture )
      stub_request( :get, "#{ChecklistBank::ENDPOINT}/dataset/#{ChecklistBank::DATASET}/taxon/#{id}/classification" ).
        to_return( status: 200, body: File.read( Rails.root.join( "spec/fixtures/checklist_bank/#{fixture}.json" ) ) )
    end

    def ranks_and_names( lineage )
      lineage.map {| taxon | [taxon.rank, taxon.name] }
    end

    let( :saved_taxon ) do
      Taxon.make!(
        name: "Ariophanta sisparica",
        rank: Taxon::SPECIES,
        name_provider: "ColNameProvider",
        source: Source.make!,
        source_identifier: "GMWY",
        source_url: "https://www.catalogueoflife.org/data/taxon/GMWY"
      )
    end

    describe "get_lineage_for" do
      it "returns a search result's ancestors at iNat's ranks without another request" do
        stub_search( "Ariophanta sisparica", "search_ariophanta_sisparica" )
        taxon = provider.find( "Ariophanta sisparica" ).first.taxon
        lineage = provider.get_lineage_for( taxon )
        expect( ranks_and_names( lineage ) ).to eq [
          ["species", "Ariophanta sisparica"],
          %w(genus Ariophanta),
          %w(class Gastropoda),
          %w(phylum Mollusca),
          %w(kingdom Animalia)
        ]
        expect( lineage[1].source_identifier ).to eq "7NR5B"
        expect( lineage[1].name_provider ).to eq "ColNameProvider"
      end

      it "makes one request for a saved taxon" do
        stub = stub_classification( "GMWY", "classification_gmwy" )
        lineage = provider.get_lineage_for( saved_taxon )
        expect( lineage.map( &:name ) ).to eq(
          ["Ariophanta sisparica", "Ariophanta", "Gastropoda", "Mollusca", "Animalia"]
        )
        expect( provider.get_phylum_for( saved_taxon ).name ).to eq "Mollusca"
        expect( stub ).to have_been_requested.once
      end

      it "puts a bacterium in iNat's kingdom Bacteria" do
        stub_search( "Escherichia coli", "search_escherichia_coli" )
        taxon = provider.find( "Escherichia coli" ).first.taxon
        expect( ranks_and_names( provider.get_lineage_for( taxon ) ) ).to eq [
          ["species", "Escherichia coli"],
          %w(genus Escherichia),
          %w(family Enterobacteriaceae),
          %w(order Enterobacterales),
          %w(class Gammaproteobacteria),
          %w(phylum Pseudomonadota),
          %w(kingdom Bacteria)
        ]
      end

      it "puts a virus in iNat's kingdom Viruses" do
        stub_search( "Tobamovirus tabaci", "search_tobamovirus_tabaci" )
        taxon = provider.find( "Tobamovirus tabaci" ).first.taxon
        expect( ranks_and_names( provider.get_lineage_for( taxon ) ) ).to eq [
          ["species", "Tobamovirus tabaci"],
          %w(genus Tobamovirus),
          %w(family Virgaviridae),
          %w(order Martellivirales),
          %w(class Alsuviricetes),
          %w(phylum Kitrinoviricota),
          %w(kingdom Viruses)
        ]
      end

      it "makes no request for a taxon imported from the 2012 checklist" do
        taxon = Taxon.make!(
          rank: Taxon::SPECIES,
          name_provider: "ColNameProvider",
          source_identifier: "6866733",
          source_url: "http://www.catalogueoflife.org/annual-checklist/2012/details/species/id/6866733"
        )
        expect( provider.get_lineage_for( taxon ) ).to eq [taxon]
      end

      it "raises a NameProviderError when ChecklistBank fails" do
        stub_request( :get, /classification/ ).to_return( status: 503 )
        expect { provider.get_lineage_for( saved_taxon ) }.to raise_error( NameProviderError )
      end
    end

    describe "grafting" do
      let( :ratatosk ) { Ratatosk::Ratatosk.new( name_providers: ["col"] ) }

      before { stub_classification( "GMWY", "classification_gmwy" ) }

      it "creates the missing genus under the nearest ancestor iNat has" do
        gastropoda = Taxon.make!( name: "Gastropoda", rank: Taxon::CLASS, parent: @Mollusca )
        saved_taxon
        expect { ratatosk.graft( saved_taxon ) }.not_to(
          change { Taxon.where( rank: [Taxon::KINGDOM, Taxon::PHYLUM] ).count }
        )
        genus = saved_taxon.reload.parent
        expect( genus.name ).to eq "Ariophanta"
        expect( genus.rank ).to eq Taxon::GENUS
        expect( genus.source_identifier ).to eq "7NR5B"
        expect( genus.source ).to eq saved_taxon.source
        expect( genus.parent ).to eq gastropoda
      end

      # The genus Bacteria is a stick insect
      it "creates a phylum iNat lacks under the active kingdom of that name" do
        bacteria = Taxon.make!( name: "Bacteria", rank: Taxon::KINGDOM, parent: @Life )
        Taxon.make!( name: "Bacteria", rank: Taxon::GENUS, parent: @Arthropoda )
        stub_classification( "CS33N", "classification_cs33n" )
        taxon = Taxon.make!(
          name: "Escherichia coli",
          rank: Taxon::SPECIES,
          name_provider: "ColNameProvider",
          source_identifier: "CS33N",
          source_url: "https://www.catalogueoflife.org/data/taxon/CS33N"
        )
        expect { ratatosk.graft( taxon ) }.not_to( change { Taxon.where( rank: Taxon::KINGDOM ).count } )
        phylum = taxon.reload.phylum
        expect( phylum.name ).to eq "Pseudomonadota"
        expect( phylum.parent ).to eq bacteria
      end

      it "creates the missing genus under iNat's family when ChecklistBank gives no phylum" do
        viruses = Taxon.make!( name: "Viruses", rank: Taxon::KINGDOM, parent: @Life )
        baculoviridae = Taxon.make!( name: "Baculoviridae", rank: Taxon::FAMILY, parent: viruses )
        stub_classification( "BX867", "classification_bx867" )
        taxon = Taxon.make!(
          name: "Alphabaculovirus adhonmai",
          rank: Taxon::SPECIES,
          name_provider: "ColNameProvider",
          source_identifier: "BX867",
          source_url: "https://www.catalogueoflife.org/data/taxon/BX867"
        )
        ratatosk.graft( taxon )
        genus = taxon.reload.parent
        expect( genus.name ).to eq "Alphabaculovirus"
        expect( genus.parent ).to eq baculoviridae
      end

      # With no ancestor to choose, Ratatosk grafts the whole lineage under
      # Life, which would add a second Animalia
      it "creates nothing when iNat has two phyla of that name and no ancestor below them" do
        Taxon.make!( name: "Mollusca", rank: Taxon::PHYLUM, is_active: false )
        saved_taxon
        expect do
          expect { ratatosk.graft( saved_taxon ) }.to raise_error( RatatoskGraftError )
        end.not_to( change { Taxon.count } )
      end
    end
  end
end
