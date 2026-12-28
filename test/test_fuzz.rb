require "minitest/autorun"
require "tmpdir"
require "fileutils"
require "find"
require "timeout"
require_relative "../lib/sequencer"

# Everything here is generated from the Minitest seed, so a failure can be repeated with
#
#     SEED=1234 bundle exec rake test TEST=test/test_fuzz.rb
#
# Set FUZZ_ROUNDS to something larger than 1 to go looking for trouble.
class FuzzTest < Minitest::Test
  ROUNDS = Integer(ENV.fetch("FUZZ_ROUNDS", 1))
  RSEQPAD = File.expand_path("../bin/rseqpad", __dir__)

  UUIDS = %w[e282bfb7-1432-45e3-8b26-317980c36297 12345678-1234-1234-1234-123456789012 abcdefab-abcd-abcd-abcd-abcdefabcdef]
  # Things which mean something to us, to printf, to globs or to the file system
  FRAGMENTS = UUIDS + ["%", "%d", "%%"] + %w[a B v L x . _ - * ? { \\ é 日 0 1 2 9 07 10 099 100 .tif .cr2 .mp4 .3fr .j2c .v1 dead beef-] +
    ["[", " ", "\n"]
  ENCODINGS = [Encoding::UTF_8, Encoding::US_ASCII, Encoding::ISO_8859_1, Encoding::BINARY]

  # Even the slowest input should take a few milliseconds, so this only
  # triggers if the time explodes and not when the machine is busy
  TIME_LIMIT = 2
  PUMPED_LENGTH = 50_000

  def setup
    @random = Random.new(Minitest.seed)
  end

  # A regular expression goes bad when a part of the input can be matched in multiple ways, and there is
  # something at the end which makes it try all of them. So repeat something many times and add a surprise
  def test_time_does_not_explode_with_long_filenames
    # Every fragment gets its turn, since some of them are only dangerous on their own
    repeated = (FRAGMENTS * ROUNDS) + Array.new(100 * ROUNDS) { filename(2..3) }
    repeated.each do |pumped|
      name = filename(0..2) + pumped * (PUMPED_LENGTH / pumped.length) + filename(0..2) + ["", "/", "\n", "1", "/a"].sample(random: @random)

      within_time_limit(name) do
        Sequencer::NUMBERS_AT_END.match(name)
        Sequencer.glob_and_padding_for(name)
        Sequencer.from_enumerable([name]).each do |seq|
          seq.to_s
          seq.pattern
          Sequencer::Padder.new(seq).get_renames
        end
      end
    end
  end

  def test_splitting_filenames
    (5_000 * ROUNDS).times do
      name = path
      within_time_limit(name) do
        base, digits, suffix = Sequencer::Filename.split(name)
        match = Sequencer::NUMBERS_AT_END.match(name)
        expected = match && [match.pre_match, match[1], match[2].to_s]
        assert_equal [expected], [digits && [base, digits, suffix]], name.inspect
        next unless digits

        assert_equal name, base + digits + suffix
        assert_match(/\A[0-9]+\z/, digits)
        refute_match(/[0-9]\z/, base, name.inspect)
      end
    end
  end

  def test_random_bytes
    (2_000 * ROUNDS).times do
      # A null byte is the only thing that can't be in a path
      names = Array.new(@random.rand(1..4)) { @random.bytes(@random.rand(1..20)).delete("\0") + filename(0..2).b }
      names.each { |name| name.force_encoding(ENCODINGS.sample(random: @random)) }

      within_time_limit(names) { assert_consistent(names) }
    end
  end

  def test_sequences_are_consistent
    (1_000 * ROUNDS).times do
      names = Array.new(@random.rand(1..3)) { frames }.flatten.shuffle(random: @random)
      within_time_limit(names) { assert_consistent(names) }
    end
  end

  def test_finding_files_in_a_forest_with_symlinks
    (10 * ROUNDS).times do
      in_temporary_directory do |root|
        dirs = [root]
        @random.rand(1..14).times { dirs << make_directory(dirs.sample(random: @random)) }
        dirs.uniq.each { |dir| make_files(dir) }
        # With this many links there are millions of ways to walk from one directory to the next
        dirs.product(dirs).each_with_index do |(from, to), i|
          File.symlink(to, "#{from}/link#{i}") if @random.rand < 0.7
        end

        expected = Find.find(root).select { |path| File.lstat(path).file? }
        found = within_time_limit(expected) { Sequencer.recursive_entries(root) }
        assert_equal expected.map(&:b).sort, found.flat_map(&:to_paths).map { |path| File.realpath(path).b }.sort
      end
    end
  end

  def test_from_single_file_agrees_with_entries
    (20 * ROUNDS).times do
      in_temporary_directory do |dir|
        make_files(dir)
        Sequencer.entries(dir).each do |seq|
          seq.each_path do |path|
            found = Sequencer.from_single_file(path)
            assert_includes found, File.basename(path)
            # There can be less files if they are not all padded the same
            assert_empty found.to_a - seq.to_a, path.inspect
          end
        end
      end
    end
  end

  def test_bulk_rename_never_loses_files
    (40 * ROUNDS).times do
      in_temporary_directory do |dir|
        make_files(dir)
        Sequencer.entries(dir).each do |seq|
          pattern = ["a", "b", "B", "a.%d", "b_%03d.tif", "%d", filename(1..2)].sample(random: @random)
          assert_keeps_files(dir, [seq, pattern]) { seq.bulk_rename(pattern) }
        end
      end
    end
  end

  def test_rseqpad_never_loses_files
    (40 * ROUNDS).times do
      in_temporary_directory do |dir|
        make_files(dir)
        options = [[], ["-z", @random.rand(0..5).to_s]].sample(random: @random)
        assert_keeps_files(dir, options) { rseqpad(*options, dir) }
      end
    end
  end

  private

  def filename(size)
    Array.new(@random.rand(size)) { FRAGMENTS.sample(random: @random) }.join
  end

  def path
    Array.new(@random.rand(1..3)) { filename(1..5) }.join("/")
  end

  # Something that looks like a sequence, but with gaps and with frames that are padded differently
  def frames
    base, suffix = filename(0..2), filename(0..2)
    first = [0, 1, 8, 98, 9_998].sample(random: @random)
    paddings = [[1], [4], [1, 2]].sample(random: @random)
    numbers = (first..first + @random.rand(0..6)).select { @random.rand < 0.8 }
    numbers.map { |number| "#{base}#{number.to_s.rjust(paddings.sample(random: @random), "0")}#{suffix}" }
  end

  def assert_consistent(names)
    seqs = Sequencer.from_enumerable(names)
    visible = names.uniq.reject { |name| File.basename(name).start_with?(".") }
    assert_equal visible.map(&:b).sort, seqs.flat_map(&:to_a).map(&:b).sort

    seqs.each do |seq|
      numbers = seq.map { |name| Sequencer::Filename.split(name)&.at(1).to_i }
      assert_equal numbers.sort, numbers
      assert_equal (numbers.first..numbers.last).size - numbers.uniq.length, seq.missing_frames
      assert_equal seq.to_a, seq.to_sequences.flat_map(&:to_a)
      refute seq.to_sequences.any?(&:gaps?)
      assert seq.inspect
      assert_equal seq, Sequencer::Sequence.new("", seq.to_a.shuffle(random: @random))
      assert_equal seq.first.b, (seq.pattern % numbers.first).b if seq.numbered? && seq.single_file?
    end
  end

  # Files contain their original names, so we notice if one replaces another
  def assert_keeps_files(dir, message)
    before = contents(dir)
    names = Dir.children(dir).sort
    begin
      within_time_limit(message) { capture_io { yield } }
    rescue RuntimeError, ArgumentError, SystemCallError
      # Refusing to rename is fine, but not when some files are already renamed
      assert_equal names, Dir.children(dir).sort, message.inspect
    end
    assert_equal before, contents(dir), message.inspect
  end

  def contents(dir)
    Find.find(dir).select { |path| File.file?(path) }.map { |path| File.binread(path) }.sort
  end

  def make_directory(parent)
    "#{parent}/dir#{@random.rand(1000)}".tap { |dir| FileUtils.mkdir_p(dir) }
  end

  def make_files(dir)
    @random.rand(1..3).times do
      names = frames
      # Add names which are almost the same, those can collide when renaming
      names += names.map(&:swapcase) if @random.rand < 0.3
      names += names.map { |name| name.tr("._-", "-._") } if @random.rand < 0.3
      names.shuffle(random: @random).each do |name|
        next if name.empty? || name.start_with?(".")

        path = File.join(dir, name)
        File.binwrite(path, path) unless File.exist?(path)
      end
    end
  end

  def in_temporary_directory
    Dir.mktmpdir { |dir| yield File.realpath(dir) }
  end

  def rseqpad(*arguments)
    previous = ARGV.dup
    ARGV.replace(arguments)
    load RSEQPAD
  ensure
    ARGV.replace(previous)
  end

  def within_time_limit(input, &block)
    Timeout.timeout(TIME_LIMIT, &block)
  rescue Timeout::Error
    flunk "Took more than #{TIME_LIMIT} seconds with #{input.inspect[0, 300]}"
  end
end
