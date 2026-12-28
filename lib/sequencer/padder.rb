# frozen_string_literal: true

class Sequencer::Padder
  def initialize(with_sequence, pad_length = nil)
    @sequence = with_sequence
    raise ArgumentError, "The pad length must not be negative" if pad_length.to_i < 0

    @padz = (pad_length || @sequence.last_frame_no.to_s.length).to_i
  end

  # Return an array of tuples containing /source/file/path and /destination/file/path
  # renames
  def get_renames
    @sequence.to_paths.map do |path|
      filename = File.basename(path)
      # String#delete_suffix does nothing if the filename has invalid bytes
      directory = path.byteslice(0, path.bytesize - filename.bytesize)
      [path, directory + pad(filename)]
    end
  end

  def self.check_renames_for_dupes(renames)
    # Check for dupes, and do it for all files before we start so that we do not stop halfway
    clashes = renames.group_by { |_, to| fold_case(to) }.values.select do |similar|
      next if similar.length < 2

      similar.map(&:last).uniq.length < similar.length || ignores_case?(similar[0][0])
    end
    if clashes.any?
      twice = clashes.flatten(1).map(&:last).uniq
      raise "Cannot rename - #{twice.join(", ")} will overwrite each other through mangled renames"
    end

    # rseqpad skips single files, so they are not in the list but can still be in the way
    occupied = renames.select { |from, to| Sequencer.occupied?(from, to) }.map(&:last)
    if occupied.any?
      raise "Cannot rename - #{occupied.join(", ")} already in place"
    end
  end

  def self.fold_case(path)
    # Changing the case raises if there are invalid bytes
    path.valid_encoding? ? path.downcase : path.b.downcase
  end
  private_class_method :fold_case

  # Tells whether "A.tif" and "a.tif" are the same for the file system the file is on
  def self.ignores_case?(path)
    filename = File.basename(path)
    filename = filename.b unless filename.valid_encoding?
    swapped = File.join(File.dirname(path).b, filename.swapcase.b)
    swapped != path.b && File.identical?(path, swapped)
  end
  private_class_method :ignores_case?

  private

  def pad(filename)
    base, digits, suffix = Sequencer::Filename.split(filename)
    return filename unless digits

    # A leading dot would turn "1.tif" into a hidden file
    base = base.chop if base.end_with?(".", "-", "_")
    separator = base.empty? ? "" : "."
    number = "%0#{@padz}d" % digits.to_i
    "#{base}#{separator}#{number}#{suffix}"
  end
end
