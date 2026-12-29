# frozen_string_literal: true

# Finds tags that give away a location, like the geo:lat=51.5072 keywords
# GeoSetter writes to photos
module CoordinateTags
  SIGN = /[-+−]?/
  # 3 decimal places is about 100 m. Fewer is too coarse to be a location and
  # too likely to be something else, e.g. a measurement
  PRECISE_DECIMAL = /#{SIGN}\d{1,3}\.\d{3,}/
  LABEL = /(?<![a-z])(?:gps[ _]?)?(?:lat(?:itude)?|lon(?:g(?:itude)?)?|lng)/i

  FORMATS = [
    /#{LABEL}\s*[:=]\s*#{SIGN}\d{1,3}\.\d/,
    /#{LABEL}\s+#{PRECISE_DECIMAL}/,
    /\bgeo:\s*#{SIGN}\d{1,3}\.\d/i,
    # Degrees and minutes
    /\d{1,3}\s*[°º]\s*\d{1,2}(?:\.\d+)?\s*['’′]/,
    # Upper case only, because 0.125 s is an exposure time
    /#{PRECISE_DECIMAL}\s*[°º]?\s*[NSEW]\b/,
    /\b[NSEW]\s*#{PRECISE_DECIMAL}/,
    %r{#{PRECISE_DECIMAL}[\s,;/]+#{PRECISE_DECIMAL}}
  ].freeze

  BARE_DECIMAL = /\A\s*#{PRECISE_DECIMAL}\s*[°º]?\s*\z/

  def self.select( tags, latitude:, longitude: )
    tags.select do | tag |
      FORMATS.any? {| format | tag.match?( format ) } ||
        bare_coordinate?( tag, [latitude, longitude].compact )
    end
  end

  # The tag parser splits "51.5072, -0.1275" into two tags, and a number on its
  # own is only recognizable as a coordinate by comparing it to the location
  def self.bare_coordinate?( tag, coordinates )
    return false unless tag.match?( BARE_DECIMAL )

    value = tag[/\d+\.\d+/].to_f
    # Anything this close narrows down the area that obscured coordinates show
    range = Observation::COORDINATE_UNCERTAINTY_CELL_SIZE
    coordinates.any? {| coordinate | ( coordinate.to_f.abs - value ).abs <= range }
  end
  private_class_method :bare_coordinate?
end
