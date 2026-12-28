# frozen_string_literal: true

# Finds the frame number in a filename. We do this for every file we see, sometimes for hundreds of thousands of them,
# so this uses a few simple steps instead of a single regular expression - which would be several times slower.
module Sequencer::Filename
  DIGIT = /\d/ #: Regexp
  # Only start at the first digit and never give digits back, otherwise long numbers take quadratic time
  LAST_NUMBER = /(?<!\d)(\d++)[^\d\/]*+\z/ #: Regexp
  EXTENSION_WITH_DIGIT = /\.(?:\d[a-z]{2}|[a-z]\d[a-z]|[a-z]{2}\d)\z/i #: Regexp
  UUID_MASK = "x" * 36 #: String

  # Returns the part before the frame number, the digits of the frame number and the part after it:
  #     split("shot.0012.dpx") # => ["shot.", "0012", ".dpx"]
  # or nil if there is no frame number in the filename
  # @rbs (String filename) -> [String, String, String]?
  def self.split(filename)
    return split_bytes(filename) unless filename.valid_encoding?
    return unless filename.match?(DIGIT)

    # Hide everything that has digits which do not count, without changing the offsets
    searchable = filename
    searchable = searchable.gsub(Sequencer::UUID, UUID_MASK) if filename.count("-") >= 4
    searchable = searchable[0...-4] if searchable.match?(EXTENSION_WITH_DIGIT)

    match = LAST_NUMBER.match(searchable)
    return unless match

    [filename[0...match.begin(1)], match[1], filename[match.end(1)..]] #: [String, String, String]
  end

  # Filenames are just bytes. They can be in Latin-1 on an old volume, or be UTF-8
  # while Ruby expects US-ASCII because it got started with LANG=C
  # @rbs (String filename) -> [String, String, String]?
  def self.split_bytes(filename)
    split(filename.b)&.map { |part| part.force_encoding(filename.encoding) } #: [String, String, String]?
  end
  private_class_method :split_bytes

  # gsub raises if the string has invalid bytes, so replace in the binary version of it
  # @rbs (String str, Regexp | String characters) { (String) -> String } -> String
  def self.escape(str, characters, &replacement)
    str.b.gsub(characters, &replacement).force_encoding(str.encoding)
  end
end
