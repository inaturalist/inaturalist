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
      # ChecklistBank ranks these above kingdom. In iNat they are kingdoms.
      KINGDOMS_ABOVE_KINGDOM_RANK = %w(Bacteria Archaea Viruses).freeze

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

      # ModelAdapter forwards class and is_a? to the wrapped Taxon, so this is
      # the only test that tells an adapter from a Taxon
      def self.adapter?( taxon )
        ColTaxonAdapter === taxon # rubocop:disable Style/CaseEquality
      end

      def initialize
        @service = ::ChecklistBank.new
        @classifications = {}
      end

      def find( name )
        # ChecklistBank answers a blank query with the entire checklist
        return [] if name.blank?

        results = request( "find" ) { @service.search( name ) }
        results.select {| result | importable?( result ) }.map {| result | ColTaxonNameAdapter.new( result ) }
      end

      # The taxon, then its ancestors up to the kingdom, at the ranks and with
      # the kingdoms iNat uses. The taxon alone when ChecklistBank does not
      # have it, or places it in a kingdom or phylum iNat does not have.
      def get_lineage_for( taxon )
        kingdom, *descendants = ancestors_in( classification_of( taxon ) )
        return [taxon] unless kingdom && in_inat?( kingdom, descendants.first )

        ancestors = [kingdom, *descendants].map do | node |
          ColTaxonAdapter.new( id: node["id"], name: node["name"], rank: node["rank"], source: taxon.source )
        end
        [taxon, *ancestors.reverse]
      end

      # Gets the phylum for this taxon.
      def get_phylum_for( taxon, lineage = nil )
        return taxon.external_phylum if ColNameProvider.adapter?( taxon )

        lineage ||= get_lineage_for( taxon )
        lineage.detect {| t | t.rank == ::Taxon::PHYLUM } || lineage.last.phylum
      end

      private

      # ChecklistBank's ancestors of this taxon, from the root down to its parent
      def classification_of( taxon )
        if ColNameProvider.adapter?( taxon )
          # A search result's chain ends with the taxon itself, and then the
          # synonym that was searched for
          taxon.classification.take_while {| node | node["id"] != taxon.source_identifier }
        elsif taxon.source_url.to_s.start_with?( TAXON_URL )
          @classifications[taxon.source_identifier] ||= request( "get_lineage_for" ) do
            @service.classification( taxon.source_identifier )
          end
        else
          # Imported from the 2012 checklist, whose ids ChecklistBank does not have
          []
        end
      end

      # The kingdom, the phylum, and the ancestors below it at iNat's ranks.
      # Empty when the chain has no kingdom or no phylum.
      def ancestors_in( classification )
        top = classification.first
        kingdom = if top && KINGDOMS_ABOVE_KINGDOM_RANK.include?( top["name"] )
          top.merge( "rank" => ::Taxon::KINGDOM )
        else
          classification.detect {| node | node["rank"] == ::Taxon::KINGDOM }
        end
        from_phylum = classification.drop_while {| node | node["rank"] != ::Taxon::PHYLUM }
        return [] if kingdom.nil? || from_phylum.empty?

        [kingdom, *from_phylum.select {| node | ::Taxon::PREFERRED_RANKS.include?( node["rank"] ) }]
      end

      # Ratatosk creates every ancestor it cannot find, so a kingdom or phylum
      # iNat lacks must not reach it
      def in_inat?( kingdom, phylum )
        [kingdom, phylum].all? do | node |
          ::Taxon.where( name: node["name"], rank: node["rank"], is_active: true ).exists?
        end
      end

      def request( reference )
        yield
      rescue ::ChecklistBank::Error => e
        ::Logstasher.write_exception( e, reference: "ColNameProvider##{reference}" )
        raise NameProviderError, request_failed_message
      rescue Timeout::Error
        raise Timeout::Error, request_failed_message
      end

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
        ::Taxon::PREFERRED_RANKS - ColTaxonAdapter::UNSAVED_RANKS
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

      # Ancestors at these ranks stand for taxa iNat already has
      UNSAVED_RANKS = %w(kingdom phylum).freeze

      attr_reader :classification

      #
      # classification is ChecklistBank's chain for this taxon, from the root
      # down. source is the Source to credit, for an ancestor of a saved taxon.
      #
      def initialize( id:, name:, rank:, classification: [], source: nil )
        @classification = classification
        @adaptee = ::Taxon.new
        @adaptee.name = name
        @adaptee.rank = rank
        @adaptee.source = source || ColNameProvider.import_source
        @adaptee.source_identifier = id
        @adaptee.source_url = "#{ColNameProvider::TAXON_URL}#{id}"
        @adaptee.name_provider = "ColNameProvider"
        @adaptee.valid?
      end

      # When Ratatosk finds no graft point it saves the whole lineage under
      # Life, which would give iNat a second copy of the kingdom and phylum
      def save( ** )
        raise RatatoskGraftError, ::I18n.t( :graft_point_not_found ) if UNSAVED_RANKS.include?( taxon.rank )

        taxon.save( ** )
      end

      # The phylum ChecklistBank places this taxon in, as an unsaved taxon
      def external_phylum
        return @external_phylum if defined?( @external_phylum )

        phylum = @classification.detect {| ancestor | ancestor["rank"] == "phylum" }
        @external_phylum = phylum && ColTaxonAdapter.new(
          id: phylum["id"], name: phylum["name"], rank: "phylum", source: taxon.source
        )
      end
    end
  end
end
