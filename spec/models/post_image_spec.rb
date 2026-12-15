# frozen_string_literal: true

require "spec_helper"

describe PostImage do
  it { is_expected.to belong_to( :user ).required }
  it { is_expected.to belong_to( :post ).optional }

  it "is valid without a post" do
    expect( PostImage.make( post: nil ) ).to be_valid
  end

  it "requires a file" do
    expect( PostImage.make( file_file_name: nil ) ).not_to be_valid
  end

  %w(image/jpeg image/png image/gif image/webp).each do | content_type |
    it "accepts #{content_type}" do
      expect( PostImage.make( file_content_type: content_type ) ).to be_valid
    end
  end

  it "rejects other content types" do
    expect( PostImage.make( file_content_type: "application/pdf" ) ).not_to be_valid
  end

  it "rejects files over 20 MB" do
    expect( PostImage.make( file_file_size: 21.megabytes ) ).not_to be_valid
  end

  {
    "image/jpeg" => :jpg,
    "image/webp" => :webp,
    "image/png" => :png,
    "image/gif" => :gif
  }.each do | content_type, format |
    it "stores #{content_type} styles as #{format}" do
      styles = PostImage.new( file_content_type: content_type ).file.styles
      styles.each_value {| style | expect( style.format ).to eq format }
    end
  end

  it "strips metadata from every style" do
    styles = PostImage.new( file_content_type: "image/jpeg" ).file.styles
    expect( styles.keys ).to contain_exactly( :original, :large, :medium, :small )
    styles.each_value {| style | expect( style.processors ).to include :metadata_filter }
  end

  describe "orphaned" do
    it "includes images never claimed by a post after 7 days" do
      orphan = PostImage.make!( post: nil, created_at: 8.days.ago )
      expect( PostImage.orphaned ).to include orphan
    end

    it "excludes unclaimed images younger than 7 days" do
      recent = PostImage.make!( post: nil, created_at: 6.days.ago )
      expect( PostImage.orphaned ).not_to include recent
    end

    it "excludes claimed images" do
      claimed = PostImage.make!( post: Post.make!( parent: Site.make! ), created_at: 1.week.ago )
      expect( PostImage.orphaned ).not_to include claimed
    end
  end

  describe "absolute_url" do
    let( :post_image ) { PostImage.make! }

    it "is an absolute URL containing post_images/:id/ without a timestamp" do
      %i[original large medium small].each do | style |
        url = post_image.absolute_url( style )
        expect( url ).to match %r{\Ahttps?://[^/]+/.*post_images/#{post_image.id}/#{style}\.jpg\z}
      end
    end

    it "matches BODY_URL_ID" do
      expect( post_image.absolute_url( :large ).scan( PostImage::BODY_URL_ID ).flatten ).
        to eq [post_image.id.to_s]
    end
  end

  describe "upload_json" do
    it "has the id, URLs, dimensions and metadata" do
      post_image = PostImage.make!( width: 2048, height: 1536, alt: "A heron" )
      json = post_image.upload_json
      expect( json.keys ).to contain_exactly(
        :id, :original_url, :large_url, :medium_url, :small_url, :width, :height, :dimensions,
        :caption, :attribution, :alt
      )
      expect( json[:id] ).to eq post_image.id
      expect( json[:large_url] ).to eq post_image.absolute_url( :large )
      expect( json[:width] ).to eq 2048
      expect( json[:height] ).to eq 1536
      expect( json[:dimensions][:large] ).to eq( { width: 1024, height: 768 } )
      expect( json[:alt] ).to eq "A heron"
    end
  end

  describe "cover_json" do
    it "has the URLs, size and metadata but not the id or dimensions" do
      post_image = PostImage.make!( width: 2048, height: 1536, caption: "Cap", attribution: "Me", alt: "A heron" )
      json = post_image.cover_json
      expect( json.keys ).to contain_exactly(
        :original_url, :large_url, :medium_url, :small_url, :width, :height, :caption, :attribution, :alt
      )
      expect( json[:small_url] ).to eq post_image.absolute_url( :small )
      expect( json.values_at( :width, :height, :caption, :attribution, :alt ) ).
        to eq [2048, 1536, "Cap", "Me", "A heron"]
    end
  end

  describe "dimensions" do
    it "is empty when the original's size is unknown" do
      expect( PostImage.make.dimensions ).to eq( {} )
    end

    it "works out every style's size from the original's" do
      expect( PostImage.make( width: 2048, height: 1365 ).dimensions ).to eq(
        original: { width: 2048, height: 1365 },
        large: { width: 1024, height: 683 },
        medium: { width: 500, height: 333 },
        small: { width: 240, height: 160 }
      )
    end

    it "keeps the original's size for styles it already fits in" do
      expect( PostImage.make( width: 300, height: 200 ).dimensions ).to eq(
        original: { width: 300, height: 200 },
        large: { width: 300, height: 200 },
        medium: { width: 300, height: 200 },
        small: { width: 240, height: 160 }
      )
    end

    # ImageMagick never writes a 0 px edge
    it "is at least 1 px on the short edge" do
      expect( PostImage.make( width: 2048, height: 3 ).dimensions[:small] ).to eq( { width: 240, height: 1 } )
    end

    # Generated because every fixture image is smaller than the small style,
    # so all four styles would come out the same size
    it "matches the files written for every style", :paperclip_processing do
      Dir.mktmpdir do | dir |
        path = File.join( dir, "big.jpg" )
        system( "convert", "-size", "3001x2000", "xc:blue", path, exception: true )
        post_image = PostImage.create!( user: User.make!, file: File.open( path ) )
        expect( [post_image.width, post_image.height] ).to eq [2048, 1365]
        PostImage::STYLES.each do | style |
          expect( post_image.dimensions[style].values_at( :width, :height ) ).
            to eq FastImage.size( post_image.file.path( style ) )
        end
      end
    end
  end

  describe "alt on a published post's cover" do
    let( :post ) { Post.make!( :draft, parent: Site.make!, user: User.make!( created_at: 2.days.ago ) ) }
    let( :post_image ) { PostImage.make!( post: post, alt: "A heron" ) }

    before { post.update!( cover_image: post_image ) }

    it "can't be cleared" do
      post.update!( published_at: Time.now )
      post_image.alt = ""
      expect( post_image ).not_to be_valid
      expect( post_image.errors.added?( :alt, :required_for_published_cover ) ).to be true
    end

    it "can be changed" do
      post.update!( published_at: Time.now )
      post_image.alt = "A great blue heron"
      expect( post_image ).to be_valid
    end

    it "can be cleared on a draft's cover" do
      post_image.alt = ""
      expect( post_image ).to be_valid
    end

    it "can be cleared on a published post's body image" do
      post.update!( published_at: Time.now )
      body_image = PostImage.make!( post: post, alt: "A heron" )
      body_image.alt = ""
      expect( body_image ).to be_valid
    end
  end
end
