require "tmpdir"
require "fileutils"

FRAMES = 500
UUID = "e282bfb7-1432-45e3-8b26-317980c36297"

# The names are not sorted, because they usually are not when they come from the file system
def frames(pattern, numbers = 1..FRAMES)
  numbers.map { |number| pattern % number }.shuffle(random: Random.new(42))
end
