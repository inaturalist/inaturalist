# frozen_string_literal: true

require "#{File.dirname( __FILE__ )}/../spec_helper"

describe TaxaController do
  describe "new" do
    render_views
    it "should work for a curator" do
      sign_in create( :user, :as_curator )
      get :new
      expect( response ).to be_successful
    end
    it "should not work for a non-curator" do
      sign_in create( :user )
      get :new
      expect( response ).to be_redirect
    end

    describe "with prefilled params" do
      before { sign_in create( :user, :as_curator ) }

      it "should prefill the parent from parent_id" do
        parent = Taxon.make!( rank: Taxon::GENUS )
        get :new, params: { parent_id: parent.id }
        expect( response.body ).to have_tag( "input#taxon_parent_id[value='#{parent.id}']" )
        expect( response.body ).to have_tag( "input#parent_name[value='#{parent.name}']" )
      end

      it "should prefill the audit comment with the URL of a taxon flag" do
        flag = Flag.make!( flaggable: Taxon.make! )
        get :new, params: { flag_id: flag.id }
        expect( response.body ).to have_tag( "textarea#taxon_audit_comment", text: /#{flag_url( flag )}/ )
      end

      it "should not prefill the audit comment for a flag on something other than a taxon" do
        flag = Flag.make!( flaggable: Comment.make! )
        get :new, params: { flag_id: flag.id }
        expect( response.body ).not_to have_tag( "textarea#taxon_audit_comment", text: /flags/ )
      end
    end
  end

  describe "edit" do
    render_views
    let( :taxon ) { Taxon.make!( rank: Taxon::GENUS ) }
    before { sign_in create( :user, :as_curator ) }

    it "should prefill the audit comment with the URL of a taxon flag" do
      flag = Flag.make!( flaggable: taxon )
      get :edit, params: { id: taxon.id, flag_id: flag.id }
      expect( response.body ).to have_tag( "textarea#taxon_audit_comment", text: /#{flag_url( flag )}/ )
    end

    it "should link to creating a new taxon in a new tab" do
      get :edit, params: { id: taxon.id }
      expect( response.body ).to have_tag( "a[href='#{new_taxon_path}'][target='_blank']" )
    end
  end

  describe "taxonomy_details" do
    render_views
    let( :family ) { Taxon.make!( rank: Taxon::FAMILY ) }
    let!( :taxon_framework ) do
      TaxonFramework.make!( taxon: family, rank_level: Taxon::RANK_LEVELS[Taxon::SPECIES] )
    end
    let( :genus ) { Taxon.make!( rank: Taxon::GENUS, parent: family ) }
    let( :species ) { Taxon.make!( rank: Taxon::SPECIES, parent: genus ) }

    def flag_search_path( taxon )
      flags_path( flaggable_type: "Taxon", taxon_id: taxon.id, resolved: "no" )
    end

    def response_hrefs
      Nokogiri::HTML( response.body ).css( "a" ).map {| a | a["href"] }
    end

    it "links the flagged covered taxa count and each flagged taxon to the flag search" do
      2.times { Flag.make!( flaggable: genus ) }
      get :taxonomy_details, params: { id: family.id }
      expect( response ).to be_successful
      expect( response_hrefs ).to include flag_search_path( family )
      expect( response_hrefs ).to include flag_search_path( genus )
      badge = Nokogiri::HTML( response.body ).at_css( ".flagged_taxa_table .badge" )
      expect( badge.text.strip ).to eq "2"
    end

    it "labels which flag counts and links include descendants" do
      Flag.make!( flaggable: genus )
      get :taxonomy_details, params: { id: family.id }
      html = Nokogiri::HTML( response.body )
      expect( html.at_css( ".flagged_taxa_count" ).text ).to include "Open flags on covered taxa"
      expect( html.at_css( ".flagged_taxa_count a.view-all-flags" ).text ).
        to include I18n.t( :view_all_flags_including_descendants )
      column_headers = html.css( ".flagged_taxa_table th" ).map {| th | th.text.strip }
      expect( column_headers ).to include I18n.t( :open_flags )
      expect( html.at_css( ".flagged-taxa-footer" ).text ).to include I18n.t(
        :flagged_taxa_counts_explanation,
        open_flags: I18n.t( :open_flags ),
        view_all_flags: I18n.t( :view_all_flags )
      )
    end

    it "links downstream flagged taxa to the flag search" do
      tfr = TaxonFrameworkRelationship.make!( taxon_framework: taxon_framework )
      genus.update( taxon_framework_relationship_id: tfr.id )
      Flag.make!( flaggable: species )
      get :taxonomy_details, params: { id: genus.id }
      expect( response ).to be_successful
      expect( response_hrefs ).to include flag_search_path( genus )
      expect( response_hrefs ).to include flag_search_path( species )
      count_label = Nokogiri::HTML( response.body ).at_css( ".flagged_taxa_count" ).text
      expect( count_label ).to include "Open flags on downstream taxa"
    end
  end

  describe "show" do
    render_views
    let( :taxon ) { Taxon.make! }
    elastic_models( Observation )
    it "should 404 for absurdly large ids" do
      get :show, params: { id: 123_123_123_123_123_123 }
      expect( response ).to be_not_found
    end

    it "renders a self-referential canonical tag" do
      expect( INatAPIService ).to receive( "get_json" ) { {}.to_json }
      get :show, params: { id: taxon.id }
      expect( response.body ).to have_tag(
        "link[rel=canonical][href='#{taxon_url( taxon, host: Site.default.url )}']"
      )
    end

    it "renders a canonical tag from other sites to default site" do
      expect( INatAPIService ).to receive( "get_json" ) { {}.to_json }
      different_site = Site.make!
      get :show, params: { id: taxon.id, inat_site_id: different_site.id }
      expect( response.body ).to have_tag(
        "link[rel=canonical][href='#{taxon_url( taxon, host: Site.default.url )}']"
      )
    end

    it "does not raise an error if preferred_taxon_page_place_id session variable is a string" do
      expect( INatAPIService ).to receive( "get_json" ) { {}.to_json }
      session[:preferred_taxon_page_place_id] = "string"
      expect { get( :show, params: { id: taxon.id } ) }.not_to raise_error
    end

    it "renders with partial parameter without raising errors" do
      expect do
        get :show, params: { id: taxon.id, partial: "chooser" }, format: :json
      end.not_to raise_error
    end

    describe "responsive layout" do
      before { allow( INatAPIService ).to receive( :get_json ).and_return( {}.to_json ) }

      it "is responsive for a user in no test group" do
        sign_in create( :user )
        get :show, params: { id: taxon.id }
        expect( assigns( :responsive ) ).to be true
        expect( assigns( :skip_min_width ) ).to be true
        expect( response.body ).to have_tag( "link[href*='taxa/show']" )
        expect( response.body ).not_to have_tag( "link[href*='show_legacy']" )
      end

      it "is responsive when logged out" do
        get :show, params: { id: taxon.id }
        expect( assigns( :responsive ) ).to be true
        expect( assigns( :skip_min_width ) ).to be true
      end
    end

    describe "locale-prefixed URLs" do
      let( :taxon ) { Taxon.make!( rank: Taxon::SPECIES ) }

      it "returns 404 when the taxon has no common name in the requested locale" do
        get :show, params: { id: taxon.to_param, locale: "fr" }
        expect( response ).to be_not_found
      end

      it "renders successfully when the taxon has a valid common name in the requested locale" do
        create( :taxon_name, taxon: taxon, lexicon: TaxonName::FRENCH )
        expect( INatAPIService ).to receive( "get_json" ) { {}.to_json }
        get :show, params: { id: taxon.to_param, locale: "fr" }
        expect( response ).to be_successful
      end

      it "renders a locale canonical tag on a locale page" do
        create( :taxon_name, taxon: taxon, lexicon: TaxonName::FRENCH )
        expect( INatAPIService ).to receive( "get_json" ) { {}.to_json }
        get :show, params: { id: taxon.to_param, locale: "fr" }
        expect( response.body ).to have_tag( "link[rel=canonical][href*='/fr/taxa/']" )
      end

      it "renders hreflang alternate tags for each locale with a common name" do
        create( :taxon_name, taxon: taxon, lexicon: TaxonName::FRENCH )
        expect( INatAPIService ).to receive( "get_json" ) { {}.to_json }
        get :show, params: { id: taxon.id }
        expect( response.body ).to have_tag( "link[rel=alternate][hreflang=fr]" )
        expect( response.body ).to have_tag( "link[rel=alternate][hreflang=x-default]" )
        expect( response.body ).to have_tag( "link[rel=alternate][hreflang=en]" )
      end
    end
  end

  describe "merge" do
    it "should redirect on succesfully merging" do
      user = make_curator
      keeper = Taxon.make!( rank: Taxon::SPECIES )
      reject = Taxon.make!( rank: Taxon::SPECIES )
      sign_in user
      post :merge, params: { id: reject.id, taxon_id: keeper.id, commit: "Merge" }
      expect( response ).to be_redirect
    end

    it "should allow curators to merge taxa they created" do
      curator = make_curator
      sign_in curator
      keeper = Taxon.make!( creator: curator, rank: Taxon::SPECIES )
      reject = Taxon.make!( creator: curator, rank: Taxon::SPECIES )
      post :merge, params: { id: reject.id, taxon_id: keeper.id, commit: "Merge" }
      expect( Taxon.find_by_id( reject.id ) ).to be_blank
    end

    it "should not allow curators to merge taxa they didn't create" do
      curator = make_curator
      sign_in curator
      keeper = Taxon.make!( creator: curator, rank: Taxon::SPECIES )
      reject = Taxon.make!
      Observation.make!( taxon: reject )
      post :merge, params: { id: reject.id, taxon_id: keeper.id, commit: "Merge" }
      expect( Taxon.find_by_id( reject.id ) ).not_to be_blank
    end

    it "should allow curators to merge synonyms" do
      curator = make_curator
      sign_in curator
      keeper = Taxon.make!( name: "Foo", rank: Taxon::SPECIES )
      reject = Taxon.make!( name: "Foo", rank: Taxon::SPECIES )
      post :merge, params: { id: reject.id, taxon_id: keeper.id, commit: "Merge" }
      expect( Taxon.find_by_id( reject.id ) ).to be_blank
    end

    it "should not allow curators to merge unsynonymous taxa" do
      curator = make_curator
      sign_in curator
      keeper = Taxon.make!( rank: Taxon::SPECIES )
      reject = Taxon.make!( rank: Taxon::SPECIES )
      Observation.make!( taxon: reject )
      post :merge, params: { id: reject.id, taxon_id: keeper.id, commit: "Merge" }
      expect( Taxon.find_by_id( reject.id ) ).not_to be_blank
    end

    it "should allow curators to merge taxa without observations" do
      curator = make_curator
      sign_in curator
      keeper = Taxon.make!( rank: Taxon::SPECIES )
      reject = Taxon.make!( rank: Taxon::SPECIES )
      post :merge, params: { id: reject.id, taxon_id: keeper.id, commit: "Merge" }
      expect( Taxon.find_by_id( reject.id ) ).to be_blank
    end

    it "should allow admins to merge anything" do
      curator = make_admin
      sign_in curator
      keeper = Taxon.make!( rank: Taxon::SPECIES )
      reject = Taxon.make!( rank: Taxon::SPECIES )
      post :merge, params: { id: reject.id, taxon_id: keeper.id, commit: "Merge" }
      expect( Taxon.find_by_id( reject.id ) ).to be_blank
    end

    describe "routes" do
      let( :taxon ) { Taxon.make! }
      before do
        sign_in make_curator
      end
      it "should accept GET requests" do
        expect( get: "/taxa/#{taxon.to_param}/merge" ).to be_routable
      end
      it "should accept POST requests" do
        expect( post: "/taxa/#{taxon.to_param}/merge" ).to be_routable
      end
    end
  end

  describe "destroy" do
    let( :curator ) { make_curator }
    let( :admin ) { make_admin }
    it "should be possible if user did create the record" do
      sign_in curator
      t = Taxon.make!( creator: curator, rank: Taxon::FAMILY )
      delete :destroy, params: { id: t.id }
      expect( Taxon.find_by_id( t.id ) ).to be_blank
    end

    it "should not be possible if user did not create the record" do
      sign_in curator
      t = Taxon.make!( rank: Taxon::FAMILY )
      delete :destroy, params: { id: t.id }
      expect( Taxon.find_by_id( t.id ) ).not_to be_blank
    end

    it "should always be possible for admins" do
      sign_in admin
      t = Taxon.make!( rank: Taxon::FAMILY )
      delete :destroy, params: { id: t.id }
      expect( Taxon.find_by_id( t.id ) ).to be_blank
    end

    it "should not be possible for taxa inolved in taxon changes" do
      t = Taxon.make!( creator: curator, rank: Taxon::FAMILY )
      make_taxon_swap( input_taxon: t )
      sign_in curator
      delete :destroy, params: { id: t.id }
      expect( Taxon.find_by_id( t.id ) ).not_to be_blank
    end

    it "should not be possible if descendants are associated with taxon changes" do
      fam = Taxon.make!( creator: curator, rank: Taxon::FAMILY )
      gen = Taxon.make!( creator: curator, rank: Taxon::GENUS, parent: fam )
      make_taxon_swap( input_taxon: gen )
      sign_in curator
      delete :destroy, params: { id: fam.id }
      expect( Taxon.find_by_id( fam.id ) ).not_to be_blank
    end
    it "should not be possible if descendants are associated with taxon change taxa" do
      fam = Taxon.make!( creator: curator, rank: Taxon::FAMILY )
      gen = Taxon.make!( creator: curator, rank: Taxon::GENUS, parent: fam )
      make_taxon_split( input_taxon: gen )
      sign_in curator
      delete :destroy, params: { id: fam.id }
      expect( Taxon.find_by_id( fam.id ) ).not_to be_blank
    end
    it "should not be possible if the taxon has children" do
      fam = Taxon.make!( creator: curator, rank: Taxon::FAMILY )
      Taxon.make!( creator: curator, rank: Taxon::GENUS, parent: fam )
      sign_in curator
      delete :destroy, params: { id: fam.id }
      expect( Taxon.find_by_id( fam.id ) ).not_to be_blank
    end
    it "should not be possible if the taxon is used in identifications" do
      t = Taxon.make!( :species, creator: curator )
      Identification.make!( taxon: t )
      sign_in curator
      delete :destroy, params: { id: t.id }
      expect( Taxon.find_by_id( t.id ) ).not_to be_blank
    end
    it "should not be possible if the taxon is used in project observation rules" do
      t = Taxon.make!( :species, creator: curator )
      ProjectObservationRule.make!( operator: "in_taxon?", operand: t )
      sign_in curator
      delete :destroy, params: { id: t.id }
      expect( Taxon.find_by_id( t.id ) ).not_to be_blank
    end
    it "should not be possible if the taxon is used in observation field values" do
      t = Taxon.make!( :species, creator: curator )
      of = ObservationField.make!( datatype: "taxon" )
      ObservationFieldValue.make!( observation_field: of, value: t.id )
      sign_in curator
      delete :destroy, params: { id: t.id }
      expect( Taxon.find_by_id( t.id ) ).not_to be_blank
    end
    it "should not be possible if the taxon is used in controlled term taxa" do
      t = Taxon.make!( :species, creator: curator )
      ControlledTermTaxon.make!( taxon: t )
      sign_in curator
      delete :destroy, params: { id: t.id }
      expect( Taxon.find_by_id( t.id ) ).not_to be_blank
    end
  end

  describe "update" do
    it "should allow curators to supercede locking" do
      user = make_curator
      sign_in user
      locked_parent = Taxon.make!( locked: true, rank: Taxon::ORDER )
      taxon = Taxon.make!( rank: Taxon::FAMILY )
      put :update, params: { id: taxon.id, taxon: { parent_id: locked_parent.id } }
      taxon.reload
      expect( taxon.parent_id ).to eq locked_parent.id
    end

    describe "photos_locked" do
      it "should not be updateable by curators" do
        t = Taxon.make!
        curator = make_curator
        sign_in curator
        expect( t ).not_to be_photos_locked
        put :update, params: { id: t.id, taxon: { photos_locked: true } }
        t.reload
        expect( t ).not_to be_photos_locked
      end
      it "should do be updateable by staff" do
        t = Taxon.make!
        curator = make_admin
        sign_in curator
        expect( t ).not_to be_photos_locked
        put :update, params: { id: t.id, taxon: { photos_locked: true } }
        t.reload
        expect( t ).to be_photos_locked
      end
    end

    describe "with audits" do
      let( :current_user ) { make_curator }
      let( :taxon ) { create :taxon, rank: Taxon::SPECIES }
      before { sign_in( current_user ) }
      it "should create an audit belonging to the current_user" do
        put :update, params: { id: taxon.id, taxon: { rank: "genus" } }
        taxon.reload
        expect( taxon.audits.last.user ).to eq current_user
      end
      it "should create an audit with a user_id that survives user deletion" do
        put :update, params: { id: taxon.id, taxon: { rank: "genus" } }
        taxon.reload
        audit = taxon.audits.last
        expect( taxon.audits.last.user ).to eq current_user
        current_user.destroy
        audit.reload
        expect( audit.user_id ).to be > 0
      end
    end
  end

  describe "autocomplete" do
    elastic_models( Taxon )
    it "should choose exact matches" do
      t = Taxon.make!
      get :autocomplete, format: :json, params: { q: t.name }
      expect( assigns( :taxa ) ).to include t
    end
  end

  describe "search" do
    elastic_models( Taxon )
    render_views
    it "should find a taxon by name" do
      t = Taxon.make!( name: "Predictable species", rank: Taxon::SPECIES )
      get :search, params: { q: t.name }
      expect( response.body ).to be =~ %r{<span class="sciname">.*?#{t.name}.*?</span>}m
    end
    it "imports a taxon from an external name provider and queues its graft" do
      stub_request( :get, %r{api\.checklistbank\.org/dataset/3LR/nameusage/search} ).to_return(
        status: 200,
        body: File.read( Rails.root.join( "spec/fixtures/checklist_bank/search_ariophanta_sisparica.json" ) )
      )
      stub_request( :get, %r{api\.checklistbank\.org/dataset/317052} ).to_return(
        status: 200,
        body: File.read( Rails.root.join( "spec/fixtures/checklist_bank/dataset_317052.json" ) )
      )
      user = User.make!
      sign_in user
      get :search, params: { q: "Ariophanta sisparica", force_external: true }
      taxon = Taxon.find_by_name( "Ariophanta sisparica" )
      expect( taxon.creator ).to eq user
      expect( Delayed::Job.where( "handler LIKE '%graft_silently%'" ).count ).to eq 1
    end
    it "should not raise an exception with an invalid per page value" do
      t = Taxon.make!
      get :search, params: { q: t.name, per_page: "foo" }
      expect( response ).to be_successful
    end
    it "does not raise an exception when faceted_iconic_taxa is empty" do
      t = Taxon.make!
      get :search, params: { iconic_taxa: t.id }
      expect( response ).to be_successful
      expect( assigns( :iconic_taxa ) ).not_to be_empty
      expect( assigns( :faceted_iconic_taxa ) ).to be_nil
    end

    it "renders in html with taxon partial parameter without raising errors" do
      Taxon.make!( name: "test" )
      expect do
        get :search, params: { q: "test", partial: "taxon" }
      end.not_to raise_error
    end

    it "renders in html with non-taxon partial parameter without raising errors" do
      Taxon.make!( name: "test" )
      expect do
        get :search, params: { q: "test", partial: "chooser" }
      end.not_to raise_error
    end

    it "renders in json with taxon partial parameter without raising errors" do
      Taxon.make!( name: "test" )
      expect do
        get :search, params: { q: "test", partial: "taxon" }, format: :json
      end.not_to raise_error
    end

    it "renders in json with non-taxon partial parameter without raising errors" do
      Taxon.make!( name: "test" )
      expect do
        get :search, params: { q: "test", partial: "chooser" }, format: :json
      end.not_to raise_error
    end
  end

  describe "observation_photos" do
    elastic_models( Observation, Taxon )

    let( :o ) { make_research_grade_observation }
    let( :p ) { o.photos.first }
    it "should include photos from observations" do
      get :observation_photos, params: { id: o.taxon_id }
      expect( assigns( :photos ) ).to include p
    end

    it "should return photos of an exact taxon match even if there are lots of text matches" do
      t = o.taxon
      other_obs = []
      10.times { other_obs << make_research_grade_observation( description: t.name ) }
      Delayed::Worker.new.work_off
      expect( Taxon.where( name: t.name ).count ).to eq 1
      expect( o.photos.size ).to eq 1
      get :observation_photos, params: { q: t.name }
      expect( assigns( :photos ).size ).to eq 1
      expect( assigns( :photos ) ).to include p
    end

    it "should return photos from Research Grade obs even if there are multiple synonymous taxa" do
      o.taxon.update( rank: Taxon::SPECIES, parent: Taxon.make!( rank: Taxon::GENUS ) )
      t2 = Taxon.make!( name: o.taxon.name, rank: Taxon::SPECIES, parent: Taxon.make!( rank: Taxon::GENUS ) )
      o2 = make_research_grade_observation( taxon: t2 )
      Delayed::Worker.new.work_off
      expect( Taxon.single_taxon_for_name( o.taxon.name ) ).to be_nil
      get :observation_photos, params: { q: o.taxon.name, quality_grade: Observation::RESEARCH_GRADE }
      expect( assigns( :photos ) ).to include p
      expect( assigns( :photos ) ).to include o2.photos.first
    end
  end

  describe "graft" do
    it "should graft a taxon" do
      genus = Taxon.make!( name: "Bartleby", rank: Taxon::GENUS )
      species = Taxon.make!( name: "Bartleby thescrivener", rank: Taxon::SPECIES )
      expect( species.parent ).to be_blank
      u = make_curator
      sign_in u
      expect( patch: "/taxa/#{species.to_param}/graft.json" ).to be_routable
      patch :graft, format: "json", params: { id: species.id }
      expect( response ).to be_successful
      species.reload
      expect( species.parent ).to eq genus
    end

    it "reports a name provider failure" do
      species = Taxon.make!( name: "Bartleby thescrivener", rank: Taxon::SPECIES )
      stub_request( :get, /api\.checklistbank\.org/ ).to_return( status: 503 )
      sign_in make_curator
      patch :graft, format: "json", params: { id: species.id }
      expect( response ).to have_http_status( :unprocessable_entity )
    end
  end

  describe "set_photos" do
    elastic_models( Observation, Taxon )
    it "should reindex the taxon new photos even if there are existing photos" do
      sign_in User.make!
      taxon = Taxon.make!
      existing_tp = TaxonPhoto.make!( taxon: taxon )
      photo = LocalPhoto.make!
      es_taxon = Taxon.elastic_search( where: { id: taxon.id } ).results.results[0]
      expect( es_taxon.default_photo.id ).to eq existing_tp.photo.id
      post :set_photos, format: :json, params: { id: taxon.id, photos: [
        { id: photo.id, type: "LocalPhoto", native_photo_id: photo.id },
        { id: existing_tp.photo.id, type: "LocalPhoto", native_photo_id: existing_tp.photo.id }
      ] }
      expect( response ).to be_ok
      es_taxon = Taxon.elastic_search( where: { id: taxon.id } ).results.results[0]
      expect( es_taxon.default_photo.id ).to eq photo.id
    end
    it "should not change anything if photos_locked and user is not an admin" do
      taxon = Taxon.make!( photos_locked: true )
      sign_in make_curator
      photo = LocalPhoto.make!
      es_taxon = Taxon.elastic_search( where: { id: taxon.id } ).results.results[0]
      expect( es_taxon.default_photo ).to be_blank
      post :set_photos, format: :json, params: { id: taxon.id, photos: [
        { id: photo.id, type: "LocalPhoto", native_photo_id: photo.id }
      ] }
      expect( response ).not_to be_ok
      es_taxon = Taxon.elastic_search( where: { id: taxon.id } ).results.results[0]
      expect( es_taxon.default_photo ).to be_blank
    end
    it "should change photos if photos_locked and user is an admin" do
      taxon = Taxon.make!( photos_locked: true )
      sign_in make_admin
      photo = LocalPhoto.make!
      es_taxon = Taxon.elastic_search( where: { id: taxon.id } ).results.results[0]
      expect( es_taxon.default_photo ).to be_blank
      post :set_photos, format: :json, params: { id: taxon.id, photos: [
        { id: photo.id, type: "LocalPhoto", native_photo_id: photo.id }
      ] }
      expect( response ).to be_ok
      es_taxon = Taxon.elastic_search( where: { id: taxon.id } ).results.results[0]
      expect( es_taxon.default_photo.id ).to eq photo.id
    end

    it "prevents access to users with content creation restrictions" do
      allow( CONFIG ).to receive( :content_creation_restriction_days ).and_return( 1 )
      taxon = Taxon.make!( photos_locked: true )
      sign_in( User.make!( created_at: Time.now ) )
      photo = LocalPhoto.make!
      post :set_photos, format: :json, params: { id: taxon.id, photos: [
        { id: photo.id, type: "LocalPhoto", native_photo_id: photo.id }
      ] }
      expect( response.response_code ).to eq 403
      expect( JSON.parse( response.body ) ).to eq( {
        "error" => I18n.t( :you_dont_have_permission_to_do_that )
      } )
    end
  end

  describe "describe" do
    let( :taxon ) { create :taxon, name: "Homo sapiens" }

    it "should create a TaxonDescription if one does not exist" do
      expect( taxon.taxon_descriptions ).to be_blank
      after_delayed_job_finishes do
        get :describe, params: { id: taxon.id }
      end
      taxon.reload
      expect( taxon.taxon_descriptions ).not_to be_blank
      expect( taxon.taxon_descriptions.first.body ).to include "Human"
    end

    it "should not create a new TaxonDescription if one does exist" do
      create :taxon_description, taxon: taxon
      expect( taxon.taxon_descriptions.size ).to eq 1
      after_delayed_job_finishes do
        get :describe, params: { id: taxon.id }
      end
      taxon.reload
      expect( taxon.taxon_descriptions.size ).to eq 1
    end

    it "should create a localized TaxonDescription if one does not exist" do
      create :taxon_description, taxon: taxon
      expect( taxon.taxon_descriptions.size ).to eq 1
      expect( taxon.taxon_descriptions.detect {| td | td.locale == "fi" } ).to be_blank
      after_delayed_job_finishes do
        get :describe, params: { id: taxon.id, locale: "fi" }
      end
      taxon.reload
      expect( taxon.taxon_descriptions.size ).to eq 2
      fi_desc = taxon.taxon_descriptions.detect {| td | td.locale == "fi" }
      expect( fi_desc ).not_to be_blank
      expect( fi_desc.body ).to include "Ihminen"
    end
  end

  describe "describe when Wikipedia is throttling" do
    render_views
    let( :taxon ) { Taxon.make!( name: "Animalia" ) }
    let( :throttled_message ) do
      I18n.t( :wikipedia_summary_throttled_html, minutes: ApiEndpointCache::THROTTLE_RETRY_MINUTES, url: "https://en.wikipedia.org/wiki/Animalia" )
    end

    before do
      # Simulate Wikipedia rate-limiting at the HTTP boundary so the live
      # describer fetch comes back throttled (status 429) instead of an article.
      throttled_response = double( "Net::HTTPResponse", code: "429",
        body: "You are making too many requests." )
      allow( MetaService ).to receive( :fetch_with_redirects ).and_return( throttled_response )
    end

    it "renders the throttled message instead of the Wikipedia summary" do
      # The partial keys the throttled message off the live endpoint check
      # (@wikipedia_throttled), which fires because the stubbed fetch above returns a
      # 429. We request the Wikipedia describer directly so the iNaturalist fallback
      # (which would otherwise fill the description from auto_summary) is bypassed.
      get :describe, params: { id: taxon.id, from: "Wikipedia" }
      expect( response.body ).to include throttled_message
      expect( response.body ).not_to include I18n.t( :there_isnt_a_wikipedia_article_titled_x_html, x: taxon.name )
    end

    it "shows a throttled notice instead of the create-page prompt when it falls back to iNaturalist" do
      allow( TaxonDescribers::Eol ).to receive( :describe ).and_return( nil )
      allow( TaxonDescribers::Inaturalist ).to receive( :describe ).and_return( "Animalia is a kingdom.".dup )
      get :describe, params: { id: taxon.id, wiki_prompt: true }
      expect( response.body ).to include throttled_message
      expect( response.body ).to include "Animalia is a kingdom."
      expect( response.body ).not_to include "create this page on Wikipedia"
    end
  end

  describe "describe caches the Wikipedia response" do
    let( :taxon ) { Taxon.make!( name: "Animalia" ) }

    before do
      sign_in make_curator
    end

    it "only hits Wikipedia once across repeated requests (served from ApiEndpointCache)" do
      ok_response = double( "Net::HTTPResponse", code: "200",
        body: "<parse title='Animalia' pageid='1'><text>Animals are a kingdom.</text></parse>" )
      expect( MetaService ).to receive( :fetch_with_redirects ).once.and_return( ok_response )
      2.times { get :describe, params: { id: taxon.id, from: "Wikipedia" } }
      expect( ApiEndpointCache.where( success: true ).count ).to eq 1
    end
  end

  describe "refresh_wikipedia_summary" do
    let( :taxon ) { Taxon.make!( name: "Animalia" ) }

    before do
      sign_in make_curator
    end

    it "responds 429 with the throttled message when the live fetch is throttled" do
      throttled_response = double( "Net::HTTPResponse", code: "429",
        body: "You are making too many requests." )
      allow( MetaService ).to receive( :fetch_with_redirects ).and_return( throttled_response )
      post :refresh_wikipedia_summary, params: { id: taxon.id }
      expect( response.status ).to eq 429
      expect( response.body ).to eq I18n.t( :wikipedia_summary_throttled )
    end
  end

  describe "map" do
    render_views
    before { load_test_taxa( iconic: true ) }
    it "should render for two taxa with the same iconic taxon" do
      clarkia = Taxon.find_by_name( "Clarkia" )
      clarkia_amoena = Taxon.find_by_name( "Clarkia amoena" )
      get :map, params: { taxa: [clarkia.id, clarkia_amoena.id] }
      expect( response ).to be_successful
    end

    it "should render for two taxa with different iconic taxa" do
      clarkia = Taxon.find_by_name( "Clarkia" )
      pseudacris = Taxon.find_by_name( "Pseudacris" )
      get :map, params: { taxa: [clarkia.id, pseudacris.id] }
      expect( response ).to be_successful
    end

    it "should render for fgive taxa" do
      get :map, params: { taxa: Taxon.order( "rank_level ASC" ).limit( 5 ).pluck( :id ) }
      expect( response ).to be_successful
    end
  end

  describe "provisional" do
    before do
      load_test_taxa( iconic: true )
    end
    let( :fungi ) { Taxon::ICONIC_TAXA_BY_NAME["Fungi"] }
    let( :cortinariaceae ) do
      Taxon.make!( name: "Cortinariaceae", rank: Taxon::FAMILY, parent: fungi, iconic_taxon: fungi )
    end
    let( :cortinarius ) do
      Taxon.make!( name: "Cortinarius", rank: Taxon::GENUS, parent: cortinariaceae, iconic_taxon: fungi )
    end

    it "should be updateable by curators" do
      t = Taxon.make!( name: "Cortinarius testus", rank: Taxon::SPECIES, parent: cortinarius, provisional: false )
      curator = make_curator
      sign_in curator
      expect( t.provisional ).to be( false )
      put :update, params: { id: t.id, taxon: { provisional: true, name: "Cortinarius sp. 'test'" } }
      t.reload
      expect( t.provisional ).to be( true )
    end

    it "should allow curators to set provisional to false on existing provisional taxon with minor changes" do
      t = Taxon.make!( name: "Cortinarius sp. 'test'", rank: Taxon::SPECIES, parent: cortinarius, provisional: true )
      curator = make_curator
      sign_in curator
      expect( t.provisional ).to be( true )
      put :update, params: { id: t.id, taxon: { provisional: false, name: "Cortinarius testi" } }
      t.reload
      expect( t.provisional ).to be( false )
      expect( t.name ).to eq( "Cortinarius testi" )
    end

    it "should not allow curators to set provisional to false on existing prov taxon with major epithet changes" do
      t = Taxon.make!( name: "Cortinarius sp. 'test'", rank: Taxon::SPECIES, parent: cortinarius, provisional: true )
      curator = make_curator
      sign_in curator
      expect( t.provisional ).to be( true )
      put :update, params: { id: t.id, taxon: { provisional: false, name: "Cortinarius validus" } }
      t.reload
      expect( t.provisional ).to be( true )
      expect( t.name ).to eq( "Cortinarius sp. 'test'" )
    end

    it "should not allow curators to change genus when setting provisional to false" do
      t = Taxon.make!( name: "Cortinarius sp. 'test'", rank: Taxon::SPECIES, parent: cortinarius, provisional: true )
      curator = make_curator
      sign_in curator
      expect( t.provisional ).to be( true )
      put :update, params: { id: t.id, taxon: { provisional: false, name: "Amanita test" } }
      t.reload
      expect( t.provisional ).to be( true )
      expect( t.name ).to eq( "Cortinarius sp. 'test'" )
    end
  end
end
