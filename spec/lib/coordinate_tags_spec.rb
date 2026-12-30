# frozen_string_literal: true

require "spec_helper"

describe CoordinateTags do
  let( :location ) { { latitude: 51.507222, longitude: -0.1275 } }

  [
    "geo:lat=51.507222",
    "geo:lon=-0.1275",
    "geo:long=-0.1275",
    "GEO:LAT = 51.5",
    "Latitude: 51.507222",
    "lng -0.1275",
    "GPSLatitude=51.507222",
    "gps_longitude=-0.1275",
    "Lat 51.507222 Lon -0.1275",
    "geo:51.507222",
    "51° 30' 26\" N",
    "51°30′26″N 0°7′39″W",
    "51º 30.433’ N",
    "51.507222 N",
    "51.507222°N",
    "N51.507222",
    "51.507222 -0.1275",
    "51.507222;-0.1275"
  ].each do | tag |
    it "selects #{tag}" do
      # No location, so this can only match on the format
      expect( CoordinateTags.select( [tag], latitude: nil, longitude: nil ) ).to eq [tag]
    end
  end

  [
    "Calypte anna",
    "Da Lat",
    "Yuen Long",
    "uncertain Lat-Lon",
    "Long 3.5 cm",
    "geotagged",
    "Geotagged with Garmin GPSMAP64",
    "geo:country=Kenya",
    "geo:alt=120 meters",
    "geocode:accuracy=10 meters",
    "geocode:method=GPS",
    "GPS 12",
    "Tanzania (GPS #12-14)",
    "LUMIX G VARIO 12-35mm F3.5-5.6",
    "Hodges#7758.1",
    "4.5 km resolution",
    "25°C",
    "plot 12.345",
    "2026",
    "51.5"
  ].each do | tag |
    it "does not select #{tag}" do
      expect( CoordinateTags.select( [tag], **location ) ).to be_empty
    end
  end

  it "selects decimals only when they are as close as obscured coordinates" do
    tags = ["51.5072", "-0.1275", "0.1275", "51.6931", "-0.3142", "51.7181", "12.345"]
    expect( CoordinateTags.select( tags, **location ) ).to eq tags - ["51.7181", "12.345"]
  end

  it "selects both halves of a latitude, longitude pair when only one is close" do
    expect( CoordinateTags.select( ["51.5072", "-0.9275"], **location ) ).to eq ["51.5072", "-0.9275"]
    expect( CoordinateTags.select( ["52.5072", "-0.1275"], **location ) ).to eq ["52.5072", "-0.1275"]
  end

  it "selects halves of a pair that follow a place name" do
    expect( CoordinateTags.select( ["Westminster 51.5072", "-0.1275"], **location ) ).
      to eq ["Westminster 51.5072", "-0.1275"]
    expect( CoordinateTags.select( ["Westminster 52.5072", "-0.1275"], **location ) ).
      to eq ["Westminster 52.5072", "-0.1275"]
  end

  it "does not mistake dates for decimals" do
    expect( CoordinateTags.select( ["17.06.2023"], latitude: 6.2, longitude: 17.1 ) ).to be_empty
  end

  it "does not pair a coordinate with other numbers" do
    tags = ["12.345", "51.5072", "-0.1275", "12.346"]
    expect( CoordinateTags.select( tags, **location ) ).to eq ["51.5072", "-0.1275"]
    expect( CoordinateTags.select( ["51.5072", "robin", "12.345"], **location ) ).to eq ["51.5072"]
    expect( CoordinateTags.select( ["51.5072", "912.345"], **location ) ).to eq ["51.5072"]
  end
end
