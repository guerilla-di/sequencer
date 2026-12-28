module Sequencer
  require_relative "sequencer/version"

  UUID = /(?<![\da-f])\h{8}-\h{4}-\h{4}-\h{4}-\h{12}(?![\da-f])/i

  # The digit in extensions like .cr2, .r3d, .3fr or .mp4 is not a frame number, neither are digits in a UUID.
  # The part before the number has to step over entire UUIDs, otherwise we would find a number inside of one
  NUMBERS_AT_END = /
    \A(?:#{UUID} | (?!#{UUID})(?m:.))*?\K
    (?!#{UUID} | (?<=\.)\d[a-z]{2}\z | (?<=\.[a-z])\d[a-z]\z | (?<=\.[a-z]{2})\d\z)
    (\d+)
    ((?:#{UUID} | [^\d\/])*\.(?:\d[a-z]{2}|[a-z]\d[a-z]|[a-z]{2}\d) | (?:#{UUID} | [^\d\/])+)?\z
  /xi

  extend self

  # Groups the names in the passed Enumerable
  # into Sequence objects and returns them
  def from_enumerable(enum, assume_directory = "")
    # Remove all dotfiles, ensure files are presorted
    actual_files = enum.reject { |e| File.basename(e).start_with?(".") }.sort

    groups = {}

    actual_files.each do |e|
      if e =~ NUMBERS_AT_END
        base = e[0...-[$1, $2].join.length]
        key = [base, $2]
        groups[key] ||= []
        groups[key] << e
      else
        groups[e] = [e]
      end
    end

    groups.map do |key, filenames|
      Sequence.new(assume_directory, filenames)
    end
  end

  # Detects sequences in the passed directory (same as Dir.entries but returns Sequence objects).
  # Single files will be upgraded to single-frame Sequences
  def entries(of_dir)
    # Remove all dotfiles and directories
    actual_files = Dir.entries(of_dir).reject do |e|
      e =~ /^\./
    end.reject do |e|
      File.directory?(File.join(of_dir, e))
    end

    from_enumerable(actual_files, of_dir)
  end

  # Detects sequences in the passed directory and all of it's subdirectories
  # It will skip all the entries starting with a dot
  def recursive_entries(of_dir)
    entries_below(of_dir, []).sort
  end

  # Detect a Sequence from a single file and return a handle to it
  def from_single_file(path_to_single_file)
    directory, filename = File.split(path_to_single_file)
    match = NUMBERS_AT_END.match(filename)
    files = if match
      sibling_frames(directory, match)
    else
      File.exist?(path_to_single_file) ? [filename] : []
    end

    Sequence.new(File.expand_path(directory), files)
  end

  # Detect multiple sequences from a glob result
  def from_glob(glob_pattern)
    dirs_of_matched_files = Dir.glob(glob_pattern).map(&File.method(:dirname)).uniq
    dirs_of_matched_files.map(&method(:entries)).flatten
  end

  # Get a glob pattern and padding offset for a file in a sequence
  def glob_and_padding_for(path)
    match = NUMBERS_AT_END.match(path)
    return nil unless match

    plen = match[1].length
    glob_pattern = escape_glob(match.pre_match) + ("[0-9]" * plen) + escape_glob(match[2].to_s)
    [glob_pattern, plen]
  end

  private

  def escape_glob(str)
    str.gsub(/[\\\[\]{}*?]/) { |char| "\\#{char}" }
  end

  # Finds the names of all files which differ from the matched filename only by frame number
  def sibling_frames(directory, match)
    padding = match[1].length
    padded = match[1].start_with?("0")

    Dir.glob(escape_glob(match.pre_match) + "*", base: directory).select do |f|
      other = NUMBERS_AT_END.match(f)
      next unless other && other.pre_match == match.pre_match && other[2] == match[2]

      # Padded sequences outgrow their padding, 0999 is followed by 1000 and 9999 by 10000
      !padded || other[1].length == padding || (other[1].length > padding && !other[1].start_with?("0"))
    end
  end

  def entries_below(of_dir, parents)
    # Symlinks can point back to one of the parent directories
    real_path = File.realpath(of_dir)
    return [] if parents.include?(real_path)

    subdirs = Dir.children(of_dir).reject { |e| e.start_with?(".") }.map { |e| File.join(of_dir, e) }
    subdirs.select { |path| File.directory?(path) }.inject(entries(of_dir)) do |found, dirpath|
      found + entries_below(dirpath, parents + [real_path])
    end
  end

  public

  class Sequence
    include Comparable
    include Enumerable

    attr_reader :pattern
    attr_reader :directory

    def initialize(directory, filenames)
      raise "Cannot create a Sequence with no files" if filenames.empty?
      @directory = directory.dup.freeze
      @filenames = natural_sort(filenames)
      @filenames.freeze
      detect_gaps!
      detect_pattern!
    end

    # Returns true if the files in the sequence can have numbers
    def numbered?
      @numbered ||= !!(@filenames[0] =~ NUMBERS_AT_END)
    end

    # Returns true if this sequence has gaps
    def gaps?
      @ranges.length > 1
    end

    # Tells whether this is a single frame sequence
    def single_file?
      @filenames.length == 1
    end

    def inspect
      "#<%s>" % to_s
    end

    # If this Sequence has gaps, this method will return an array of all subsequences that it contains
    #     s # => #<broken_seq.[123..568, 578..702].tif>
    #     s.to_sequences # => [#<broken_seq.[123..568].tif>, #<broken_seq.[578..702].tif>]
    def to_sequences
      return [self] unless gaps?

      segments = @filenames.slice_when { |a, b| frame_no(b) - frame_no(a) > 1 }
      segments.map { |seg_filenames| self.class.new(@directory, seg_filenames) }
    end

    def to_s
      return @filenames[0] if !numbered? || single_file?

      printable = if single_file?
        @ranges[0].begin
      else
        @ranges.map do |r|
          "%d..%d" % [r.begin, r.end]
        end.join(", ")
      end
      @inspect_pattern % "[#{printable}]"
    end

    def expected_frames
      @expected_frames ||= ((@ranges[-1].end - @ranges[0].begin) + 1)
    end

    def gap_count
      @ranges.length - 1
    end

    def segment_count
      @ranges.length
    end

    # Returns the number of frames that are missing for the sequence to be continuous
    def missing_frames
      expected_frames - @ranges.sum(&:size)
    end

    # Returns the actual file count in the sequence
    def file_count
      @file_count ||= @filenames.length
    end
    alias_method :length, :file_count

    # Check if this sequencer includes a file
    def include?(base_filename)
      @filenames.include?(base_filename)
    end

    # Yields the filename of each file to the block
    def each
      @filenames.each { |f| yield(f) }
    end

    # Yield each absolute path to a file in the sequence to the block
    def each_path
      to_paths.each { |path| yield(path) }
    end

    # Returns the array of filenames
    def to_a
      @filenames.dup
    end

    # Returns paths to the files
    def to_paths
      # Sequences made from an Enumerable may have no directory, joining would make their paths absolute
      return to_a if @directory.empty?

      @filenames.map { |f| File.join(@directory, f) }
    end

    # Returns the number of the first frame in the sequence
    def first_frame_no
      @ranges[0].begin
    end

    # Returns the number of the last frame in the sequence
    def last_frame_no
      @ranges[-1].end
    end

    # Apply a bulk rename
    def bulk_rename(with_pattern, into_directory = nil, &operation)
      # Check if the pattern includes a number. If it doesnt, add one and the
      # extension
      unless with_pattern.include?("%")
        padz = last_frame_no.to_s.length
        with_pattern = [with_pattern, ".%0#{padz}d", escape_format(extension)].join
      end

      rename_map = @filenames.inject({}) do |map, filename|
        map.merge(filename => (with_pattern % frame_no(filename)))
      end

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
        raise "This would overwrite old files with the renamed ones (#{error[0..1].join(", ")}..)"
      end

      if (error = (Dir.entries(destination) & rename_map.values)).any?
        raise "Files that will be created by the rename are already in place (#{error[0..1].join(", ")}..)"
      end

      rename_map.each_pair do |from_path, to_path|
        src, dest = File.join(directory, from_path), File.join(destination, to_path)
        File.rename(src, dest)
        # yield(src, dest)
      end

      self.class.new(destination, rename_map.values)
    end

    def <=>(other)
      return unless other.is_a?(Sequence)

      to_paths <=> other.to_paths
    end

    # Array#uniq, Set and Hash use these instead of <=>
    def eql?(other)
      other.is_a?(Sequence) && to_paths == other.to_paths
    end

    def hash
      to_paths.hash
    end

    private

    def natural_sort(ar)
      ar.sort_by { |e| frame_no(e) }
    end

    def frame_no(filename)
      filename[NUMBERS_AT_END, 1].to_i
    end

    # The extension without the frame number, which File.extname
    # would return for names like "file.0001"
    def extension
      match = NUMBERS_AT_END.match(@filenames[0])
      File.extname(match ? "f#{match[2]}" : @filenames[0])
    end

    def escape_format(str)
      str.gsub("%", "%%")
    end

    def detect_pattern!
      if numbered?
        first = NUMBERS_AT_END.match(@filenames[0])
        base, suffix = escape_format(first.pre_match), escape_format(first[2].to_s)
        lowest_padding = first[1].length
        highest_padding = @filenames[-1][NUMBERS_AT_END, 1].length

        natural = lowest_padding < highest_padding && (lowest_padding == 1 || !first[1].start_with?("0"))
        @inspect_pattern = "#{base}%s#{suffix}"
        @pattern = base + (natural ? "%d" : "%0#{lowest_padding}d") + suffix
      else
        @inspect_pattern = "%s"
        @pattern = @filenames[0].dup
      end

      @inspect_pattern.freeze
      @pattern.freeze
    end

    def detect_gaps!
      @ranges = to_ranges(@filenames.map { |f| frame_no(f) })
    end

    def to_ranges(array)
      array.compact.sort.uniq.inject([]) do |result, elem|
        result = [elem..elem] if result.length.zero?
        if [result[-1].end, result[-1].end.succ].include?(elem)
          result[-1] = result[-1].begin..elem
        else
          result.push(elem..elem)
        end
        result
      end
    end
  end
end

require_relative "sequencer/padder"
