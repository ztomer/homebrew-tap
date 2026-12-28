class Ztools < Formula
  desc "Local LLM tools: weekend planner, twitter summarizer, image renamer, model eval"
  homepage "https://github.com/ztomer/puny-eval"
  url "https://github.com/ztomer/puny-eval/archive/refs/tags/v4.3.0.tar.gz"
  sha256 "650ef4ebf9b7d2b9a6a9e8c6bdce3d8d0ad102088da129c399dbbb0e9103738b"
  license "MIT"
  head "https://github.com/ztomer/puny-eval.git", branch: "main"

  depends_on "rust" => :build

  def install
    system "cargo", "install", *std_cargo_args(path: "rust")

    bin.install_symlink "ztools" => "weekend"
    bin.install_symlink "ztools" => "weekend-plan"
    bin.install_symlink "ztools" => "twitter"
    bin.install_symlink "ztools" => "twitter-summarize"
    bin.install_symlink "ztools" => "oeval"
    bin.install_symlink "ztools" => "model-eval"
    bin.install_symlink "ztools" => "rename_images"
    bin.install_symlink "ztools" => "image-renamer"
  end

  test do
    assert_match "Usage", shell_output("#{bin}/ztools --help")
    assert_match "Usage", shell_output("#{bin}/weekend --help")
    assert_match "Usage", shell_output("#{bin}/weekend-plan --help")
    assert_match "Usage", shell_output("#{bin}/twitter --help")
    assert_match "Usage", shell_output("#{bin}/oeval --help")
    assert_match "Usage", shell_output("#{bin}/rename_images --help")
  end
end
