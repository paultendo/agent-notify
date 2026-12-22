class AgentNotify < Formula
  desc "Cross-platform notifications for AI coding agents (Codex, Claude Code, Gemini CLI)"
  homepage "https://github.com/paultendo/agent-notify"
  url "https://github.com/paultendo/agent-notify/archive/refs/tags/v1.3.1.tar.gz"
  sha256 "71225b99675d9b7c6fdc8c94981e40925a27d8960bd1c2da19fe871ca0d72f00"
  license "AGPL-3.0-only"

  def install
    bin.install "agent-notify"
  end

  test do
    assert_match "agent-notify", shell_output("#{bin}/agent-notify --version")
  end
end
