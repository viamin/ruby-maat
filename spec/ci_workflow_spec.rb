# frozen_string_literal: true

require "yaml"

# Guards the CI matrix contract of .github/workflows/ci.yml:
#
# * every supported Ruby version is tested on Linux and on macOS,
# * the scarce macOS runners are requested one at a time,
# * active workflow runs are not cancelled while their macOS check is queued,
# * the check names of the former single matrix job are preserved, so
#   required status checks keep matching.
RSpec.describe "CI workflow", type: :feature do
  subject(:jobs) { YAML.safe_load_file(workflow_path, aliases: true).fetch("jobs") }

  let(:workflow_path) { File.expand_path("../.github/workflows/ci.yml", __dir__) }
  let(:supported_rubies) { %w[3.2 3.3 3.4] }

  # Expands the job matrix the way GitHub Actions does for the simple
  # combinations this workflow uses: a cartesian product of the matrix axes
  # minus the excluded combinations plus the included ones.
  def matrix_combinations(job)
    matrix = job.fetch("strategy").fetch("matrix")
    combinations = matrix.fetch("os").product(matrix.fetch("ruby")).map do |os, ruby|
      {"os" => os, "ruby" => ruby}
    end
    excluded = matrix.fetch("exclude", []).map { |entry| entry.values_at("os", "ruby") }
    combinations.reject! { |combination| excluded.include?(combination.values_at("os", "ruby")) }
    matrix.fetch("include", []).each do |entry|
      combinations << entry unless excluded.include?(entry.values_at("os", "ruby"))
    end
    combinations
  end

  it "keeps the Linux check names of the former matrix" do
    expect(matrix_combinations(jobs.fetch("test"))).to contain_exactly(
      {"os" => "ubuntu-latest", "ruby" => "3.3"},
      {"os" => "ubuntu-latest", "ruby" => "3.4"},
      {"os" => "ubuntu-24.04", "ruby" => "3.2"}
    )
  end

  it "covers every supported Ruby version on Linux" do
    rubies = matrix_combinations(jobs.fetch("test")).map { |combination| combination["ruby"] }
    expect(rubies).to include(*supported_rubies)
  end

  it "covers every supported Ruby version on macOS" do
    expect(jobs.dig("test-macos", "strategy", "matrix", "ruby")).to match_array(supported_rubies)
  end

  it "keeps the macOS check names of the former matrix" do
    expect(jobs.dig("test-macos", "name")).to eq("test (macos-15-intel, ${{ matrix.ruby }})")
  end

  it "requests at most one macOS runner at a time" do
    expect(jobs.dig("test-macos", "strategy", "max-parallel")).to eq(1)
  end

  it "requests macOS runners from a single job" do
    macos_jobs = jobs.select { |_name, job| job.fetch("runs-on").to_s.include?("macos") }
    expect(macos_jobs.keys).to eq(["test-macos"])
  end

  it "allows queued macOS checks in active workflow runs to finish" do
    expect(YAML.safe_load_file(workflow_path, aliases: true).dig("concurrency", "cancel-in-progress")).to be(false)
  end
end
