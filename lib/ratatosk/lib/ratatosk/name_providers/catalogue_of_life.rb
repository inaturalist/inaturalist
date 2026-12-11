# frozen_string_literal: true

module Ratatosk
  module NameProviders
    #
    # Concrete strategy for getting names from the Catalogue of Life, through
    # the ChecklistBank API
    #
    class ColNameProvider
      SOURCE_TITLE = "Catalogue of Life (ChecklistBank)"
      TAXON_URL = "https://www.catalogueoflife.org/data/taxon/"
      UNIMPORTED_STATUSES = ["ambiguous synonym", "misapplied"].freeze

      # The search views call this on every render to label this provider's
      # form. With no source they show the translated provider name, without a
      # query or a request.
      def self.source
        nil
      end

      def self.import_source
        ::Source.find_by_title( SOURCE_TITLE ) || ::Source.create!(
          title: SOURCE_TITLE,
          in_text: "Catalogue of Life",
          url: "https://www.catalogueoflife.org"
        )
      end

      # ChecklistBank's scientificName carries rank markers ("Quercus agrifolia
      # var. oxyadenia") and subgenera ("Aus (Bus) cus") that iNat names leave out
      def self.scientific_name( name )
        return name["uninomial"] if name["uninomial"].present?

        epithets = [name["genus"], name["specificEpithet"], name["infraspecificEpithet"]].compact
        ( epithets.size > 1 ) ? epithets.join( " " ) : name["scientificName"]
      end

      def initialize
        @service = ::ChecklistBank.new
      end

      def find( name )
        # ChecklistBank answers a blank query with the entire checklist
        return [] if name.blank?

        results = begin
          @service.search( name )
        rescue ::ChecklistBank::Error => e
          ::Logstasher.write_exception( e, reference: "ColNameProvider#find" )
          raise NameProviderError, request_failed_message
        rescue Timeout::Error
          raise Timeout::Error, request_failed_message
        end
        results.select {| result | importable?( result ) }.map {| result | ColTaxonNameAdapter.new( result ) }
      end

      # The parent chain is not read from ChecklistBank yet, so a taxon is its
      # own lineage and grafts by its genus or species name alone.
      def get_lineage_for( taxon )
        [taxon]
      end

      # Gets the phylum for this taxon.
      def get_phylum_for( taxon, lineage = nil )
        lineage ||= get_lineage_for( taxon )
        phylum = lineage.detect {| t | t.rank == "phylum" }
        # ModelAdapter forwards class and is_a? to the wrapped Taxon, so this
        # is the only test that tells an adapter from a Taxon
        phylum ||= taxon.external_phylum if ColTaxonAdapter === taxon # rubocop:disable Style/CaseEquality
        phylum || lineage.last.phylum
      end

      private

      def importable?( result )
        usage = result["usage"]
        return false if UNIMPORTED_STATUSES.include?( usage["status"] )

        [usage["name"], usage.dig( "accepted", "name" )].compact.all? do | name |
          importable_ranks.include?( name["rank"] ) && name["notho"].blank?
        end
      end

      # Ratatosk#get_graft_point_for only places these ranks. Kingdoms and
      # phyla are left for curators to add.
      def importable_ranks
        ::Taxon::PREFERRED_RANKS - [::Taxon::KINGDOM, ::Taxon::PHYLUM]
      end

      def request_failed_message
        ::I18n.t( :name_provider_request_failed, name_provider: ::I18n.t( "name_providers.col" ) )
      end
    end

    class ColTaxonNameAdapter
      include ModelAdapter

      alias taxon_name adaptee

      #
      # Initialize with one result of a ChecklistBank name usage search
      #
      def initialize( result, params = {} )
        @result = result
        @usage = result["usage"]
        @adaptee = ::TaxonName.new( params )
        taxon_name.name = ColNameProvider.scientific_name( @usage["name"] )
        taxon_name.lexicon = ::TaxonName::LEXICONS[:SCIENTIFIC_NAMES]
        taxon_name.is_valid = ["accepted", "provisionally accepted"].include?( @usage["status"] )
        taxon_name.source = ColNameProvider.import_source
        taxon_name.source_identifier = @usage["id"]
        taxon_name.source_url = "#{ColNameProvider::TAXON_URL}#{accepted_usage['id']}"
        taxon_name.taxon = taxon
        taxon_name.name_provider = "ColNameProvider"
        taxon_name.valid?
      end

      # Override taxon to make sure we always check to see if a taxon for this
      # name has been saved since the creation of this name's temporary taxon
      def taxon
        @taxon ||= get_taxon
      end

      # Overriden to make sure we always check to see if a taxon for this
      # name has been saved since the creation of this name's temporary taxon
      def save
        if taxon_name.taxon.nil? || taxon_name.taxon.new_record?
          taxon_name.taxon = taxon
        end
        taxon_name.save
      end

      protected

      # A synonym carries its accepted usage. Anything else is its own.
      def accepted_usage
        @usage["accepted"] || @usage
      end

      def get_taxon
        taxon = ColTaxonAdapter.new(
          id: accepted_usage["id"],
          name: ColNameProvider.scientific_name( accepted_usage["name"] ),
          rank: accepted_usage["name"]["rank"],
          classification: @result["classification"]
        )

        # This is necessary because calling save here runs the validations,
        # sees that the Taxon is new and declares the lexion validation ok,
        # then saves the new taxon, which would fire the after save callback
        # creating another taxon name, and then this taxon name gets
        # created, resulting in duplicate, invalid taxon names.
        taxon.skip_new_taxon_name = true

        taxon
      end
    end

    class ColTaxonAdapter
      include ModelAdapter

      alias taxon adaptee

      #
      # classification is ChecklistBank's chain of ancestors for this taxon,
      # from the root down
      #
      def initialize( id:, name:, rank:, classification: [] )
        @classification = classification
        @adaptee = ::Taxon.new
        @adaptee.name = name
        @adaptee.rank = rank
        @adaptee.source = ColNameProvider.import_source
        @adaptee.source_identifier = id
        @adaptee.source_url = "#{ColNameProvider::TAXON_URL}#{id}"
        @adaptee.name_provider = "ColNameProvider"
        @adaptee.valid?
      end

      # The phylum ChecklistBank places this taxon in, as an unsaved taxon
      def external_phylum
        return @external_phylum if defined?( @external_phylum )

        phylum = @classification.detect {| ancestor | ancestor["rank"] == "phylum" }
        @external_phylum = phylum && ColTaxonAdapter.new( id: phylum["id"], name: phylum["name"], rank: "phylum" )
      end
    end
  end
end
