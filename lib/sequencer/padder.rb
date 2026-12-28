class Sequencer::Padder
  def initialize(with_sequence, pad_length = nil)
    @sequence = with_sequence
    @padz = (pad_length || @sequence.last_frame_no.to_s.length).to_i
  end

  # Return an array of tuples containing /source/file/path and /destination/file/path
  # renames
  def get_renames
    @sequence.to_paths.map do |path|
      filename = File.basename(path)
      [path, path.delete_suffix(filename) + pad(filename)]
    end
  end

  def self.check_renames_for_dupes(renames)
    # Check for dupes
    destinations = renames.map { |e| e[1] }

    if destinations.uniq.length != destinations.length
      twice = destinations.tally.select { |_, count| count > 1 }.keys
      raise "Cannot rename - #{twice.join(", ")} will overwrite each other through mangled renames"
    end

    # rseqpad skips single files, so they are not in the list but can still be in the way
    occupied = renames.select { |from, to| from != to && File.exist?(to) }.map(&:last)
    if occupied.any?
      raise "Cannot rename - #{occupied.join(", ")} already in place"
    end
  end

  private

  def pad(filename)
    match = Sequencer::NUMBERS_AT_END.match(filename)
    return filename unless match

    base = match.pre_match.sub(/[.\-_]\z/, "")
    number = "%0#{@padz}d" % match[1].to_i
    # A leading dot would turn "1.tif" into a hidden file
    [base, number].reject(&:empty?).join(".") + match[2].to_s
  end
end
