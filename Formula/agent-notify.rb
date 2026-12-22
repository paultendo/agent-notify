class AgentNotify < Formula
  desc "Cross-platform notifications for AI coding agents (Codex, Claude Code, Gemini CLI)"
  homepage "https://github.com/paultendo/agent-notify"
  url "https://github.com/paultendo/agent-notify/archive/refs/tags/v1.4.0.tar.gz"
  sha256 "6ac59d381a22b41f30bccf95e27b441b5ba9582c1ca912a814926228732dae4a"
  license "AGPL-3.0-only"

  def install
    bin.install "agent-notify"
  end

  test do
    assert_match "agent-notify", shell_output("#{bin}/agent-notify --version")
  end
end
