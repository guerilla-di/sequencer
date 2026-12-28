require "minitest/autorun"
require "tmpdir"
require "fileutils"
require_relative "../lib/sequencer"

class FilenamesTest < Minitest::Test
  def setup
    @dir = File.realpath(Dir.mktmpdir)
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def test_digits_in_extensions_are_not_frame_numbers
    %w[cr2 r3d 3fr mp4].each do |ext|
      assert_equal ["a.[1..2].#{ext}"], collapse("a.001.#{ext}", "a.002.#{ext}")
    end
    assert_equal %w[clip.mp3 clip.mp4], collapse("clip.mp3", "clip.mp4")
  end

  # The filenames from https://github.com/guerilla-di/sequencer/issues/2
  def test_digital_cinema_filenames
    uuid = "02090fb8-9559-4611-a366-c8f256d60714"
    assert_equal ["[0..1].j2c"], collapse("000000.j2c", "000001.j2c")
    assert_equal ["[0..1]"], collapse("0000000", "0000001")
    assert_equal ["j2c_#{uuid}__[1..2].j2c"], collapse("j2c_#{uuid}__000001.j2c", "j2c_#{uuid}__000002.j2c")
    assert_equal ["j2c_#{uuid}__[1..2]L.j2c", "j2c_#{uuid}__[1..2]R.j2c"],
      collapse(*%w[1L 1R 2L 2R].map { |frame| "j2c_#{uuid}__00000#{frame}.j2c" })
    assert_equal ["Shot_v01_[1..2].exr", "Shot_v02_[1..2].exr"],
      collapse("Shot_v01_001.exr", "Shot_v01_002.exr", "Shot_v02_001.exr", "Shot_v02_002.exr")
    assert_equal ["file.[0-9][0-9][0-9][0-9].j2c", 4], Sequencer.glob_and_padding_for("file.0004.j2c")
  end

  def test_uuid_after_the_frame_number
    uuid = "e282bfb7-1432-45e3-8b26-317980c36297"
    [uuid, uuid.upcase].each do |id|
      seq = Sequencer.from_enumerable(["001_#{id}_.foo", "002_#{id}_.foo"]).first
      assert_equal "[1..2]_#{id}_.foo", seq.to_s
      assert_equal "002_#{id}_.foo", seq.pattern % 2
    end
    assert_equal ["a.[1..2].#{uuid}"], collapse("a.1.#{uuid}", "a.2.#{uuid}")
    assert_equal ["a.[1..2]_#{uuid}.j2c"], collapse("a.1_#{uuid}.j2c", "a.2_#{uuid}.j2c")
  end

  def test_digits_in_uuids_are_not_frame_numbers
    # These only differ in the last digit
    names = %w[clip_24dfe0be-30a4-428f-be91-d36f11947181_v.mxf clip_24dfe0be-30a4-428f-be91-d36f11947182_v.mxf]
    assert_equal names, collapse(*names)
    refute sequence(names.first).numbered?
    refute sequence("12345678-1234-1234-1234-123456789012").numbered?
  end

  def test_digits_in_directories_are_not_frame_numbers
    assert_equal %w[/s1/foo.tif /s2/foo.tif], collapse("/s1/foo.tif", "/s2/foo.tif")
    assert_nil Sequencer.glob_and_padding_for("/s1/foo.tif")
    touch "shot2/foo.tif"
    assert_equal %w[foo.tif], from_single_file("shot2/foo.tif").to_a
  end

  def test_from_enumerable_skips_dotfiles_but_not_relative_paths
    assert_equal ["./a.[1..2].tif"], collapse("./a.1.tif", "./a.2.tif", "./.DS_Store", ".b.1.tif")
  end

  def test_paths_stay_relative_without_a_directory
    seq = Sequencer.from_enumerable(%w[a.1.tif]).first
    assert_equal %w[a.1.tif], seq.to_paths
    assert_equal %w[a.1.tif], seq.enum_for(:each_path).to_a
  end

  def test_percent_signs
    seq = Sequencer.from_enumerable(["50% x.01.tif", "50% x.02.tif"]).first
    assert_equal "50% x.[1..2].tif", seq.to_s
    assert_equal "50% x.02.tif", seq.pattern % 2
  end

  def test_glob_characters
    touch "x [v]/a{1}.01.tif", "x [v]/a{1}.02.tif"
    assert_equal 2, from_single_file("x [v]/a{1}.01.tif").length
    glob, _ = Sequencer.glob_and_padding_for("#{@dir}/x [v]/a{1}.01.tif")
    assert_equal 2, Dir.glob(glob).length
  end

  def test_from_single_file_does_not_pick_up_other_sequences
    touch "a.1.tif", "a.2.tif", "a.b.7.tif", "a.3.png"
    assert_equal %w[a.1.tif a.2.tif], from_single_file("a.1.tif").to_a
  end

  def test_from_single_file_raises_for_missing_files
    assert_raises(RuntimeError) { from_single_file("nope.tif") }
    assert_raises(RuntimeError) { from_single_file("nope.01.tif") }
    assert_raises(RuntimeError) { from_single_file("nope/a.01.tif") }
  end

  def test_sequences_outgrowing_their_padding
    touch "a.0999.tif", "a.1000.tif", "a.10000.tif", "a.1.tif"
    seq = from_single_file("a.0999.tif")
    assert_equal %w[a.0999.tif a.1000.tif a.10000.tif], seq.to_a
    assert_equal "a.%04d.tif", seq.pattern
  end

  def test_natural_numbering_pattern
    assert_equal "a.%d.tif", sequence("a.9.tif", "a.10.tif").pattern
    assert_equal "a.%d.tif", sequence("a.0.tif", "a.10.tif").pattern
  end

  def test_recursive_entries_with_symlink_loop
    touch "sub/a.1.tif"
    File.symlink(@dir, "#{@dir}/sub/loop")
    assert_equal 1, Sequencer.recursive_entries(@dir).length
  end

  def test_equality
    one, same, other = sequence("a.1.tif"), sequence("a.1.tif"), sequence("a.2.tif")
    assert_equal [one, other], [one, same, other].uniq
    refute_equal one, nil
    refute_equal one, "a.1.tif"
  end

  def test_repeated_frame_numbers
    seq = sequence("a.1.tif", "a.01.tif", "a.5.tif")
    assert_equal 3, seq.missing_frames
    assert_equal [2, 1], seq.to_sequences.map(&:length)
  end

  def test_does_not_freeze_its_arguments
    dir, name = +"/shots", +"foo.tif"
    Sequencer::Sequence.new(dir, [name])
    refute dir.frozen?
    refute name.frozen?
  end

  def test_bulk_rename_without_extension
    touch "a.01", "a.02"
    assert_equal %w[b.1 b.2], from_single_file("a.01").bulk_rename("b").to_a
    assert_equal %w[b.1 b.2], Dir.children(@dir).sort
  end

  def test_bulk_rename_into_another_directory_with_the_same_names
    touch "a.01.tif", "a.02.tif"
    FileUtils.mkdir("#{@dir}/out")
    moved = from_single_file("a.01.tif").bulk_rename("a.%02d.tif", "#{@dir}/out")
    assert_equal %w[a.01.tif a.02.tif], moved.to_a
    assert_equal %w[a.01.tif a.02.tif], Dir.children("#{@dir}/out").sort
  end

  def test_bulk_rename_refuses_to_overwrite_and_lists_the_files
    touch "a.1.tif", "a.2.tif", "b.1.tif"
    error = assert_raises(RuntimeError) { from_single_file("a.1.tif").bulk_rename("b") }
    assert_includes error.message, "(b.1.tif..)"
    error = assert_raises(RuntimeError) { from_single_file("a.1.tif").bulk_rename("a") }
    assert_includes error.message, "(a.1.tif, a.2.tif..)"
    assert_equal %w[a.1.tif a.2.tif b.1.tif], Dir.children(@dir).sort
  end

  private

  def collapse(*names) = Sequencer.from_enumerable(names).map(&:to_s)

  def sequence(*names) = Sequencer::Sequence.new("/shots", names)

  def from_single_file(name) = Sequencer.from_single_file(File.join(@dir, name))

  def touch(*names)
    names.each do |name|
      path = File.join(@dir, name)
      FileUtils.mkdir_p(File.dirname(path))
      FileUtils.touch(path)
    end
  end
end
