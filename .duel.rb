# Compares the performance of a change with the commit it is based on, see https://github.com/sferik/duel-ruby
Duel.configure do |c|
  # The benchmarks that use the file system disturb the others, and running them all at once is not faster
  c.jobs = 1

  # Up to 5% slower is acceptable
  c.limit = 1.05
  c.measure("cpu", across: false)
  c.measure("instructions", limit: 1.05, across: false)

  # Up to 10% more allocations are acceptable. By default Duel does not accept a single one more, and can only permit
  # a number of them and not a percentage. But it does have percentages for timings, so let it treat this like a timing
  c.measure("allocations", kind: :timed, limit: 1.10, floor: 100, size_samples: false, across: false)

  # "across" is an additional check of all benchmarks together, for a quarter of the limit - so it is off everywhere
end
