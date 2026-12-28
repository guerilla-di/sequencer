# frozen_string_literal: true

require "set"

module Sequencer
  require_relative "sequencer/version"

  UUID = /(?<![\da-f])\h{8}-\h{4}-\h{4}-\h{4}-\h{12}(?![\da-f])/i #: Regexp

  # The digit in extensions like .cr2, .r3d, .3fr or .mp4 is not a frame number, neither are digits in a UUID.
  # Sequencer::Filename finds the same numbers but faster, use that instead.
  # The part before the number has to step over entire UUIDs, otherwise we would find a number inside of one.
  # There must be just one way to match every character, or it will take forever with some filenames
  NUMBERS_AT_END = /
    \A(?:#{UUID} | (?!#{UUID})(?m:.))*?\K
    (?!#{UUID} | (?<=\.)\d[a-z]{2}\z | (?<=\.[a-z])\d[a-z]\z | (?<=\.[a-z]{2})\d\z)
    (?<!\d)(\d++)
    ((?:#{UUID} | (?!#{UUID})[^\d\/])*\.(?:\d[a-z]{2}|[a-z]\d[a-z]|[a-z]{2}\d) | (?:#{UUID} | (?!#{UUID})[^\d\/])+)?\z
  /xi #: Regexp

  # @rbs skip -- this is in sig/
  extend self

  # Groups the names in the passed Enumerable
  # into Sequence objects and returns them
  # @rbs (Enumerable[_ToS] enum, ?(String | Pathname) assume_directory) -> Array[Sequence]
  def from_enumerable(enum, assume_directory = "")
    # Remove all dotfiles, ensure files are presorted
    actual_files = enum.map(&:to_s).uniq.reject { |path| dotfile?(path) }.sort

    groups = {} #: Hash[String | [String?, String?], [Array[String], Array[Integer]]]
    actual_files.each do |filename|
      base, digits, suffix = Filename.split(filename)
      key = digits ? [base, suffix] : filename #: String | [String?, String?]
      filenames, frame_numbers = (groups[key] ||= [[], []])
      filenames << filename
      frame_numbers << digits.to_i
    end

    groups.each_value.map do |filenames, frame_numbers|
      Sequence.new(assume_directory, filenames, frame_numbers: frame_numbers)
    end
  end

  # Detects sequences in the passed directory (same as Dir.entries but returns Sequence objects).
  # Single files will be upgraded to single-frame Sequences
  # @rbs (String | Pathname of_dir) -> Array[Sequence]
  def entries(of_dir)
    from_enumerable(Dir.children(of_dir) - subdirectories(of_dir), of_dir)
  end

  # Detects sequences in the passed directory and all of it's subdirectories
  # It will skip all the entries starting with a dot. Every directory gets visited once,
  # even if there are multiple symlinks to it or if the symlinks go in circles
  # @rbs (String | Pathname of_dir) -> Array[Sequence]
  def recursive_entries(of_dir)
    found = [] #: Array[Sequence]
    visited = Set.new
    directories = [of_dir]
    # Go through the actual directories first, so that we prefer the real path of a file
    symlinks = [] #: Array[String]

    while (directory = directories.shift || symlinks.shift)
      next unless visited.add?(File.realpath(directory))

      found.concat(entries(directory))
      subdirectories(directory).sort.each do |name|
        path = File.join(directory, name)
        (File.symlink?(path) ? symlinks : directories) << path
      end
    end
    found.sort
  end

  # Detect a Sequence from a single file and return a handle to it
  # @rbs (String | Pathname path_to_single_file) -> Sequence
  def from_single_file(path_to_single_file)
    directory, filename = File.split(path_to_single_file)
    parts = Filename.split(filename)
    files, frame_numbers = if parts
      base, digits, suffix = parts
      sibling_frames(directory, base, digits, suffix)
    elsif File.exist?(path_to_single_file) && !File.directory?(path_to_single_file)
      [[filename], [0]]
    else
      [[], []]
    end

    Sequence.new(File.expand_path(directory), files, frame_numbers: frame_numbers)
  end

  # Detect multiple sequences from a glob result. A sequence is returned
  # with all of its files, even if the pattern only matches some of them
  # @rbs (String glob_pattern) -> Array[Sequence]
  def from_glob(glob_pattern)
    Dir.glob(glob_pattern).group_by { |path| File.dirname(path) }.flat_map do |directory, paths|
      # The encoding of the matched paths is the one of the pattern, so compare bytes
      matched = paths.to_set { |path| File.basename(path).b }
      entries(directory).select { |seq| seq.any? { |filename| matched.include?(filename.b) } }
    end
  end

  # Get a glob pattern and padding offset for a file in a sequence
  # @rbs (String path) -> [String, Integer]?
  def glob_and_padding_for(path)
    parts = Filename.split(path)
    return nil unless parts

    base, digits, suffix = parts
    [escape_glob(base) + ("[0-9]" * digits.length) + escape_glob(suffix), digits.length]
  end

  # Tells whether renaming would replace another file
  # @rbs (String from_path, String to_path) -> bool
  def occupied?(from_path, to_path)
    return false unless File.exist?(to_path) || File.symlink?(to_path)

    from_path != to_path && !File.identical?(from_path, to_path)
  end

  private

  # @rbs (String path) -> bool
  def dotfile?(path)
    # File.basename is slow-ish, and most paths do not need it
    return false unless path.start_with?(".") || path.include?("/.")

    File.basename(path).start_with?(".")
  end

  # @rbs (String str) -> String
  def escape_glob(str)
    Filename.escape(str, /[\\\[\]{}*?]/) { |char| "\\#{char}" }
  end

  # Globbing for directories is much faster than calling File.directory? for every file, since the OS usually tells us
  # what is a directory when listing. The encoding must be the one used for the filenames, otherwise "é" != "é"
  # @rbs (String | Pathname of_dir, ?Encoding encoding) -> Array[String]
  def subdirectories(of_dir, encoding = Encoding.find("filesystem")) # steep:ignore IncompatibleAssignment
    Dir.glob("*/".encode(encoding), base: of_dir, sort: false).map { |name| name.delete_suffix("/") }
  end

  # Finds the names of all files which differ from the given filename
  # only by frame number, and returns them and their frame numbers
  # @rbs (String directory, String base, String digits, String suffix) -> [Array[String], Array[Integer]]
  def sibling_frames(directory, base, digits, suffix)
    return [[], []] unless File.directory?(directory)

    padded = digits.start_with?("0")
    # Globbing for the base would not find filenames with invalid bytes
    names = Dir.children(directory, encoding: base.encoding).select { |name| name.start_with?(base) }
    names -= subdirectories(directory, base.encoding)

    filenames, frame_numbers = [], []
    names.each do |name|
      other_base, other_digits, other_suffix = Filename.split(name)
      next unless other_digits && other_base == base && other_suffix == suffix

      # Padded sequences outgrow their padding, 0999 is followed by 1000 and 9999 by 10000
      outgrown = other_digits.length > digits.length && !other_digits.start_with?("0")
      next unless !padded || other_digits.length == digits.length || outgrown

      filenames << name
      frame_numbers << other_digits.to_i
    end
    [filenames, frame_numbers]
  end

  public

  class Sequence
    # @rbs @filenames: Array[String]
    # @rbs @frame_numbers: Array[Integer]
    # @rbs @ranges: Array[Range[Integer]]
    # @rbs @base: String?
    # @rbs @first_digits: String?
    # @rbs @suffix: String?
    # @rbs @pattern: String?
    # @rbs @expected_frames: Integer?
    # @rbs @file_count: Integer?
    # @rbs @lookup: Hash[String, bool]?

    include Comparable
    include Enumerable #[String]

    attr_reader :directory #: String

    # The frame_numbers are for internal use, to avoid having to look for them in the filenames again
    # @rbs (String | Pathname directory, Array[String] filenames, ?frame_numbers: Array[Integer]?) -> void
    def initialize(directory, filenames, frame_numbers: nil)
      raise "Cannot create a Sequence with no files" if filenames.empty?
      frame_numbers ||= filenames.map { |f| frame_no(f) }

      @directory = directory.to_s.dup.freeze
      @filenames, @frame_numbers = natural_sort(filenames, frame_numbers).each(&:freeze)
      @ranges = to_ranges(@frame_numbers)
      @base, @first_digits, @suffix = Filename.split(@filenames[0])
    end

    # Returns the pattern for the filenames, usable with printf
    # @rbs () -> String
    def pattern
      @pattern ||= detect_pattern.freeze
    end

    # Returns true if the files in the sequence can have numbers
    # @rbs () -> bool
    def numbered?
      !@first_digits.nil?
    end

    # Returns true if this sequence has gaps
    # @rbs () -> bool
    def gaps?
      @ranges.length > 1
    end

    # Tells whether this is a single frame sequence
    # @rbs () -> bool
    def single_file?
      @filenames.length == 1
    end

    # @rbs () -> String
    def inspect
      "#<%s>" % to_s
    end

    # If this Sequence has gaps, this method will return an array of all subsequences that it contains
    #     s # => #<broken_seq.[123..568, 578..702].tif>
    #     s.to_sequences # => [#<broken_seq.[123..568].tif>, #<broken_seq.[578..702].tif>]
    # @rbs () -> Array[Sequence]
    def to_sequences
      return [self] unless gaps?

      from = 0
      @ranges.map do |range|
        # There can be more files than frames, for example if there is both a "1.tif" and a "01.tif"
        upto = @frame_numbers.bsearch_index { |number| number > range.end } || @frame_numbers.length
        filenames = @filenames[from...upto] #: Array[String]
        frame_numbers = @frame_numbers[from...upto]
        from = upto
        self.class.new(@directory, filenames, frame_numbers: frame_numbers)
      end
    end

    # @rbs () -> String
    def to_s
      return @filenames[0] if !numbered? || single_file?

      printable = @ranges.map { |r| "#{r.begin}..#{r.end}" }.join(", ")
      "#{@base}[#{printable}]#{@suffix}"
    end

    # @rbs () -> Integer
    def expected_frames
      @expected_frames ||= ((@ranges[-1].end - @ranges[0].begin) + 1)
    end

    # @rbs () -> Integer
    def gap_count
      @ranges.length - 1
    end

    # @rbs () -> Integer
    def segment_count
      @ranges.length
    end

    # Returns the number of frames that are missing for the sequence to be continuous
    # @rbs () -> Integer
    def missing_frames
      expected_frames - @ranges.sum(&:size)
    end

    # Returns the actual file count in the sequence
    # @rbs () -> Integer
    def file_count
      @file_count ||= @filenames.length
    end
    alias_method :length, :file_count

    # Check if this sequencer includes a file
    # @rbs (String base_filename) -> bool
    def include?(base_filename)
      lookup = (@lookup ||= @filenames.to_h { |f| [f, true] })
      lookup.key?(base_filename)
    end

    # Yields the filename of each file to the block
    # @rbs () { (String) -> void } -> self | () -> Enumerator[String, self]
    def each(&block)
      return enum_for(:each) { length } unless block

      @filenames.each(&block)
      self
    end

    # Yield each absolute path to a file in the sequence to the block
    # @rbs () { (String) -> void } -> void | () -> Enumerator[String, void]
    def each_path
      return enum_for(:each_path) { length } unless block_given?

      @filenames.each { |f| yield(path_to(f)) }
    end

    # Returns the array of filenames
    # @rbs () -> Array[String]
    def to_a
      @filenames.dup
    end

    # Returns paths to the files
    # @rbs () -> Array[String]
    def to_paths
      @filenames.map { |f| path_to(f) }
    end

    # Returns the number of the first frame in the sequence
    # @rbs () -> Integer
    def first_frame_no
      @ranges[0].begin
    end

    # Returns the number of the last frame in the sequence
    # @rbs () -> Integer
    def last_frame_no
      @ranges[-1].end
    end

    # Apply a bulk rename
    # @rbs (String with_pattern, ?(String | Pathname)? into_directory) -> Sequence
    def bulk_rename(with_pattern, into_directory = nil, &operation)
      # Check if the pattern includes a number. If it doesnt, add one and the
      # extension
      unless with_pattern.include?("%")
        padz = last_frame_no.to_s.length
        with_pattern = [with_pattern, ".%0#{padz}d", escape_format(extension)].join
      end

      rename_map = @filenames.zip(@frame_numbers).to_h { |filename, number| [filename, with_pattern % number] }

      destination = into_directory || directory

      # Ensure it's there
      if !File.exist?(destination)
        raise "The destination #{destination} does not exist"
      end

      # Ensure it's a dir
      if !File.directory?(destination)
        raise "The destination #{destination} is not a directory"
      end

      # Ensure we will not produce dupes
      if rename_map.values.uniq.length != rename_map.length
        raise "This would produce non-unique files"
      end

      if File.identical?(directory, destination) && (error = (rename_map.keys & rename_map.values)).any?
        raise "This would overwrite old files with the renamed ones (#{error.first(2).join(", ")}..)"
      end

      renames = rename_map.map { |from, to| [File.join(directory, from), File.join(destination, to)] } #: Array[[String, String]]

      # Ask the file system instead of comparing names, since for some file systems "A.tif" and "a.tif" are the same
      occupied = renames.select { |src, dest| Sequencer.occupied?(src, dest) }
      if occupied.any?
        error = occupied.map { |_, dest| File.basename(dest) }
        raise "Files that will be created by the rename are already in place (#{error.first(2).join(", ")}..)"
      end

      renames.each { |src, dest| File.rename(src, dest) }

      self.class.new(destination, rename_map.values)
    end

    # @rbs (untyped other) -> Integer?
    def <=>(other)
      return unless other.is_a?(Sequence)

      # Usually the first file is enough to tell, and there can be a lot of files
      by_first_path = first_path <=> other.first_path
      by_first_path.zero? ? to_paths <=> other.to_paths : by_first_path
    end

    # Array#uniq, Set and Hash use these instead of <=>
    # @rbs (untyped other) -> bool
    def eql?(other)
      self == other
    end

    # @rbs () -> Integer
    def hash
      [first_path, length].hash
    end

    protected

    # @rbs () -> String
    def first_path
      path_to(@filenames[0])
    end

    private

    # @rbs (String filename) -> String
    def path_to(filename)
      # Sequences made from an Enumerable may have no directory, joining would make their paths absolute
      @directory.empty? ? filename : File.join(@directory, filename)
    end

    # Returns both arrays in the order of the frames
    # @rbs (Array[String] filenames, Array[Integer] frame_numbers) -> [Array[String], Array[Integer]]
    def natural_sort(filenames, frame_numbers)
      # Directories can have lots of files which are not in a sequence
      return [filenames.dup, frame_numbers.dup] if filenames.length == 1

      # Files which have the same frame number get sorted by name, but this is rare and takes longer
      repeated = frame_numbers.uniq.length < frame_numbers.length
      frame_numbers.zip(filenames).sort_by { |pair| repeated ? pair : pair[0] }.transpose.reverse #: [Array[String], Array[Integer]]
    end

    # @rbs (String filename) -> Integer
    def frame_no(filename)
      _, digits, _ = Filename.split(filename)
      digits.to_i
    end

    # The extension without the frame number, which File.extname
    # would return for names like "file.0001"
    # @rbs () -> String
    def extension
      File.extname(numbered? ? "f#{@suffix}" : @filenames[0])
    end

    # @rbs (String str) -> String
    def escape_format(str)
      Filename.escape(str, "%") { "%%" }
    end

    # @rbs () -> String
    def detect_pattern
      base, first_digits, suffix = @base, @first_digits, @suffix
      return @filenames[0].dup unless base && first_digits && suffix

      _, last_digits, _ = Filename.split(@filenames[-1])
      padding = first_digits.length
      # Without padding the numbers get longer, 9 is followed by 10. If there is
      # padding they also can, but only once they no longer fit - 0999, 1000, 10000
      natural = padding < last_digits.to_s.length && (padding == 1 || !first_digits.start_with?("0"))
      escape_format(base) + (natural ? "%d" : "%0#{padding}d") + escape_format(suffix)
    end

    # @rbs (Array[Integer] sorted_numbers) -> Array[Range[Integer]]
    def to_ranges(sorted_numbers)
      ranges = [] #: Array[Range[Integer]]
      first = last = sorted_numbers.first
      sorted_numbers.each do |number|
        if number > last + 1
          ranges << (first..last)
          first = number
        end
        last = number
      end
      ranges << (first..last)
    end
  end
end

require_relative "sequencer/filename"
require_relative "sequencer/padder"
