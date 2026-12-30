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

  # Ignores parts of dates like 17.06.2023
  UNLABELLED_DECIMAL = /(?<![\d.])\d{1,3}\.\d{3,}(?!\.?\d)/

  def self.select( tags, latitude:, longitude: )
    paired = tags.each_cons( 2 ).select {| pair | coordinate_pair?( *pair, latitude, longitude ) }.flatten
    tags.select do | tag |
      FORMATS.any? {| format | tag.match?( format ) } ||
        near?( tag, latitude ) ||
        near?( tag, longitude ) ||
        paired.include?( tag )
    end
  end

  # The tag parser splits "51.5072, -0.1275" into two tags, and a number on its
  # own is only recognizable as a coordinate by comparing it to the location
  def self.near?( tag, coordinate )
    return false unless coordinate && ( value = unlabelled_decimal( tag ) )

    # Anything this close narrows down the area that obscured coordinates show
    ( coordinate.to_f.abs - value ).abs <= Observation::COORDINATE_UNCERTAINTY_CELL_SIZE
  end

  # One half can be too far away to recognize if the observation's location is
  # wrong and the tags have the right one
  def self.coordinate_pair?( first, second, latitude, longitude )
    return false unless near?( first, latitude ) || near?( second, longitude )

    first_value = unlabelled_decimal( first )
    second_value = unlabelled_decimal( second )
    first_value && second_value && first_value <= 90 && second_value <= 180
  end

  def self.unlabelled_decimal( tag )
    tag[UNLABELLED_DECIMAL]&.to_f
  end

  private_class_method :near?, :coordinate_pair?, :unlabelled_decimal
end
