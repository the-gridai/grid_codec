# Each laws group is one test that verifies all of its proofs. Uncached, the
# slowest groups take close to a minute locally and longer on CI runners, past
# ExUnit's default 60 s; the CI job keeps its own 60-minute limit.
ExUnit.start(timeout: 300_000)
